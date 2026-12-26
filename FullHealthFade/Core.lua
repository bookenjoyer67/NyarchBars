-- Full Health Fade
-- Dims EllesmereUI party, raid and pet frames while their health is full, while
-- preserving EUI's own range fade, hiding, offline alpha and 3D portrait alpha. Also
-- pulses a border around the party/raid/pet frame you are casting a spell on.
--
-- Health values and EUI's range alpha can be "secret" in combat. This file never
-- inspects or combines a secret value: plain base alphas are baked into health curves
-- and the curve results flow straight into alpha setters.

local _, pack = ...
local ns = pack.FullHealthFade
if not ns then ns = {}; pack.FullHealthFade = ns end

local function IsSecret(v)
    if type(issecretvalue) == "function" then
        return issecretvalue(v) == true
    end
    return false
end

local function ClearTable(t)
    for k in pairs(t) do t[k] = nil end
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------
local db
do
    if type(FullHealthFadeDB) ~= "table" then
        FullHealthFadeDB = {}
    end
    db = FullHealthFadeDB
    if db.enabled == nil then db.enabled = true end
    if type(db.opacity) ~= "number" then db.opacity = 40 end
    db.opacity = math.max(5, math.min(100, math.floor(db.opacity + 0.5)))
    if db.party == nil then db.party = true end
    if db.raid == nil then db.raid = true end
    if db.pet == nil then db.pet = true end

    if db.castGlowEnabled == nil then db.castGlowEnabled = true end
    if type(db.glowR) ~= "number" then db.glowR = 1 end
    if type(db.glowG) ~= "number" then db.glowG = 0.82 end
    if type(db.glowB) ~= "number" then db.glowB = 0.25 end
    db.glowR = math.max(0, math.min(1, db.glowR))
    db.glowG = math.max(0, math.min(1, db.glowG))
    db.glowB = math.max(0, math.min(1, db.glowB))
    if type(db.glowSpeed) ~= "number" then db.glowSpeed = 100 end
    db.glowSpeed = math.max(50, math.min(200, math.floor(db.glowSpeed + 0.5)))
    if type(db.glowSize) ~= "number" then db.glowSize = 3 end
    db.glowSize = math.max(1, math.min(8, math.floor(db.glowSize + 0.5)))
    if db.playerTest == nil then db.playerTest = true end

    ns.db = db
end

---------------------------------------------------------------------------
-- Health curves
-- Curve x is UnitHealthPercent's predicted-health 0..1 result. Predicted is the same
-- source EUI uses for its health bars, so the fade tracks what the bar displays
-- instead of lagging behind on combat-log predictions.
-- A Step curve's point owns its value from its x position up to the next point:
--   x = 0, covering every displayed health strictly below 100% -> base alpha (even 1 HP missing)
--   x = 1, covering exactly 100% displayed health              -> base alpha * configured opacity
---------------------------------------------------------------------------
local curves = {}
local curveCount = 0
local CURVE_CACHE_LIMIT = 128

local function ClearCurves()
    ClearTable(curves)
    curveCount = 0
end

local function CurvesAvailable()
    return C_CurveUtil and C_CurveUtil.CreateCurve and Enum and Enum.LuaCurveType
        and UnitHealthPercent
end

local function CurveFor(base)
    local cached = curves[base]
    if cached then return cached end
    if not CurvesAvailable() then return nil end

    local b = base
    if b < 0 then
        b = 0
    elseif b > 1 then
        b = 1
    end
    local dim = db.opacity / 100
    if dim < 0 then
        dim = 0
    elseif dim > 1 then
        dim = 1
    end

    local curve = C_CurveUtil.CreateCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, b)
    curve:AddPoint(1, b * dim)

    if curveCount >= CURVE_CACHE_LIMIT then
        ClearCurves()
    end
    curves[base] = curve
    curveCount = curveCount + 1
    return curve
end

---------------------------------------------------------------------------
-- Per-target state
-- A target is either an EUI party/raid/pet unit button or a 3D PlayerModel under one.
-- mode: "set"  -> EUI last called SetAlpha(base)
--       "bool" -> EUI last called SetAlphaFromBoolean(cond, inBase, outBase)
---------------------------------------------------------------------------
-- Strong registry of currently tracked buttons/models. Scan() reconciles it against
-- the live EUI frames and prunes anything that disappeared, so recreated buttons and
-- 3D models do not accumulate. The weak tables below only guard idempotent attachment
-- and never hold a value that references their key (safe in Lua 5.1).
local states = {}
local attached = setmetatable({}, { __mode = "k" })
local ReleaseGlow

local function DisconnectState(state)
    if not state then return end
    if state.glow and ReleaseGlow then ReleaseGlow(state) end
    state.frame = nil
    state.owner = nil
    state.models = nil
end

local function IsPlainString(v)
    if type(v) ~= "string" or IsSecret(v) then return false end
    return v ~= ""
end

-- Unit tokens can alias the same unit ("player", "raid5", "party1", "mouseover"...).
-- Compare them without ever touching a secret value.
local function SameUnit(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if IsSecret(a) or IsSecret(b) then return false end
    if a == "" or b == "" then return false end
    if a == b then return true end
    local ok, same = pcall(UnitIsUnit, a, b)
    if not ok or IsSecret(same) then return false end
    return same == true
end

local function StateUnit(state)
    local source = state.owner or state.frame
    local ok, unit = pcall(source.GetAttribute, source, "unit")
    if ok and type(unit) == "string" and not IsSecret(unit) and unit ~= "" then
        return unit
    end
    return nil
end

-- Cast-effect eligibility by frame kind. The player frame is a testing target for
-- the cast glow only; the full-health fade stays on party/raid/pet frames.
local function KindEnabled(state)
    if state.kind == "party" then return db.party == true end
    if state.kind == "raid" then return db.raid == true end
    if state.kind == "pet" then return db.pet == true end
    if state.kind == "player" then return db.playerTest ~= false end
    return false
end

local function FadeKindEnabled(state)
    if state.kind == "player" then return false end
    return KindEnabled(state)
end

local function ActiveFor(state)
    if not db.enabled or db.opacity >= 100 then return false end
    return FadeKindEnabled(state)
end

local ApplyState

local function ApplySet(state, unit, active)
    local target = state.frame
    if state.setBusy then return end

    if not active then
        state.setBusy = true
        target:SetAlpha(state.base)
        state.setBusy = false
        return
    end

    -- A zero alpha is EUI hiding the button; keep it hidden.
    if state.base == 0 then return end

    local curve = CurveFor(state.base)
    if not curve then return end

    local alpha = UnitHealthPercent(unit, true, curve)
    state.setBusy = true
    target:SetAlpha(alpha)
    state.setBusy = false
end

local function ApplyBool(state, unit, active)
    local target = state.frame
    if state.boolBusy or not target.SetAlphaFromBoolean then return end

    if not active then
        state.boolBusy = true
        target:SetAlphaFromBoolean(UnitInRange(unit), state.inBase, state.outBase)
        state.boolBusy = false
        return
    end

    local inCurve = CurveFor(state.inBase)
    local outCurve = CurveFor(state.outBase)
    if not (inCurve and outCurve) then return end

    local inAlpha = UnitHealthPercent(unit, true, inCurve)
    local outAlpha = UnitHealthPercent(unit, true, outCurve)
    state.boolBusy = true
    target:SetAlphaFromBoolean(UnitInRange(unit), inAlpha, outAlpha)
    state.boolBusy = false
end

ApplyState = function(state)
    local mode = state.mode
    if not mode then return end

    local unit = StateUnit(state)
    if not unit or not UnitExists(unit) then return end

    local active = ActiveFor(state) and db.opacity < 100 and CurvesAvailable()
    if mode == "set" then
        ApplySet(state, unit, active)
    elseif mode == "bool" then
        ApplyBool(state, unit, active)
    end
end

---------------------------------------------------------------------------
-- Secure alpha hooks
---------------------------------------------------------------------------
local function HookSetAlpha(target)
    hooksecurefunc(target, "SetAlpha", function(self, alpha)
        local state = states[self]
        if not state or state.setBusy then return end
        if type(alpha) ~= "number" or IsSecret(alpha) then
            -- A secret base cannot be baked into a curve. Leave this alpha to EUI.
            state.mode = nil
            return
        end
        state.mode = "set"
        state.base = alpha
        ApplyState(state)
    end)
end

local function HookSetAlphaFromBoolean(target)
    if not target.SetAlphaFromBoolean then return end
    hooksecurefunc(target, "SetAlphaFromBoolean", function(self, _, alphaTrue, alphaFalse)
        local state = states[self]
        if not state or state.boolBusy then return end
        if type(alphaTrue) ~= "number" or type(alphaFalse) ~= "number"
            or IsSecret(alphaTrue) or IsSecret(alphaFalse) then
            state.mode = nil
            return
        end
        state.mode = "bool"
        state.inBase = alphaTrue
        state.outBase = alphaFalse
        ApplyState(state)
    end)
end

local function PlainGetAlpha(target)
    local ok, alpha = pcall(target.GetAlpha, target)
    if ok and type(alpha) == "number" and not IsSecret(alpha) then
        return alpha
    end
    return nil
end

-- EUI applies its range fade through SetAlphaFromBoolean before this addon may attach,
-- leaving GetAlpha secret. Fall back to EUI's standard in-range alpha (1) and its saved
-- Out-of-Range Opacity for the bootstrap; EUI's next alpha write replaces these bases.
local function ReadOutOfRangeAlpha(profile, kind)
    if type(profile) ~= "table" then return nil end
    local value
    if kind == "party" then
        value = profile.party_oorAlpha
    end
    if type(value) ~= "number" then
        value = profile.oorAlpha
    end
    if type(value) ~= "number" then return nil end
    if value < 0 then
        return 0
    elseif value > 1 then
        return 1
    end
    return value
end

local function SavedOutOfRangeAlpha(kind)
    -- Current EllesmereUI keeps every addon's profile in the central DB under the
    -- active profile. The old per-addon SavedVariables table is checked as a fallback.
    local root = rawget(_G, "EllesmereUIDB")
    if type(root) == "table" and type(root.profiles) == "table" then
        local profileName = root.activeProfile or "Default"
        local profileData = root.profiles[profileName]
        local addons = type(profileData) == "table" and profileData.addons
        local profile = type(addons) == "table" and addons.EllesmereUIRaidFrames
        local value = ReadOutOfRangeAlpha(profile, kind)
        if value then return value end
    end

    local oldRoot = rawget(_G, "EllesmereUIRaidFramesDB")
    local oldProfile = type(oldRoot) == "table" and oldRoot.profile
    local value = ReadOutOfRangeAlpha(oldProfile, kind)
    if value then return value end

    return 0.4
end

local function RegisterTarget(target, owner, kind, seen)
    local state = states[target]
    if not state then
        state = {
            frame = target,
            owner = owner,
            kind = kind,
            setBusy = false,
            boolBusy = false,
        }
        states[target] = state
        if not attached[target] then
            attached[target] = true
            HookSetAlpha(target)
            HookSetAlphaFromBoolean(target)
        end

        -- Bootstrap from the alpha already on the frame. A secret alpha means EUI
        -- already used its range path; rebuild that range mode with conservative bases.
        local alpha = PlainGetAlpha(target)
        if alpha ~= nil then
            state.mode = "set"
            state.base = alpha
        else
            state.mode = "bool"
            state.inBase = 1
            state.outBase = SavedOutOfRangeAlpha(kind)
        end
    else
        state.owner = owner
        state.kind = kind
    end
    if seen then seen[target] = true end
    ApplyState(state)
    return state
end

---------------------------------------------------------------------------
-- Cast glow overlay
---------------------------------------------------------------------------
local activeCastUnit, activeCastName, activeCastGUID
local previewToken = 0
local UpdateGlow

-- EllesmereUI's native Lightspark border, used as the cast-alert border.
local LIGHTSPARK_BORDER = "Interface\\AddOns\\EllesmereUI\\media\\borders\\lightspark-border.TGA"
local LIGHTSPARK_INSET = 4
local SPARKLE_COUNT = 6
local SPARKLE_TEXTURE = "Interface\\Cooldown\\star4"
local SPARKLE_MARGIN = 12

local function EdgeSizeForGlow(size)
    if size <= 2 then
        return 12
    elseif size <= 4 then
        return 16
    elseif size <= 6 then
        return 24
    end
    return 32
end

local function AnimateGlow(self)
    local now = GetTime and GetTime() or 0
    local speed = (db.glowSpeed or 100) / 100
    local age = now - (self._startTime or now)
    if age < 0 then age = 0 end
    local remaining = 1 - math.min(1, age / 0.55)
    local burst = remaining * remaining

    -- Pulsing Lightspark border, with a brief brightness bloom at cast start.
    local pulse = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(now * 4.5 * speed))
    local alpha = math.min(1, pulse + burst * 0.35)
    local r, g, b = db.glowR or 1, db.glowG or 0.82, db.glowB or 0.25
    self:SetBackdropBorderColor(r, g, b, alpha)

    -- Small white-gold sparkles orbiting just outside the border.
    local button = self._button or self
    local w = (button.GetWidth and button:GetWidth()) or 72
    local h = (button.GetHeight and button:GetHeight()) or 46
    if w <= 0 then w = 72 end
    if h <= 0 then h = 46 end
    local rx, ry = w * 0.5 + SPARKLE_MARGIN, h * 0.5 + SPARKLE_MARGIN
    local baseSize = math.max(10, math.min(16, math.min(w, h) * 0.24))
    -- Constant angular speed for the whole cast (the start bloom only changes alpha/size).
    local orbit = now * 0.8 * speed

    for i = 1, #self._sparkles do
        local entry = self._sparkles[i]
        local sparkle = entry.sparkle
        local angle = orbit + entry.phase
        sparkle:ClearAllPoints()
        sparkle:SetPoint("CENTER", self, "CENTER", math.cos(angle) * rx, math.sin(angle) * ry)
        local twinkle = 0.5 + 0.5 * math.sin(now * 4.2 * speed + entry.wave)
        local shade = 0.75 + 0.35 * twinkle
        local size = baseSize * shade
        sparkle:SetSize(size, size)
        sparkle:SetRotation(now * 0.6 * speed + entry.phase)
        sparkle:SetAlpha(math.min(1, 0.25 + 0.75 * (0.35 + 0.65 * twinkle) + burst * 0.35))
    end
end

local function CreateGlow()
    local glow = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    glow:Hide()
    if glow.SetIgnoreParentAlpha then
        glow:SetIgnoreParentAlpha(true)
    end
    if glow.EnableMouse then
        glow:EnableMouse(false)
    end

    glow._sparkles = {}
    for i = 1, SPARKLE_COUNT do
        local sparkle = glow:CreateTexture(nil, "OVERLAY")
        sparkle:SetTexture(SPARKLE_TEXTURE)
        sparkle:SetBlendMode("ADD")
        sparkle:SetPoint("CENTER", glow, "CENTER", 0, 0)
        sparkle:SetSize(12, 12)
        sparkle:SetAlpha(0)
        glow._sparkles[i] = {
            sparkle = sparkle,
            phase = (i - 1) * (math.pi * 2 / SPARKLE_COUNT),
            wave = i * 1.37,
        }
    end

    glow:SetScript("OnUpdate", AnimateGlow)
    return glow
end

-- Only the frame currently being cast on (plus alias frames for the same unit) needs a
-- glow. Reuse a small pool instead of creating a hidden glow with six sparkles for every
-- party/raid/pet button.
local glowPool = {}
local GLOW_POOL_LIMIT = 8

local function AcquireGlow(state)
    local button = state.frame
    if not button then return nil end
    local glow = table.remove(glowPool)
    if not glow then glow = CreateGlow() end
    glow._button = button
    glow._startTime = GetTime and GetTime() or 0
    glow:SetParent(button)
    glow:ClearAllPoints()
    glow:SetAllPoints(button)
    local level = button.GetFrameLevel and button:GetFrameLevel() or 1
    glow:SetFrameLevel(level + 30)
    state.glow = glow
    return glow
end

ReleaseGlow = function(state)
    local glow = state and state.glow
    if not glow then return end
    state.glow = nil
    if glow.Hide then glow:Hide() end
    glow._button = nil
    if glow.SetParent then glow:SetParent(UIParent) end
    if #glowPool < GLOW_POOL_LIMIT then
        glowPool[#glowPool + 1] = glow
    elseif glow.SetParent then
        -- Drop the Lua reference; the hidden frame is unparented and can be collected.
        glow:SetParent(nil)
    end
end

-- Backdrop descriptor tables are shared per edge size so restyling does not
-- allocate new tables every time settings or glows refresh.
local glowBackdrops = {}
local function BackdropFor(edgeSize)
    local backdrop = glowBackdrops[edgeSize]
    if not backdrop then
        backdrop = {
            edgeFile = LIGHTSPARK_BORDER,
            edgeSize = edgeSize,
            insets = {
                left = -LIGHTSPARK_INSET,
                right = -LIGHTSPARK_INSET,
                top = -LIGHTSPARK_INSET,
                bottom = -LIGHTSPARK_INSET,
            },
        }
        glowBackdrops[edgeSize] = backdrop
    end
    return backdrop
end

local function StyleGlow(state)
    local glow = state.glow
    if not glow then return end
    local edgeSize = EdgeSizeForGlow(db.glowSize or 3)
    glow._edgeSize = edgeSize
    glow:SetBackdrop(BackdropFor(edgeSize))
    local r, g, b = db.glowR or 1, db.glowG or 0.82, db.glowB or 0.25
    glow:SetBackdropBorderColor(r, g, b, 1)

    -- Whitened gold for the sparkle glints.
    local sr = r + (1 - r) * 0.6
    local sg = g + (1 - g) * 0.6
    local sb = b + (1 - b) * 0.5
    for i = 1, #glow._sparkles do
        glow._sparkles[i].sparkle:SetVertexColor(sr, sg, sb, 1)
    end
end

local function FindActiveButton(unit)
    for _, state in pairs(states) do
        if KindEnabled(state) and SameUnit(StateUnit(state), unit) then
            local frame = state.frame
            local shown = true
            if frame.IsShown then
                local ok, value = pcall(frame.IsShown, frame)
                shown = ok and value or true
            end
            if shown then return frame end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Party / raid / pet button discovery
---------------------------------------------------------------------------
local function IsPetUnitToken(unit)
    if type(unit) ~= "string" or IsSecret(unit) then return false end
    return unit == "pet" or unit:match("^partypet%d+$") ~= nil
        or unit:match("^raidpet%d+$") ~= nil
end

local function IsPetButton(frame)
    if not frame then return false end
    local ok, objectType = pcall(frame.GetObjectType, frame)
    if not ok or objectType ~= "Button" then return false end
    local attrOk, unit = pcall(frame.GetAttribute, frame, "unit")
    return attrOk and IsPetUnitToken(unit)
end

-- GetChildren returns multiple values; pack its pcall result without allocating a closure on
-- every periodic scan. The first element is the pcall success boolean and children follow.
local function PackedChildren(frame)
    local result = { pcall(frame.GetChildren, frame) }
    if not result[1] then return nil end
    return result
end

local function ScanModels(buttonState, seen)
    local root = buttonState.frame
    if not root then return end
    local found = {}
    local depthLimit = 8
    local function Walk(frame, depth)
        if depth > depthLimit then return end
        local children = PackedChildren(frame)
        if not children then return end
        for i = 2, #children do
            local child = children[i]
            -- A party/raid button can contain a Beside Owner pet button. Models
            -- under that pet belong to the pet frame, so its own scan owns them.
            if child ~= root and IsPetButton(child) then
                -- Skip the pet button's subtree.
            else
                local okType, objectType = pcall(child.GetObjectType, child)
                if okType and objectType == "PlayerModel" then
                    local modelState = states[child]
                    if modelState then
                        if modelState.owner and modelState.owner ~= root then
                            local prev = states[modelState.owner]
                            if prev and prev.models then prev.models[child] = nil end
                        end
                        modelState.owner = root
                        modelState.kind = buttonState.kind
                        if seen then seen[child] = true end
                        ApplyState(modelState)
                    else
                        modelState = RegisterTarget(child, root, buttonState.kind, seen)
                    end
                    found[child] = modelState
                end
                Walk(child, depth + 1)
            end
        end
    end
    Walk(root, 0)

    -- Forget 3D models that were removed or recreated inside this button.
    for model, modelState in pairs(buttonState.models) do
        if not found[model] then
            if states[model] == modelState then
                states[model] = nil
                DisconnectState(modelState)
            end
        end
    end
    buttonState.models = found
end

local function AttachButton(button, kind, seen, rescanModels)
    local state = states[button]
    local isNew = state == nil
    if isNew then
        state = {
            frame = button,
            kind = kind,
            models = {},
            setBusy = false,
            boolBusy = false,
        }
        states[button] = state
        if not attached[button] then
            attached[button] = true
            HookSetAlpha(button)
            HookSetAlphaFromBoolean(button)

            button:HookScript("OnAttributeChanged", function(self, name)
                if name ~= "unit" then return end
                local buttonState = states[self]
                if not buttonState then return end
                ApplyState(buttonState)
                for _, modelState in pairs(buttonState.models) do
                    ApplyState(modelState)
                end
                if UpdateGlow then UpdateGlow() end
            end)
        end

        local alpha = PlainGetAlpha(button)
        if alpha ~= nil then
            state.mode = "set"
            state.base = alpha
        else
            state.mode = "bool"
            state.inBase = 1
            state.outBase = SavedOutOfRangeAlpha(kind)
        end
    else
        if state.kind ~= kind then
            state.kind = kind
            for _, modelState in pairs(state.models) do
                modelState.kind = kind
            end
        end
    end

    if isNew or rescanModels then
        ApplyState(state)
        ScanModels(state, seen)
    end
    return state
end

local function IsButton(frame)
    local ok, objectType = pcall(frame.GetObjectType, frame)
    return ok and objectType == "Button"
end

local function AddButton(button, kind, seen, rescanModels)
    if not button or seen[button] then return end
    seen[button] = true
    if states[button] and not rescanModels then return end
    AttachButton(button, kind, seen, rescanModels)
end

local function ScanHeader(header, kind, maxButtons, seen, rescanModels)
    if not header then return end

    local children = PackedChildren(header)
    if children then
        for i = 2, #children do
            local child = children[i]
            if IsButton(child) then
                AddButton(child, kind, seen, rescanModels)
            end
        end
    end

    for i = 1, maxButtons do
        local child = header[i]
        if child and IsButton(child) then
            AddButton(child, kind, seen, rescanModels)
        end
    end
end

-- Finds pet buttons attached beside EUI's party frames: the Beside Owner pet
-- (a child of its owner button) and the self-pet button (a child of the party
-- hider), identified by their pet unit attribute.
local function ScanPetButtonsUnder(root, seen, rescanModels)
    if not root then return end
    local children = PackedChildren(root)
    if not children then return end
    for i = 2, #children do
        local child = children[i]
        if IsPetButton(child) then
            AddButton(child, "pet", seen, rescanModels)
        end
    end
end

local function PruneStates(seen)
    for target, state in pairs(states) do
        if not seen[target] then
            states[target] = nil
            DisconnectState(state)
        end
    end
end

local scanSeen = {}
local scanOwnerRoots = {}

local function Scan(rescanModels)
    local seen = scanSeen
    for key in pairs(seen) do seen[key] = nil end
    ScanHeader(ERFPartyHeader, "party", 5, seen, rescanModels)
    AddButton(ERFPartySelfButton, "party", seen, rescanModels)
    AddButton(ERFPartyRaidSelfButton, "party", seen, rescanModels)

    ScanHeader(ERFFlatHeader, "raid", 40, seen, rescanModels)
    for i = 1, 8 do
        ScanHeader(_G["ERFGroupHeader" .. i], "raid", 5, seen, rescanModels)
    end

    -- Pet frames: EUI's party/raid pet header, Beside Owner pets under party
    -- buttons, the self-pet button beside the party hider, and EUI's own pet
    -- unit frame. All are discovered by their pet unit attributes.
    ScanHeader(_G.ERFPetHeader, "pet", 40, seen, rescanModels)
    local partyHeader = _G.ERFPartyHeader
    if partyHeader and partyHeader.GetParent then
        local ok, parent = pcall(partyHeader.GetParent, partyHeader)
        if ok then ScanPetButtonsUnder(parent, seen, rescanModels) end
    end
    local ownerRoots = scanOwnerRoots
    for i = #ownerRoots, 1, -1 do ownerRoots[i] = nil end
    for _, state in pairs(states) do
        if state.kind == "party" or state.kind == "raid" then
            ownerRoots[#ownerRoots + 1] = state.frame
        end
    end
    for i = 1, #ownerRoots do
        ScanPetButtonsUnder(ownerRoots[i], seen, rescanModels)
    end
    local petFrame = _G.EllesmereUIUnitFrames_Pet
    if petFrame and IsButton(petFrame) then
        AddButton(petFrame, "pet", seen, rescanModels)
    end

    -- Testing target: EUI's player frame gets the cast glow (not the full-health fade).
    local playerFrame = _G.EllesmereUIUnitFrames_Player
    if playerFrame and IsButton(playerFrame) then
        AddButton(playerFrame, "player", seen, rescanModels)
    end

    PruneStates(seen)
    for key in pairs(seen) do seen[key] = nil end
    for i = #ownerRoots, 1, -1 do ownerRoots[i] = nil end

    if activeCastUnit and UpdateGlow then
        UpdateGlow()
    end
end

---------------------------------------------------------------------------
-- Player cast target resolution and glow visibility
---------------------------------------------------------------------------
local function UnitNameIs(unit, name)
    local ok, unitName = pcall(UnitName, unit)
    return ok and IsPlainString(unitName) and unitName == name
end

local function UnitExistsNow(unit)
    local ok, exists = pcall(UnitExists, unit)
    return ok and exists == true
end

-- Returns the matching unit and whether more than one distinct unit shares the
-- name. Frames aliasing the same unit (pet, party1, raid5) count as one unit.
local function NameMatchUnits(name)
    local firstUnit, ambiguous = nil, false
    for _, state in pairs(states) do
        if KindEnabled(state) then
            local unit = StateUnit(state)
            if unit and UnitNameIs(unit, name) then
                if not firstUnit then
                    firstUnit = unit
                elseif not SameUnit(firstUnit, unit) then
                    ambiguous = true
                end
            end
        end
    end
    return firstUnit, ambiguous
end

local function MatchUnitToken(candidate)
    for _, state in pairs(states) do
        if KindEnabled(state) then
            local unit = StateUnit(state)
            if unit and SameUnit(candidate, unit) then
                return unit
            end
        end
    end
    return nil
end

-- Resolves a readable cast-target name. A unique name is kept alongside the
-- concrete unit so its glow follows roster reassignments by name. Party/raid
-- names are effectively unique; pet names are not (warlock pets, for example).
-- When several pets share the name, mouseover/target selects one unit and the
-- name is dropped so the glow cannot spill onto namesakes. If neither identifies
-- it, return nil instead of lighting every pet with that name.
local function ResolveReadableTarget(name)
    local unit, ambiguous = NameMatchUnits(name)
    if unit and not ambiguous then return name, unit end
    if not ambiguous then return nil, nil end

    for _, candidate in ipairs({ "mouseover", "target" }) do
        if UnitExistsNow(candidate) and UnitNameIs(candidate, name) then
            local matched = MatchUnitToken(candidate)
            if matched then return nil, matched end
        end
    end
    return nil, nil
end

-- Returns a unique readable name (when available) and/or a resolved unit token.
-- Every frame for that unit glows even when their unit attributes use different
-- aliases ("player" vs "raid5" vs "party1").
local function ResolveCastTarget(useSpellTargetName)
    if useSpellTargetName and type(UnitSpellTargetName) == "function" then
        local ok, targetName = pcall(UnitSpellTargetName, "player")
        if ok then
            -- During a normal cast, nil means the spell has no unit target
            -- (for example a ground-targeted spell).
            if not targetName then return nil, nil end
            if IsPlainString(targetName) then
                -- A readable target name is authoritative: if it is not one of our
                -- enabled unit frames, do not guess from mouseover/target.
                return ResolveReadableTarget(targetName)
            end
        end
        -- A secret/unreadable target name falls through to mouseover/target.
    end

    -- Secret or unavailable target name (or a channel/empower, which
    -- UnitSpellTargetName does not reliably track): mouseover first for
    -- mouseover macros and click-casting, then the normal target.
    for _, candidate in ipairs({ "mouseover", "target" }) do
        if UnitExistsNow(candidate) then
            local unit = MatchUnitToken(candidate)
            if unit then return nil, unit end
        end
    end
    return nil, nil
end

local function StateMatchesCast(state)
    local unit = StateUnit(state)
    if not unit then return false end
    if activeCastName then
        return UnitNameIs(unit, activeCastName)
    end
    return activeCastUnit ~= nil and SameUnit(unit, activeCastUnit)
end

UpdateGlow = function()
    local active = db.enabled and db.castGlowEnabled and (activeCastName or activeCastUnit)
    for _, state in pairs(states) do
        local shouldShow = active and KindEnabled(state) and StateMatchesCast(state)
        if shouldShow then
            local glow = state.glow
            if not glow then
                glow = AcquireGlow(state)
                if glow then StyleGlow(state) end
            end
            if glow then
                if not glow:IsShown() then
                    glow._startTime = GetTime and GetTime() or 0
                end
                glow:Show()
                AnimateGlow(glow)
            end
        elseif state.glow then
            ReleaseGlow(state)
        end
    end
end

local function BeginCast(unit, castGUID, useSpellTargetName)
    if unit ~= "player" then return end
    previewToken = previewToken + 1
    if not (db.enabled and db.castGlowEnabled) then return end
    activeCastGUID = IsPlainString(castGUID) and castGUID or nil
    activeCastName, activeCastUnit = ResolveCastTarget(useSpellTargetName)
    UpdateGlow()
end

local function EndCast(unit, castGUID)
    if unit ~= "player" then return end
    if activeCastGUID and IsPlainString(castGUID) and castGUID ~= activeCastGUID then
        return
    end
    previewToken = previewToken + 1
    activeCastName = nil
    activeCastUnit = nil
    activeCastGUID = nil
    UpdateGlow()
end

-- Temporary self-cast preview for testing the cast effect without a spell cast.
function ns.PreviewCastGlow(seconds)
    if not (db.enabled and db.castGlowEnabled) then return false end
    if not FindActiveButton("player") then return false end
    seconds = tonumber(seconds) or 4
    previewToken = previewToken + 1
    local token = previewToken
    activeCastName = nil
    activeCastUnit = "player"
    activeCastGUID = nil
    UpdateGlow()
    if C_Timer and C_Timer.After then
        C_Timer.After(seconds, function()
            if previewToken ~= token then return end
            activeCastName = nil
            activeCastUnit = nil
            activeCastGUID = nil
            UpdateGlow()
        end)
    end
    return true
end

---------------------------------------------------------------------------
-- Refresh / events / ticker
---------------------------------------------------------------------------
local function Refresh()
    ClearCurves()
    if db.enabled then
        Scan(true)
    end
    for _, state in pairs(states) do
        ApplyState(state)
    end
    for _, state in pairs(states) do
        if state.glow then
            StyleGlow(state)
        end
    end
    UpdateGlow()
end

local function UpdateUnit(unit)
    if not db.enabled or type(unit) ~= "string" then return end
    for _, state in pairs(states) do
        if state.mode and SameUnit(StateUnit(state), unit) then
            ApplyState(state)
        end
    end
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("UNIT_HEALTH")
eventFrame:RegisterEvent("UNIT_MAXHEALTH")
eventFrame:RegisterEvent("UNIT_HEAL_PREDICTION")
eventFrame:RegisterEvent("UNIT_SPELLCAST_START")
eventFrame:RegisterEvent("UNIT_SPELLCAST_STOP")
eventFrame:RegisterEvent("UNIT_SPELLCAST_FAILED")
eventFrame:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
eventFrame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
eventFrame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
eventFrame:RegisterEvent("UNIT_SPELLCAST_EMPOWER_START")
eventFrame:RegisterEvent("UNIT_SPELLCAST_EMPOWER_STOP")

local ticker
local function StartTicker()
    if ticker or not C_Timer or not C_Timer.NewTicker then return end
    ticker = C_Timer.NewTicker(2, function()
        -- Light scan: attach newly created buttons and prune stale states. Existing
        -- buttons keep their glow styling and 3D models; full rescans happen on
        -- roster/refresh events.
        if db.enabled then Scan(false) end
    end)
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_HEAL_PREDICTION" then
        UpdateUnit(arg1)
    elseif event == "UNIT_SPELLCAST_START" then
        BeginCast(arg1, arg2, true)
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_EMPOWER_START" then
        BeginCast(arg1, arg2, false)
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_CHANNEL_STOP"
        or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        EndCast(arg1, arg2)
    elseif event == "ADDON_LOADED" then
        if type(arg1) == "string" and (arg1 == "EllesmereUI" or arg1 == "EllesmereUIRaidFrames") then
            if db.enabled then Scan(true) end
        end
    elseif event == "PLAYER_LOGIN" then
        if db.enabled then Scan(true) end
        StartTicker()
    elseif event == "PLAYER_ENTERING_WORLD" then
        activeCastName = nil
        activeCastUnit = nil
        activeCastGUID = nil
        UpdateGlow()
        if db.enabled then Scan(true) end
    else
        if db.enabled then Scan(true) end
    end
end)

ns.Refresh = Refresh
ns.Scan = Scan

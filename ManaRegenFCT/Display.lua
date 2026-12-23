local _, pack = ...
local ns = pack.ManaRegenFCT
if not ns then ns = {}; pack.ManaRegenFCT = ns end

local fallbackFrame
local fallbackPool = {}
local fallbackActive = {}
local zeroProbe

local ICON_SIZE = 18
local ICON_GAP = 4
local STACK_STEP = 22
local STACK_MAX = 6
local DEFAULT_FONT_SIZE = 20
local DEFAULT_DURATION = 1.6
local MIN_FONT_SIZE = 10
local MAX_FONT_SIZE = 48
local MIN_DURATION = 0.5
local MAX_DURATION = 5.0
local FADE_HOLD = 0.65
local TEXT_WHITEN = 0.6
local fallbackFontPath

local function FormatNumber(value)
    local number = math.floor((tonumber(value) or 0) + 0.5)
    if _G.BreakUpLargeNumbers then
        local ok, text = pcall(_G.BreakUpLargeNumbers, number)
        if ok and text then
            return text
        end
    end
    return tostring(number)
end
ns.FormatNumber = FormatNumber

-- C-side formatter: accepts a secret number without doing Lua math on it.
local function FormatAmount(value)
    if _G.BreakUpLargeNumbers then
        local ok, text = pcall(_G.BreakUpLargeNumbers, value)
        if ok and text then
            return text
        end
    end
    return value
end
ns.FormatAmount = FormatAmount

local function ManaColor()
    local color = _G.PowerBarColor and _G.PowerBarColor.MANA
    if type(color) == "table" then
        return color.r or color[1] or 0.1, color.g or color[2] or 0.1, color.b or color[3] or 1
    end
    return 0.1, 0.1, 1
end
ns.ManaColor = ManaColor

local function LookSettings()
    local db = ns.db
    local look = (db and db.look) or {}
    local size = tonumber(look.size) or DEFAULT_FONT_SIZE
    size = math.max(MIN_FONT_SIZE, math.min(MAX_FONT_SIZE, size))
    local duration = tonumber(look.duration) or DEFAULT_DURATION
    duration = math.max(MIN_DURATION, math.min(MAX_DURATION, duration))
    return size, look.outline ~= false, duration
end

local function ReadableColor(red, green, blue)
    return red + (1 - red) * TEXT_WHITEN, green + (1 - green) * TEXT_WHITEN, blue + (1 - blue) * TEXT_WHITEN
end

local function ApplyTextStyle(fontString)
    local size, outline = LookSettings()
    if not fallbackFontPath then
        local ok, path = pcall(fontString.GetFont, fontString)
        if ok and type(path) == "string" and path ~= "" then
            fallbackFontPath = path
        end
    end
    if fallbackFontPath then
        local flags = outline and "OUTLINE" or ""
        local ok = pcall(fontString.SetFont, fontString, fallbackFontPath, size, flags)
        if not ok then
            pcall(fontString.SetFont, fontString, fallbackFontPath, size)
        end
    end
    pcall(fontString.SetShadowColor, fontString, 0, 0, 0, 1)
    pcall(fontString.SetShadowOffset, fontString, 1, -1)
end

-- Secret-safe zero test. A secret amount is never compared or converted.
function ns.IsZeroAmount(value)
    if not ns.IsSecret(value) then
        return (tonumber(value) or 0) == 0
    end

    local EUI = _G.EllesmereUI
    if EUI and EUI.IsZeroValue then
        local ok, isZero = pcall(EUI.IsZeroValue, value)
        if ok then
            return isZero and true or false
        end
    end

    if _G.C_StringUtil and _G.C_StringUtil.TruncateWhenZero then
        if not zeroProbe then
            local holder = CreateFrame("Frame")
            holder:Hide()
            zeroProbe = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        end
        local ok = pcall(zeroProbe.SetText, zeroProbe, _G.C_StringUtil.TruncateWhenZero(value))
        if ok then
            local okText, text = pcall(zeroProbe.GetText, zeroProbe)
            if okText then
                return not text
            end
        end
    end

    return false
end

function ns.PowerLabel(token)
    if type(token) == "string" and not ns.IsSecret(token) and token ~= "" then
        local name = _G[token]
        if type(name) == "string" then
            return name
        end
    end
    return nil
end

-- Read-only on purpose. Blizzard's CombatText frame must never be written to
-- from here: doing so taints it, its secret-value comparisons then throw, and
-- every throw leaks a font string from its 20-slot pool until all FCT text
-- stops until a reload.
function ns.BlizzardFCTVisible()
    local frame = _G.CombatText
    if not frame or type(frame.IsVisible) ~= "function" then
        return false
    end
    local ok, visible = pcall(frame.IsVisible, frame)
    return ok and visible and true or false
end

local function IsFrameShown(frame)
    if not frame or type(frame.IsVisible) ~= "function" then
        return false
    end
    local ok, shown = pcall(frame.IsVisible, frame)
    return ok and shown and true or false
end

local function HasGeometry(frame)
    if not frame or type(frame.GetLeft) ~= "function" then
        return false
    end
    local ok, left = pcall(frame.GetLeft, frame)
    return ok and left ~= nil
end

-- Resolve the text anchor beside the active Ellesmere raid/party frame.
-- Read-only against their frames; those containers are non-secure.
function ns.ResolveAnchor()
    local db = ns.db
    local layout = (db and db.layout) or {}
    local side = layout.side or "left"
    local gap = tonumber(layout.gap) or 20
    local y = tonumber(layout.y) or 0

    -- Public frame globals only. Do not read EllesmereUI internals.
    local party = rawget(_G, "ERFPartyHeader")
    local selfButton = rawget(_G, "ERFPartySelfButton")
    local raid = rawget(_G, "EllesmereUIRaidFrameContainer")

    local frame
    if IsFrameShown(party) then
        frame = party
    elseif IsFrameShown(selfButton) then
        frame = selfButton
    elseif IsFrameShown(raid) then
        frame = raid
    elseif _G.IsInRaid and _G.IsInRaid() then
        frame = raid or party or selfButton
    else
        frame = party or selfButton or raid
    end

    if HasGeometry(frame) then
        if side == "right" then
            return frame, "LEFT", "RIGHT", gap, y, "elllesmere-right"
        end
        return frame, "RIGHT", "LEFT", -gap, y, "elllesmere-left"
    end

    local point = layout.fallbackPoint or "CENTER"
    local relative = layout.fallbackRelativePoint or point
    local x = tonumber(layout.fallbackX) or -520
    local fallbackY = tonumber(layout.fallbackY) or 30
    return UIParent, point, relative, x, fallbackY, "fallback"
end

function ns.DescribeAnchor()
    local frame, point, relativePoint, x, y, kind = ns.ResolveAnchor()
    local frameName = kind
    if kind == "elllesmere-left" then
        frameName = "Ellesmere raid/party (left)"
    elseif kind == "elllesmere-right" then
        frameName = "Ellesmere raid/party (right)"
    end
    return ("anchor=%s point=%s rel=%s x=%.0f y=%.0f"):format(frameName, tostring(point), tostring(relativePoint), x, y)
end

local function CreateFallbackMessage()
    local fontString = fallbackFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fontString:SetShadowOffset(1, -1)

    local icon = fallbackFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("RIGHT", fontString, "LEFT", -ICON_GAP, 0)
    icon:Hide()

    local glow = fallbackFrame:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
    glow:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
    glow:SetColorTexture(1, 0.82, 0, 0.85)
    glow:Hide()

    fontString.icon = icon
    fontString.glow = glow
    return fontString
end

local function HideMessage(fontString)
    fontString:Hide()
    if fontString.icon then
        fontString.icon:Hide()
    end
    if fontString.glow then
        fontString.glow:Hide()
    end
end

local function SetupFallback()
    if fallbackFrame then
        return
    end
    fallbackFrame = CreateFrame("Frame", nil, UIParent)
    fallbackFrame:SetAllPoints(UIParent)
    fallbackFrame:SetFrameStrata("HIGH")
    fallbackFrame:SetScript("OnUpdate", function(_, elapsed)
        for index = #fallbackActive, 1, -1 do
            local item = fallbackActive[index]
            item.elapsed = item.elapsed + elapsed
            local progress = item.elapsed / item.duration
            if progress >= 1 then
                HideMessage(item.fontString)
                fallbackPool[#fallbackPool + 1] = item.fontString
                table.remove(fallbackActive, index)
            else
                item.fontString:ClearAllPoints()
                item.fontString:SetPoint(
                    item.point,
                    item.anchorFrame,
                    item.relativePoint,
                    item.offsetX,
                    item.baseY + item.rise * progress
                )
                local alpha
                if progress <= FADE_HOLD then
                    alpha = 1
                else
                    alpha = (1 - progress) / (1 - FADE_HOLD)
                end
                item.fontString:SetAlpha(alpha)
                if item.fontString.icon then
                    item.fontString.icon:SetAlpha(alpha)
                end
                if item.fontString.glow and item.fontString.glow:IsShown() then
                    item.fontString.glow:SetAlpha(0.85 * alpha)
                end
            end
        end
    end)
end

local function SetIcon(fontString, icon, glow, point)
    local iconSide = (point == "LEFT") and "right" or "left"
    fontString.icon:ClearAllPoints()
    fontString.glow:ClearAllPoints()
    if iconSide == "left" then
        fontString.icon:SetPoint("RIGHT", fontString, "LEFT", -ICON_GAP, 0)
    else
        fontString.icon:SetPoint("LEFT", fontString, "RIGHT", ICON_GAP, 0)
    end
    fontString.glow:SetPoint("TOPLEFT", fontString.icon, "TOPLEFT", -2, 2)
    fontString.glow:SetPoint("BOTTOMRIGHT", fontString.icon, "BOTTOMRIGHT", 2, -2)

    if icon then
        local ok = pcall(fontString.icon.SetTexture, fontString.icon, icon)
        if not ok and ns.icons and ns.icons.generic and icon ~= ns.icons.generic then
            ok = pcall(fontString.icon.SetTexture, fontString.icon, ns.icons.generic)
        end
        if ok then
            fontString.icon:SetAlpha(1)
            fontString.icon:Show()
        else
            fontString.icon:Hide()
        end
    else
        fontString.icon:Hide()
    end

    if glow and fontString.icon:IsShown() then
        fontString.glow:SetAlpha(0.85)
        fontString.glow:Show()
    else
        fontString.glow:Hide()
    end
end

local function EmitFallback(setText, icon, glow)
    SetupFallback()
    local fontString = table.remove(fallbackPool)
    if not fontString then
        fontString = CreateFallbackMessage()
    end

    ApplyTextStyle(fontString)
    local red, green, blue = ReadableColor(ManaColor())
    fontString:SetTextColor(red, green, blue)
    fontString:SetAlpha(1)

    local ok = pcall(setText, fontString)
    if not ok then
        HideMessage(fontString)
        fallbackPool[#fallbackPool + 1] = fontString
        return
    end

    local db = ns.db
    if db and db.icons == false then
        icon = nil
    end
    if db and db.icons5sr == false then
        glow = false
    end

    local anchorFrame, point, relativePoint, offsetX, baseY = ns.ResolveAnchor()
    SetIcon(fontString, icon, glow, point)

    local layout = (db and db.layout) or {}
    local rise = tonumber(layout.rise) or 140
    local _, _, duration = LookSettings()

    local stack = 0
    for _, item in ipairs(fallbackActive) do
        local progress = item.elapsed / item.duration
        if progress < 0.35 then
            stack = stack + STACK_STEP
            if stack >= STACK_STEP * STACK_MAX then
                break
            end
        end
    end
    baseY = baseY - stack

    fontString:ClearAllPoints()
    fontString:SetPoint(point, anchorFrame, relativePoint, offsetX, baseY)
    fontString:Show()

    fallbackActive[#fallbackActive + 1] = {
        fontString = fontString,
        elapsed = 0,
        duration = duration,
        rise = rise,
        point = point,
        relativePoint = relativePoint,
        anchorFrame = anchorFrame,
        offsetX = offsetX,
        baseY = baseY,
    }
end

local function FallbackShow(text, icon, glow)
    EmitFallback(function(fontString)
        fontString:SetText(text)
    end, icon, glow)
end

local function FallbackShowFormatted(value, label, icon, glow)
    EmitFallback(function(fontString)
        if label then
            fontString:SetFormattedText("+%s %s", value, label)
        else
            fontString:SetFormattedText("+%s", value)
        end
    end, icon, glow)
end

function ns.Show(amount, text, force, icon, glow)
    local db = ns.db
    if not force and not (db and db.enabled and db.custom) then
        return
    end

    if type(text) ~= "string" then
        local manaName = _G.MANA or "Mana"
        text = "+" .. FormatNumber(amount) .. ((db and db.showToken) and (" " .. manaName) or "")
    end

    FallbackShow(text, icon, glow)
end

-- Shows a power gain whose amount may be secret. Secret values only ever reach
-- a C-side formatter and a FontString setter, never Lua arithmetic.
function ns.ShowSecretAmount(amount, label, icon, glow)
    local db = ns.db
    if not (db and db.enabled and db.custom) then
        return
    end

    if not ns.IsSecret(amount) then
        local number = tonumber(amount) or 0
        if number <= 0 then
            return
        end
    end

    FallbackShowFormatted(FormatAmount(amount), label, icon, glow)
end

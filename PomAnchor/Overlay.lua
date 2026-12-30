-- PoM Anchor - Core: client-drawn aura containers and the two visual styles
-- Badges are click-through markers. The Mirror's slot carries a hover-only unit button so a
-- healer's own mouseover key can act on the current holder; it has no cast/click action attached.
local ns = _G.PomAnchor

local O = {}
ns.Overlay = O

O.BADGE = 18
O.GAP = 2
O.OTHER_SLOTS = 3
O.MIRROR_W = 156
O.MIRROR_H = 30
O.MIRROR_ICON = 24

O.OWN_ACCENT = { 1.00, 0.82, 0.25 }
O.OTHER_ACCENT = { 0.25, 0.80, 0.93 }
O.OWN_BG = { 0.16, 0.12, 0.03, 0.92 }
O.OTHER_BG = { 0.04, 0.12, 0.16, 0.92 }
O.MIRROR_BG = { 0.06, 0.07, 0.09, 1.00 } -- opaque so the placeholder behind an active slot cannot bleed through

local floor = math.floor

local function ensureFont(fs, size, outline)
	if not fs then return end
	local font = (STANDARD_TEXT_FONT and STANDARD_TEXT_FONT ~= "" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
	local ok = pcall(fs.SetFont, fs, font, size or 10, outline or "OUTLINE")
	if ok then
		local okGet, got = pcall(fs.GetFont, fs)
		if okGet and got ~= nil then return end
	end
	if fs.SetFontObject and _G.GameFontNormalSmall then
		pcall(fs.SetFontObject, fs, _G.GameFontNormalSmall)
	end
end

local function wire(button, method, ...)
	local fn = button[method]
	if type(fn) ~= "function" then return false end
	local ok = pcall(fn, button, ...)
	return ok
end

function O.MoveOff(frame)
	if not frame then return end
	if frame.EnableMouse then pcall(frame.EnableMouse, frame, false) end
	if frame.SetMouseMotionEnabled then pcall(frame.SetMouseMotionEnabled, frame, false) end
	if frame.SetMouseClickEnabled then pcall(frame.SetMouseClickEnabled, frame, false) end
end

local function edges(parent, layer, target)
	local t = {}
	for i = 1, 4 do t[i] = parent:CreateTexture(nil, layer) end
	target = target or parent
	t[1]:SetPoint("TOPLEFT", target, "TOPLEFT"); t[1]:SetPoint("TOPRIGHT", target, "TOPRIGHT"); t[1]:SetHeight(1)
	t[2]:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT"); t[2]:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT"); t[2]:SetHeight(1)
	t[3]:SetPoint("TOPLEFT", target, "TOPLEFT"); t[3]:SetPoint("BOTTOMLEFT", target, "BOTTOMLEFT"); t[3]:SetWidth(1)
	t[4]:SetPoint("TOPRIGHT", target, "TOPRIGHT"); t[4]:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT"); t[4]:SetWidth(1)
	return t
end

local function setEdgeColor(edgeList, r, g, b, a)
	if not edgeList then return end
	for _, tex in ipairs(edgeList) do
		if tex and tex.SetColorTexture then pcall(tex.SetColorTexture, tex, r, g, b, a or 1) end
	end
end

local WHITE_EDGE = "Interface\\Buttons\\WHITE8X8"

local function supportsBackdrop(frame)
	return frame ~= nil
		and type(frame.SetBackdrop) == "function"
		and type(frame.SetBackdropBorderColor) == "function"
end

-- Border-only backdrop using the client's white edge texture. Returns false when the frame was
-- created without BackdropTemplate so callers can keep the texture-edge fallback on old clients.
local function setBackdropBorder(frame, edgeSize, r, g, b, a)
	if not supportsBackdrop(frame) then return false end
	local ok = pcall(frame.SetBackdrop, frame, {
		edgeFile = WHITE_EDGE,
		edgeSize = edgeSize,
		insets = { left = 0, right = 0, top = 0, bottom = 0 },
	})
	if not ok then return false end
	pcall(frame.SetBackdropBorderColor, frame, r, g, b, a or 1)
	return true
end

O.WHITE_EDGE = WHITE_EDGE
O.SupportsBackdrop = supportsBackdrop
O.SetBackdropBorder = setBackdropBorder

local function placeSlot(parent, button, x, y, w, h)
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	button:SetSize(w, h)
end

local function newSwipe(button, target, hideNumbers)
	local ok, cd = pcall(CreateFrame, "Cooldown", nil, button, "CooldownFrameTemplate")
	if not ok or not cd then return nil end
	O.MoveOff(cd)
	pcall(cd.SetAllPoints, cd, target)
	if cd.SetDrawEdge then pcall(cd.SetDrawEdge, cd, false) end
	if hideNumbers and cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, true) end
	return cd
end

local function newCount(parent, size, point, relPoint, x, y, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	ensureFont(fs, size, "OUTLINE")
	fs:SetPoint(point, parent, relPoint, x, y)
	if fs.SetJustifyH then fs:SetJustifyH(justify or "RIGHT") end
	if fs.SetTextColor then fs:SetTextColor(1, 1, 1, 1) end
	if fs.SetShadowOffset then pcall(fs.SetShadowOffset, fs, 1, -1) end
	if fs.SetWordWrap then fs:SetWordWrap(fs, false) end
	return fs
end

---------------------------------------------------------------------------
-- Badge style: used for every on-frame / PoM Board marker. Entirely click-through.
---------------------------------------------------------------------------
function O.BuildBadge(container, b, idx, opts)
	ns.MarkOwned(b, "slot")
	local S = O.BADGE
	local GAP = O.GAP
	placeSlot(container, b, (idx - 1) * (S + GAP), 0, S, S)
	O.MoveOff(b) -- markers never take a click, wheel or modifier from the frame underneath

	local own = opts.kind == "own" or opts.kind == "mirror"
	local accent = own and O.OWN_ACCENT or O.OTHER_ACCENT
	local bg = own and O.OWN_BG or O.OTHER_BG

	b.pomBg = b:CreateTexture(nil, "BACKGROUND")
	b.pomBg:SetAllPoints(b)
	b.pomBg:SetColorTexture(bg[1], bg[2], bg[3], bg[4])
	b.pomAccent = { accent[1], accent[2], accent[3] }
	if setBackdropBorder(b, 1, accent[1], accent[2], accent[3], 1) then
		b.pomBackdrop = true
	else
		b.pomEdges = edges(b, "BORDER")
		setEdgeColor(b.pomEdges, accent[1], accent[2], accent[3], 1)
	end

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
	if icon.SetTexCoord then pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92) end
	if icon.SetTexture then pcall(icon.SetTexture, icon, ns.Spells.icon or ns.Spells.FALLBACK_ICON) end
	b.pomIcon = icon
	wire(b, "SetIcon", icon)

	local cd = newSwipe(b, icon, true)
	if cd then
		b.pomSwipe = cd
		if not wire(b, "SetDurationCooldown", cd) then pcall(cd.Hide, cd) end
	end

	local count = newCount(b, math.max(9, floor(S * 0.52)), "TOPRIGHT", "TOPRIGHT", -2, -1, "RIGHT")
	b.pomCount = count
	wire(b, "SetApplicationCount", count)

	function b.pomSetAccent(r, g, bl)
		b.pomAccent = { r, g, bl }
		if b.pomBackdrop then
			pcall(b.SetBackdropBorderColor, b, r, g, bl, 1)
		else
			setEdgeColor(b.pomEdges, r, g, bl, 1)
		end
	end
end

---------------------------------------------------------------------------
-- Mirror style: wide slot with icon, holder name, charges, swipe and a hover-only unit proxy.
---------------------------------------------------------------------------
local function mirrorNameText(button, unit)
	local name = ns.UnitName(unit)
	if button.pomName then
		-- The unit token is only a last-resort placeholder; once the roster is readable the real
		-- name replaces it. (Showing "raid3" on a live Mirror is a name-update bug, not a name.)
		if button.pomName.SetText then pcall(button.pomName.SetText, button.pomName, name or "") end
		local _, class = pcall(UnitClass, unit)
		local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		if c and button.pomName.SetTextColor then
			pcall(button.pomName.SetTextColor, button.pomName, c.r or 1, c.g or 1, c.b or 1, 1)
		end
	end
end
O.SetMirrorName = mirrorNameText

function O.BuildMirror(container, b, idx, opts)
	ns.MarkOwned(b, "slot")
	local W, H, ICON = O.MIRROR_W, O.MIRROR_H, O.MIRROR_ICON
	placeSlot(container, b, 0, 0, W, H)
	O.MoveOff(b)

	b.pomBg = b:CreateTexture(nil, "BACKGROUND")
	b.pomBg:SetAllPoints(b)
	b.pomBg:SetColorTexture(O.MIRROR_BG[1], O.MIRROR_BG[2], O.MIRROR_BG[3], O.MIRROR_BG[4])
	if setBackdropBorder(b, 1, O.OWN_ACCENT[1], O.OWN_ACCENT[2], O.OWN_ACCENT[3], 1) then
		b.pomBackdrop = true
	else
		b.pomEdges = edges(b, "BORDER")
		setEdgeColor(b.pomEdges, O.OWN_ACCENT[1], O.OWN_ACCENT[2], O.OWN_ACCENT[3], 1)
	end

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -3)
	icon:SetSize(ICON, ICON)
	if icon.SetTexCoord then pcall(icon.SetTexCoord, icon, 0.08, 0.92, 0.08, 0.92) end
	if icon.SetTexture then pcall(icon.SetTexture, icon, ns.Spells.icon or ns.Spells.FALLBACK_ICON) end
	b.pomIcon = icon
	wire(b, "SetIcon", icon)

	local cd = newSwipe(b, icon, true)
	if cd then
		b.pomSwipe = cd
		if not wire(b, "SetDurationCooldown", cd) then pcall(cd.Hide, cd) end
	end

	local name = b:CreateFontString(nil, "OVERLAY")
	ensureFont(name, 11, "OUTLINE")
	name:SetPoint("TOPLEFT", b, "TOPLEFT", 4 + ICON + 6, -4)
	name:SetPoint("RIGHT", b, "RIGHT", -24, 0)
	if name.SetJustifyH then name:SetJustifyH("LEFT") end
	if name.SetWordWrap then name:SetWordWrap(name, false) end
	if name.SetTextColor then name:SetTextColor(1, 1, 1, 1) end
	if name.SetShadowOffset then pcall(name.SetShadowOffset, name, 1, -1) end
	b.pomName = name
	mirrorNameText(b, container.pomUnit)

	local count = newCount(b, 12, "TOPRIGHT", "TOPRIGHT", -5, -5, "RIGHT")
	b.pomCount = count
	wire(b, "SetApplicationCount", count)

	-- The Mirror is display only: no unit attribute, no click registration, no mouse input.
	b.pomHover = nil
end

---------------------------------------------------------------------------
-- Gold outline style: full-frame, border-only, purely visual and click-through.
-- Used on an own-PoM AuraContainer anchored over the holder's real unit button.
---------------------------------------------------------------------------
local function outlineEdges(parent, layer, thickness, r, g, bl, a, grow)
	local t = {}
	for i = 1, 4 do t[i] = parent:CreateTexture(nil, layer) end
	local ov = grow or 0
	t[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", -ov, ov); t[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", ov, ov); t[1]:SetHeight(thickness)
	t[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -ov, -ov); t[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", ov, -ov); t[2]:SetHeight(thickness)
	t[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", -ov, ov); t[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -ov, -ov); t[3]:SetWidth(thickness)
	t[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", ov, ov); t[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", ov, -ov); t[4]:SetWidth(thickness)
	setEdgeColor(t, r, g, bl, a)
	return t
end

local function perimeterPos(d, w, h)
	local P = 2 * (w + h)
	d = d % P
	if d < 0 then d = d + P end
	if d <= w then return d, 0 end
	if d <= w + h then return w, d - w end
	if d <= 2 * w + h then return w - (d - (w + h)), h end
	return 0, h - (d - (2 * w + h))
end

local SPARKLE_SPECS = {
	{ s = 0 / 6, dir = 1, dur = 4.6, size = 11, inDur = 1.0, outDur = 0.8 },
	{ s = 1 / 6, dir = 1, dur = 5.8, size = 9,  inDur = 0.8, outDur = 1.2 },
	{ s = 2 / 6, dir = -1, dur = 4.2, size = 12, inDur = 1.3, outDur = 0.7 },
	{ s = 3 / 6, dir = 1, dur = 6.4, size = 10, inDur = 0.9, outDur = 1.0 },
	{ s = 4 / 6, dir = -1, dur = 5.2, size = 8,  inDur = 0.7, outDur = 1.4 },
	{ s = 5 / 6, dir = 1, dur = 4.9, size = 11, inDur = 1.2, outDur = 0.9 },
}

local function smooth01(t)
	if t <= 0 then return 0 end
	if t >= 1 then return 1 end
	return t * t * (3 - 2 * t)
end

-- Animation groups cost two groups plus roughly 8 animation objects per star (hundreds of objects
-- per raid). One OnUpdate on the awarded outline slot only runs while the slot is shown, and moves
-- the six textures directly, keeping the same orbit and twinkle with far fewer UI objects.
local function updateSparkles(b, elapsed)
	if not b.pomSparkleOn or not b.pomSparkles then return end
	if b.IsShown and not b:IsShown() then return end
	local t = (b.pomSparkleTime or 0) + (elapsed or 0)
	b.pomSparkleTime = t
	local w, h = b.pomOrbitW or 80, b.pomOrbitH or 36
	local P = 2 * (w + h)
	for _, sp in ipairs(b.pomSparkles) do
		local dist = (sp.start + sp.dir * (t / sp.dur) * P) % P
		local x, y = perimeterPos(dist, w, h)
		local tex = sp.tex
		if tex then
			if tex.ClearAllPoints then pcall(tex.ClearAllPoints, tex) end
			if tex.SetPoint then pcall(tex.SetPoint, tex, "CENTER", b, "TOPLEFT", x, -y) end
			local cycle = sp.inDur + sp.outDur
			local phase = (t % cycle) / cycle
			local fadeIn = sp.inDur / cycle
			local alpha
			if phase < fadeIn then
				alpha = smooth01(phase / fadeIn)
			else
				alpha = 1 - smooth01((phase - fadeIn) / (1 - fadeIn))
			end
			if tex.SetAlpha then pcall(tex.SetAlpha, tex, alpha) end
		end
	end
end

local function makeSparkle(button, w, h, spec)
	local ok, tex = pcall(button.CreateTexture, button, nil, "OVERLAY")
	if not ok or not tex then return nil end
	pcall(tex.SetDrawLayer, tex, "OVERLAY", 7)
	tex:SetSize(spec.size, spec.size)
	pcall(tex.SetTexture, tex, "Interface\\Cooldown\\star4")
	if tex.SetBlendMode then pcall(tex.SetBlendMode, tex, "ADD") end
	if tex.SetVertexColor then pcall(tex.SetVertexColor, tex, 1, 0.90, 0.55, 1) end
	if tex.SetAlpha then pcall(tex.SetAlpha, tex, 0) end
	local start = spec.s * 2 * (w + h)
	local sx, sy = perimeterPos(start, w, h)
	if tex.SetPoint then pcall(tex.SetPoint, tex, "CENTER", button, "TOPLEFT", sx, -sy) end
	return {
		tex = tex, s = spec.s, start = start, dir = spec.dir,
		dur = spec.dur, inDur = spec.inDur, outDur = spec.outDur,
	}
end

local function applySparkles(b, enabled)
	if enabled and not b.pomSparkles then
		local w, h = b.pomOrbitW or 80, b.pomOrbitH or 36
		local list = {}
		for _, spec in ipairs(SPARKLE_SPECS) do
			local okS, entry = pcall(makeSparkle, b, w, h, spec)
			if okS and entry then list[#list + 1] = entry end
		end
		b.pomSparkles = list
	end
	b.pomSparkleOn = enabled and true or false
	b.pomSparkleTime = b.pomSparkleTime or 0
	for _, sp in ipairs(b.pomSparkles or {}) do
		if sp.tex and sp.tex.SetShown then pcall(sp.tex.SetShown, sp.tex, enabled) end
	end
	if b.SetScript then
		pcall(b.SetScript, b, "OnUpdate", enabled and updateSparkles or nil)
	end
	if enabled then updateSparkles(b, 0) end
end

function O.BuildOutline(container, b, idx, opts)
	ns.MarkOwned(b, "outlineSlot")
	O.MoveOff(b)
	if b.SetAllPoints then pcall(b.SetAllPoints, b, container) end
	local r, g, bl = O.OWN_ACCENT[1], O.OWN_ACCENT[2], O.OWN_ACCENT[3]
	-- Outer soft glow band and crisp inner 2px border. Prefer frame backdrops (no extra texture
	-- regions); fall back to the old edge textures if the AuraButton lacks BackdropTemplate.
	if setBackdropBorder(b, 2, r, g, bl, 1) then
		b.pomBackdrop = true
	else
		b.pomEdges = outlineEdges(b, "OVERLAY", 2, r, g, bl, 1, 0)
	end
	local glowFrame
	if supportsBackdrop(b) then
		local okG, f = pcall(CreateFrame, "Frame", nil, b, "BackdropTemplate")
		if okG and f and supportsBackdrop(f) then
			f:SetPoint("TOPLEFT", b, "TOPLEFT", -2, 2)
			f:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, -2)
			if setBackdropBorder(f, 5, r, g, bl, 0.24) then
				glowFrame = f
				b.pomGlowFrame = f
			end
		end
	end
	if not glowFrame then
		b.pomGlow = outlineEdges(b, "BACKGROUND", 5, r, g, bl, 0.24, 2)
	end

	local startOn = opts.sparkle ~= false
	local fw = tonumber(opts.width) or 0
	local fh = tonumber(opts.height) or 0
	if fw <= 0 or fh <= 0 then
		local okW, cw = pcall(container.GetWidth, container)
		local okH, ch = pcall(container.GetHeight, container)
		if okW and type(cw) == "number" and cw > 0 then fw = cw end
		if okH and type(ch) == "number" and ch > 0 then fh = ch end
	end
	if fw <= 0 then fw = 80 end
	if fh <= 0 then fh = 36 end
	fw, fh = math.max(fw, 4), math.max(fh, 4)
	b.pomOrbitW, b.pomOrbitH = fw, fh
	b.pomSparkles = nil
	b.pomSparkleOn = false
	if startOn then applySparkles(b, true) end
end

-- Target frames can change size when the player resizes/repositions EllesmereUI raid frames
-- or changes UI scale. Reuse the existing AuraContainer and just update the orbit dimensions
-- instead of retiring and rebuilding the whole container and its textures.
function O.ResizeOutline(c, w, h)
	if not c or not c.pomButtons then return end
	w = math.max(tonumber(w) or 0, 4)
	h = math.max(tonumber(h) or 0, 4)
	for _, b in ipairs(c.pomButtons) do
		if b then
			b.pomOrbitW, b.pomOrbitH = w, h
			if b.pomSparkles then
				for _, sp in ipairs(b.pomSparkles) do
					sp.start = (sp.s or 0) * 2 * (w + h)
				end
				if b.pomSparkleOn then updateSparkles(b, 0) end
			end
		end
	end
end

function O.SetOutlineSparkle(c, enabled)
	if not c or not c.pomButtons then return end
	enabled = enabled ~= false
	for _, b in ipairs(c.pomButtons) do
		if b and (b.pomSparkleOn ~= enabled or (enabled and not b.pomSparkles)) then
			applySparkles(b, enabled)
		end
	end
end

---------------------------------------------------------------------------
-- AuraContainer lifecycle
---------------------------------------------------------------------------
function O.NewContainer(opts)
	if type(CreateFrame) ~= "function" then return nil, "CreateFrame unavailable" end
	if type(_G.AuraContainerSortMethod) ~= "table" then
		return nil, "this client does not provide AuraContainer frames"
	end
	local slotCount = tonumber(opts.slotCount) or 1
	-- Group containers use the plain client template (the client's flow layout owns the frames);
	-- single-slot containers add DisableUntrustedLayoutScriptsTemplate because we anchor the slot.
	local template = slotCount > 1 and "CustomAuraContainerTemplate"
		or "CustomAuraContainerTemplate, DisableUntrustedLayoutScriptsTemplate"
	local ok, c = pcall(CreateFrame, "AuraContainer", nil, opts.parent, template)
	if not ok or type(c) ~= "table" then return nil, ok and "CreateFrame returned nothing" or c end
	ns.MarkOwned(c, "container")
	c.pomUnit = opts.unit
	c.pomKind = opts.kind
	c.pomSlotKeys = {}
	c.pomButtons = {}
	c.pomSlotsCreated = 0
	c.pomMode = "slots"
	c.pomEnabled = true
	c.pomCandidateGeneration = ns.Spells.filterGeneration
	O.MoveOff(c)

	local sortMethods, sortDirections = _G.AuraContainerSortMethod, _G.AuraContainerSortDirection
	local setupOK, err = pcall(function()
		c:Hide()
		c:SetAllPoints(opts.parent)
		c:SetUnit(opts.unit)
		if c.SetEnabled then c:SetEnabled(true) end
		c:Show()

		local function initSlot(button)
			c.pomSlotsCreated = c.pomSlotsCreated + 1
			local index = c.pomSlotsCreated
			c.pomButtons[index] = button
			local fine, why = pcall(opts.buildSlot or O.BuildBadge, c, button, index, opts)
			if not fine then
				ns.lastSlotError = tostring(why)
				if ns.debug then ns.Print("Slot setup failed: " .. tostring(why)) end
			end
		end

		local sortMethod = type(sortMethods) == "table" and sortMethods.Default or nil
		local sortDirection = type(sortDirections) == "table" and sortDirections.Normal or nil

		-- Always use AddAuraSlot (single frame). AddAuraGroup preallocates a batch of ten
		-- AuraButtons and fully initializes all of them even for maxFrameCount = 1, which is
		-- far too costly for small PoM badges. AuraButton setup must happen here in
		-- initializeFrame: the client locks the frames immediately afterwards.
		local key = "pom1"
		c.pomSlotKeys[1] = key
		c.pomMode = "slots"
		local slotOpts = {
			initializeFrame = initSlot,
			candidateFilters = ns.Spells.Candidates(),
			sortMethod = sortMethod,
			sortDirection = sortDirection,
			templateNames = opts.templateNames or "BackdropTemplate",
		}
		local added, addErr = pcall(c.AddAuraSlot, c, key, opts.filter, slotOpts)
		if not added and not opts.templateNames then
			-- Client's AuraButton may not provide BackdropTemplate; retry plain and let the
			-- slot builders keep their texture-edge fallback.
			slotOpts.templateNames = nil
			added, addErr = pcall(c.AddAuraSlot, c, key, opts.filter, slotOpts)
		end
		if not added then error(addErr) end
	end)
	if not setupOK then
		pcall(function() if c.SetEnabled then c:SetEnabled(false) end; c:Hide() end)
		return nil, err
	end
	return c
end

function O.UpdateContainer(c, unit)
	if not c then return false end
	local unitChanged = c.pomUnit ~= unit
	local wasEnabled = c.pomEnabled == true
	local generationChanged = c.pomCandidateGeneration ~= ns.Spells.filterGeneration
	local ok, err = pcall(function()
		c:SetUnit(unit)
		if generationChanged then
			if c.pomMode == "group" then
				if c.SetAuraGroupCandidateFilters and c.pomGroupKey then
					c:SetAuraGroupCandidateFilters(c.pomGroupKey, ns.Spells.Candidates())
				end
			elseif c.SetAuraSlotCandidateFilters then
				for _, key in ipairs(c.pomSlotKeys or {}) do
					c:SetAuraSlotCandidateFilters(key, ns.Spells.Candidates())
				end
			end
		end
		if c.SetEnabled then c:SetEnabled(true) end
		c:Show()
		-- Aura containers refresh themselves when the unit or filters change. Forcing a full
		-- aura update on every geometry/roster rebuild is unnecessary and creates client work.
		if c.UpdateAllAuras and (unitChanged or not wasEnabled or generationChanged) then
			c:UpdateAllAuras()
		end
	end)
	c.pomEnabled = ok and true or false
	if generationChanged and ok then c.pomCandidateGeneration = ns.Spells.filterGeneration end
	-- Keep the Mirror's holder name fresh even if one of the optional container calls above was
	-- refused; the name only needs the unit token and the plain roster name.
	if c.pomKind == "mirror" then
		for _, b in ipairs(c.pomButtons or {}) do
			if b and b.pomName then mirrorNameText(b, unit) end
		end
	elseif c.pomKind == "outline" then
		O.SetOutlineSparkle(c, c.pomSparkleWanted ~= false)
	end
	if not ok then
		ns.lastContainerError = tostring(err)
		return false
	end
	return true
end

function O.DisableContainer(c)
	if not c then return end
	c.pomEnabled = false
	for _, b in ipairs(c.pomButtons or {}) do
		if b and b.pomSparkleOn then applySparkles(b, false) end
	end
	pcall(function()
		if c.SetEnabled then c:SetEnabled(false) end
		c:Hide()
	end)
end

-- Permanently release a container that is being replaced or whose target left. Disabling and
-- hiding alone leaves the frame parented to its host with all textures and animations alive, so a
-- resized outline or a changed filter would retain every previous generation.
function O.RetireContainer(c)
	if not c or c.pomRetired then return end
	c.pomRetired = true
	c.pomEnabled = false
	local buttons = c.pomButtons or {}
	for _, b in ipairs(buttons) do
		if b then
			b.pomRetired = true
			if b.pomSparkleOn or b.pomSparkles then
				applySparkles(b, false)
				b.pomSparkles = nil
			end
		end
	end
	pcall(function()
		if c.SetEnabled then c:SetEnabled(false) end
		c:Hide()
		if c.SetParent then c:SetParent(nil) end
	end)
	for i = #buttons, 1, -1 do buttons[i] = nil end
	c.pomButtons = nil
	c.pomSlotKeys = nil
	c.pomGroupKey = nil
end

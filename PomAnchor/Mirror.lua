-- PoM Anchor - Priest
-- The personal PoM Mirror: one small fixed frame showing whoever currently holds this priest's PoM.
-- Display only: the client-drawn aura slot (own casts only) is stacked per group unit in the same
-- spot, so the visible holder changes automatically in combat. Mouseover healing is done on the
-- holder's marked raid frame, which is a real unit button.
local ADDON, _ = ...
local ns = _G.PomAnchor

local M = {
	id = "priest",
	addon = ADDON,
	title = "PoM Mirror (Priest)",
	order = 2,
	eligible = function() return ns.PlayerIsPriest() end,
}
ns:RegisterModule(M)

local O = ns.Overlay
local W, H = O.MIRROR_W, O.MIRROR_H
local PAD, HEADER = 6, 16
local FRAME_W, FRAME_H = W + PAD * 2, HEADER + 2 + H + PAD

local state = {
	enabled = false,
	pending = false,
	pendingOff = false,
	scheduled = false,
	eventFrame = nil,
	frame = nil,
	handle = nil,
	slotHost = nil,
	placeholder = nil,
	containers = {}, -- [unit] = own-PoM AuraContainer (display only)
	observed = {}, -- [unit] = true once seen holding my PoM out of combat this session
	tooltipOpen = false,
	tooltipHolder = nil,
	last = { summary = "not built yet" },
}

local function cfg()
	return ns.db and ns.db.priest
end

local function ensureFrame()
	if state.frame then return state.frame end
	if ns.InCombat() then return nil end
	local okFrame, frame = pcall(CreateFrame, "Frame", "PomAnchorMirror", UIParent, "BackdropTemplate")
	if not okFrame or not frame then
		frame = CreateFrame("Frame", "PomAnchorMirror", UIParent)
	end
	ns.MarkOwned(frame, "mirror")
	frame:SetSize(FRAME_W, FRAME_H)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(false)

	frame.bg = frame:CreateTexture(nil, "BACKGROUND")
	frame.bg:SetAllPoints(frame)
	frame.bg:SetColorTexture(0.03, 0.035, 0.045, 0.72)

	if O.SupportsBackdrop(frame) then
		O.SetBackdropBorder(frame, 1, 0.72, 0.59, 0.25, 0.45)
		frame.pomBackdrop = true
	else
		frame.edges = {}
		for i = 1, 4 do
			local tex = frame:CreateTexture(nil, "BORDER")
			tex:SetColorTexture(0.72, 0.59, 0.25, 0.45)
			frame.edges[i] = tex
		end
		local function edge(tex, point, relPoint, x, y, w, h)
			tex:SetPoint(point, frame, relPoint, x, y)
			tex:SetSize(w, h)
		end
		edge(frame.edges[1], "TOPLEFT", "TOPLEFT", 0, 0, FRAME_W, 1)
		edge(frame.edges[2], "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, FRAME_W, 1)
		edge(frame.edges[3], "TOPLEFT", "TOPLEFT", 0, 0, 1, FRAME_H)
		edge(frame.edges[4], "TOPRIGHT", "TOPRIGHT", 0, 0, 1, FRAME_H)
	end

	local handle = CreateFrame("Button", nil, frame)
	ns.MarkOwned(handle, "mirrorHandle")
	handle:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	handle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
	handle:SetHeight(HEADER)
	handle.bg = handle:CreateTexture(nil, "BACKGROUND")
	handle.bg:SetAllPoints(handle)
	handle.bg:SetColorTexture(0.06, 0.065, 0.08, 0.85)
	handle.label = handle:CreateFontString(nil, "OVERLAY")
	if handle.label.SetFontObject and _G.GameFontHighlightSmall then handle.label:SetFontObject(_G.GameFontHighlightSmall) end
	handle.label:SetPoint("LEFT", handle, "LEFT", 6, 0)
	handle.label:SetText("PoM Mirror")
	if handle.label.SetTextColor then handle.label:SetTextColor(0.88, 0.78, 0.45, 1) end

	local slotHost = CreateFrame("Frame", nil, frame)
	ns.MarkOwned(slotHost, "mirrorSlotHost")
	O.MoveOff(slotHost)
	slotHost:SetSize(W, H)
	slotHost:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER + 2))

	local placeholder = slotHost:CreateFontString(nil, "BACKGROUND")
	if placeholder.SetFontObject and _G.GameFontHighlightSmall then placeholder:SetFontObject(_G.GameFontHighlightSmall) end
	placeholder:SetPoint("CENTER", slotHost, "CENTER", 0, 0)
	placeholder:SetText("No PoM out")
	if placeholder.SetTextColor then placeholder:SetTextColor(0.65, 0.65, 0.68, 1) end
	placeholder:Hide()

	-- Real SecureUnitButtonTemplate over the Mirror holder area (never the header or resize corner).
	-- Out of combat it is retargeted to the scanned holder and becomes a genuine @mouseover frame;
	-- a visibility driver hides it automatically during combat so it can never report a stale unit.
	local okHover, hover = pcall(CreateFrame, "Button", nil, frame, "SecureUnitButtonTemplate")
	if okHover and hover then
		ns.MarkOwned(hover, "mirrorHover")
		hover:SetPoint("TOPLEFT", slotHost, "TOPLEFT", 0, 0)
		hover:SetPoint("BOTTOMRIGHT", slotHost, "BOTTOMRIGHT", 0, 0)
		hover:SetFrameLevel((frame:GetFrameLevel() or 1) + 25)
		if hover.RegisterForClicks then pcall(hover.RegisterForClicks, hover, "AnyUp") end
		pcall(hover.EnableMouse, hover, false)
		-- Without a working combat visibility driver the secure button could keep a stale unit
		-- hoverable in combat, so only adopt it when the driver registers successfully.
		local driverOK = false
		if type(RegisterStateDriver) == "function" then
			driverOK = pcall(RegisterStateDriver, hover, "visibility", "[combat] hide; show")
		end
		if driverOK then
			rawset(hover, "pomStateDriver", true)
			frame.hover = hover
		else
			pcall(hover.EnableMouse, hover, false)
		end
	end

	frame.handle = handle
	local grip = CreateFrame("Button", nil, frame)
	ns.MarkOwned(grip, "mirrorResize")
	ns.DecorateResizeGrip(grip)
	ns.SetupResizeGrip(frame, grip,
		function() return (ns.db and ns.db.priest and tonumber(ns.db.priest.mirrorScale)) or 1 end,
		function(scale)
			if ns.db and ns.db.priest then ns.db.priest.mirrorScale = scale end
			if not ns.InCombat() then pcall(frame.SetScale, frame, scale) end
		end, 0.5, 2.0)
	frame.grip = grip
	ns.UpdateMover(frame, handle)
	ns.UpdateResizeGrip(grip)
	state.frame, state.handle, state.slotHost, state.placeholder = frame, handle, slotHost, placeholder
	return frame
end

---------------------------------------------------------------------------
-- Out-of-combat Mirror hover/tooltip.
-- The secure hover button is retargeted to the scanned own-PoM holder out of combat; its OnEnter
-- sets the normal unit tooltip. In combat the button is hidden by the visibility driver and the
-- gold-outlined raid frame provides the native unit tooltip and @mouseover.
---------------------------------------------------------------------------
local function tooltipOwnedBy(hover)
	if not GameTooltip or not GameTooltip.IsOwned then return false end
	local ok, v = pcall(GameTooltip.IsOwned, GameTooltip, hover)
	return ok and v == true
end

local function hideTooltip()
	local frame = state.frame
	local hover = frame and frame.hover
	if state.tooltipOpen or (hover and tooltipOwnedBy(hover)) then
		pcall(GameTooltip.Hide, GameTooltip)
	end
	state.tooltipOpen = false
	state.tooltipHolder = nil
end

local function currentHolder()
	local units = ns.Frames.GetUnits()
	return ns.Spells.FindOwnHolder(units)
end

-- Out-of-combat only. Keeps the secure button's unit attribute on the current holder and enables
-- mouse input only when the layout is locked, the Mirror is shown and a holder is known.
local function syncHoverButton()
	local frame = state.frame
	local hover = frame and frame.hover
	if not hover or ns.InCombat() then return nil end
	if not frame:IsShown() or ns:IsUnlocked() then
		pcall(hover.EnableMouse, hover, false)
		return nil
	end
	local holder = currentHolder()
	if not holder then
		pcall(hover.EnableMouse, hover, false)
		return nil
	end
	if rawget(hover, "pomUnit") ~= holder then
		pcall(hover.SetAttribute, hover, "unit", holder)
		rawset(hover, "unit", holder)
		rawset(hover, "pomUnit", holder)
	end
	pcall(hover.EnableMouse, hover, true)
	return holder
end

local function refreshTooltip(holder)
	local frame = state.frame
	local hover = frame and frame.hover
	if not hover then return end
	if ns.InCombat() or ns:IsUnlocked() or not frame:IsShown() then
		hideTooltip()
		return
	end
	holder = holder or syncHoverButton()
	if not holder then
		hideTooltip()
		return
	end
	if not tooltipOwnedBy(hover) then pcall(GameTooltip.SetOwner, GameTooltip, hover, "ANCHOR_RIGHT") end
	if pcall(GameTooltip.SetUnit, GameTooltip, holder) then
		pcall(GameTooltip.Show, GameTooltip)
		state.tooltipOpen, state.tooltipHolder = true, holder
	end
end

local function setupHoverScripts()
	local hover = state.frame and state.frame.hover
	if not hover or rawget(hover, "pomScriptsSet") then return end
	rawset(hover, "pomScriptsSet", true)
	hover:SetScript("OnEnter", function()
		if ns.InCombat() or ns:IsUnlocked() then return end
		refreshTooltip(syncHoverButton())
	end)
	hover:SetScript("OnLeave", function() hideTooltip() end)
	hover:SetScript("OnUpdate", function(self, elapsed)
		-- Runs only out of combat (the visibility driver hides this button in combat). Keep the
		-- hover target current even when the cursor is not on the Mirror.
		self.pomTick = (self.pomTick or 0) + elapsed
		if self.pomTick < 0.25 then return end
		self.pomTick = 0
		if ns.InCombat() then return end
		local holder = syncHoverButton()
		if state.tooltipOpen then refreshTooltip(holder) end
	end)
end

local function ensureContainer(unit)
	local c = state.containers[unit]
	if c then return c end
	local ok, created = pcall(O.NewContainer, {
		parent = state.slotHost,
		unit = unit,
		kind = "mirror",
		filter = "HELPFUL|PLAYER",
		slotCount = 1,
		buildSlot = O.BuildMirror,
	})
	if not ok or not created then
		state.last.containerError = tostring(created)
		if ns.debug then ns.Print("Mirror container setup failed: " .. tostring(created)) end
		return nil
	end
	state.containers[unit] = created
	return created
end

local function updateUnit(unit)
	local c = ensureContainer(unit)
	if not c then return end
	if not O.UpdateContainer(c, unit) then
		state.last.containerError = ns.lastContainerError or "container update failed"
	end
end

local function dropUnit(unit)
	local c = state.containers[unit]
	if c then
		state.containers[unit] = nil
		O.RetireContainer(c)
	end
end

local function rebuild()
	if not state.enabled or state.pendingOff then return end
	local conf = cfg()
	if not conf or not ns.db or not ns:FeatureOn("priest") then return end
	if not ns.PlayerIsPriest() then return end

	local frame = ensureFrame()
	if not frame then return end
	if conf.mirror == false then
		M:HardOff()
		state.last.summary = "Mirror disabled in settings"
		return
	end

	ns.RestorePosition(frame, conf.mirrorPoint, { "CENTER", "CENTER", 0, -170 })
	ns.UpdateMover(frame, state.handle)
	ns.UpdateResizeGrip(frame.grip)
	pcall(frame.SetScale, frame, ns.Clamp(tonumber(conf.mirrorScale) or 1, 0.5, 2.0))
	if conf.placeholder then state.placeholder:Show() else state.placeholder:Hide() end
	if not frame:IsShown() then frame:Show() end
	setupHoverScripts()

	local units = ns.Frames.GetUnits()
	local active = {}
	for _, unit in ipairs(units) do active[unit] = true end
	local holder, reason = currentHolder()
	if reason ~= "restricted" then
		state.observed = {}
		if holder then state.observed[holder] = true end
	end
	for _, unit in ipairs(units) do
		if state.observed[unit] then updateUnit(unit) end
	end
	local stale = {}
	for unit in pairs(state.containers) do
		if not active[unit] or not state.observed[unit] then stale[#stale + 1] = unit end
	end
	for _, unit in ipairs(stale) do dropUnit(unit) end

	syncHoverButton()
	local slotCount = 0
	for _ in pairs(state.containers) do slotCount = slotCount + 1 end
	state.last.summary = ("Mirror display shown; single frame with %d unit aura slots; out-of-combat @mouseover/tooltip active while locked; hover the marked raid frame in combat"):format(slotCount)
	state.pending = false
end

function M:Refresh()
	if not state.enabled then return end
	if state.pendingOff then
		if not ns.InCombat() then M:HardOff() end
		return
	end
	if ns.InCombat() then
		state.pending = true
		return
	end
	rebuild()
end

local function scheduleRefresh(delay)
	if state.scheduled then return end
	state.scheduled = true
	ns.After(delay or 0.05, function()
		state.scheduled = false
		if not state.enabled and not state.pendingOff then return end
		M:Refresh()
	end)
end

function M:HardOff()
	state.pendingOff = false
	state.pending = false
	state.observed = {}
	local units = {}
	for unit in pairs(state.containers) do units[#units + 1] = unit end
	for _, unit in ipairs(units) do dropUnit(unit) end
	hideTooltip()
	if state.frame then
		if state.frame.hover and not ns.InCombat() then pcall(state.frame.hover.EnableMouse, state.frame.hover, false) end
		if state.frame:IsShown() and not ns.InCombat() then pcall(state.frame.Hide, state.frame) end
	end
end

function M:Disable()
	state.pendingOff = true
	if not ns.InCombat() then M:HardOff() end
end

function M:Enable()
	if not ns.PlayerIsPriest() then return end
	state.enabled = true
	state.pendingOff = false
	if not state.eventFrame then
		local f = CreateFrame("Frame")
		state.eventFrame = f
		local events = {
			"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED",
			"UNIT_AURA", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "ENCOUNTER_END",
		}
		for _, ev in ipairs(events) do pcall(f.RegisterEvent, f, ev) end
		f:SetScript("OnEvent", function(_, event)
			if not state.enabled and not state.pendingOff then return end
			if event == "PLAYER_REGEN_ENABLED" then
				if state.pendingOff then M:HardOff() else scheduleRefresh(0.1) end
			else
				scheduleRefresh(0.05)
			end
		end)
	end
	M:Refresh()
end

function M:OnUnlockChanged()
	if state.frame and state.handle then
		ns.UpdateMover(state.frame, state.handle)
		ns.UpdateResizeGrip(state.frame.grip)
		if ns.InCombat() then
			hideTooltip()
		else
			syncHoverButton()
		end
	end
end

function M:Status()
	local s = state.last or {}
	local text = tostring(s.summary or "not built yet")
	if s.containerError then text = text .. " Last error: " .. tostring(s.containerError) .. "." end
	if ns.lastSlotError then text = text .. " Last slot error: " .. tostring(ns.lastSlotError) .. "." end
	return text
end

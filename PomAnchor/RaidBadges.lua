-- PoM Anchor - Raid Badges
-- Click-through Prayer of Mending badges for every priest, anchored to whichever party/raid frames
-- are on screen. Unanchored units fall back to the small PoM Board. No casting, no click capture.
local ADDON, _ = ...
local ns = _G.PomAnchor -- shared Core namespace: each addon folder gets its own private "..." table

local M = {
	id = "raid",
	addon = ADDON,
	title = "Raid Badges",
	order = 1,
	eligible = function() return true end,
}
ns:RegisterModule(M)

local O = ns.Overlay
local BADGE, GAP, OTHER_SLOTS = O.BADGE, O.GAP, O.OTHER_SLOTS
local OTHER_W = OTHER_SLOTS * BADGE + (OTHER_SLOTS - 1) * GAP
local BOARD_COLS, BOARD_PAD, BOARD_HEADER = 5, 5, 16

local state = {
	enabled = false,
	pending = false,
	pendingOff = false,
	scheduled = false,
	eventFrame = nil,
	-- Keyed by the target frame (a real unit button or a PoM Board cell), so a canonical unit can
	-- carry overlays on every visible frame button it owns (e.g. player frame + raid self frame).
	targets = {},    -- [target] = { unit, ownHost, otherHost, own, other, outlineHost, outline }
	observedOwn = {}, -- [unit] = true once seen holding my PoM out of combat this session
	observedOther = {}, -- [unit] = true once seen holding another priest's PoM out of combat this session
	otherFilter = nil, -- nil = HELPful|!PLAYER; probe override for /pom othertest
	otherProbeIdx = 0,
	board = nil,
	last = { summary = "not scanned yet" },
}

local function db()
	return ns.db and ns.db.raid
end

local function frameVisible(frame)
	if not frame then return false end
	local ok, v = pcall(frame.IsVisible, frame)
	if not ok then return false end
	if type(v) == "boolean" then return v end
	if issecretvalue and issecretvalue(v) then return true end
	return false
end

local function hostOnUpdate(self, elapsed)
	self.pomElapsed = (self.pomElapsed or 0) + elapsed
	if self.pomElapsed < 0.2 then return end
	self.pomElapsed = 0
	local target = self.pomTarget
	local alpha = 0
	if target then alpha = frameVisible(target) and 1 or 0 end
	if self.pomAlpha ~= alpha then
		self.pomAlpha = alpha
		pcall(self.SetAlpha, self, alpha)
	end
end

local function ensureHost(entry, kind)
	local key = kind == "own" and "ownHost" or "otherHost"
	local f = entry[key]
	if not f then
		f = CreateFrame("Frame", nil, UIParent)
		ns.MarkOwned(f, "raidHost")
		O.MoveOff(f)
		f:SetSize(kind == "own" and BADGE or OTHER_W, BADGE)
		f:SetAlpha(0)
		f.pomAlpha = 0
		f:SetScript("OnUpdate", hostOnUpdate)
		entry[key] = f
	end
	return f
end

local function positionHost(host, target, kind, targetIsCell)
	if not ns.InCombat() then pcall(host.Show, host) end -- HardOff may have hidden it earlier
	local ok = pcall(function()
		host:ClearAllPoints()
		if kind == "own" then
			host:SetPoint("TOPRIGHT", target, "TOPRIGHT", 0, 0)
		else
			host:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
		end
		local cfg = db()
		local userScale = (cfg and tonumber(cfg.badgeScale)) or 1
		local factor = 1
		if not targetIsCell then
			local okH, th = pcall(target.GetHeight, target)
			if okH and type(th) == "number" and th > 0 then factor = ns.Clamp(th / 50, 0.55, 1.25) end
		end
		local okT, ts = pcall(target.GetEffectiveScale, target)
		local okU, us = pcall(UIParent.GetEffectiveScale, UIParent)
		if not okT or type(ts) ~= "number" or ts <= 0 then ts = 1 end
		if not okU or type(us) ~= "number" or us <= 0 then us = 1 end
		host:SetScale((ts / us) * factor * userScale)
		local okS, strata = pcall(target.GetFrameStrata, target)
		if okS and type(strata) == "string" then host:SetFrameStrata(strata) end
		local okL, lvl = pcall(target.GetFrameLevel, target)
		if okL and type(lvl) == "number" then host:SetFrameLevel(lvl + 8) end
	end)
	if not ok then ns.lastHostError = "position" end
	host.pomTarget = target
	host.pomTargetIsCell = targetIsCell and true or false
	-- Update immediately so a changed target never waits for the next OnUpdate tick.
	if target and frameVisible(target) then
		host.pomAlpha = 1
		pcall(host.SetAlpha, host, 1)
	else
		host.pomAlpha = 0
		pcall(host.SetAlpha, host, 0)
	end
end

local function clearHost(host)
	if not host then return end
	host.pomTarget = nil
	if host.pomAlpha ~= 0 then
		host.pomAlpha = 0
		pcall(host.SetAlpha, host, 0)
	end
end

local function retireFrame(frame)
	if not frame then return end
	frame.pomRetired = true
	clearHost(frame)
	pcall(function()
		if frame.SetScript then frame:SetScript("OnUpdate", nil) end
		frame.pomTarget = nil
		frame.pomTargetIsCell = nil
		frame:Hide()
		if frame.SetParent then frame:SetParent(nil) end
	end)
end

local function dropContainer(entry, kind)
	local c = entry[kind]
	if c then
		entry[kind] = nil
		O.RetireContainer(c)
	end
end

---------------------------------------------------------------------------
-- Own-PoM gold outline overlay on the holder's frame button (purely visual, click-through)
---------------------------------------------------------------------------
local function ensureOutlineHost(entry)
	local f = entry.outlineHost
	if not f then
		f = CreateFrame("Frame", nil, UIParent)
		ns.MarkOwned(f, "raidOutlineHost")
		O.MoveOff(f)
		f:SetAlpha(0)
		f.pomAlpha = 0
		f:SetScript("OnUpdate", hostOnUpdate)
		entry.outlineHost = f
	end
	return f
end

local function targetSize(target)
	local okW, w = pcall(target.GetWidth, target)
	local okH, h = pcall(target.GetHeight, target)
	if not okW or type(w) ~= "number" or w <= 0 then w = 80 end
	if not okH or type(h) ~= "number" or h <= 0 then h = 36 end
	return w, h
end

local function positionOutlineHost(host, target)
	if not ns.InCombat() then pcall(host.Show, host) end
	pcall(function()
		local w, h = targetSize(target)
		host:ClearAllPoints()
		host:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
		host:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
		host:SetSize(w, h)
		local okT, ts = pcall(target.GetEffectiveScale, target)
		local okU, us = pcall(UIParent.GetEffectiveScale, UIParent)
		if not okT or type(ts) ~= "number" or ts <= 0 then ts = 1 end
		if not okU or type(us) ~= "number" or us <= 0 then us = 1 end
		host:SetScale(ts / us)
		local okS, strata = pcall(target.GetFrameStrata, target)
		if okS and type(strata) == "string" then host:SetFrameStrata(strata) end
		local okL, lvl = pcall(target.GetFrameLevel, target)
		if okL and type(lvl) == "number" then host:SetFrameLevel(lvl + 7) end
	end)
	host.pomTarget = target
	host.pomAlpha = frameVisible(target) and 1 or 0
	pcall(host.SetAlpha, host, host.pomAlpha)
end

local function clearOutline(entry)
	local host = entry.outlineHost
	if host then
		clearHost(host)
		if not ns.InCombat() then pcall(host.Hide, host) end
	end
	local c = entry.outline
	if c then dropContainer(entry, "outline") end
end

local function updateOutline(entry, host, target)
	local sparkle = not (db() and db().outlineSparkle == false)
	local w, h = targetSize(target)
	local unit = entry.unit
	local c = entry.outline
	if not c then
		local ok, created, err = pcall(O.NewContainer, {
			parent = host, unit = unit, kind = "outline", filter = "HELPFUL|PLAYER",
			slotCount = 1, buildSlot = O.BuildOutline, sparkle = sparkle, width = w, height = h,
		})
		if not ok or not created then
			ns.lastOutlineError = tostring(err or created or "unknown outline setup error")
			return false
		end
		created.pomOutlineW, created.pomOutlineH = w, h
		entry.outline = created
		c = created
	elseif math.abs((c.pomOutlineW or 0) - w) > 0.5 or math.abs((c.pomOutlineH or 0) - h) > 0.5 then
		if O.ResizeOutline then O.ResizeOutline(c, w, h) end
		c.pomOutlineW, c.pomOutlineH = w, h
	end
	c.pomSparkleWanted = sparkle
	if not O.UpdateContainer(c, unit) then return false end
	return true
end

---------------------------------------------------------------------------
-- PoM Board: compact click-through fallback when frame buttons cannot be anchored
---------------------------------------------------------------------------
local function ensureBoard()
	if state.board then return state.board end
	if ns.InCombat() then return nil end
	local board = CreateFrame("Frame", "PomAnchorBoard", UIParent)
	ns.MarkOwned(board, "board")
	board:SetFrameStrata("MEDIUM")
	board:SetClampedToScreen(true)
	board:SetMovable(true)
	board:EnableMouse(false)
	board.bg = board:CreateTexture(nil, "BACKGROUND")
	board.bg:SetAllPoints(board)
	board.bg:SetColorTexture(0.025, 0.03, 0.04, 0.55)
	board.edge = {}
	for i = 1, 4 do
		local tex = board:CreateTexture(nil, "BORDER")
		tex:SetColorTexture(0.25, 0.80, 0.93, 0.35)
		board.edge[i] = tex
	end

	local handle = CreateFrame("Button", nil, board)
	ns.MarkOwned(handle, "boardHandle")
	handle:SetPoint("TOPLEFT", board, "TOPLEFT", 0, 0)
	handle:SetPoint("TOPRIGHT", board, "TOPRIGHT", 0, 0)
	handle:SetHeight(BOARD_HEADER)
	handle.bg = handle:CreateTexture(nil, "BACKGROUND")
	handle.bg:SetAllPoints(handle)
	handle.bg:SetColorTexture(0.05, 0.06, 0.08, 0.75)
	handle.label = handle:CreateFontString(nil, "OVERLAY")
	if handle.label.SetFontObject and _G.GameFontHighlightSmall then handle.label:SetFontObject(_G.GameFontHighlightSmall) end
	handle.label:SetPoint("LEFT", handle, "LEFT", 6, 0)
	handle.label:SetText("PoM Board")
	if handle.label.SetTextColor then handle.label:SetTextColor(0.55, 0.86, 0.96, 1) end
	board.handle = handle

	local grip = CreateFrame("Button", nil, board)
	ns.MarkOwned(grip, "boardResize")
	ns.DecorateResizeGrip(grip)
	ns.SetupResizeGrip(board, grip,
		function() return (ns.db and tonumber(ns.db.boardScale)) or 1 end,
		function(scale)
			if ns.db then ns.db.boardScale = scale end
			if not ns.InCombat() then pcall(board.SetScale, board, scale) end
		end, 0.5, 2.0)
	board.grip = grip

	ns.SetupMover(board, handle, function() return ns.db and ns.db.boardPoint end, { "CENTER", "CENTER", 0, -300 })
	state.board = { frame = board, handle = handle, grip = grip, cells = {} }
	ns.UpdateMover(board, handle)
	return state.board
end

local function layoutBoard(units, activeSet)
	local b = ensureBoard()
	if not b then return nil end
	local frame = b.frame
	local cols = math.min(BOARD_COLS, math.max(1, #units))
	local rows = math.max(1, math.ceil(#units / cols))
	local step = BADGE + GAP
	local width = 2 * BOARD_PAD + cols * BADGE + (cols - 1) * GAP
	local height = BOARD_HEADER + BOARD_PAD + rows * BADGE + (rows - 1) * GAP + BOARD_PAD
	frame:SetSize(width, height)

	local e = frame.edge
	local function edge(tex, point, relPoint, x, y, w, h)
		tex:ClearAllPoints(); tex:SetPoint(point, frame, relPoint, x, y); tex:SetSize(w, h)
	end
	edge(e[1], "TOPLEFT", "TOPLEFT", 0, 0, width, 1)
	edge(e[2], "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, width, 1)
	edge(e[3], "TOPLEFT", "TOPLEFT", 0, 0, 1, height)
	edge(e[4], "TOPRIGHT", "TOPRIGHT", 0, 0, 1, height)

	for unit, cell in pairs(b.cells) do
		if not activeSet[unit] then pcall(cell.Hide, cell) end
	end
	for i, unit in ipairs(units) do
		local cell = b.cells[unit]
		if not cell then
			cell = CreateFrame("Frame", nil, frame)
			ns.MarkOwned(cell, "boardCell")
			O.MoveOff(cell)
			cell:SetSize(BADGE, BADGE)
			cell.isBoardCell = true
			b.cells[unit] = cell
		end
		local col = (i - 1) % cols
		local row = math.floor((i - 1) / cols)
		cell:ClearAllPoints()
		cell:SetPoint("TOPLEFT", frame, "TOPLEFT", BOARD_PAD + col * step, -(BOARD_HEADER + BOARD_PAD + row * step))
		cell:SetSize(BADGE, BADGE)
		cell:Show()
	end
	ns.RestorePosition(frame, ns.db and ns.db.boardPoint, { "CENTER", "CENTER", 0, -300 })
	pcall(frame.SetScale, frame, ns.Clamp(tonumber(ns.db and ns.db.boardScale) or 1, 0.5, 2.0))
	ns.UpdateMover(frame, b.handle)
	ns.UpdateResizeGrip(b.grip)
	return b
end

---------------------------------------------------------------------------
-- Containers
---------------------------------------------------------------------------
local function otherFilter()
	return state.otherFilter or "HELPFUL|!PLAYER"
end

local function IsPetToken(unit)
	return type(unit) == "string" and (unit == "pet"
		or unit:match("^partypet%d+$") ~= nil or unit:match("^raidpet%d+$") ~= nil)
end

-- How many stacked other-PoM slots a unit actually needs: one per other priest in the
-- group, clamped to the 1..3 slots the layout supports. Keeps a single slot when solo or
-- when no other priest is present instead of allocating three badge slots per unit.
local function otherSlotCount()
	local n = 0
	for _, unit in ipairs(ns.Frames.GetUnits()) do
		if unit ~= "player" and not IsPetToken(unit) then
			if ns.UnitClass(unit) == "PRIEST" then n = n + 1 end
		end
	end
	-- One single-slot container per target shows the best matching other-priest PoM; stacking
	-- would require AddAuraGroup, which preallocates ten fully built AuraButtons per target.
	-- The /pom othertest probe keeps the slot count at one even if no other priest is present.
	if n < 1 then n = state.otherFilter ~= nil and 1 or 0 end
	if n < 1 then return 0 end
	return 1
end

local function ensureTarget(target, unit)
	local entry = state.targets[target]
	if not entry then entry = {}; state.targets[target] = entry end
	entry.unit = unit
	return entry
end

local function ensureContainer(entry, unit, kind, host, slotCount)
	local c = entry[kind]
	if c and kind == "other" and c.pomSlotCount ~= slotCount then
		O.RetireContainer(c)
		entry[kind] = nil
		c = nil
	end
	if c then return c end
	slotCount = slotCount or (kind == "own" and 1 or OTHER_SLOTS)
	local opts = {
		parent = host,
		unit = unit,
		kind = kind,
		filter = kind == "own" and "HELPFUL|PLAYER" or otherFilter(),
		slotCount = slotCount,
		buildSlot = O.BuildBadge,
	}
	local ok, created, err = pcall(O.NewContainer, opts)
	if not ok or not created then
		local msg = tostring(err or created or "unknown setup error")
		if kind == "other" then state.last.otherError = msg else state.last.containerError = msg end
		if ns.debug then ns.Print("Raid container setup failed (" .. kind .. "): " .. msg) end
		return nil
	end
	created.pomSlotCount = slotCount
	entry[kind] = created
	return created
end

local function updateContainer(entry, unit, kind, host, slotCount)
	local c = ensureContainer(entry, unit, kind, host, slotCount)
	if not c then return false end
	if not O.UpdateContainer(c, unit) then
		local msg = ns.lastContainerError or "container update failed"
		if kind == "other" then state.last.otherError = msg else state.last.containerError = msg end
		return false
	end
	return true
end

local function retireTarget(target)
	local entry = state.targets[target]
	if not entry then return end
	state.targets[target] = nil
	dropContainer(entry, "own")
	dropContainer(entry, "other")
	dropContainer(entry, "outline")
	if not ns.InCombat() then
		retireFrame(entry.ownHost)
		retireFrame(entry.otherHost)
		retireFrame(entry.outlineHost)
	else
		clearHost(entry.ownHost)
		clearHost(entry.otherHost)
		clearHost(entry.outlineHost)
	end
	entry.ownHost, entry.otherHost, entry.outlineHost = nil, nil, nil
	entry.unit = nil
end

---------------------------------------------------------------------------
-- Rebuild
---------------------------------------------------------------------------
local function rebuild()
	if not state.enabled or state.pendingOff then return end
	local cfg = db()
	if not cfg or not ns:FeatureOn("raid") or not ns.db then return end

	local units, others = ns.Frames.GetUnits()
	local anchors, info = ns.Frames.Discover()
	local targetsByUnit = info.targets or {}
	local mode = cfg.boardMode or "auto"
	local boardUnits, boardSet, unitPlans = {}, {}, {}

	-- Decide each unit's frame buttons (or Board cell) before laying out the board.
	for _, unit in ipairs(units) do
		local real = targetsByUnit[unit] or {}
		local useBoard = mode == "always" or (mode == "auto" and #real == 0)
		if mode == "off" then useBoard = false end
		if useBoard then
			boardUnits[#boardUnits + 1] = unit
			boardSet[unit] = true
			unitPlans[unit] = { board = true }
		else
			unitPlans[unit] = { candidates = real }
		end
	end

	local b = ensureBoard()
	if b then
		if #boardUnits > 0 then
			layoutBoard(boardUnits, boardSet)
			if not b.frame:IsShown() then b.frame:Show() end
		else
			if b.frame:IsShown() then b.frame:Hide() end
		end
		ns.UpdateMover(b.frame, b.handle)
	end

	-- Every visible unit button for a unit is a target; the unit's own and party/raid self frames
	-- both receive badges and the gold outline.
	local activeTargets, activeSet = {}, {}
	for _, unit in ipairs(units) do
		local plan = unitPlans[unit]
		if plan.board then
			local cell = b and b.cells[unit] or nil
			if cell then
				activeTargets[#activeTargets + 1] = { target = cell, unit = unit, isCell = true }
				activeSet[cell] = true
			end
		else
			for _, cand in ipairs(plan.candidates or {}) do
				if cand.button and not activeSet[cand.button] then
					activeTargets[#activeTargets + 1] = { target = cand.button, unit = unit, isCell = false }
					activeSet[cand.button] = true
				end
			end
		end
	end

	local isPriest = ns.PlayerIsPriest()
	local showOwn = isPriest and cfg.showOwn ~= false
	local showOthers = cfg.showOthers ~= false
	local otherSlots = otherSlotCount()

	-- Out-of-combat holder scans. Containers are created lazily for current holders only and
	-- non-holders are retired below, so a long raid never accumulates containers for every unit
	-- that has ever held a PoM. If the client refuses aura reads (restricted), keep the last known
	-- holder set instead of falsely retiring live containers.
	if showOwn then
		local holder, reason = ns.Spells.FindOwnHolder(units)
		if reason ~= "restricted" then
			state.observedOwn = {}
			if holder then state.observedOwn[holder] = true end
		end
	else
		state.observedOwn = {}
	end
	if showOthers and otherSlots > 0 then
		local holders, reason = ns.Spells.FindOtherHolders(units)
		if reason ~= "restricted" then
			state.observedOther = {}
			if holders then
				for unit in pairs(holders) do state.observedOther[unit] = true end
			end
		end
	else
		state.observedOther = {}
	end

	for _, t in ipairs(activeTargets) do
		local target, unit, isCell = t.target, t.unit, t.isCell
		local entry = ensureTarget(target, unit)

		-- my PoM (priests only; no own-marker frames are created for other classes)
		if showOwn and state.observedOwn[unit] then
			local ownHost = ensureHost(entry, "own")
			positionHost(ownHost, target, "own", isCell)
			updateContainer(entry, unit, "own", ownHost)
			-- Gold outline around the holder's real frame button (not around compact Board cells).
			if not isCell and cfg.outlineOwn ~= false then
				local outlineHost = ensureOutlineHost(entry)
				positionOutlineHost(outlineHost, target)
				updateOutline(entry, outlineHost, target)
			else
				clearOutline(entry)
			end
		else
			clearHost(entry.ownHost)
			dropContainer(entry, "own")
			clearOutline(entry)
		end

		-- other priests' PoMs (every class can view them; skip all other-layer containers
		-- when the group has no other priest, since no other-PoM aura can exist)
		if showOthers and otherSlots > 0 and state.observedOther[unit] then
			local otherHost = ensureHost(entry, "other")
			positionHost(otherHost, target, "other", isCell)
			updateContainer(entry, unit, "other", otherHost, otherSlots)
		else
			clearHost(entry.otherHost)
			dropContainer(entry, "other")
		end
	end

	-- Retire overlays for frames that disappeared, moved to another unit, or left the group.
	local staleTargets = {}
	for target in pairs(state.targets) do
		if not activeSet[target] then staleTargets[#staleTargets + 1] = target end
	end
	for _, target in ipairs(staleTargets) do retireTarget(target) end

	-- Retire hosts and drop target entries left empty after a non-holder prune.
	local emptyTargets = {}
	for _, t in ipairs(activeTargets) do
		local entry = state.targets[t.target]
		if entry and not entry.own and not entry.other and not entry.outline then
			emptyTargets[#emptyTargets + 1] = t.target
		end
	end
	for _, target in ipairs(emptyTargets) do retireTarget(target) end

	-- Board cells are keyed by unit token. Drop cells for units that actually left the group so
	-- their frames and containers are not retained for the rest of the session.
	if b then
		local present = {}
		for _, unit in ipairs(units) do present[unit] = true end
		for unit, cell in pairs(b.cells) do
			if not present[unit] then
				retireTarget(cell)
				b.cells[unit] = nil
				retireFrame(cell)
			end
		end
	end

	-- Other-priest layer diagnostics for /pom status and /pom othertest.
	local ocCreated, ocEnabled, ocSlots = 0, 0, 0
	for _, t in ipairs(activeTargets) do
		local entry = state.targets[t.target]
		local c = entry and entry.other
		if c then
			ocCreated = ocCreated + 1
			if c.enabled then ocEnabled = ocEnabled + 1 end
			ocSlots = ocSlots + (c.pomSlotCount or #(c.pomButtons or {}))
		end
	end
	state.last.otherFilter = otherFilter()
	state.last.otherSlotCount = otherSlots
	state.last.otherCreated, state.last.otherEnabled, state.last.otherSlots, state.last.otherUnits = ocCreated, ocEnabled, ocSlots, #activeTargets

	state.last.summary = ("%d unit%s, %d on frames, %d on PoM Board; %s"):format(
		#units, #units == 1 and "" or "s", #units - #boardUnits, #boardUnits, ns.Frames.Describe(anchors, info))
	state.last.targets = #activeTargets
	state.last.boardUnits = #boardUnits
	state.last.framesScanned = info.framesScanned
	state.last.candidates = info.candidates
	state.last.units = units
	state.pending = false
end

function M:Refresh()
	if not state.enabled then return end
	if state.pendingOff then
		if not ns.InCombat() then
			-- Disabled while combat was active; finish turning off now.
			M:HardOff()
		end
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
	state.observedOwn = {}
	state.observedOther = {}
	local targets = {}
	for target in pairs(state.targets) do targets[#targets + 1] = target end
	for _, target in ipairs(targets) do retireTarget(target) end
	if state.board and state.board.frame then
		if not ns.InCombat() then pcall(state.board.frame.Hide, state.board.frame) end
	end
end

function M:Disable()
	state.pendingOff = true
	if not ns.InCombat() then M:HardOff() end
end

function M:Enable()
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
	local b = state.board
	if b and b.frame then
		ns.UpdateMover(b.frame, b.handle)
		ns.UpdateResizeGrip(b.grip)
	end
end

function M:CycleOtherFilter()
	if not state.enabled then ns.Print("Raid Badges module is not enabled."); return end
	if ns.InCombat() then ns.Print("The other-PoM filter probe can only be changed out of combat."); return end
	local probes = { "HELPFUL", "HELPFUL|PLAYER", false }
	state.otherProbeIdx = ((state.otherProbeIdx or 0) % #probes) + 1
	local val = probes[state.otherProbeIdx]
	state.otherFilter = (val == false) and nil or val
	for _, entry in pairs(state.targets) do
		dropContainer(entry, "other")
	end
	state.last = state.last or {}
	state.last.otherError = nil
	M:Refresh()
	ns.Print(("Other-PoM layer filter is now %s. With another priest's PoM active, check for a teal badge; /pom othertest cycles again."):format(state.otherFilter or "HELPFUL|!PLAYER"))
end

function M:Status()
	local s = state.last or {}
	local extra = ""
	if s.containerError then extra = extra .. " Last container error: " .. tostring(s.containerError) .. "." end
	if s.otherError then extra = extra .. " Last other-layer error: " .. tostring(s.otherError) .. "." end
	if ns.lastSlotError then extra = extra .. " Last slot error: " .. tostring(ns.lastSlotError) .. "." end
	if ns.lastOutlineError then extra = extra .. " Last outline error: " .. tostring(ns.lastOutlineError) .. "." end
	local other = ("Other layer: filter=%s created=%d/%d enabled=%d slots=%d"):format(
		tostring(s.otherFilter or otherFilter()), tonumber(s.otherCreated) or 0, tonumber(s.otherUnits) or 0,
		tonumber(s.otherEnabled) or 0, tonumber(s.otherSlots) or 0)
	return ("Board mode: %s; %s. %s.%s"):format(
		tostring((db() and db().boardMode) or "auto"), tostring(s.summary or "not scanned yet"), other, extra)
end

-- PoM Anchor - Core: slash commands and the small /pom options window
local ns = _G.PomAnchor

local UI = {}
ns.UI = UI

local panel
local refreshRows

local function ensureDB()
	if not ns.db then ns.InitDB() end
end

local function applyOption(moduleID)
	if ns.InCombat() then
		ns.Print("Saved. This change applies when combat ends.")
	end
	ns:Apply(moduleID or "raid")
	ns:Apply("priest")
end

local function newButton(parent, name, text, x, y, w, h, onClick)
	local b = CreateFrame("Button", name, parent)
	b:SetSize(w, h)
	b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.bg:SetColorTexture(0.16, 0.17, 0.20, 1)
	b.label = b:CreateFontString(nil, "OVERLAY")
	if b.label.SetFontObject and _G.GameFontNormal then b.label:SetFontObject(_G.GameFontNormal) end
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	b.label:SetText(text)
	b:SetScript("OnClick", onClick)
	function b:SetLabel(value)
		if self.label.SetText then self.label:SetText(value) end
	end
	return b
end

local function newCheck(parent, name, text, x, y, onClick)
	local cb = CreateFrame("CheckButton", name, parent, "InterfaceOptionsCheckButtonTemplate")
	cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	cb:SetSize(24, 24)
	local label = _G[name .. "Text"]
	if label then
		label:SetText(text)
		if label.SetFontObject and _G.GameFontNormal then label:SetFontObject(_G.GameFontNormal) end
	end
	cb:SetScript("OnClick", function(self)
		onClick(self:GetChecked() and true or false)
		refreshRows()
	end)
	return cb
end

local function refreshPanel()
	if not panel or not panel:IsShown() then return end
	if refreshRows then refreshRows() end
end

local function buildPanel()
	if panel then return panel end
	panel = CreateFrame("Frame", "PomAnchorOptions", UIParent)
	panel:SetSize(450, 570)
	panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	panel:SetFrameStrata("DIALOG")
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
	panel.bg = panel:CreateTexture(nil, "BACKGROUND")
	panel.bg:SetAllPoints(panel)
	panel.bg:SetColorTexture(0.05, 0.055, 0.065, 0.96)

	local title = panel:CreateFontString(nil, "OVERLAY")
	if title.SetFontObject and _G.GameFontNormalLarge then title:SetFontObject(_G.GameFontNormalLarge) end
	title:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -14)
	title:SetText("PoM Anchor")
	local sub = panel:CreateFontString(nil, "OVERLAY")
	if sub.SetFontObject and _G.GameFontHighlightSmall then sub:SetFontObject(_G.GameFontHighlightSmall) end
	sub:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, -38)
	sub:SetText("Tracking and targeting aid only. Healers keep their own healing keys.")

	local close = newButton(panel, "PomAnchorOptClose", "Close", 372, -12, 62, 22, function() panel:Hide() end)

	local y = -72
	local function section(text)
		local fs = panel:CreateFontString(nil, "OVERLAY")
		if fs.SetFontObject and _G.GameFontNormal then fs:SetFontObject(_G.GameFontNormal) end
		if fs.SetTextColor then fs:SetTextColor(0.35, 0.82, 0.95, 1) end
		fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y)
		fs:SetText(text)
		y = y - 24
	end

	local rows = {}
	local function addCheck(key, label, getter, setter)
		local cb = newCheck(panel, "PomAnchorOpt" .. key, label, 18, y, function(v) setter(v) end)
		rows[#rows + 1] = { frame = cb, get = getter }
		y = y - 28
		return cb
	end

	local function addButton(key, label, getter, onClick, width)
		local b = newButton(panel, "PomAnchorOpt" .. key, "", 18, y, width or 414, 24, function()
			onClick()
			refreshRows()
		end)
		rows[#rows + 1] = { frame = b, label = getter }
		y = y - 30
		return b
	end

	section("MODULES")
	if ns.modules.raid then
		addCheck("RaidModule", "Raid Badges - any Prayer of Mending on your frames", function()
			return ns:FeatureOn("raid")
		end, function(v)
			ns:SetFeature("raid", v, true)
			refreshPanel()
		end)
	else
		local fs = panel:CreateFontString(nil, "OVERLAY")
		if fs.SetFontObject and _G.GameFontHighlightSmall then fs:SetFontObject(_G.GameFontHighlightSmall) end
		fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y)
		fs:SetText("Raid Badges folder is not loaded.")
		y = y - 24
	end
	if ns.modules.priest and ns:ModuleEligible("priest") then
		addCheck("PriestModule", "Priest - personal PoM Mirror", function()
			return ns:FeatureOn("priest")
		end, function(v)
			ns:SetFeature("priest", v, true)
			refreshPanel()
		end)
	end

	section("RAID BADGES")
	addCheck("RaidOthers", "Show other priests' PoM badges", function()
		return ns.db.raid.showOthers ~= false
	end, function(v)
		ns.db.raid.showOthers = v
		applyOption("raid")
	end)
	addCheck("RaidPets", "Track player pets (Board fallback when pet frames are missing)", function()
		return ns.db.raid.trackPets ~= false
	end, function(v)
		ns.db.raid.trackPets = v
		applyOption("raid")
		applyOption("priest")
	end)
	if ns.PlayerIsPriest() then
		addCheck("RaidOwn", "Show my own PoM in gold", function()
			return ns.db.raid.showOwn ~= false
		end, function(v)
			ns.db.raid.showOwn = v
			applyOption("raid")
		end)
		addCheck("RaidOutline", "Gold outline around my PoM holder's frame", function()
			return ns.db.raid.outlineOwn ~= false
		end, function(v)
			ns.db.raid.outlineOwn = v
			applyOption("raid")
		end)
		addCheck("RaidSparkle", "Sparkle on gold outline", function()
			return ns.db.raid.outlineSparkle ~= false
		end, function(v)
			ns.db.raid.outlineSparkle = v
			applyOption("raid")
		end)
	end
	addButton("RaidBoard", function()
		local mode = ns.db.raid.boardMode or "auto"
		if mode == "always" then return "PoM Board: Always show (click: Off)" end
		if mode == "off" then return "PoM Board: Off (click: Automatic fallback)" end
		return "PoM Board: Automatic fallback (click: Always show)"
	end, function()
		local mode = ns.db.raid.boardMode or "auto"
		if mode == "auto" then
			ns.db.raid.boardMode = "always"
		elseif mode == "always" then
			ns.db.raid.boardMode = "off"
		else
			ns.db.raid.boardMode = "auto"
		end
		applyOption("raid")
	end)

	if ns.PlayerIsPriest() then
		section("PRIEST")
		addCheck("PriestMirror", "Show the personal PoM Mirror (single holder display; hover the marked raid frame to heal)", function()
			return ns.db.priest.mirror ~= false
		end, function(v)
			ns.db.priest.mirror = v
			applyOption("priest")
		end)
		addCheck("PriestPlaceholder", "Show 'No PoM out' placeholder on the Mirror", function()
			return ns.db.priest.placeholder == true
		end, function(v)
			ns.db.priest.placeholder = v
			applyOption("priest")
		end)
	end

	section("LAYOUT AND DIAGNOSTICS")
	addButton("Unlock", function()
		if ns:IsUnlocked() then return "Layout: Unlocked - drag headers to move, bottom-right corners to resize (click to lock)" end
		return "Layout: Locked (click to move or resize Mirror / PoM Board)"
	end, function()
		if ns.InCombat() then
			ns.Print("The layout cannot be unlocked in combat.")
			return
		end
		ns:SetUnlocked(not ns:IsUnlocked())
	end)
	local rowX = 18
	local rescan = newButton(panel, "PomAnchorOptRescan", "Rescan frames", rowX, y, 200, 24, function()
		ns:SetUnlocked(ns:IsUnlocked()) -- no-op refresh of handles
		ns:Apply()
		ns.Print("Rescanned frames.")
	end)
	local status = newButton(panel, "PomAnchorOptStatus", "Print status", 228, y, 204, 24, function()
		UI.Status()
	end)
	y = y - 34

	local help = panel:CreateFontString(nil, "OVERLAY")
	if help.SetFontObject and _G.GameFontHighlightSmall then help:SetFontObject(_G.GameFontHighlightSmall) end
	help:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y)
	help:SetWidth(414)
	help:SetJustifyH("LEFT")
	help:SetText("Commands: /pom options · /pom unlock · /pom lock · /pom rescan · /pom board · /pom status · /pom reset · /pom hover · /pom othertest\nUnlocked: drag a header to move, drag the bottom-right corner to resize. /pom othertest cycles the other-priest filter for diagnosis.")

	refreshRows = function()
		if not panel then return end
		for _, row in ipairs(rows) do
			if row.label then
				row.frame:SetLabel(row.label())
			elseif row.frame.SetChecked then
				row.frame:SetChecked(row.get() and true or false)
			end
		end
		if close then close:SetAlpha(1) end
	end

	if UISpecialFrames then
		local found = false
		for _, n in ipairs(UISpecialFrames) do if n == "PomAnchorOptions" then found = true end end
		if not found then UISpecialFrames[#UISpecialFrames + 1] = "PomAnchorOptions" end
	end
	panel:Hide() -- freshly created frames start shown; /pom must open it, not close it
	return panel
end

function UI.Toggle()
	ensureDB()
	local p = buildPanel()
	if p:IsShown() then
		p:Hide()
	else
		p:Show()
		refreshPanel()
	end
end

function UI.OnLogin()
	-- The panel is created lazily by /pom.
end

function UI.Status()
	ensureDB()
	local lines = {}
	lines[#lines + 1] = ("PoM Anchor %s - %s player (%s)"):format(ns.VERSION, tostring(ns.PlayerClass() or "?"), tostring(ns.db and ns.db.modules and "modules configured" or "no settings"))
	for _, id in ipairs(ns.moduleOrder) do
		local mod = ns.modules[id]
		local state = mod.enabled and "enabled" or (ns:ModuleEligible(id) and "disabled" or "not needed for this character")
		lines[#lines + 1] = ("%s: %s"):format(mod.title or id, state)
		if type(mod.Status) == "function" then
			local ok, text = pcall(mod.Status, mod)
			if ok and type(text) == "string" and text ~= "" then lines[#lines + 1] = "  " .. text end
		end
	end
	for _, line in ipairs(lines) do ns.Print(line) end
end

function UI.ResetPositions()
	ensureDB()
	ns.db.priest.mirrorPoint = { "CENTER", "CENTER", 0, -170 }
	ns.db.priest.mirrorScale = 1
	ns.db.boardPoint = { "CENTER", "CENTER", 0, -300 }
	ns.db.boardScale = 1
	ns:Apply()
	ns.Print("Mirror and PoM Board positions and sizes reset.")
end

function UI.CycleBoard()
	ensureDB()
	local mode = ns.db.raid.boardMode or "auto"
	if mode == "auto" then
		ns.db.raid.boardMode = "always"
	elseif mode == "always" then
		ns.db.raid.boardMode = "off"
	else
		ns.db.raid.boardMode = "auto"
	end
	ns:Apply("raid")
	ns.Print("PoM Board mode: " .. ns.db.raid.boardMode)
end

local function handleSlash(msg)
	ensureDB()
	local cmd = (msg or ""):lower():match("^%s*(%S*)")
	if cmd == "" or cmd == "options" or cmd == "config" then
		if ns.OpenPackPage and ns.OpenPackPage() then return end
		UI.Toggle()
	elseif cmd == "unlock" then
		if ns.InCombat() then
			ns.Print("The layout cannot be unlocked in combat.")
		else
			ns:SetUnlocked(true)
			ns.Print("Layout unlocked. Drag a header to move or its bottom-right corner to resize; use /pom lock when done.")
		end
	elseif cmd == "lock" then
		if ns.InCombat() then
			ns.Print("The layout cannot be locked in combat.")
		else
			ns:SetUnlocked(false)
			ns.Print("Layout locked. The Mirror header and PoM Board header no longer take mouse input.")
		end
	elseif cmd == "rescan" then
		ns:Apply()
		ns.Print("Rescanned frames. /pom status for details.")
	elseif cmd == "status" then
		UI.Status()
	elseif cmd == "board" then
		UI.CycleBoard()
	elseif cmd == "reset" then
		UI.ResetPositions()
	elseif cmd == "hover" then
		if ns.Diagnostics then ns.Diagnostics.Toggle() else ns.Print("Hover diagnostics are not loaded.") end
	elseif cmd == "hoverdump" then
		if ns.Diagnostics then ns.Diagnostics.Dump() else ns.Print("Hover diagnostics are not loaded.") end
	elseif cmd == "mem" then
		if ns.Diagnostics and ns.Diagnostics.Memory then
			ns.Diagnostics.Memory()
		else
			ns.Print("Memory diagnostics are not loaded.")
		end
	elseif cmd == "othertest" then
		local raid = ns.modules.raid
		if raid and raid.enabled and type(raid.CycleOtherFilter) == "function" then
			raid:CycleOtherFilter()
		else
			ns.Print("Raid Badges module is not enabled.")
		end
	elseif cmd == "debug" then
		ns.debug = not ns.debug
		ns.Print("Debug logging " .. (ns.debug and "on" or "off") .. ".")
	else
		ns.Print("Commands: /pom [options] | unlock | lock | rescan | board | status | reset | hover | hoverdump | mem | othertest | debug")
	end
	refreshPanel()
end

SLASH_POMANCHOR1 = "/pom"
SLASH_POMANCHOR2 = "/pomanchor"
SlashCmdList["POMANCHOR"] = handleSlash

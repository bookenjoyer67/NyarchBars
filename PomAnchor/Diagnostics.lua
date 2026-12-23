-- PoM Anchor - Core: /pom hover diagnostic
-- Read-only inspector for the Mirror's mouseover behaviour. It creates no cast actions and never
-- changes the Mirror. While active it shows what frames are under the cursor, what UnitIsUnit says
-- @mouseover resolves to, and a normal secure-unit test square to compare against.
local ns = _G.PomAnchor

local D = {}
ns.Diagnostics = D

local active = false
local panel, control, eventFrame
local lastSig, pendingSig, stableTicks = nil, nil, 0

local function safe(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, a, b, c, d = pcall(fn, ...)
	if not ok then return nil end
	if issecretvalue and issecretvalue(a) then return nil end
	return a, b, c, d
end

local function safeBool(fn, ...)
	local v = safe(fn, ...)
	if type(v) == "boolean" then return v end
	return nil
end

local function safeStr(fn, ...)
	local v = safe(fn, ...)
	if type(v) == "string" then return v end
	return nil
end

local function onOff(v)
	if v == true then return "on" end
	if v == false then return "off" end
	return "?"
end

local function setFont(fs, size)
	if not fs or not fs.SetFont then return end
	local font = (STANDARD_TEXT_FONT and STANDARD_TEXT_FONT ~= "" and STANDARD_TEXT_FONT) or "Fonts\\FRIZQT__.TTF"
	if pcall(fs.SetFont, fs, font, size or 11, "OUTLINE") then return end
	if fs.SetFontObject and _G.GameFontHighlightSmall then pcall(fs.SetFontObject, fs, _G.GameFontHighlightSmall) end
end

local function unitNameSafe(unit)
	if not unit then return "none" end
	local name = safeStr(UnitName, unit)
	if name and name ~= "" and name ~= UNKNOWNOBJECT then return name end
	if GetUnitName then
		local alt = safeStr(GetUnitName, unit, true)
		if alt and alt ~= "" and alt ~= UNKNOWNOBJECT then return alt end
	end
	return "?"
end

local function getHits()
	local hits = {}
	if type(GetMouseFoci) == "function" then
		local ok, a, b, c = pcall(GetMouseFoci)
		if ok then
			if type(a) == "table" then
				for i = 1, math.min(#a, 4) do hits[#hits + 1] = a[i] end
			else
				for _, v in ipairs({ a, b, c }) do
					if v ~= nil and #hits < 4 then hits[#hits + 1] = v end
				end
			end
		end
	end
	if #hits == 0 and type(GetMouseFocus) == "function" then
		local f = safe(GetMouseFocus)
		if f then hits[1] = f end
	end
	return hits
end

-- Finds our own diagnostic tags on the frame or one of its first ancestors.
local function findTag(frame)
	local p = frame
	local owned
	for _ = 1, 7 do
		if not p then break end
		local role = rawget(p, "pomDiagRole")
		local unit = rawget(p, "pomDiagUnit")
		owned = owned or rawget(p, "pomAnchorOwned")
		if role then return role, unit, owned end
		p = safe(p.GetParent, p)
	end
	return nil, nil, owned
end

local function describe(frame)
	if not frame then return "nil" end
	local role, tagUnit, owned = findTag(frame)
	local typeName = safeStr(frame.GetObjectType, frame) or "?"
	local debugName = safeStr(frame.GetDebugName, frame) or safeStr(frame.GetName, frame)
	local attrUnit = safe(frame.GetAttribute, frame, "unit")
	local mouse = safeBool(frame.IsMouseEnabled, frame)
	local forbidden = safeBool(frame.IsForbidden, frame)
	local aspect = safeBool(frame.HasAnyForbiddenAspect, frame)
	local level = safe(frame.GetFrameLevel, frame)
	local parts = {}
	parts[#parts + 1] = role or (type(owned) == "string" and owned) or debugName or typeName
	if role and tagUnit then parts[#parts + 1] = "slotUnit=" .. tostring(tagUnit) end
	if debugName and debugName ~= parts[1] then parts[#parts + 1] = "name=" .. debugName end
	parts[#parts + 1] = "type=" .. typeName
	parts[#parts + 1] = "unitAttr=" .. (attrUnit ~= nil and tostring(attrUnit) or "nil")
	parts[#parts + 1] = "mouse=" .. onOff(mouse)
	parts[#parts + 1] = "forbidden=" .. onOff(forbidden)
	if aspect ~= nil then parts[#parts + 1] = "aspect=" .. onOff(aspect) end
	if type(level) == "number" then parts[#parts + 1] = "lvl=" .. tostring(level) end
	return table.concat(parts, " ")
end

-- Builds the full diagnostic snapshot. Returns a table with lines plus plain fields for chat output.
local function snapshot()
	local hits = getHits()
	local controlHit, underUnit = false, nil
	for i, f in ipairs(hits) do
		local role = findTag(f)
		if role == "control" then controlHit = true end
		if i == 1 or not underUnit then
			local u = safe(f.GetAttribute, f, "unit")
			if type(u) ~= "string" then u = rawget(f, "unit") end
			if type(u) == "string" then underUnit = u end
		end
	end

	local mExists = safeBool(UnitExists, "mouseover")
	local mouseoverName = unitNameSafe("mouseover")
	local function matches(unit)
		if not unit then return nil end
		return safeBool(UnitIsUnit, "mouseover", unit)
	end
	local attrMatch = matches(underUnit)
	local controlMatch = matches("player")

	local lines = {}
	lines[#lines + 1] = "PoM Anchor hover diagnostic   (/pom hover to close)"
	if #hits == 0 then
		lines[#lines + 1] = "Under cursor: none (no mouse-enabled frame returned)"
	else
		local desc = {}
		for i = 1, math.min(#hits, 2) do desc[#desc + 1] = describe(hits[i]) end
		lines[#lines + 1] = "Under cursor: " .. table.concat(desc, "  ||  ")
	end
	if underUnit then
		local state = attrMatch == true and "YES" or (attrMatch == false and "NO" or "UNKNOWN")
		lines[#lines + 1] = ("Under-cursor unitAttr=%s | @mouseover=%s | UnitIsUnit(mouseover,%s)=%s"):format(
			underUnit, mouseoverName, underUnit, state)
	elseif #hits > 0 then
		lines[#lines + 1] = "Under-cursor frame has no unit attribute"
	else
		lines[#lines + 1] = "Hover a marked raid frame, or the green Hover TEST (player) square"
	end
	local cState = controlMatch == true and "YES" or (controlMatch == false and "NO" or "UNKNOWN")
	lines[#lines + 1] = ("Control test (hover the green TEST square, unit=player): UnitIsUnit(mouseover,player)=%s%s"):format(
		cState, controlHit and "  [cursor is on control]" or "")
	if mExists == false then
		lines[#lines + 1] = "@mouseover currently empty (UnitExists(\"mouseover\") = false)"
	else
		lines[#lines + 1] = "@mouseover unit: " .. mouseoverName
	end
	return {
		lines = lines, attrUnit = underUnit, attrMatch = attrMatch, controlHit = controlHit,
		controlMatch = controlMatch, mouseoverName = mouseoverName, hitCount = #hits, mExists = mExists,
	}
end

local function updateReadout()
	if not active or not panel then return end
	local snap = snapshot()
	if panel.text and panel.text.SetText then
		panel.text:SetText(table.concat(snap.lines, "\n"))
	end

	-- Print to chat only after the result has been stable for two update ticks (~0.2s). This removes
	-- the transient first-frame NO when the cursor first enters a frame before @mouseover updates.
	local sig = table.concat({
		tostring(snap.attrUnit), tostring(snap.attrMatch), tostring(snap.controlHit),
		tostring(snap.controlMatch), tostring(snap.mouseoverName), tostring(snap.mExists),
	}, "|")
	if sig ~= pendingSig then
		pendingSig, stableTicks = sig, 0
	else
		stableTicks = stableTicks + 1
	end
	if stableTicks >= 2 and sig ~= lastSig then
		lastSig = sig
		if snap.attrUnit or snap.controlHit then
			for _, line in ipairs(snap.lines) do ns.Print("|cff9fd8ff" .. line .. "|r") end
		end
	end
	return snap
end

local function ensurePanel()
	if panel then return panel end
	panel = CreateFrame("Frame", "PomAnchorHoverDiag", UIParent)
	ns.MarkOwned(panel, "hoverDiag")
	panel:SetSize(760, 130)
	panel:SetPoint("TOP", UIParent, "TOP", 0, -150)
	panel:SetFrameStrata("DIALOG")
	panel:EnableMouse(false)
	panel.bg = panel:CreateTexture(nil, "BACKGROUND")
	panel.bg:SetAllPoints(panel)
	panel.bg:SetColorTexture(0.02, 0.025, 0.035, 0.92)
	local title = panel:CreateFontString(nil, "OVERLAY")
	setFont(title, 11)
	title:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -8)
	title:SetText("PoM Anchor hover diagnostic   /pom hover to close")
	if title.SetTextColor then title:SetTextColor(0.55, 0.86, 0.96, 1) end
	panel.text = panel:CreateFontString(nil, "OVERLAY")
	setFont(panel.text, 10)
	panel.text:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -28)
	panel.text:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 8)
	if panel.text.SetJustifyH then panel.text:SetJustifyH("LEFT") end
	if panel.text.SetWordWrap then panel.text:SetWordWrap(panel.text, true) end
	panel.text:SetText("")
	panel:SetScript("OnUpdate", function(self, elapsed)
		self.pomElapsed = (self.pomElapsed or 0) + elapsed
		if self.pomElapsed < 0.1 then return end
		self.pomElapsed = 0
		updateReadout()
	end)
	panel:Hide()
	return panel
end

local function ensureControl()
	if control then return control end
	if ns.InCombat() then return nil end
	local ok, b = pcall(CreateFrame, "Button", "PomAnchorHoverControl", UIParent, "SecureUnitButtonTemplate")
	if not ok or not b then return nil end
	ns.MarkOwned(b, "hoverControl")
	rawset(b, "pomDiagRole", "control")
	b:SetSize(148, 30)
	b:SetFrameStrata("DIALOG")
	b:SetFrameLevel(500)
	local mirror = _G.PomAnchorMirror
	if mirror then
		pcall(b.SetPoint, b, "TOPRIGHT", mirror, "TOPLEFT", -12, 0)
	else
		pcall(b.SetPoint, b, "CENTER", UIParent, "CENTER", -380, 0)
	end
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.bg:SetColorTexture(0.10, 0.32, 0.16, 0.95)
	b.label = b:CreateFontString(nil, "OVERLAY")
	setFont(b.label, 10)
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	b.label:SetText("Hover TEST (player)")
	if b.label.SetTextColor then b.label:SetTextColor(0.85, 1, 0.88, 1) end
	b:SetAttribute("unit", "player")
	rawset(b, "unit", "player")
	b:RegisterForClicks("AnyUp") -- no type1/spell attributes: clicking does nothing, hovering sets mouseover
	b:EnableMouse(true)
	if b.SetMouseMotionEnabled then pcall(b.SetMouseMotionEnabled, b, true) end
	b:SetAlpha(0.95)
	return b
end

local function ensureEvents()
	if eventFrame then return end
	eventFrame = CreateFrame("Frame")
	eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	eventFrame:SetScript("OnEvent", function()
		if control and rawget(control, "pomPendingHide") and not ns.InCombat() then
			rawset(control, "pomPendingHide", nil)
			pcall(control.Hide, control)
		end
	end)
end

function D.Start()
	ensureEvents()
	if ns.InCombat() then
		ns.Print("Hover diagnostics can only be started out of combat.")
		return
	end
	local ok, err = xpcall(function()
		local p = ensurePanel()
		control = ensureControl()
		active = true
		lastSig, pendingSig, stableTicks = nil, nil, 0
		if control then
			rawset(control, "pomPendingHide", nil)
			pcall(control.Show, control)
		end
		p:Show()
		updateReadout()
	end, debug and debug.traceback or function(e) return e end)
	if not ok then
		active = false
		if panel then pcall(panel.Hide, panel) end
		ns.Print("Hover diagnostics failed: " .. tostring(err))
		return
	end
	ns.Print("Hover diagnostic on. Hover a marked raid frame, then the green 'Hover TEST (player)' square. Settled results print here. /pom hover to close.")
end

function D.Stop()
	active = false
	if panel then pcall(panel.Hide, panel) end
	if control then
		if ns.InCombat() then
			rawset(control, "pomPendingHide", true)
		else
			pcall(control.Hide, control)
		end
	end
	ns.Print("Hover diagnostic off.")
end

function D.Toggle()
	if active then D.Stop() else D.Start() end
end

function D.Dump()
	if ns.InCombat() then
		ns.Print("Hover diagnostics can only be started out of combat.")
		return
	end
	local snap = snapshot()
	for _, line in ipairs(snap.lines) do ns.Print("|cff9fd8ff" .. line .. "|r") end
end

local function memorySnapshot()
	local before = collectgarbage("count")
	collectgarbage("collect")
	local after = collectgarbage("count")
	local stats = {
		luaKB = after, reclaimedKB = before - after,
		containers = 0, containersEnabled = 0, containersRetired = 0,
		frames = 0, textures = 0, fonts = 0, cooldowns = 0,
		badgeSlots = 0, mirrorSlots = 0, outlineSlots = 0, sparkles = 0,
	}
	local seen = {}
	local function addObject(obj)
		if not obj or seen[obj] then return end
		seen[obj] = true
		local okT, objectType = pcall(obj.GetObjectType, obj)
		objectType = okT and type(objectType) == "string" and objectType or rawget(obj, "kind") or "Frame"
		if objectType == "Texture" then
			stats.textures = stats.textures + 1
		elseif objectType == "FontString" then
			stats.fonts = stats.fonts + 1
		elseif objectType == "Cooldown" then
			stats.cooldowns = stats.cooldowns + 1
		else
			stats.frames = stats.frames + 1
		end
		local role = rawget(obj, "pomAnchorOwned")
		if role == "outlineSlot" or (role == "slot" and obj.pomName) then
			if role == "outlineSlot" then
				stats.outlineSlots = stats.outlineSlots + 1
				if obj.pomSparkles then stats.sparkles = stats.sparkles + #obj.pomSparkles end
			else
				stats.mirrorSlots = stats.mirrorSlots + 1
			end
		elseif role == "slot" then
			stats.badgeSlots = stats.badgeSlots + 1
		end
		for _, method in ipairs({ "GetChildren", "GetRegions" }) do
			local fn = obj[method]
			if type(fn) == "function" then
				local okC, children = pcall(function() return { fn(obj) } end)
				if okC and type(children) == "table" then
					for i = 1, #children do addObject(children[i]) end
				end
			end
		end
	end
	local roots = {}
	for obj in pairs(ns.ownedFrames or {}) do
		if rawget(obj, "pomKind") then
			stats.containers = stats.containers + 1
			if rawget(obj, "pomRetired") then
				stats.containersRetired = stats.containersRetired + 1
			else
				if rawget(obj, "pomEnabled") then stats.containersEnabled = stats.containersEnabled + 1 end
				roots[#roots + 1] = obj
			end
		elseif not rawget(obj, "pomRetired") then
			roots[#roots + 1] = obj
		end
	end
	for _, obj in ipairs(roots) do addObject(obj) end
	return stats
end

function D.Memory()
	local stats = memorySnapshot()
	local lines = {}
	lines[#lines + 1] = ("Lua heap: %.1f KB after GC (%.1f KB reclaimed)"):format(stats.luaKB, math.max(0, stats.reclaimedKB))
	if type(GetAddOnMemoryUsage) == "function" and type(UpdateAddOnMemoryUsage) == "function" then
		pcall(UpdateAddOnMemoryUsage)
		local total = 0
		for _, name in ipairs({ "NyarchBars" }) do
			local ok, kb = pcall(GetAddOnMemoryUsage, name)
			if ok and type(kb) == "number" then total = total + kb end
		end
		if total > 0 then lines[#lines + 1] = ("Addon memory API: %.1f KB"):format(total) end
	end
	lines[#lines + 1] = ("Live owned UI: %d frames/buttons, %d textures, %d fonts, %d cooldowns"):format(
		stats.frames, stats.textures, stats.fonts, stats.cooldowns)
	lines[#lines + 1] = ("Aura containers: %d live (%d enabled), %d retired"):format(
		stats.containers - stats.containersRetired, stats.containersEnabled, stats.containersRetired)
	lines[#lines + 1] = ("Slots: %d badge, %d Mirror, %d outline; %d outline sparkles"):format(
		stats.badgeSlots, stats.mirrorSlots, stats.outlineSlots, stats.sparkles)
	for _, line in ipairs(lines) do ns.Print(line) end
	return stats
end

function D.IsActive()
	return active
end

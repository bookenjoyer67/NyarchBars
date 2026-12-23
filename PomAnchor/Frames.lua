-- PoM Anchor - Core: group units and universal raid/party frame discovery
-- Finds the visible secure unit buttons that belong to whichever frame addon is active. The addon
-- never changes, hooks, hides or reparents those buttons; it only anchors its own overlay to them.
local ns = _G.PomAnchor

local F = {}
ns.Frames = F

local function plain(v)
	if type(v) == "table" and issecretvalue and issecretvalue(v) then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

local function callPlain(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	return plain(v)
end

function F.IsGroupUnit(unit)
	return type(unit) == "string" and (
		unit == "player" or unit == "pet"
		or unit:match("^party%d+$") ~= nil or unit:match("^raid%d+$") ~= nil
		or unit:match("^partypet%d+$") ~= nil or unit:match("^raidpet%d+$") ~= nil
	)
end

local function unitExists(unit)
	local ok, v = pcall(UnitExists, unit)
	return ok and v == true
end

local function sameUnit(a, b)
	local ok, v = pcall(UnitIsUnit, a, b)
	return ok and v == true
end

local function petsEnabled()
	return not (ns.db and ns.db.raid and ns.db.raid.trackPets == false)
end

-- Canonical units used by our aura containers: "player", the other group members, then existing
-- player pets ("pet" for the player's own pet, party pets, raid pets). Pet frame buttons are matched
-- to these by GUID/name later just like player frames.
function F.GetUnits()
	local units = { "player" }
	local others, pets = {}, {}
	local withPets = petsEnabled()
	if IsInRaid and IsInRaid() then
		local n = tonumber(callPlain(GetNumGroupMembers)) or 0
		for i = 1, math.min(n, 40) do
			local u = "raid" .. i
			if not sameUnit(u, "player") then others[#others + 1] = u end
			if withPets then
				local pu = "raidpet" .. i
				-- The player's own pet also appears as raidpetN; keep it once, as "pet".
				if unitExists(pu) and not sameUnit(pu, "pet") then pets[#pets + 1] = pu end
			end
		end
	else
		local n = tonumber(callPlain(GetNumSubgroupMembers)) or 0
		for i = 1, math.min(n, 4) do
			others[#others + 1] = "party" .. i
			if withPets then
				local pu = "partypet" .. i
				if unitExists(pu) then pets[#pets + 1] = pu end
			end
		end
	end
	if withPets and unitExists("pet") and not sameUnit("pet", "player") then
		pets[#pets + 1] = "pet"
	end
	for _, u in ipairs(others) do units[#units + 1] = u end
	for _, u in ipairs(pets) do units[#units + 1] = u end
	return units, others
end

-- A stable identity for a unit or a unit token from another frame addon. GUIDs are preferred because
-- party unit indices are ordered differently on different clients; names are the fallback.
function F.Identity(unit)
	if type(unit) ~= "string" then return nil end
	local guid = callPlain(UnitGUID, unit)
	if type(guid) == "string" and guid ~= "" then return "guid:" .. guid end
	local name = ns.UnitName(unit)
	if name then return "name:" .. string.lower(name) end
	return nil
end

local function frameIsVisible(frame)
	local okS, shown = pcall(frame.IsShown, frame)
	if okS and shown == false then return false end
	local okV, visible = pcall(frame.IsVisible, frame)
	if okV and visible == false then return false end
	return true
end

local function frameName(frame)
	local ok, name = pcall(frame.GetName, frame)
	if ok and type(name) == "string" and name ~= "" then return name end
	local okD, debugName = pcall(frame.GetDebugName, frame)
	if okD and type(debugName) == "string" then return debugName end
	return nil
end

local function isEUI(frame, hint)
	if hint and hint[frame] then return true end
	local p = frame
	for _ = 1, 8 do
		if not p then break end
		local name = frameName(p)
		if name and (name:match("^ERF") or name:match("^Ellesmere") or name:match("^EUI")) then return true end
		local ok, parent = pcall(p.GetParent, p)
		if not ok then break end
		p = parent
	end
	return false
end

local function collectFrames()
	local list, seen = {}, {}
	local hint = {}
	local function add(f)
		if f and not seen[f] then
			seen[f] = true
			list[#list + 1] = f
		end
	end

	-- Preferred first-class path for EllesmereUI: its named raid/party headers and self button.
	if _G then
		for i = 1, 8 do
			local hdr = _G["ERFGroupHeader" .. i]
			if hdr then
				hint[hdr] = true
				add(hdr)
				local ok, kids = pcall(function() return { hdr:GetChildren() } end)
				if ok and type(kids) == "table" then
					for _, child in ipairs(kids) do hint[child] = true; add(child) end
				end
				for j = 1, 40 do
					local child = hdr[j]
					if child then hint[child] = true; add(child) end
				end
			end
		end
		for _, globalName in ipairs({ "ERFFlatHeader", "ERFPartyHeader", "ERFPartySelfButton" }) do
			local hdr = _G[globalName]
			if hdr then
				hint[hdr] = true
				add(hdr)
				local ok, kids = pcall(function() return { hdr:GetChildren() } end)
				if ok and type(kids) == "table" then
					for _, child in ipairs(kids) do hint[child] = true; add(child) end
				end
				for j = 1, 40 do
					local child = hdr[j]
					if child then hint[child] = true; add(child) end
				end
			end
		end
	end

	-- Universal path: every frame in the client. Unit buttons are found by their "unit" attribute.
	if type(EnumerateFrames) == "function" then
		local f, guard = nil, 0
		local ok = pcall(function()
			f = EnumerateFrames()
			while f and guard < 30000 do
				guard = guard + 1
				add(f)
				f = EnumerateFrames(f)
			end
		end)
		if not ok then
			-- A partial enumeration is still useful; the EUI hints and named headers were added above.
		end
	end
	return list, hint
end

local function screenCheck(frame)
	local w, h = callPlain(frame.GetWidth, frame), callPlain(frame.GetHeight, frame)
	if type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
	if w < 12 or h < 12 or w > 650 or h > 320 then return nil end
	local alpha = callPlain(frame.GetAlpha, frame)
	if type(alpha) == "number" and alpha <= 0.05 then return nil end
	local fullyOnScreen, partlyOnScreen = true, true
	local left, right = callPlain(frame.GetLeft, frame), callPlain(frame.GetRight, frame)
	local top, bottom = callPlain(frame.GetTop, frame), callPlain(frame.GetBottom, frame)
	if type(left) == "number" and type(right) == "number" and type(top) == "number" and type(bottom) == "number" then
		local sw = (UIParent and callPlain(UIParent.GetWidth, UIParent)) or (GetScreenWidth and callPlain(GetScreenWidth)) or 1920
		local sh = (UIParent and callPlain(UIParent.GetHeight, UIParent)) or (GetScreenHeight and callPlain(GetScreenHeight)) or 1080
		if type(sw) ~= "number" or sw <= 0 then sw = 1920 end
		if type(sh) ~= "number" or sh <= 0 then sh = 1080 end
		fullyOnScreen = right > 0 and left < sw and top < sh and bottom > 0
		partlyOnScreen = fullyOnScreen
		if right <= 0 or left >= sw or top <= 0 or bottom >= sh then return nil, "offscreen" end
	end
	return { w = w, h = h, fullyOnScreen = fullyOnScreen, partlyOnScreen = partlyOnScreen, alpha = alpha }
end

-- Returns anchors[canonicalUnit] = { button, unitAttr, source, score, width, height }, plus info.
-- info.targets[canonicalUnit] lists every usable button for that unit (highest score first), so a
-- unit shown on both its own frame and a party/raid self frame can be marked on all of them.
function F.Discover()
	local units = F.GetUnits()
	local byIdent = {}
	for _, unit in ipairs(units) do
		local ident = F.Identity(unit)
		if ident then byIdent[ident] = unit end
	end

	local anchors, allCandidates, targets = {}, {}, {}
	local frames, hint = collectFrames()
	local seenButtons = {}

	for _, frame in ipairs(frames) do
		if type(frame.GetAttribute) == "function" then
			local unitAttr = callPlain(frame.GetAttribute, frame, "unit")
			if F.IsGroupUnit(unitAttr) and not seenButtons[frame] and not ns.IsOwned(frame) then
				seenButtons[frame] = true
				local forbidden = callPlain(frame.IsForbidden, frame)
				if forbidden ~= true and frameIsVisible(frame) then
					local geom = screenCheck(frame)
					if geom then
						local ident = F.Identity(unitAttr)
						local canonical = ident and byIdent[ident] or nil
						if canonical then
							local eui = isEUI(frame, hint)
							local level = tonumber(callPlain(frame.GetFrameLevel, frame)) or 0
							local mouse = callPlain(frame.IsMouseEnabled, frame)
							local score = 0
							if eui then score = score + 100 end
							if unitAttr == canonical then score = score + 20 end
							if mouse then score = score + 10 end
							if geom.fullyOnScreen then score = score + 15 end
							if geom.h >= 18 and geom.h <= 110 and geom.w >= 24 and geom.w <= 280 then score = score + 10 end
							score = score + math.min(level, 500) / 1000
							local cand = {
								button = frame, unit = canonical, unitAttr = unitAttr,
								source = eui and "EllesmereUI" or "frame button",
								score = score, width = geom.w, height = geom.h, level = level,
								eui = eui, name = frameName(frame),
							}
							allCandidates[#allCandidates + 1] = cand
							local list = targets[canonical]
							if not list then list = {}; targets[canonical] = list end
							list[#list + 1] = cand
							local best = anchors[canonical]
							if not best or cand.score > best.score then anchors[canonical] = cand end
						end
					end
				end
			end
		end
	end

	local function byScore(a, b) return a.score > b.score end
	table.sort(allCandidates, byScore)
	for _, list in pairs(targets) do table.sort(list, byScore) end
	return anchors, { candidates = allCandidates, targets = targets, framesScanned = #frames, units = units }
end

function F.Describe(anchors, info)
	local parts = {}
	for _, unit in ipairs((info and info.units) or {}) do
		local a = anchors and anchors[unit]
		local label = ns.UnitName(unit) or unit
		if a then
			parts[#parts + 1] = ("%s -> %s (%dx%d, %s)"):format(label, a.source, math.floor(a.width or 0), math.floor(a.height or 0), a.name or "unnamed")
		else
			parts[#parts + 1] = ("%s -> PoM Board (no usable frame button found)"):format(label)
		end
	end
	if #parts == 0 then return "no group units" end
	return table.concat(parts, "; ")
end

-- Parent-chain ownership check for debug and adapter safety.
function F.FrameOwnerName(frame)
	local p = frame
	for _ = 1, 8 do
		if not p then break end
		local name = frameName(p)
		if name then return name end
		local ok, parent = pcall(p.GetParent, p)
		if not ok then break end
		p = parent
	end
	return nil
end

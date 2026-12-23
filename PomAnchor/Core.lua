-- PoM Anchor - Core
-- Shared plumbing for the PoM Anchor package. No visible feature of its own.
local ADDON, pack = ...
local ns = pack.PomAnchor
if not ns then ns = {}; pack.PomAnchor = ns end

_G.PomAnchor = ns
ns.ADDON = ADDON
ns.VERSION = "0.1.15"
ns.modules = {}
ns.moduleOrder = {}
ns.ownedFrames = setmetatable({}, { __mode = "k" })
ns.unlocked = false

local unpack = unpack or table.unpack

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function copyDefaults(src, dst)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

function ns.DeepCopy(t)
	if type(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do out[k] = ns.DeepCopy(v) end
	return out
end

function ns.Defaults()
	return {
		version = 1,
		modules = { raid = true, priest = true },
		raid = {
			showOwn = true,
			showOthers = true,
			outlineOwn = true,
			outlineSparkle = true,
			trackPets = true,
			boardMode = "auto", -- auto | always | off
			badgeScale = 1,
			ownerTints = true,
		},
		priest = {
			mirror = true,
			placeholder = false,
			mirrorScale = 1,
			mirrorPoint = { "CENTER", "CENTER", 0, -170 },
			broadcastTint = true,
		},
		boardPoint = { "CENTER", "CENTER", 0, -300 },
		boardScale = 1,
		unlocked = false,
	}
end

function ns.InCombat()
	return (InCombatLockdown and InCombatLockdown()) and true or false
end

function ns.Print(msg)
	local text = "|cff40c8ffPoM Anchor|r: " .. tostring(msg)
	if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
		DEFAULT_CHAT_FRAME:AddMessage(text)
	elseif print then
		print(text)
	end
end

function ns.Safe(fn, ...)
	if type(fn) ~= "function" then return false, "not a function" end
	local ok, a, b, c, d = pcall(fn, ...)
	return ok, a, b, c, d
end

function ns.After(delay, fn)
	if not C_Timer or not C_Timer.After then return end
	C_Timer.After(delay, function()
		local ok, err = xpcall(fn, debug and debug.traceback or function(e) return e end)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end)
end

function ns.Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

function ns.MarkOwned(frame, tag)
	if frame then
		rawset(frame, "pomAnchorOwned", tag or true)
		ns.ownedFrames[frame] = true
	end
	return frame
end

function ns.IsOwned(frame)
	if not frame then return false end
	if ns.ownedFrames[frame] or rawget(frame, "pomAnchorOwned") then return true end
	local p = frame
	for _ = 1, 8 do
		if not p then break end
		if ns.ownedFrames[p] or rawget(p, "pomAnchorOwned") then return true end
		local ok, parent = pcall(p.GetParent, p)
		if not ok then break end
		p = parent
	end
	return false
end

function ns.PlayerClass()
	local ok, _, class = pcall(UnitClass, "player")
	if ok and type(class) == "string" then return class end
	return nil
end

function ns.PlayerIsPriest()
	return ns.PlayerClass() == "PRIEST"
end

function ns.PlayerIsHealer()
	local c = ns.PlayerClass()
	return c == "PRIEST" or c == "PALADIN" or c == "SHAMAN" or c == "DRUID"
end

function ns.UnitName(unit)
	local ok, name = pcall(UnitName, unit)
	if ok and type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT then return name end
	-- UnitName can come back empty/unavailable briefly while a roster is being built; GetUnitName is
	-- a second path to the same plain roster name.
	if GetUnitName then
		local ok2, name2 = pcall(GetUnitName, unit, true)
		if ok2 and type(name2) == "string" and name2 ~= "" and name2 ~= UNKNOWNOBJECT then return name2 end
	end
	return nil
end

function ns.UnitClass(unit)
	local ok, _, class = pcall(UnitClass, unit)
	if ok and type(class) == "string" then return class end
	return nil
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------
function ns.InitDB()
	if type(PomAnchorDB) ~= "table" then PomAnchorDB = {} end
	ns.db = copyDefaults(ns.Defaults(), PomAnchorDB)
	ns.db.unlocked = false
	PomAnchorDB = ns.db
end

function ns.dbReady()
	return type(ns.db) == "table"
end

-- Modules and feature switches
---------------------------------------------------------------------------
function ns:RegisterModule(spec)
	if type(spec) ~= "table" or type(spec.id) ~= "string" then return end
	if self.modules[spec.id] then return end
	self.modules[spec.id] = spec
	self.moduleOrder[#self.moduleOrder + 1] = spec.id
	spec.enabled = false
end

function ns:ModuleEnabled(id)
	local mod = self.modules[id]
	return mod ~= nil and mod.enabled == true
end

function ns:ModuleEligible(id)
	local mod = self.modules[id]
	if not mod then return false end
	if type(mod.eligible) == "function" then
		local ok, v = pcall(mod.eligible)
		return ok and v and true or false
	end
	return true
end

function ns:FeatureOn(id)
	if not self.db then return false end
	return not (self.db.modules and self.db.modules[id] == false)
end

function ns:EnableModule(id, silent)
	local mod = self.modules[id]
	if not mod or mod.enabled or not self:FeatureOn(id) then return end
	if not self:ModuleEligible(id) then return end
	mod.enabled = true
	if type(mod.Enable) == "function" then
		local ok, err = xpcall(function() mod:Enable() end, debug and debug.traceback or function(e) return e end)
		if not ok then
			mod.enabled = false
			ns.Print(("Could not start %s: %s"):format(mod.title or id, tostring(err)))
			if geterrorhandler then geterrorhandler()(err) end
			return
		end
	end
	if not silent then ns.Print(("%s enabled."):format(mod.title or id)) end
end

function ns:DisableModule(id, silent)
	local mod = self.modules[id]
	if not mod or not mod.enabled then return end
	if type(mod.Disable) == "function" then
		local ok, err = xpcall(function() mod:Disable() end, debug and debug.traceback or function(e) return e end)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end
	mod.enabled = false
	if not silent then ns.Print(("%s disabled."):format(mod.title or id)) end
end

function ns:SetFeature(id, enabled, silent)
	if not self.db then return end
	self.db.modules = self.db.modules or {}
	self.db.modules[id] = enabled and true or false
	if enabled then self:EnableModule(id, silent) else self:DisableModule(id, silent) end
end

function ns:Apply(id)
	if id and self.modules[id] then
		local mod = self.modules[id]
		if mod.enabled and type(mod.Refresh) == "function" then mod:Refresh() end
		return
	end
	for _, mid in ipairs(self.moduleOrder) do
		local mod = self.modules[mid]
		if mod and mod.enabled and type(mod.Refresh) == "function" then mod:Refresh() end
	end
end

function ns:SetUnlocked(v)
	self.unlocked = v and true or false
	if self.db then self.db.unlocked = false end
	for _, mid in ipairs(self.moduleOrder) do
		local mod = self.modules[mid]
		if mod and mod.enabled and type(mod.OnUnlockChanged) == "function" then
			pcall(mod.OnUnlockChanged, mod)
		end
	end
end

function ns:IsUnlocked()
	return self.unlocked == true
end

---------------------------------------------------------------------------
-- Position + drag helpers (used by the Mirror and the PoM Board)
---------------------------------------------------------------------------
function ns.RestorePosition(frame, saved, defaultPoint)
	frame:ClearAllPoints()
	local s = type(saved) == "table" and saved or defaultPoint
	local point = s[1] or "CENTER"
	local relative = s[2] or point
	local x, y = s[3] or 0, s[4] or 0
	frame:SetPoint(point, UIParent, relative, x, y)
end

function ns.SavePosition(frame, saved)
	if type(saved) ~= "table" then return end
	local point, _, relative, x, y = frame:GetPoint(1)
	if not point then return end
	saved[1], saved[2], saved[3], saved[4] = point, relative or point, x or 0, y or 0
end

-- A movable panel with a drag handle. The handle only takes mouse input while layout is unlocked,
-- so a locked Mirror/Board never swallows clicks meant for the game or the raid frames.
function ns.SetupMover(panel, handle, getSaved, defaultPoint)
	handle:EnableMouse(false)
	handle:RegisterForDrag("LeftButton")
	handle:SetScript("OnDragStart", function()
		if not ns:IsUnlocked() or ns.InCombat() then return end
		panel:StartMoving()
	end)
	handle:SetScript("OnDragStop", function()
		panel:StopMovingOrSizing()
		ns.SavePosition(panel, getSaved())
	end)
	ns.RestorePosition(panel, getSaved(), defaultPoint)
end

function ns.UpdateMover(panel, handle)
	local on = ns:IsUnlocked() and not ns.InCombat()
	if handle.EnableMouse then handle:EnableMouse(on) end
	if handle.SetAlpha then handle:SetAlpha(on and 1 or 0.55) end
	local hint = rawget(panel, "MoverHint")
	if type(hint) == "table" and hint.SetShown then hint:SetShown(on) end
end

-- Bottom-right resize corner. Only visible and mouse-enabled while the layout is unlocked and out
-- of combat. Dragging changes the panel's saved scale live.
function ns.UpdateResizeGrip(grip)
	if not grip then return end
	local on = ns:IsUnlocked() and not ns.InCombat()
	if grip.SetShown then pcall(grip.SetShown, grip, on) end
	if grip.EnableMouse then pcall(grip.EnableMouse, grip, on) end
end

function ns.SetupResizeGrip(panel, grip, getScale, setScale, minScale, maxScale)
	minScale, maxScale = minScale or 0.5, maxScale or 2.0
	grip:ClearAllPoints()
	grip:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -1, 1)
	grip:SetSize(16, 16)
	if grip.SetFrameLevel then
		pcall(grip.SetFrameLevel, grip, (panel:GetFrameLevel() or 1) + 60)
	end
	grip:RegisterForDrag("LeftButton")
	grip:SetScript("OnDragStart", function(self)
		if not ns:IsUnlocked() or ns.InCombat() then return end
		local cx, cy = GetCursorPosition()
		self.pomStartX, self.pomStartY = cx or 0, cy or 0
		self.pomStartScale = tonumber(getScale()) or 1
		self.pomDragging = true
	end)
	grip:SetScript("OnUpdate", function(self, elapsed)
		if not self.pomDragging then return end
		local cx, cy = GetCursorPosition()
		if not cx or not cy then return end
		local okU, uiScale = pcall(UIParent.GetEffectiveScale, UIParent)
		if not okU or type(uiScale) ~= "number" or uiScale <= 0 then uiScale = 1 end
		local dx = (cx - (self.pomStartX or cx)) / uiScale
		local dy = (cy - (self.pomStartY or cy)) / uiScale
		-- Moving the corner right/down grows the panel; left/up shrinks it. The divisor is chosen
		-- so a drag of roughly 110 pixels changes the scale by about 1.0 (a full 80px Mirror width).
		local scale = ns.Clamp((self.pomStartScale or 1) + (dx + dy) / 110, minScale, maxScale)
		setScale(scale)
	end)
	grip:SetScript("OnDragStop", function(self)
		self.pomDragging = false
	end)
	ns.UpdateResizeGrip(grip)
end

-- Small diagonal grip look, drawn from textures so it needs no font or atlas.
function ns.DecorateResizeGrip(grip)
	if not grip then return end
	grip.bg = grip:CreateTexture(nil, "BACKGROUND")
	grip.bg:SetAllPoints(grip)
	grip.bg:SetColorTexture(0.12, 0.13, 0.16, 0.92)
	for i = 1, 3 do
		local line = grip:CreateTexture(nil, "ARTWORK")
		local len = 3 + i * 3
		line:SetColorTexture(0.76, 0.80, 0.86, 0.95)
		line:SetSize(len, 2)
		line:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -2, 1 + (i - 1) * 4)
	end
	grip.isResizeGrip = true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
ns.eventFrame = eventFrame
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

eventFrame:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			ns.InitDB()
			if ns.Spells and ns.Spells.Resolve then ns.Spells.Resolve() end
		end
	elseif event == "PLAYER_LOGIN" then
		if not ns.db then ns.InitDB() end
		if ns.Spells and ns.Spells.Resolve then ns.Spells.Resolve() end
		for _, id in ipairs(ns.moduleOrder) do ns:EnableModule(id, true) end
		if ns.UI and ns.UI.OnLogin then ns.UI.OnLogin() end
	elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
		-- Move/resize handles must stop taking mouse input in combat even if the layout was left
		-- unlocked; after combat they come back if it is still unlocked.
		for _, id in ipairs(ns.moduleOrder) do
			local mod = ns.modules[id]
			if mod and mod.enabled and type(mod.OnUnlockChanged) == "function" then
				pcall(mod.OnUnlockChanged, mod)
			end
		end
	end
end)

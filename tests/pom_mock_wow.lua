-- Minimal WoW Forever mock for PomAnchor tests. No external dependencies.
local T = {
	now = 1000, frames = {}, timers = {}, messages = {},
	ownPom = {},    -- [unitToken] = true (the local player's PoM)
	otherPom = {},  -- [unitToken] = number of other priests' PoMs
	auras = {},     -- [unitToken] = readable out-of-combat aura list
	lockdown = false, units = {}, inRaid = true, class = "PRIEST",
}
_G.T = T

local function noop() end
unpack = unpack or table.unpack
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function GetTime() return T.now end
UNKNOWNOBJECT = "Unknown"
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
GameFontNormal = {}
GameFontNormalLarge = {}
GameFontRegular = {}
RAID_CLASS_COLORS = {
	PRIEST = { r = 1, g = 1, b = 1 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
	PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, DRUID = { r = 1, g = 0.49, b = 0.04 },
}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) T.messages[#T.messages + 1] = text end }
SlashCmdList = {}
UISpecialFrames = {}
function issecretvalue() return false end
function InCombatLockdown() return T.lockdown end
T.cursorX, T.cursorY = 0, 0
function GetCursorPosition() return T.cursorX, T.cursorY end
T.stateDrivers = {}
function RegisterStateDriver(frame, stateid, rule)
	T.stateDrivers[frame] = { stateid = stateid, rule = rule }
end

C_Timer = { After = function(delay, fn) T.timers[#T.timers + 1] = { at = T.now + delay, fn = fn } end }

local function runTimers(limit)
	local guard = 0
	while guard < 1000 do
		guard = guard + 1
		local pick
		for i, tm in ipairs(T.timers) do
			if tm.at <= T.now and (not pick or tm.at < pick.at) then pick = tm end
		end
		if not pick then break end
		for i, tm in ipairs(T.timers) do if tm == pick then table.remove(T.timers, i) break end end
		pick.fn()
		if limit and guard >= limit then break end
	end
end
function T.advance(seconds)
	T.now = T.now + (seconds or 0.2)
	runTimers()
	for _, f in ipairs(T.frames) do
		if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds or 0.2) end
	end
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local methods = {}
local backdropMethods = {
	SetBackdrop = function(self, backdrop) self.backdrop = backdrop end,
	SetBackdropBorderColor = function(self, r, g, b, a) self.backdropBorderColor = { r = r, g = g, b = b, a = a or 1 } end,
	SetBackdropColor = function(self, r, g, b, a) self.backdropColor = { r = r, g = g, b = b, a = a or 1 } end,
}
local function templateHasBackdrop(template)
	if type(template) == "string" then
		return template:find("BackdropTemplate", 1, true) ~= nil
	elseif type(template) == "table" then
		for _, name in ipairs(template) do
			if type(name) == "string" and name:find("BackdropTemplate", 1, true) then return true end
		end
	end
	return false
end
local frameMT = { __index = function(t, k)
	if backdropMethods[k] then
		if t.backdropCapable then return backdropMethods[k] end
		return nil
	end
	if methods[k] then return methods[k] end
	if type(k) == "string" and k:match("^%u") then return noop end
	return nil
end }

local function newFrame(kind, name, parent, template)
	local f = {
		kind = kind or "Frame", name = name, parent = parent, template = template,
		backdropCapable = templateHasBackdrop(template),
		shown = true, children = {}, attrs = {}, scripts = {}, hooks = {}, events = {}, points = {},
		_alpha = 1, _scale = 1, width = 0, height = 0, level = nil, strata = "MEDIUM",
		mouse = (kind == "Button"), mouseMotion = true, clicks = {}, clicksRegistered = false,
		left = nil, right = nil, top = nil, bottom = nil,
	}
	setmetatable(f, frameMT)
	if parent then parent.children[#parent.children + 1] = f end
	T.frames[#T.frames + 1] = f
	if name then _G[name] = f end
	return f
end

function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:GetScript(k) return self.scripts[k] end
function methods:HookScript(k, fn)
	self.hooks[k] = self.hooks[k] or {}
	self.hooks[k][#self.hooks[k] + 1] = fn
end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:UnregisterEvent(e) self.events[e] = nil end
function methods:Show()
	if self.shown then return end
	self.shown = true
	if self.scripts.OnShow then self.scripts.OnShow(self) end
	for _, fn in ipairs(self.hooks.OnShow or {}) do fn(self) end
end
function methods:Hide()
	if not self.shown then return end
	self.shown = false
	if self.scripts.OnHide then self.scripts.OnHide(self) end
	for _, fn in ipairs(self.hooks.OnHide or {}) do fn(self) end
end
function methods:SetShown(v)
	if v then self:Show() else self:Hide() end
end
function methods:IsShown() return self.shown end
function methods:IsVisible()
	local p = self
	while p do if not p.shown then return false end; p = p.parent end
	return true
end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
function methods:ClearAllPoints() self.points = {} end
function methods:GetPoint(i) local p = self.points[i or 1]; if p then return unpack(p) end end
function methods:SetAllPoints(target) self.allPoints = target or true end
function methods:SetAlpha(a) self._alpha = a end
function methods:GetAlpha() return self._alpha end
function methods:SetScale(s) self._scale = s end
function methods:GetScale() return self._scale end
function methods:GetEffectiveScale() return (self._scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1) end
function methods:SetFrameLevel(l) self.level = l end
function methods:GetFrameLevel() if self.level then return self.level end; return self.parent and (self.parent:GetFrameLevel() + 1) or 1 end
local VALID_STRATA = {
	BACKGROUND = true, LOW = true, MEDIUM = true, HIGH = true, DIALOG = true,
	FULLSCREEN = true, FULLSCREEN_DIALOG = true, TOOLTIP = true,
}
function methods:SetFrameStrata(s)
	if not VALID_STRATA[s] then error("Frame strata '" .. tostring(s) .. "' is not valid", 2) end
	self.strata = s
end
function methods:GetFrameStrata() return self.strata end
function methods:EnableMouse(v) self.mouse = v and true or false end
function methods:IsMouseEnabled() return self.mouse end
function methods:SetMouseMotionEnabled(v) self.mouseMotion = v and true or false end
function methods:SetMouseClickEnabled(v) if not v then self.mouse = false end end
function methods:RegisterForClicks(...) self.clicksRegistered = true; self.clicks = { ... } end
function methods:RegisterForDrag(...) self.drag = { ... } end
function methods:SetAttribute(k, v) self.attrs[k] = v end
function methods:GetAttribute(k) return self.attrs[k] end
function methods:GetName() return self.name end
function methods:GetDebugName() return self.name end
function methods:GetParent() return self.parent end
function methods:SetParent(parent)
	if self.parent then
		local siblings = self.parent.children
		for i, child in ipairs(siblings) do
			if child == self then table.remove(siblings, i) break end
		end
	end
	self.parent = parent
	if parent and parent.children then
		local found = false
		for _, child in ipairs(parent.children) do if child == self then found = true break end end
		if not found then parent.children[#parent.children + 1] = self end
	end
end
function methods:IsForbidden() return false end
function methods:HasAnyForbiddenAspect() return false end
function methods:GetObjectType() return self.kind end
function methods:SetFrameLevel(l) self.level = l end
function methods:GetChildren() return unpack(self.children) end
function methods:CreateTexture() return newFrame("Texture", nil, self) end
function methods:CreateFontString() return newFrame("FontString", nil, self) end
function methods:SetColorTexture(...) self.color = { ... } end
function methods:SetTexture(tex) self.texture = tex end
function methods:SetTexCoord(...) self.texcoord = { ... } end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetJustifyH(v) self.justify = v end
function methods:SetWordWrap(v) self.wordWrap = v end
function methods:SetShadowOffset(x, y) self.shadow = { x, y } end
function methods:SetFont(font, size, flags) self.font = { font, size, flags } end
function methods:GetFont() return self.font and self.font[1], self.font and self.font[2], self.font and self.font[3] end
function methods:SetFontObject(obj) self.fontObject = obj end
function methods:SetDrawEdge(v) self.drawEdge = v end
function methods:SetHideCountdownNumbers(v) self.hideNumbers = v end
function methods:SetDrawLayer(layer, sublevel) self.drawLayer, self.drawSublevel = layer, sublevel end
function methods:SetBlendMode(mode) self.blendMode = mode end
function methods:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a } end
function methods:CreateAnimationGroup()
	local g = { kind = "AnimationGroup", animations = {}, playing = false, looping = nil, parent = self }
	function g:CreateAnimation(kind)
		local a = { kind = kind }
		function a:SetFromAlpha(v) self.fromAlpha = v end
		function a:SetToAlpha(v) self.toAlpha = v end
		function a:SetDuration(v) self.duration = v end
		function a:SetSmoothing(v) self.smoothing = v end
		function a:SetOrder(v) self.order = v end
		function a:SetDegrees(v) self.degrees = v end
		function a:SetOrigin(p, x, y) self.origin = { p, x, y } end
		function a:SetOffset(x, y) self.offsetX, self.offsetY = x, y end
		self.animations[#self.animations + 1] = a
		return a
	end
	function g:SetLooping(v) self.looping = v end
	function g:Play() self.playing = true end
	function g:Stop() self.playing = false end
	self.animationGroup = g
	return g
end
function methods:SetClampedToScreen(v) self.clamped = v end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
function methods:GetLeft() return self.left end
function methods:GetRight() return self.right end
function methods:GetTop() return self.top end
function methods:GetBottom() return self.bottom end
function methods:SetChecked(v) self.checked = v and true or false end
function methods:GetChecked() return self.checked end
function methods:SetLabel(v) if self.label then self.label:SetText(v) end end
function methods:IsMouseOver() return false end
-- AuraContainer slot wiring methods
function methods:SetIcon(tex) self.wiredIcon = tex end
function methods:SetDurationCooldown(cd) self.wiredCooldown = cd end
function methods:SetApplicationCount(fs) self.wiredCount = fs end

UIParent = newFrame("Frame", "UIParent", nil)
UIParent:SetSize(1920, 1080)

GameTooltip = newFrame("GameTooltip", "GameTooltip", nil)
GameTooltip.tipShown, GameTooltip.owner, GameTooltip.unit, GameTooltip.lines = false, nil, nil, {}
function GameTooltip:SetOwner(o, anchor) self.owner = o; self.anchor = anchor end
function GameTooltip:IsOwned(o) return self.owner == o end
function GameTooltip:SetUnit(u) self.unit = u; self.lines = { u }; self.tipShown = true end
function GameTooltip:SetText(t) self.lines = { t }; self.tipShown = true; self.unit = nil end
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = t end
function GameTooltip:Show() self.tipShown = true end
function GameTooltip:Hide() self.tipShown = false; self.owner = nil; self.unit = nil end

---------------------------------------------------------------------------
-- AuraContainer mock: the client shows slot buttons based on the unit's aura
---------------------------------------------------------------------------
local function refreshContainer(c)
	if c.kind == "AuraContainer" then
		local count = 0
		if c.enabled and c.unit then
			if c.filter == "HELPFUL|PLAYER" then
				count = T.ownPom[c.unit] and 1 or 0
			elseif c.filter == "HELPFUL|!PLAYER" then
				count = T.otherPom[c.unit] or 0
			elseif c.filter == "HELPFUL" then
				count = (T.ownPom[c.unit] and 1 or 0) + (T.otherPom[c.unit] or 0)
			end
		end
		local cap = c.maxFrameCount
		if cap and count > cap then count = cap end
		for i, slot in ipairs(c.slots or {}) do
			local shown = i <= count
			if shown then
				if not slot.button.shown then slot.button:Show() end
			elseif slot.button.shown then
				slot.button:Hide()
			end
		end
	end
end
T.refreshContainers = function()
	for _, f in ipairs(T.frames) do refreshContainer(f) end
end
local function syncAuraList(unit)
	local list = {}
	local otherCount = T.otherPom[unit] or 0
	for _ = 1, otherCount do
		list[#list + 1] = {
			spellId = 48110, name = "Prayer of Mending",
			sourceUnit = "otherPriest", isFromPlayerOrPlayerPet = false,
		}
	end
	if T.ownPom[unit] then
		list[#list + 1] = {
			spellId = 401877, name = "Prayer of Mending",
			sourceUnit = "player", isFromPlayerOrPlayerPet = true,
		}
	end
	T.auras[unit] = #list > 0 and list or nil
end
T.setOwnPom = function(unit, on)
	T.ownPom[unit] = on and true or nil
	syncAuraList(unit)
	T.refreshContainers()
	T.fire("UNIT_AURA", unit)
end
T.setOtherPom = function(unit, n)
	T.otherPom[unit] = n
	syncAuraList(unit)
	T.refreshContainers()
	T.fire("UNIT_AURA", unit)
end

local function makeAuraContainer(name, parent, template)
	local c = newFrame("AuraContainer", name, parent, template)
	c.slots = {}
	c.enabled = true
	c.filter = nil
	c.unit = nil
	c.kind = "AuraContainer"
	function c:SetUnit(unit) self.unit = unit; refreshContainer(self) end
	function c:SetEnabled(v) self.enabled = v and true or false; refreshContainer(self) end
	function c:SetAuraSlotCandidateFilters(key, f)
		self.candidateFilters = self.candidateFilters or {}
		self.candidateFilters[key] = f
	end
	function c:SetAuraGroupCandidateFilters(key, f)
		self.candidateFilters = self.candidateFilters or {}
		self.candidateFilters[key] = f
	end
	function c:SetAuraGroupMaxFrameCount(key, n)
		self.maxFrameCount = tonumber(n) or 0
		refreshContainer(self)
	end
	function c:UpdateAllAuras() self.updated = (self.updated or 0) + 1; refreshContainer(self) end
	function c:AddAuraSlot(key, filter, opts)
		self.filter = filter
		self.templateNames = opts.templateNames
		local b = newFrame("Button", nil, self, opts.templateNames)
		b.shown = false
		b.slotKey = key
		b.mouse = true -- pessimistic: engine slot buttons may take the mouse unless disabled
		self.slots[#self.slots + 1] = { key = key, filter = filter, button = b, opts = opts }
		if opts.candidateFilters then
			self.candidateFilters = self.candidateFilters or {}
			self.candidateFilters[key] = opts.candidateFilters
		end
		if opts.initializeFrame then opts.initializeFrame(b) end
		refreshContainer(self)
		return b
	end
	function c:AddAuraGroup(key, filter, opts)
		self.filter = filter
		self.isGroup = true
		self.groupKey = key
		self.groupOpts = opts
		-- Real AuraContainers preallocate a batch of 10 pool frames up front and invoke
		-- initializeFrame for every one, regardless of the requested maxFrameCount.
		self.maxFrameCount = tonumber(opts.maxFrameCount) or 10
		for i = 1, 10 do
			local b = newFrame("Button", nil, self)
			b.shown = false
			b.slotKey = key
			b.grouped = true
			b.mouse = true
			-- Real AuraGroup pooled buttons start zero-sized; only initializeFrame can size them.
			b:SetSize(0, 0)
			self.slots[#self.slots + 1] = { key = key, filter = filter, button = b, opts = opts }
			if opts.initializeFrame then opts.initializeFrame(b) end
		end
		if opts.candidateFilters then
			self.candidateFilters = self.candidateFilters or {}
			self.candidateFilters[key] = opts.candidateFilters
		end
		refreshContainer(self)
	end
	return c
end

function CreateFrame(kind, name, parent, template)
	if kind == "AuraContainer" then return makeAuraContainer(name, parent, template) end
	return newFrame(kind or "Frame", name, parent, template)
end

function EnumerateFrames(current)
	local idx = 0
	if current then
		for i, f in ipairs(T.frames) do if f == current then idx = i break end end
	end
	return T.frames[idx + 1]
end

function T.fire(event, ...)
	for _, f in ipairs(T.frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

function T.find(name)
	for _, f in ipairs(T.frames) do if f.name == name then return f end end
end

function T.slash(msg)
	SlashCmdList.POMANCHOR(msg)
end

---------------------------------------------------------------------------
-- Units
---------------------------------------------------------------------------
function T.setRaid(count, class)
	T.inRaid = true
	T.class = class or "PRIEST"
	T.units = {}
	local me = { name = "Me", class = T.class, guid = "Guid-Me" }
	T.units.player = me
	T.units.raid1 = me
	for i = 2, count do
		T.units["raid" .. i] = { name = "Raid" .. i, class = (i == 2 and "WARRIOR" or "PRIEST"), guid = "Guid-Raid" .. i }
	end
end
function T.setParty(count, class)
	T.inRaid = false
	T.class = class or "PRIEST"
	T.units = { player = { name = "Me", class = T.class, guid = "Guid-Me" } }
	for i = 1, count do
		T.units["party" .. i] = { name = "Party" .. i, class = "WARRIOR", guid = "Guid-Party" .. i }
	end
end
T.mouseoverUnit = nil
T.hoverFrames = {}
function GetMouseFoci() return T.hoverFrames end
function T.setMouseover(unit) T.mouseoverUnit = unit end
local function resolveUnit(u) if u == "mouseover" then return T.mouseoverUnit end return u end
function UnitName(u) local d = T.units[resolveUnit(u)]; return d and d.name or nil end
function UnitClass(u) local d = T.units[resolveUnit(u)]; if d then return "Class", d.class end end
function UnitGUID(u) local d = T.units[resolveUnit(u)]; return d and d.guid or nil end
function UnitExists(u) if u == "mouseover" and T.mouseoverUnit == nil then return false end; return T.units[resolveUnit(u)] ~= nil end
function UnitIsUnit(a, b)
	a, b = resolveUnit(a), resolveUnit(b)
	if a == nil or b == nil then return false end
	if a == b then return true end
	local da, db = T.units[a], T.units[b]
	return da ~= nil and db ~= nil and da.guid == db.guid
end
function IsInRaid() return T.inRaid end
function GetNumGroupMembers()
	local n = 0; for u in pairs(T.units) do if u:match("^raid%d+$") then n = n + 1 end end
	return n
end
function GetNumSubgroupMembers()
	local n = 0; for u in pairs(T.units) do if u:match("^party%d+$") then n = n + 1 end end
	return n
end

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
T.spells = {
	[401877] = { name = "Prayer of Mending", icon = "PoMIcon" },
	[1240848] = { name = "Prayer of Mending", icon = "PoMIcon" },
	[1240849] = { name = "Prayer of Mending", icon = "PoMIcon" },
	[401859] = { name = "Prayer of Mending", icon = "PoMIcon" },
	[1240826] = { name = "Prayer of Mending", icon = "PoMIcon" },
	[1240827] = { name = "Prayer of Mending", icon = "PoMIcon" },
}
C_Spell = {
	GetSpellName = function(id) return T.spells[id] and T.spells[id].name end,
	GetSpellTexture = function(id) return T.spells[id] and T.spells[id].icon end,
	GetSpellInfo = function(id) return T.spells[id] end,
}
C_UnitAuras = {
	GetAuraDataByIndex = function(unit, index)
		if T.lockdown or T.auraRestricted then error("Auras cannot be accessed when secret") end
		local list = T.auras[unit]
		return list and list[index] or nil
	end,
}
AuraContainerSortMethod = { Default = 0 }
AuraContainerSortDirection = { Normal = 0 }

---------------------------------------------------------------------------
-- Raid-frame fixtures
---------------------------------------------------------------------------
-- Creates a visible secure unit button for a unit token. Optionally adds it to an EllesmereUI
-- header so the preferred named path is exercised.
function T.addUnitButton(unit, parent, opts)
	opts = opts or {}
	local b = CreateFrame("Button", opts.name, parent or UIParent, "SecureUnitButtonTemplate")
	b:SetAttribute("unit", unit)
	b:SetSize(opts.width or 90, opts.height or 36)
	b:SetFrameLevel(opts.level or 10)
	b:EnableMouse(true)
	b:Show()
	return b
end

function T.addEUIHeader(group)
	local hdr = CreateFrame("Frame", "ERFGroupHeader" .. group, UIParent)
	hdr:SetShown(true)
	return hdr
end

function T.loadAddon(projectRoot, folder, files, addonName)
	local ns = {}
	for _, file in ipairs(files) do
		local chunk = assert(loadfile(projectRoot .. "/" .. folder .. "/" .. file))
		chunk(addonName, ns)
	end
end

return T

-- PoM Anchor - Core: Prayer of Mending spell data
-- Spell IDs are used instead of localized names so the addon works on every client language.
-- The client draws the live badges, so no combat aura values are ever read by Lua here.
local ns = _G.PomAnchor

local S = {}
ns.Spells = S

S.FALLBACK_NAME = "Prayer of Mending"
S.FALLBACK_ICON = "Interface\\Icons\\Spell_Holy_PrayerOfMendingtga"

-- Ability/cast IDs on WoW: Forever (ranks 1-3) and legacy IDs from other clients.
S.CAST_IDS = {
	401859, 1240826, 1240827, -- WoW: Forever ranks 1, 2, 3
	33076, 48112, 48113,      -- legacy fallback IDs, harmless when absent
}

-- Any ID that a Prayer of Mending aura can carry on the Forever client. Buff IDs first; extra IDs
-- from the client's PoM spell family are included because the aura container only asks whether the
-- unit has one of these auras. Unknown IDs simply never match.
S.BUFF_IDS = {
	401877, 1240848, 1240849, -- Forever aura IDs (ranks 1, 2, 3)
	1240918, 1240919, 1313379, 1313381,
	41635, 48110, 48111,      -- legacy fallback IDs
}

S.name = S.FALLBACK_NAME
S.icon = S.FALLBACK_ICON
S.ids = {}
S.filterGeneration = 0
local candidateCache = nil

local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	if GetSpellInfo then
		local ok, name = pcall(GetSpellInfo, id)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	return nil
end

local function spellTexture(id)
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, id)
		if ok and tex then return tex end
	end
	if GetSpellTexture then
		local ok, tex = pcall(GetSpellTexture, id)
		if ok and tex then return tex end
	end
	return nil
end

function S.Resolve()
	local ids = {}
	for _, id in ipairs(S.BUFF_IDS) do ids[id] = true end
	for _, id in ipairs(S.CAST_IDS) do ids[id] = true end
	S.ids = ids
	S.filterGeneration = (S.filterGeneration or 0) + 1
	candidateCache = nil

	for _, id in ipairs(S.BUFF_IDS) do
		local name = spellName(id)
		if name then
			S.name = name
			break
		end
	end
	if S.name == S.FALLBACK_NAME then
		for _, id in ipairs(S.CAST_IDS) do
			local name = spellName(id)
			if name then
				S.name = name
				break
			end
		end
	end

	for _, id in ipairs(S.CAST_IDS) do
		local tex = spellTexture(id)
		if tex then
			S.icon = tex
			break
		end
	end
	return S.name
end

-- Candidate filter for AuraContainer:AddAuraSlot. The client copies the options it needs, so one
-- immutable table can be reused across slots and refreshes instead of allocating a new filter for
-- every container update.
function S.Candidates()
	if not candidateCache then
		local include = {}
		for id in pairs(S.ids) do include[id] = true end
		candidateCache = { includeSpellIDs = include }
	end
	return candidateCache
end

function S.IsKnownSpellID(id)
	return type(id) == "number" and S.ids[id] == true
end

---------------------------------------------------------------------------
-- Out-of-combat holder scans for lazy container creation and the Mirror tooltip
---------------------------------------------------------------------------
local function isSecret(v)
	return issecretvalue and issecretvalue(v) and true or false
end

local function readAura(unit, index, filter)
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, filter)
		if not ok then return false, nil end
		if isSecret(aura) then return true, nil end
		return true, aura
	elseif UnitAura then
		local ok, name, _, _, _, _, _, source, _, _, spellId = pcall(UnitAura, unit, index, filter)
		if not ok then return false, nil end
		if isSecret(name) then return true, nil end
		if name == nil then return true, nil end
		return true, { name = name, sourceUnit = source, spellId = spellId }
	end
	return false, nil
end

local function auraFields(aura)
	local spellId, name = aura.spellId, aura.name
	if isSecret(spellId) then spellId = nil end
	if isSecret(name) then name = nil end
	local fromPlayer = aura.isFromPlayerOrPlayerPet
	if isSecret(fromPlayer) then fromPlayer = nil end
	local source = aura.sourceUnit
	if isSecret(source) then source = nil end
	return spellId, name, fromPlayer, source
end

local function matchesPoM(spellId, name)
	return (type(spellId) == "number" and S.ids[spellId] == true)
		or (type(name) == "string" and name == S.name)
end

local function sourceOwner(source)
	if type(source) ~= "string" or not UnitIsUnit then return nil end
	local ok, same = pcall(UnitIsUnit, source, "player")
	if not ok then return nil end
	return same and "player" or "other"
end

-- Returns holderUnit or nil, reason ("none" | "restricted"). Never reads in combat. When the
-- client refuses aura reads (pcall error) it reports "restricted" so callers never show a false
-- "no PoM active" message.
function S.FindOwnHolder(units)
	if InCombatLockdown and InCombatLockdown() then return nil, "restricted" end
	for _, unit in ipairs(units or {}) do
		for index = 1, 50 do
			local okRead, aura = readAura(unit, index, "HELPFUL|PLAYER")
			if not okRead then return nil, "restricted" end
			if aura == nil then break end
			local spellId, name, fromPlayer, source = auraFields(aura)
			local own = fromPlayer ~= false and sourceOwner(source) ~= "other"
			if own and matchesPoM(spellId, name) then return unit, "found" end
		end
	end
	return nil, "none"
end

-- Returns a set of units currently holding another priest's PoM, plus reason ("scanned" |
-- "restricted"). Never reads in combat. Used to create the other-priest badge layer lazily.
function S.FindOtherHolders(units)
	if InCombatLockdown and InCombatLockdown() then return nil, "restricted" end
	local holders = {}
	for _, unit in ipairs(units or {}) do
		for index = 1, 50 do
			local okRead, aura = readAura(unit, index, "HELPFUL|!PLAYER")
			if not okRead then return nil, "restricted" end
			if aura == nil then break end
			local spellId, name, fromPlayer, source = auraFields(aura)
			local other = fromPlayer ~= true and sourceOwner(source) ~= "player"
			if other and matchesPoM(spellId, name) then
				holders[unit] = true
				break
			end
		end
	end
	return holders, "scanned"
end

local _, pack = ...
local ns = pack.ManaRegenFCT
if not ns then ns = {}; pack.ManaRegenFCT = ns end

ns.icons = {
    spirit = "Interface\\Icons\\Spell_Holy_DivineSpirit",
    mp5 = "Interface\\Icons\\Spell_Nature_ManaRegenTotem",
    generic = "Interface\\Icons\\Spell_Arcane_ManaTap",
    consume = "Interface\\Icons\\Inv_Gizmo_ManaPotionPack",
}

local S = {
    consume = nil,
    channel = nil,
    recentCast = nil,
    auras = {},
    lastScan = 0,
    lastPassiveInFSR = nil,
    lastPassiveTickAt = nil,
}
ns.sourceState = S

local DRINK_WORDS = {
    "drink",
    "water",
    "beverage",
    "juice",
    "tea",
    "milk",
    "wine",
    "ale",
    "rum",
    "cider",
    "mead",
    "dew",
    "nectar",
    "refreshment",
}

local MANA_AURA_WORDS = {
    "mana spring",
    "blessing of wisdom",
    "judgement of wisdom",
    "innervate",
    "mana tide",
}

local MANA_CAST_WORDS = {
    "potion",
    "gem",
    "emerald",
    "ruby",
    "sapphire",
    "citrine",
    "jade",
    "agate",
    "crystal",
    "evocation",
    "innervate",
    "mana tide",
    "mana spring",
    "mana tap",
    "demonic rune",
    "life tap",
    "mana",
}

local function Lower(text)
    return type(text) == "string" and string.lower(text) or nil
end

local function HasWord(text, words)
    text = Lower(text)
    if not text then
        return false
    end
    for _, word in ipairs(words) do
        if string.find(text, word, 1, true) then
            return true
        end
    end
    return false
end

local function SpellIcon(spellID)
    if spellID == nil then
        return nil
    end
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and icon then
            return icon
        end
    end
    return nil
end

local function SpellName(spellID)
    if spellID == nil or ns.IsSecret(spellID) then
        return nil
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == "table" then
            local name = info.name
            if not ns.IsSecret(name) and type(name) == "string" then
                return name
            end
        end
    end
    return nil
end

local function MakeSource(kind, icon, name, spellID, expires, extra)
    local source = {
        kind = kind,
        icon = icon,
        name = name,
        spellID = spellID,
        start = GetTime(),
        expires = expires,
    }
    if extra then
        for key, value in pairs(extra) do
            source[key] = value
        end
    end
    return source
end

local function Prune(now)
    if S.consume and S.consume.expires and S.consume.expires <= now then
        S.consume = nil
    end
    if S.channel and S.channel.expires and S.channel.expires <= now then
        S.channel = nil
    end
    if S.recentCast and S.recentCast.expires and S.recentCast.expires <= now then
        S.recentCast = nil
    end

    local active = {}
    for _, source in ipairs(S.auras) do
        if not source.expires or source.expires > now then
            active[#active + 1] = source
        end
    end
    S.auras = active
end

-- Passive regen split: spirit vs flat (MP5). During the 5-second rule spirit
-- is suppressed and only the flat/casting portion applies.
function ns.GetRegenComponents(now)
    local state = ns.state or {}
    local inFSR = now < (state.fsrEnd or 0)
    local base = state.baseRegenPerSec
    local casting = state.castingRegenPerSec
    local spirit = 0
    local flat = 0

    if base and casting then
        flat = casting
        spirit = math.max(0, base - casting)
    elseif base then
        spirit = base
        flat = 0
    end

    if inFSR then
        spirit = 0
        flat = casting or flat
    end

    return spirit, flat, inFSR
end

function ns.Source_OnSpellcastSucceeded(spellID)
    local now = GetTime()
    local icon = SpellIcon(spellID)
    local name = SpellName(spellID)

    if HasWord(name, DRINK_WORDS) then
        S.consume = MakeSource("consume", icon, name, spellID, now + 30, { fromCast = true })
        S.recentCast = nil
    elseif name == nil or HasWord(name, MANA_CAST_WORDS) then
        -- A secret cast name can't be ruled out, so keep the short window.
        -- A readable non-mana cast does not disturb a potion already in flight.
        S.recentCast = MakeSource("cast", icon, name, spellID, now + 2)
    end

    if ns.db and ns.db.debug then
        ns.Print(("cast source name=%s icon=%s"):format(tostring(name), tostring(icon)))
    end
end

function ns.Source_OnChannelStart(spellID)
    local now = GetTime()
    S.channel = MakeSource("channel", SpellIcon(spellID), SpellName(spellID), spellID, now + 10)
end

function ns.Source_OnChannelStop()
    S.channel = nil
end

function ns.Source_Reset()
    S.consume = nil
    S.channel = nil
    S.recentCast = nil
    S.auras = {}
    S.lastScan = 0
    S.lastPassiveInFSR = nil
    S.lastPassiveTickAt = nil
end

function ns.Source_ScanAuras()
    local now = GetTime()
    if now - (S.lastScan or 0) < 0.25 then
        return
    end
    S.lastScan = now

    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        return
    end

    local consume
    local auras = {}
    local scanOk = true

    for index = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", index, "HELPFUL")
        if not ok or not aura then
            if not ok then
                scanOk = false
            end
            break
        end

        local name = aura.name
        if not ns.IsSecret(name) and type(name) == "string" then
            local icon = aura.icon
            local spellID = aura.spellId
            local expiration = aura.expirationTime
            local expires = now + 30
            if not ns.IsSecret(expiration) and type(expiration) == "number" and expiration > now then
                expires = expiration + 1
            end

            if HasWord(name, DRINK_WORDS) then
                consume = MakeSource("consume", icon, name, spellID, expires, { fromAura = true })
            elseif HasWord(name, MANA_AURA_WORDS) then
                auras[#auras + 1] = MakeSource("aura", icon, name, spellID, expires)
            end
        end
    end

    local inCombat = InCombatLockdown and InCombatLockdown()
    if consume then
        S.consume = consume
    elseif scanOk and not inCombat then
        -- Out of combat the aura list is readable, so an empty result means
        -- the drink really ended. Keep a just-cast drink for a moment while
        -- its aura is still being applied.
        if not (S.consume and S.consume.fromCast and (now - S.consume.start) < 2) then
            S.consume = nil
        end
    end

    if (scanOk and not inCombat) or #auras > 0 then
        S.auras = auras
    end
end

function ns.Source_GetEnergizeSource(now, eventType)
    Prune(now)

    local recent = S.recentCast and S.recentCast.expires > now and S.recentCast or nil

    -- An instant gain from a recent potion/gem wins for its short window.
    if eventType == "ENERGIZE" and recent then
        S.recentCast = nil
        return recent.icon, false, "cast"
    end

    if S.consume and S.consume.expires > now then
        return S.consume.icon, false, "consume"
    end
    if S.channel and S.channel.expires > now then
        return S.channel.icon, false, "channel"
    end

    -- A periodic gain from a recent cast (drink, Evocation, ...) becomes a
    -- longer-lived periodic source so every tick keeps its icon.
    if recent then
        S.consume = MakeSource("periodic", recent.icon, recent.name, recent.spellID, now + 30)
        S.recentCast = nil
        return S.consume.icon, false, "periodic"
    end

    for _, source in ipairs(S.auras) do
        if not source.expires or source.expires > now then
            return source.icon, false, "aura"
        end
    end

    return ns.icons.generic, false, "generic"
end

function ns.Source_GetPassiveSource(now)
    Prune(now)

    local spirit, flat, inFSR = ns.GetRegenComponents(now)
    if S.consume and S.consume.expires > now then
        return S.consume.icon, false, false, inFSR, "consume"
    end
    if inFSR then
        return ns.icons.mp5, false, false, true, "mp5"
    end
    if spirit > 0 then
        return ns.icons.spirit, false, true, false, "spirit"
    end
    return ns.icons.mp5, false, false, false, "mp5"
end

local function Describe(source)
    if not source then
        return "none"
    end
    local icon = source.icon
    if ns.IsSecret(icon) then
        icon = "<secret>"
    elseif type(icon) == "number" then
        icon = "fileID:" .. icon
    end
    local name = source.name
    if ns.IsSecret(name) then
        name = "<secret>"
    end
    return ("%s name=%s icon=%s expires=%.1f"):format(
        tostring(source.kind),
        tostring(name),
        tostring(icon),
        (source.expires or 0) - GetTime()
    )
end

function ns.Source_Debug()
    ns.Print("source consume: " .. Describe(S.consume))
    ns.Print("source channel: " .. Describe(S.channel))
    ns.Print("source cast: " .. Describe(S.recentCast))
    ns.Print("source auras: " .. tostring(#S.auras))
    for index, source in ipairs(S.auras) do
        ns.Print("  aura " .. index .. ": " .. Describe(source))
    end
    local spirit, flat, inFSR = ns.GetRegenComponents(GetTime())
    ns.Print(
        ("spirit=%.2f flat=%.2f inFSR=%s lastPassiveInFSR=%s"):format(
            spirit or 0,
            flat or 0,
            tostring(inFSR),
            tostring(S.lastPassiveInFSR)
        )
    )
end

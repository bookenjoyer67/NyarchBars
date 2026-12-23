local _, pack = ...
local ns = pack.ManaRegenFCT
if not ns then ns = {}; pack.ManaRegenFCT = ns end
local manaType = ns.manaType

local state = {
    baseRegenPerSec = nil,
    castingRegenPerSec = nil,
    tickInterval = 2,
    lastMana = nil,
    maxMana = nil,
    lastDelta = 0,
    lastEventAt = 0,
    lastCastAt = 0,
    lastTickTime = nil,
    nextTickAt = nil,
    fsrEnd = 0,
    lastRegenRefresh = 0,
    pending = 0,
    pendingSource = nil,
    flushScheduled = false,
    flushScheduledAt = 0,
    suppressUntil = 0,
    wasSecret = false,
    secret = false,
    lastNativeAt = 0,
}
ns.state = state

local costCache = {}

local function SpellCostsMana(spellID)
    if spellID == nil or ns.IsSecret(spellID) or type(spellID) ~= "number" then
        return true
    end
    local cached = costCache[spellID]
    if cached ~= nil then
        return cached
    end
    if not (C_Spell and C_Spell.GetSpellPowerCost) then
        return true
    end

    local ok, costs = pcall(C_Spell.GetSpellPowerCost, spellID)
    if not ok or type(costs) ~= "table" then
        return true
    end

    local result = false
    for _, cost in ipairs(costs) do
        if ns.IsSecret(cost) then
            result = true
            break
        end

        local costType = cost.type
        if ns.IsSecret(costType) then
            result = true
            break
        end

        if costType == manaType then
            local amount = cost.cost
            if ns.IsSecret(amount) or (type(amount) == "number" and amount > 0) then
                result = true
                break
            end
        end
    end

    costCache[spellID] = result
    return result
end

function ns.RefreshRegen(force)
    local now = GetTime()
    if not force and now - (state.lastRegenRefresh or 0) < 0.5 then
        return
    end
    state.lastRegenRefresh = now

    local base
    local casting
    if _G.GetPowerRegenForPowerType then
        local ok, baseValue, castingValue = pcall(_G.GetPowerRegenForPowerType, manaType)
        if ok and not ns.IsSecret(baseValue) and type(baseValue) == "number" then
            base = baseValue
            if not ns.IsSecret(castingValue) and type(castingValue) == "number" then
                casting = castingValue
            end
        end
    end

    if base == nil and _G.GetManaRegen then
        local ok, value = pcall(_G.GetManaRegen)
        if ok and not ns.IsSecret(value) and type(value) == "number" then
            base = value
        end
    end

    if base ~= nil then
        state.baseRegenPerSec = base
    end
    if casting ~= nil then
        state.castingRegenPerSec = casting
    end
end

local function PredictTick()
    local regen
    if GetTime() < (state.fsrEnd or 0) then
        regen = state.castingRegenPerSec
    else
        regen = state.baseRegenPerSec
    end
    if not regen or regen <= 0 then
        return nil
    end

    local amount = math.floor(regen * (state.tickInterval or 2) + 0.5)
    if amount < 1 then
        return nil
    end
    return amount
end

local function IsTickPhase(now)
    local interval = state.tickInterval or 2
    if not state.nextTickAt then
        if now - (state.lastCastAt or 0) < 0.5 then
            return false
        end
        state.nextTickAt = now + interval
        return true
    end

    if now > state.nextTickAt + 0.6 then
        local steps = math.floor((now - state.nextTickAt) / interval)
        state.nextTickAt = state.nextTickAt + steps * interval
    end

    return math.abs(now - state.nextTickAt) <= 0.6
end

local function FlushPending()
    state.flushScheduled = false
    state.flushScheduledAt = 0
    local amount = state.pending or 0
    state.pending = 0
    local source = state.pendingSource
    state.pendingSource = nil
    if amount < 1 then
        return
    end
    if GetTime() <= (state.suppressUntil or 0) then
        return
    end

    local icon = source and source.icon
    local glow = source and source.glow
    if not icon and ns.icons then
        icon = ns.icons.generic
    end

    if source and source.passive and ns.sourceState then
        local S = ns.sourceState
        local now = GetTime()
        local firstAfter = not source.inFSR
            and (S.lastPassiveInFSR == true or (S.lastPassiveTickAt and S.lastPassiveTickAt < (state.fsrEnd or 0)))
        if firstAfter and source.spirit then
            glow = true
        end
        S.lastPassiveInFSR = source.inFSR
        S.lastPassiveTickAt = now
    end

    ns.Show(amount, nil, false, icon, glow)
end

local function QueueAmount(amount, source)
    if not (ns.db and ns.db.enabled and ns.db.custom) then
        return
    end
    state.pending = (state.pending or 0) + amount
    if source then
        state.pendingSource = source
    end

    -- Watchdog: if a C_Timer callback was ever lost, recover instead of
    -- silently keeping flushScheduled set forever.
    local now = GetTime()
    if not state.flushScheduled or (now - (state.flushScheduledAt or 0)) > 1 then
        if state.flushScheduled and ns.db.debug then
            ns.Print("flush timer watchdog: rescheduling")
        end
        state.flushScheduled = true
        state.flushScheduledAt = now
        C_Timer.After(0.2, FlushPending)
    end
end

local function HandleGain(delta, now)
    local maxMana = state.maxMana or 0
    local small = maxMana <= 0 or delta <= maxMana * 0.2
    if small and now > (state.suppressUntil or 0) then
        if state.lastTickTime == nil or now - state.lastTickTime >= 0.8 then
            if state.lastTickTime then
                local gap = now - state.lastTickTime
                if gap >= 0.8 and gap <= 6 then
                    local interval = state.tickInterval or 2
                    interval = interval * 0.7 + gap * 0.3
                    if interval < 1 then
                        interval = 1
                    elseif interval > 6 then
                        interval = 6
                    end
                    state.tickInterval = interval
                end
            end
            state.lastTickTime = now
            state.nextTickAt = now + (state.tickInterval or 2)
        end
    end

    local icon, glow, spirit, inFSR, kind = ns.Source_GetPassiveSource(now)
    QueueAmount(delta, {
        icon = icon,
        glow = glow,
        passive = true,
        spirit = spirit,
        inFSR = inFSR,
        kind = kind,
    })
end

local function HandleSecretTick(now)
    local db = ns.db
    if not (db and db.enabled and db.custom and db.predict) then
        return
    end
    if not IsTickPhase(now) then
        return
    end

    local amount = PredictTick()
    if not amount then
        return
    end

    state.nextTickAt = now + (state.tickInterval or 2)
    state.lastTickTime = now
    local icon, glow, spirit, inFSR, kind = ns.Source_GetPassiveSource(now)
    if db.debug then
        ns.Print(("predicted tick +%s (%s)"):format(tostring(amount), tostring(kind)))
    end
    QueueAmount(amount, {
        icon = icon,
        glow = glow,
        passive = true,
        spirit = spirit,
        inFSR = inFSR,
        kind = kind,
    })
end

function ns.ResetState(resetPhase)
    state.pending = 0
    state.pendingSource = nil
    state.flushScheduled = false
    state.flushScheduledAt = 0
    state.suppressUntil = 0
    state.lastDelta = 0
    state.fsrEnd = 0
    state.wasSecret = false
    state.secret = false

    local power = UnitPower("player", manaType)
    local maxPower = UnitPowerMax("player", manaType)
    if ns.IsSecret(power) then
        state.lastMana = nil
        state.wasSecret = true
    else
        state.lastMana = power
    end
    if ns.IsSecret(maxPower) then
        state.maxMana = nil
    else
        state.maxMana = maxPower
    end

    if resetPhase then
        state.lastTickTime = nil
        state.nextTickAt = nil
    end
end

function ns.OnPower(powerType)
    if powerType and not ns.IsSecret(powerType) and powerType ~= "MANA" then
        return
    end

    local now = GetTime()
    state.lastEventAt = now
    local power = UnitPower("player", manaType)
    local maxPower = UnitPowerMax("player", manaType)
    local secret = ns.IsSecret(power) or ns.IsSecret(maxPower)
    state.secret = secret

    if secret then
        state.wasSecret = true
        if ns.db and ns.db.debug then
            ns.Print("power read is secret; predicting")
        end
        HandleSecretTick(now)
        return
    end

    if state.wasSecret then
        state.wasSecret = false
        state.lastMana = power
        state.maxMana = maxPower
        return
    end

    if state.lastMana == nil then
        state.lastMana = power
        state.maxMana = maxPower
        return
    end

    local delta = power - state.lastMana
    state.lastDelta = delta
    state.lastMana = power
    state.maxMana = maxPower
    ns.RefreshRegen(false)

    if delta > 0 then
        if ns.db and ns.db.debug then
            ns.Print("mana gain +" .. delta)
        end
        HandleGain(delta, now)
    end
end

function ns.OnMaxPower(powerType)
    if powerType and not ns.IsSecret(powerType) and powerType ~= "MANA" then
        return
    end

    local power = UnitPower("player", manaType)
    local maxPower = UnitPowerMax("player", manaType)
    if ns.IsSecret(power) then
        state.lastMana = nil
        state.maxMana = nil
        state.wasSecret = true
    else
        state.lastMana = power
        state.maxMana = maxPower
    end
end

function ns.OnCast(spellID)
    if not (ns.db and ns.db.enabled) then
        return
    end
    local now = GetTime()
    state.lastCastAt = now
    if SpellCostsMana(spellID) then
        state.fsrEnd = now + 5
    end
end

local function EllesmerePowerFCTEnabled()
    -- Read the public saved settings instead of EllesmereUI's private module table.
    local EUI = _G.EllesmereUI
    if not EUI then return false end
    local root = rawget(_G, "EllesmereUIDB")
    if type(root) ~= "table" or type(root.profiles) ~= "table" then return false end
    local profileData = root.profiles[root.activeProfile or "Default"]
    local addons = type(profileData) == "table" and profileData.addons
    local qol = type(addons) == "table" and addons.EllesmereUIQoL
    local sct = type(qol) == "table" and qol.selfCombatText
    return type(sct) == "table" and sct.enabled == true and sct.power == true
end

function ns.OnCombatText(eventType)
    if eventType ~= "ENERGIZE" and eventType ~= "PERIODIC_ENERGIZE" then
        return
    end
    if not (C_CombatText and C_CombatText.GetCurrentEventInfo) then
        return
    end

    local ok, data, token = pcall(C_CombatText.GetCurrentEventInfo)
    if not ok then
        return
    end
    if not ns.IsSecret(token) and token ~= "MANA" then
        return
    end

    local now = GetTime()
    state.suppressUntil = now + 0.35
    state.lastNativeAt = now

    -- The Blizzard handler gates on CombatTextTypeInfo[type].show, which is
    -- refreshed from the CVars. If it is not on, Blizzard will drop the
    -- message, so show it ourselves instead.
    local typeInfo = _G.CombatTextTypeInfo and _G.CombatTextTypeInfo[eventType]
    local typeShown = typeInfo and typeInfo.show and true or false
    local nativeShows = ns.NativeVisible() and ns.BlizzardFCTVisible() and typeShown
    local ellesmereShows = EllesmerePowerFCTEnabled()

    if nativeShows or ellesmereShows then
        if ns.db and ns.db.debug then
            local amount = ns.IsSecret(data) and "<secret>" or tostring(data)
            ns.Print(("native %s mana +%s (%s)"):format(eventType, amount, nativeShows and "blizzard" or "ellesmere"))
        end
        return
    end

    if ns.IsZeroAmount(data) then
        return
    end

    local label = ns.PowerLabel(token)
    local icon, glow, kind = ns.Source_GetEnergizeSource(now, eventType)
    ns.ShowSecretAmount(data, label, icon, glow)
    if ns.db and ns.db.debug then
        local amount = ns.IsSecret(data) and "<secret>" or tostring(data)
        ns.Print(("custom %s mana +%s (%s)"):format(eventType, amount, tostring(kind)))
    end
end

local function OnEvent(_, event, ...)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" then
        local unit, powerType = ...
        if unit == "player" then
            ns.OnPower(powerType)
        end
    elseif event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
        local unit, powerType = ...
        if unit == "player" then
            ns.OnMaxPower(powerType)
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spellID = ...
        if unit == "player" then
            ns.OnCast(spellID)
            ns.Source_OnSpellcastSucceeded(spellID)
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        local unit, _, spellID = ...
        if unit == "player" then
            ns.Source_OnChannelStart(spellID)
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        local unit, _, spellID = ...
        if unit == "player" then
            ns.Source_OnChannelStop(spellID)
        end
    elseif event == "UNIT_AURA" then
        local unit = ...
        if unit == "player" then
            ns.Source_ScanAuras()
        end
    elseif event == "COMBAT_TEXT_UPDATE" then
        local eventType = ...
        ns.OnCombatText(eventType)
    elseif event == "PLAYER_DEAD" then
        ns.ResetState(true)
        ns.Source_Reset()
    elseif event == "PLAYER_ALIVE" then
        ns.ResetState(true)
        ns.Source_ScanAuras()
    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.RefreshRegen(true)
        ns.Source_ScanAuras()
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.Source_ScanAuras()
    end
end

function ns.RegisterEvents()
    if ns.eventFrame then
        return
    end
    local frame = CreateFrame("Frame")
    ns.eventFrame = frame

    frame:RegisterEvent("PLAYER_DEAD")
    frame:RegisterEvent("PLAYER_ALIVE")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
    frame:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    frame:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    frame:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    if C_CombatText and C_CombatText.GetCurrentEventInfo then
        frame:RegisterEvent("COMBAT_TEXT_UPDATE")
    end

    frame:SetScript("OnEvent", OnEvent)
end

function ns.OnEnterWorld()
    ns.ApplyNative()
    ns.ResetState(true)
    ns.Source_Reset()
    ns.RefreshRegen(true)
    C_Timer.After(0.5, function()
        ns.Source_ScanAuras()
    end)
    C_Timer.After(2, function()
        ns.RefreshRegen(true)
        ns.Source_ScanAuras()
    end)
end

local addonName, pack = ...
local ns = pack.ManaRegenFCT
if not ns then ns = {}; pack.ManaRegenFCT = ns end

ns.name = addonName or "ManaRegenFCT"
ns.manaType = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0

local defaults = {
    enabled = true,
    native = false,
    custom = true,
    predict = true,
    showToken = true,
    icons = true,
    icons5sr = true,
    debug = false,
    version = 4,
    nativeSaved = {},
    look = {
        size = 20,
        outline = true,
        duration = 1.6,
    },
    layout = {
        side = "left",
        gap = 20,
        y = 0,
        rise = 140,
        fallbackPoint = "CENTER",
        fallbackRelativePoint = "CENTER",
        fallbackX = -520,
        fallbackY = 30,
    },
}

local function copyDefaults(source, target)
    if type(target) ~= "table" then
        target = {}
    end
    for key, value in pairs(source) do
        if type(value) == "table" then
            target[key] = copyDefaults(value, target[key])
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

function ns.InitDB()
    local db = _G.ManaRegenFCTDB
    if type(db) ~= "table" then
        db = {}
    end
    local oldVersion = tonumber(db.version) or 0
    _G.ManaRegenFCTDB = copyDefaults(defaults, db)
    db = _G.ManaRegenFCTDB
    if oldVersion < 4 then
        -- 1.2.0: stop enabling Blizzard's native power-gain FCT. It duplicated
        -- every mana gain at screen center and mixed two text locations.
        db.native = false
        db.version = 4
    end
    ns.db = db
end

function ns.Print(...)
    local parts = {}
    for index = 1, select("#", ...) do
        parts[#parts + 1] = tostring((select(index, ...)))
    end
    print("|cff4d7dffManaRegenFCT|r: " .. table.concat(parts, " "))
end

function ns.IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) and true or false
end

function ns.OnOff(value)
    value = tostring(value or ""):lower()
    if value == "on" or value == "1" or value == "true" then
        return true
    end
    if value == "off" or value == "0" or value == "false" then
        return false
    end
    return nil
end

local function ReadCVar(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, value = pcall(C_CVar.GetCVar, name)
        if ok then
            return value
        end
    end
    if _G.GetCVar then
        local ok, value = pcall(_G.GetCVar, name)
        if ok then
            return value
        end
    end
    return nil
end

local function WriteCVar(name, value)
    if C_CVar and C_CVar.SetCVar then
        return pcall(C_CVar.SetCVar, name, value)
    end
    if _G.SetCVar then
        return pcall(_G.SetCVar, name, value)
    end
    return false
end

ns.ReadCVar = ReadCVar
ns.WriteCVar = WriteCVar

ns.nativeCVars = {
    "floatingCombatTextEnergyGains_v2",
    "floatingCombatTextPeriodicEnergyGains_v2",
}

function ns.NativeVisible()
    local db = ns.db
    if not (db and db.enabled and db.native) then
        return false
    end
    local enabled = ReadCVar("enableFloatingCombatText")
    return enabled ~= "0" and enabled ~= 0 and enabled ~= false
end

function ns.ApplyNative()
    local db = ns.db
    if not db then
        return
    end
    local active = db.enabled and db.native
    if active then
        db.nativeSaved = db.nativeSaved or {}
        for _, name in ipairs(ns.nativeCVars) do
            if db.nativeSaved[name] == nil then
                local current = ReadCVar(name)
                db.nativeSaved[name] = current ~= nil and tostring(current) or "0"
            end
            WriteCVar(name, "1")
        end
    else
        local saved = db.nativeSaved or {}
        for _, name in ipairs(ns.nativeCVars) do
            local value = saved[name]
            if value ~= nil then
                WriteCVar(name, value)
            end
        end
        db.nativeSaved = {}
    end
end

function ns.Debug()
    local version, build, _, interface = GetBuildInfo()
    ns.Print(("client %s.%s interface %s"):format(tostring(version), tostring(build), tostring(interface)))

    local combatText = _G.CombatText
    ns.Print(
        ("CombatText=%s AddMessage=%s"):format(
            tostring(combatText ~= nil),
            tostring(combatText and type(combatText.AddMessage))
        )
    )
    ns.Print(("enableFloatingCombatText=%s"):format(tostring(ReadCVar("enableFloatingCombatText"))))
    for _, name in ipairs(ns.nativeCVars) do
        ns.Print(("%s=%s"):format(name, tostring(ReadCVar(name))))
    end
    local typeInfo = _G.CombatTextTypeInfo
    ns.Print(
        ("FCT visible=%s ENERGIZE.show=%s PERIODIC.show=%s"):format(
            tostring(ns.BlizzardFCTVisible and ns.BlizzardFCTVisible()),
            tostring(typeInfo and typeInfo.ENERGIZE and typeInfo.ENERGIZE.show),
            tostring(typeInfo and typeInfo.PERIODIC_ENERGIZE and typeInfo.PERIODIC_ENERGIZE.show)
        )
    )

    local powerOk, power = pcall(UnitPower, "player", ns.manaType)
    local maxOk, maxPower = pcall(UnitPowerMax, "player", ns.manaType)
    if not powerOk then
        power = nil
    end
    if not maxOk then
        maxPower = nil
    end
    local powerSecret = ns.IsSecret(power)
    local maxSecret = ns.IsSecret(maxPower)
    ns.Print(
        ("mana=%s/%s secret=%s/%s"):format(
            powerSecret and "<secret>" or tostring(power),
            maxSecret and "<secret>" or tostring(maxPower),
            tostring(powerSecret),
            tostring(maxSecret)
        )
    )
    if C_Secrets and C_Secrets.ShouldUnitPowerBeSecret then
        local ok, value = pcall(C_Secrets.ShouldUnitPowerBeSecret, "player", ns.manaType)
        ns.Print(("ShouldUnitPowerBeSecret=%s"):format(ok and tostring(value) or "error"))
    end

    local state = ns.state
    if state then
        ns.Print(
            ("regen base=%s casting=%s tick=%.2fs fsr=%.2fs"):format(
                tostring(state.baseRegenPerSec),
                tostring(state.castingRegenPerSec),
                state.tickInterval or 0,
                math.max(0, (state.fsrEnd or 0) - GetTime())
            )
        )
        ns.Print(
            ("pending=%s suppress=%.2fs lastDelta=%s"):format(
                tostring(state.pending or 0),
                math.max(0, (state.suppressUntil or 0) - GetTime()),
                tostring(state.lastDelta)
            )
        )
    end

    local layout = ns.db.layout or {}
    ns.Print(
        ("layout side=%s gap=%s y=%s rise=%s"):format(
            tostring(layout.side),
            tostring(layout.gap),
            tostring(layout.y),
            tostring(layout.rise)
        )
    )
    local look = ns.db.look or {}
    ns.Print(
        ("look size=%s outline=%s duration=%s"):format(
            tostring(look.size),
            tostring(look.outline),
            tostring(look.duration)
        )
    )
    if ns.DescribeAnchor then
        ns.Print(ns.DescribeAnchor())
    end
    ns.Print(
        ("enabled=%s native=%s custom=%s predict=%s icons=%s 5sr=%s debug=%s"):format(
            tostring(ns.db.enabled),
            tostring(ns.db.native),
            tostring(ns.db.custom),
            tostring(ns.db.predict),
            tostring(ns.db.icons),
            tostring(ns.db.icons5sr),
            tostring(ns.db.debug)
        )
    )
    if ns.Source_Debug then
        ns.Source_Debug()
    end
end

function ns.Slash(message)
    if not ns.db then
        ns.InitDB()
    end
    local db = ns.db
    local command, rest = tostring(message or ""):match("^(%S*)%s*(.-)$")
    command = (command or ""):lower()
    rest = (rest or ""):lower()

    if command == "" or command == "options" then
        if pack and pack.OpenEUI and pack.OpenEUI("ManaRegenFCT") then
            return
        end
    end

    if command == "" or command == "help" then
        ns.Print(
            "commands: on|off, native on|off, custom on|off, predict on|off, token on|off, icons on|off, 5sr on|off"
        )
        ns.Print("look: size <px>, outline on|off, duration <sec>")
        ns.Print("layout: side left|right, gap <px>, y <px>, rise <px>, pos, resetpos; also test, debug, status, reset")
    elseif command == "on" or command == "off" then
        db.enabled = (command == "on")
        ns.ApplyNative()
        if ns.ResetState then
            ns.ResetState(false)
        end
        ns.Print("addon " .. (db.enabled and "on" or "off"))
    elseif command == "native" or command == "custom" or command == "predict" or command == "token" then
        local key = (command == "token") and "showToken" or command
        local value = ns.OnOff(rest)
        if value == nil then
            ns.Print(("%s is %s (use on|off)"):format(command, tostring(db[key])))
        else
            db[key] = value
            if key == "native" then
                ns.ApplyNative()
            end
            if key == "predict" and not value and ns.ResetState then
                ns.ResetState(false)
            end
            ns.Print(("%s %s"):format(command, value and "on" or "off"))
            if key == "native" and value then
                ns.Print("native on: Blizzard power gains will also show at screen center")
            end
        end
    elseif command == "icons" or command == "5sr" then
        local key = (command == "5sr") and "icons5sr" or "icons"
        local value = ns.OnOff(rest)
        if value == nil then
            ns.Print(("%s is %s (use on|off)"):format(command, tostring(db[key])))
        else
            db[key] = value
            ns.Print(("%s %s"):format(command, value and "on" or "off"))
        end
    elseif command == "size" or command == "duration" then
        local value = tonumber(rest)
        if value then
            if command == "size" then
                value = math.max(10, math.min(48, math.floor(value + 0.5)))
            else
                value = math.max(0.5, math.min(5.0, value))
            end
            db.look[command] = value
            ns.Print(("%s = %s"):format(command, tostring(value)))
        else
            ns.Print(("%s is %s (use a number)"):format(command, tostring(db.look[command])))
        end
    elseif command == "outline" then
        local value = ns.OnOff(rest)
        if value == nil then
            ns.Print(("outline is %s (use on|off)"):format(tostring(db.look.outline)))
        else
            db.look.outline = value
            ns.Print("outline " .. (value and "on" or "off"))
        end
    elseif command == "side" then
        if rest == "left" or rest == "right" then
            db.layout.side = rest
            ns.Print("side " .. rest)
        else
            ns.Print("side is " .. tostring(db.layout.side) .. " (use left|right)")
        end
    elseif command == "gap" or command == "y" or command == "rise" then
        local value = tonumber(rest)
        if value then
            if command == "gap" and value < 0 then
                value = 0
            elseif command == "rise" and value < 10 then
                value = 10
            end
            db.layout[command] = value
            ns.Print(("%s = %s"):format(command, tostring(value)))
        else
            ns.Print(("%s is %s (use a number)"):format(command, tostring(db.layout[command])))
        end
    elseif command == "pos" then
        if ns.DescribeAnchor then
            ns.Print(ns.DescribeAnchor())
        end
    elseif command == "resetpos" then
        db.layout = copyDefaults(defaults.layout, {})
        ns.Print("layout reset")
    elseif command == "debug" then
        db.debug = not db.debug
        ns.Print("debug logging " .. (db.debug and "on" or "off"))
        if db.debug then
            ns.Debug()
        end
    elseif command == "status" then
        ns.Debug()
    elseif command == "test" then
        if ns.Show then
            ns.Show(123, nil, true, ns.icons and ns.icons.spirit, true)
        end
    elseif command == "reset" then
        _G.ManaRegenFCTDB = nil
        ns.InitDB()
        ns.ApplyNative()
        if ns.ResetState then
            ns.ResetState(true)
        end
        ns.Print("settings reset")
    else
        ns.Print("unknown command " .. command .. "; /mrfct help")
    end
end

SLASH_MANAREGENFCT1 = "/mrfct"
SLASH_MANAREGENFCT2 = "/manaregenfct"
SlashCmdList["MANAREGENFCT"] = ns.Slash

local frame = CreateFrame("Frame")
ns.frame = frame
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            ns.InitDB()
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then
            ns.InitDB()
        end
        ns.ApplyNative()
        if ns.RegisterEvents then
            ns.RegisterEvents()
        end
        if ns.ResetState then
            ns.ResetState(true)
        end
        if ns.RefreshRegen then
            ns.RefreshRegen(true)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if ns.OnEnterWorld then
            ns.OnEnterWorld()
        end
    end
end)

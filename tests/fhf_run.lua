-- Mock-based tests for FullHealthFade.
-- Run from the addon root: lua5.1 tests/run.lua  (or lua tests/run.lua)

local scriptPath = (arg and arg[0]) or "tests/run.lua"
local testsDir = scriptPath:match("^(.*)[/\\]") or "."
local rootDir = testsDir == "." and "." or (testsDir .. "/..")

local unpack = table.unpack or unpack
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local passed, failed = 0, 0
local function check(cond, message)
    if cond then
        passed = passed + 1
    else
        failed = failed + 1
        io.stderr:write("FAIL: " .. message .. "\n")
    end
end

local function loadInEnv(path, env, ...)
    local fn, err
    if setfenv then
        fn, err = loadfile(path)
        if not fn then error(err) end
        setfenv(fn, env)
    else
        local file, openErr = io.open(path, "r")
        if not file then error(openErr) end
        local source = file:read("*a")
        file:close()
        fn, err = load(source, "@" .. path, "t", env)
        if not fn then error(err) end
    end
    return fn(...)
end

local function NewEnv()
    local env = {}
    env._G = env
    setmetatable(env, { __index = _G })

    -----------------------------------------------------------------------
    -- Secret-value emulation
    -----------------------------------------------------------------------
    local secretNumberMT, secretBoolMT = {}, {}
    local function SecretNumber(v)
        return setmetatable({ value = v }, secretNumberMT)
    end
    local function SecretBool(v)
        return setmetatable({ value = v }, secretBoolMT)
    end
    local function IsSecretNumber(v)
        return type(v) == "table" and getmetatable(v) == secretNumberMT
    end
    local function IsSecretBool(v)
        return type(v) == "table" and getmetatable(v) == secretBoolMT
    end
    local function Unbox(v)
        if IsSecretNumber(v) or IsSecretBool(v) then return v.value end
        return v
    end
    local function SecretArithmeticError()
        error("attempt to perform arithmetic or comparison on a secret value", 2)
    end
    for _, name in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow",
        "__unm", "__lt", "__le", "__eq", "__concat" }) do
        secretNumberMT[name] = SecretArithmeticError
    end
    secretNumberMT.__tostring = SecretArithmeticError
    secretBoolMT.__tostring = SecretArithmeticError

    env.issecretvalue = function(v)
        return IsSecretNumber(v) or IsSecretBool(v)
    end

    -----------------------------------------------------------------------
    -- WoW API mocks
    -----------------------------------------------------------------------
    env.Enum = { LuaCurveType = { Step = "Step", Linear = "Linear" } }

    local function NewCurve()
        local curve = { points = {}, curveType = "Linear" }
        function curve:SetType(t) self.curveType = t end
        function curve:AddPoint(x, y)
            self.points[#self.points + 1] = { x, y }
            table.sort(self.points, function(a, b) return a[1] < b[1] end)
        end
        function curve:Evaluate(x)
            if self.curveType == "Step" then
                local chosen = self.points[1]
                for i = 1, #self.points do
                    if self.points[i][1] <= x then chosen = self.points[i] else break end
                end
                return chosen[2]
            end
            error("test mock only implements Step curves")
        end
        return curve
    end
    env.C_CurveUtil = {
        CreateCurve = function() return NewCurve() end,
    }

    local units = {}
    local health = {}
    local maxHealth = {}
    local range = {}
    local rangeSecret = {}
    local names = {}
    local aliases = {}
    local predictedHealth = {}
    env.testUnits = units
    env.testHealth = health
    env.testPredictedHealth = predictedHealth
    env.testMaxHealth = maxHealth
    env.testRange = range
    env.testRangeSecret = rangeSecret
    env.testNames = names
    env.testAliases = aliases
    env.testPredictedUsed = false
    env.testTime = 0
    env.testSpellTargetName = nil

    env.UnitExists = function(unit)
        return units[unit] == true
    end
    env.UnitName = function(unit)
        local resolved = aliases[unit] or unit
        return names[resolved]
    end
    env.UnitIsUnit = function(a, b)
        a = aliases[a] or a
        b = aliases[b] or b
        return a == b
    end
    env.UnitSpellTargetName = function(unit)
        if unit ~= "player" then return nil end
        return env.testSpellTargetName
    end
    env.GetTime = function()
        return env.testTime or 0
    end
    env.UnitHealthPercent = function(unit, usePredicted, curve)
        if usePredicted then env.testPredictedUsed = true end
        local maxHp = maxHealth[unit] or 100
        local hp = (usePredicted and predictedHealth[unit]) or health[unit] or maxHp
        return SecretNumber(curve:Evaluate(hp / maxHp))
    end
    env.UnitInRange = function(unit)
        local inRange = range[unit]
        if inRange == nil then inRange = true end
        if rangeSecret[unit] then return SecretBool(inRange) end
        return inRange
    end

    -----------------------------------------------------------------------
    -- Frame mock
    -----------------------------------------------------------------------
    local allFrames = {}
    env.testFrames = allFrames

    local function NewFrame(objectType, name, parent)
        local frame = {
            _objectType = objectType,
            _name = name,
            _parent = parent,
            _children = {},
            _attrs = {},
            _alpha = 1,
            _alphaSecret = false,
            _hooks = {},
            _scripts = {},
            _events = {},
            _frameLevel = 1,
            _frameStrata = "MEDIUM",
            _shown = true,
            _width = 72,
            _height = 46,
            _model = nil,
            _particlesEnabled = false,
            _camera = nil,
            _cameraCustom = false,
            _cameraTarget = nil,
            _cameraPosition = nil,
            _fogCleared = false,
            _keepModelOnHide = false,
            _modelScale = 1,
            _roll = 0,
            _modelAlpha = 1,
            _backdrop = nil,
            _backdropSets = 0,
            _backdropBorderColor = { r = 1, g = 1, b = 1, a = 1 },
            _textures = {},
            _ignoreParentAlpha = false,
            _mouseEnabled = true,
            alphaWrites = {},
        }
        allFrames[#allFrames + 1] = frame
        if parent then
            parent._children[#parent._children + 1] = frame
        end

        function frame:GetObjectType() return self._objectType end
        function frame:IsObjectType(t) return self._objectType == t end
        function frame:GetName() return self._name end
        function frame:GetParent() return self._parent end
        function frame:SetParent(parent)
            if self._parent then
                local siblings = self._parent._children
                for i, child in ipairs(siblings) do
                    if child == self then table.remove(siblings, i) break end
                end
            end
            self._parent = parent
            if parent then
                local found = false
                for _, child in ipairs(parent._children) do
                    if child == self then found = true break end
                end
                if not found then parent._children[#parent._children + 1] = self end
            end
        end
        function frame:GetChildren()
            return unpack(self._children, 1, #self._children)
        end
        function frame:SetAlpha(alpha)
            local value, secret
            if IsSecretNumber(alpha) then
                value, secret = alpha.value, true
            elseif type(alpha) == "number" then
                value, secret = alpha, false
            else
                error("SetAlpha received an unsupported value in test mock")
            end
            self._alpha = value
            self._alphaSecret = secret
            self.alphaWrites[#self.alphaWrites + 1] = {
                kind = "set", value = value, result = value, secret = secret,
            }
        end
        function frame:GetAlpha()
            if self._alphaSecret then return SecretNumber(self._alpha) end
            return self._alpha
        end
        function frame:SetAlphaFromBoolean(cond, alphaTrue, alphaFalse)
            local condition
            if IsSecretBool(cond) then
                condition = cond.value
            elseif type(cond) == "boolean" then
                condition = cond
            else
                error("SetAlphaFromBoolean expected a boolean or secret boolean")
            end
            local chosen = condition and alphaTrue or alphaFalse
            local value
            if IsSecretNumber(chosen) then
                value = chosen.value
            elseif type(chosen) == "number" then
                value = chosen
            else
                error("SetAlphaFromBoolean alpha argument was not numeric")
            end
            self._alpha = value
            self._alphaSecret = true
            self.alphaWrites[#self.alphaWrites + 1] = {
                kind = "bool",
                condition = condition,
                inValue = Unbox(alphaTrue),
                outValue = Unbox(alphaFalse),
                result = value,
                secretIn = IsSecretNumber(alphaTrue),
                secretOut = IsSecretNumber(alphaFalse),
            }
        end
        function frame:GetFrameLevel() return self._frameLevel end
        function frame:SetFrameLevel(level) self._frameLevel = level end
        function frame:GetFrameStrata() return self._frameStrata end
        function frame:SetFrameStrata(strata) self._frameStrata = strata end
        function frame:SetModel(path) self._model = path end
        function frame:SetParticlesEnabled(enabled) self._particlesEnabled = enabled end
        function frame:SetCamera(index) self._camera = index end
        function frame:MakeCurrentCameraCustom() self._cameraCustom = true end
        function frame:SetCameraTarget(x, y, z) self._cameraTarget = { x, y, z } end
        function frame:SetCameraPosition(x, y, z) self._cameraPosition = { x, y, z } end
        function frame:ClearFog() self._fogCleared = true end
        function frame:SetKeepModelOnHide(keep) self._keepModelOnHide = keep end
        function frame:SetModelScale(scale) self._modelScale = scale end
        function frame:SetRoll(roll) self._roll = roll end
        function frame:SetModelAlpha(alpha) self._modelAlpha = alpha end
        function frame:SetBackdrop(backdrop)
            self._backdrop = backdrop
            self._backdropSets = self._backdropSets + 1
        end
        function frame:SetBackdropBorderColor(r, g, b, a)
            self._backdropBorderColor = { r = r, g = g, b = b, a = a or 1 }
        end
        function frame:GetWidth() return self._width end
        function frame:GetHeight() return self._height end
        function frame:SetWidth(w) self._width = w end
        function frame:SetHeight(h) self._height = h end
        function frame:SetSize(w, h) self._width, self._height = w, h end
        function frame:ClearAllPoints() self._points = {} end
        function frame:SetAllPoints() end
        function frame:SetPoint(...)
            self._points = self._points or {}
            self._points[#self._points + 1] = { ... }
        end
        function frame:EnableMouse(enabled) self._mouseEnabled = enabled end
        function frame:SetIgnoreParentAlpha(ignore) self._ignoreParentAlpha = ignore end
        function frame:Show() self._shown = true end
        function frame:Hide() self._shown = false end
        function frame:IsShown()
            if not self._shown then return false end
            if self._parent then return self._parent:IsShown() end
            return true
        end
        function frame:CreateTexture()
            local texture = {
                _points = {},
                _height = 0,
                _width = 0,
                _alpha = 1,
                _rotation = 0,
                _blendMode = "BLEND",
                _texCoord = { 0, 1, 0, 1 },
                _texture = nil,
                _color = { r = 1, g = 1, b = 1, a = 1 },
                _vertexColor = { r = 1, g = 1, b = 1, a = 1 },
            }
            function texture:SetPoint(...)
                self._points[#self._points + 1] = { ... }
            end
            function texture:ClearAllPoints() self._points = {} end
            function texture:SetHeight(v) self._height = v end
            function texture:SetWidth(v) self._width = v end
            function texture:SetSize(w, h) self._width, self._height = w, h end
            function texture:SetAlpha(a) self._alpha = a end
            function texture:SetRotation(r) self._rotation = r end
            function texture:SetBlendMode(mode) self._blendMode = mode end
            function texture:SetTexture(path) self._texture = path end
            function texture:SetTexCoord(l, r, t, b) self._texCoord = { l, r, t, b } end
            function texture:SetVertexColor(r, g, b, a)
                self._vertexColor = { r = r, g = g, b = b, a = a or 1 }
            end
            function texture:SetColorTexture(r, g, b, a)
                self._color = { r = r, g = g, b = b, a = a }
            end
            self._textures[#self._textures + 1] = texture
            return texture
        end
        function frame:GetAttribute(name) return self._attrs[name] end
        function frame:SetAttribute(name, value)
            self._attrs[name] = value
            if name == "unit" and self._hooks.OnAttributeChanged then
                self:FireAttributeChanged(name)
            end
        end
        function frame:FireAttributeChanged(name)
            local hooks = self._hooks.OnAttributeChanged
            if hooks then
                for i = 1, #hooks do hooks[i](self, name) end
            end
        end
        function frame:HookScript(event, fn)
            self._hooks[event] = self._hooks[event] or {}
            self._hooks[event][#self._hooks[event] + 1] = fn
        end
        function frame:SetScript(event, fn)
            self._scripts[event] = fn
        end
        function frame:RegisterEvent(event) self._events[event] = true end
        function frame:UnregisterAllEvents() self._events = {} end
        function frame:Fire(event, ...)
            if self._events[event] and self._scripts.OnEvent then
                self._scripts.OnEvent(self, event, ...)
            end
        end
        return frame
    end

    env.CreateFrame = function(objectType, name, parent)
        local frame = NewFrame(objectType, name, parent)
        if name then env[name] = frame end
        return frame
    end
    env.UIParent = env.CreateFrame("Frame", "UIParent", nil)

    function env.hooksecurefunc(target, methodName, hook)
        local original = target[methodName]
        if type(original) ~= "function" then
            error("hooksecurefunc: method not found: " .. tostring(methodName))
        end
        target[methodName] = function(self, ...)
            local a, b, c, d = original(self, ...)
            hook(self, ...)
            return a, b, c, d
        end
    end

    env.C_Timer = {
        NewTicker = function(_, fn)
            env.testTicker = fn
            return { Cancel = function() end }
        end,
        After = function(delay, fn)
            env.testAfterCallbacks = env.testAfterCallbacks or {}
            env.testAfterCallbacks[#env.testAfterCallbacks + 1] = { delay = delay, fn = fn }
        end,
    }
    function env.testRunAfter()
        local callbacks = env.testAfterCallbacks or {}
        env.testAfterCallbacks = {}
        for i = 1, #callbacks do callbacks[i].fn() end
    end
    env.DEFAULT_CHAT_FRAME = {
        messages = {},
        AddMessage = function(self, msg) self.messages[#self.messages + 1] = msg end,
    }
    env.strlower = function(s) return string.lower(s) end
    env.strtrim = function(s) return (s:match("^%s*(.-)%s*$")) end
    env.SlashCmdList = {}

    env.EllesmereUI = {
        registeredId = nil,
        openedId = nil,
        openedModuleKey = nil,
        pluginSpec = nil,
        RegisterPlugin = function(id, spec)
            env.EllesmereUI.registeredId = id
            env.EllesmereUI.pluginSpec = spec
            return true
        end,
        OpenPlugin = function(id, moduleKey)
            env.EllesmereUI.openedId = id
            env.EllesmereUI.openedModuleKey = moduleKey
            return true
        end,
        Widgets = {
            rows = {},
            SectionHeader = function(self, parent, text, y)
                self.rows[#self.rows + 1] = { kind = "header", text = text }
                return {}, 28
            end,
            Toggle = function(self, parent, text, y, get, set)
                self.rows[#self.rows + 1] = { kind = "toggle", text = text, get = get, set = set }
                return {}, 30
            end,
            Slider = function(self, parent, text, y, minVal, maxVal, step, get, set)
                self.rows[#self.rows + 1] = {
                    kind = "slider", text = text, get = get, set = set,
                    min = minVal, max = maxVal, step = step,
                }
                return {}, 50
            end,
            DualRow = function(self, parent, y, left, right)
                self.rows[#self.rows + 1] = { kind = "dual", left = left, right = right }
                return {}, 50
            end,
        },
    }

    -- Build an EUI-style roster button inside a header, with a unit already assigned.
    function env.testAddHeaderButton(header, unit)
        local button = env.CreateFrame("Button", nil, header)
        local n = 0
        for k in pairs(header) do
            if type(k) == "number" and k > n then n = k end
        end
        header[n + 1] = button
        if unit then
            button._attrs.unit = unit
            units[unit] = true
        end
        return button
    end

    function env.testUnitSet(unit, hp, maxHp)
        units[unit] = true
        health[unit] = hp or 100
        maxHealth[unit] = maxHp or 100
    end

    function env.testAddModel(button)
        local holder = env.CreateFrame("Frame", nil, button)
        return env.CreateFrame("PlayerModel", nil, holder)
    end

    return env
end

local function LoadAddon(env)
    local ns = {}
    local pack = { FullHealthFade = ns }
    loadInEnv(rootDir .. "/FullHealthFade/Core.lua", env, "NyarchBars", pack)
    loadInEnv(rootDir .. "/FullHealthFade/Options.lua", env, "NyarchBars", pack)
    loadInEnv(rootDir .. "/EUI.lua", env, "NyarchBars", pack)
    for _, frame in ipairs(env.testFrames) do
        if frame._events and frame._events.PLAYER_LOGIN then
            env.testEventFrame = frame
        end
    end
    assert(env.testEventFrame, "event frame was not created")
    return ns
end

local function Login(env)
    env.testEventFrame:Fire("PLAYER_LOGIN")
end

local function FireHealth(env, unit)
    env.testEventFrame:Fire("UNIT_HEALTH", unit)
end

local function near(a, b)
    return type(a) == "number" and math.abs(a - b) < 1e-9
end

local function GlowOf(button)
    for _, child in ipairs(button._children) do
        if child._scripts and child._scripts.OnUpdate then
            return child
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Test 1: basic party/raid discovery, full vs injured, health events
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local b1 = env.testAddHeaderButton(partyHeader, "party1")
    local b2 = env.testAddHeaderButton(partyHeader, "party2")
    local r1 = env.testAddHeaderButton(raidHeader, "raid1")
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("party2", 50, 100)
    env.testUnitSet("raid1", 100, 100)

    local ns = LoadAddon(env)
    check(env.EllesmereUI.registeredId == "NyarchBars", "plugin registered with EUI")
    local fhfModule
    if env.EllesmereUI.pluginSpec then
        for _, m in ipairs(env.EllesmereUI.pluginSpec.modules or {}) do
            if m.key == "FullHealthFade" then fhfModule = m end
        end
    end
    check(fhfModule and fhfModule.pages[1] == "General", "plugin has Full Health Fade General page")
    Login(env)

    -- EUI sets plain alpha 1 on each button
    b1:SetAlpha(1)
    b2:SetAlpha(1)
    r1:SetAlpha(1)
    check(near(b1._alpha, 0.4), "full-health party frame dims to 40%")
    check(near(b2._alpha, 1), "injured party frame stays at 100%")
    check(near(r1._alpha, 0.4), "full-health raid frame dims to 40%")

    -- Health drops below full, then heals back to full
    env.testHealth.party1 = 99
    FireHealth(env, "party1")
    check(near(b1._alpha, 1), "damaged frame returns to normal opacity")
    env.testHealth.party1 = 100
    FireHealth(env, "party1")
    check(near(b1._alpha, 0.4), "healed frame dims again")

    -- Zero alpha (hidden) is respected
    b1:SetAlpha(0)
    check(b1._alpha == 0, "EUI hidden alpha 0 is preserved")
    b1:SetAlpha(1)
    check(near(b1._alpha, 0.4), "restored alpha gets health fade again")
end

---------------------------------------------------------------------------
-- Test 1b: strict "below 100%" boundary (only exactly 100% dims)
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local p = env.testAddHeaderButton(partyHeader, "party1")
    local r = env.testAddHeaderButton(raidHeader, "raid1")
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("raid1", 100, 100)

    local ns = LoadAddon(env)
    Login(env)
    p:SetAlpha(1)
    r:SetAlpha(1)
    check(near(p._alpha, 0.4) and near(r._alpha, 0.4), "exactly 100% health dims party and raid frames")
    check(env.testPredictedUsed == true, "health fade uses the same predicted health as EUI's bars")

    -- 99.99% health (one missing HP out of 10000) stays at normal opacity.
    env.testHealth.party1 = 9999
    env.testMaxHealth.party1 = 10000
    FireHealth(env, "party1")
    check(near(p._alpha, 1), "99.99% health stays at normal opacity")

    -- One missing HP out of one million is still strictly below 100%.
    env.testHealth.raid1 = 999999
    env.testMaxHealth.raid1 = 1000000
    FireHealth(env, "raid1")
    check(near(r._alpha, 1), "999999/1000000 health stays at normal opacity")

    -- Exactly full dims again.
    env.testHealth.party1 = 10000
    FireHealth(env, "party1")
    env.testHealth.raid1 = 1000000
    FireHealth(env, "raid1")
    check(near(p._alpha, 0.4) and near(r._alpha, 0.4), "exact 100% dims again after healing")

    -- Losing a single HP immediately restores normal opacity.
    env.testHealth.raid1 = 999999
    FireHealth(env, "raid1")
    check(near(r._alpha, 1), "losing one HP restores normal opacity")

    -- Secret range path keeps the same strict boundary.
    env.testRangeSecret.raid1 = true
    env.testRange.raid1 = true
    r:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(r._alpha, 1), "range path: 999999/1000000 + in range stays at normal opacity")
    env.testHealth.raid1 = 1000000
    FireHealth(env, "raid1")
    check(near(r._alpha, 0.4), "out-of-range path: exactly 100% + in range -> 40%")
    env.testRange.raid1 = false
    r:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(r._alpha, 0.16), "out-of-range path: exactly 100% + out of range -> 16%")
    env.testHealth.raid1 = 999999
    FireHealth(env, "raid1")
    check(near(r._alpha, 0.4), "out-of-range path: one HP missing + out of range -> 40%")
    check(env.testPredictedUsed == true, "range path also uses predicted health")

    -- A prediction-only change updates the fade immediately, even while actual
    -- health has not changed yet. This removes the stale full-health fade at ~80%.
    env.testHealth.party1 = 100
    env.testPredictedHealth.party1 = 80
    env.testEventFrame:Fire("UNIT_HEAL_PREDICTION", "party1")
    check(near(p._alpha, 1), "UNIT_HEAL_PREDICTION clears the fade at 80% predicted health")
    env.testPredictedHealth.party1 = 9999
    env.testMaxHealth.party1 = 10000
    env.testEventFrame:Fire("UNIT_HEAL_PREDICTION", "party1")
    check(near(p._alpha, 1), "predicted 99.99% health stays at normal opacity")
    env.testPredictedHealth.party1 = 10000
    env.testEventFrame:Fire("UNIT_HEAL_PREDICTION", "party1")
    check(near(p._alpha, 0.4), "predicted exactly 100% health dims again")
    env.testPredictedHealth.party1 = nil
end

---------------------------------------------------------------------------
-- Test 2: secret range alpha + health fade composed through SetAlphaFromBoolean
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local raidHeader = env.CreateFrame("Frame", "ERFGroupHeader1", nil)
    local r = env.testAddHeaderButton(raidHeader, "raid1")
    env.testUnitSet("raid1", 100, 100)
    env.testRangeSecret.raid1 = true
    env.testRange.raid1 = true

    local ns = LoadAddon(env)
    Login(env)

    r:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(r._alpha, 0.4), "in range + full health -> 40%")
    local last = r.alphaWrites[#r.alphaWrites]
    check(last.kind == "bool" and last.secretIn and last.secretOut,
        "health alpha values are passed as secret curve results")
    check(near(last.inValue, 0.4) and near(last.outValue, 0.16),
        "in-range curve is 40%, out-of-range curve is 16% at full health")

    -- Out of range, still full health
    env.testRange.raid1 = false
    r:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(r._alpha, 0.16), "out of range + full health -> 16%")

    -- Injured, out of range
    env.testHealth.raid1 = 30
    FireHealth(env, "raid1")
    check(near(r._alpha, 0.4), "out of range + injured -> 40%")

    -- Injured, in range
    env.testRange.raid1 = true
    r:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(r._alpha, 1), "in range + injured -> 100%")

    -- Heal back to full, in range
    env.testHealth.raid1 = 100
    FireHealth(env, "raid1")
    check(near(r._alpha, 0.4), "healed in-range frame dims to 40%")

    -- Turn raid frames off: EUI's requested alpha is restored, not health-faded
    ns.db.raid = false
    ns.Refresh()
    last = r.alphaWrites[#r.alphaWrites]
    check(last.kind == "bool" and near(last.inValue, 1) and near(last.outValue, 0.4),
        "disabling raid frames restores EUI's in/out alpha bases")
    check(near(r._alpha, 1), "raid frame is back to EUI alpha when disabled")
    FireHealth(env, "raid1")
    check(near(r._alpha, 1), "health events do not affect a disabled frame kind")

    ns.db.raid = true
    ns.Refresh()
    check(near(r._alpha, 0.4), "re-enabling raid frames reapplies the fade")
end

---------------------------------------------------------------------------
-- Test 3: opacity changes, global disable, re-enable
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    env.testUnitSet("party1", 100, 100)

    local ns = LoadAddon(env)
    Login(env)
    b:SetAlpha(1)
    check(near(b._alpha, 0.4), "default opacity is 40%")

    ns.db.opacity = 25
    ns.Refresh()
    check(near(b._alpha, 0.25), "opacity change applies immediately")

    ns.db.opacity = 100
    ns.Refresh()
    check(near(b._alpha, 1), "100% opacity disables the fade")

    ns.db.opacity = 40
    ns.db.enabled = false
    ns.Refresh()
    check(near(b._alpha, 1), "global disable restores EUI alpha")
    env.testHealth.party1 = 50
    FireHealth(env, "party1")
    check(near(b._alpha, 1), "health events do nothing while disabled")

    ns.db.enabled = true
    ns.Refresh()
    check(near(b._alpha, 1), "injured frame stays normal after re-enable")
    env.testHealth.party1 = 100
    FireHealth(env, "party1")
    check(near(b._alpha, 0.4), "full frame dims after re-enable")
end

---------------------------------------------------------------------------
-- Test 4: 3D portrait models mirror the health fade
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local r = env.testAddHeaderButton(raidHeader, "raid1")
    local model = env.testAddModel(r)
    env.testUnitSet("raid1", 100, 100)
    env.testRangeSecret.raid1 = true
    env.testRange.raid1 = true

    local ns = LoadAddon(env)
    Login(env)
    r:SetAlpha(1)
    model:SetAlpha(1)
    check(near(r._alpha, 0.4), "frame dims with 3D portrait")
    check(near(model._alpha, 0.4), "3D portrait dims at full health")

    env.testHealth.raid1 = 50
    model:SetAlpha(1)
    FireHealth(env, "raid1")
    check(near(model._alpha, 1), "3D portrait is normal when injured")
    check(near(r._alpha, 1), "frame is normal when injured")

    env.testRange.raid1 = false
    model:SetAlphaFromBoolean(env.UnitInRange("raid1"), 1, 0.4)
    check(near(model._alpha, 0.4), "3D portrait follows secret range alpha while injured")

    env.testHealth.raid1 = 100
    FireHealth(env, "raid1")
    check(near(model._alpha, 0.16), "3D portrait combines full-health fade with out-of-range fade")

    ns.db.enabled = false
    ns.Refresh()
    check(near(model._alpha, 0.4), "disabling restores 3D portrait range alpha")
end

---------------------------------------------------------------------------
-- Test 5: self buttons, late buttons and unit reassignment
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local selfBtn = env.CreateFrame("Button", "ERFPartySelfButton", nil)
    selfBtn._attrs.unit = "player"
    local raidSelf = env.CreateFrame("Button", "ERFPartyRaidSelfButton", nil)
    raidSelf._attrs.unit = "player"
    env.testUnitSet("player", 100, 100)

    local ns = LoadAddon(env)
    Login(env)
    selfBtn:SetAlpha(1)
    raidSelf:SetAlpha(1)
    check(near(selfBtn._alpha, 0.4), "party self button dims when full")
    check(near(raidSelf._alpha, 0.4), "party raid-self button dims when full")

    -- Add a late roster button: periodic scan picks it up.
    local late = env.CreateFrame("Button", nil, partyHeader)
    partyHeader[1] = late
    env.testUnitSet("party1", 100, 100)
    late._attrs.unit = "party1"
    env.testTicker()
    late:SetAlpha(1)
    check(near(late._alpha, 0.4), "late-created button is discovered by the scan ticker")

    -- Unit reassignment: button now shows party3 (injured)
    env.testUnitSet("party3", 20, 100)
    late:SetAttribute("unit", "party3")
    late:SetAlpha(1)
    check(near(late._alpha, 1), "reassigned button uses its new unit's health")
    env.testHealth.party3 = 100
    FireHealth(env, "party3")
    check(near(late._alpha, 0.4), "health events follow the reassigned unit")
end

---------------------------------------------------------------------------
-- Test 6: empty units and secret base alpha fall back cleanly
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    env.testUnitSet("party1", 100, 100)

    local ns = LoadAddon(env)
    Login(env)

    -- Unit missing: EUI hides the button with alpha 0; health events must not unhide it.
    b._attrs.unit = nil
    b:SetAlpha(0)
    FireHealth(env, "party1")
    check(b._alpha == 0, "button without a unit stays hidden after a health event")

    -- Restore unit and simulate normal EUI alpha
    b._attrs.unit = "party1"
    b:SetAlpha(1)
    check(near(b._alpha, 0.4), "normal alpha still works after empty-unit state")

    -- Simulate another feature writing a secret base alpha: pass it through untouched.
    local secretAlpha = env.UnitHealthPercent("party1", false, { Evaluate = function() return 0.75 end })
    b:SetAlpha(secretAlpha)
    check(near(b._alpha, 0.75), "a secret base alpha is passed through untouched")
    env.testHealth.party1 = 50
    FireHealth(env, "party1")
    check(near(b._alpha, 0.75), "health events do not overwrite a frame with a secret base")
end

---------------------------------------------------------------------------
-- Test 7: attaching after EUI already set a secret range alpha (bootstrap)
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    env.testUnitSet("party1", 100, 100)
    env.testRangeSecret.party1 = true
    env.testRange.party1 = true
    env.EllesmereUIDB = {
        activeProfile = "Default",
        profiles = {
            Default = {
                addons = {
                    EllesmereUIRaidFrames = { oorAlpha = 0.5, party_oorAlpha = 0.3 },
                },
            },
        },
    }

    -- EUI applied the in-range secret alpha before the addon attached.
    b:SetAlphaFromBoolean(env.UnitInRange("party1"), 1, 0.3)
    check(near(b._alpha, 1), "precondition: EUI secret range alpha is in place")

    local ns = LoadAddon(env)
    Login(env)
    check(near(b._alpha, 0.4), "bootstrap dims a full-health frame whose prior alpha was secret")

    env.testRange.party1 = false
    b:SetAlphaFromBoolean(env.UnitInRange("party1"), 1, 0.3)
    check(near(b._alpha, 0.12), "bootstrap preserves party out-of-range opacity (0.3 x 0.4)")

    ns.db.enabled = false
    ns.Refresh()
    check(near(b._alpha, 0.3), "disabling restores the bootstrapped out-of-range alpha")
end

---------------------------------------------------------------------------
-- Test 8: player cast glow - targeting by name, pulse, stop events
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local b1 = env.testAddHeaderButton(partyHeader, "party1")
    local b2 = env.testAddHeaderButton(partyHeader, "party2")
    local r1 = env.testAddHeaderButton(raidHeader, "raid1")
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("party2", 100, 100)
    env.testUnitSet("raid1", 50, 100)
    env.testNames.party1 = "Alice"
    env.testNames.party2 = "Bob"
    env.testNames.raid1 = "Cara"

    local ns = LoadAddon(env)
    Login(env)
    check(GlowOf(b1) == nil and GlowOf(b2) == nil and GlowOf(r1) == nil,
        "no cast-glow overlays are created before a cast")
    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-1")
    local g1 = GlowOf(b1)
    check(g1 and g1._shown == true, "casting on party1 by name creates and shows its glow")
    check(GlowOf(b2) == nil and GlowOf(r1) == nil, "other frames stay unlit")
    check(g1._ignoreParentAlpha == true, "cast glow ignores the frame's 40% alpha")
    check(g1._frameLevel > b1._frameLevel, "cast glow sits above the button's frame level")
    check(#g1._textures == 6 and #g1._sparkles == 6,
        "cast glow has six built-in sparkle sprites beside the backdrop border")
    check(g1._sparkles[1].sparkle._texture == "Interface\\Cooldown\\star4",
        "sparkles use Blizzard's existing Cooldown star4 texture")
    check(g1._sparkles[1].sparkle._blendMode == "ADD",
        "sparkles use additive blending")
    local bd = g1._backdrop
    check(bd ~= nil, "cast glow sets a backdrop border")
    check(bd and bd.edgeFile == "Interface\\AddOns\\EllesmereUI\\media\\borders\\lightspark-border.TGA",
        "cast glow uses EllesmereUI's existing Lightspark border asset")
    check(bd and bd.edgeSize == 16, "default border size maps to the native 16px Lightspark edge")
    check(bd and bd.insets and bd.insets.left == -4 and bd.insets.right == -4,
        "Lightspark border sits just outside the frame edges")
    check(near(g1._backdropBorderColor.r, 1) and near(g1._backdropBorderColor.g, 0.82)
        and near(g1._backdropBorderColor.b, 0.25), "default glow color is applied")

    -- Orbit speed is constant from the first frame: no fast-then-slow start burst.
    local function sparkleAngle()
        local p = g1._sparkles[1].sparkle._points[1]
        return atan2(p[5] / (46 * 0.5 + 12), p[4] / (72 * 0.5 + 12))
    end
    local function angleDelta(a, b)
        local d = b - a
        while d > math.pi do d = d - math.pi * 2 end
        while d < -math.pi do d = d + math.pi * 2 end
        return d
    end
    env.testTime = 0.05
    g1._scripts.OnUpdate(g1)
    local startA1 = sparkleAngle()
    env.testTime = 0.15
    g1._scripts.OnUpdate(g1)
    local startStep = angleDelta(startA1, sparkleAngle())
    env.testTime = 1.05
    g1._scripts.OnUpdate(g1)
    local laterA1 = sparkleAngle()
    env.testTime = 1.15
    g1._scripts.OnUpdate(g1)
    local laterStep = angleDelta(laterA1, sparkleAngle())
    check(startStep > 0 and math.abs(startStep - laterStep) < 1e-6,
        "sparkle orbit speed is constant from cast start (no fast-then-slow burst)")

    -- Pulse runs through the OnUpdate script and changes the backdrop alpha
    -- (after the brief start bloom has settled).
    env.testTime = 1.0
    g1._scripts.OnUpdate(g1)
    local a0 = g1._backdropBorderColor.a
    env.testTime = 1.349
    g1._scripts.OnUpdate(g1)
    local a1 = g1._backdropBorderColor.a
    check(a0 >= 0.35 and a0 <= 1 and a1 >= 0.35 and a1 <= 1, "pulse alpha stays in a visible range")
    check(math.abs(a1 - a0) > 0.1, "pulse alpha changes over time")

    -- Sparkles orbit outside the border, twinkle, and stay visible during the cast.
    local sparkle1 = g1._sparkles[1].sparkle
    env.testTime = 1.0
    g1._scripts.OnUpdate(g1)
    local sx0, sy0 = sparkle1._points[1][4], sparkle1._points[1][5]
    local sa0, ssz0, srot0 = sparkle1._alpha, sparkle1._width, sparkle1._rotation
    check(sparkle1._alpha > 0 and math.abs(sx0) + math.abs(sy0) > 10,
        "sparkles are visible and orbit outside the frame border")
    env.testTime = 1.3
    g1._scripts.OnUpdate(g1)
    local sx1, sy1 = sparkle1._points[1][4], sparkle1._points[1][5]
    check(math.abs(sx1 - sx0) + math.abs(sy1 - sy0) > 0.01 and sparkle1._rotation ~= srot0,
        "sparkles travel and rotate around the frame over time")
    check(math.abs(sparkle1._alpha - sa0) > 0.001 or math.abs(sparkle1._width - ssz0) > 0.001,
        "sparkles twinkle over time")
    check(sparkle1._vertexColor.g > g1._backdropBorderColor.g
        and sparkle1._vertexColor.b > g1._backdropBorderColor.b,
        "sparkles are tinted whiter than the gold border")

    -- No 3D models are created for the cast effect.
    local playerModels = 0
    for _, frame in ipairs(env.testFrames) do
        if frame._objectType == "PlayerModel" then playerModels = playerModels + 1 end
    end
    check(playerModels == 0, "cast effect creates no PlayerModel frames")

    -- A stop event for another unit does not clear the player's glow.
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "party1", "Cast-1")
    check(g1._shown == true, "another unit's stop event does not clear the glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-1")
    check(g1._shown == false and GlowOf(b1) == nil, "player cast stop hides and releases the Lightspark border")

    -- The next cast targets the other button and reuses the pooled glow.
    env.testSpellTargetName = "Bob"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-1b")
    local g2 = GlowOf(b2)
    check(g2 and g2._shown == true and GlowOf(b1) == nil,
        "next cast shows the Lightspark border on the new target")
    check(g2 == g1, "the cast glow frame is reused from the pool")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-1b")
end

---------------------------------------------------------------------------
-- Test 9: cast glow target fallbacks (secret name, mouseover, target, channels)
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local b1 = env.testAddHeaderButton(partyHeader, "party1")
    local b2 = env.testAddHeaderButton(partyHeader, "party2")
    local r1 = env.testAddHeaderButton(raidHeader, "raid1")
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("party2", 100, 100)
    env.testUnitSet("raid1", 100, 100)
    env.testNames.party1 = "Alice"
    env.testNames.party2 = "Bob"
    env.testNames.raid1 = "Cara"

    local ns = LoadAddon(env)
    Login(env)

    -- Secret/unreadable target name falls back to mouseover (e.g. click-cast).
    env.testSpellTargetName = env.UnitHealthPercent("party1", false, { Evaluate = function() return 0 end })
    env.testAliases.mouseover = "party2"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-2")
    local g2 = GlowOf(b2)
    check(g2 and g2._shown == true and GlowOf(b1) == nil and GlowOf(r1) == nil,
        "secret target name falls back to mouseover party member")
    env.testEventFrame:Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-2")
    check(g2._shown == false and GlowOf(b2) == nil, "failed cast hides the glow")

    -- Mouseover macro on a raid member (target name secret in combat).
    env.testSpellTargetName = env.UnitHealthPercent("party1", false, { Evaluate = function() return 0 end })
    env.testAliases.mouseover = "raid1"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-3")
    local gr = GlowOf(r1)
    check(gr and gr._shown == true, "mouseover fallback works for raid frames")
    env.testEventFrame:Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-3")
    check(gr._shown == false and GlowOf(r1) == nil, "interrupted cast hides the glow")

    -- Normal target when there is no mouseover.
    env.testUnits.mouseover = nil
    env.testAliases.mouseover = nil
    env.testAliases.target = "party2"
    env.testUnits.target = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-4")
    g2 = GlowOf(b2)
    check(g2 and g2._shown == true, "target fallback works without mouseover")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-4")

    -- A normal spell with no unit target (for example a ground-targeted spell)
    -- must not light up a party frame under the cursor.
    env.testSpellTargetName = nil
    env.testAliases.mouseover = "party2"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-4b")
    check(GlowOf(b2) == nil, "ground-targeted cast with no unit target shows no glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-4b")
    env.testUnits.mouseover = nil
    env.testAliases.mouseover = nil

    -- Channels ignore UnitSpellTargetName (it tracks the last normal cast) and use
    -- mouseover/target for the current channel target.
    env.testSpellTargetName = "Alice"
    env.testAliases.target = "raid1"
    env.testEventFrame:Fire("UNIT_SPELLCAST_CHANNEL_START", "player", "Cast-5")
    gr = GlowOf(r1)
    check(gr and gr._shown == true and GlowOf(b1) == nil,
        "channel start uses target instead of stale cast target name")
    env.testEventFrame:Fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "Cast-5")
    check(gr._shown == false and GlowOf(r1) == nil, "channel stop hides the glow")

    -- Empowered casts behave like channels.
    env.testEventFrame:Fire("UNIT_SPELLCAST_EMPOWER_START", "player", "Cast-6")
    gr = GlowOf(r1)
    check(gr and gr._shown == true, "empowered cast shows target glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_EMPOWER_STOP", "player", "Cast-6")
    check(gr._shown == false and GlowOf(r1) == nil, "empower stop hides the glow")

    -- A readable target name that is not a party/raid member must not guess from
    -- mouseover or target (for example an enemy spell with a party frame hovered).
    env.testSpellTargetName = "Boss"
    env.testAliases.mouseover = "party2"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-7")
    check(GlowOf(b1) == nil and GlowOf(b2) == nil and GlowOf(r1) == nil,
        "cast on a non-party/raid target shows no glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-7")

    -- Other units' casts are ignored.
    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "party2", "Cast-8")
    check(GlowOf(b1) == nil, "casts by other units do not trigger the glow")
end

---------------------------------------------------------------------------
-- Test 10: cast glow settings, disable, and roster reassignment
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b1 = env.testAddHeaderButton(partyHeader, "party1")
    local b2 = env.testAddHeaderButton(partyHeader, "party2")
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("party2", 100, 100)
    env.testNames.party1 = "Alice"
    env.testNames.party2 = "Bob"

    local ns = LoadAddon(env)
    Login(env)

    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-10")
    local g1 = GlowOf(b1)
    check(g1 and g1._shown == true, "glow active before settings changes")

    -- Disable cast glow only: fade behavior stays, glow hides and comes back.
    ns.db.castGlowEnabled = false
    ns.Refresh()
    check(g1._shown == false and GlowOf(b1) == nil, "disabling cast glow hides the Lightspark border")
    check(near(b1._alpha, 0.4), "disabling cast glow does not disable the full-health fade")
    ns.db.castGlowEnabled = true
    ns.Refresh()
    g1 = GlowOf(b1)
    check(g1 and g1._shown == true, "re-enabling cast glow restores the active border")

    -- Color and border size update live.
    ns.db.glowR, ns.db.glowG, ns.db.glowB, ns.db.glowSize = 0, 1, 0.5, 6
    ns.Refresh()
    local bc = g1._backdropBorderColor
    check(near(bc.r, 0) and near(bc.g, 1) and near(bc.b, 0.5),
        "glow color setting applies live to the Lightspark border")
    check(g1._backdrop.edgeSize == 24, "border size 5-6 maps to the native 24px Lightspark edge")
    ns.db.glowSize = 8
    ns.Refresh()
    check(g1._backdrop.edgeSize == 32, "border size 7-8 maps to the native 32px Lightspark edge")
    ns.db.glowSize = 1
    ns.Refresh()
    check(g1._backdrop.edgeSize == 12, "border size 1-2 maps to the native 12px Lightspark edge")

    -- Roster reassignment (button units swap) moves the glow to the new button.
    b1:SetAttribute("unit", "party2")
    b2:SetAttribute("unit", "party1")
    check(GlowOf(b1) == nil, "old button loses the glow after reassignment")
    local g2 = GlowOf(b2)
    check(g2 and g2._shown == true, "button now holding the cast target gains the glow")

    -- Master disable hides the glow; stop clears state.
    ns.db.enabled = false
    ns.Refresh()
    check(g2._shown == false and GlowOf(b2) == nil, "master disable hides the cast glow")
    ns.db.enabled = true
    ns.Refresh()
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-10")
    check(GlowOf(b2) == nil, "cast stop after re-enable clears the glow")
end

---------------------------------------------------------------------------
-- Test 11: player frame testing target for the cast effect (not the fade)
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    env.testAddHeaderButton(partyHeader, "party1")
    local player = env.CreateFrame("Button", "EllesmereUIUnitFrames_Player", nil)
    player._attrs.unit = "player"
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("player", 100, 100)
    env.testNames.player = "Me"
    env.testNames.party1 = "Alice"

    local ns = LoadAddon(env)
    Login(env)
    check(GlowOf(player) == nil, "no player-frame glow exists before a cast")
    player:SetAlpha(1)
    check(near(player._alpha, 1), "full-health fade does not apply to the player frame")

    env.testSpellTargetName = "Me"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Self")
    local playerGlow = GlowOf(player)
    check(playerGlow and playerGlow._shown == true, "self-cast shows the cast glow on the player frame")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Self")
    check(playerGlow._shown == false and GlowOf(player) == nil, "self-cast stop hides the effect")

    -- /fhf preview shows the Lightspark border on the player frame for 4 seconds.
    env.testAfterCallbacks = {}
    env.SlashCmdList.FULLHEALTHFADE("preview")
    playerGlow = GlowOf(player)
    check(playerGlow and playerGlow._shown == true, "/fhf preview shows the cast effect on the player frame")
    check(env.testAfterCallbacks[1] and env.testAfterCallbacks[1].delay == 4,
        "preview schedules a 4-second timeout")
    env.testRunAfter()
    check(playerGlow._shown == false and GlowOf(player) == nil, "preview timeout hides the effect")

    -- A real cast started during preview cancels the preview timeout instead of being cleared by it.
    env.testAfterCallbacks = {}
    env.SlashCmdList.FULLHEALTHFADE("preview")
    env.testSpellTargetName = "Me"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Self-Preview")
    env.testRunAfter()
    playerGlow = GlowOf(player)
    check(playerGlow and playerGlow._shown == true,
        "stale preview timeout cannot clear a real cast started during preview")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Self-Preview")

    ns.db.playerTest = false
    ns.Refresh()
    env.testSpellTargetName = "Me"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Self-2")
    check(GlowOf(player) == nil, "disabling Player Frame (Testing) removes the player-frame cast effect")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Self-2")
end

---------------------------------------------------------------------------
-- Test 12: options page widgets mutate settings and refresh
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local ns = LoadAddon(env)
    local spec = env.EllesmereUI.pluginSpec
    local module
    for _, m in ipairs(spec and spec.modules or {}) do
        if m.key == "FullHealthFade" then module = m end
    end
    check(module and type(module.buildPage) == "function", "plugin exposes buildPage")

    local pageHeight = module.buildPage("General", {}, 0)
    check(type(pageHeight) == "number" and pageHeight > 0, "buildPage returns a positive height")
    local rows = env.EllesmereUI.Widgets.rows
    local toggles, sliders, controls = {}, {}, {}
    for _, row in ipairs(rows) do
        if row.kind == "toggle" then
            toggles[row.text] = row
            controls[row.text] = row
        elseif row.kind == "slider" then
            sliders[row.text] = row
            controls[row.text] = row
        elseif row.kind == "dual" then
            if row.left then controls[row.left.text] = row.left end
            if row.right then
                controls[row.right.text] = row.right
                if row.right.type == "slider" then sliders[row.right.text] = row.right end
            end
        end
    end
    check(toggles["Enable Full-Health Fade"] ~= nil, "enable toggle exists")
    check(sliders["Full-Health Opacity"] ~= nil, "opacity slider exists")
    check(toggles["Party Frames"] ~= nil and toggles["Raid Frames"] ~= nil, "party and raid toggles exist")
    check(toggles["Pet Frames"] ~= nil, "pet frames toggle exists")
    check(sliders["Full-Health Opacity"].min == 5 and sliders["Full-Health Opacity"].max == 100,
        "opacity slider range is 5-100")

    check(toggles["Enable Cast Glow"] ~= nil, "cast glow toggle exists")
    check(toggles["Player Frame (Testing)"] ~= nil, "player-frame testing toggle exists")
    check(toggles["Enable Holy Animation"] == nil, "obsolete holy-model toggle is removed")
    check(sliders["Holy Intensity"] == nil, "obsolete holy-model intensity slider is removed")
    check(sliders["Pulse Speed"] ~= nil and sliders["Pulse Speed"].min == 50 and sliders["Pulse Speed"].max == 200,
        "pulse speed slider exists with 50-200 range")
    check(controls["Glow Color"] ~= nil and controls["Glow Color"].type == "colorpicker",
        "glow color picker exists")
    check(sliders["Border Size"] ~= nil and sliders["Border Size"].min == 1 and sliders["Border Size"].max == 8,
        "glow border size slider exists")

    sliders["Full-Health Opacity"].set(25)
    check(ns.db.opacity == 25, "slider writes opacity")
    toggles["Raid Frames"].set(false)
    check(ns.db.raid == false, "raid toggle writes setting")
    toggles["Party Frames"].set(false)
    check(ns.db.party == false, "party toggle writes setting")
    toggles["Pet Frames"].set(false)
    check(ns.db.pet == false, "pet toggle writes setting")

    toggles["Enable Cast Glow"].set(false)
    check(ns.db.castGlowEnabled == false, "cast glow toggle writes setting")
    toggles["Player Frame (Testing)"].set(false)
    check(ns.db.playerTest == false, "player-frame testing toggle writes setting")
    sliders["Pulse Speed"].set(150)
    check(ns.db.glowSpeed == 150, "pulse speed slider writes setting")
    controls["Glow Color"].setValue(0.2, 0.4, 0.8)
    check(near(ns.db.glowR, 0.2) and near(ns.db.glowG, 0.4) and near(ns.db.glowB, 0.8),
        "glow color picker writes setting")
    controls["Border Size"].setValue(5)
    check(ns.db.glowSize == 5, "border size slider writes setting")

    env.SlashCmdList.FULLHEALTHFADE("on")
    check(ns.db.enabled == true, "/fhf on enables")
    env.SlashCmdList.FULLHEALTHFADE("off")
    check(ns.db.enabled == false, "/fhf off disables")
    env.SlashCmdList.FULLHEALTHFADE("")
    check(env.EllesmereUI.openedId == "NyarchBars" and env.EllesmereUI.openedModuleKey == "FullHealthFade",
        "/fhf opens the Full Health Fade plugin page")
end

---------------------------------------------------------------------------
-- Test 13: removed/recreated buttons and models are pruned and collected
---------------------------------------------------------------------------
do
    local function RemoveFromHeader(header, button)
        for k, v in pairs(header) do
            if type(k) == "number" and v == button then header[k] = nil end
        end
        for i = 1, #header._children do
            if header._children[i] == button then
                table.remove(header._children, i)
                break
            end
        end
    end
    local function ForgetTree(env, frame)
        for i = #env.testFrames, 1, -1 do
            if env.testFrames[i] == frame then table.remove(env.testFrames, i) end
        end
        local children = {}
        for i = 1, #frame._children do children[i] = frame._children[i] end
        for i = 1, #children do ForgetTree(env, children[i]) end
    end

    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    local model = env.testAddModel(b)
    env.testUnitSet("party1", 100, 100)
    local ns = LoadAddon(env)
    Login(env)
    b:SetAlpha(1)
    model:SetAlpha(1)
    check(near(b._alpha, 0.4) and near(model._alpha, 0.4),
        "recreation precondition: button and model are faded")

    env.testNames.party1 = "Alice"
    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Prune")
    local glow = GlowOf(b)
    check(glow ~= nil, "recreation precondition: active cast glow exists")
    local weakB = setmetatable({ b }, { __mode = "v" })
    local weakModel = setmetatable({ model }, { __mode = "v" })

    -- EUI discards the old button and its 3D portrait.
    RemoveFromHeader(partyHeader, b)
    ForgetTree(env, b)
    b, model = nil, nil

    env.testTicker()
    collectgarbage("collect")
    collectgarbage("collect")
    check(weakB[1] == nil, "discarded button is collected after scan prunes its state")
    check(weakModel[1] == nil, "discarded 3D model is collected after scan prunes its state")
    check(glow._shown == false, "discarded button's glow is hidden and returned to the pool")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Prune")
    check(partyHeader[1] == nil, "recreation precondition: header is empty")
end

---------------------------------------------------------------------------
-- Test 14: recreated 3D model under an existing button is pruned on full scan
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local r = env.testAddHeaderButton(raidHeader, "raid1")
    local holder = env.CreateFrame("Frame", nil, r)
    local oldModel = env.CreateFrame("PlayerModel", nil, holder)
    env.testUnitSet("raid1", 100, 100)
    local ns = LoadAddon(env)
    Login(env)
    oldModel:SetAlpha(1)
    check(near(oldModel._alpha, 0.4), "old model is faded before recreation")

    local weakOld = setmetatable({ oldModel }, { __mode = "v" })
    for i = 1, #holder._children do
        if holder._children[i] == oldModel then table.remove(holder._children, i) break end
    end
    for i = #env.testFrames, 1, -1 do
        if env.testFrames[i] == oldModel then table.remove(env.testFrames, i) end
    end
    oldModel = nil

    local newModel = env.CreateFrame("PlayerModel", nil, holder)
    env.testEventFrame:Fire("GROUP_ROSTER_UPDATE")
    collectgarbage("collect")
    collectgarbage("collect")
    check(weakOld[1] == nil, "removed 3D model state is pruned and collected on full rescan")
    newModel:SetAlpha(1)
    check(near(newModel._alpha, 0.4), "replacement 3D model is tracked and faded")
end

---------------------------------------------------------------------------
-- Test 15: steady-state scans do not restyle glows or create frames
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    local r = env.testAddHeaderButton(raidHeader, "raid1")
    env.testAddModel(r)
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("raid1", 100, 100)
    local ns = LoadAddon(env)
    Login(env)
    env.testNames.party1 = "Alice"
    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Steady")
    local glow = GlowOf(b)
    check(glow ~= nil, "active glow exists before steady-state scans")
    local framesBefore = #env.testFrames
    local backdropSets = glow._backdropSets
    local backdropRef = glow._backdrop

    for _ = 1, 20 do
        env.testTicker()
    end
    check(#env.testFrames == framesBefore, "steady-state scans create no new frames or textures")
    check(glow._backdropSets == backdropSets, "steady-state scans do not restyle glows")
    check(glow._backdrop == backdropRef, "glow backdrop table is reused")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Steady")
end

---------------------------------------------------------------------------
-- Test 16: a pruned frame that reappears is reattached without duplicate hooks/glow
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local b = env.testAddHeaderButton(partyHeader, "party1")
    env.testUnitSet("party1", 100, 100)
    local ns = LoadAddon(env)
    Login(env)
    env.testNames.party1 = "Alice"
    env.testSpellTargetName = "Alice"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Reattach")
    local glow = GlowOf(b)
    check(glow ~= nil, "reattach precondition: active glow exists")

    -- Temporarily absent from the header: pruned, but the frame stays alive.
    for k, v in pairs(partyHeader) do
        if type(k) == "number" and v == b then partyHeader[k] = nil end
    end
    for i = 1, #partyHeader._children do
        if partyHeader._children[i] == b then table.remove(partyHeader._children, i) break end
    end
    env.testTicker()
    local writesBefore = #b.alphaWrites
    FireHealth(env, "party1")
    check(#b.alphaWrites == writesBefore, "pruned frame is no longer driven by health events")

    -- It comes back (for example after a temporary header rebuild).
    partyHeader[1] = b
    partyHeader._children[#partyHeader._children + 1] = b
    env.testTicker()
    local glowCount = 0
    for _, child in ipairs(b._children) do
        if child._scripts and child._scripts.OnUpdate then glowCount = glowCount + 1 end
    end
    check(glowCount == 1 and GlowOf(b) == glow, "reattached frame reacquires the pooled glow frame")
    local writesAfterReattach = #b.alphaWrites
    b:SetAlpha(1)
    check(near(b._alpha, 0.4), "reattached frame still applies the health fade")
    FireHealth(env, "party1")
    check(#b.alphaWrites > writesAfterReattach, "reattached frame resumes health updates")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Reattach")
end

---------------------------------------------------------------------------
-- Test 17: self cast glows party/raid self slots bound to alias unit tokens
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", nil)
    local raidHeader = env.CreateFrame("Frame", "ERFFlatHeader", nil)
    local player = env.CreateFrame("Button", "EllesmereUIUnitFrames_Player", nil)
    player._attrs.unit = "player"
    local partySelf = env.testAddHeaderButton(partyHeader, "raid5")
    local raidSelf = env.testAddHeaderButton(raidHeader, "raid6")
    env.testAliases.raid5 = "player"
    env.testAliases.raid6 = "player"
    env.testUnitSet("player", 100, 100)
    env.testUnitSet("raid5", 100, 100)
    env.testUnitSet("raid6", 100, 100)
    env.testNames.player = "Me"

    local ns = LoadAddon(env)
    Login(env)
    check(GlowOf(player) == nil and GlowOf(partySelf) == nil and GlowOf(raidSelf) == nil,
        "no self-cast glows are created before a cast")

    -- Readable self target name: every frame for the player glows, including
    -- frames whose unit attribute is a raid token alias.
    env.testSpellTargetName = "Me"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Self-Alias")
    local playerGlow = GlowOf(player)
    local partyGlow = GlowOf(partySelf)
    local raidGlow = GlowOf(raidSelf)
    check(playerGlow and playerGlow._shown == true, "self cast glows the dedicated player frame")
    check(partyGlow and partyGlow._shown == true, "self cast glows the alias-bound party frame")
    check(raidGlow and raidGlow._shown == true, "self cast glows the alias-bound raid frame")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Self-Alias")
    check(playerGlow._shown == false and partyGlow._shown == false and raidGlow._shown == false
        and GlowOf(player) == nil and GlowOf(partySelf) == nil and GlowOf(raidSelf) == nil,
        "cast stop hides and releases all self glows")

    -- Secret target name falls back to mouseover; alias frames still match.
    env.testSpellTargetName = env.UnitHealthPercent("player", false, { Evaluate = function() return 0 end })
    env.testAliases.mouseover = "player"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Self-Mouse")
    check(GlowOf(player) ~= nil and GlowOf(partySelf) ~= nil and GlowOf(raidSelf) ~= nil,
        "mouseover fallback glows every frame aliasing the player")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Self-Mouse")
    env.testUnits.mouseover = nil
    env.testAliases.mouseover = nil
    env.testSpellTargetName = nil

    -- Health events arrive for "player" but the self slot stores "raid5".
    partySelf:SetAlpha(1)
    check(near(partySelf._alpha, 0.4), "alias-bound self frame dims at full health")
    env.testHealth.raid5 = 50
    FireHealth(env, "player")
    check(near(partySelf._alpha, 1), "player health event refreshes the alias-bound self frame")
end

---------------------------------------------------------------------------
-- Test 18: pet frames - own pet, pet header, Beside Owner pets, range + fade
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local partyHider = env.CreateFrame("Frame", "TestPartyHider", nil)
    local partyHeader = env.CreateFrame("Frame", "ERFPartyHeader", partyHider)
    local partyButton = env.testAddHeaderButton(partyHeader, "party1")
    local petHeader = env.CreateFrame("Frame", "ERFPetHeader", nil)
    local p1 = env.testAddHeaderButton(petHeader, "partypet1")
    local p2 = env.testAddHeaderButton(petHeader, "partypet2")
    local selfPet = env.CreateFrame("Button", nil, partyHider)
    selfPet._attrs.unit = "pet"
    local ownerPet = env.CreateFrame("Button", nil, partyButton)
    ownerPet._attrs.unit = "partypet1"
    local ownPet = env.CreateFrame("Button", "EllesmereUIUnitFrames_Pet", nil)
    ownPet._attrs.unit = "pet"
    local petModel = env.testAddModel(p1)
    env.testUnitSet("player", 100, 100)
    env.testUnitSet("party1", 100, 100)
    env.testUnitSet("pet", 100, 100)
    env.testUnitSet("partypet1", 100, 100)
    env.testUnitSet("partypet2", 60, 100)

    local ns = LoadAddon(env)
    Login(env)
    check(GlowOf(p1) == nil and GlowOf(p2) == nil, "no glow frames are pre-created for pet header buttons")
    check(GlowOf(ownPet) == nil, "no glow frame is pre-created for EUI's own pet frame")
    check(GlowOf(selfPet) == nil, "no glow frame is pre-created for the self-pet button")
    check(GlowOf(ownerPet) == nil, "no glow frame is pre-created for a Beside Owner pet")

    p1:SetAlpha(1)
    p2:SetAlpha(1)
    selfPet:SetAlpha(1)
    ownerPet:SetAlpha(1)
    ownPet:SetAlpha(1)
    petModel:SetAlpha(1)
    check(near(p1._alpha, 0.4) and near(ownerPet._alpha, 0.4),
        "full-health party pet and its Beside Owner frame dim")
    check(near(selfPet._alpha, 0.4) and near(ownPet._alpha, 0.4),
        "full-health self-pet and own pet frame dim")
    check(near(p2._alpha, 1), "injured party pet stays at normal opacity")
    check(near(petModel._alpha, 0.4), "3D portrait under a pet frame dims with it")

    -- Strict boundary applies to pet health too.
    env.testHealth.partypet1 = 9999
    env.testMaxHealth.partypet1 = 10000
    FireHealth(env, "partypet1")
    check(near(p1._alpha, 1) and near(ownerPet._alpha, 1) and near(petModel._alpha, 1),
        "one missing HP keeps pet frames and their models at normal opacity")
    env.testHealth.partypet1 = 10000
    FireHealth(env, "partypet1")
    check(near(p1._alpha, 0.4) and near(ownerPet._alpha, 0.4) and near(petModel._alpha, 0.4),
        "healed pet frames dim again at exactly 100%")

    -- Ranged group pets compose the fade with EUI's secret range alpha.
    env.testRangeSecret.partypet2 = true
    env.testRange.partypet2 = true
    p2:SetAlphaFromBoolean(env.UnitInRange("partypet2"), 1, 0.4)
    check(near(p2._alpha, 1), "injured in-range pet keeps EUI range alpha")
    env.testHealth.partypet2 = 100
    FireHealth(env, "partypet2")
    check(near(p2._alpha, 0.4), "full-health in-range pet dims")
    env.testRange.partypet2 = false
    p2:SetAlphaFromBoolean(env.UnitInRange("partypet2"), 1, 0.4)
    check(near(p2._alpha, 0.16), "full-health out-of-range pet combines both fades")
    env.testHealth.partypet2 = 50
    FireHealth(env, "partypet2")
    check(near(p2._alpha, 0.4), "injured out-of-range pet keeps only EUI's range fade")

    -- Late-created pets are attached by the periodic scan.
    local lateOwnerPet = env.CreateFrame("Button", nil, partyButton)
    lateOwnerPet._attrs.unit = "partypet3"
    local lateHeaderPet = env.testAddHeaderButton(petHeader, "partypet3")
    env.testUnitSet("partypet3", 100, 100)
    env.testTicker()
    lateOwnerPet:SetAlpha(1)
    lateHeaderPet:SetAlpha(1)
    check(near(lateOwnerPet._alpha, 0.4) and near(lateHeaderPet._alpha, 0.4),
        "late-created Beside Owner and header pet frames are discovered")

    -- Discarded pet buttons are pruned and stop receiving health updates.
    petHeader[3] = nil
    for i = 1, #petHeader._children do
        if petHeader._children[i] == lateHeaderPet then
            table.remove(petHeader._children, i)
            break
        end
    end
    for i = 1, #partyButton._children do
        if partyButton._children[i] == lateOwnerPet then
            table.remove(partyButton._children, i)
            break
        end
    end
    env.testTicker()
    local headerWrites = #lateHeaderPet.alphaWrites
    local ownerWrites = #lateOwnerPet.alphaWrites
    env.testHealth.partypet3 = 50
    FireHealth(env, "partypet3")
    check(#lateHeaderPet.alphaWrites == headerWrites and #lateOwnerPet.alphaWrites == ownerWrites,
        "discarded pet buttons are pruned and no longer driven by health events")

    -- Pet Frames toggle restores EUI alpha for every pet path.
    env.testRange.partypet2 = true
    ns.db.pet = false
    ns.Refresh()
    check(near(ownPet._alpha, 1) and near(selfPet._alpha, 1) and near(petModel._alpha, 1),
        "disabling Pet Frames restores EUI alpha on plain pet frames and models")
    p2:SetAlphaFromBoolean(env.UnitInRange("partypet2"), 1, 0.4)
    check(near(p2._alpha, 1), "disabling Pet Frames restores ranged pet base alpha")
    env.testHealth.partypet2 = 100
    FireHealth(env, "partypet2")
    check(near(p2._alpha, 1), "health events do not fade a pet frame when Pet Frames is off")

    ns.db.pet = true
    ns.Refresh()
    check(near(p2._alpha, 0.4) and near(ownPet._alpha, 0.4),
        "re-enabling Pet Frames reapplies the fade")
end

---------------------------------------------------------------------------
-- Test 19: cast glow on pets, including duplicate pet names
---------------------------------------------------------------------------
do
    local env = NewEnv()
    local petHeader = env.CreateFrame("Frame", "ERFPetHeader", nil)
    local p1 = env.testAddHeaderButton(petHeader, "partypet1")
    local p2 = env.testAddHeaderButton(petHeader, "partypet2")
    local ownPet = env.CreateFrame("Button", "EllesmereUIUnitFrames_Pet", nil)
    ownPet._attrs.unit = "pet"
    env.testUnitSet("partypet1", 100, 100)
    env.testUnitSet("partypet2", 100, 100)
    env.testUnitSet("pet", 100, 100)
    env.testNames.partypet1 = "Imp"
    env.testNames.partypet2 = "Imp"
    env.testNames.pet = "Wolf"

    local ns = LoadAddon(env)
    Login(env)
    check(GlowOf(p1) == nil and GlowOf(p2) == nil and GlowOf(ownPet) == nil,
        "no pet-frame glows exist before a cast")
    ownPet:SetAlpha(1)
    check(near(ownPet._alpha, 0.4), "full-health own pet frame dims before cast tests")

    -- Two pets share the name "Imp"; without a matching mouseover/target,
    -- neither is lit.
    env.testSpellTargetName = "Imp"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-1")
    check(GlowOf(p1) == nil and GlowOf(p2) == nil and GlowOf(ownPet) == nil,
        "ambiguous duplicate pet name does not light every namesake")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-1")

    -- mouseover disambiguates the duplicate pet name.
    env.testAliases.mouseover = "partypet2"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-2")
    check(GlowOf(p2) ~= nil and GlowOf(p1) == nil and GlowOf(ownPet) == nil,
        "mouseover selects the intended pet when names are duplicated")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-2")

    -- target disambiguates when there is no mouseover.
    env.testUnits.mouseover = nil
    env.testAliases.mouseover = nil
    env.testAliases.target = "partypet1"
    env.testUnits.target = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-3")
    check(GlowOf(p1) ~= nil and GlowOf(p2) == nil and GlowOf(ownPet) == nil,
        "target selects the intended pet when names are duplicated")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-3")

    -- A unique pet name resolves without mouseover/target.
    env.testSpellTargetName = "Wolf"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-4")
    check(GlowOf(ownPet) ~= nil and GlowOf(p1) == nil and GlowOf(p2) == nil,
        "unique pet name glows the own pet frame")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-4")
    env.testUnits.target = nil
    env.testAliases.target = nil

    -- Secret pet target name falls back to mouseover.
    env.testSpellTargetName = env.UnitHealthPercent("partypet1", false, { Evaluate = function() return 0 end })
    env.testAliases.mouseover = "partypet2"
    env.testUnits.mouseover = true
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-5")
    check(GlowOf(p2) ~= nil and GlowOf(p1) == nil and GlowOf(ownPet) == nil,
        "secret target name falls back to the mouseover pet")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-5")

    -- A readable non-pet target does not guess from a hovered pet.
    env.testSpellTargetName = "Boss"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-6")
    check(GlowOf(p1) == nil and GlowOf(p2) == nil and GlowOf(ownPet) == nil,
        "non-pet target does not glow a hovered pet frame")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-6")
    env.testUnits.mouseover = nil
    env.testAliases.mouseover = nil

    -- Casts made by the pet itself are ignored.
    env.testSpellTargetName = "Wolf"
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "partypet1", "Cast-Pet-7")
    check(GlowOf(ownPet) == nil and GlowOf(p1) == nil and GlowOf(p2) == nil,
        "casts by a pet do not trigger pet-frame glow")

    -- Pet Frames toggle also controls the pet cast glow and restores alpha.
    ns.db.pet = false
    ns.Refresh()
    check(near(ownPet._alpha, 1), "disabling Pet Frames restores own pet frame alpha")
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-8")
    check(GlowOf(ownPet) == nil and GlowOf(p1) == nil and GlowOf(p2) == nil,
        "disabling Pet Frames suppresses pet-frame cast glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-8")

    ns.db.pet = true
    ns.Refresh()
    env.testEventFrame:Fire("UNIT_SPELLCAST_START", "player", "Cast-Pet-9")
    check(GlowOf(ownPet) ~= nil, "re-enabling Pet Frames restores pet-frame cast glow")
    env.testEventFrame:Fire("UNIT_SPELLCAST_STOP", "player", "Cast-Pet-9")
end

if failed > 0 then
    io.stderr:write(("%d passed, %d failed\n"):format(passed, failed))
    os.exit(1)
end
print(("%d checks passed"):format(passed))

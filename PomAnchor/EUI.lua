-- PoM Anchor - EllesmereUI page builders

local _, pack = ...
local ns = _G.PomAnchor

local function ensureDB()
    if not ns.db then ns.InitDB() end
end

local function raidDB()
    ensureDB()
    return ns.db.raid
end

local function priestDB()
    ensureDB()
    return ns.db.priest
end

local function applyOption(moduleID)
    ensureDB()
    if ns.InCombat() then
        ns.Print("Saved. This change applies when combat ends.")
    end
    ns:Apply(moduleID or "raid")
    ns:Apply("priest")
end

local function Toggle(W, parent, y, text, get, set, tooltip)
    local _, h = W:Toggle(parent, text, y, get, set, tooltip)
    return y - h
end

local function Slider(W, parent, y, text, minVal, maxVal, step, get, set, tooltip)
    local _, h = W:Slider(parent, text, y, minVal, maxVal, step, get, set, tooltip)
    return y - h
end

local function Button(W, parent, y, text, buttonText, onClick, tooltip)
    local _, h = W:DualRow(parent, y, {
        type = "labeledButton",
        text = text,
        buttonText = buttonText,
        tooltip = tooltip,
        onClick = onClick,
    }, EllesmereUI.BlankRowCfg())
    return y - h
end

local function BuildRaidPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "RAID BADGES", y)
    y = y - h

    y = Toggle(W, parent, y, "Enable Raid Badges",
        function() return ns:FeatureOn("raid") end,
        function(v)
            ensureDB()
            ns:SetFeature("raid", v, true)
            ns:Apply("priest")
        end,
        "Shows Prayer of Mending badges on party and raid frames, with the PoM Board fallback.")

    y = Toggle(W, parent, y, "Show other priests' PoM badges",
        function() return raidDB().showOthers ~= false end,
        function(v) raidDB().showOthers = v; applyOption("raid") end,
        "Teal badges for other priests' Prayer of Mending on the holder's frame.")

    y = Toggle(W, parent, y, "Track player pets",
        function() return raidDB().trackPets ~= false end,
        function(v) raidDB().trackPets = v; applyOption("raid"); applyOption("priest") end,
        "Track party and raid pets as badge targets; falls back to the Board when no pet frame is visible.")

    if ns.PlayerIsPriest() then
        y = Toggle(W, parent, y, "Show my own PoM in gold",
            function() return raidDB().showOwn ~= false end,
            function(v) raidDB().showOwn = v; applyOption("raid") end,
            "Shows your own Prayer of Mending marker on the holder's frame.")

        y = Toggle(W, parent, y, "Gold outline around my PoM holder's frame",
            function() return raidDB().outlineOwn ~= false end,
            function(v) raidDB().outlineOwn = v; applyOption("raid") end,
            "Click-through gold border and glow around the frame holding your Prayer of Mending.")

        y = Toggle(W, parent, y, "Sparkle on gold outline",
            function() return raidDB().outlineSparkle ~= false end,
            function(v) raidDB().outlineSparkle = v; applyOption("raid") end,
            "Orbiting sparkles on the gold outline around your PoM holder.")
    end

    local _, dh = W:DualRow(parent, y, {
        type = "dropdown",
        text = "PoM Board",
        values = { auto = "Automatic fallback", always = "Always show", off = "Off" },
        order = { "auto", "always", "off" },
        tooltip = "Fallback grid for units that have no usable raid frame.",
        getValue = function() return raidDB().boardMode or "auto" end,
        setValue = function(v) raidDB().boardMode = v; applyOption("raid") end,
    }, EllesmereUI.BlankRowCfg())
    y = y - dh

    y = Slider(W, parent, y, "Badge scale", 0.5, 2.0, 0.05,
        function() return raidDB().badgeScale or 1 end,
        function(v) raidDB().badgeScale = v; applyOption("raid") end,
        "Size of the Prayer of Mending badges on frames.")

    y = Slider(W, parent, y, "Board scale", 0.5, 2.0, 0.05,
        function() ensureDB(); return ns.db.boardScale or 1 end,
        function(v) ensureDB(); ns.db.boardScale = v; applyOption("raid") end,
        "Size of the fallback PoM Board.")

    return y
end

local function BuildPriestPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "PRIEST", y)
    y = y - h

    if not ns.PlayerIsPriest() then
        local _, lh = W:DualRow(parent, y, {
            type = "label",
            text = "Priest-only module (dormant for this character)",
        }, EllesmereUI.BlankRowCfg())
        return y - lh
    end

    y = Toggle(W, parent, y, "Enable Priest module",
        function() return ns:FeatureOn("priest") end,
        function(v)
            ensureDB()
            ns:SetFeature("priest", v, true)
            ns:Apply("priest")
        end,
        "Personal PoM Mirror for priests. Dormant for other classes.")

    y = Toggle(W, parent, y, "Show the personal PoM Mirror",
        function() return priestDB().mirror ~= false end,
        function(v) priestDB().mirror = v; applyOption("priest") end,
        "Fixed display showing whoever currently holds your Prayer of Mending.")

    y = Toggle(W, parent, y, "Show 'No PoM out' placeholder on the Mirror",
        function() return priestDB().placeholder == true end,
        function(v) priestDB().placeholder = v; applyOption("priest") end,
        "Shows a placeholder on the Mirror while your Prayer of Mending is not active.")

    y = Slider(W, parent, y, "Mirror scale", 0.5, 2.0, 0.05,
        function() return priestDB().mirrorScale or 1 end,
        function(v) priestDB().mirrorScale = v; applyOption("priest") end,
        "Scale of the personal PoM Mirror. It can also be resized while the layout is unlocked.")

    return y
end

local function BuildLayoutPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "LAYOUT", y)
    y = y - h

    y = Toggle(W, parent, y, "Unlock layout",
        function() return ns:IsUnlocked() end,
        function(v)
            if ns.InCombat() then
                ns.Print("The layout cannot be changed in combat.")
                return
            end
            ns:SetUnlocked(v)
        end,
        "While unlocked, drag the Mirror or PoM Board by its header and resize it from the bottom-right corner.")

    y = Button(W, parent, y, "Positions", "Reset",
        function()
            if ns.UI and ns.UI.ResetPositions then ns.UI.ResetPositions() end
        end,
        "Reset Mirror and PoM Board positions and sizes to their defaults.")

    _, h = W:SectionHeader(parent, "DIAGNOSTICS", y)
    y = y - h

    y = Button(W, parent, y, "Frame anchors", "Rescan",
        function()
            ensureDB()
            ns:Apply()
            ns.Print("Rescanned frames.")
        end,
        "Re-run party/raid frame discovery and rebuild badges.")

    y = Button(W, parent, y, "Status", "Print to chat",
        function()
            if ns.UI and ns.UI.Status then ns.UI.Status() end
        end,
        "Print module state, discovered anchors and last errors to chat.")

    return y
end

function ns.BuildPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset or 0
    if pageName == "Raid Badges" then
        y = BuildRaidPage(W, parent, y)
    elseif pageName == "Priest" then
        y = BuildPriestPage(W, parent, y)
    else
        y = BuildLayoutPage(W, parent, y)
    end
    return math.abs(y)
end

function ns.ResetSettings()
    ensureDB()
    local defaults = ns.Defaults()
    ns.db.modules = defaults.modules
    ns.db.raid = defaults.raid
    ns.db.priest = defaults.priest
    ns.db.boardPoint = defaults.boardPoint
    ns.db.boardScale = defaults.boardScale
    ns.db.unlocked = false
    ns:SetUnlocked(false)
    ns:Apply("raid")
    ns:Apply("priest")
end

function ns.OpenPackPage(pageName)
    if pack and pack.OpenEUI then
        return pack.OpenEUI("PoMAnchor", pageName)
    end
    return false
end

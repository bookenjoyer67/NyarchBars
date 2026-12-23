-- Mana Regen FCT - EllesmereUI page builders

local _, pack = ...
local ns = pack.ManaRegenFCT
if not ns then ns = {}; pack.ManaRegenFCT = ns end

local function D()
    if not ns.db then ns.InitDB() end
    return ns.db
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

local function BuildGeneralPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "MANA REGEN FCT", y)
    y = y - h

    y = Toggle(W, parent, y, "Enable Mana Regen FCT",
        function() return D().enabled == true end,
        function(v)
            D().enabled = v
            if ns.ApplyNative then ns.ApplyNative() end
            if ns.ResetState then ns.ResetState(false) end
        end,
        "Shows floating text for mana regeneration and mana gains.")

    y = Toggle(W, parent, y, "Custom mana gain text",
        function() return D().custom == true end,
        function(v) D().custom = v end,
        "Draw the addon's own FCT text beside the Ellesmere raid/party frames.")

    y = Toggle(W, parent, y, "Predict 5-second-rule gains",
        function() return D().predict == true end,
        function(v)
            D().predict = v
            if not v and ns.ResetState then ns.ResetState(false) end
        end,
        "Uses spirit and 5-second-rule prediction for passive mana ticks.")

    y = Toggle(W, parent, y, "Show mana name in gain text",
        function() return D().showToken == true end,
        function(v) D().showToken = v end,
        "Appends the resource name, for example '+123 Mana'.")

    y = Toggle(W, parent, y, "Show spell icons",
        function() return D().icons == true end,
        function(v) D().icons = v end,
        "Shows the spell or source icon beside mana gain text.")

    y = Toggle(W, parent, y, "Show 5-second-rule glow",
        function() return D().icons5sr == true end,
        function(v) D().icons5sr = v end,
        "Highlights gains that were affected by the five-second rule.")

    _, h = W:SectionHeader(parent, "CLIENT FCT", y)
    y = y - h

    y = Toggle(W, parent, y, "Also show Blizzard power gains (native)",
        function() return D().native == true end,
        function(v)
            D().native = v
            if ns.ApplyNative then ns.ApplyNative() end
            if v then
                ns.Print("native on: Blizzard power gains will also show at screen center")
            end
        end,
        "Legacy option: lets the client's own power-gain combat text show too. Off by default to avoid duplicates.")

    y = Toggle(W, parent, y, "Debug logging",
        function() return D().debug == true end,
        function(v) D().debug = v end,
        "Prints mana gain source and anchor details to chat.")

    return y
end

local function BuildDisplayPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "TEXT", y)
    y = y - h

    y = Slider(W, parent, y, "Font size", 10, 48, 1,
        function() return D().look.size end,
        function(v) D().look.size = math.max(10, math.min(48, math.floor(v + 0.5))) end,
        "Font size of the mana gain text in pixels.")

    y = Toggle(W, parent, y, "Text outline",
        function() return D().look.outline ~= false end,
        function(v) D().look.outline = v end,
        "Draws an outline around mana gain text for readability.")

    y = Slider(W, parent, y, "Fade duration (seconds)", 0.5, 5.0, 0.1,
        function() return D().look.duration end,
        function(v) D().look.duration = math.max(0.5, math.min(5.0, math.floor(v * 10 + 0.5) / 10)) end,
        "How long each mana gain message stays on screen.")

    return y
end

local function BuildLayoutPage(W, parent, y)
    local _, h = W:SectionHeader(parent, "ANCHOR", y)
    y = y - h

    local _, dh = W:DualRow(parent, y, {
        type = "dropdown",
        text = "Side of Ellesmere raid/party frames",
        values = { left = "Left", right = "Right" },
        order = { "left", "right" },
        tooltip = "Which side of the active EllesmereUI raid or party frame the text appears on.",
        getValue = function() return D().layout.side or "left" end,
        setValue = function(v) D().layout.side = v end,
    }, EllesmereUI.BlankRowCfg())
    y = y - dh

    y = Slider(W, parent, y, "Gap from frames", 0, 200, 1,
        function() return D().layout.gap end,
        function(v) D().layout.gap = math.max(0, math.floor(v + 0.5)) end,
        "Horizontal distance in pixels between the frame and the text.")

    y = Slider(W, parent, y, "Vertical offset", -300, 300, 1,
        function() return D().layout.y end,
        function(v) D().layout.y = math.floor(v + 0.5) end,
        "Vertical offset from the frame position.")

    y = Slider(W, parent, y, "Rise distance", 10, 300, 5,
        function() return D().layout.rise end,
        function(v) D().layout.rise = math.max(10, math.floor(v + 0.5)) end,
        "How far mana gain text floats upward over its lifetime.")

    y = Button(W, parent, y, "Test message", "Show",
        function()
            if ns.Show then
                ns.Show(123, nil, true, ns.icons and ns.icons.spirit, true)
            end
        end,
        "Shows a sample mana gain message.")

    y = Button(W, parent, y, "Current anchor", "Describe",
        function()
            if ns.DescribeAnchor then ns.Print(ns.DescribeAnchor()) end
        end,
        "Prints the resolved text anchor to chat.")

    _, h = W:SectionHeader(parent, "RESET", y)
    y = y - h

    y = Button(W, parent, y, "Anchor layout", "Reset",
        function()
            local layout = D().layout
            layout.side = "left"
            layout.gap = 20
            layout.y = 0
            layout.rise = 140
            layout.fallbackPoint = "CENTER"
            layout.fallbackRelativePoint = "CENTER"
            layout.fallbackX = -520
            layout.fallbackY = 30
            ns.Print("layout reset")
        end,
        "Restore the text anchor to its default left-side placement.")

    return y
end

function ns.BuildPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset or 0
    if pageName == "Display" then
        y = BuildDisplayPage(W, parent, y)
    elseif pageName == "Layout" then
        y = BuildLayoutPage(W, parent, y)
    else
        y = BuildGeneralPage(W, parent, y)
    end
    return math.abs(y)
end

function ns.ResetSettings()
    _G.ManaRegenFCTDB = nil
    ns.InitDB()
    if ns.ApplyNative then ns.ApplyNative() end
    if ns.ResetState then ns.ResetState(true) end
end

-- Full Health Fade - EllesmereUI settings page data and slash command

local _, pack = ...
local ns = pack.FullHealthFade
if not ns then ns = {}; pack.FullHealthFade = ns end

local PLUGIN_ID = "NyarchBars"
local MODULE_KEY = "FullHealthFade"

local function BuildPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local db = ns.db
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "FULL HEALTH FADE", y)
    y = y - h

    _, h = W:Toggle(parent, "Enable Full-Health Fade", y,
        function() return db.enabled == true end,
        function(v)
            db.enabled = v
            ns.Refresh()
        end,
        "Dims party, raid and pet frames at exactly 100% health; any missing health stays at normal opacity."); y = y - h

    _, h = W:Slider(parent, "Full-Health Opacity", y, 5, 100, 1,
        function() return db.opacity end,
        function(v)
            db.opacity = math.max(5, math.min(100, math.floor(v + 0.5)))
            ns.Refresh()
        end,
        "Opacity of a party, raid or pet frame while its health is at exactly 100%."); y = y - h

    _, h = W:Toggle(parent, "Party Frames", y,
        function() return db.party == true end,
        function(v)
            db.party = v
            ns.Refresh()
        end,
        "Apply the full-health fade and cast glow to EllesmereUI party frames."); y = y - h

    _, h = W:Toggle(parent, "Raid Frames", y,
        function() return db.raid == true end,
        function(v)
            db.raid = v
            ns.Refresh()
        end,
        "Apply the full-health fade and cast glow to EllesmereUI raid frames."); y = y - h

    _, h = W:Toggle(parent, "Pet Frames", y,
        function() return db.pet == true end,
        function(v)
            db.pet = v
            ns.Refresh()
        end,
        "Apply the full-health fade and cast glow to EllesmereUI pet frames, including your own pet and party/raid pets."); y = y - h

    _, h = W:SectionHeader(parent, "CAST GLOW", y)
    y = y - h

    _, h = W:Toggle(parent, "Enable Cast Glow", y,
        function() return db.castGlowEnabled == true end,
        function(v)
            db.castGlowEnabled = v
            ns.Refresh()
        end,
        "Pulses EllesmereUI's Lightspark border around the frame you are casting a spell on."); y = y - h

    _, h = W:Toggle(parent, "Player Frame (Testing)", y,
        function() return db.playerTest ~= false end,
        function(v)
            db.playerTest = v
            ns.Refresh()
        end,
        "Also shows the cast glow on EllesmereUI's player frame so you can test self-casts. The full-health fade still applies only to party, raid and pet frames."); y = y - h

    _, h = W:Slider(parent, "Pulse Speed", y, 50, 200, 5,
        function() return db.glowSpeed end,
        function(v)
            db.glowSpeed = math.max(50, math.min(200, math.floor(v + 0.5)))
            ns.Refresh()
        end,
        "Pulse speed of the cast glow (100% is the default speed)."); y = y - h

    _, h = W:DualRow(parent, y, {
        type = "colorpicker",
        text = "Glow Color",
        hasAlpha = false,
        tooltip = "Color of the pulsing Lightspark cast border.",
        getValue = function() return db.glowR, db.glowG, db.glowB end,
        setValue = function(r, g, b)
            db.glowR = r
            db.glowG = g
            db.glowB = b
            ns.Refresh()
        end,
    }, {
        type = "slider",
        text = "Border Size",
        min = 1,
        max = 8,
        step = 1,
        tooltip = "Lightspark border size: 1-2 small, 3-4 normal, 5-6 large, 7-8 extra large.",
        getValue = function() return db.glowSize end,
        setValue = function(v)
            db.glowSize = math.max(1, math.min(8, math.floor(v + 0.5)))
            ns.Refresh()
        end,
    })
    y = y - h

    return math.abs(y)
end

ns.BuildPage = BuildPage

function ns.ResetDefaults()
    local db = ns.db
    if not db then return end
    db.enabled = true
    db.opacity = 40
    db.party = true
    db.raid = true
    db.pet = true
    db.castGlowEnabled = true
    db.glowR = 1
    db.glowG = 0.82
    db.glowB = 0.25
    db.glowSpeed = 100
    db.glowSize = 3
    db.playerTest = true
    ns.Refresh()
end

local function PrintStatus()
    local db = ns.db
    local state = db.enabled and "on" or "off"
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(("|cff40c8ffFull Health Fade|r: %s, %d%% at full health (party %s, raid %s, pets %s).")
            :format(state, db.opacity, db.party and "on" or "off", db.raid and "on" or "off", db.pet and "on" or "off"))
    end
end

SLASH_FULLHEALTHFADE1 = "/fhf"
SLASH_FULLHEALTHFADE2 = "/fullhealthfade"
SlashCmdList.FULLHEALTHFADE = function(msg)
    local db = ns.db
    local command = strlower(strtrim(msg or ""))

    if command == "on" then
        db.enabled = true
        ns.Refresh()
        PrintStatus()
        return
    elseif command == "off" then
        db.enabled = false
        ns.Refresh()
        PrintStatus()
        return
    end

    local opacity = tonumber(command)
    if opacity then
        db.opacity = math.max(5, math.min(100, math.floor(opacity + 0.5)))
        ns.Refresh()
        PrintStatus()
        return
    end

    if command == "preview" then
        if ns.PreviewCastGlow(4) then
            if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
                DEFAULT_CHAT_FRAME:AddMessage("|cff40c8ffFull Health Fade|r: previewing the cast effect on your player frame for 4 seconds.")
            end
        else
            PrintStatus()
        end
        return
    end

    if EllesmereUI and EllesmereUI.OpenPlugin and EllesmereUI.OpenPlugin(PLUGIN_ID, MODULE_KEY) then
        return
    end
    PrintStatus()
end

-- NyarchBars - EllesmereUI plugin registration and pack-level slash command

local _, pack = ...
pack.VERSION = "1.0.2"

local PLUGIN_ID = "NyarchBars"
local registered = false

local function ModuleSpecs()
    local pom = pack.PomAnchor
    local fhf = pack.FullHealthFade
    local mrfct = pack.ManaRegenFCT

    return {
        {
            key = "PoMAnchor",
            title = "PoM Anchor",
            description = "Prayer of Mending badges on party/raid frames, the PoM Board fallback and the personal Priest PoM Mirror.",
            pages = { "Raid Badges", "Priest", "Layout & Diagnostics" },
            buildPage = function(pageName, parent, yOffset)
                return pom.BuildPage(pageName, parent, yOffset)
            end,
            onReset = function()
                if pom.ResetSettings then pom.ResetSettings() end
            end,
        },
        {
            key = "FullHealthFade",
            title = "Full Health Fade",
            description = "Dims party, raid and pet frames at exactly 100% health and pulses a border around the frame you cast a spell on.",
            pages = { "General" },
            buildPage = function(pageName, parent, yOffset)
                return fhf.BuildPage(pageName, parent, yOffset)
            end,
            onReset = function()
                if fhf.ResetDefaults then fhf.ResetDefaults() end
            end,
        },
        {
            key = "ManaRegenFCT",
            title = "Mana Regen FCT",
            description = "Floating combat text for mana regeneration and mana gains beside the Ellesmere raid/party frames.",
            pages = { "General", "Display", "Layout" },
            buildPage = function(pageName, parent, yOffset)
                return mrfct.BuildPage(pageName, parent, yOffset)
            end,
            onReset = function()
                if mrfct.ResetSettings then mrfct.ResetSettings() end
            end,
        },
    }
end

local function Register()
    if registered then return true end
    local EUI = _G.EllesmereUI
    if not (EUI and EUI.RegisterPlugin) then return false end
    local ok = EUI.RegisterPlugin(PLUGIN_ID, {
        label = "NyarchBars",
        modules = ModuleSpecs(),
    })
    if ok then registered = true; pack.euiRegistered = true end
    return ok
end

pack.RegisterEUI = Register

local function OpenEUI(moduleKey, pageName)
    local EUI = _G.EllesmereUI
    if not (EUI and EUI.OpenPlugin) then return false end
    if not registered then Register() end
    local ok, result = pcall(EUI.OpenPlugin, PLUGIN_ID, moduleKey, pageName)
    return ok and result and true or false
end

pack.OpenEUI = OpenEUI

function pack.RefreshModulePage(moduleKey)
    local EUI = _G.EllesmereUI
    if not (EUI and EUI.GetPluginModuleKey and EUI.GetActiveModule and EUI.RefreshPage) then return end
    local key = EUI.GetPluginModuleKey(PLUGIN_ID, moduleKey)
    if key and EUI:GetActiveModule() == key then
        EUI:RefreshPage(true)
    end
end

Register()

-- OptionalDeps normally puts EllesmereUI first. If it loads later anyway, register once available.
local loadFrame = CreateFrame("Frame")
if not registered then
    loadFrame:RegisterEvent("ADDON_LOADED")
    loadFrame:SetScript("OnEvent", function(self)
        if Register() then
            self:UnregisterAllEvents()
        end
    end)
end

local function PrintStatus()
    local ok = registered and true or false
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(
            ("|cff40c8ffNyarchBars %s|r: EllesmereUI plugin %s (PoM Anchor, Full Health Fade, Mana Regen FCT).")
            :format(tostring(pack.VERSION or "?"), ok and "registered" or "not available"))
    end
end

SLASH_NYARCHBARS1 = "/nyarchbars"
SLASH_NYARCHBARS2 = "/nb"
SlashCmdList.NYARCHBARS = function(msg)
    local command = (msg or ""):lower():match("^%s*(%S*)") or ""
    if command == "" then
        if OpenEUI() then return end
        PrintStatus()
        return
    elseif command == "pom" then
        if OpenEUI("PoMAnchor") then return end
    elseif command == "fhf" or command == "fade" then
        if OpenEUI("FullHealthFade") then return end
    elseif command == "mrfct" or command == "mana" then
        if OpenEUI("ManaRegenFCT") then return end
    elseif command == "status" then
        PrintStatus()
        return
    else
        if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
            DEFAULT_CHAT_FRAME:AddMessage("|cff40c8ffNyarchBars|r: /nyarchbars [pom|fhf|mrfct|status]")
        end
        return
    end
    PrintStatus()
end

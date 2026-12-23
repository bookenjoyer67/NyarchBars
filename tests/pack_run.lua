-- NyarchBars pack-level smoke tests: single EUI plugin, namespaces, pages, slash routing.
local root = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."
local T = dofile(root .. "/tests/pom_mock_wow.lua")

local pass, fail = 0, 0
local function check(cond, msg)
    if cond then pass = pass + 1 else fail = fail + 1; print("  FAIL: " .. msg) end
end
local function section(msg) print("== " .. msg) end

strtrim = function(s) return (s:match("^%s*(.-)%s*$")) end
strlower = string.lower

local registered = {}
local widgets
local function NewWidgets()
    widgets = { rows = {} }
    return {
        rows = widgets.rows,
        SectionHeader = function(_, parent, text, y)
            widgets.rows[#widgets.rows + 1] = { kind = "header", text = text }
            return {}, 28
        end,
        Toggle = function(_, parent, text, y, get, set, tip)
            widgets.rows[#widgets.rows + 1] = { kind = "toggle", text = text, get = get, set = set, tooltip = tip }
            return {}, 30
        end,
        Slider = function(_, parent, text, y, mn, mx, step, get, set, tip)
            widgets.rows[#widgets.rows + 1] = { kind = "slider", text = text, get = get, set = set, min = mn, max = mx, step = step, tooltip = tip }
            return {}, 50
        end,
        DualRow = function(_, parent, y, left, right)
            widgets.rows[#widgets.rows + 1] = { kind = "dual", left = left, right = right }
            return {}, 50
        end,
    }
end

EllesmereUI = {
    searchPrebuild = false,
    IsSearchPrebuild = function() return EllesmereUI.searchPrebuild end,
    BlankRowCfg = function() return { type = "label", text = "" } end,
    RegisterPlugin = function(id, spec)
        registered.count = (registered.count or 0) + 1
        registered.id = id
        registered.spec = spec
        return true
    end,
    OpenPlugin = function(id, moduleKey, pageName)
        registered.openedId = id
        registered.openedModule = moduleKey
        registered.openedPage = pageName
        return true
    end,
    Widgets = NewWidgets(),
}

local toc = {}
for line in io.lines(root .. "/NyarchBars.toc") do
    if line ~= "" and not line:match("^#") then toc[#toc + 1] = line end
end

local pack = {}
for _, rel in ipairs(toc) do
    local chunk = assert(loadfile(root .. "/" .. rel))
    chunk("NyarchBars", pack)
end
T.fire("ADDON_LOADED", "NyarchBars")

section("Single EllesmereUI registration")
check(registered.count == 1, "RegisterPlugin called exactly once")
check(registered.id == "NyarchBars", "plugin id is NyarchBars")
check(registered.spec and registered.spec.label == "NyarchBars", "section label is NyarchBars")
local byKey = {}
for _, m in ipairs(registered.spec and registered.spec.modules or {}) do byKey[m.key] = m end
check(byKey.PoMAnchor ~= nil, "PoM Anchor module registered")
check(byKey.FullHealthFade ~= nil, "Full Health Fade module registered")
check(byKey.ManaRegenFCT ~= nil, "Mana Regen FCT module registered")
check(byKey.PoMAnchor.pages[1] == "Raid Badges" and #byKey.PoMAnchor.pages == 3, "PoM Anchor has 3 pages")
check(byKey.FullHealthFade.pages[1] == "General" and #byKey.FullHealthFade.pages == 1, "Full Health Fade has 1 page")
check(byKey.ManaRegenFCT.pages[1] == "General" and #byKey.ManaRegenFCT.pages == 3, "Mana Regen FCT has 3 pages")

section("Namespaces and saved settings")
check(type(pack.PomAnchor) == "table" and pack.PomAnchor == _G.PomAnchor, "PoM Anchor namespace exposed")
check(type(pack.FullHealthFade) == "table" and pack.FullHealthFade ~= pack.PomAnchor, "Full Health Fade namespace isolated")
check(type(pack.ManaRegenFCT) == "table" and pack.ManaRegenFCT ~= pack.PomAnchor, "Mana Regen FCT namespace isolated")
check(pack.PomAnchor.db ~= nil and pack.PomAnchor.db.modules ~= nil, "PomAnchorDB initialized")
check(pack.FullHealthFade.db ~= nil, "FullHealthFadeDB initialized")
check(pack.ManaRegenFCT.db ~= nil and pack.ManaRegenFCT.db.look ~= nil, "ManaRegenFCTDB initialized")

section("Page builders")
for _, m in ipairs(registered.spec.modules) do
    for _, page in ipairs(m.pages) do
        EllesmereUI.Widgets = NewWidgets()
        local ok, height = pcall(m.buildPage, page, {}, 0)
        check(ok, m.key .. " / " .. page .. " builds: " .. tostring(height))
        check(ok and type(height) == "number" and height > 0, m.key .. " / " .. page .. " returns positive height")
    end
end

section("Settings setters")
EllesmereUI.Widgets = NewWidgets()
byKey.PoMAnchor.buildPage("Raid Badges", {}, 0)
local pomToggles = {}
for _, row in ipairs(widgets.rows) do
    if row.kind == "toggle" then pomToggles[row.text] = row end
end
check(pomToggles["Show other priests' PoM badges"] ~= nil, "PoM other-badges toggle exists")
pomToggles["Show other priests' PoM badges"].set(false)
check(pack.PomAnchor.db.raid.showOthers == false, "PoM toggle writes setting")
pomToggles["Show other priests' PoM badges"].set(true)
check(pack.PomAnchor.db.raid.showOthers == true, "PoM toggle restores setting")

EllesmereUI.Widgets = NewWidgets()
byKey.ManaRegenFCT.buildPage("General", {}, 0)
local mrfctToggles = {}
for _, row in ipairs(widgets.rows) do
    if row.kind == "toggle" then mrfctToggles[row.text] = row end
end
check(mrfctToggles["Enable Mana Regen FCT"] ~= nil, "MRFCT enabled toggle exists")
mrfctToggles["Show spell icons"].set(false)
check(pack.ManaRegenFCT.db.icons == false, "MRFCT toggle writes setting")
mrfctToggles["Show spell icons"].set(true)
check(pack.ManaRegenFCT.db.icons == true, "MRFCT toggle restores setting")

section("Search prebuild")
EllesmereUI.searchPrebuild = true
for _, m in ipairs(registered.spec.modules) do
    for _, page in ipairs(m.pages) do
        EllesmereUI.Widgets = NewWidgets()
        local ok, height = pcall(m.buildPage, page, {}, 0)
        check(ok and type(height) == "number" and height > 0, m.key .. " / " .. page .. " builds during prebuild")
    end
end
EllesmereUI.searchPrebuild = false

section("Slash command routing")
SlashCmdList.NYARCHBARS("")
check(registered.openedId == "NyarchBars" and registered.openedModule == nil, "/nyarchbars opens the plugin section")
SlashCmdList.NYARCHBARS("pom")
check(registered.openedId == "NyarchBars" and registered.openedModule == "PoMAnchor", "/nyarchbars pom opens PoM Anchor")
SlashCmdList.NYARCHBARS("fhf")
check(registered.openedModule == "FullHealthFade", "/nyarchbars fhf opens Full Health Fade")
SlashCmdList.NYARCHBARS("mrfct")
check(registered.openedModule == "ManaRegenFCT", "/nyarchbars mrfct opens Mana Regen FCT")

registered.openedId, registered.openedModule = nil, nil
SlashCmdList.POMANCHOR("")
check(registered.openedId == "NyarchBars" and registered.openedModule == "PoMAnchor", "/pom opens the PoM Anchor EUI page")
SlashCmdList.FULLHEALTHFADE("")
check(registered.openedId == "NyarchBars" and registered.openedModule == "FullHealthFade", "/fhf opens the Full Health Fade EUI page")
SlashCmdList.MANAREGENFCT("")
check(registered.openedId == "NyarchBars" and registered.openedModule == "ManaRegenFCT", "/mrfct opens the Mana Regen FCT EUI page")

print(("RESULT pack: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end

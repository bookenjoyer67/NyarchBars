-- PomAnchor mock test runner.
-- Usage: lua5.1 tests/run.lua priest|nonpriest|party
local root = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."
local scenario = (arg and arg[1]) or "priest"
local T = dofile(root .. "/tests/pom_mock_wow.lua")

local pass, fail = 0, 0
local function check(cond, msg)
	if cond then pass = pass + 1 else fail = fail + 1; print("  FAIL: " .. msg) end
end
local function section(msg) print("== " .. msg) end

local function countContainers(ns)
	local own, other, mirror, outline, ownSlots, otherSlots, mirrorSlots = 0, 0, 0, 0, 0, 0, 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind then
			if f.pomKind == "own" then own = own + 1; ownSlots = ownSlots + #f.slots
			elseif f.pomKind == "other" then other = other + 1; otherSlots = otherSlots + math.min(#f.slots, f.maxFrameCount or #f.slots)
			elseif f.pomKind == "mirror" then mirror = mirror + 1; mirrorSlots = mirrorSlots + #f.slots
			elseif f.pomKind == "outline" then outline = outline + 1 end
		end
	end
	return { own = own, other = other, mirror = mirror, outline = outline,
		ownSlots = ownSlots, otherSlots = otherSlots, mirrorSlots = mirrorSlots }
end

local function getContainer(ns, kind, unit)
	local fallback
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind == kind and f.unit == unit and not f.pomRetired then
			if f.enabled then return f end
			fallback = f
		end
	end
	return fallback
end

local function liveContainerCount()
	local n = 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind and not f.pomRetired then n = n + 1 end
	end
	return n
end

local function liveContainersForUnit(unit)
	local n = 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind and not f.pomRetired and f.unit == unit then n = n + 1 end
	end
	return n
end

local function getActiveContainers(ns, kind, unit)
	local out = {}
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind == kind and f.unit == unit and f.enabled then
			out[#out + 1] = f
		end
	end
	return out
end

local POM_FILES = {
	"PomAnchor/Core.lua", "PomAnchor/Spells.lua", "PomAnchor/Frames.lua",
	"PomAnchor/Overlay.lua", "PomAnchor/UI.lua", "PomAnchor/Diagnostics.lua",
	"PomAnchor/EUI.lua", "PomAnchor/RaidBadges.lua", "PomAnchor/Mirror.lua",
}

local function loadAll(nsOut)
	local pack = {}
	for _, rel in ipairs(POM_FILES) do
		local chunk = assert(loadfile(root .. "/" .. rel))
		chunk("NyarchBars", pack)
	end
	T.fire("ADDON_LOADED", "NyarchBars")
	T.fire("PLAYER_LOGIN")
	return _G.PomAnchor
end

local function setupRaidEUI(count)
	T.setRaid(count, "PRIEST")
	local hdr = T.addEUIHeader(1)
	T.buttons = {}
	for i = 1, count do
		local u = "raid" .. i
		T.buttons[u] = T.addUnitButton(u, hdr, { height = (i == 2) and 40 or 36 })
	end
end

local function allBadgeSlotsClickThrough()
	local total, bad = 0, 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and (f.pomKind == "own" or f.pomKind == "other") then
			local limit = math.min(#f.slots, f.maxFrameCount or #f.slots)
			for i = 1, limit do
				local b = f.slots[i].button
				total = total + 1
				if b.mouse or b.attrs.type or b.attrs.type1 or b.attrs.spell or b.attrs.spell1 or b.attrs.macrotext then
					bad = bad + 1
				end
			end
		end
	end
	return total, bad
end

if scenario == "priest" then
	section("Priest + 5-man raid, EllesmereUI-style headers")
	setupRaidEUI(5)
	local ns = loadAll()
	check(ns ~= nil and ns.db ~= nil, "core namespace and DB initialized")
	check(ns.VERSION == "0.1.15", "ns.VERSION matches the package version, got " .. tostring(ns.VERSION))
	check(ns.Spells.name == "Prayer of Mending", "spell name resolved from IDs")
	check(ns.modules.raid.enabled == true, "Raid Badges enabled")
	check(ns.modules.priest.enabled == true, "Priest module enabled for priest")
	check(ns.FeatureOn ~= nil and ns:FeatureOn("priest") == true, "priest feature on")

	local counts = countContainers(ns)
	check(counts.own == 0, "no own containers created for idle units at login, got " .. counts.own)
	check(counts.outline == 0, "no outline containers created for idle units at login, got " .. counts.outline)
	check(counts.other == 0, "no other-priest containers created at login, got " .. counts.other)
	check(counts.mirror == 0, "no Mirror containers created for idle units at login, got " .. counts.mirror)

	T.setOwnPom("raid2", true)
	ns:Apply()
	counts = countContainers(ns)
	check(counts.own == 1, "only the own-PoM holder gets an own container, got " .. counts.own)
	check(counts.outline == 1, "only the own-PoM holder gets an outline container, got " .. counts.outline)
	check(counts.mirror == 1, "only the own-PoM holder gets a Mirror container, got " .. counts.mirror)
	check(counts.other == 0, "no other-priest containers before another priest's PoM is seen, got " .. counts.other)
	check(getContainer(ns, "own", "raid3") == nil and getContainer(ns, "outline", "raid3") == nil
		and getContainer(ns, "mirror", "raid3") == nil, "idle unit raid3 has no own, outline or Mirror containers")

	local totalSlots, badSlots = allBadgeSlotsClickThrough()
	check(totalSlots == 1, "one badge slot created for the single holder, got " .. totalSlots)
	check(badSlots == 0, "all on-frame badges are click-through (" .. badSlots .. " bad)")

	local sample = getContainer(ns, "own", "raid2")
	check(sample ~= nil, "own container for raid2 exists")
	if sample then
		local b = sample.slots[1].button
		check(b.wiredIcon ~= nil, "slot wired to client icon")
		check(b.wiredCooldown ~= nil, "slot wired to client cooldown swipe")
		check(b.wiredCount ~= nil, "slot wired to client charge count")
		check(sample.candidateFilters and next(sample.candidateFilters.pom1.includeSpellIDs) ~= nil, "candidate filter includes PoM IDs")
		check(sample.candidateFilters.pom1.includeSpellIDs[401877] and sample.candidateFilters.pom1.includeSpellIDs[1240849], "all three Forever aura IDs present")
	end

	local function hostFor(unit, kind)
		for _, f in ipairs(T.frames) do
			if f.pomTarget == T.buttons[unit] and f.pomHostKind == kind then return f end
		end
	end
	-- mark host kind in test by counting slots: locate through container's parent
	if sample then
		check(sample.parent.parent == UIParent, "container parented to host, host parented to UIParent")
		check(sample.parent.pomTarget == T.buttons.raid2, "raid2 own host anchored to its raid button")
		check(sample.parent.pomTargetIsCell == false, "raid2 uses a frame anchor, not the board")
	end

	section("Own PoM display")
	T.setOwnPom("raid2", true)
	check(sample.slots[1].button.shown == true, "own slot shown on raid2 when raid2 holds my PoM")
	local otherOwn = getContainer(ns, "own", "raid3")
	check(otherOwn == nil, "own container is not created for a non-holder")
	check(sample.parent._alpha == 1, "host visible for shown frame button")
	T.setOwnPom("raid2", false)

	section("Lazy creation for a second out-of-combat holder")
	T.setOwnPom("raid3", true)
	ns:Apply()
	check(getContainer(ns, "own", "raid3") ~= nil, "second holder's own container appears on refresh")
	check(getContainer(ns, "outline", "raid3") ~= nil, "second holder's outline container appears on refresh")
	check(getContainer(ns, "mirror", "raid3") ~= nil, "second holder's Mirror container appears on refresh")
	check(getContainer(ns, "own", "raid2") ~= nil and getContainer(ns, "outline", "raid2") ~= nil
		and getContainer(ns, "mirror", "raid2") ~= nil, "earlier holder containers persist while still in the group")
	check(countContainers(ns).other == 0, "still no other-priest containers with no other PoM observed")
	T.setOwnPom("raid3", false)

	section("Other priests' PoMs (no peer addon involved)")
	T.setOtherPom("raid3", 2)
	ns:Apply("raid")
	local oc = getContainer(ns, "other", "raid3")
	check(getContainer(ns, "other", "raid2") == nil, "no other-priest container for an idle unit")
	check(oc ~= nil, "other container exists for raid3")
	check(oc.isGroup ~= true and oc.pomMode == "slots", "other container uses one single-slot AuraSlot, not a 10-frame AuraGroup")
	check(oc.filter == "HELPFUL|!PLAYER", "other slot uses Cast By Others filter")
	check(oc.candidateFilters and oc.candidateFilters.pom1 ~= nil, "other slot candidate filters updated by slot key")
	local sizedOK = #oc.slots == 1
	for _, slot in ipairs(oc.slots) do
		if slot.button.width ~= 18 or slot.button.height ~= 18 or slot.button.mouse then sizedOK = false end
	end
	check(sizedOK, "the single other-slot button is sized 18x18 and click-through")
	check(oc.slots[1].button.shown == true, "other-PoM badge shown")
	check(oc.slots[1].button.mouse == false, "other-PoM badge takes no mouse input")
	local groupCount = 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind and f.isGroup then groupCount = groupCount + 1 end
	end
	check(groupCount == 0, "no PoM container preallocates a ten-button AuraGroup pool")
	T.setOtherPom("raid3", 0)

	section("Other-priest filter probe")
	local stDefault = ns.modules.raid:Status()
	check(stDefault:find("Other layer: filter=HELPFUL|!PLAYER created=1/5 enabled=1 slots=1", 1, true) ~= nil, "status reports the other-priest layer state: " .. stDefault)
	local ocDefault = getContainer(ns, "other", "raid3")
	T.slash("othertest")
	local ocAll = getContainer(ns, "other", "raid3")
	check(ocAll ~= nil and ocAll ~= ocDefault and ocAll.filter == "HELPFUL", "/pom othertest switches the other layer to plain HELPful")
	check(ocDefault and ocDefault.enabled == false, "previous other-priest containers are disabled on probe switch")
	T.setOtherPom("raid3", 1)
	check(ocAll and ocAll.slots[1].button.shown == true, "probe HELPful layer renders the other-priest badge")
	T.setOtherPom("raid3", 0)
	check(ns.modules.raid:Status():find("Other layer: filter=HELPFUL created=1/5", 1, true) ~= nil, "status reflects the probe filter")
	T.slash("othertest")
	local ocOwn = getContainer(ns, "other", "raid3")
	check(ocOwn and ocOwn.filter == "HELPFUL|PLAYER" and ocOwn.enabled, "second probe step uses own-cast HELPful|PLAYER as a control")
	T.slash("othertest")
	local ocBack = getContainer(ns, "other", "raid3")
	check(ocBack and ocBack.filter == "HELPFUL|!PLAYER" and ocBack.enabled, "third probe step returns to the normal HELPful|!PLAYER filter")

	section("Auto fallback to PoM Board")
	for _, b in pairs(T.buttons) do b:Hide() end
	T.fire("GROUP_ROSTER_UPDATE")
	T.advance(0.2)
	local board = T.find("PomAnchorBoard")
	check(board ~= nil, "board created")
	check(board and board:IsShown(), "board shown when no frame buttons are visible")
	check(board and board.mouse == false, "board panel itself is click-through")
	check(board and board.handle and board.handle.mouse == false, "board drag handle is mouse-off while locked")
	local st = ns.modules.raid:Status()
	check(st:find("5 on PoM Board") ~= nil, "status reports all 5 on the board: " .. st)
	T.setOwnPom("raid2", true)
	local bc = getContainer(ns, "own", "raid2")
	check(bc ~= nil and bc.parent.pomTargetIsCell == true, "own badge on board cell")
	check(bc and bc.slots[1].button.shown == true, "own badge visible in board cell for raid2")
	T.setOwnPom("raid2", false)

	for _, b in pairs(T.buttons) do b:Show() end
	T.fire("GROUP_ROSTER_UPDATE")
	T.advance(0.2)
	st = ns.modules.raid:Status()
	check(st:find("0 on PoM Board") ~= nil, "status returns to frame anchors: " .. st)
	check(board and not board:IsShown(), "board hidden again when frames work")

	section("Board modes")
	ns.db.raid.boardMode = "always"; ns:Apply("raid")
	check(board and board:IsShown(), "Always mode shows board with frames visible")
	ns.db.raid.boardMode = "off"; ns:Apply("raid")
	check(board and not board:IsShown(), "Off mode hides board")
	ns.db.raid.boardMode = "auto"; ns:Apply("raid")
	check(board and not board:IsShown(), "Auto mode hides board when frames work")

	section("Player pets")
	T.units.raidpet2 = { name = "Wolf", class = "WARRIOR", guid = "Guid-Wolf" }
	local petButton = T.addUnitButton("raidpet2", T.buttons.raid2.parent, { height = 28 })
	T.petButton = petButton
	ns:Apply()
	local petUnits = ns.Frames.GetUnits()
	check(#petUnits == 6 and petUnits[6] == "raidpet2", "existing raid pet is added to the canonical unit list")
	check(getContainer(ns, "own", "raidpet2") == nil and getContainer(ns, "other", "raidpet2") == nil
		and getContainer(ns, "outline", "raidpet2") == nil and getContainer(ns, "mirror", "raidpet2") == nil,
		"raid pet gets no containers before it is observed holding a PoM")
	T.setOwnPom("raidpet2", true)
	ns:Apply()
	local petOwn = getContainer(ns, "own", "raidpet2")
	local petOther = getContainer(ns, "other", "raidpet2")
	local petOutline = getContainer(ns, "outline", "raidpet2")
	local petMirror = getContainer(ns, "mirror", "raidpet2")
	check(petOwn ~= nil and petOutline ~= nil and petMirror ~= nil, "observed pet holder gets own, outline and Mirror aura containers")
	check(petOther == nil, "pet gets no other-priest container before another priest's PoM is observed")
	check(petOwn and petOwn.parent.pomTarget == petButton, "pet own-PoM badge host is anchored to the pet frame button")
	check(petOutline ~= nil and petOutline.parent.pomTarget == petButton, "pet gold outline host is anchored to the pet frame button")
	check(petOwn and petOwn.slots[1].button.shown == true, "gold badge shows on the pet frame when the pet holds my PoM")
	check(petOutline and petOutline.slots[1].button.shown == true, "gold outline shows on the pet frame when the pet holds my PoM")
	check(petMirror and petMirror.slots[1].button.shown == true, "PoM Mirror display shows when the pet holds my PoM")
	T.advance(0.3)
	local petHover = T.find("PomAnchorMirror") and T.find("PomAnchorMirror").hover
	check(petHover and petHover.attrs.unit == "raidpet2", "out-of-combat Mirror hover retargets to the pet holder")
	if petHover then
		petHover.scripts.OnEnter(petHover)
		check(GameTooltip.tipShown and GameTooltip.unit == "raidpet2", "out-of-combat Mirror tooltip uses the pet unit")
		petHover.scripts.OnLeave(petHover)
	end
	T.setOwnPom("raidpet2", false)
	T.setOtherPom("raidpet2", 1)
	ns:Apply("raid")
	petOther = getContainer(ns, "other", "raidpet2")
	check(petOther ~= nil and petOther.slots[1].button.shown == true, "another priest's PoM badge shows on the pet frame once observed")
	T.setOtherPom("raidpet2", 0)
	-- Pet without a frame: Board fallback covers the pet unit.
	petButton:Hide(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.2)
	local boardPet = T.find("PomAnchorBoard")
	check(boardPet ~= nil and boardPet:IsShown(), "PoM Board fallback appears for a pet with no pet frame")
	local stPet = ns.modules.raid:Status()
	check(stPet:find("1 on PoM Board", 1, true) ~= nil, "status reports the pet unit on the PoM Board: " .. stPet)
	local petBoardOwn = getContainer(ns, "own", "raidpet2")
	check(petBoardOwn and petBoardOwn.parent.pomTargetIsCell == true, "unanchored pet's badge host moves to a compact Board cell")
	petButton:Show(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.2)
	check(boardPet and not boardPet:IsShown(), "PoM Board hides again when the pet frame is visible")
	-- Track-pets switch
	local petOwnCurrent = getContainer(ns, "own", "raidpet2")
	ns.db.raid.trackPets = false; ns:Apply()
	local noPetUnits = ns.Frames.GetUnits()
	check(#noPetUnits == 5 and petOwnCurrent and petOwnCurrent.pomRetired == true and petMirror.pomRetired == true, "Track player pets off retires pet containers from Raid and Mirror")
	ns.db.raid.trackPets = true; ns:Apply()
	local petOwnBack = getContainer(ns, "own", "raidpet2")
	local petMirrorBack = getContainer(ns, "mirror", "raidpet2")
	check(#ns.Frames.GetUnits() == 6 and petOwnBack and petOwnBack.enabled and petMirrorBack and petMirrorBack.enabled, "Track player pets on re-creates active pet containers")

	section("Mirror single display-only frame")
	local mirror = T.find("PomAnchorMirror")
	check(mirror ~= nil and mirror:IsShown(), "Mirror frame exists and is shown")
	check(mirror and mirror.mouse == false, "Mirror frame takes no mouse input")
	local mc = getContainer(ns, "mirror", "raid2")
	check(mc ~= nil, "Mirror display container for raid2 exists")
	local mb = mc and mc.slots[1].button
	check(mb and mb.wiredIcon ~= nil and mb.wiredCooldown ~= nil and mb.wiredCount ~= nil, "Mirror slot wired to client icon/swipe/count")
	check(mb and mb.mouse == false, "Mirror display slot takes no mouse input")
	check(mb and mb.attrs.unit == nil and mb.attrs.type1 == nil and mb.attrs.spell1 == nil, "Mirror slot is not a unit/click button")
	check(mb and mb.pomHover == nil, "Mirror has no hover proxy")
	T.setOwnPom("raid2", true)
	check(mc.slots[1].button.shown == true, "Mirror shows the holder slot for raid2")
	local mcPlayer = getContainer(ns, "mirror", "player")
	check(mcPlayer == nil, "unobserved unit has no Mirror container")
	T.setOwnPom("raid2", false)

	section("Mirror out-of-combat @mouseover and tooltip")
	local mirrorFrame = T.find("PomAnchorMirror")
	local hover = mirrorFrame and mirrorFrame.hover
	check(hover ~= nil, "Mirror has a real secure hover button")
	check(hover and hover.attrs.type1 == nil and hover.attrs.spell1 == nil and hover.attrs.type == nil, "Mirror hover button has no cast/click action attributes")
	check(hover and T.stateDrivers[hover] ~= nil and T.stateDrivers[hover].stateid == "visibility", "Mirror hover button registers a visibility state driver")
	check(hover and T.stateDrivers[hover] and T.stateDrivers[hover].rule:find("[combat] hide", 1, true) ~= nil, "hover button is hidden by the driver in combat")
	T.setOwnPom("raid2", true)
	T.advance(0.3)
	check(hover and hover.attrs.unit == "raid2", "hover button is retargeted to the scanned holder (raid2) out of combat")
	check(hover and hover.mouse == true, "hover button enables mouse for a known holder while locked")
	hover.scripts.OnEnter(hover)
	check(GameTooltip.tipShown and GameTooltip.owner == hover and GameTooltip.unit == "raid2", "hovering Mirror out of combat opens the holder's real unit tooltip")
	T.setOwnPom("raid2", false); T.setOwnPom("raid3", true)
	T.advance(0.3)
	check(getContainer(ns, "own", "raid3") ~= nil and getContainer(ns, "outline", "raid3") ~= nil
		and getContainer(ns, "mirror", "raid3") ~= nil, "new out-of-combat holder raid3 gets its containers on refresh")
	check(getContainer(ns, "own", "raid2") ~= nil and getContainer(ns, "mirror", "raid2") ~= nil,
		"earlier holder Mirror and badge containers stay available for combat switching")
	check(hover.attrs.unit == "raid3", "hover button retargets when the holder changes out of combat")
	check(GameTooltip.unit == "raid3", "open Mirror tooltip follows the holder change")
	hover.scripts.OnLeave(hover)
	check(not GameTooltip.tipShown, "leaving Mirror hides its tooltip")
	T.setOwnPom("raid3", false)
	T.advance(0.3)
	check(hover.mouse == false, "hover button disables mouse when no holder is known")
	hover.scripts.OnEnter(hover)
	check(not GameTooltip.tipShown, "Mirror tooltip does not open without a holder")
	T.setOwnPom("raid2", true)
	T.advance(0.3)
	ns:SetUnlocked(true)
	check(hover.mouse == false, "unlocking layout disables the Mirror hover button")
	hover.scripts.OnEnter(hover)
	check(not GameTooltip.tipShown, "Mirror tooltip does not open while unlocked")
	ns:SetUnlocked(false)
	check(hover.mouse == true, "locking layout re-enables the hover button")
	hover.scripts.OnEnter(hover)
	check(GameTooltip.tipShown and GameTooltip.unit == "raid2", "Mirror tooltip opens again after locking")
	T.lockdown = true; T.fire("PLAYER_REGEN_DISABLED")
	check(not GameTooltip.tipShown, "entering combat closes the Mirror tooltip")
	hover.scripts.OnEnter(hover)
	check(not GameTooltip.tipShown, "Mirror tooltip stays closed in combat")
	T.lockdown = false; T.fire("PLAYER_REGEN_ENABLED"); T.advance(0.3)
	check(hover.mouse == true, "hover button returns after combat while still locked")
	T.auraRestricted = true
	T.setOwnPom("raid2", false)
	T.advance(0.3)
	check(hover.mouse == false, "hover button disables mouse when aura reads are restricted")
	hover.scripts.OnEnter(hover)
	check(not GameTooltip.tipShown, "restricted aura reads leave the Mirror tooltip hidden")
	T.auraRestricted = false
	T.setOwnPom("raid2", false)
	T.advance(0.3)

	section("Gold outline on my PoM holder's frame")
	local oc = getContainer(ns, "outline", "raid2")
	check(oc ~= nil, "own-PoM outline AuraContainer exists for raid2")
	if oc then
		local ob = oc.slots[1].button
		check(oc.filter == "HELPFUL|PLAYER", "outline uses the own-PoM filter")
		check(oc.parent.pomTarget == T.buttons.raid2, "outline host is anchored to raid2's real frame button")
		check(oc.parent.pomAlpha == 1, "outline host is visible while the frame button is visible")
		check(ob.pomEdges ~= nil and #ob.pomEdges == 4 and ob.pomGlow ~= nil, "outline slot builds four border edges plus glow")
		check(ob.mouse == false, "outline slot is click-through")
		check(ob.pomSparkles ~= nil and #ob.pomSparkles == 6, "outline builds six sparkle stars")
		local dirs, validStart, positiveDur = {}, true, true
		for _, sp in ipairs(ob.pomSparkles or {}) do
			dirs[sp.dir] = true
			if not (sp.dur and sp.dur > 0) then positiveDur = false end
			local pt = sp.tex and sp.tex.points and sp.tex.points[1]
			if not pt or pt[4] < -1e-4 or pt[4] > 90.0001 or pt[5] > 1e-4 or pt[5] < -40.0001 then validStart = false end
		end
		check(ob.scripts.OnUpdate ~= nil, "outline uses one OnUpdate sparkle driver instead of per-star animation groups")
		check(positiveDur, "every orbit has a positive duration")
		check(validStart, "stars start on the target frame's real orbit perimeter")
		check(dirs[1] and dirs[-1], "stars orbit in both clockwise and counter-clockwise directions")
		check(ob.pomOrbitW == 90 and ob.pomOrbitH == 40, "orbit path uses the target frame's real width and height")
	end
	T.setOwnPom("raid2", true)
	check(oc and oc.slots[1].button.shown == true, "outline shows on the current holder's frame only")
	check(getContainer(ns, "outline", "raid3").slots[1].button.shown == false, "outline stays hidden on non-holders")
	local sparkleOb = oc and oc.slots[1].button
	local beforePos, beforeAlpha = {}, {}
	for i, sp in ipairs(sparkleOb and sparkleOb.pomSparkles or {}) do
		local pt = sp.tex.points[1]
		beforePos[i] = { pt[4], pt[5] }
		beforeAlpha[i] = sp.tex._alpha
	end
	T.advance(0.25)
	local moved, twinkled = false, false
	for i, sp in ipairs(sparkleOb and sparkleOb.pomSparkles or {}) do
		local pt = sp.tex.points[1]
		if math.abs(pt[4] - beforePos[i][1]) > 1e-3 or math.abs(pt[5] - beforePos[i][2]) > 1e-3 then moved = true end
		if math.abs(sp.tex._alpha - beforeAlpha[i]) > 1e-3 then twinkled = true end
	end
	check(moved, "shown sparkles move around the frame perimeter")
	check(twinkled, "shown sparkles twinkle by changing texture alpha")
	T.setOwnPom("raid2", false)
	ns.db.raid.outlineOwn = false; ns:Apply("raid")
	check(oc and oc.enabled == false and oc.pomRetired == true, "outline setting off retires the outline container")
	ns.db.raid.outlineOwn = true; ns:Apply("raid")
	local ocFresh = getContainer(ns, "outline", "raid2")
	check(ocFresh and ocFresh.enabled == true and ocFresh.pomRetired ~= true, "outline setting on creates an active outline container")
	sparkleOb = ocFresh and ocFresh.slots[1].button
	ns.db.raid.outlineSparkle = false; ns:Apply("raid")
	check(sparkleOb and sparkleOb.pomSparkleOn == false, "sparkle setting off marks outline sparkles off")
	local stopped = true
	for _, sp in ipairs(sparkleOb and sparkleOb.pomSparkles or {}) do
		if sp.tex and sp.tex.shown then stopped = false end
	end
	check(stopped and sparkleOb.scripts.OnUpdate == nil, "sparkle setting off hides sparkle textures and detaches the driver")
	ns.db.raid.outlineSparkle = true; ns:Apply("raid")
	check(sparkleOb and sparkleOb.pomSparkleOn == true, "sparkle setting on restores the outline sparkle flag")
	local playingAgain = sparkleOb.scripts.OnUpdate ~= nil
	for _, sp in ipairs(sparkleOb and sparkleOb.pomSparkles or {}) do
		if not (sp.tex and sp.tex.shown) then playingAgain = false end
	end
	check(playingAgain, "sparkle setting on shows sparkle textures and restores the driver")

	section("Other layer remains one slot as priest count changes")
	local ocCap = getContainer(ns, "other", "raid3")
	T.units.raid5.class = "WARRIOR"
	ns:Apply()
	check(getContainer(ns, "other", "raid3") == ocCap and #ocCap.slots == 1,
		"fewer other priests keeps the single-slot container in place")
	T.units.raid5.class = "PRIEST"
	ns:Apply()
	check(getContainer(ns, "other", "raid3") == ocCap and #ocCap.slots == 1,
		"restoring the other priest keeps the same single-slot container")

	section("Memory lifecycle and diagnostics")
	T.setOwnPom("raid5", true); T.setOtherPom("raid5", 1); ns:Apply()
	T.setOwnPom("raid5", false); T.setOtherPom("raid5", 0)
	local baseLive = liveContainerCount()
	ns:Apply("raid")
	check(liveContainerCount() == baseLive, "unchanged refresh does not allocate containers")
	local oldOutlineRaid2 = getContainer(ns, "outline", "raid2")
	local oldOutlineCount = 0
	for _, f in ipairs(T.frames) do
		if f.kind == "AuraContainer" and f.pomKind == "outline" and not f.pomRetired then
			oldOutlineCount = oldOutlineCount + 1
		end
	end
	local oldWidths = {}
	for unit, button in pairs(T.buttons) do
		oldWidths[button] = button.width
		button:SetWidth(button.width + 13)
	end
	oldWidths[T.petButton] = T.petButton.width
	T.petButton:SetWidth(T.petButton.width + 13)
	T.fire("UI_SCALE_CHANGED"); T.advance(0.2)
	check(liveContainerCount() == baseLive, "resizing target frames keeps the same live container count")
	local outlineAfterResize = getContainer(ns, "outline", "raid2")
	check(oldOutlineCount > 0 and outlineAfterResize == oldOutlineRaid2 and outlineAfterResize.pomRetired ~= true,
		"resizing target frames reuses the existing outline container and textures")
	check(outlineAfterResize and outlineAfterResize.slots[1].button.pomOrbitW == T.buttons.raid2.width
		and outlineAfterResize.slots[1].button.pomOrbitH == T.buttons.raid2.height,
		"resized outline updates the sparkle orbit dimensions in place")
	for button, width in pairs(oldWidths) do button:SetWidth(width) end
	T.fire("UI_SCALE_CHANGED"); T.advance(0.2)
	check(liveContainerCount() == baseLive, "restoring frame sizes keeps live container count stable")
	local previousOther = getContainer(ns, "other", "raid3")
	for _ = 1, 3 do T.slash("othertest") end
	check(liveContainerCount() == baseLive, "cycling other-PoM filters retires replaced containers")
	check(previousOther and previousOther.pomRetired == true and previousOther.parent == nil,
		"replaced other-PoM container is retired and detached")

	local savedRaid5 = T.units.raid5
	T.units.raid5 = nil
	ns:Apply()
	check(liveContainersForUnit("raid5") == 0 and liveContainerCount() == baseLive - 4,
		"leaving-group unit containers and Mirror slot are released")
	T.units.raid5 = savedRaid5
	ns:Apply()
	check(liveContainerCount() == baseLive, "returning unit recreates its containers without leaking old ones")

	T.messages = {}
	local stats = ns.Diagnostics.Memory()
	check(stats and stats.containers - stats.containersRetired == baseLive, "memory diagnostic reports live containers accurately")
	local memText = table.concat(T.messages, "\n")
	check(memText:find("Lua heap:", 1, true) ~= nil and memText:find("Aura containers:", 1, true) ~= nil
		and memText:find("outline sparkles", 1, true) ~= nil, "memory diagnostic prints heap and UI object counts")
	T.slash("mem")
	check(table.concat(T.messages, "\n"):find("Lua heap:", 1, true) ~= nil, "/pom mem prints the memory diagnostic")

	section("Compact PoM Board fallback")
	ns.db.raid.boardMode = "always"; ns:Apply("raid")
	local boardAlways = T.find("PomAnchorBoard")
	check(boardAlways ~= nil and boardAlways:IsShown(), "Always mode shows compact PoM Board")
	check(boardAlways and boardAlways.mouse == false, "PoM Board panel takes no mouse input")
	check(boardAlways and boardAlways.handle and boardAlways.handle.mouse == false, "locked PoM Board header is mouse-off")
	local boardHasDiagCells = false
	for _, f in ipairs(T.frames) do if rawget(f, "pomDiagRole") == "boardCell" or rawget(f, "pomDiagRole") == "mirrorCell" then boardHasDiagCells = true end end
	check(not boardHasDiagCells, "no hover-grid unit cells remain in Board or Mirror")
	ns.db.raid.boardMode = "auto"; ns:Apply("raid")

	section("/pom hover diagnostic")
	T.hoverFrames = { T.buttons.raid2 }
	T.setMouseover("raid2")
	T.slash("hover")
	local diag = T.find("PomAnchorHoverDiag")
	local ctrlTest = T.find("PomAnchorHoverControl")
	check(diag ~= nil and diag:IsShown(), "/pom hover opens the diagnostic readout")
	check(ctrlTest ~= nil and ctrlTest:IsShown(), "diagnostic creates a plain secure-unit control test")
	check(ctrlTest and ctrlTest.attrs.unit == "player", "control test targets player")
	check(ctrlTest and ctrlTest.attrs.type1 == nil and ctrlTest.attrs.spell1 == nil, "control test has no cast action")
	T.advance(0.12); T.advance(0.12)
	local dtxt = diag.text.text or ""
	check(dtxt:find("unitAttr=raid2", 1, true) ~= nil, "readout names the hovered frame unit attribute")
	check(dtxt:find("UnitIsUnit(mouseover,raid2)=YES", 1, true) ~= nil, "readout reports mouseover match for the marked frame")
	check(dtxt:find("Control test", 1, true) ~= nil, "readout includes the control test section")

	-- Simulate the failing case: cursor on a unit frame but @mouseover is empty.
	T.setMouseover(nil)
	T.advance(0.12); T.advance(0.12)
	dtxt = diag.text.text or ""
	check(dtxt:find("UnitIsUnit(mouseover,raid2)=NO", 1, true) ~= nil, "readout reports mouseover mismatch when @mouseover is empty")
	check(dtxt:find("@mouseover currently empty", 1, true) ~= nil, "readout says when @mouseover is empty")

	-- Hover the plain control button: a normal SecureUnitButtonTemplate must resolve player.
	T.hoverFrames = { ctrlTest }
	T.setMouseover("player")
	T.advance(0.12); T.advance(0.12)
	dtxt = diag.text.text or ""
	check(dtxt:find("Under cursor: control", 1, true) ~= nil, "readout identifies the control test square")
	check(dtxt:find("unitAttr=player", 1, true) ~= nil, "readout shows the control's unit attribute")
	check(dtxt:find("UnitIsUnit(mouseover,player)=YES", 1, true) ~= nil, "control test passes: plain unit button sets @mouseover")
	check(dtxt:find("[cursor is on control]", 1, true) ~= nil, "readout marks the control as hovered")
	local msgs = table.concat(T.messages, "\n")
	check(msgs:find("Hover diagnostic on", 1, true) ~= nil and msgs:find("unitAttr=raid2", 1, true) ~= nil, "diagnostic prints settled snapshot lines to chat")

	T.slash("hover")
	check(diag and not diag:IsShown(), "/pom hover closes the diagnostic readout")
	check(ctrlTest and not ctrlTest:IsShown(), "closing diagnostics hides the control test")
	T.hoverFrames = {}
	T.setMouseover(nil)

	section("Module switches")
	local cBeforeOff = getContainer(ns, "own", "raid2")
	ns:SetFeature("raid", false, true)
	local c = cBeforeOff
	check(c and not c.enabled and c.pomRetired == true, "Raid off retires raid containers")
	check(board and not board:IsShown(), "Raid off hides board")
	check(mirror and mirror:IsShown(), "Mirror remains when Raid module is off")
	ns:SetFeature("raid", true, true)
	local cOn = getContainer(ns, "own", "raid2")
	check(cOn and cOn.enabled, "Raid on re-enables containers")
	check(cOn and cOn.parent and cOn.parent:IsShown(), "Raid on shows the anchor host again")
	check(cOn and cOn.parent and cOn.parent._alpha == 1, "Raid on restores host alpha for a visible frame")
	ns:SetFeature("priest", false, true)
	check(mirror and not mirror:IsShown(), "Priest off hides Mirror")
	check(getContainer(ns, "own", "raid2").enabled, "Raid own container still enabled when Priest module is off")
	ns:SetFeature("priest", true, true)
	check(mirror and mirror:IsShown(), "Priest on shows Mirror again")

	section("Combat deferral")
	local beforeCombat = getActiveContainers(ns, "own", "raid2")
	check(#beforeCombat == 1 and beforeCombat[1].parent.pomTargetIsCell == false, "raid2 overlay starts on its frame")
	local liveBeforeCombat = liveContainerCount()
	T.lockdown = true
	T.setOwnPom("raid4", true)
	T.setOtherPom("raid4", 1)
	T.buttons.raid2:Hide()
	ns:Apply()
	T.fire("GROUP_ROSTER_UPDATE")
	T.advance(0.3)
	local duringCombat = getActiveContainers(ns, "own", "raid2")
	check(#duringCombat == 1 and duringCombat[1].parent.pomTargetIsCell == false, "no container rebuild attempted in combat")
	check(liveContainerCount() == liveBeforeCombat and liveContainersForUnit("raid4") == 0,
		"no new containers are created while InCombatLockdown() is true")
	T.lockdown = false
	T.fire("PLAYER_REGEN_ENABLED")
	T.advance(0.3)
	check(liveContainersForUnit("raid4") == 4, "new holder containers are created after combat ends")
	T.setOwnPom("raid4", false)
	T.setOtherPom("raid4", 0)
	local afterCombat = getActiveContainers(ns, "own", "raid2")
	check(#afterCombat == 1 and afterCombat[1].parent.pomTargetIsCell == true, "rebuild happens after combat ends")
	check(beforeCombat[1].pomRetired == true, "deferred rebuild retires the old frame overlay")
	T.buttons.raid2:Show(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.3)
	check(#getActiveContainers(ns, "own", "raid2") == 1 and getActiveContainers(ns, "own", "raid2")[1].parent.pomTargetIsCell == false,
		"raid2 overlay returns to its frame after combat")

	section("Options window")
	T.slash("options")
	local panel = T.find("PomAnchorOptions")
	check(panel ~= nil and panel:IsShown(), "/pom opens the options window")
	local raidCheck = T.find("PomAnchorOptRaidModule")
	check(raidCheck ~= nil, "Raid module checkbox exists")
	if raidCheck then
		raidCheck:SetChecked(false)
		raidCheck.scripts.OnClick(raidCheck)
		check(not ns.modules.raid.enabled, "unchecking Raid module disables it")
		check(T.find("PomAnchorOptRaidModule").checked == false, "checkbox stays unchecked after disabling")
		raidCheck:SetChecked(true)
		raidCheck.scripts.OnClick(raidCheck)
		check(ns.modules.raid.enabled, "rechecking Raid module enables it")
	end
	local close = T.find("PomAnchorOptClose")
	if close and close.scripts.OnClick then close.scripts.OnClick(close) end
	check(panel and not panel:IsShown(), "Close button hides the options window")

	section("Lock / unlock commands")
	ns:SetUnlocked(false)
	T.slash("unlock")
	check(ns:IsUnlocked() == true, "/pom unlock unlocks the layout")
	T.slash("unlock")
	check(ns:IsUnlocked() == true, "/pom unlock is one-way and stays unlocked")
	T.slash("lock")
	check(ns:IsUnlocked() == false, "/pom lock locks the layout")
	check(board and board.handle.mouse == false, "locked board header is mouse-off")
	check(mirror and mirror.handle and mirror.handle.mouse == false, "locked Mirror header is mouse-off")
	T.slash("unlock")
	check(board and board.handle.mouse == true, "unlocked board header takes mouse for dragging")
	check(board and board.grip and board.grip:IsShown() and board.grip.mouse == true, "unlocked board shows a mouse-enabled resize corner")
	check(mirror and mirror.grip and mirror.grip:IsShown() and mirror.grip.mouse == true, "unlocked Mirror shows a mouse-enabled resize corner")
	-- Leaving the layout unlocked into combat must not leave move/resize handles taking clicks.
	T.lockdown = true
	T.fire("PLAYER_REGEN_DISABLED")
	check(board.grip:IsShown() == false and board.grip.mouse == false, "combat hides the Board resize corner")
	check(mirror.grip:IsShown() == false and mirror.grip.mouse == false, "combat hides the Mirror resize corner")
	check(board.handle.mouse == false and mirror.handle.mouse == false, "combat disables move headers too")
	check(ns:IsUnlocked() == true, "unlock setting is remembered through combat")
	T.lockdown = false
	T.fire("PLAYER_REGEN_ENABLED")
	T.advance(0.2)
	check(board.grip:IsShown() == true and board.grip.mouse == true, "resize corner returns after combat while still unlocked")
	-- Resize the Mirror: drag the corner down-right by 110 px (scale +1).
	T.cursorX, T.cursorY = 100, 100
	mirror.grip.scripts.OnDragStart(mirror.grip)
	T.cursorX, T.cursorY = 155, 155
	T.advance(0.1)
	mirror.grip.scripts.OnDragStop(mirror.grip)
	check(math.abs(ns.db.priest.mirrorScale - 2.0) < 1e-6, "Mirror resize updates saved scale, got " .. tostring(ns.db.priest.mirrorScale))
	check(mirror._scale and math.abs(mirror._scale - 2.0) < 1e-6, "Mirror frame scale applied live")
	-- Resize the PoM Board down-left by 55 px (scale -0.5, clamped at the 0.5 minimum).
	T.cursorX, T.cursorY = 300, 300
	board.grip.scripts.OnDragStart(board.grip)
	T.cursorX, T.cursorY = (300 - 27.5), (300 - 27.5)
	T.advance(0.1)
	board.grip.scripts.OnDragStop(board.grip)
	check(math.abs(ns.db.boardScale - 0.5) < 1e-6, "Board resize updates saved scale, got " .. tostring(ns.db.boardScale))
	check(board._scale and math.abs(board._scale - 0.5) < 1e-6, "Board frame scale applied live")
	T.slash("lock")
	check(board and board.grip and not board.grip:IsShown() and board.grip.mouse == false, "locked board hides its resize corner")
	check(mirror and mirror.grip and not mirror.grip:IsShown() and mirror.grip.mouse == false, "locked Mirror hides its resize corner")
	T.slash("reset")
	check(ns.db.priest.mirrorScale == 1 and ns.db.boardScale == 1, "/pom reset restores both sizes")
	T.lockdown = true
	T.slash("lock")
	check(ns:IsUnlocked() == false, "lock request in combat does not change state")
	T.lockdown = false

	section("Slash / status")
	ns.UI.Status()
	local joined = table.concat(T.messages, "\n")
	check(joined:find("PoM Anchor 0.1.15", 1, true) ~= nil, "status first line shows the current version")
	check(joined:find("Raid Badges: enabled") ~= nil, "status lists Raid Badges enabled")
	check(joined:find("PoM Mirror") ~= nil, "status lists Mirror module")
	ns.db.raid.boardMode = "auto"
	T.slash("board")
	check(ns.db.raid.boardMode == "always", "/pom board cycles board mode")
	T.slash("board"); T.slash("board")
	check(ns.db.raid.boardMode == "auto", "board mode cycles back to auto")

elseif scenario == "nonpriest" then
	section("Non-priest healer (paladin): Priest folder dormant, Raid works")
	T.setRaid(5, "PALADIN")
	local hdr = T.addEUIHeader(1)
	T.buttons = {}
	for i = 1, 5 do T.buttons["raid" .. i] = T.addUnitButton("raid" .. i, hdr) end
	local ns = loadAll()
	check(ns ~= nil and ns.db ~= nil, "core initialized")
	check(ns.PlayerIsPriest() == false, "player is not a priest")
	check(ns.modules.raid.enabled == true, "Raid Badges enabled for non-priest")
	check(ns.modules.priest.enabled == false, "Priest module dormant for non-priest")
	check(ns:ModuleEligible("priest") == false, "Priest module reports ineligible")
	local counts = countContainers(ns)
	check(counts.mirror == 0, "no Mirror containers for non-priest, got " .. counts.mirror)
	check(counts.own == 0, "no own-PoM containers for non-priest, got " .. counts.own)
	check(counts.other == 0, "no other-PoM containers created lazily at login, got " .. counts.other)
	check(T.find("PomAnchorMirror") == nil, "no Mirror frame created for non-priest")
	T.setOtherPom("raid2", 1)
	ns:Apply("raid")
	local oc = getContainer(ns, "other", "raid2")
	check(oc ~= nil, "other container appears only for the observed holder")
	check(getContainer(ns, "other", "raid3") == nil, "idle units get no other-priest containers for non-priest")
	counts = countContainers(ns)
	check(counts.other == 1, "only one other-PoM container exists after one observed holder, got " .. counts.other)
	check(counts.own == 0 and counts.mirror == 0, "non-priest still has no own or Mirror containers")
	check(oc and oc.slots[1].button.shown == true, "non-priest sees another priest's PoM badge")
	check(oc and oc.slots[1].button.mouse == false, "badge remains click-through for non-priest")
	local _, bad = allBadgeSlotsClickThrough()
	check(bad == 0, "all badges click-through")
	ns.UI.Status()
	local joined = table.concat(T.messages, "\n")
	check(joined:find("not needed for this character") ~= nil, "status marks Priest module as not needed")
	-- Modules can still be independently disabled.
	ns:SetFeature("raid", false, true)
	check(oc and not oc.enabled, "Raid module can be disabled for non-priest")
	check(ns.modules.priest.enabled == false, "Priest module remains off")

elseif scenario == "party" then
	section("Party: canonical party tokens, generic scan maps raid-token frame buttons by GUID")
	T.setParty(4, "PRIEST")
	T.units.party1.class = "PRIEST" -- one other priest is present in the party
	-- Frame addon uses raid1..raid5 tokens even in a party; our containers use party tokens.
	T.units.raid1 = T.units.player; T.units.raid2 = T.units.party1; T.units.raid3 = T.units.party2
	T.units.raid4 = T.units.party3; T.units.raid5 = T.units.party4
	T.buttons = {}
	T.buttons.raid1 = T.addUnitButton("raid1", UIParent)
	T.buttons.raid2 = T.addUnitButton("raid2", UIParent)
	T.buttons.raid3 = T.addUnitButton("raid3", UIParent)
	T.buttons.raid4 = T.addUnitButton("raid4", UIParent)
	T.buttons.raid5 = T.addUnitButton("raid5", UIParent)
	local ns = loadAll()
	check(IsInRaid() == false, "party scenario is not a raid")
	local units = ns.Frames.GetUnits()
	check(#units == 5 and units[1] == "player" and units[2] == "party1", "canonical party units built")
	local anchors = ns.Frames.Discover()
	check(anchors.player and anchors.player.button == T.buttons.raid1, "self frame mapped by identity, not token")
	check(anchors.party2 and anchors.party2.button == T.buttons.raid3, "party2 mapped to raid3 frame by GUID")
	check(getContainer(ns, "other", "party2") == nil, "no other container before any other-PoM holder is observed")
	T.setOtherPom("party2", 1)
	ns:Apply("raid")
	local oc = getContainer(ns, "other", "party2")
	check(oc and oc.parent.pomTarget == T.buttons.raid3, "container for party2 anchored to the matching frame")
	local partyCounts = countContainers(ns)
	check(partyCounts.otherSlots == partyCounts.other and partyCounts.other == 1,
		"one other priest in the party allocates one other-PoM slot for the observed holder, not three")
	check(oc and oc.slots[1].button.shown == true, "other-PoM badge shown for party2")
	local st = ns.modules.raid:Status()
	check(st:find("0 on PoM Board") ~= nil, "all party frames resolved: " .. st)

	section("Player unit shown on both player frame and party self frame")
	local playerButton = T.addUnitButton("player", UIParent, { height = 40, level = 20 })
	T.setOwnPom("player", true)
	T.setOtherPom("player", 1)
	ns:Apply("raid")
	local anchorsBoth = ns.Frames.Discover()
	check(anchorsBoth.player and anchorsBoth.player.button == playerButton, "highest-scoring player frame remains the primary anchor")
	local ownBoth = getActiveContainers(ns, "own", "player")
	local otherBoth = getActiveContainers(ns, "other", "player")
	local outlineBoth = getActiveContainers(ns, "outline", "player")
	local function targetsOf(list)
		local set = {}
		for _, c in ipairs(list) do if c.parent and c.parent.pomTarget then set[c.parent.pomTarget] = true end end
		return set
	end
	local ownTargets = targetsOf(ownBoth)
	check(#ownBoth == 2 and ownTargets[playerButton] and ownTargets[T.buttons.raid1], "own-PoM badges anchor to both the player frame and the party self frame")
	local otherTargets = targetsOf(otherBoth)
	check(#otherBoth == 2 and otherTargets[playerButton] and otherTargets[T.buttons.raid1], "other-PoM badges anchor to both frames")
	local outlineTargets = targetsOf(outlineBoth)
	check(#outlineBoth == 2 and outlineTargets[playerButton] and outlineTargets[T.buttons.raid1], "gold outline anchors to both frames")
	ns:Apply("raid")
	check(#getActiveContainers(ns, "own", "player") == 2 and #getActiveContainers(ns, "outline", "player") == 2, "repeat refresh does not duplicate overlays")
	local ownShown, otherShown, outlineShown = 0, 0, 0
	for _, c in ipairs(getActiveContainers(ns, "own", "player")) do if c.slots[1].button.shown then ownShown = ownShown + 1 end end
	for _, c in ipairs(getActiveContainers(ns, "other", "player")) do if c.slots[1].button.shown then otherShown = otherShown + 1 end end
	for _, c in ipairs(getActiveContainers(ns, "outline", "player")) do if c.slots[1].button.shown then outlineShown = outlineShown + 1 end end
	check(ownShown == 2 and otherShown == 2 and outlineShown == 2, "own badge, other badge and outline all render on both self frames")
	playerButton:Hide(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.2)
	check(#getActiveContainers(ns, "own", "player") == 1 and #getActiveContainers(ns, "outline", "player") == 1, "hiding one self frame keeps the other frame covered")
	check(targetsOf(getActiveContainers(ns, "own", "player"))[T.buttons.raid1], "remaining overlay stays on the party self frame")
	local boardAfterOne = T.find("PomAnchorBoard")
	check(not boardAfterOne or not boardAfterOne:IsShown(), "no Board fallback while one self frame remains visible")
	T.buttons.raid1:Hide(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.6)
	local boardBoth = T.find("PomAnchorBoard")
	check(boardBoth and boardBoth:IsShown(), "Board fallback appears only after both self frames are hidden")
	local boardOwn = getActiveContainers(ns, "own", "player")
	check(#boardOwn == 1 and boardOwn[1].parent.pomTargetIsCell == true, "PoM Board carries the self badge when no frame remains")
	playerButton:Show(); T.buttons.raid1:Show(); T.fire("GROUP_ROSTER_UPDATE"); T.advance(0.6)
	local boardBack = T.find("PomAnchorBoard")
	check(boardBack and not boardBack:IsShown(), "Board hides again when both self frames return")
	check(#getActiveContainers(ns, "own", "player") == 2, "overlays return to both self frames")
	T.setOwnPom("player", false)
	T.setOtherPom("player", 0)

	section("Other-PoM layer is omitted when no other priest is in the group")
	T.units.party1.class = "WARRIOR"
	ns:Apply()
	check(#getActiveContainers(ns, "other", "party2") == 0,
		"no other-PoM containers are allocated when no other priest is present")
	T.units.party1.class = "PRIEST"
	ns:Apply()
	check(#getActiveContainers(ns, "other", "party2") == 1,
		"another priest joining restores the one-slot other-PoM container")

elseif scenario == "raid40" then
	section("40-man raid lazy per-unit containers")
	T.setRaid(40, "PRIEST")
	local hdr = T.addEUIHeader(1)
	T.buttons = {}
	for i = 1, 40 do
		T.buttons["raid" .. i] = T.addUnitButton("raid" .. i, hdr, { height = 36 })
	end
	local ns = loadAll()
	check(liveContainerCount() == 0, "40-man raid starts with zero AuraContainers, got " .. liveContainerCount())
	T.setOwnPom("raid2", true)
	ns:Apply()
	local live = liveContainerCount()
	check(liveContainersForUnit("raid2") == 3,
		"single holder gets own badge, outline and Mirror containers, got " .. liveContainersForUnit("raid2"))
	check(getContainer(ns, "other", "raid2") == nil, "single holder has no other-priest container")
	check(live <= 12, "40-man raid with one holder stays far below the old 160 live containers (got " .. live .. ")")

else
	error("unknown scenario " .. tostring(scenario))
end

print(("RESULT %s: %d passed, %d failed"):format(scenario, pass, fail))
if fail > 0 then os.exit(1) end

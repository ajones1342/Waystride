-- Integration test against the real QuestieDB Forever data, using QuestieDB's own
-- offline emulator. Run from a QuestieDB checkout:
--   cd ../QuestieDB && lua5.1 ../Waystride/tests/real.lua ../Waystride

local addonDir = arg[1] or "../Waystride"

local config = dofile("src/config.lua")
config.correctionManifest = dofile("src/corrections/manifest.lua")
local client = dofile("emulator/client.lua")
local emulator = dofile("emulator/metadata.lua")
local flavor
for _, f in ipairs(config.flavors) do if f.name == "Forever" then flavor = f end end
client.reset()
client.install({ expansion = flavor.expansion })
emulator.install(config.addonName, emulator.parse("QuestieDB.toc"))
_G.QuestieLoader = {}
local db = emulator.loadAddon("QuestieDB.toc", config.addonName)
assert(db.flavor.name == "Forever")
local Lib = db
function GetLibQuestieDB() return Lib end
local areaToUi = loadstring(Lib.Support.Get("ZoneDB").private.areaIdToUiMapId)()

-- WoW API stubs ---------------------------------------------------------------
local noop = function() end
local frameMeta
frameMeta = { __index = function(t, k)
    if k == "CreateTexture" or k == "CreateFontString" or k == "GetHighlightTexture" then
        return function() return setmetatable({}, frameMeta) end
    end
    if k == "GetStringHeight" or k == "GetWidth" or k == "GetHeight" then
        return function() return 12 end
    end
    return function(self) return nil end
end }
function CreateFrame() return setmetatable({}, frameMeta) end
UIParent = CreateFrame()
GameTooltip = CreateFrame()
SlashCmdList = {}
UISpecialFrames = {}
tinsert = table.insert
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strsplit(sep, s)
    local out = {}
    for part in string.gmatch(s, "([^" .. sep .. "]+)") do out[#out + 1] = part end
    return unpack(out)
end
function GetTime() return os.clock() end
time = os.time
C_Timer = { After = function(_, fn) fn() end }
function InCombatLockdown() return false end
function UnitHealth() return 100 end
function UnitHealthMax() return 100 end
function UnitPower() return 100 end
function UnitPowerMax() return 100 end
function GetXPExhaustion() return nil end
function IsInInstance() return false end
function IsInGroup() return false end
function GetTime() return os.clock() end
function IsShiftKeyDown() return false end

function CreateVector2D(x, y)
    return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
end

-- Every uiMap is a 1000x1000 yard square laid side by side on continent 1.
C_Map = {
    GetWorldPosFromMapPos = function(uiMap, v)
        return 1, CreateVector2D(uiMap * 1000 + v.x * 1000, v.y * 1000)
    end,
    GetBestMapForUnit = function() return 1411 end,
    GetPlayerMapPosition = function() return CreateVector2D(0.50, 0.52) end,
}

local player = { level = 10, raceId = 8, classId = 3, faction = "Horde" }
local log = {}           -- questId -> { complete, objectives }
local completed = {}

function UnitRace() return "Troll", "Troll", player.raceId end
function UnitClass() return "Hunter", "HUNTER", player.classId end
function UnitFactionGroup() return player.faction end
function UnitLevel(u) if u == "pet" then return player.petLevel or player.level end return player.level end
function UnitExists(u) return u == "pet" and player.petLevel ~= nil end
function UnitXP() return 0 end
function UnitXPMax() return 1000 end
function GetMaxPlayerLevel() return 60 end

C_QuestLog = {
    GetAllCompletedQuestIDs = function()
        local ids = {}
        for id in pairs(completed) do ids[#ids + 1] = id end
        return ids
    end,
    GetNumQuestLogEntries = function()
        local n = 0
        for _ in pairs(log) do n = n + 1 end
        return n
    end,
    GetInfo = function(i)
        local k = 0
        for id, q in pairs(log) do
            k = k + 1
            if k == i then return { questID = id, title = q.title or ("Q" .. id), level = q.level } end
        end
    end,
    GetQuestObjectives = function(id) return log[id] and log[id].objectives or {} end,
    IsComplete = function(id) return log[id] and log[id].complete end,
    GetMaxNumQuestsCanAccept = function() return 20 end,
}


local playerMap, playerX, playerY = 1411, 0.43, 0.68
C_Map.GetBestMapForUnit = function() return playerMap end
C_Map.GetPlayerMapPosition = function() return CreateVector2D(playerX, playerY) end

local ns = {}
for _, f in ipairs({ "Core", "Util", "Geo", "Data/TravelData", "Data/Holidays", "Data/Explore", "State", "Harvester", "Data", "NpcIndex", "Holiday", "Filter", "Score", "Danger", "Threat", "Defer", "Learn", "Stall", "Group", "Gear", "Rewards", "Graph", "Dungeons", "Legacy", "Professions", "Supplies", "Shopping", "Services", "Hearth", "Session", "LevelUp", "Death", "Gather", "Fishing", "OnTheWay", "Pet", "Cleanup", "Explore", "Focus", "Completionist", "MainQuests", "Party", "Planner", "Travel", "SPF", "Navigation", "UI", "KillsPanel", "GearPanel", "GearFinder", "FinderPanel", "Farm", "FarmPanel", "Taming", "LogCleanup", "Pace", "PacePanel", "AutoQuest", "Offered", "ItemButton", "TargetButton", "Sounds", "MapPins", "Panels", "Share", "Addons", "Settings", "Commands" }) do
    assert(loadfile(addonDir .. "/" .. f .. ".lua"))("Waystride", ns)
end
ns.Fire("ADDON_LOADED", "Waystride")
ns.Geo.Init()
ns.Data.Init()

local failures, passes = 0, 0
local function check(cond, msg)
    if cond then passes = passes + 1 else failures = failures + 1; print("FAIL: " .. msg) end
end

local function run(label)
    ns.State.RefreshAll()
    ns.Data.Invalidate()
    local t = os.clock()
    local plan = ns.Util.RunSync(ns.Planner.Build)
    print(string.format("\n%s: %d candidates, %d steps, %.1f min, %d xp (built in %.2fs)",
        label, plan.candidates, #plan.steps, plan.seconds / 60, plan.xp, os.clock() - t))
    for i = 1, math.min(#plan.steps, 12) do
        print(string.format("  %2d. %s", i, ns.Planner.Describe(plan.steps[i])))
    end
    return plan
end

local t = os.clock()
ns.Util.RunSync(ns.Data.BuildIndexAsync)
local count = 0
for _ in pairs(ns.Data.index) do count = count + 1 end
print(string.format("Indexed %d quests in %.2fs", count, os.clock() - t))
check(count > 6000, "index covers the Forever quest set")

t = os.clock()
ns.Util.RunSync(ns.NpcIndex.BuildAsync)
local nNpc, nElite = 0, 0
for _ in pairs(ns.NpcIndex.info) do nNpc = nNpc + 1 end
for _, z in pairs(ns.NpcIndex.byZone) do nElite = nElite + #z.elite end
print(string.format("Indexed %d NPCs (%d elites) in %.2fs", nNpc, nElite, os.clock() - t))
check(nNpc > 5000, "NPC index covers the database")

-- Level 1 Horde Skyborne hunter on Zephras Isle.
player.raceId, player.classId, player.faction, player.level = 96, 3, "Horde", 1
playerMap = areaToUi[16593]
check(playerMap ~= nil, "Zephras Isle has a UiMap")
playerX, playerY = 0.43, 0.24
local plan = run("Skyborne hunter, level 1")
local has = {}
for _, s in ipairs(plan.steps) do has[s.quest] = true end
check(has[92460], "Skyborne route starts with Coming of Age (92460)")
local pos = {}
for i, s in ipairs(plan.steps) do pos[s.quest .. s.kind] = i end
check(pos["92461pickup"] and pos["92461pickup"] > pos["92460turnin"], "Harmony in Balance is unlocked after Coming of Age is turned in")

-- Level 1 orc warrior in the Valley of Trials must not be sent to Zephras Isle.
player.raceId, player.classId, player.faction, player.level = 2, 1, "Horde", 1
playerMap, playerX, playerY = 1411, 0.43, 0.68
plan = run("Orc warrior, level 1")
has = {}
for _, s in ipairs(plan.steps) do has[s.quest] = true end
check(#plan.steps > 0, "orc gets a route")
check(not has[92460], "orc is not routed to Zephras Isle")

-- Level 12 orc hunter in normal and hardcore.
player.raceId, player.classId, player.level = 2, 3, 12
playerX, playerY = 0.52, 0.42
local normal = run("Orc hunter, level 12, normal")
ns.SetMode("hardcore")
local hard = run("Orc hunter, level 12, hardcore")
check(hard.candidates <= normal.candidates, "hardcore never has more candidates than normal")
ns.SetMode("normal")

-- Danger on real quests, the riskiest in the level 12 route
do
    local worst, wscore, wwhy = nil, -1, nil
    for _, st in ipairs(normal.steps) do
        local rec = st.quest > 0 and ns.Data.Get(st.quest)
        if rec then
            local sc, why = ns.Danger.Score(rec, 12)
            if sc > wscore then worst, wscore, wwhy = rec, sc, why end
        end
    end
    print(string.format("Riskiest quest in the level 12 route: %s, danger %d (%s)", worst and worst.name or "?", wscore, table.concat(wwhy or {}, "; ")))
end
-- Dungeon suggestions for a level 15 orc
player.level = 15
ns.State.RefreshAll()
ns.Data.Invalidate()
for i, sug in ipairs(ns.Dungeons.Suggest(15)) do
    if i > 3 then break end
    print(string.format("Dungeon: %s (%d-%d), %d quests doable, ~%dk XP", sug.d.name, sug.d.min, sug.d.max, #sug.quests, sug.xp / 1000))
end
-- Grind spot for a level 12 orc in hardcore
player.level = 12
ns.SetMode("hardcore")
ns.State.RefreshAll()
local gs = ns.Util.RunSync(function() return ns.Dungeons.GrindSpot(12, ns.Geo.PlayerPoint()) end)
print("Hardcore grind spot at 12: " .. (gs and string.format("%s (%d-%d)", gs.name, gs.min, gs.max) or "none"))
check(gs ~= nil, "grind spot found on real data")
ns.SetMode("normal")

-- Level 25 night elf druid, Alliance.
player.raceId, player.classId, player.faction, player.level = 4, 11, "Alliance", 25
playerMap, playerX, playerY = areaToUi[148] or 1439, 0.37, 0.44
run("Night elf druid, level 25 (Darkshore)")

-- Level 33 human hunter in Duskwood who skipped most low-level quests: good
-- quests locked behind grey prerequisites should come with their chain.
player.raceId, player.classId, player.faction, player.level = 1, 3, "Alliance", 33
playerMap, playerX, playerY = 1431, 0.74, 0.46
ns.profile.prereqChains = true
plan = run("Human hunter, level 33 (Duskwood), prerequisite chains")
local unlockSteps, okOrder = 0, true
local seen = {}
for i, s in ipairs(plan.steps) do
    if s.kind == "pickup" then
        seen[s.quest] = i
        if s.unlocks then unlockSteps = unlockSteps + 1 end
    end
end
for i, s in ipairs(plan.steps) do
    if s.kind == "pickup" and s.after then
        for q in pairs(s.after) do
            if seen[q] and seen[q] > i then okOrder = false end
        end
    end
end
print(string.format("  chains considered %d, in route %d, prerequisite pickups %d", plan.prereqChains, plan.prereqChosen, unlockSteps))
check(plan.prereqChains > 0, "level 33 finds grey prerequisite chains")
check(unlockSteps == 0 or plan.prereqChosen > 0, "prerequisite pickups come from chosen chains")
ns.profile.prereqMode = "worth"
local wplan = run("Human hunter, level 33 (Duskwood), only when faster")
print(string.format("  chains in route %d", wplan.prereqChosen))
ns.profile.prereqMode = "prefer"
check(okOrder, "every chain is picked up in order")
for i, s in ipairs(plan.steps) do
    if s.unlocks then print("    " .. ns.Planner.Describe(s)) end
end
for _, spot in ipairs({ { 1434, 0.38, 0.20, "Stranglethorn" }, { 1424, 0.51, 0.58, "Hillsbrad" }, { 1417, 0.46, 0.47, "Arathi" }, { 1436, 0.56, 0.47, "Westfall" } }) do
    playerMap, playerX, playerY = spot[1], spot[2], spot[3]
    player.level = spot[4] == "Westfall" and 24 or 33
    plan = run("Human hunter, level " .. player.level .. " (" .. spot[4] .. ")")
    print(string.format("  chains considered %d, in route %d", plan.prereqChains, plan.prereqChosen))
    for _, s in ipairs(plan.steps) do
        if s.unlocks then print("    " .. ns.Planner.Describe(s)) end
    end
end

-- Level 33 hunter whose pet is level 24, in Duskwood and in the Barrens.
for _, case in ipairs({ { 1, "Alliance", 1431, 0.74, 0.46, "Human hunter, Duskwood" }, { 2, "Horde", 1413, 0.52, 0.30, "Orc hunter, The Barrens" } }) do
    player.raceId, player.classId, player.faction, player.level, player.petLevel = case[1], 3, case[2], 33, 24
    playerMap, playerX, playerY = case[3], case[4], case[5]
    GetPetExperience = function() return 1000, 9000 end
    ns.char.petCatching = nil
    plan = run(case[6] .. ", level 33 with a level 24 pet")
    local first = plan.steps[1]
    check(first and first.kind == "petgrind", case[6] .. ": pet grind comes first")
    if first and first.spot then
        print(string.format("  pet band %d-%d, spot mobs %d-%d, %d kills to next pet level, about %d to level %d",
            first.spot.lo, first.spot.hi, first.spot.min, first.spot.max, first.spot.killsToLevel or -1, first.spot.kills or -1, first.petTarget))
        local slack = first.spot.quest and ns.profile.petQuestLevels or 0
        check(first.spot.min >= first.spot.lo - slack and first.spot.max <= first.spot.hi + slack,
            case[6] .. ": spot mobs are in the pet's range" .. (first.spot.quest and " (quest mobs within 2 levels)" or ""))
        check(first.spot.min > ns.State.GreyLimit(33), case[6] .. ": spot mobs give you XP")
    end
end
player.petLevel = nil
GetPetExperience = nil

-- Zone cleanup: level 33 human hunter who skipped Westfall.
player.raceId, player.classId, player.faction, player.level, player.petLevel = 1, 3, "Alliance", 33, nil
playerMap, playerX, playerY = 1436, 0.56, 0.47
for _, group in ipairs({ false, true }) do
    ns.profile.cleanupGroup = group
    ns.char.cleanup = { area = 40 }
    ns.Planner.plan = nil
    local cp = run("Westfall cleanup, level 33" .. (group and ", elite and dungeon on" or ""))
    local c = cp.cleanup
    local n = 0
    for _ in pairs(cp.quests) do n = n + 1 end
    print(string.format("  %d/%d done, %d in route, %d chains, %d later, %d elite/dungeon, %d blocked, %d over log limit",
        c.done, c.total, n, #c.chained, #c.later, #c.skipped, #c.blocked, cp.deferred or 0))
    for i = 1, math.min(6, #c.blocked) do print("    blocked: " .. c.blocked[i].name .. " (" .. c.blocked[i].why .. ")") end
    for i = 1, math.min(4, #c.skipped) do print("    skipped: " .. c.skipped[i].name .. " (" .. c.skipped[i].why .. ")") end
    for i = 1, math.min(5, #c.later) do print("    later: " .. c.later[i].name .. " (level " .. tostring(c.later[i].level) .. ")") end
    check(n > 10, "Westfall cleanup routes the zone's quests")
    local ok = true
    local seenPick = {}
    for _, st in ipairs(cp.steps) do
        if st.kind == "pickup" then seenPick[st.quest] = true
        elseif (st.kind == "turnin" or st.kind == "objective") and not seenPick[st.quest] and not ns.State.active[st.quest] then ok = false end
    end
    check(ok, "every cleanup quest is picked up before it is worked on")
end
ns.char.cleanup = nil
ns.profile.cleanupGroup = false

-- Samophlange Manual: the quest item is put together from pages that drop in the Barrens.
player.raceId, player.classId, player.faction, player.level, player.petLevel = 2, 3, "Horde", 20, nil
playerMap, playerX, playerY = 1413, 0.62, 0.38
log[3924] = { level = 19, objectives = { { finished = false, numFulfilled = 0, numRequired = 1, type = "item", text = "Samophlange Manual: 0/1" } } }
plan = run("Orc hunter, level 20, Samophlange Manual in the log")
local objAt, turnAt, objStep
for i, st in ipairs(plan.steps) do
    if st.quest == 3924 and st.kind == "objective" then objAt, objStep = i, st end
    if st.quest == 3924 and st.kind == "turnin" then turnAt = i end
end
print("  " .. (objStep and ns.Planner.Describe(objStep) or "no objective step"))
check(objAt and objStep.point and not objStep.anywhere, "Samophlange Manual gets a place to go (where its pages drop)")
check(objAt and turnAt and objAt < turnAt, "the manual is collected before the turn-in")
log[3924] = nil

-- Skyborne shaman partway through a Call of Water the quest data does not know:
-- the Horde chain's first quests must not be offered again.
player.raceId, player.classId, player.faction, player.level, player.petLevel = 96, 7, "Horde", 21, nil
completed = {}
log = { [999001] = { level = 23, title = "Call of Water", objectives = { { finished = false, numFulfilled = 2, numRequired = 3, type = "item" } } } }
ns.State.RefreshAll()
local offered = {}
for _, id in ipairs({ 1528, 1529, 2985, 2986, 1530 }) do
    local ok, why = ns.Filter.Check(id, 21)
    if ok then offered[#offered + 1] = id end
end
check(#offered == 0, "another version of Call of Water in the log: the chain's first quests are not offered (" .. table.concat(offered, ",") .. ")")
log = { [1528] = { level = 20, title = "Call of Water", objectives = {} } }
ns.State.RefreshAll()
check(ns.Filter.Check(1530, 21) or select(2, ns.Filter.Check(1530, 21)) ~= "another version of this chain is in your log",
    "the chain's own breadcrumb in the log does not block it")
log = {}
ns.State.RefreshAll()

-- Holiday quests listed at level 60 go by your level
do
    local r = ns.Data.Get(7022)
    check(r and r.scales and r.minLevel == 10, "Greatfather Winter is Here! scales from level 10")
    check(ns.Danger.Score(r, 34) < ns.Defer.ASK_AT, "and is not dangerous at 34")
end

-- Exploring Elwynn Forest from Goldshire, nothing uncovered yet
do
    playerMap, playerX, playerY = 1429, 0.42, 0.65
    C_MapExplorationInfo = { GetExploredMapTextures = function() return {} end }
    ns.char.explore = { map = 1429 }
    local t0 = os.clock()
    local plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local names = {}
    for i, st in ipairs(plan.steps) do names[i] = st.areaName or "?" end
    print(string.format("  Elwynn exploration (%d areas, %.2fs): %s", #plan.steps, os.clock() - t0, table.concat(names, " > ")))
    check(#plan.steps == plan.explore.total and #plan.steps >= 10, "every Elwynn area routed")
    check(plan.explore.warn == nil, "no danger warning for a level 34 in Elwynn")
    ns.char.explore = { map = 1419 }
    local bl = ns.Util.RunSync(function() return ns.Planner.Build() end)
    check(bl.explore.warn ~= nil, "Blasted Lands warns: " .. tostring(bl.explore.warn))
    ns.char.explore = nil
    C_MapExplorationInfo = nil
end

-- Level 8 hardcore Skyborne hunter on Zephras, from the report
player.raceId, player.classId, player.faction, player.level, player.petLevel = 96, 3, "Horde", 8, 8
ns.char.mode = "hardcore"
completed, log = {}, {}
for id, idx in pairs(ns.Data.index) do
  if idx.zone == 16593 and (idx.level or 1) <= 7 then completed[id] = true end
end
completed[92529] = nil; completed[92516] = nil; completed[93318] = nil; completed[93951] = nil
log = { [92529] = { level = 8, title = "Falaath Village", complete = true, objectives = {} },
        [93318] = { level = 9, title = "WANTED: Vulgara the Insatiable", objectives = { { finished = false, numFulfilled = 0, numRequired = 1, type = "item" } } },
        [92516] = { level = 9, title = "Hippogryph Harassment", objectives = { { finished = false, numFulfilled = 0, numRequired = 8, type = "monster" } } } }
playerMap = areaToUi[16593]; playerX, playerY = 0.43, 0.24
local plan = run("Hardcore Skyborne hunter, level 8, Zephras")
local off = {}
for _, s in ipairs(plan.steps) do
  if s.point and s.point.area and s.point.area ~= 16593 and s.quest > 0 then off[#off+1] = s.quest .. "@" .. s.point.area end
end
check(#off == 0, "hardcore Skyborne at 8 stays on Zephras Isle (off-island: " .. table.concat(off, " ") .. ")")
local hasFalaath, hasHippo = false, false
for _, s in ipairs(plan.steps) do
  if s.quest == 92529 and s.kind == "turnin" then hasFalaath = true end
  if s.quest == 92516 then hasHippo = true end
end
check(hasFalaath, "finished quest in the log is handed in even in hardcore")
check(hasHippo, "level 9 home-zone quest in the log is kept at level 8 in hardcore")
check(not ns.Filter.InHomeZone(ns.Data.Get(5481)), "Tirisfal is not a Skyborne home zone")
ns.char.mode = "normal"


-- Hardcore: Zephras Isle done at level 9, the quests left are off the island with no
-- known way there: grind nearby instead of the trip.
do
    player.raceId, player.classId, player.faction, player.level, player.petLevel = 96, 3, "Horde", 9, 9
    ns.char.mode = "hardcore"
    completed, log = {}, {}
    for id, idx in pairs(ns.Data.index) do
        if idx.zone == 16593 then completed[id] = true end
    end
    -- Also everything else picked up on the island (profession and camping quests).
    ns.State.RefreshAll()
    for id in pairs(ns.Data.index) do
        local rec = ns.Data.Get(id)
        if rec and rec.start and rec.start.area == 16593 then completed[id] = true end
    end
    playerMap = areaToUi[16593]; playerX, playerY = 0.43, 0.24
    local plan = run("Hardcore Skyborne hunter, level 9, Zephras done")
    local off, grind = {}, nil
    for _, s in ipairs(plan.steps) do
        if s.kind == "grind" then grind = s end
        if s.quest and s.quest > 0 and s.point and s.point.area ~= 16593 then off[#off + 1] = s.quest end
    end
    check(#off == 0 and plan.tooFar and plan.tooFar.count > 0, "far quests left out (" .. #off .. " off-island steps)")
    check(grind and grind.why and grind.why:find("zones away"), "grinds nearby instead, and says why: " .. tostring(grind and grind.action))
    -- With the limit off, the trip comes back.
    ns.profile.hardcoreMaxZones = 0
    local trip = run("Same, zone limit off")
    local anyOff = false
    for _, s in ipairs(trip.steps) do if s.quest and s.quest > 0 and s.point and s.point.area ~= 16593 then anyOff = true end end
    check(anyOff, "zone limit off: quests elsewhere are routed again")
    ns.profile.hardcoreMaxZones = 2
    -- Normal mode is not affected.
    ns.char.mode = "normal"
    local normal = run("Normal Skyborne hunter, level 9, Zephras done")
    check(not normal.tooFar, "normal mode never leaves quests out for distance")
end


-- Zones away, from Durotar
do
    local Geo = ns.Geo
    local from = Geo.FromUiMap(1411, 52, 44); from.map = 1411
    local function away(map) local p = Geo.FromUiMap(map, 50, 50); p.map = map; return ns.Planner.ZonesAway(from, p, 10) end
    check(away(1413) == 1 and away(1412) == 2 and away(1441) == 2, "Barrens 1 zone away, Mulgore and Thousand Needles 2")
    check(away(1420) == 1, "Tirisfal by zeppelin counts as 1 zone")
    check(away(1438) == nil, "no known Horde way to Teldrassil")
end

print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)

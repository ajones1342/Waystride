-- Offline tests: stub the WoW client and QuestieDB, load the addon, check the
-- filter, mode rules, scoring and planner. Run with: lua5.1 tests/run.lua

package.path = "./?.lua;" .. package.path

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
function UnitGUID() return nil end
function UnitName() return nil end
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
    GetMapInfo = function(id) return { name = "Map " .. id, mapID = id } end,
}

local player = { level = 10, raceId = 8, classId = 3, faction = "Horde" }
local log = {}           -- questId -> { complete, objectives }
local completed = {}

function UnitRace() return "Troll", "Troll", player.raceId end
function UnitClass() if player.classId == 1 then return "Warrior", "WARRIOR", 1 end return "Hunter", "HUNTER", player.classId end
function UnitFactionGroup() return player.faction end
function UnitLevel(u) if u == "pet" then return player.petLevel or player.level end return player.level end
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

-- QuestieDB stub ------------------------------------------------------------------
-- Zone 14 (Durotar) <-> uiMap 1411.
local quests = {
    [1] = { name = "Boar Trouble", questLevel = 8, requiredLevel = 6, startedBy = { { 100 } }, finishedBy = { { 100 } },
            objectives = { { { 200, "Boar" } } }, objectivesText = { "Kill 6 Boars." }, childQuests = { 3 } },
    [2] = { name = "Elite Brute", questLevel = 10, requiredLevel = 8, startedBy = { { 101 } }, finishedBy = { { 101 } },
            objectives = { { { 201, "Brute" } } }, objectivesText = { "Kill 1 Brute." } },
    [3] = { name = "Boar Trouble II", questLevel = 9, requiredLevel = 7, startedBy = { { 100 } }, finishedBy = { { 100 } },
            preQuestSingle = { 1 }, objectives = { { { 200, "Boar" } } }, objectivesText = { "Kill 10 Boars." } },
    [4] = { name = "Alliance Only", questLevel = 10, requiredLevel = 5, requiredRaces = 1, startedBy = { { 100 } }, finishedBy = { { 100 } } },
    [5] = { name = "Grey Errand", questLevel = 3, requiredLevel = 1, startedBy = { { 100 } }, finishedBy = { { 100 } } },
    [6] = { name = "Taming the Beast", questLevel = 10, requiredLevel = 10, requiredClasses = 4, startedBy = { { 102 } }, finishedBy = { { 102 } },
            objectives = { { { 200, "Boar" } } }, objectivesText = { "Tame a boar." } },
    [7] = { name = "Over Your Head", questLevel = 12, requiredLevel = 9, startedBy = { { 100 } }, finishedBy = { { 100 } },
            objectives = { { { 203, "Scorpid" } } }, objectivesText = { "Kill 8 Scorpids." } },
    [9] = { name = "A Strange Note", questLevel = 9, requiredLevel = 5, startedBy = { nil, nil, { 901 } }, finishedBy = { { 100 } },
            objectivesText = { "Bring the note to Gornek." } },
    [10] = { name = "Word to Mulgore", questLevel = 10, requiredLevel = 8, startedBy = { { 100 } }, finishedBy = { { 104 } },
            preQuestSingle = { 1 }, objectivesText = { "Speak with Hamuul." } },
    [11] = { name = "Plainstrider Hunt", questLevel = 10, requiredLevel = 8, startedBy = { { 104 } }, finishedBy = { { 104 } },
            objectives = { { { 204, "Plainstrider" } } }, objectivesText = { "Kill 8 Plainstriders." } },
    [12] = { name = "Deep in the Cave", questLevel = 11, requiredLevel = 8, startedBy = { { 101 } }, finishedBy = { { 101 } },
            zoneOrSort = 718, objectives = { { { 201, "Brute" } } }, objectivesText = { "Kill 1 Brute." } },
    [13] = { name = "Escort the Peon", questLevel = 9, requiredLevel = 7, startedBy = { { 100 } }, finishedBy = { { 100 } },
            triggerEnd = { "Escort the peon to safety", { [14] = { { 55, 50 } } } }, objectivesText = { "Escort the peon." } },
    [14] = { name = "Battle for the Gulch", questLevel = 10, requiredLevel = 8, startedBy = { { 305 } }, finishedBy = { { 305 } },
            objectivesText = { "Win a battle." } },
    [8] = { name = "Tusks", questLevel = 9, requiredLevel = 7, startedBy = { { 100 } }, finishedBy = { { 100 } },
            objectives = { nil, nil, { { 900, "Tusk" } } }, objectivesText = { "Collect 5 Tusks." } },
    [40] = { name = "Old Errand", questLevel = 3, requiredLevel = 1, startedBy = { { 100 } }, finishedBy = { { 100 } },
            objectivesText = { "Speak with Gornek." } },
    [41] = { name = "The Follow Up", questLevel = 10, requiredLevel = 8, startedBy = { { 100 } }, finishedBy = { { 100 } },
            preQuestSingle = { 40 }, objectives = { { { 200, "Boar" } } }, objectivesText = { "Kill 5 Boars." } },
    [42] = { name = "Wrong Door", questLevel = 3, requiredLevel = 1, requiredRaces = 1, startedBy = { { 100 } }, finishedBy = { { 100 } } },
    [43] = { name = "Locked Away", questLevel = 10, requiredLevel = 8, startedBy = { { 100 } }, finishedBy = { { 100 } },
            preQuestSingle = { 42 }, objectivesText = { "Talk." } },
}
local npcs = {
    [100] = { friendlyToFaction = "H", zoneID = 14, name = "Gornek", spawns = { [14] = { { 52, 52 } } }, rank = 0, maxLevel = 12 },
    [101] = { spawns = { [14] = { { 20, 80 } } }, rank = 0, maxLevel = 12 },
    [102] = { spawns = { [14] = { { 48, 50 } } }, rank = 0, maxLevel = 12 },
    [104] = { friendlyToFaction = "H", zoneID = 14, name = "Hamuul", spawns = { [215] = { { 40, 40 } } }, rank = 0, maxLevel = 12 },
    [204] = { spawns = { [215] = { { 45, 45 } } }, rank = 0, maxLevel = 9 },
    [310] = { name = "Krunn", subName = "Mining Trainer", friendlyToFaction = "H", npcFlags = 16, zoneID = 14, spawns = { [14] = { { 53, 50 } } }, rank = 0, maxLevel = 30 },
    [311] = { name = "Rawrk", subName = "First Aid Trainer", friendlyToFaction = "H", npcFlags = 16, zoneID = 14, spawns = { [14] = { { 54, 42 } } }, rank = 0, maxLevel = 30 },
    [312] = { name = "Zargh", subName = "Food & Drink", friendlyToFaction = "H", npcFlags = 4, zoneID = 14, spawns = { [14] = { { 51, 44 } } }, rank = 0, maxLevel = 30 },
    [313] = { name = "Yelmak", subName = "Expert Alchemist", friendlyToFaction = "H", npcFlags = 16, zoneID = 14, spawns = { [14] = { { 55, 45 } } }, rank = 0, maxLevel = 30 },
    [314] = { name = "Miao'zan", subName = "Journeyman Alchemist", friendlyToFaction = "H", npcFlags = 16, zoneID = 14, spawns = { [14] = { { 56, 44 } } }, rank = 0, maxLevel = 30 },
    [305] = { name = "Warsong Recruiter", friendlyToFaction = "H", zoneID = 3277, spawns = { [3277] = { { 50, 50 } } }, rank = 0, maxLevel = 30 },
    [300] = { name = "Grumbo", spawns = { [14] = { { 51, 53 } } }, rank = 0, maxLevel = 30, minLevel = 30, friendlyToFaction = "AH", npcFlags = 4 + 16384, zoneID = 14 },
    [397] = { name = "Burok", subName = "Wind Rider Master", spawns = { [14] = { { 52.2, 43 } } }, rank = 0, maxLevel = 30, minLevel = 30, friendlyToFaction = "H", npcFlags = 8, zoneID = 14 },
    [398] = { name = "Gryph", subName = "Gryphon Master", spawns = { [14] = { { 52.1, 43 } } }, rank = 0, maxLevel = 30, minLevel = 30, friendlyToFaction = "A", npcFlags = 8, zoneID = 14 },
    [301] = { name = "Innkeeper Grosk", spawns = { [14] = { { 52, 41 } } }, rank = 0, maxLevel = 30, minLevel = 30, friendlyToFaction = "H", npcFlags = 128, zoneID = 14 },
    [302] = { name = "Dustwind Harpy", spawns = { [14] = { { 60, 60 }, { 61, 60 }, { 60, 61 }, { 62, 61 }, { 61, 62 }, { 63, 60 }, { 62, 63 } } },
              rank = 0, minLevel = 8, maxLevel = 9, zoneID = 14 },
    [303] = { name = "Elite Ogre", spawns = { [14] = { { 56, 55 } } }, rank = 1, minLevel = 12, maxLevel = 12, zoneID = 14 },
    [200] = { zoneID = 14, minLevel = 7, spawns = { [14] = { { 56, 56 }, { 57, 55 }, { 58, 57 } } }, rank = 0, maxLevel = 8 },
    [201] = { spawns = { [14] = { { 22, 82 } } }, rank = 1, maxLevel = 11 },
    [202] = { name = "Bristleback", spawns = { [14] = { { 60, 40 } } }, rank = 0, maxLevel = 9 },
    [203] = { spawns = { [14] = { { 70, 70 } } }, rank = 0, maxLevel = 13 },
}
local items = { [900] = { name = "Tusk", npcDrops = { 202 } }, [901] = { name = "Strange Note" },
                [16072] = { name = "Expert Cookbook", vendors = { 100 } } }
local bags = {}
C_Item = { GetItemCount = function(id) return bags[id] or 0 end }
Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
local xp = { [10] = { 10, 900 }, [11] = { 10, 950 }, [1] = { 8, 600 }, [2] = { 10, 900 }, [3] = { 9, 700 }, [5] = { 3, 100 }, [6] = { 10, 800 }, [7] = { 12, 1100 }, [8] = { 9, 650 } }

local function entity(rows)
    local e = {}
    setmetatable(e, { __index = function(_, field)
        return function(id)
            local r = rows[id]
            if not r then return nil end
            local v = r[field]
            if v == nil and (field == "startedBy" or field == "finishedBy" or field == "objectives") then return {} end
            if v == nil and (field == "requiredLevel" or field == "questLevel" or field == "requiredRaces"
                or field == "requiredClasses" or field == "requiredMaxLevel" or field == "rank" or field == "minLevel"
                or field == "maxLevel" or field == "nextQuestInChain" or field == "parentQuest"
                or field == "breadcrumbForQuestId" or field == "requiredSpell" or field == "sourceItemId") then return 0 end
            return v
        end
    end })
    e.GetAll = function(id, keys)
        if not rows[id] then return nil end
        local out = { n = #keys }
        for i, k in ipairs(keys) do out[i] = e[k](id) end
        return out
    end
    e.GetAllIds = function()
        local ids = {}
        for id in pairs(rows) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end
    return e
end

local Lib = {
    Quest = entity(quests), Npc = entity(npcs), Item = entity(items),
    Object = entity({ [500] = { name = "Herb Pile", spawns = { [14] = { { 51, 50 }, { 80, 80 } } } } }),
    Enum = { raceMaskById = { [1] = 1, [2] = 2, [8] = 128, [96] = 8589934592 },
             classKeys = { HUNTER = 4, ALL_CLASSES = 1503 },
             npcFlags = { VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, INNKEEPER = 128, REPAIR = 16384 } },
    Support = { Get = function(name)
        if name == "ZoneDB" then
            return { private = { areaIdToUiMapId = "return { [14] = 1411, [215] = 1412, [3277] = 1460 }", uiMapIdToAreaId = "return { [1411] = 14, [1412] = 215 }",
                                 dungeons = { [718] = {} } } }
        elseif name == "QuestXP" then
            return { db = xp }
        end
    end },
}
function GetLibQuestieDB() return Lib end

-- Load the addon ------------------------------------------------------------------
local ns = {}
local files = { "Core", "Util", "Geo", "Data/TravelData", "Data/Holidays", "Data/Explore", "State", "Harvester", "Data", "NpcIndex", "Holiday", "Filter", "Score", "Danger", "Threat", "Defer", "Learn", "Stall", "Group", "Gear", "Rewards", "Graph", "Dungeons", "Legacy", "Professions", "Supplies", "Shopping", "Services", "Hearth", "Session", "LevelUp", "Death", "Gather", "Fishing", "OnTheWay", "Pet", "Cleanup", "Explore", "Focus", "Completionist", "MainQuests", "Party", "Planner", "Travel", "SPF", "Navigation", "UI", "KillsPanel", "GearPanel", "GearFinder", "FinderPanel", "Farm", "FarmPanel", "Taming", "LogCleanup", "Pace", "PacePanel", "AutoQuest", "Offered", "ItemButton", "TargetButton", "Sounds", "MapPins", "Panels", "Share", "Addons", "Settings", "Commands" }
for _, f in ipairs(files) do
    local chunk = assert(loadfile(f .. ".lua"))
    chunk("Waystride", ns)
end

ns.Fire("ADDON_LOADED", "Waystride")
-- Init without the async index; build it synchronously for tests.
ns.Geo.Init()
ns.Data.Init()
ns.State.RefreshAll()
ns.Util.RunSync(ns.Data.BuildIndexAsync)

-- Assertions ----------------------------------------------------------------------
local failures, passes = 0, 0
local function check(cond, msg)
    if cond then passes = passes + 1 else failures = failures + 1; print("FAIL: " .. msg) end
end

local function candidateIds(level)
    local set = {}
    for _, rec in ipairs(ns.Util.RunSync(function() return ns.Filter.Candidates(level) end)) do set[rec.id] = true end
    return set
end

local function refresh()
    ns.State.RefreshAll()
    ns.Data.Invalidate()
end

-- Normal mode
local c = candidateIds(10)
check(c[1], "normal: quest 1 available")
check(c[2], "normal: elite quest allowed by default")
check(not c[3], "normal: quest 3 blocked by prerequisite")
check(not c[4], "normal: alliance-only quest excluded for troll")
check(not c[5], "normal: grey quest excluded")
check(c[6], "normal: hunter class quest included")
check(c[7], "normal: level 12 quest allowed (2 above)")
check(ns.Data.Get(6).classQuest, "quest 6 detected as class quest")
check(ns.Data.Get(2).elite, "quest 2 detected as elite")

-- Skyborne mask above 32 bits
check(ns.Util.MaskHas(8589934592 + 128, 8589934592), "mask test handles bit 33")
check(not ns.Util.MaskHas(128, 8589934592), "mask test rejects missing bit 33")

-- Scoring
local x1 = ns.Score.XP(ns.Data.Get(1), 10)
check(x1 == 600, "quest 1 (2 levels below) keeps full XP, got " .. tostring(x1))
check(ns.Score.AdjustXP(1000, 3, 10) == 600, "7 levels below gives 60%")
check(ns.Score.AdjustXP(1000, 1, 20) == 500, "floor of 50% on Forever")
check(ns.Score.ChainValue(ns.Data.Get(1), 10) > 0, "quest 1 gets chain value from quest 3")
check(ns.Data.Get(1).objectives[1].need == 6, "objective count parsed from text")

-- Hardcore mode
ns.SetMode("hardcore")
c = candidateIds(10)
check(c[1], "hardcore: quest 1 (level 8, lead 2) allowed")
check(not c[2], "hardcore: elite quest excluded")
check(not c[6], "hardcore: level 10 quest excluded at level 10")
check(not c[7], "hardcore: level 12 quest excluded")

-- Hardcore below the free level: the lead is skipped, elites still excluded
player.level = 6
refresh()
check(ns.Filter.ModeCheck({ level = 6, objectives = {} }, 6), "hardcore level 6: same-level quest allowed")
check(ns.Filter.ModeCheck({ level = 8, objectives = { { mobLevel = 7 } } }, 6), "hardcore level 6: quest 2 above allowed")
check(not ns.Filter.ModeCheck({ level = 9, objectives = {} }, 6), "hardcore level 6: quest 3 above still blocked")
check(not ns.Filter.ModeCheck({ level = 5, elite = true, objectives = {} }, 6), "hardcore level 6: elite still blocked")
check(not ns.Filter.ModeCheck({ level = 7, objectives = {} }, 7), "hardcore level 7: lead applies again")
ns.profile.hardcoreFreeLevel = 0
check(not ns.Filter.ModeCheck({ level = 6, objectives = {} }, 6), "hcfree 0 restores the lead at level 6")
ns.profile.hardcoreFreeLevel = 6
player.level = 10
refresh()

-- Quest in the log that is unsafe in hardcore is dropped
log[8] = { level = 9, complete = false, objectives = { { finished = false, numFulfilled = 2, numRequired = 5, type = "item", text = "Tusk: 2/5" } } }
refresh()
c = candidateIds(10)
check(not c[8], "hardcore: unsafe quest in log is excluded")

-- Planner in normal mode
ns.SetMode("normal")
refresh()
local plan = ns.Util.RunSync(ns.Planner.Build)
check(#plan.steps > 0, "normal: plan has steps")
local seen, order = {}, {}
for i, s in ipairs(plan.steps) do
    seen[s.quest] = seen[s.quest] or {}
    seen[s.quest][s.kind] = i
end
for q, kinds in pairs(seen) do
    if kinds.pickup and kinds.turnin then check(kinds.pickup < kinds.turnin, "pickup before turn-in for quest " .. q) end
    if kinds.objective and kinds.turnin then check(kinds.objective < kinds.turnin, "objective before turn-in for quest " .. q) end
    if kinds.pickup and kinds.objective then check(kinds.pickup < kinds.objective, "pickup before objective for quest " .. q) end
end
check(seen[3] and seen[1] and seen[3].pickup > seen[1].turnin, "follow-up quest 3 is unlocked and picked up after quest 1 is turned in")
check(seen[8] and not seen[8].pickup and seen[8].turnin, "active quest 8 has no pickup but has a turn-in")
check(plan.seconds <= ns.profile.horizonMinutes * 60 + 3600, "plan duration sane: " .. plan.seconds)
local remaining = nil
for _, s in ipairs(plan.steps) do if s.quest == 8 and s.kind == "objective" then remaining = s.left end end
check(remaining == 3, "active quest 8 uses live remaining count, got " .. tostring(remaining))

local labels = {}
for _, st in ipairs(plan.steps) do labels[#labels + 1] = ns.Planner.Describe(st) end
local joined = table.concat(labels, "\n")
check(joined:find("Accept: Boar Trouble from Gornek", 1, true), "pickup names the quest giver")
check(joined:find("Turn in: Boar Trouble to Gornek", 1, true), "turn-in names the NPC")
check(joined:find("Collect Tusk from Bristleback", 1, true), "item objective names the mob that drops it")
ns.Planner.plan = plan
ns.UI.Refresh()
ns.Settings.Toggle()
check(not seen[9], "item-started quest skipped while the item is not in bags")
bags[901] = 1
refresh()
local planItem = ns.Util.RunSync(ns.Planner.Build)
local itemStep
for _, st in ipairs(planItem.steps) do if st.quest == 9 and st.kind == "pickup" then itemStep = st end end
check(itemStep and itemStep.anywhere, "item-started quest planned once the item is in bags")
check(itemStep and ns.Planner.Describe(itemStep) == "Accept: A Strange Note (use Strange Note)", "item pickup label: " .. tostring(itemStep and ns.Planner.Describe(itemStep)))
bags[901] = nil
refresh()

print("Plan:")
for i, s in ipairs(plan.steps) do
    print(string.format("  %2d. %-40s work %4ds", i, ns.Planner.Describe(s), s.work))
end
print(string.format("  %d candidates, %.1f min, %d xp", plan.candidates, plan.seconds / 60, plan.xp))

-- Other zones: a chain follow-up in Mulgore is unlocked and routed after quest 1
check(seen[10] and seen[1] and seen[10].pickup > seen[1].turnin, "cross-zone follow-up 10 routed after quest 1")
check(c[11] or candidateIds(10)[11], "quest in another zone is a candidate")

-- Flight choice at an open flight map
Enum = { FlightPathState = { Current = 0, Reachable = 1, Unreachable = 2 } }
local nodes = {
    { nodeID = 1, slotIndex = 1, name = "Razor Hill", state = 0, position = CreateVector2D(0.50, 0.50) },
    { nodeID = 2, slotIndex = 2, name = "Bloodhoof", state = 1, position = CreateVector2D(1.40, 0.40) },
    { nodeID = 3, slotIndex = 3, name = "Nowhere", state = 2, position = CreateVector2D(0.10, 0.10) },
}
local here = ns.Geo.FromUiMap(1411, 50, 51)
local dest = ns.Geo.FromArea(215, 40, 40)
local pick = ns.FlightPick and nil
pick = ns.Travel.ChooseFlight(nodes, 1411, here, dest, 10)
check(pick and pick.name == "Bloodhoof", "flight to the node nearest the next step")
local near = ns.Geo.FromUiMap(1411, 52, 52)
check(ns.Travel.ChooseFlight(nodes, 1411, here, near, 10) == nil, "no flight when the step is close")

-- Arrow goes to the flight master first when flying is faster
ns.char.taxi = { [1] = ns.Geo.FromUiMap(1411, 52, 30), [2] = ns.Geo.FromUiMap(1412, 40, 40) }
ns.char.taxi[1].name, ns.char.taxi[2].name = "Razor Hill", "Bloodhoof"
ns.char.taxi[1].zoneMap, ns.char.taxi[2].zoneMap = 1411, 1412
ns.Graph.Invalidate()
local farStep = { quest = 11, kind = "pickup", point = dest, work = 5 }
local point, title = ns.Travel.ArrowTarget(farStep)
check(point == ns.char.taxi[1], "arrow points to the flight master first, got " .. tostring(title))
check(ns.Travel.LegText(farStep) == "Fly to Bloodhoof", "travel line: " .. tostring(ns.Travel.LegText(farStep)))
-- Opening the flight map takes the planned flight
do
    local took
    C_TaxiMap = { GetAllTaxiNodes = function() return nodes end }
    GetTaxiMapID = function() return 1411 end
    TakeTaxiNode = function(slot) took = slot end
    local savedPlan = ns.Planner.plan
    ns.Planner.plan = { steps = { farStep }, quests = {}, seconds = 0, xp = 0 }
    local errsBefore = #(WaystrideDB.errors or {})
    ns.Fire("TAXIMAP_OPENED")
    check(took == 2, "auto flight takes the flight to Bloodhoof (took " .. tostring(took) .. ")")
    check(#(WaystrideDB.errors or {}) == errsBefore, "auto flight reports no error")
    ns.Planner.plan = savedPlan
    C_TaxiMap, GetTaxiMapID, TakeTaxiNode = nil, nil, nil
end
ns.char.taxi = nil
ns.Graph.Invalidate()

-- Log cap: with a cap of 1 and quest 8 already in the log, nothing new can be picked up
-- until 8 is turned in.
ns.State.logCap = 1
local plan2 = ns.Util.RunSync(ns.Planner.Build)
ns.State.logCap = 20
local open, maxOpen = ns.State.activeCount, ns.State.activeCount
for _, s in ipairs(plan2.steps) do
    if s.kind == "pickup" then open = open + 1 elseif s.kind == "turnin" then open = open - 1 end
    if open > maxOpen then maxOpen = open end
end
check(maxOpen <= 1, "log cap respected, peak " .. maxOpen)

-- Hardcore with nothing safe: reports an unlock level
log = {}
for id in pairs(quests) do completed[id] = true end
completed[7] = nil
ns.SetMode("hardcore")
refresh()
local plan3 = ns.Util.RunSync(ns.Planner.Build)
check(plan3.questSteps == 0, "hardcore: no quest steps when only quest 7 remains")
check(plan3.unlockLevel == 14, "hardcore: unlock level 14 for a level 12 quest with lead 2, got " .. tostring(plan3.unlockLevel))

-- Harvested-only quest shows up for the right faction
completed = {}
ns.SetMode("normal")

ns.harvest.quests = { [90001] = { title = "Skyborne Errand", level = 10, minLevel = 9, factions = { Horde = true },
    giver = { map = 1411, mx = 51, my = 51, area = 14, npc = 555 } } }
ns.Data.AddHarvestOnlyToIndex()
refresh()
c = candidateIds(10)
check(c[90001], "harvest-only quest is a candidate for Horde")
player.faction = "Alliance"
refresh()
c = candidateIds(10)
check(not c[90001], "harvest-only quest hidden from Alliance")

ns.HandleCommand("status")
-- Travel graph -------------------------------------------------------------------
player.faction = "Horde"
ns.State.RefreshPlayer()
ns.Graph.Invalidate()
local duro = ns.Geo.FromUiMap(1411, 50, 50)
local mulg = ns.Geo.FromUiMap(1412, 50, 50)
local tirisfal = ns.Geo.FromUiMap(1420, 60, 60)
local straight = ns.Geo.Distance(duro, mulg) / ns.Geo.GroundSpeed(10)
local viaPasses = ns.Graph.Cost(duro, mulg, 10)
check(viaPasses < math.huge and viaPasses >= straight, "Durotar to Mulgore goes through zone crossings")
-- Rides: with a small made-up dataset, so only the zeppelin connects the zones.
local realData = ns.TravelData
ns.TravelData = { crossings = {}, zones = {
    [1411] = { "Durotar", 1414, 1411, { { 1420, "zeppelin", 50.5, 12.7, 2 } } },
    [1420] = { "Tirisfal Glades", 1415, 1416, { { 1411, "zeppelin", 60.6, 58.9, 2 } } },
} }
ns.Graph.Invalidate()
local hops = ns.Graph.Path(duro, tirisfal, 10)
local kinds = {}
for _, h in ipairs(hops) do kinds[#kinds + 1] = h.kind end
check(table.concat(kinds, ",") == "walk,zeppelin", "Horde route to Tirisfal takes the zeppelin: " .. table.concat(kinds, ","))
check((ns.Travel.LegText({ quest = 1, kind = "pickup", point = tirisfal, work = 5 }) or ""):find("Zeppelin to Tirisfal Glades"), "travel line names the zeppelin")
player.faction = "Alliance"; ns.State.RefreshPlayer(); ns.Graph.Invalidate()
check(#ns.Graph.Path(duro, tirisfal, 10) == 0, "Alliance never takes the Horde zeppelin")
player.faction = "Horde"; ns.State.RefreshPlayer()
ns.TravelData = realData
ns.Graph.Invalidate()

-- Hearthstone
ns.char.hearth = { map = 1412, mx = 50, my = 51, name = "Bloodhoof Village" }
ns.Graph.Invalidate()
C_Item.GetItemCount = function(id) if id == 6948 then return 1 end return bags[id] or 0 end
C_Container = { GetItemCooldown = function() return 0, 0, 1 end }
check(ns.Graph.HearthReady(), "hearthstone ready")
local withHearth = ns.Graph.Cost(duro, mulg, 10, true)
check(withHearth < viaPasses, "hearthstone shortens the first leg: " .. math.floor(withHearth) .. " < " .. math.floor(viaPasses))
local farStep2 = { quest = 11, kind = "pickup", point = mulg, work = 5 }
C_Map.GetPlayerMapPosition = function() return CreateVector2D(0.50, 0.50) end
check((ns.Travel.LegText(farStep2) or ""):find("Hearthstone"), "travel line mentions the Hearthstone: " .. tostring(ns.Travel.LegText(farStep2)))
ns.char.hearth = nil
C_Map.GetPlayerMapPosition = function() return CreateVector2D(0.50, 0.52) end
ns.Graph.Invalidate()

-- Stable routing ------------------------------------------------------------------
ns.SetMode("normal")
log = {}
completed = {}
refresh()
-- (Class chain focus would put quest 6's pickup back in front, since the test
-- only drops the step without accepting the quest.)
ns.profile.classChainFocus = false
ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local before = {}
for i, st in ipairs(ns.Planner.plan.steps) do before[i] = st.quest .. st.kind .. (st.index or "") end
table.remove(ns.Planner.plan.steps, 1)   -- as if the first step was done
local after = ns.Util.RunSync(function() return ns.Planner.Build({ keep = true }) end)
local same = true
-- The dropped quest was never accepted: its giver is taken along in the first pass.
local others = {}
for _, st in ipairs(after.steps) do if st.quest ~= 6 then others[#others + 1] = st end end
for i = 2, math.min(#before, 6) do
    local st = others[i - 1]
    if not st or (st.quest .. st.kind .. (st.index or "")) ~= before[i] then same = false end
end
check(same, "keeping the route preserves the order of the remaining steps")

-- Hubs: accepts and turn-ins close together, in the shortest order
do
    local P = ns.Planner
    local o = ns.Geo.FromArea(14, 50, 50)
    local function at(x, y) return { c = o.c, x = o.x + x, y = o.y + y, map = o.map, area = o.area, mx = 50, my = 50 } end
    local function stop(q, kind, x, y, after) return { quest = q, kind = kind, point = at(x, y), work = 5, after = after } end
    local function tidied(steps, cap)
        ns.Util.RunSync(function() P.TidyHubs(steps, at(0, 0), 10, cap or 40) end)
        local t = {}
        for i, st in ipairs(steps) do t[i] = (st.kind == "pickup" and "+" or st.kind == "turnin" and "-" or "o") .. st.quest end
        return table.concat(t, " ")
    end
    local realTimed = ns.State.IsTimed
    ns.State.IsTimed = function(q) return q == 9001 end
    local r = tidied({ stop(8001, "pickup", 100, 0), stop(8002, "pickup", 20, 0), stop(8003, "pickup", 80, 0), stop(8004, "pickup", 40, 0) })
    check(r == "+8002 +8004 +8003 +8001", "hubs: no zigzag, got " .. r)
    r = tidied({ stop(8001, "pickup", -60, 0), stop(8002, "pickup", 100, 0), stop(8001, "objective", -900, 0) })
    check(r == "+8002 +8001 o8001", "hubs: ends on the side you leave from, got " .. r)
    r = tidied({ stop(8001, "turnin", 100, 0), stop(8002, "pickup", 20, 0, { [8001] = true }), stop(8003, "pickup", 60, 0) })
    check(r:find("%-8001.*%+8002"), "hubs: a follow-up waits for its turn-in, got " .. r)
    r = tidied({ stop(8001, "pickup", 20, 0), stop(8001, "objective", 900, 0), stop(8001, "turnin", 20, 0), stop(8002, "pickup", 40, 0) })
    check(r == "+8001 +8002 o8001 -8001", "hubs: takes the quest giver next door along, got " .. r)
    r = tidied({ stop(8001, "pickup", 20, 0), stop(8001, "objective", 900, 0), stop(8001, "turnin", 20, 0), stop(8002, "pickup", 40, 0, { [8001] = true }) })
    check(r == "+8001 o8001 -8001 +8002", "hubs: not one that is still locked, got " .. r)
    r = tidied({ stop(8001, "pickup", 20, 0), stop(8001, "objective", 900, 0), stop(8001, "turnin", 20, 0), stop(8002, "pickup", 40, 0) }, ns.State.activeCount + 1)
    check(r == "+8001 o8001 -8001 +8002", "hubs: not with a full quest log, got " .. r)
    r = tidied({ stop(8001, "pickup", 100, 0), stop(9001, "pickup", 20, 0), stop(9001, "turnin", 100, 0), stop(8002, "pickup", 40, 0) })
    check(r:find("%+9001 %-9001"), "hubs: a timed quest stays together, got " .. r)
    r = tidied({ stop(8001, "pickup", 24, 0), stop(8002, "pickup", 20, 0) })
    check(r == "+8001 +8002", "hubs: a few yards do not reshuffle the route, got " .. r)
    ns.State.IsTimed = realTimed
end
ns.profile.classChainFocus = true
-- With focus on, the class quest leads the route
do
    local fplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local first = fplan.steps[1] and ns.Data.Get(fplan.steps[1].quest)
    check(first and first.classQuest, "class chain focus puts the class quest first")
end

-- Turn-in run ---------------------------------------------------------------------
log[1] = { level = 8, complete = true, objectives = {} }
log[7] = { level = 12, complete = true, objectives = {} }
log[8] = { level = 9, complete = false, objectives = { { finished = false, numFulfilled = 0, numRequired = 5 } } }
refresh()
ns.Planner.turnIn = true
local tplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
ns.Planner.turnIn = false
local onlyTurnins, n = true, 0
for _, st in ipairs(tplan.steps) do n = n + 1; if st.kind ~= "turnin" or st.quest == 8 then onlyTurnins = false end end
check(tplan.turnIn and n == 2 and onlyTurnins, "turn-in run hands in only the completed quests")

-- Shortest Path Forever bridge ------------------------------------------------------
local sent
ShortestPathForever = { API = { version = 2, minor = 18,
    NavigateRoute = function(owner, stops) sent = { owner = owner, stops = stops } return true end,
    Cancel = function() return true end,
    Estimate = function() return 95 end,
} }
ns.profile.arrow = "auto"
check(ns.Nav.Provider() == "spf", "auto navigation prefers Shortest Path Forever")
local splan = ns.Util.RunSync(function() return ns.Planner.Build() end)
ns.Planner.plan = splan
ns.SPF.lastKey = nil
ns.Nav.Refresh(splan)
check(sent and sent.owner == "Waystride" and #sent.stops >= 1, "steps handed to Shortest Path")
local allHeld, hasHandin = true, false
for _, st in ipairs(sent and sent.stops or {}) do
    if not st.hold then allHeld = false end
    if st.handins then hasHandin = true end
    check(st.x > 0 and st.x <= 1 and st.y > 0 and st.y <= 1, "stop coordinates are 0-1")
end
check(allHeld, "every stop is held until Waystride moves on")
check(ns.SPF.Estimate(splan.steps[1].point) == 95, "travel time comes from Shortest Path")
local count1 = sent
ns.Nav.Refresh(splan)
check(sent == count1, "the same stops are not sent twice")
ShortestPathForever = nil
ns.SPF.lastKey = nil

-- Quest item button -------------------------------------------------------------------
C_QuestLog.GetLogIndexForQuestID = function(id) return id == 8 and 3 or nil end
function GetQuestLogSpecialItemInfo(i) if i == 3 then return "|Hitem:12345:|h[Tusk Kit]|h", 134400, 1 end end
WaystrideFrame = setmetatable({ IsShown = function() return true end, GetLeft = function() return 900 end,
    GetTop = function() return 600 end, GetEffectiveScale = function() return 1 end }, frameMeta)
UIParent.GetEffectiveScale = function() return 1 end
ns.Planner.plan = { steps = { { quest = 8, kind = "objective", index = 1 } }, quests = {} }
ns.ItemButton.Update()
check(WaystrideItemButton == nil or true, "item button updated without error")

-- Kill XP ---------------------------------------------------------------------------
check(ns.Score.KillXP(10, 10) == 95, "kill XP for a same-level mob is level*5+45, got " .. ns.Score.KillXP(10, 10))
check(ns.Score.KillXP(2, 10) == 0, "grey mobs give no XP")
check(ns.Score.KillXP(12, 10) > 95, "higher mobs give more")
GetXPExhaustion = function() return 100000 end
local plain = ns.Score.KillValue(ns.Data.Get(1), 10)
GetXPExhaustion = function() return nil end
check(plain > ns.Score.KillValue(ns.Data.Get(1), 10), "rested XP raises kill value")

-- NPC index, danger, grind, services ----------------------------------------------------
player.faction = "Horde"; player.level = 10
log = {}; completed = {}
ns.SetMode("normal")
refresh()
ns.Util.RunSync(ns.NpcIndex.BuildAsync)
check(ns.NpcIndex.ready and #ns.NpcIndex.byZone[14].elite == 1, "elite indexed")
check(#ns.NpcIndex.byZone[14].service >= 2, "vendor and innkeeper indexed as services")
local esc = ns.Data.Get(13)
check(ns.Danger.IsKillerType(esc), "escort quests are flagged as risky")
local s13 = ns.Danger.Score(esc, 10)
check(s13 >= 20, "escort danger at least 20, got " .. s13)
local s1 = ns.Danger.Score(ns.Data.Get(1), 10)
check(s1 >= 15, "elite next to the boar camp raises danger, got " .. s1)
ns.harvest.danger = { [1] = { near = 2 } }
ns.Danger.Invalidate()
check(ns.Danger.Score(ns.Data.Get(1), 10) >= s1 + 30, "recorded near-deaths raise danger")
ns.SetMode("hardcore")
ns.profile.hardcoreMaxDanger = 40
ns.Danger.Invalidate()
check(not ns.Danger.Allowed(ns.Data.Get(1), 10), "hardcore ceiling refuses a quest with close calls")
ns.profile.hardcoreMaxDanger = 70
ns.harvest.danger = nil
ns.Danger.Invalidate()
check(ns.Danger.ValueFactor(ns.Data.Get(13), 10) < 1, "danger lowers value")

-- Grind spot when nothing is safe
for id in pairs(quests) do completed[id] = true end
refresh()
local gplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local gstep
for _, st in ipairs(gplan.steps) do if st.kind == "grind" then gstep = st end end
check(gstep and gstep.action:find("Dustwind Harpy"), "grind advice names a mob: " .. tostring(gstep and gstep.action))
completed = {}
ns.SetMode("normal")

-- Hunter pet catch-up
do
    local petXP = { 300, 1000 }
    GetPetExperience = function() return petXP[1], petXP[2] end
    local oldExists = UnitExists
    UnitExists = function(u) return u == "pet" end
    player.level, player.petLevel = 14, 7
    refresh()
    local st = ns.Pet.Status()
    check(st and st.level == 7 and st.gap == 7 and st.xpMax == 1000, "pet status reads level, gap and XP")
    local lo, hi = ns.Pet.Band(7)
    check(lo == 9 and hi == 10, "pet band also gives you XP (grey at 14 is 8): " .. tostring(lo) .. "-" .. tostring(hi))
    do
        local saveLevel = player.level
        player.level = 20
        refresh()
        local slo, shi, stretched = ns.Pet.Band(7)
        check(slo == 14 and shi == 15 and stretched, "pet far behind: lowest mobs that give you XP: " .. tostring(slo) .. "-" .. tostring(shi))
        player.level = 33
        refresh()
        local ulo = ns.Pet.Band(24)
        check(ulo == 26, "level 33 with a level 24 pet: mobs from 26, got " .. tostring(ulo))
        player.level = saveLevel
        refresh()
    end
    check(ns.State.GreyLimit(7) == 2 and ns.State.GreyLimit(45) == 35, "grey limits by level")
    -- At 13 the harpies (8-9) give you XP and suit the pet
    player.level = 13
    refresh()
    local pplan2 = ns.Planner.Build()
    local first = pplan2.steps[1]
    check(first and first.kind == "petgrind", "pet grind goes first in the route")
    check(first and first.action:find("Dustwind Harpy"), "pet grind names a mob in the pet's range: " .. tostring(first and first.action))
    check(first and first.petTarget == 12, "pet grind runs until the pet is one level behind")
    check(first and first.spot.killsToLevel and first.spot.killsToLevel > 0, "pet grind estimates kills")
    check(first and first.playerXP and first.playerXP > 0 and pplan2.petXP == first.playerXP, "pet grind counts your own kill XP")
    check(pplan2.petSeconds == first.work, "pet grind time is kept apart")
    -- A quest mob close to the pet's level range is used first, wherever it is
    do
        local here = ns.Geo.PlayerPoint()
        local saved = ns.NpcIndex.info[200]
        local far = { c = here.c, x = here.x + 5000, y = here.y, area = here.area, map = here.map }
        local steps = { { quest = 1, kind = "objective", index = 1, point = far } }
        ns.NpcIndex.info[200] = { min = 10, max = 11, rank = 0 }
        local qs = ns.Pet.QuestMobSpot(steps, here, 8, 9, 7)
        check(qs and qs.npc == 200 and qs.questName == "Boar Trouble", "quest mob 2 levels over the pet's range is used")
        ns.NpcIndex.info[200] = { min = 12, max = 12, rank = 0 }
        check(ns.Pet.QuestMobSpot(steps, here, 8, 9, 7) == nil, "quest mob 3 levels over is not")
        ns.NpcIndex.info[200] = { min = 7, max = 8, rank = 0 }
        check(ns.Pet.QuestMobSpot(steps, here, 8, 9, 7) == nil, "quest mob that is grey to you (7 at 13) is not")
        ns.NpcIndex.info[200] = { min = 8, max = 9, rank = 0 }
        local step2 = ns.Pet.Step(here, steps)
        check(step2 and step2.action:find("for Boar Trouble"), "pet step names the quest: " .. tostring(step2 and step2.action))
        ns.NpcIndex.info[200] = saved
    end
    local tline = ns.Pet.Objectives(first)[3]
    check(tline and tline.text:find("to level 12") and tline.text:find("xp for you"), "pet card shows time and your XP: " .. tostring(tline and tline.text))
    local objs = ns.Pet.Objectives(first)
    check(objs[1].have == 7 and objs[1].need == 12 and objs[2].text:find("30%%"), "pet objectives show level and XP")
    check(not ns.Planner.StepDone or not ns.Planner.StepDone(first), "pet step not done while behind")
    -- Hysteresis: at 2 behind the catch-up keeps going, at 1 it ends
    player.petLevel = 11
    check(ns.Pet.Behind() ~= nil, "catch-up continues at 2 levels behind")
    player.petLevel = 12
    check(ns.Pet.Behind() == nil, "catch-up ends within 1 level")
    player.petLevel = 11
    check(ns.Pet.Behind() == nil, "2 behind does not start it again")
    -- Info only
    player.level = 14
    refresh()
    player.petLevel = 7
    ns.profile.petCatchUp = "info"
    local iplan = ns.Planner.Build()
    check(iplan.steps[1] == nil or iplan.steps[1].kind ~= "petgrind", "info mode adds no step")
    check(ns.Pet.InfoLine():find("7 levels behind"), "info mode note")
    ns.profile.petCatchUp = "first"
    -- Not a hunter
    player.classId = 1
    refresh()
    check(ns.Pet.Status() == nil, "no pet catch-up for other classes")
    player.classId = 3
    -- Hardcore keeps the band below you by the safety lead
    ns.SetMode("hardcore")
    player.petLevel = 11
    local hlo, hhi = ns.Pet.Band(11)
    check(hhi == 12, "hardcore pet band stays 2 below you: " .. tostring(hhi))
    ns.SetMode("normal")
    player.level, player.petLevel = 10, nil
    ns.char.petCatching = nil
    UnitExists = oldExists
    GetPetExperience = nil
    refresh()
end

-- Training at even levels, vendor when bags are full, inn at the end of a session
ns.char.trainedLevel = nil
refresh()
C_Container.GetContainerNumFreeSlots = function() return 0 end
ns.profile.sessionMinutes = 20
local vplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local kinds2 = {}
for _, st in ipairs(vplan.steps) do
    local k = (st.kind == "train" and st.skill) and "proftrain" or st.kind
    kinds2[k] = (kinds2[k] or 0) + 1
end
check(kinds2.train == 1, "class training stop at level 10")
check(kinds2.vendor == 1, "vendor stop when bags are full")
check(vplan.steps[#vplan.steps].kind == "rest", "session ends at an innkeeper")
do
    -- Bags full: the closest merchant leads the route until visited or skipped.
    local Sv, P, realPlan = ns.Services, ns.Planner, ns.Planner.plan
    local free, family = 5, 0
    C_Container.GetContainerNumFreeSlots = function(bag) if bag == 0 then return free, 0 end return 0, family end
    local function bags(n) free = n Sv.CheckBags() end
    local function sells() local n = 0 for _, st in ipairs(P.plan.steps) do if st.kind == "sell" then n = n + 1 end end return n end
    P.Replan(true)
    local before = #P.plan.steps
    bags(1)
    check(sells() == 0, "sell: no card while a slot is free")
    bags(0)
    local s = P.plan.steps[1]
    check(s.kind == "sell" and sells() == 1 and s.point, "sell: the card leads the route at once, got " .. tostring(s.kind))
    check(P.NextLocated(P.plan) == s and P.Describe(s):find("^Bags full: Sell "), "sell: arrow and text point at the merchant: " .. P.Describe(s))
    check(pcall(ns.UI.Refresh), "sell: the card renders")
    local near = ns.NpcIndex.NearestService(ns.Geo.PlayerPoint(), "VENDOR", 10, ns.State.faction)
    check(near and near.npc == s.point.npc, "sell: it is the closest merchant")
    P.Replan(true)
    local vendors = 0
    for _, st in ipairs(P.plan.steps) do if st.kind == "vendor" then vendors = vendors + 1 end end
    check(P.plan.steps[1].kind == "sell" and sells() == 1 and vendors == 0, "sell: a new route keeps one card in front, without a second vendor stop")
    bags(2)
    check(sells() == 1, "sell: one freed slot or two does not end it")
    ns.Fire("MERCHANT_SHOW")
    check(sells() == 0 and not Sv.selling, "sell: a merchant visit ends it")
    bags(0) bags(1) bags(0)
    check(sells() == 1, "sell: it comes back when the bags fill again")
    ns.UI.Skip(Sv.SELL)
    check(sells() == 0 and not ns.char.skipped[Sv.SELL], "sell: right-click skips it")
    bags(0)
    check(sells() == 0, "sell: and it stays quiet while the bags are still full")
    bags(8) bags(0)
    check(sells() == 1, "sell: until a slot has been free")
    ns.profile.sellWhenFull = false
    bags(0)
    check(sells() == 0, "sell: can be turned off")
    ns.profile.sellWhenFull = true
    P.turnIn = false
    bags(8)
    -- A quiver with room does not make room for loot.
    C_Container.GetContainerNumFreeSlots = function(bag) if bag == 4 then return 12, 1 end return 0, 0 end
    check(Sv.FreeSlots() == 0, "free slots: quivers do not count")
    C_Container.GetContainerNumFreeSlots = function() return 16, 0 end
    Sv.CheckBags()
    P.plan = realPlan
end
check(ns.Planner.Describe(vplan.steps[#vplan.steps]):find("Innkeeper Grosk"), "rest step names the innkeeper")
ns.profile.sessionMinutes = 0
C_Container.GetContainerNumFreeSlots = nil

-- Class training first: leads the route at any distance, behind running timers only
do
    local Sv, P = ns.Services, ns.Planner
    local function build() return ns.Util.RunSync(function() return P.Build() end) end
    local function trainAt(plan)
        for i, st in ipairs(plan.steps) do if st.quest == Sv.TRAIN then return i end end
    end
    check(ns.profile.trainFirst == false, "training first is off by default")
    local limit = ns.profile.serviceDetourSeconds
    ns.profile.serviceDetourSeconds = 1 -- nearly every detour is too long
    check(not trainAt(build()) and #Sv.deferred > 0, "a trainer too far away waits without training first")
    ns.profile.trainFirst = true
    local tplan = build()
    check(trainAt(tplan) == 1 and #tplan.steps > 1, "training first leads the route past the detour limit")
    local sum = 0
    for _, st in ipairs(tplan.steps) do sum = sum + (st.eta or 0) end
    check(math.abs(sum - tplan.seconds) < 0.01, "step times match the reordered route")
    ns.profile.serviceDetourSeconds = limit

    -- The rest is planned from the trainer: the same quests, in the same order, as
    -- a plan made while standing at the trainer with nothing to train.
    do
        local oldNearest, oldPos = Sv.NearestTrainer, C_Map.GetPlayerMapPosition
        local oldPlan = P.plan
        local function order(plan)
            local out = {}
            for _, st in ipairs(plan.steps) do
                if st.quest ~= Sv.TRAIN then out[#out + 1] = st.kind .. st.quest .. ":" .. (st.index or 0) end
            end
            return table.concat(out, " ")
        end
        local differs = false
        for _, spot in ipairs({ { 20, 20 }, { 80, 80 }, { 45, 10 } }) do
            Sv.NearestTrainer = function()
                local p = ns.Geo.FromUiMap(1411, spot[1], spot[2])
                p.npc, p.name, p.area = spot[1], "Far Trainer", ns.Geo.AreaForUiMap(1411)
                return p, 1
            end
            P.plan = nil
            local first = build()
            C_Map.GetPlayerMapPosition = function() return CreateVector2D(spot[1] / 100, spot[2] / 100) end
            ns.char.trainedLevel = 10
            P.plan = nil
            local there = build()
            C_Map.GetPlayerMapPosition = oldPos
            P.plan = nil
            local here = build()
            ns.char.trainedLevel = nil
            check(trainAt(first) == 1 and order(first) == order(there),
                "route after training matches one planned at the trainer (" .. spot[1] .. "," .. spot[2] .. ")")
            if order(first) ~= order(here) then differs = true end
        end
        check(differs, "planning from the trainer changes the route from planning where you stand")
        -- Training coming due replaces a kept order; after that the order is kept.
        ns.char.trainedLevel = 10
        P.plan = nil
        P.plan = build()
        ns.char.trainedLevel = nil
        local fresh = build()
        local due = build({ keep = true })
        check(trainAt(due) == 1 and order(due) == order(fresh), "training coming due replans a kept route")
        P.plan = due
        check(order(build({ keep = true })) == order(due), "the order is then kept while you travel")
        Sv.NearestTrainer, P.plan = oldNearest, oldPlan
    end

    local oldStep = ns.Pet.Step
    ns.Pet.Step = function(from) return { quest = -6, kind = "petgrind", point = from, work = 60 } end
    local pplan = build()
    check(trainAt(pplan) == 1 and pplan.steps[2].kind == "petgrind", "training goes ahead of pet catch-up")
    ns.Pet.Step = oldStep

    local oldTimers = ns.State.timers
    ns.State.timers = { [8] = true }
    local steps = { { quest = 8 }, { quest = 1 }, { quest = Sv.TRAIN }, { quest = 2 } }
    check(P.TrainFirst(steps) and steps[1].quest == 8 and steps[2].quest == Sv.TRAIN and steps[3].quest == 1
        and steps[4].quest == 2, "a running timer stays ahead of training, the rest keeps its order")
    check(not P.TrainFirst(steps), "training already in place is not moved again")
    ns.State.timers = oldTimers

    ns.char.trainedLevel = 8
    check(Sv.NeedsTraining(11), "training missed at 10 is still due at 11")
    ns.profile.trainFirst = false
    check(not Sv.NeedsTraining(11), "odd levels ask for no training by default")
    ns.profile.trainFirst = true
    ns.char.trainedLevel = 10
    check(not Sv.NeedsTraining(11), "nothing new to train at 11 after training at 10")
    check(not trainAt(build()), "no training stop once trained")
    ns.char.trainedLevel = 8
    ns.profile.trainStops = false
    check(not Sv.NeedsTraining(10), "class training off wins over training first")
    ns.profile.trainStops, ns.profile.trainFirst = true, false
end
ns.char.trainedLevel = 10

-- Dungeons
local realDungeons = ns.TravelData.dungeons
ns.TravelData.dungeons = { TC = { "Test Cave", 1411, 70, 70, 9, 12, 5, 3, { 12 }, 1800 } }
ns.Geo.dungeons[718] = {}
ns.Data.Invalidate()
check(ns.Data.Get(12).dungeon, "quest in a dungeon area is a dungeon quest")
local sug = ns.Dungeons.Suggest(10)
check(#sug == 1 and #sug[1].quests == 1, "dungeon suggested with its quest")
ns.Dungeons.Prepare("TC")
local dplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local hasPickup, entranceLast = false, false
for i, st in ipairs(dplan.steps) do
    if st.quest == 12 and st.kind == "pickup" then hasPickup = true end
    if st.kind == "dungeon" then entranceLast = true end
end
check(hasPickup and entranceLast, "preparing a dungeon picks up its quest and goes to the entrance")
ns.char.lockouts = { TC = time() }
check(ns.Dungeons.LockedFor("TC") > 0, "lockout tracked")
ns.Dungeons.Prepare(nil)
ns.char.lockouts = nil
ns.TravelData.dungeons = realDungeons

-- Info window renders every tab
ns.Planner.plan = dplan
for name, fn in pairs(ns.Panels.render) do
    local ok, err = pcall(fn)
    check(ok, "info tab " .. name .. " renders: " .. tostring(err))
end

-- Sharing round trip
local store = {}
C_EncodingUtil = {
    SerializeCBOR = function(t) store[#store + 1] = t return tostring(#store) end,
    DeserializeCBOR = function(k) return store[tonumber(k)] end,
    CompressString = function(x) return x end, DecompressString = function(x) return x end,
    EncodeBase64 = function(x) return x end, DecodeBase64 = function(x) return x end,
}
ns.harvest.quests = { [90002] = { title = "Shared Quest", level = 9, minLevel = 8, factions = { Horde = true },
    giver = { map = 1411, mx = 50, my = 50, area = 14 } } }
local text = ns.Share.Export()
check(text and text:sub(1, 4) == "WS1:", "export produces text")
ns.harvest.quests = {}
local okImp, msg = ns.Share.Import(text)
check(okImp and ns.harvest.quests[90002] and ns.harvest.quests[90002].title == "Shared Quest", "import restores quests: " .. tostring(msg))
check(not ns.Share.Import("hello"), "import rejects other text")
C_EncodingUtil = nil

-- Legacy -----------------------------------------------------------------------------
player.level = 10; player.classId = 3; player.faction = "Horde"
ns.SetMode("normal")
completed = {}; log = {}
refresh()
local ACH = {
    { 61001, "Novice Hunter", false, "Reach level 25 on a Hunter for the first time", 1, {} },
    { 61002, "Novice Mage", false, "Reach level 25 on a Mage for the first time", 1, {} },
    { 61003, "Novice Spelunker", false, "Defeat the final boss of each dungeon", 1,
      { { "Ragefire Chasm", false }, { "Wailing Caverns", true } } },
    { 61004, "Honor Rank 3", false, "Reach PvP Honor rank 3", 1, {} },
    { 61005, "Explore Azeroth", false, "Explore every zone", 1, { { "Durotar", false }, { "Mulgore", true } } },
    { 61006, "Novice Warrior", true, "Reach level 25 on a Warrior", 1, {} },
    { 700, "Some Achievement", false, "Not a Legacy challenge", 0, {} },
}
function GetCategoryList() return { 1 } end
function GetCategoryNumAchievements() return #ACH end
function GetAchievementInfo(cat, i)
    local a = ACH[i]
    if not a then return nil end
    return a[1], a[2], 0, a[3], nil, nil, nil, a[4]
end
local function byId(id) for _, a in ipairs(ACH) do if a[1] == id then return a end end end
function GetAchievementNumCriteria(id) return #byId(id)[6] end
function GetAchievementCriteriaInfo(id, k) local c = byId(id)[6][k] return c[1], 0, c[2], 0, 1 end
C_Traits = { GetTraitCurrencyForAchievement = function(cur, id) local a = byId(id) return cur == 4225 and a and a[5] or 0 end }

local ch = ns.Legacy.Challenges()
check(#ch == 6, "six Legacy challenges found (plain achievements ignored), got " .. #ch)
local earned, total = ns.Legacy.Points()
check(earned == 1 and total == 6, "points earned and total")
local guide = ns.Legacy.Guide()
check(guide[1].c.name == "Novice Hunter", "first guide item is this class's next milestone: " .. guide[1].c.name)
check(guide[1].how:find("15 levels to go"), "guide says how far: " .. guide[1].how)
local hasPvp = false
for _, item in ipairs(guide) do if item.c.category == "pvp" then hasPvp = true end end
check(not hasPvp, "PvP challenges hidden by default")
local spel
for _, item in ipairs(guide) do if item.c.name == "Novice Spelunker" then spel = item end end
check(spel and spel.how:find("Ragefire Chasm") and not spel.how:find("Wailing"), "Spelunker lists only the missing final bosses")
ns.profile.pvpContent = true
hasPvp = false
for _, item in ipairs(ns.Legacy.Guide()) do if item.c.category == "pvp" then hasPvp = true end end
check(hasPvp, "PvP challenges shown when Include PvP is on")
ns.profile.pvpContent = false

-- Perk recommendations
local function validBuild(build)
    local have, inTree = {}, {}
    for _, b in ipairs(build) do have[b.perk.key] = b.ranks; inTree[b.perk.tree] = (inTree[b.perk.tree] or 0) + b.ranks end
    for _, b in ipairs(build) do
        local p = b.perk
        if p.pre and (have[p.pre[1]] or 0) < p.pre[2] then return false, p.name .. " missing prerequisite" end
        if (inTree[p.tree] or 0) - b.ranks < p.req then return false, p.name .. " tree gate" end
    end
    return true
end
local build, spent = ns.Legacy.Recommend(16)
check(spent == 16, "spends all 16 points")
local ok, why = validBuild(build)
check(ok, "build respects prerequisites and tree gates: " .. tostring(why))
local names = {}
for _, b in ipairs(build) do names[b.perk.key] = b.ranks end
check(names.wellRested == 5, "leveling build maxes Well Rested")
check(names.frequentFlier == 1, "leveling build takes Frequent Flier")
check(not names.greatHonor, "no PvP perk without Include PvP")
ns.SetMode("hardcore")
build = ns.Legacy.Recommend(16)
names = {}
for _, b in ipairs(build) do names[b.perk.key] = b.ranks end
check(not names.reinforce and not names.quickDead, "hardcore skips death perks")
check((names.thrill or 0) >= 3, "hardcore favors Thrill of Adventure")
ok, why = validBuild(build)
check(ok, "hardcore build is valid: " .. tostring(why))
ns.SetMode("normal")
check(#ns.Legacy.Recommend(4) <= 4, "a small cap is respected")

-- PvP quests stay out unless on
refresh()
check(ns.Filter.IsPvP(ns.Data.Get(14)), "Warsong quest detected as PvP")
check(not candidateIds(10)[14], "PvP quest excluded by default")
ns.profile.pvpContent = true
refresh()
check(candidateIds(10)[14], "PvP quest allowed with Include PvP")
ns.profile.pvpContent = false
refresh()

-- Dungeons that still count for a Spelunker challenge
ns.TravelData.dungeons = { RFC = { "Ragefire Chasm", 1454, 50, 50, 9, 18, 5, 2, {}, 1800 },
                           WC = { "Wailing Caverns", 1413, 46, 36, 9, 24, 5, 3, {}, 2400 } }
local sg = ns.Dungeons.Suggest(10)
local rfc, wc
for _, x in ipairs(sg) do if x.d.key == "RFC" then rfc = x end if x.d.key == "WC" then wc = x end end
check(rfc and rfc.legacy == "Novice Spelunker", "Ragefire Chasm counts for Novice Spelunker")
check(wc and not wc.legacy, "Wailing Caverns already done for Legacy")
ns.TravelData.dungeons = realDungeons

-- Legacy Forever exploration detour
LegacyForever = { API = { version = 2, minor = 1, Targets = function()
    return { { key = "k1", kind = "explore", text = "Razor Hill", achievementName = "Explore Azeroth",
               place = { map = 1411, x = 0.53, y = 0.45 } },
             { key = "k2", kind = "kill", text = "Some boss", achievementName = "Other", place = { map = 1411, x = 0.2, y = 0.2 } } }
end } }
local lplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local legacySteps = 0
for _, st in ipairs(lplan.steps) do if st.kind == "legacy" then legacySteps = legacySteps + 1 end end
check(legacySteps == 1, "one nearby exploration detour added (kills skipped), got " .. legacySteps)
LegacyForever = nil
ns.Planner.plan = lplan
check(pcall(ns.Panels.render.legacy), "Legacy tab renders")

-- Auto questing ---------------------------------------------------------------------
ns.SetMode("normal")
completed = {}; log = {}
player.level = 10
refresh()
ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local calls = {}
function AcceptQuest() calls[#calls + 1] = "accept" end
function CompleteQuest() calls[#calls + 1] = "complete" end
function GetQuestReward(i) calls[#calls + 1] = "reward:" .. tostring(i) end
function IsQuestCompletable() return true end
local currentQuest = 1
function GetQuestID() return currentQuest end
QuestFrame = { IsShown = function() return true end }
local shift = false
IsShiftKeyDown = function() return shift end

check(ns.AutoQuest.ShouldAccept(1), "accepts a quest the route wants")
check(not ns.AutoQuest.ShouldAccept(5), "skips a grey quest")
check(not ns.AutoQuest.ShouldAccept(4), "skips another race's quest")
check(not ns.AutoQuest.ShouldAccept(14), "skips a PvP quest")
check(ns.AutoQuest.ShouldAccept(99999), "accepts an unknown quest in normal mode")
ns.SetMode("hardcore")
check(not ns.AutoQuest.ShouldAccept(99999), "leaves unknown quests to you in hardcore")
check(not ns.AutoQuest.ShouldAccept(13), "never auto-accepts an escort in hardcore")
ns.SetMode("normal")
shift = true
check(not ns.AutoQuest.ShouldAccept(1), "Shift pauses auto accept")
shift = false

ns.Fire("QUEST_DETAIL")
check(calls[#calls] == "accept", "QUEST_DETAIL accepts")
ns.Fire("QUEST_PROGRESS")
check(calls[#calls] == "complete", "QUEST_PROGRESS completes")

-- Rewards
function GetQuestMoneyToGet() return 0 end
local choices = {}
function GetNumQuestChoices() return #choices end
function GetQuestItemLink(_, i) return choices[i] and choices[i].link end
local itemInfo = {}
function GetItemInfo(link) local it = itemInfo[link] if not it then return nil end
    return link, link, 2, it.ilvl, 1, "Armor", "", 1, it.loc, 0, it.price, it.class, it.sub end
function GetInventoryItemLink(_, slot) return (slot == 5 and "chest_old") or ((slot == 11 or slot == 12) and "ring_old") or nil end
function UnitGUID() return nil end
function UnitName() return nil end
itemInfo.ring_old = { ilvl = 11, loc = "INVTYPE_FINGER", price = 1, class = 4, sub = 0 }
itemInfo.chest_old = { ilvl = 10, loc = "INVTYPE_CHEST", price = 5, class = 4, sub = 2 }
itemInfo.mail = { ilvl = 18, loc = "INVTYPE_CHEST", price = 100, class = 4, sub = 3 }      -- hunter below 40: leather
itemInfo.leather = { ilvl = 16, loc = "INVTYPE_CHEST", price = 80, class = 4, sub = 2 }
itemInfo.ring = { ilvl = 12, loc = "INVTYPE_FINGER", price = 300, class = 4, sub = 0 }
choices = { { link = "mail" }, { link = "leather" }, { link = "ring" } }
local idx, why = ns.AutoQuest.ChooseReward(3, function(i) return choices[i].link end)
check(idx == 2, "takes the leather upgrade a level 10 hunter should wear, got " .. tostring(idx) .. " (" .. tostring(why) .. ")")
choices = { { link = "chest_old" }, { link = "ring" } }
idx, why = ns.AutoQuest.ChooseReward(2, function(i) return choices[i].link end)
check(idx == 2 and why == "sells for most", "no upgrade: takes the most valuable")
ns.profile.rewardChoice = "ask"
idx = ns.AutoQuest.ChooseReward(2, function(i) return choices[i].link end)
check(idx == nil, "ask mode leaves the choice to you")
ns.profile.rewardChoice = "upgrade"
choices = { { link = "mail" }, { link = "leather" } }
ns.Fire("QUEST_COMPLETE")
check(calls[#calls] == "reward:2", "QUEST_COMPLETE takes the chosen reward: " .. calls[#calls])
choices = {}
ns.Fire("QUEST_COMPLETE")
check(calls[#calls] == "reward:nil", "no choices: plain turn-in")
GetQuestMoneyToGet = function() return 500 end
local before = #calls
ns.Fire("QUEST_COMPLETE")
check(#calls == before, "never pays gold to turn in")
GetQuestMoneyToGet = function() return 0 end

-- Gossip
local selected
C_GossipInfo = {
    GetActiveQuests = function() return { { questID = 7, isComplete = false }, { questID = 8, isComplete = true } } end,
    GetAvailableQuests = function() return { { questID = 5 }, { questID = 1 } } end,
    SelectActiveQuest = function(id) selected = "turnin:" .. id end,
    SelectAvailableQuest = function(id) selected = "accept:" .. id end,
}
ns.Fire("GOSSIP_SHOW")
check(selected == "turnin:8", "gossip hands in the completed quest first")
C_GossipInfo.GetActiveQuests = function() return {} end
ns.Fire("GOSSIP_SHOW")
check(selected == "accept:1", "then picks up the wanted quest, skipping the grey one")

-- Professions ---------------------------------------------------------------------------
player.level = 10; player.classId = 3; player.faction = "Horde"
ns.SetMode("normal")
completed = {}; log = {}
refresh()
local skills = { { name = "Professions", isHeader = true }, { name = "Mining", rank = 72, maxRank = 75, skillID = 186 } }
C_SkillInfo = { GetNumSkillLines = function() return #skills end, GetSkillLineInfo = function(i) return skills[i] end }
ns.Util.RunSync(ns.NpcIndex.BuildAsync)
local known = ns.Professions.Known()
check(known[186] and known[186].rank == 72, "Mining read from C_SkillInfo")
local due = ns.Professions.TrainingDue()
check(#due == 1 and due[1].next == "Journeyman" and due[1].ok, "Journeyman Mining due at level 10")
local pstops = ns.Professions.Stops(ns.Geo.PlayerPoint(), 10)
local pk = {}
for _, st in ipairs(pstops) do pk[#pk + 1] = st.action end
local joinedP = table.concat(pk, " | ")
check(joinedP:find("Journeyman Mining") and joinedP:find("Krunn"), "train stop at the mining trainer: " .. joinedP)
check(joinedP:find("Learn First Aid from Rawrk"), "learn First Aid stop")
check(not joinedP:find("Cooking"), "no Cooking stop when no Cooking trainer is known")
check(ns.Professions.TrainerMatch(171, 3)(ns.NpcIndex.info[313]), "Expert Alchemist teaches Expert")
check(not ns.Professions.TrainerMatch(171, 3)(ns.NpcIndex.info[314]), "Journeyman Alchemist does not teach Expert")
local rec2 = ns.Professions.Recommend()
check(rec2.primaries[1].name == "Skinning" and rec2.primaries[2].name == "Mining", "leveling hunter: Skinning and Mining")
check(rec2.alternative and rec2.alternative[2] == "Leatherworking", "class alternative: Leatherworking")
ns.SetMode("hardcore")
rec2 = ns.Professions.Recommend()
check(rec2.primaries[1].name == "Herbalism" and rec2.primaries[2].name == "Alchemy", "hardcore: Herbalism and Alchemy")
check(rec2.secondaries[1].why:find("essential"), "hardcore calls First Aid essential")
ns.SetMode("normal")
skills[2].maxRank = 150; skills[2].rank = 150
local trainStep = { skill = 186, oldMax = 75, title = "Mining training" }
check(ns.Professions.StopDone(trainStep), "training stop done once the cap rose")
-- Secondary rank-ups (opt-in): the Expert Cookbook at Cooking 125, level 20
skills[3] = { name = "Cooking", rank = 130, maxRank = 150, skillID = 185 }
local function rankUpActions(lvl)
    local acts = {}
    for _, st in ipairs(ns.Professions.Stops(ns.Geo.PlayerPoint(), lvl)) do if st.rankUp then acts[#acts + 1] = st.action end end
    return table.concat(acts, " | ")
end
ns.profile.secondaryRankUps = false
check(rankUpActions(20) == "", "no rank-up guidance unless opted in")
ns.profile.secondaryRankUps = true
check(rankUpActions(20):find("Buy Expert Cookbook from Gornek"), "Expert Cookbook stop at its vendor: " .. rankUpActions(20))
check(rankUpActions(19) == "", "no book before level 20")
skills[3].rank = 120
check(rankUpActions(20) == "", "no book before Cooking 125")
-- Artisan quest boost at 225/225
skills[3].rank, skills[3].maxRank = 225, 225
local artisan = { id = 9999, skill = { 185, 225 }, objectives = {}, level = 35 }
check(ns.Professions.IsRankUpQuest(artisan), "Artisan Cooking quest recognised")
ns.profile.secondaryRankUps = false
check(not ns.Professions.IsRankUpQuest(artisan), "no Artisan boost unless opted in")
skills[3] = nil

-- Shopping ----------------------------------------------------------------------------------
bags = {}
function UnitExists(u) return u == "pet" end
C_PetInfo = { GetPetFoodTypes = function() return { "Meat" } end }
GetInventoryItemLink = function(_, slot) if slot == 18 then return "bow" end return nil end
itemInfo.bow = { ilvl = 10, loc = "INVTYPE_RANGED", price = 1, class = 2, sub = 2 }
local needs = ns.Shopping.Needs()
local nk = {}
for _, n in ipairs(needs) do nk[n.need] = n.label end
check(nk.food and nk.water and nk.ammo == "arrows", "hunter needs food, water and arrows")
local sstops = ns.Shopping.Stops(ns.Geo.PlayerPoint(), 10)
check(#sstops == 1 and sstops[1].action:find("Zargh"), "restock stop at the Food & Drink vendor: " .. tostring(sstops[1] and sstops[1].action))

local merchant = {
    { id = 4540, name = "Tough Hunk of Bread", price = 5, stackCount = 1, numAvailable = -1 },
    { id = 4541, name = "Freshly Baked Bread", price = 25, stackCount = 1, numAvailable = -1 },
    { id = 159, name = "Refreshing Spring Water", price = 5, stackCount = 1, numAvailable = -1 },
    { id = 1179, name = "Ice Cold Milk", price = 25, stackCount = 1, numAvailable = -1 },
    { id = 2515, name = "Sharp Arrow", price = 10, stackCount = 200, numAvailable = -1 },
    { id = 4542, name = "Moist Cornbread", price = 100, stackCount = 1, numAvailable = -1 },
}
local buys = {}
function GetMerchantNumItems() return #merchant end
C_MerchantFrame = { GetItemInfo = function(i) local m = merchant[i] return { name = m.name, price = m.price, stackCount = m.stackCount, numAvailable = m.numAvailable } end }
function GetMerchantItemID(i) return merchant[i].id end
function GetMerchantItemLink(i) return nil end
function GetMerchantItemMaxStack() return 200 end
function BuyMerchantItem(i, q) buys[#buys + 1] = merchant[i].name .. "x" .. q end
function GetMoney() return 100000 end
local bought = ns.Shopping.Restock()
local bj = table.concat(buys, ",")
check(bj:find("Freshly Baked Bread") and not bj:find("Moist Cornbread") and not bj:find("Tough Hunk"), "buys the best bread for level 10: " .. bj)
check(bj:find("Ice Cold Milk") and bj:find("Sharp Arrow"), "buys water and arrows: " .. bj)
buys = {}
GetMoney = function() return 100 end
ns.Shopping.Restock()
local spent = 0
for _, b in ipairs(buys) do
    local name, q = b:match("^(.-)x(%d+)$")
    for _, m in ipairs(merchant) do if m.name == name then spent = spent + tonumber(q) * m.price / m.stackCount end end
end
check(spent <= 25, "restock stays within 25% of gold, spent " .. spent)
GetMoney = function() return 100000 end

;(function()   -- purchases on their way to the bags count
    local keepBuy, keepTime, now = BuyMerchantItem, GetTime, GetTime() + 100
    GetTime = function() return now end
    buys = {}
    BuyMerchantItem = function(i, q) keepBuy(i, q) ns.Shopping.Ordered(i, q) end
    ns.Shopping.Restock()
    local first = #buys
    ns.Shopping.Restock()
    check(first > 0 and #buys == first, "a second merchant event buys nothing more: " .. first .. " then " .. #buys)
    now = now + 10
    ns.Shopping.Restock()
    check(#buys == first * 2, "purchases that never arrived are bought again later")
    now = now + 10; buys = {}
    for i, m in ipairs(merchant) do if m.id == 4541 then ns.Shopping.Ordered(i, 20) end end
    ns.Shopping.Restock()
    check(not table.concat(buys, ","):find("Bread"), "bread another addon just bought is not bought again")
    now = now + 10; buys = {}; ns.profile.autoRestock = false
    ns.Shopping.Restock()
    check(#buys == 0, "nothing is bought with the option off")
    ns.profile.autoRestock = true
    BuyMerchantItem, GetTime = keepBuy, keepTime
end)()

-- Vendor upgrades, junk
function GetMerchantItemLink(i) return i == 1 and "leather" or nil end
check(#ns.Shopping.Upgrades() == 1, "leather chest listed as a vendor upgrade")
local used = {}
C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
    GetContainerItemInfo = function(bag, slot) return slot == 1 and { quality = 0 } or { quality = 1 } end,
    UseContainerItem = function(bag, slot) used[#used + 1] = slot end, GetItemCooldown = function() return 0, 0, 1 end }
check(ns.Shopping.SellJunk() == 1 and used[1] == 1, "sells only the grey item")
check(pcall(ns.Panels.render.professions), "Professions tab renders")

-- Resilience and diagnosis ----------------------------------------------------------------
ns.SetMode("normal"); player.level = 10; completed = {}; log = {}
refresh()
local realGet = ns.Data.Get
ns.Data.Get = function(id) if id == 1 then error("broken quest data") end return realGet(id) end
local rplan = ns.Util.RunSync(function() return ns.Planner.Build() end)
local has1 = false
for _, st in ipairs(rplan.steps) do if st.quest == 1 then has1 = true end end
check(#rplan.steps > 0 and not has1, "one broken quest is skipped, the rest still plan")
check(ns.Filter.badQuests[1], "the broken quest is recorded")
ns.Data.Get = realGet
ns.Filter.badQuests = {}
local d = ns.Filter.Diagnose(10)
check(d.passed > 0 and d.total > 0, "diagnose counts passing quests")
local seenPvp = false
for _, r in ipairs(d.reasons) do if r.reason:find("PvP") then seenPvp = true end end
check(seenPvp, "diagnose lists the PvP reason")
check(pcall(ns.HandleCommand, "diag"), "/ws diag runs")
check(ns.profile.lastDiag and ns.profile.lastDiag:find("pass all checks"), "diag saved for bug reports")
-- A planning crash shows as a failure, not as "no quests"
local realBuild = ns.Planner.Build
ns.Planner.Build = function() error("planner exploded") end
ns.Data.indexed = true
ns.Planner.Replan(true)
check(ns.Planner.plan.failed and ns.Planner.plan.failed:find("planner exploded"), "planning failure is kept on the plan")
ns.Planner.Build = realBuild

-- Planning the way the game runs it: in a coroutine that yields constantly ----------------
-- (0.8.2 crashed here with "attempt to yield across metamethod/C-call boundary").
local tick = 0
GetTimePreciseSec = function() tick = tick + 0.01 return tick end   -- every check is over budget
ns.SetMode("normal"); player.level = 10; completed = {}; log = {}
refresh()
local asyncPlan, asyncErr, resumes = nil, nil, 0
ns.Util.RunAsync("asynctest", function() return ns.Planner.Build() end,
    function(plan) asyncPlan = plan end, 0.001, function(err) asyncErr = err end)
while ns.Util.Step() do resumes = resumes + 1 if resumes > 100000 then break end end
check(asyncErr == nil, "async planning does not error: " .. tostring(asyncErr))
check(asyncPlan and #asyncPlan.steps > 0, "async planning produces a route")
check(resumes > 10, "async planning really yielded (" .. resumes .. " resumes)")
-- Hardcore with nothing safe goes through the grind spot search inside U.Try
ns.SetMode("hardcore")
for id in pairs(quests) do completed[id] = true end
refresh()
asyncPlan, asyncErr = nil, nil
ns.Util.RunAsync("asynctest2", function() return ns.Planner.Build() end,
    function(plan) asyncPlan = plan end, 0.001, function(err) asyncErr = err end)
while ns.Util.Step() do end
check(asyncErr == nil and asyncPlan, "async grind planning does not error: " .. tostring(asyncErr))
check(asyncPlan and asyncPlan.grind, "async hardcore planning still finds a grind spot")
local yieldErrors = 0
for _, e in ipairs(WaystrideDB.errors or {}) do if e.err:find("yield across") then yieldErrors = yieldErrors + 1 end end
check(yieldErrors == 0, "no yield-across-pcall errors were reported (" .. yieldErrors .. ")")
-- The real Replan path, end to end
completed = {}
ns.SetMode("normal")
refresh()
ns.Planner.plan = nil
ns.Planner.Replan(false, false)
while ns.Util.Step() do end
check(ns.Planner.plan and not ns.Planner.plan.failed and #ns.Planner.plan.steps > 0, "Replan builds a route asynchronously: " .. tostring(ns.Planner.plan and ns.Planner.plan.failed))
-- A crash inside async planning shows as a failure
local realBuild2 = ns.Planner.Build
ns.Planner.Build = function() ns.Util.Yield() error("boom") end
ns.Planner.Replan(false, false)
while ns.Util.Step() do end
check(ns.Planner.plan.failed and ns.Planner.plan.failed:find("boom"), "async crash is shown as a failure")
ns.Planner.Build = realBuild2
GetTimePreciseSec = nil

-- Out-levelled prerequisites are picked up to unlock a good quest
completed = {}
log = {}
player.level = 10
ns.SetMode("normal")
refresh()
local chain = ns.Filter.PrereqChain(41, 10)
check(chain and #chain == 1 and chain[1] == 40, "grey prerequisite resolved for quest 41")
check(ns.Filter.PrereqChain(43, 10) == nil, "wrong-race prerequisite gives no chain")
check(not ns.Filter.assumeDone[40], "chain resolution leaves no assumed quests behind")
local okNow = ns.Filter.Check(41, 10)
check(not okNow, "quest 41 itself is still blocked")
local pplan = ns.Planner.Build()
local pick40, pick41
for i, st in ipairs(pplan.steps) do
    if st.kind == "pickup" and st.quest == 40 then pick40 = i end
    if st.kind == "pickup" and st.quest == 41 then pick41 = i end
end
check(pick40 and pick41 and pick40 < pick41, "prerequisite is picked up before the quest it unlocks")
check(pick40 and ns.Planner.Describe(pplan.steps[pick40]):find("unlocks The Follow Up"), "prerequisite step says what it unlocks")
check(pplan.prereqChosen == 1, "the chain is counted in the plan")
ns.Planner.plan = pplan
local kplan = ns.Planner.Build()
local k40, k41
for i, st in ipairs(kplan.steps) do
    if st.kind == "pickup" and st.quest == 40 then k40 = i end
    if st.kind == "pickup" and st.quest == 41 then k41 = i end
end
check(k40 and k41 and k40 < k41, "a kept route still has the chain in order")
ns.Planner.plan = nil
ns.profile.prereqChains = false
local nplan = ns.Planner.Build()
local has40 = false
for _, st in ipairs(nplan.steps) do if st.quest == 40 then has40 = true end end
check(not has40, "setting off: no grey prerequisites")
ns.profile.prereqChains = true
ns.SetMode("hardcore")
player.level = 12
refresh()
local hplan = ns.Planner.Build()
local h40 = false
for _, st in ipairs(hplan.steps) do if st.quest == 40 then h40 = true end end
check(h40, "hardcore also picks up the grey prerequisite")
ns.SetMode("normal")
player.level = 10

-- A turn-in left behind without its pickup is dropped
do
    local S = ns.State
    local savedActive, savedCount = S.active, S.activeCount
    S.active, S.activeCount = { [1] = { complete = true, objectives = {} } }, 1
    local steps = {
        { quest = 1, kind = "turnin" },
        { quest = 647, kind = "turnin" },
        { quest = 5, kind = "pickup" }, { quest = 5, kind = "turnin" },
        { quest = -6, kind = "petgrind" },
    }
    local n = ns.Planner.DropOrphans(steps)
    check(n == 1 and #steps == 4 and steps[2].quest == 5, "orphan turn-in dropped, others kept")
    check(ns.char.lastOrphan and ns.char.lastOrphan.quest == 647, "orphan noted for /ws diag")
    S.active, S.activeCount = {}, 0
    local steps2 = { { quest = 9, kind = "turnin" } }
    check(ns.Planner.DropOrphans(steps2) == 0, "nothing dropped while the log is empty")
    S.active, S.activeCount = savedActive, savedCount
    ns.char.lastOrphan = nil
end

-- Timed quests
do
    local S = ns.State
    local savedActive, savedCount, savedLog = S.active, S.activeCount, C_QuestLog.GetQuestTimers
    S.active, S.activeCount = { [1] = { objectives = {} }, [2] = { objectives = {} } }, 2
    C_QuestLog.GetQuestTimers = function() return { { questID = 2, questTimer = 600 } } end
    S.RefreshTimers()
    check(S.TimeLeft(2) and S.TimeLeft(2) > 599, "timer read for quest 2")
    check(ns.harvest.timed and ns.harvest.timed[2] == 600, "timed quest remembered")
    local steps = {
        { quest = 1, kind = "objective", index = 1, work = 30 }, { quest = 7, kind = "pickup", work = 5 },
        { quest = 2, kind = "objective", index = 1, work = 60 }, { quest = 1, kind = "turnin", work = 5 },
        { quest = 2, kind = "turnin", work = 5 }, { quest = 7, kind = "turnin", work = 5 },
    }
    ns.Planner.GroupTimed(steps)
    check(steps[1].quest == 2 and steps[2].quest == 2 and steps[2].kind == "turnin", "running timed quest goes first")
    -- Known timed quest not accepted yet: its steps follow the pickup directly
    ns.harvest.timed[7] = 900
    local steps2 = {
        { quest = 7, kind = "pickup", work = 5 }, { quest = 1, kind = "objective", index = 1, work = 30 },
        { quest = 7, kind = "objective", index = 1, work = 60 }, { quest = 1, kind = "turnin", work = 5 },
        { quest = 7, kind = "turnin", work = 5 },
    }
    C_QuestLog.GetQuestTimers = function() return {} end
    S.RefreshTimers()
    ns.Planner.GroupTimed(steps2)
    check(steps2[1].quest == 7 and steps2[2].quest == 7 and steps2[3].quest == 7, "timed quest kept together after its pickup")
    check(steps2[4].quest == 1 and steps2[4].kind == "objective", "other quests follow in order")
    check(ns.UI.Clock(605) == "10:05" and ns.UI.Clock(3725) == "1:02:05", "clock format")
    C_QuestLog.GetQuestTimers = function() return { { questID = 2, questTimer = 30 } } end
    S.RefreshTimers()
    ns.Planner.plan = { steps = { { quest = 2, kind = "objective", work = 60 } } }
    check(ns.UI.TimerLine({ quest = 2 }):find("ff5050"), "timer shows red when the steps left run longer")
    ns.Planner.plan = nil
    ns.harvest.timed[2], ns.harvest.timed[7] = nil, nil
    C_QuestLog.GetQuestTimers = savedLog
    S.active, S.activeCount = savedActive, savedCount
    S.RefreshTimers()
end

-- Zone cleanup
do
    completed = { [40] = true }
    log = {}
    player.level = 15
    ns.SetMode("normal")
    refresh()
    ns.profile.cleanupGroup = false
    ns.char.cleanup = { area = 14 }
    ns.Planner.plan = nil
    local cplan = ns.Planner.Build()
    local c = cplan.cleanup
    check(c and c.area == 14, "cleanup plan for Durotar")
    local inRoute = cplan.quests
    check(inRoute[5], "cleanup includes grey quests")
    check(inRoute[1] and inRoute[3], "cleanup includes a chain")
    check(not inRoute[2], "elite quest left out with the toggle off")
    check(not inRoute[4], "other race's quest left out")
    local skippedIds = {}
    for _, e in ipairs(c.skipped) do skippedIds[e.id] = e.why end
    check(skippedIds[2] == "elite", "elite quest listed as skipped")
    check(c.done >= 1 and c.total > c.done, "zone progress counted: " .. c.done .. "/" .. c.total)
    local p1, p3
    for i, st in ipairs(cplan.steps) do
        if st.kind == "turnin" and st.quest == 1 then p1 = i end
        if st.kind == "pickup" and st.quest == 3 then p3 = i end
    end
    check(p1 and p3 and p1 < p3, "follow-up picked up after its earlier quest is handed in")
    ns.profile.cleanupGroup = true
    local gplan = ns.Planner.Build()
    check(gplan.quests[2], "elite quest joins with the toggle on")
    ns.profile.cleanupGroup = false
    -- Elite and dungeon are separate choices
    ns.Cleanup.SetFlag("elite", true)
    ns.Cleanup.SetFlag("dungeon", false)
    local eplan = ns.Planner.Build()
    local dungeonOut = false
    for _, e in ipairs(eplan.cleanup.skipped) do if e.why == "dungeon" then dungeonOut = true end end
    check(eplan.quests[2] and dungeonOut, "elite in, dungeon out")
    ns.Cleanup.SetFlag("elite", false)
    -- Order stays when the route is rebuilt
    ns.Planner.plan = cplan
    local again = ns.Planner.Build()
    local same = true
    for i = 1, math.min(5, #cplan.steps) do
        if not again.steps[i] or again.steps[i].quest ~= cplan.steps[i].quest or again.steps[i].kind ~= cplan.steps[i].kind then same = false end
    end
    check(same, "cleanup route keeps its order on rebuild")
    check(ns.Filter.cleanup == nil, "cleanup filter cleared after building")
    check(ns.Cleanup.FindZone("durot") == 14, "zone found by name")
    check(pcall(ns.Panels.render.cleanup), "cleanup tab renders")
    check(pcall(ns.HandleCommand, "diag"), "/ws diag runs during cleanup")
    ns.char.cleanup = nil
    ns.Planner.plan = nil
    local normal = ns.Planner.Build()
    check(not normal.cleanup and not normal.quests[5], "back to leveling: grey quest not routed")
    completed = {}
    player.level = 10
    refresh()
end

-- Kills to level
do
    local K = ns.Kills
    check(K.KillsFor(1000, 100, 0) == 10, "kills with no rested")
    check(K.KillsFor(1000, 100, 1000) == 5, "rested covers the whole level: half the kills")
    check(K.KillsFor(1000, 100, 200) == 8, "rested covers part: 2 doubled kills then 6")
    check(K.BaseOf(200, 500) == 100 and K.BaseOf(150, 50) == 100 and K.BaseOf(100, 0) == 100, "base XP from a rested kill")
    local xp, inCombat, restedPool = 1000, true, 0
    local oldXP, oldLock, oldExh = UnitXP, InCombatLockdown, GetXPExhaustion
    UnitXP = function() return xp end
    UnitXPMax = function() return 5000 end
    InCombatLockdown = function() return inCombat end
    GetXPExhaustion = function() return restedPool end
    ns.Fire("PLAYER_ENTERING_WORLD")
    xp = 1200
    ns.Fire("PLAYER_XP_UPDATE")
    check(ns.char.lastKill and ns.char.lastKill.base == 200, "kill XP measured")
    local row = K.PlayerRow()
    check(row.kills == 19 and math.abs(row.frac - 0.24) < 0.001, "you: 19 kills to level, bar at 24%")
    -- A quest turn-in is not a kill
    ns.Fire("QUEST_TURNED_IN", 99, 900)
    xp = 2100
    ns.Fire("PLAYER_XP_UPDATE")
    check(ns.char.lastKill.base == 200, "turn-in XP does not count as a kill")
    -- Out of combat XP (exploration) is not a kill
    inCombat = false
    xp = 2150
    ns.Fire("PLAYER_XP_UPDATE")
    check(ns.char.lastKill.base == 200, "XP out of combat does not count")
    -- Pet
    local petXP = { 300, 1000 }
    GetPetExperience = function() return petXP[1], petXP[2] end
    local oldExists = UnitExists
    UnitExists = function(u) return u == "pet" end
    player.petLevel = 7
    ns.Fire("UNIT_PET", "player")
    petXP[1] = 350
    ns.Fire("UNIT_PET_EXPERIENCE", "player")
    local prow = K.PetRow()
    check(prow and prow.kills == 13 and prow.frac == 0.35, "pet: 13 kills to its next level")
    -- Pet at your level: no kill count until it shows XP still comes in
    local oldLevel = ns.State.level
    ns.State.level = 7
    ns.char.lastPetKill = nil
    local capped = K.PetRow()
    check(capped and not capped.kills and capped.killsText and capped.killsText:find("waits for you")
        and capped.note:find("levels again after you do"), "pet at your level waits, no kill a mob")
    petXP[1] = 400
    ns.Fire("UNIT_PET_EXPERIENCE", "player")
    local filling = K.PetRow()
    check(filling and filling.kills == 12 and filling.note:find("50 pet xp a kill"), "pet at your level still filling: kills to fill the bar")
    ns.State.level = oldLevel
    -- Pace row and panel layout
    ns.Planner.plan = { steps = {}, seconds = 3600, xp = 14000 }
    local rate = K.RateRow()
    check(rate and rate.right == "~14k xp/h" and rate.label:find("in ~13m"), "pace row: " .. tostring(rate and rate.label))
    check(pcall(K.Refresh), "kills panel refreshes")
    ns.Planner.plan = nil
    UnitExists, GetPetExperience, player.petLevel = oldExists, nil, nil
    UnitXP, InCombatLockdown, GetXPExhaustion = oldXP, oldLock, oldExh
    UnitXPMax = function() return 1000 end
    ns.char.lastKill, ns.char.lastPetKill = nil, nil
end

-- High-level quests in the log wait until you catch up (normal mode)
do
    log = { [7] = { level = 12, objectives = { { finished = false, numFulfilled = 2, numRequired = 8, type = "monster" } } } }
    completed = {}
    player.level = 6
    ns.SetMode("normal")
    refresh()
    local ok, why = ns.Filter.Check(7, 6)
    check(not ok and why:find("waits for level 10"), "in-progress quest 6 levels up waits: " .. tostring(why))
    local plan = ns.Planner.Build()
    check(not plan.quests[7], "waiting quest left out of the route")
    local w = ns.Filter.WaitingInLog(6)
    check(#w == 1 and w[1].opens == 10, "waiting quest listed for the Why tab")
    log[7].complete = true
    refresh()
    check(ns.Filter.Check(7, 6), "a finished high-level quest can still be handed in")
    player.level = 10
    log[7].complete = nil
    refresh()
    check(ns.Filter.Check(7, 10), "the quest joins the route once you reach its window")
    log = {}
    refresh()
end

-- On the way: ground pickups for other quests near the path
do
    local S = ns.State
    local savedActive, savedCount = S.active, S.activeCount
    -- Quest 5's record gets an object objective for this test.
    local rec5 = ns.Data.Get(5)
    local savedObjs = rec5.objectives
    rec5.objectives = { { kind = "object", id = 500, text = "Herb Pile", need = 3 } }
    S.active = { [5] = { objectives = { { finished = false, have = 1, need = 3, text = "Herb Pile: 1/3" } } } }
    S.activeCount = 1
    local from = ns.Geo.FromArea(14, 50, 50)
    local to = ns.Geo.FromArea(14, 52, 50)
    local step = { quest = 1, kind = "objective", index = 1, point = to }
    local found = ns.OnTheWay.Find(step, from, 2)
    check(#found == 1 and found[1].text == "Herb Pile for Grey Errand" and found[1].have == 1 and found[1].need == 3,
        "ground pickup for another quest on the way is listed")
    local off = { quest = 1, kind = "objective", index = 1, point = ns.Geo.FromArea(14, 40, 20) }
    check(#ns.OnTheWay.Find(off, ns.Geo.FromArea(14, 40, 50), 2) == 0, "pickups far from the path are not listed")
    check(#ns.OnTheWay.Find({ quest = 5, kind = "objective", index = 1, point = to }, from, 2) == 0,
        "the current step's own quest is not repeated")
    S.active[5].objectives[1].finished = true
    check(#ns.OnTheWay.Find(step, from, 2) == 0, "finished objectives are not listed")
    rec5.objectives = savedObjs
    S.active, S.activeCount = savedActive, savedCount
end

-- Secondary craft quests count; primary profession quests do not
do
    local rec5 = ns.Data.Get(5)
    local savedSkill = rec5.skill
    rec5.skill = { 185, 1 }
    local ok = ns.Filter.Check(5, 3)
    check(ok, "cooking quest allowed: everyone picks up secondaries")
    rec5.skill = { 185, 50 }
    local ok2, why2 = ns.Filter.Check(5, 3)
    check(not ok2 and why2 == "Cooking 50 needed", "cooking quest above your skill waits: " .. tostring(why2))
    rec5.skill = { 164, 1 }
    local ok3, why3 = ns.Filter.Check(5, 3)
    check(not ok3 and why3 == "profession quest", "primary profession quest left out")
    rec5.skill = savedSkill
end

-- On the way: a cooking drop near the path, for a quest later in the route
do
    local S = ns.State
    local savedActive, savedCount, savedPlan = S.active, S.activeCount, ns.Planner.plan
    local rec8 = ns.Data.Get(8)          -- Tusks: collect 5 Tusks from Bristlebacks (202 at 60,40)
    local savedSkill = rec8.skill
    rec8.skill = { 185, 1 }
    S.active, S.activeCount = { [99] = { objectives = {} } }, 1
    ns.Planner.plan = { steps = {}, quests = { [8] = true } }
    local savedCItem = C_Item
    C_Item = setmetatable({ GetItemCount = function() return 2 end }, { __index = savedCItem })
    local from = ns.Geo.FromArea(14, 58, 40)
    local step = { quest = 1, kind = "objective", index = 1, point = ns.Geo.FromArea(14, 62, 40) }
    local found = ns.OnTheWay.Find(step, from, 2)
    check(#found == 1 and found[1].text:find("^Tusk from Bristleback for Tusks") and found[1].text:find("later")
        and found[1].have == 2 and found[1].need == 5, "cooking drop for a later quest listed: " .. tostring(found[1] and found[1].text))
    rec8.skill = savedSkill
    check(#ns.OnTheWay.Find(step, from, 2) == 0, "mob drops for ordinary quests are not listed")
    C_Item = savedCItem
    S.active, S.activeCount, ns.Planner.plan = savedActive, savedCount, savedPlan
end

-- Dangerous class quests: ask now or later
do
    player.level = 10
    refresh()
    local DF = ns.Defer
    local rec2 = ns.Data.Get(2)          -- elite quest
    local savedClass, savedLevel = rec2.classQuest, rec2.level
    rec2.classQuest, rec2.level = true, 13
    ns.Danger.Invalidate()
    local score = ns.Danger.Score(rec2, 10)
    check(score >= DF.ASK_AT, "elite class quest 3 levels up counts as dangerous: " .. score)
    check(DF.ShouldAsk(rec2, 10), "Waystride asks about it")
    local shown
    StaticPopupDialogs = {}
    StaticPopup_Show = function(name, text, _, data) shown = { name = name, text = text, data = data } end
    ns.Planner.plan = { steps = { { quest = 2, kind = "pickup" } }, quests = { [2] = true } }
    DF.MaybeAsk()
    check(shown and shown.name == "WAYSTRIDE_DANGER" and shown.text:find("class quest") and shown.data.id == 2,
        "the now-or-later question pops up")
    local safer = shown and shown.data.level
    check(safer and safer > 10 and StaticPopupDialogs.WAYSTRIDE_DANGER.button2 == "Wait until " .. safer, "wait button names the level")
    -- Wait
    StaticPopupDialogs.WAYSTRIDE_DANGER.OnCancel(nil, shown.data, "clicked")
    local okD, whyD = ns.Filter.Check(2, 10)
    check(not okD and whyD == "deferred to level " .. safer, "deferred quest waits: " .. tostring(whyD))
    check(not DF.ShouldAsk(rec2, 10), "no second question once decided")
    -- Reassessed at each level-up: back as soon as the danger drops below High
    local backAt
    for l = 11, 20 do
        if ns.Danger.Score(rec2, l) < DF.ASK_AT then backAt = l break end
    end
    check(DF.Reassess(10) == 0 and ns.char.deferred[2], "still deferred while dangerous")
    check(DF.Reassess(backAt or safer) == 1 and not ns.char.deferred[2], "back in the route once the danger drops")
    ns.char.dangerOk[2] = nil
    DF.Defer(2, 99)
    local hardDanger = ns.Danger.Score
    ns.Danger.Score = function() return 80, {} end
    check(DF.Reassess(12) == 0, "a quest that stays dangerous stays deferred")
    ns.Danger.Score = hardDanger
    ns.char.deferred[2] = nil
    -- Do it now
    StaticPopupDialogs.WAYSTRIDE_DANGER.OnAccept(nil, { id = 2 })
    check(ns.char.dangerOk[2] and not DF.ShouldAsk(rec2, 10), "do it now is remembered")
    ns.profile.askDangerous = "off"
    ns.char.dangerOk[2] = nil
    check(not DF.ShouldAsk(rec2, 10), "never asks when turned off")
    ns.profile.askDangerous = "class"
    rec2.classQuest = false
    check(not DF.ShouldAsk(rec2, 10), "ordinary quests are not asked about by default")
    ns.profile.askDangerous = "all"
    check(DF.ShouldAsk(rec2, 10), "all quests when set")
    ns.profile.askDangerous = "class"
    -- Class chain focus
    rec2.classQuest = true
    ns.profile.classChainFocus = false
    local plain = ns.Score.Value(rec2, 10)
    ns.profile.classChainFocus = true
    check(ns.Score.Value(rec2, 10) > plain * 2, "class chains get pushed to the front")
    -- The card shows a "Wait until" button for the dangerous step
    ns.char.deferred, ns.char.dangerOk = {}, {}
    ns.profile.uiShown = true
    ns.Planner.plan = { steps = { { quest = 2, kind = "pickup", point = ns.Geo.PlayerPoint() } }, quests = { [2] = true }, seconds = 60, xp = 0 }
    ns.UI.Refresh()
    local btn = ns.UI.DeferButton
    check(btn.quest == 2 and btn.caption and btn.caption:find("^Wait until %d+"), "card shows the Wait until button: " .. tostring(btn.caption))
    ns.UI.DeferClick(btn, "LeftButton")
    check(ns.char.deferred[2] == btn.level, "the button defers the quest")
    ns.char.deferred[2] = nil
    btn.quest = 2
    ns.UI.DeferClick(btn, "RightButton")
    check(ns.char.dangerOk[2], "right-click keeps it")
    ns.Planner.plan = { steps = { { quest = 2, kind = "pickup", point = ns.Geo.PlayerPoint() } }, quests = { [2] = true }, seconds = 60, xp = 0 }
    ns.UI.Refresh()
    check(type(btn.quest) ~= "number", "button gone once kept")
    ns.Planner.plan = nil
    rec2.classQuest, rec2.level = savedClass, savedLevel
    ns.Danger.Invalidate()
    ns.char.deferred, ns.char.dangerOk = {}, {}
    StaticPopupDialogs, StaticPopup_Show = nil, nil
    ns.Planner.plan = nil
end

-- Hidden health and mana: the game fades the rest labels in from a curve
do
    local oldH, oldP, oldHP, oldPP, oldCU = UnitHealth, UnitPower, UnitHealthPercent, UnitPowerPercent, C_CurveUtil
    UnitHealth = function() return nil end
    UnitPower = function() return nil end
    local points = {}
    C_CurveUtil = { CreateCurve = function()
        local c = { pts = {} }
        function c:AddPoint(x, y) self.pts[#self.pts + 1] = { x, y } end
        function c:Eval(v) local out = self.pts[1][2] for _, p in ipairs(self.pts) do if v >= p[1] then out = p[2] end end return out end
        return c
    end }
    UnitHealthPercent = function(_, _, curve) return curve:Eval(0.5) end
    UnitPowerPercent = function(_, _, _, curve) return curve:Eval(0.9) end
    ns.UI.RestNeed()
    check(ns.UI.restDisplay == "health and mana", "rest labels set by the game when numbers are hidden: " .. tostring(ns.UI.restDisplay))
    UnitHealth, UnitPower, UnitHealthPercent, UnitPowerPercent, C_CurveUtil = oldH, oldP, oldHP, oldPP, oldCU
    ns.UI.RestNeed()
end

-- Item info moved to C_Item on the newer client
do
    local oldG = GetItemInfo
    local saved = C_Item
    C_Item = setmetatable({ GetItemInfo = oldG }, { __index = saved })
    GetItemInfo = nil
    local idx, why = ns.AutoQuest.ChooseReward(2, function(i) return i == 1 and "bow" or "bow" end)
    check(why ~= nil, "reward choice works with C_Item.GetItemInfo only")
    GetItemInfo = oldG
    C_Item = saved
end

-- /ws report: step, why, log and diagnosis in one copy window
do
    log = { [1] = { level = 8, objectives = { { finished = false, numFulfilled = 2, numRequired = 5, type = "monster", text = "Boar slain: 2/5" } } } }
    completed = {}
    refresh()
    ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local shownTitle, shownText
    local real = ns.Share.ShowText
    ns.Share.ShowText = function(title, text) shownTitle, shownText = title, text end
    ns.HandleCommand("report")
    ns.Share.ShowText = real
    check(shownTitle and shownTitle:find("report"), "report opens in a copy window")
    check(shownText and shownText:find("Current step and the next ones") and shownText:find("Quest log:")
        and shownText:find("  1 ") and shownText:find("Diagnosis:") and shownText:find("Rest check"),
        "report has the steps, the log and the diagnosis")
    check(shownText and shownText:find("%[kind %a+, quest %d+"), "steps carry kind and quest ID")
    log = {}
    refresh()
end

-- A quest giver that does not offer a routed quest
do
    log = {}
    completed = {}
    player.level = 10
    refresh()
    ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local pick
    for _, st in ipairs(ns.Planner.plan.steps) do
        if st.kind == "pickup" and not st.after then pick = st break end
    end
    local rec = pick and ns.Data.Get(pick.quest)
    local giver = rec and rec.start and rec.start.npc
    check(giver ~= nil, "found a routed pickup with a giver")
    if giver then
        local n = ns.Offered.Seen(giver, {})
        check(n >= 1, "missing quest noticed at its giver")
        local ok, why = ns.Filter.Check(pick.quest, 10)
        check(not ok and why == "the quest giver did not offer it", "set aside: " .. tostring(why))
        check(ns.Filter.Check(pick.quest, 11), "tried again at the next level")
        ns.char.notOffered = {}
        check(ns.Offered.Seen(giver, { [pick.quest] = true }) == 0, "offered quests are kept")
    end
    ns.char.notOffered = {}
    -- Class quests: one class only
    local wide = { id = 1, objectives = {} }
end

-- Pausing the guidance
do
    local cleared = false
    local realClear = ns.Nav.Clear
    ns.Nav.Clear = function(...) cleared = true return realClear(...) end
    ns.HandleCommand("pause")
    check(ns.IsPaused() and cleared, "pause clears the arrow")
    local took = false
    C_TaxiMap = { GetAllTaxiNodes = function() return {} end }
    TakeTaxiNode = function() took = true end
    ns.Fire("TAXIMAP_OPENED")
    check(not took, "no automatic flight while paused")
    C_TaxiMap, TakeTaxiNode = nil, nil
    cleared = false
    ns.Nav.Refresh()
    check(cleared, "arrow stays off while paused")
    ns.HandleCommand("resume")
    check(not ns.IsPaused(), "resume turns it back on")
    ns.Nav.Clear = realClear
end

-- Holiday events (opt-in)
do
    local H = ns.Holiday
    check(H.InWindow(20, 12, "15/12", "2/1") and H.InWindow(1, 1, "15/12", "2/1") and not H.InWindow(10, 12, "15/12", "2/1"),
        "date windows across new year")
    check(H.ByDate(20, 12, 2026)["Winter Veil"] and not H.ByDate(10, 6, 2026)["Winter Veil"], "Winter Veil by its usual dates")
    check(H.ByDate(20, 2, 2026)["Lunar Festival"] and not H.ByDate(10, 2, 2026)["Lunar Festival"], "Lunar Festival by its yearly dates")
    -- Calendar
    local savedCal, savedDT = C_Calendar, C_DateAndTime
    C_DateAndTime = { GetCurrentCalendarTime = function() return { monthDay = 20, month = 12, year = 2026 } end }
    C_Calendar = { GetNumDayEvents = function() return 1 end,
                   GetHolidayInfo = function() return { name = "Darkmoon Faire: Elwynn Forest" } end }
    check(H.ReadCalendar() and H.calendar["Darkmoon Faire"], "Darkmoon Faire read from the calendar")
    -- A calendar that fires its update event while being read must not loop
    local depth = 0
    C_Calendar.GetNumDayEvents = function()
        depth = depth + 1
        if depth < 50 then ns.Fire("CALENDAR_UPDATE_EVENT_LIST") end
        return 1
    end
    check(pcall(H.ReadCalendar) and depth < 5, "no loop when the calendar updates while read (depth " .. depth .. ")")
    C_Calendar.GetNumDayEvents = function() return 1 end
    check(H.Active()["Darkmoon Faire"] and H.Active()["Winter Veil"], "calendar and usual dates together")
    -- A Winter Veil quest: only with the setting on
    local savedEntry = ns.HolidayData.quests[5]
    ns.HolidayData.quests[5] = { "Winter Veil" }
    player.level = 3
    completed = {}
    refresh()
    ns.profile.holidayQuests = false
    local ok1, why1 = ns.Filter.Check(5, 3)
    check(not ok1 and why1 == "holiday", "holiday quest left out unless opted in")
    ns.profile.holidayQuests = true
    check(ns.Filter.Check(5, 3), "holiday quest planned while its event is on")
    local boosted = ns.Score.Value(ns.Data.Get(5), 3)
    ns.profile.holidayQuests = false
    check(boosted > ns.Score.Value(ns.Data.Get(5), 3) + 1000, "holiday quests go first")
    -- Present that opens on the 25th
    ns.HolidayData.quests[5] = { "Winter Veil", "25/12", "2/1" }
    ns.profile.holidayQuests = true
    check(not ns.Filter.Check(5, 3), "Winter Veil present waits for the 25th")
    ns.profile.holidayQuests = false
    ns.HolidayData.quests[5] = savedEntry
    C_Calendar, C_DateAndTime = savedCal, savedDT
    H.calendar = nil
    player.level = 10
    refresh()
end

-- Another version of a quest in the log (same name, different ID)
do
    log = { [998] = { level = 5, title = "Boar Trouble", objectives = {} } }
    completed = {}
    player.level = 8
    refresh()
    local ok, why = ns.Filter.Check(1, 8)
    check(not ok and why == "another version of this quest is in your log", "same-named quest in the log: " .. tostring(why))
    log = {}
    refresh()
    check(ns.Filter.Check(1, 8), "offered again once that one is gone")
    player.level = 10
    refresh()
end

-- Focus on a zone or a quest
do
    log = {}
    completed = {}
    player.level = 10
    refresh()
    ns.char.focus = nil
    ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local avail = ns.Planner.plan.available
    check(avail and #avail >= 1 and avail[1].count >= 1, "zones on offer are listed")
    -- Focus on a zone the route does not use now: only its quests are planned
    local target
    for _, z in ipairs(avail) do target = z end
    ns.char.focus = { area = target.area }
    local fp = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local outside = 0
    for _, st in ipairs(fp.steps) do
        if st.quest and st.quest > 0 and st.point and st.point.area ~= target.area then
            local rec = ns.Data.Get(st.quest)
            local touches = false
            for _, s2 in ipairs(fp.steps) do if s2.quest == st.quest and s2.point and s2.point.area == target.area then touches = true end end
            if not touches then outside = outside + 1 end
        end
    end
    check(outside == 0, "with a zone focus, quests elsewhere wait")
    check(fp.focus and fp.focus.area == target.area, "plan carries the focus")
    -- Focus on one quest: it goes first
    local qid = target.quests[#target.quests]
    ns.char.focus = { area = target.area, quest = qid }
    local qp = ns.Util.RunSync(function() return ns.Planner.Build() end)
    check(qp.steps[1] and qp.steps[1].quest == qid, "focused quest leads the route")
    -- A zone with nothing left: focus clears itself
    ns.char.focus = { area = 99999 }
    local ep = ns.Util.RunSync(function() return ns.Planner.Build() end)
    check(ep.focusEmpty, "an empty focus zone is noticed")
    check(pcall(ns.Panels.render.focus), "focus tab renders")
    -- The header menu builds, with focus and cleanup choices
    local labels = {}
    local function node()
        local n = {}
        function n:CreateTitle(t) labels[#labels + 1] = t end
        function n:CreateDivider() end
        function n:CreateButton(t, fn) labels[#labels + 1] = t; local c = node(); c.fn = fn; return c end
        function n:CreateCheckbox(t) labels[#labels + 1] = t end
        return n
    end
    MenuUtil = { CreateContextMenu = function(_, gen) gen(nil, node()) end }
    ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    local okM, errM = pcall(ns.Focus.OpenMenu, {})
    local all = table.concat(labels, "|")
    check(okM and all:find("Clean up a zone") and all:find("Include elite quests") and all:find("Include dungeon and raid quests")
        and all:find("Focus on "), "focus menu has focus and cleanup choices: " .. tostring(errM))
    MenuUtil = nil
    ns.char.focus = nil
    local kind = ns.Focus.Find("durot")
    check(kind == "zone", "zone found by name for /ws focus")
end

-- /ws diag opens a copy window
do
    local shownTitle, shownText
    local real = ns.Share.ShowText
    ns.Share.ShowText = function(title, text) shownTitle, shownText = title, text end
    ns.HandleCommand("diag")
    check(shownTitle and shownTitle:find("Ctrl%+C") and shownText and shownText:find("Rest check"), "diag opens in a copy window")
    ns.Share.ShowText = real
    check(pcall(ns.Share.ShowText, "t", "|cffff0000red|r text"), "copy window builds")
end

-- A job finishing can start another job in the same frame
do
    local U = ns.Util
    local started = false
    U.RunAsync("t1", function() return 1 end, function()
        U.RunAsync("t2", function() return 2 end, function() started = true end)
        U.RunAsync("t3", function() return 3 end)
    end)
    U.RunAsync("t4", function() return 4 end)
    local ok, err = pcall(function() for _ = 1, 5 do U.Step() end end)
    check(ok, "starting jobs from a callback does not break the runner: " .. tostring(err))
    check(started, "the job started from a callback runs")
end

-- Rest warning
do
    local oldPower = UnitPower
    UnitPower = function() return 30 end
    check(ns.UI.RestNeed() == "mana", "low mana asks for a rest")
    local line = ns.UI.InfoLine({ quest = 1, kind = "objective", index = 1 }) or ""
    check(line:find("Rest first: mana 30%%"), "objective card says rest for mana: " .. line)
    local tline = ns.UI.InfoLine({ quest = 1, kind = "turnin" }) or ""
    check(tline:find("^|cff6fa8ffRest first: mana 30%%"), "rest warning leads the line on any step: " .. tline)
    -- Hidden raw values: fall back to the percent function
    local oldPow = UnitPower
    UnitPower = function() return nil end
    UnitPowerPercent = function() return 25 end
    local f, how = ns.UI.Fraction("mana")
    check(f == 0.25 and how == "percent", "mana read through UnitPowerPercent when values are hidden")
    UnitPowerPercent = nil
    UnitPower = oldPow
    local refreshed = 0
    local oldRefresh = ns.UI.Refresh
    ns.UI.Refresh = function() refreshed = refreshed + 1 end
    ns.Fire("PLAYER_REGEN_ENABLED")
    check(refreshed == 1, "the card redraws after combat when a rest is needed")
    ns.Fire("UNIT_POWER_UPDATE", "player")
    check(refreshed == 1, "no redraw while the warning stays the same")
    UnitPower = oldPower
    ns.Fire("UNIT_POWER_UPDATE", "player")
    check(refreshed == 2, "the card redraws once mana is back")
    ns.UI.Refresh = oldRefresh
end

-- Zone exploration
do
    local Ex = ns.Explore
    local realEx = ns.ExploreData
    ns.ExploreData = { zones = { [1411] = {
        { "1:1:256:256", 0.40, 0.40, 728, "Valley" }, { "2:2:256:256", 0.60, 0.60, 728, "Village" },
        { "3:3:256:256", 0.55, 0.45, 728, "Crag" } } } }
    local explored = { { offsetX = 1, offsetY = 1, textureWidth = 256, textureHeight = 256 } }
    C_MapExplorationInfo = { GetExploredMapTextures = function() return explored end }
    local m, t = Ex.Missing(1411)
    check(#m == 2 and t == 3, "two of three areas left")
    check(Ex.Here() == 1411 and Ex.FindZone("durot") == 1411, "zone found here and by name")
    ns.char.focus = { area = 14 }
    Ex.Start(1411)
    check(ns.char.explore and ns.char.focus == nil, "exploring replaces the focus")
    local plan = ns.Util.RunSync(function() return ns.Planner.Build() end)
    check(#plan.steps == 2 and plan.steps[1].kind == "explore" and plan.explore.left == 2, "route walks the two areas left")
    local names = plan.steps[1].action .. plan.steps[2].action
    check(names:find("Village") and names:find("Crag") and not names:find("Valley"), "explored area left out: " .. names)
    ns.Planner.plan = plan
    local line = ns.UI.InfoLine(plan.steps[1]) or ""
    check(line:find("2 of 3 areas left"), "card shows areas left: " .. line)
    local firstKey = plan.steps[1].key
    local a, b, c = firstKey:match("(%d+):(%d+):(%d+):(%d+)")
    explored[#explored + 1] = { offsetX = tonumber(a), offsetY = tonumber(b), textureWidth = 256, textureHeight = 256 }
    ns.Planner.Advance()
    check(#ns.Planner.plan.steps == 1, "uncovered area drops from the route")
    explored = { explored[1], explored[2], { offsetX = 2, offsetY = 2, textureWidth = 256, textureHeight = 256 },
                 { offsetX = 3, offsetY = 3, textureWidth = 256, textureHeight = 256 } }
    local done = ns.Util.RunSync(function() return ns.Planner.Build() end)
    check(done.explore.left == 0 and #done.steps == 0, "fully explored zone has nothing left")
    Ex.Stop(true)
    check(ns.char.explore == nil, "exploration stops")
    -- Commands and the menu
    local okC = pcall(ns.Commands and ns.Commands.Run or SlashCmdList.WAYSTRIDE, "explore list")
    check(okC, "/ws explore list runs")
    check(pcall(ns.Panels.render.legacy), "legacy tab renders with exploration")
    C_MapExplorationInfo = nil
    ns.ExploreData = realEx
end

-- Objectives that are no kill, and lines that say what the quest log says
;(function()
    local LQ, P, S = ns.LibQuestieDB, ns.Planner, ns.State
    local oldPlan = P.plan
    npcs[290] = { name = "Aamelia Windfield", minLevel = 10, maxLevel = 10, rank = 1, spawns = { [14] = { { 46, 81 } } }, zoneID = 14 }
    npcs[291] = { name = "Alvarion Windfield", minLevel = 10, maxLevel = 10, rank = 0, spawns = { [14] = { { 62, 73 } } }, zoneID = 14 }
    local function quest(id, o, text)
        quests[id] = { name = "Quest " .. id, questLevel = 8, requiredLevel = 6, startedBy = { { 100 } }, finishedBy = { { 100 } }, objectives = o, objectivesText = { text } }
    end
    quest(9001, { { { 290, nil, 17 }, { 291, nil, 3 } } }, "Listen to what Alvarion Windfield has to say and find Aamelia Windfield at the Windfield Orchard.")
    quest(9002, { { { 290, nil, 5 } } }, "Learn the Journeyman Riding skill from Aamelia Windfield.")
    quest(9003, { { { 290, nil, 3 } } }, "Slay Aamelia Windfield.")
    quest(9004, { { { 290, nil, 17 } } }, "Find Aamelia Windfield and heal her wounds using Lesser Heal (Rank 2).")
    quest(9005, { { { 200, "Boar" }, { 201, "Brute" } }, nil, { { 900 } } }, "Kill 6 Boars.")
    ns.Util.RunSync(ns.Data.BuildIndexAsync); ns.Data.Invalidate()
    local function line(id, i)
        local o = ns.Data.Get(id).objectives[i]
        return select(2, P.Parts({ quest = id, kind = "objective", index = i, text = o.text, objKind = o.kind, how = o.how, source = o.source, left = o.need }))
    end
    local o = ns.Data.Get(9001).objectives
    check(o[1].kind == "npc" and o[1].need == 1 and o[2].kind == "npc", "finding someone is no kill, and once is enough")
    check(line(9001, 1) == "Find Aamelia Windfield" and line(9001, 2) == "Talk to Alvarion Windfield", "worded so: " .. line(9001, 1) .. ", " .. line(9001, 2))
    check(ns.Score.KillValue(ns.Data.Get(9001), 10) == 0, "and no kill XP is planned for it")
    check(line(9002, 1) == "Talk to Aamelia Windfield" and not ns.Data.Get(9002).elite, "a riding skill is not a kill")
    check(ns.Data.Get(9003).objectives[1].kind == "kill" and line(9003, 1) == "Kill Aamelia Windfield", "told to slay them: a kill after all")
    check(ns.Data.Get(9004).objectives[1].need == 1, "a spell's rank is no count")
    local names, mobs = ns.TargetButton.Names({ quest = 9001, kind = "objective", index = 1 })
    check(names[1] == "Aamelia Windfield" and mobs == false, "the target button finds them and puts no skull on them")
    local function live(text, kind, done) return { text = text, type = kind, finished = done or false, numFulfilled = 0, numRequired = 1 } end
    local keepLog = log
    log = { [9001] = { objectives = { live("0/1 Find Aamelia Windfield", "monster"), live("0/1 Listen to Alvarion Windfield's Story (Optional)", "monster") } },
            [9005] = { objectives = { live("Tusk: 0/1", "item"), live("Brute slain: 0/1", "monster", true), live("Boar slain: 0/6", "monster") } } }
    refresh()
    check(line(9001, 1) == "Find Aamelia Windfield", "in the log: its own words, " .. line(9001, 1))
    check(line(9001, 2):find("^Listen to Alvarion Windfield's Story"), "also when they are a sentence: " .. line(9001, 2))
    check(select(2, ns.Score.ObjectiveSeconds(ns.Data.Get(9001), 2, o[2], 10)) == 0, "an optional objective gets no step")
    -- The game's order differs from the data's: every line belongs to its own objective.
    local a, rec = S.active[9005], ns.Data.Get(9005)
    for i, want in ipairs({ "Boar", "Brute", "Tusk" }) do
        check(rec.objectives[i].text == want and a.objectives[i].text:find(want, 1, true), "log and data line up: " .. want .. " / " .. tostring(a.objectives[i].text))
    end
    check(a.shown[1].text:find("Tusk"), "the card keeps the game's order")
    check(line(9005, 1):find("^Kill Boar"), "still a kill: " .. line(9005, 1))
    -- Names that contain each other, and lists that cannot be matched
    npcs[292], npcs[293] = { name = "Rockjaw Trogg", minLevel = 3, maxLevel = 3, rank = 0, spawns = {}, zoneID = 14 }, { name = "Burly Rockjaw Trogg", minLevel = 3, maxLevel = 3, rank = 0, spawns = {}, zoneID = 14 }
    quest(9006, { { { 292 }, { 293 } } }, "Kill 6 Troggs.")
    local got = ns.Data.Arrange(9006, { { text = "Burly Rockjaw Trogg slain: 0/6", type = "monster" }, { text = "Rockjaw Trogg slain: 0/6", type = "monster" } })
    check(got[1].text:find("^Rockjaw") and got[2].text:find("^Burly"), "similar names go to the right one")
    local same = { { text = "x", type = "monster" }, { text = "y", type = "monster" } }
    check(ns.Data.Arrange(9006, same) == same and ns.Data.Arrange(9001, { same[1] })[1] == same[1], "nothing to go by: the game's order stays")
    log = keepLog
    for id = 9001, 9006 do quests[id], ns.Data.index[id] = nil, nil end
    for id = 290, 293 do npcs[id] = nil end
    ns.Data.Invalidate(); refresh(); P.plan = oldPlan
end)()

-- Exploring: the step ends when the game says so, not when you reach the arrow
;(function()
    local Ex, P = ns.Explore, ns.Planner
    local realEx, realPrint, realPoint, realReplan = ns.ExploreData, ns.Print, ns.Geo.PlayerPoint, P.Replan
    local said, me = {}, { c = 1, x = 0, y = 0 }
    ns.Print = function(m) said[#said + 1] = m end
    ns.ExploreData = { zones = { [1411] = {
        { "1:1:256:256", 0.40, 0.40, 728, "Valley", 822, { 0.42, 0.42 } },
        { "2:2:256:256", 0.60, 0.60, 728, "Village", 823, {} } } } }
    local explored, credit = {}, {}
    C_MapExplorationInfo = { GetExploredMapTextures = function() return explored end }
    local realN, realC = GetAchievementNumCriteria, GetAchievementCriteriaInfo
    GetAchievementNumCriteria = function() return 2 end
    GetAchievementCriteriaInfo = function(_, i) return "x", 43, credit[821 + i] == true, 0, 1, nil, 0, 0, "", 821 + i end
    ns.Geo.PlayerPoint = function() return me end
    Ex.Retry()
    LegacyForever = { API = { version = 2, Targets = function()
        return { { key = "728:822", kind = "explore", text = "Valley", achievementName = "Explore Durotar",
                   place = { map = 1411, x = 0.1, y = 0.1 } } } end } }
    local function detour() return ns.Legacy.NearbyStops(10)[1] end
    local st = detour()
    check(st and st.map == 1411 and math.abs(st.point.mx - 40) < 0.01, "legacy detour uses our own point, not the published one")
    P.plan = { steps = { st }, quests = {} }
    me = st.point
    P.Advance()
    check(P.plan.steps[1] == st, "standing on the spot alone does not finish a detour")
    Ex.Tick(1) Ex.Tick(1)
    check(st.point == me, "two seconds there: still the same spot")
    Ex.Tick(1)
    check(math.abs(st.point.mx - 42) < 0.01 and said[#said]:find("another spot for Valley"), "nothing uncovered: on to the next spot")
    check(math.abs(detour().point.mx - 42) < 0.01, "a rebuilt route keeps to the new spot")
    explored = { { offsetX = 1, offsetY = 1, textureWidth = 256, textureHeight = 256 } }
    Ex.Tick(1)
    check(#P.plan.steps == 0, "uncovered without any event: the step ends")
    check(detour() == nil, "an area this character has uncovered is no detour")
    -- Every spot fails: left out, and back with unskip.
    explored = {} Ex.Retry()
    local why
    P.Replan = function() end
    st = detour()
    P.plan = { steps = { st }, quests = {} }
    for _ = 1, 6 do me = st.point Ex.Tick(1) end
    check(Ex.LeftOut(1411, "1:1:256:256") and detour() == nil and said[#said]:find("left out for now"), "no spot works: the area is left out")
    ns.char.explore = { map = 1411 }
    local plan = P.BuildExplore()
    check(#plan.steps == 1 and plan.steps[1].areaName == "Village" and plan.explore.left == 2, "zone route leaves it out and still counts it")
    Ex.Retry()
    check(#P.BuildExplore().steps == 2, "unskip all brings it back")
    -- Near a spot that cannot be reached.
    plan = P.BuildExplore()
    st = plan.steps[1].areaName == "Valley" and plan.steps[1] or plan.steps[2]
    P.plan = { steps = { st }, quests = {}, explore = { map = 1411, left = 2, total = 2 } }
    me = { c = st.point.c, x = st.point.x + 30, y = st.point.y }
    for _ = 1, 9 do Ex.Tick(1) end
    check(math.abs(st.point.mx - 40) < 0.01, "30 yards off: gives you ten seconds")
    Ex.Tick(1)
    check(math.abs(st.point.mx - 42) < 0.01, "then tries the next spot")
    -- Credited by the game although the map does not show it.
    credit[822] = true
    Ex.Tick(1)
    check(#P.plan.steps == 0 and P.plan.explore.left == 1, "credited in the achievement while you are there: done")
    check(#Ex.Missing(1411) == 1, "and it does not come back")
    -- One uncovered in passing, further down the route.
    ns.char.exploreFound, credit = nil, {}
    plan = P.BuildExplore()
    P.plan = plan
    local last = plan.steps[2].key:match("^%d+")
    explored = { { offsetX = tonumber(last), offsetY = tonumber(last), textureWidth = 256, textureHeight = 256 } }
    P.Advance()
    check(#plan.steps == 1 and plan.explore.left == 1, "an area uncovered in passing leaves the route")
    -- An alt had it credited: that alone is no proof for this character.
    explored, credit = {}, { [822] = true, [823] = true }
    P.plan = P.BuildExplore()
    P.Advance()
    check(#P.plan.steps == 2, "credited before you came: still to explore on this character")
    ns.char.explore, ns.char.exploreFound, P.plan = nil, nil, nil
    Ex.Retry()
    LegacyForever, C_MapExplorationInfo = nil, nil
    GetAchievementNumCriteria, GetAchievementCriteriaInfo = realN, realC
    ns.ExploreData, ns.Print, ns.Geo.PlayerPoint, P.Replan = realEx, realPrint, realPoint, realReplan
end)()

-- Completionist mode
do
    local Co = ns.Completionist
    local realEx, realPrint = ns.ExploreData, ns.Print
    local said = {}
    ns.Print = function(m) said[#said + 1] = m end
    local function build(keep)
        local p = ns.Util.RunSync(function() return ns.Planner.Build({ keep = keep }) end)
        ns.Planner.plan = p
        return p
    end
    local function at(level, done, quests)
        player.level, completed, log = level, {}, quests or {}
        for _, id in ipairs(done) do completed[id] = true end
        refresh()
        ns.Danger.Invalidate()
    end
    local function starts(p)
        local set = {}
        for _, st in ipairs(p.steps) do if st.quest > 0 then set[st.quest] = true end end
        return set
    end
    ns.SetMode("normal")
    ns.char.cleanup, ns.char.focus, ns.char.explore, ns.char.completionist = nil, nil, nil, nil
    ns.char.deferred, ns.char.dangerOk = {}, {}
    ns.profile.cleanupElite, ns.profile.cleanupDungeon = false, false
    ns.ExploreData = { zones = {} }
    ns.Planner.plan = nil

    at(10, {})
    check(not build().completionist, "completionist: off by default")
    Co.SetOn(true)
    local p = build()
    check(p.completionist and p.completionist.area == 14, "completionist: starts in the zone you stand in")
    local q = starts(p)
    check(q[1] and q[3] and q[5], "completionist: grey quests and chains are in")
    check(not q[2], "completionist: elites stay out with the toggle off")
    check(not q[11], "completionist: the next zone waits its turn")
    -- Quest 7 (mobs at level 13) is High danger at 10 and not at 11.
    check(Co.TooDangerous(ns.Data.Get(7), 10) and Co.ReturnLevel(ns.Data.Get(7), 10) == 11, "completionist: quest 7 comes back at 11")
    check(not q[7], "completionist: a dangerous quest is not routed")
    local listed
    for _, e in ipairs(p.cleanup.later) do if e.id == 7 then listed = e end end
    check(listed and listed.danger and listed.level == 11, "completionist: the dangerous quest is listed with its level")
    check(select(2, ns.Filter.Check(7, 10, true)) == Co.TOO_DANGEROUS, "completionist: /ws why gives the reason")
    ns.profile.autoAccept, ns.profile.autoAcceptOnlyRoute = true, true
    ns.Planner.plan = nil
    check(ns.AutoQuest.ShouldAccept(5) and not ns.AutoQuest.ShouldAccept(7), "completionist: accepts grey quests, not dangerous ones")
    ns.char.dangerOk[7] = true
    check(ns.Filter.Check(7, 10, true), "completionist: \"do it now\" overrides the wait")
    ns.char.dangerOk[7] = nil
    log[7] = { level = 12, complete = true, objectives = {} }
    refresh()
    check(starts(build())[7], "completionist: a finished dangerous quest is still handed in")

    -- Durotar done but for the dangerous quest: on to Mulgore, then back for it.
    local durotar = { 1, 3, 5, 6, 8, 10, 13, 40, 41, 90002 }
    at(10, durotar)
    said = {}
    p = build(true)
    check(p.completionist.area == 215 and starts(p)[11], "completionist: moves to the next zone, got " .. tostring(p.completionist.area))
    check(table.concat(said, "|"):find("more opens there at level 11"), "completionist: says when to come back: " .. table.concat(said, "|"))
    local back = Co.ComeBack()
    check(back[1] and back[1].area == 14 and back[1].opens == 11, "completionist: Durotar is on the come-back list")
    at(11, durotar)
    p = build(true)
    check(p.completionist.area == 215, "completionist: finishes the zone it is in first")
    durotar[#durotar + 1] = 11
    at(11, durotar)
    said = {}
    p = build(true)
    check(p.completionist.area == 14 and starts(p)[7], "completionist: comes back for the dangerous quest")
    check(table.concat(said, "|"):find("Back to "), "completionist: says it is going back")

    -- A far zone with one quest ready and more opening soon waits behind a new zone.
    do
        local saved = ns.char.completionist.visited
        ns.char.completionist.visited = { [14] = true }
        local me = ns.Geo.FromArea(215, 40, 40)
        local there = ns.Geo.FromArea(14, 52, 52)
        local function first(now, opens)
            return Co.Rank({ zones = { [14] = { area = 14, now = now, fresh = now, areas = 0, opens = opens, point = there },
                                       [215] = { area = 215, now = 6, fresh = 6, areas = 0, point = me } } }, me, 11)[1].area
        end
        check(first(1, 12) == 215, "completionist: no long trip back for one quest while more opens soon")
        check(first(5, 12) == 14, "completionist: goes back once a handful is ready")
        check(first(1, nil) == 14 and first(1, 20) == 14, "completionist: goes back when nothing more opens soon")
        ns.char.completionist.visited = saved
        -- The other side's home zones: no exploring, and no quests before the cap.
        local realFaction = ns.State.faction
        ns.State.faction = "Alliance"
        check(Co.EnemyHome(14) and #Co.MapAreas(14, 60) == 0, "completionist: enemy home zone is not explored")
        local z = { zones = { [14] = { area = 14, now = 9, fresh = 9, areas = 0, point = there } } }
        check(#Co.Rank(z, me, 11) == 0 and #Co.Rank(z, me, 60) == 1, "completionist: enemy home zone waits for the level cap")
        ns.State.faction = realFaction
        check(not Co.EnemyHome(14), "completionist: your own home zone is fine")
    end

    -- Zone orders. Durotar counts as level 10-20 here and Mulgore as 1-10.
    do
        local saved, realCount, realHistory, realLv = ns.char.completionist, Co.HISTORY_QUESTS, Co.History, ns.Explore.Levels
        ns.Explore.Levels = function(m) if m == 1411 then return 10, 20 end return 1, 10 end
        local function fresh(order)
            ns.profile.completionistOrder = order
            ns.char.completionist = { on = true, visited = {} }
            Co.last, said = nil, {}
        end
        at(11, { 1, 11 })
        Co.HISTORY_QUESTS = 1
        local h = Co.History(11, 14)
        check(#h == 2 and h[1].area == 215 and h[2].area == 14, "history: zones come from completed quests, lowest first")
        Co.HISTORY_QUESTS = 3
        check(#Co.History(11, 14) == 0, "history: a single errand does not count")
        Co.HISTORY_QUESTS = 1
        ns.Filter.raceLockedAreas[215] = { [95] = true }
        h = Co.History(11, 14)
        check(#h == 1 and h[1].area == 14, "history: another race's starting zone is left out")
        ns.Filter.raceLockedAreas[215] = nil
        Co.HISTORY_QUESTS = 3

        at(11, { 1 })
        Co.History = function() return { { area = 215 }, { area = 14 } } end
        fresh("history")
        p = build()
        check(p.completionist.area == 215, "history: the lowest zone comes first, not the one you stand in, got " .. tostring(p.completionist.area))
        check(table.concat(said, "|"):find("Catching up"), "history: says so")
        check(#Co.Queue() == 1 and Co.Queue()[1] == 14, "history: the higher zone is next")
        check(pcall(ns.Panels.render.cleanup) and Co.Status():find("Next: "), "history: shown in the tab and the summary")
        build(true)
        check(Co.Area() == 215 and #Co.Queue() == 1, "history: an update keeps the zone and the list")
        at(11, { 1, 11 })
        check(build(true).completionist.area == 14 and #Co.Queue() == 0, "history: then the next one up")
        Co.History = realHistory

        at(11, {})
        fresh("near")
        check(build().completionist.area == 14, "near: starts where you stand")
        fresh("level")
        p = build()
        check(p.completionist.area == 215 and Co.Queue()[1] == 14, "level: the lowest zone first, visited or not")
        check(pcall(ns.Panels.render.cleanup) and Co.Status():find("Next: "), "level: shown in the tab and the summary")
        ns.Explore.Levels = function(m) if m == 1411 then return 12, 20 end return 1, 10 end
        check(#Co.Queue() == 0, "level: a zone above your level is not on the list")
        -- A zone without quests still counts for its map.
        ns.Explore.Levels = function() return 1, 10 end
        at(11, { 11 })
        ns.ExploreData = { zones = { [1412] = { { "1:1:256:256", 0.40, 0.40, 728, "Mesa" } } } }
        fresh("level")
        local ov = ns.Util.RunSync(function() return Co.Overview(11) end)
        check(ov.zones[215] and ov.zones[215].now == 0 and ov.zones[215].areas == 1, "level: an unexplored zone counts without quests")
        fresh("near")
        ov = ns.Util.RunSync(function() return Co.Overview(11) end)
        check(not ov.zones[215] or ov.zones[215].areas == 0, "near: it does not")
        ns.ExploreData = { zones = {} }
        ns.HandleCommand("completionist level")
        check(Co.Order() == "level" and Co.On(), "level: /ws completionist level")
        ns.profile.completionistOrder = "bogus"
        check(Co.Order() == "history", "order: an unknown value falls back")
        ns.profile.completionistOrder = "history"
        ns.char.completionist, Co.HISTORY_QUESTS, ns.Explore.Levels, Co.last = saved, realCount, realLv, nil
    end

    -- Everything safe is done: grind to the level where the dangerous quest opens.
    at(10, durotar)
    p = build(true)
    check(p.completionist.area == nil and p.questSteps == 0 and p.unlockLevel == 11, "completionist: nothing safe left, opens at 11, got " .. tostring(p.unlockLevel))
    check(not starts(p)[7], "completionist: the dangerous quest is not forced")
    check(pcall(ns.UI.Refresh) and pcall(ns.Panels.render.cleanup), "completionist: card and tab render between zones")

    -- Map areas join the zone's route, wait in zones above you, and can be left out.
    ns.ExploreData = { zones = { [1411] = { { "1:1:256:256", 0.40, 0.40, 728, "Valley" }, { "2:2:256:256", 0.60, 0.60, 728, "Village" } } } }
    local explored = {}
    C_MapExplorationInfo = { GetExploredMapTextures = function() return explored end }
    local realLevels = ns.Explore.Levels
    ns.Explore.Levels = function() return 1, 10 end
    local function areas(pl) local n, first = 0, nil for _, st in ipairs(pl.steps) do if st.kind == "explore" then n = n + 1 first = first or st end end return n, first end
    at(10, {})
    p = build()
    check(areas(p) == 2 and starts(p)[1], "completionist: map areas and quests share the route")
    local order = {}
    for i, st in ipairs(p.steps) do order[i] = st.kind .. (st.key or st.quest) end
    local again = build(true)
    local same = #again.steps == #order
    for i, st in ipairs(again.steps) do if order[i] ~= st.kind .. (st.key or st.quest) then same = false end end
    check(same, "completionist: the order holds on an update")
    check(pcall(ns.UI.Refresh) and pcall(ns.Panels.render.cleanup) and pcall(ns.HandleCommand, "diag"), "completionist: card, tab and diag render")
    local _, first = areas(again)
    ns.UI.Skip(first.quest)
    check(areas(build()) == 1, "completionist: an area can be left out")
    ns.HandleCommand("unskip all")
    check(areas(build()) == 2, "completionist: and brought back")
    at(10, durotar)
    p = build()
    check(p.completionist.area == 14 and areas(p) == 2, "completionist: a zone is not done until its map is")
    ns.Explore.Levels = function() return 1, 20 end
    p = build()
    check(areas(p) == 0 and p.completionist.area == nil, "completionist: exploring a zone above you waits")
    ns.Explore.Levels = function() return 1, 10 end
    ns.profile.completionistExplore = false
    check(areas(build()) == 0, "completionist: exploring can be turned off")
    ns.profile.completionistExplore = true
    ns.Explore.Levels = realLevels

    -- Class training first still leads the route.
    at(10, {})
    ns.char.trainedLevel, ns.profile.trainFirst, ns.profile.trainStops = 0, true, true
    local realTrain = ns.Services.TrainStep
    ns.Services.TrainStep = function() return { quest = -1, kind = "train", point = ns.Geo.FromArea(14, 30, 30), work = 40, title = "Class training" } end
    check(build().steps[1].kind == "train", "completionist: class training first leads the route")
    ns.Services.TrainStep, ns.profile.trainFirst = realTrain, false

    -- A focus takes over, then the mode picks up again.
    ns.char.focus = { area = 14 }
    check(not build().completionist and ns.Filter.Check(7, 10, true), "completionist: a focus takes over")
    ns.char.focus = nil
    check(build().completionist, "completionist: picks up after the focus")
    ns.HandleCommand("completionist off")
    check(not Co.On() and not build().completionist, "completionist: /ws completionist off")

    ns.char.completionist = nil
    C_MapExplorationInfo = nil
    ns.ExploreData, ns.Print = realEx, realPrint
    ns.Planner.plan = nil
    at(10, {})
end

-- Recommended addons note
do
    local Ad = ns.Addons
    local oldA = C_AddOns
    local present = { LegacyForever = "off" }
    C_AddOns = { IsAddOnLoaded = function(n) return present[n] == "on" end,
                 DoesAddOnExist = function(n) return present[n] ~= nil end }
    ns.profile.addonIgnore = {}
    local printed = {}
    local oldPrint = ns.Print
    ns.Print = function(m) printed[#printed + 1] = m end
    ns.profile.addonWarnings = true
    Ad.Warn()
    local all = table.concat(printed, "|")
    check(all:find("Shortest Path Forever is not installed") and all:find("Legacy Forever is installed but turned off")
        and all:find("addons warn off"), "login note names missing and disabled addons: " .. all)
    printed = {}
    SlashCmdList.WAYSTRIDE("addons ignore spf")
    printed = {}
    Ad.Warn()
    all = table.concat(printed, "|")
    check(not all:find("Shortest") and all:find("Legacy Forever"), "ignored addon left out: " .. all)
    present.LegacyForever = "on"
    printed = {}
    Ad.Warn()
    check(#printed == 0, "nothing to say when the rest are running")
    SlashCmdList.WAYSTRIDE("addons ignore spf off")
    SlashCmdList.WAYSTRIDE("addons warn off")
    printed = {}
    Ad.Warn()
    check(#printed == 0 and not ns.profile.addonIgnore.spf, "opt-out silences the note")
    printed = {}
    SlashCmdList.WAYSTRIDE("addons")
    check(table.concat(printed, "|"):find("Shortest Path Forever"), "/ws addons still lists them")
    check(table.concat(printed, "|"):find("curseforge.com/wow/addons/shortest%-path%-forever"), "CurseForge link included")
    local shown
    local oldShow = ns.Share.ShowText
    ns.Share.ShowText = function(t, body) shown = body end
    SlashCmdList.WAYSTRIDE("addons")
    check(shown and shown:find("curseforge.com/wow/addons/legacy%-forever"), "copy window lists the links")
    check(shown and shown:find("Required") and shown:find("addons/questie") and shown:find("Optional")
        and shown:find("addons/tomtom") and shown:find("addons/waypointui"), "window lists required and optional addons too")
    ns.Share.ShowText = oldShow
    ns.profile.addonWarnings = true
    ns.Print = oldPrint
    C_AddOns = oldA
end

-- The merchant list: item and reason on their own lines, a small Buy button
;(function()
    local Sh, made, oldCreate, oldMerchant = ns.Shopping, {}, CreateFrame, MerchantFrame
    local function thing()
        local t = { kids = {}, shown = true }
        return setmetatable(t, { __index = function(_, k)
            if k == "CreateFontString" then return function() local f = thing(); t.kids[#t.kids + 1] = f; return f end end
            if k == "SetText" then return function(self, v) self.said = v end end
            if k == "SetWidth" then return function(self, v) self.wide = v end end
            if k == "SetSize" then return function(self, a) self.wide = a end end
            if k == "SetScript" then return function(self, e, f) self["on" .. e] = f end end
            if k == "GetStringHeight" then return function() return 12 end end
            if k == "Hide" then return function(self) self.shown = false end end
            if k == "Show" then return function(self) self.shown = true end end
            if k == "item" or k == "why" or k == "buy" or k == "up" then return nil end
            return function() end
        end })
    end
    MerchantFrame = thing()
    CreateFrame = function() local f = thing(); made[#made + 1] = f; return f end
    Sh.ShowPanel({ "For your quests:" }, { { index = 1, qty = 1, link = "1 [Fine Thread]", text = "for Bartolo's Yeti Fur Cloak" }, { index = 2, qty = 3, link = "3 [Soothing Spices]", text = "for Soothing Spices" } })
    local p, a, b = made[1], made[2], made[4]
    check(a and a.item.said == "[Fine Thread]" and a.why.said == "For Bartolo's Yeti Fur Cloak" and a.buy.said == "Buy", "merchant: item, reason and button apart: " .. tostring(a and a.item and a.item.said))
    check(b and b.item.said == "3 [Soothing Spices]", "merchant: how many, when more than one")
    check(a.item.wide + a.buy.wide <= a.wide and a.wide < p.wide, "merchant: the text stays clear of the button, the row inside the panel")
    local bought, was = nil, Sh.BuyExtra
    Sh.BuyExtra = function(up) bought = up.index end
    b.buy.onClick, bought = b.buy.onOnClick, nil; b.buy.onClick(); check(bought == 2 and not b.shown and a.shown, "merchant: Buy buys that one")
    Sh.BuyExtra, CreateFrame, MerchantFrame = was, oldCreate, oldMerchant
end)()

-- No two settings on top of each other
;(function()
    local bad, prev = {}, nil
    for _, r in ipairs(ns.Settings.rows) do
        if prev then
            local pair = prev[3] == 1 and r[3] == 2 and prev[2] == r[2]
            if not pair and prev[2] - r[2] < 14 then bad[#bad + 1] = prev[1] .. " / " .. r[1] end
        end
        prev = r
    end
    check(#ns.Settings.rows > 60 and #bad == 0, "settings overlap: " .. table.concat(bad, "; "))
end)()

-- Settings profiles per character
do
    local saveDB, saveProfile, saveName = WaystrideDB, ns.profile, ns.profileName
    local oldUnitName, oldRealm = UnitName, GetRealmName
    local who = "Raven"
    UnitName = function() return who end
    GetRealmName = function() return "Forever" end
    -- Before profiles: one shared table. Each character starts from a copy of it.
    WaystrideDB = { profile = { arrow = "tomtom", autoFlight = false } }
    ns.Fire("ADDON_LOADED", "Waystride")
    check(ns.profileName == "Raven - Forever" and ns.profile.arrow == "tomtom" and ns.profile.autoFlight == false
        and ns.profile.runSpeed == 7, "first profile copies the old shared settings, defaults filled")
    ns.profile.arrow = "spf"
    who = "Nibbler"
    ns.Fire("ADDON_LOADED", "Waystride")
    check(ns.profileName == "Nibbler - Forever" and ns.profile.arrow == "tomtom", "second character has its own profile")
    ns.profile.killsPanel = false
    who = "Raven"
    ns.Fire("ADDON_LOADED", "Waystride")
    check(ns.profile.arrow == "spf", "first character keeps its own change")
    -- Copy, share, new, reset, delete
    check(ns.CopyProfile("Nibbler - Forever") and ns.profile.arrow == "tomtom" and ns.profile.killsPanel == false
        and ns.profileName == "Raven - Forever", "copy brings another profile's settings in")
    check(WaystrideDB.profiles["Nibbler - Forever"].arrow == "tomtom", "copy leaves the source alone")
    ns.profile.arrow = "own"
    check(WaystrideDB.profiles["Nibbler - Forever"].arrow == "tomtom", "copies are not linked")
    check(ns.UseProfile("Nibbler - Forever") and ns.profileName == "Nibbler - Forever", "switch to another profile")
    check(#ns.ProfileUsers("Nibbler - Forever") == 2, "two characters share it")
    local ok, why = ns.DeleteProfile("Nibbler - Forever")
    check(not ok and why:find("Nibbler"), "can't delete a profile another character is on")
    check(ns.NewProfile("Hardcore") and ns.profileName == "Hardcore" and ns.profile.arrow == "tomtom", "new profile copies current settings")
    ns.profile.arrow = "off"
    ns.ResetProfile()
    check(ns.profile.arrow == "auto" and ns.profileName == "Hardcore", "reset puts defaults back")
    check(ns.DeleteProfile("Raven - Forever"), "an unused profile can be deleted")
    check(ns.FindProfile("hard") == "Hardcore", "profiles found by part of the name")
    -- Commands and the settings menu
    local printed = {}
    local oldPrint = ns.Print
    ns.Print = function(m) printed[#printed + 1] = m end
    SlashCmdList.WAYSTRIDE("profile list")
    SlashCmdList.WAYSTRIDE("profile use nibbler")
    ns.Print = oldPrint
    check(table.concat(printed, "|"):find("Hardcore") and ns.profileName == "Nibbler - Forever", "/ws profile list and use")
    local labels = {}
    local function node()
        local n = {}
        function n:CreateTitle(t) labels[#labels + 1] = t end
        function n:CreateButton(t) labels[#labels + 1] = t; return node() end
        return n
    end
    MenuUtil = { CreateContextMenu = function(_, gen) gen(nil, node()) end }
    check(pcall(ns.Settings.ProfileMenu, {}) and table.concat(labels, "|"):find("Copy settings from"), "profile menu builds")
    MenuUtil = nil
    -- Back to the test's own settings
    UnitName, GetRealmName = oldUnitName, oldRealm
    WaystrideDB, ns.profile, ns.profileName = saveDB, saveProfile, saveName
end

-- Main quests mode
do
    local M, Co = ns.Main, ns.Completionist
    local realPrint, realLevels, savedPlan = ns.Print, ns.Explore.Levels, ns.Planner.plan
    local said = {}
    ns.Print = function(m) said[#said + 1] = tostring(m) end
    ns.SetMode("normal")
    ns.char.cleanup, ns.char.focus, ns.char.explore, ns.char.completionist, ns.char.mainQuests = nil, nil, nil, nil, nil
    ns.char.deferred, ns.char.dangerOk, ns.char.routeSeed = {}, {}, 5
    player.level, completed, log = 10, {}, {}
    refresh()
    ns.Danger.Invalidate()
    local function build()
        ns.Planner.plan = nil
        ns.Planner.plan = ns.Util.RunSync(function() return ns.Planner.Build({}) end)
        return ns.Planner.plan
    end

    -- One choice of three; each switches the others off.
    check(M.Style() == "leveling" and not build().main, "main: leveling is the default")
    M.SetStyle("completionist")
    check(Co.On() and M.Style() == "completionist", "main: completionist can be picked")
    M.SetStyle("main")
    check(M.Active() and not Co.On() and M.Style() == "main", "main: replaces completionist")
    Co.SetOn(true)
    check(not M.On(), "main: completionist replaces main")
    M.SetStyle("leveling")
    check(not Co.On() and not M.On(), "main: leveling turns both off")
    M.SetStyle("main")
    ns.char.focus = { area = 14 }
    check(not M.Active(), "main: a focus takes over while it is on")
    ns.char.focus = nil

    local p = build()
    local n = 0
    for _ in pairs(p.quests) do n = n + 1 end
    check(p.main and p.main.main + p.main.side == n and p.main.main > 0, "main: the route counts main and side quests")

    -- Classes of quest, on made-up targets: 3 needs 1.
    M.targets = { [3] = { kind = "leads", area = 215 } }
    M.Prepare() -- same key: keeps the targets, finds what opens them
    check(M.Is(3) and M.Is(1) and not M.Is(7), "main: prerequisites of a main quest are main")
    check(M.Why(3):find("leads to") and M.Why(1):find("opens ") and M.Why(7) == nil, "main: gives the reason")
    check(M.CardLine(3):find("Main quest") and M.CardLine(7):find("Side quest"), "main: the card says main or side")
    completed[1] = true
    refresh()
    M.Prepare()
    check(not M.Is(1), "main: a finished prerequisite no longer counts")
    completed[1] = nil
    refresh()

    -- A quest into a zone above you waits.
    ns.Explore.Levels = function() return 13, 20 end
    check(M.TooEarly(3, 10) and not M.TooEarly(3, 11), "main: waits for the next zone's level")
    ns.SetMode("hardcore")
    check(M.TooEarly(3, 12) and not M.TooEarly(3, 13), "main: hardcore waits for the zone's lowest level")
    ns.SetMode("normal")
    ns.Explore.Levels = realLevels
    check(not M.TooEarly(1, 1), "main: only quests that lead out wait for a zone")

    -- Each character its own taste, steady and bounded.
    local a, differ = M.Lean(1, 14), false
    check(a == M.Lean(1, 14), "main: taste is steady")
    for seed = 1, 50 do
        ns.char.routeSeed = seed
        local v = M.Lean(1, 14)
        if v ~= a then differ = true end
        check(v > 0.55 and v < 1.57, "main: taste stays bounded, got " .. v)
    end
    check(differ, "main: characters differ")

    -- Going elsewhere plans again; getting closer or staying does not.
    M.targets = nil
    p = build()
    local realPoint, realTravel = ns.Geo.PlayerPoint, ns.Geo.TravelTime
    local away = 100
    ns.Geo.PlayerPoint = function() return { area = 14 } end
    ns.Geo.TravelTime = function() return away end
    check(not ns.Planner.Wandered(), "main: first look only takes note")
    away = 50
    check(not ns.Planner.Wandered(), "main: closer is on the way")
    away = 160
    check(not ns.Planner.Wandered(), "main: a small detour is fine")
    UnitOnTaxi = function() return true end
    away = 900
    check(not ns.Planner.Wandered(), "main: not while flying")
    UnitOnTaxi = nil
    check(ns.Planner.Wandered(), "main: leaving the route is noticed")
    -- The menu, the command and the step card.
    local labels, clicks = {}, {}
    local function node()
        local x = {}
        function x:CreateTitle(s) labels[#labels + 1] = s end
        function x:CreateDivider() end function x:CreateCheckbox() end
        function x:CreateButton(s, f) labels[#labels + 1] = s; clicks[s] = f; return node() end
        return x
    end
    MenuUtil = { CreateContextMenu = function(_, gen) gen(nil, node()) end }
    ns.Focus.OpenMenu({})
    MenuUtil = nil
    check(table.concat(labels, "|"):find("Main quests %(side quests on the way%)  %(on%)"), "main: the menu marks the mode")
    clicks["Completionist (every zone, one by one)"]()
    check(M.Style() == "completionist", "main: the menu switches mode")
    SlashCmdList.WAYSTRIDE("main on")
    check(M.Style() == "main", "main: /ws main on")
    said = {}
    SlashCmdList.WAYSTRIDE("main")
    check(#said > 0 and said[1]:find("ain quests"), "main: /ws main reports")
    SlashCmdList.WAYSTRIDE("main off")
    check(M.Style() == "leveling", "main: /ws main off")
    M.SetStyle("leveling")
    ns.Planner.plan = p
    check(not ns.Planner.Wandered(), "main: other modes keep their route")
    ns.Geo.PlayerPoint, ns.Geo.TravelTime = realPoint, realTravel

    ns.Print, ns.Planner.plan, ns.char.routeSeed = realPrint, savedPlan, nil
end

-- Gear ratings, reward choice by spec, and auto-equip (a function: the main chunk is near Lua's 200 locals)
;(function()
    local G = ns.Gear
    local keep = { GetItemInfo = GetItemInfo, inv = GetInventoryItemLink, C_Container = C_Container, C_Item = C_Item, print = ns.Print,
                   after = C_Timer.After, classFile = ns.State.classFile, level = ns.State.level, equip = ns.profile.autoEquip,
                   combat = InCombatLockdown, time = GetTime, spec = ns.char.gearSpec, reward = ns.profile.rewardChoice }
    local items, worn, bag, cursor, said, moves, combat, clock = {}, {}, {}, nil, {}, 0, false, 1000
    ns.Print = function(m) said[#said + 1] = m end
    InCombatLockdown = function() return combat end
    GetTime = function() clock = clock + 0.01 return clock end
    local function item(id, loc, class, sub, stats, extra)
        local link = "item:" .. id
        items[link] = { loc = loc, class = class, sub = sub, stats = stats, bind = 1, price = 10, req = 1, ilvl = 10 }
        for k, v in pairs(extra or {}) do items[link][k] = v end
        return link
    end
    GetItemInfo = function(l) local i = items[l] if not i then return nil end
        return l, l, 2, i.ilvl, i.req, "", "", 1, i.loc, 0, i.price, i.class, i.sub, i.bind end
    C_Item = { GetItemStats = function(l) return items[l] and items[l].stats end }
    GetInventoryItemLink = function(_, slot) return worn[slot] end
    C_Container = {
        GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
        GetContainerNumFreeSlots = function(b) if b ~= 0 then return 0, 0 end local n = 16 for _ in pairs(bag) do n = n - 1 end return n, 0 end,
        GetContainerItemInfo = function(b, s) local e = b == 0 and bag[s]
            return e and { hyperlink = e.link, itemID = tonumber(e.link:match("%d+")), isBound = not e.unbound, quality = 2 } or nil end,
        PickupContainerItem = function(_, s) cursor = s end,
    }
    GetCursorInfo = function() return cursor and "item" or nil end
    ClearCursor = function() cursor = nil end
    local function put(link) for s = 1, 16 do if not bag[s] then bag[s] = { link = link } return s end end end
    local function wear(slot, link) worn[slot] = link; ns.Fire("PLAYER_EQUIPMENT_CHANGED", slot) end
    local refuse
    EquipCursorItem = function(slot)
        moves = moves + 1
        if refuse then return end
        local e = bag[cursor]
        bag[cursor], cursor = nil, nil
        if worn[slot] then put(worn[slot]) end
        -- The whole swap happens first, then the events.
        local other = slot == 16 and 17 or slot == 17 and 16
        local twoHands = slot == 16 and e.link or worn[16]
        local clears = other and worn[other] and twoHands and items[twoHands].loc == "INVTYPE_2HWEAPON"
        if clears then put(worn[other]); worn[other] = nil end
        worn[slot] = e.link
        if clears then wear(other, nil) end
        wear(slot, e.link)
    end
    local function reset(cls, spec, level)
        worn, bag, cursor, said, moves, combat, refuse = {}, {}, nil, {}, 0, false, nil
        ns.profile.autoEquip = "off"
        ns.State.classFile, ns.State.level = cls, level or 20
        ns.char.gearLeave, ns.char.questGear = nil, nil
        G.Forget(true); G.SetSpec(spec or "auto"); G.ResetLeft()
        ns.Fire("PLAYER_ENTERING_WORLD")
    end
    local function has(link) for _, e in pairs(bag) do if e.link == link then return true end end return false end
    local function near(a, b) return a and math.abs(a - b) < 0.01 end

    -- Every class: three specs, sane weights, a default
    for cls, specs in pairs(G.WEIGHTS) do
        ns.State.classFile = cls
        local spec, from = G.Spec()
        check(#specs == 3 and spec and from == "default", cls .. " has three specs and a leveling default")
    end

    -- Stats: rating to percent, spell damage counts as healing, ranged DPS apart
    reset("WARRIOR", "arms")
    local ring = item(1, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_CRIT_RATING_SHORT = 14, ITEM_MOD_STRENGTH_SHORT = 2 })
    check(near(G.Rating(ring), 15), "14 crit rating is 1% (13) plus 2 strength: " .. tostring(G.Rating(ring)))
    local robe = item(2, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 10, RESISTANCE0_NAME = 20 })
    check(G.Stats(robe).HEAL == 10 and G.Stats(robe).ARMOR == 20, "damage and healing counts for both")
    local bow = item(3, "INVTYPE_RANGED", 2, 2, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 })
    check(near(G.Rating(bow), 2), "a warrior's bow is not rated like a sword")

    -- Spec: talents, then your own choice
    local spent = { 5, 11, 0 }
    C_ClassTalents = { GetActiveConfigID = function() return 7 end }
    C_Traits = { GetConfigInfo = function() return { treeIDs = { 1 } } end,
        GetGroupDisplayInfoByTreeID = function() return { { groupID = 50 }, { groupID = 40 }, { groupID = 60 } } end,
        GetGroupCurrencyInfo = function() return { { traitNodeGroupID = 40, currencyInfos = { { spent = spent[2] } } },
            { traitNodeGroupID = 50, currencyInfos = { { spent = spent[1] } } }, { traitNodeGroupID = 60, currencyInfos = {} } } end }
    reset("WARRIOR")
    local spec, from = G.Spec()
    check(spec.key == "fury" and from == "talents", "spec comes from the tree with the most points")
    spent = { 5, 5, 0 }; ns.Fire("TRAIT_CONFIG_UPDATED")
    check(select(2, G.Spec()) == "default", "a tie falls back to the leveling spec")
    ns.HandleCommand("gear protection")
    spec, from = G.Spec()
    check(spec.key == "protection" and from == "chosen", "/ws gear <spec> picks the spec")
    check(not G.SetSpec("frost"), "another class's spec is refused")
    C_ClassTalents, C_Traits = nil, nil

    -- The same two rewards, two specs, two answers
    local str = item(10, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_STRENGTH_SHORT = 8 })
    local heal = item(11, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_SPIRIT_SHORT = 3 }, { price = 500 })
    local function choose(...) local l = { ... } return ns.AutoQuest.ChooseReward(#l, function(i) return l[i] end) end
    ns.profile.rewardChoice = "upgrade"
    reset("PALADIN", "retribution"); check(choose(str, heal) == 1, "retribution takes strength")
    reset("PALADIN", "holy")
    local idx, why, gain = choose(str, heal)
    check(idx == 2 and why == "upgrade" and gain:find("for Holy"), "holy takes intellect: " .. tostring(why) .. " " .. tostring(gain))
    ns.profile.rewardChoice = "ask"
    idx, why = choose(str, heal)
    check(idx == nil and why:find("item:11", 1, true), "ask names the best one and leaves the choice")
    ns.profile.rewardChoice = "value"
    reset("PALADIN", "retribution"); check(choose(str, heal) == 2, "most gold ignores ratings")
    ns.profile.rewardChoice = "upgrade"
    local great = item(12, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_STRENGTH_SHORT = 30 })
    wear(5, great)
    idx, why = choose(str, heal); check(idx == 2 and why == "sells for most", "no upgrade: the most valuable")
    local trinket = item(13, "INVTYPE_TRINKET", 4, 0, {})
    worn[13], worn[14] = ring, ring
    items[trinket].price = 700
    idx, why = choose(str, trinket)
    check(idx == 2 and why == "sells for most", "a trinket it cannot rate goes by its price")
    items[trinket].price = 1
    check(choose(str, trinket) == 1, "and is left when the other sells for more")
    -- Only gear the class can use is an upgrade, however good; the price decides the rest.
    reset("MAGE", "frost", 20)
    local plate = item(14, "INVTYPE_CHEST", 4, 3, { ITEM_MOD_INTELLECT_SHORT = 50 }, { price = 20 })
    local junk = item(15, "INVTYPE_CHEST", 4, 1, {}, { price = 90 })
    local far = item(16, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_INTELLECT_SHORT = 50 }, { price = 30, req = 25 })
    idx, why = choose(plate, junk, far)
    check(idx == 2 and why == "sells for most", "mail and a level 25 robe are no upgrade for a level 20 mage: " .. tostring(idx) .. " " .. tostring(why))
    -- Tower Defense: leather bracers (1 stamina, 28 armor) or mail legs, for a hunter below 40.
    reset("HUNTER", "beast-mastery", 11)
    local bracers = item(263338, "INVTYPE_WRIST", 4, 2, { ITEM_MOD_STAMINA_SHORT = 1, RESISTANCE0_NAME = 28 }, { price = 20 })
    local legs = item(263340, "INVTYPE_LEGS", 4, 3, { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 113 }, { price = 60 })
    local old = item(7277, "INVTYPE_WRIST", 4, 2, { RESISTANCE0_NAME = 21 })
    wear(9, old)
    idx, why = choose(bracers, legs)
    check(idx == 1 and why == "upgrade", "bracers three times as good are an upgrade: " .. tostring(why))
    local same = item(7278, "INVTYPE_WRIST", 4, 2, { RESISTANCE0_NAME = 28 })
    check(not G.Compare(same).upgrade, "7 more armor alone is not")
    wear(9, bracers)
    idx, why = choose(bracers, legs)
    check(idx == 1 and why == "sells for most of those you can wear", "no upgrade: not the mail legs, though they sell for more: " .. tostring(why))
    check(choose(legs, plate) == 1, "nothing wearable: the most valuable")
    ns.profile.rewardChoice = "value"
    check(choose(bracers, legs) == 2, "most gold still takes the most valuable")
    ns.profile.rewardChoice = "upgrade"
    reset("HUNTER", "beast-mastery", 40); wear(7, item(263341, "INVTYPE_LEGS", 4, 2, { ITEM_MOD_AGILITY_SHORT = 1 }))
    check(choose(bracers, legs) == 2, "at 40 the mail legs count")
    reset("MAGE", "frost", 20)
    -- A stack is worth all of it.
    local potion = item(17, "", 0, 0, {}, { price = 25 })
    idx = ns.AutoQuest.ChooseReward(2, function(i) return i == 1 and junk or potion end, function(i) return i == 2 and 5 or 1 end)
    check(idx == 2, "five potions at 25 sell for more than one robe at 90")
    -- Rewards that load late: picked once they are there, not handed back to you.
    do
        local old = { n = GetNumQuestChoices, link = GetQuestItemLink, info = GetQuestItemInfo, got = GetQuestReward, id = GetQuestID, after = C_Timer.After, turn = ns.profile.autoTurnIn }
        local queue, got, open = {}, nil, 5
        local function run() local q = queue queue = {} for _, fn in ipairs(q) do fn() end end
        C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
        ns.profile.autoTurnIn = true
        GetNumQuestChoices, GetQuestItemInfo = function() return 2 end, function(_, i) return "x", 1, i == 2 and 5 or 1 end
        GetQuestItemLink = function(_, i) return i == 1 and junk or potion end
        GetQuestReward, GetQuestID = function(i) got = i end, function() return open end
        local late = items[potion]; items[potion] = nil
        ns.Fire("QUEST_COMPLETE"); run(); run()
        check(got == nil, "waits while a reward loads")
        items[potion] = late; run(); run()
        check(got == 2, "then takes it by itself: " .. tostring(got))
        got, items[potion] = nil, nil
        ns.Fire("QUEST_COMPLETE"); ns.Fire("QUEST_FINISHED"); items[potion] = late; run(); run()
        check(got == nil, "not when you closed the window meanwhile")
        items[potion] = nil
        ns.Fire("QUEST_COMPLETE"); for _ = 1, 20 do run() end
        check(got == nil and #queue == 0, "gives up in the end when it never loads")
        items[potion] = late
        GetNumQuestChoices, GetQuestItemLink, GetQuestItemInfo, GetQuestReward, GetQuestID, C_Timer.After, ns.profile.autoTurnIn = old.n, old.link, old.info, old.got, old.id, old.after, old.turn
    end
    -- Usable or not is only remembered once the tooltip has loaded.
    do
        local usable = false
        C_Item.IsUsableItem = function() return usable end
        reset("MAGE", "frost", 20)
        local wand = item(18, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_INTELLECT_SHORT = 9 })
        check(choose(wand, junk) == 2, "not usable as far as the client knows yet")
        usable = true
        check(choose(wand, junk) == 1, "asked again once it has loaded")
        C_Item.IsUsableItem = nil
    end
    reset("PALADIN", "retribution"); worn[13], worn[14] = ring, ring
    worn[13], worn[14] = nil, nil
    local plate = item(14, "INVTYPE_CHEST", 4, 4, { ITEM_MOD_STRENGTH_SHORT = 90 })
    check(G.Compare(plate) == nil, "plate below 40 is not an option")
    local high = item(15, "INVTYPE_CHEST", 4, 1, { ITEM_MOD_STRENGTH_SHORT = 90 }, { req = 30 })
    check(G.Compare(high) == nil, "gear above your level is not an option")

    -- Weapons are weighed as a pair
    reset("WARRIOR", "arms")
    local sword = item(20, "INVTYPE_WEAPON", 2, 7, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10 })
    local shield = item(21, "INVTYPE_SHIELD", 4, 6, { RESISTANCE0_NAME = 400, ITEM_MOD_STAMINA_SHORT = 4 })
    local axe2 = item(22, "INVTYPE_2HWEAPON", 2, 1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 15 })
    local axeBad = item(23, "INVTYPE_2HWEAPON", 2, 1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10.5 })
    worn[16], worn[17] = sword, shield; G.Forget()
    local c = G.Compare(axe2)
    check(c.upgrade and near(c.gain, 105 - (70 + 6 + 1.8)), "a two-hander is weighed against both hands: " .. c.text)
    check(not G.Compare(axeBad).upgrade, "a two-hander that only beats the main hand is no upgrade")
    ns.profile.autoEquip = "all"; put(axe2); G.Run()
    check(worn[16] == axe2 and not worn[17] and has(sword) and has(shield), "auto-equip swaps the pair for the two-hander")
    check(moves == 1, "and does not swap back, moves " .. moves)
    G.SetSpec("protection")
    reset("WARRIOR", "protection"); worn[16], worn[17] = sword, shield; G.Forget()
    ns.profile.autoEquip = "all"; put(axe2); G.Run()
    check(worn[16] == sword, "a tank keeps the shield")
    -- A pair waiting in the bags replaces a two-hander, one hand at a time
    reset("WARRIOR", "protection"); worn[16] = axeBad; ns.Fire("PLAYER_ENTERING_WORLD")
    local good = item(24, "INVTYPE_WEAPON", 2, 7, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9 })
    put(good); put(shield); ns.profile.autoEquip = "all"; G.Run()
    check(worn[16] == good and worn[17] == shield, "sword and shield replace a two-hander: " .. tostring(worn[16]) .. " " .. tostring(worn[17]))
    -- Something in your bags is not this item's gain
    reset("WARRIOR", "arms"); worn[16] = good; put(axe2); G.Forget()
    local held = item(25, "INVTYPE_HOLDABLE", 4, 0, { ITEM_MOD_STAMINA_SHORT = 1 })
    check(not G.Compare(held).upgrade, "a trinket of an off hand gets no credit for the axe in your bags")
    -- No room for the off hand
    reset("WARRIOR", "arms"); worn[16], worn[17] = sword, shield; put(axe2)
    for _ = 2, 16 do put(item(99, "INVTYPE_NON_EQUIP", 15, 0, {})) end
    ns.profile.autoEquip = "all"; G.Forget(); G.Run()
    check(moves == 0, "full bags: the two-hander waits")

    -- Auto-equip rules
    reset("ROGUE", "combat")
    local r1 = item(30, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 5 })
    local r2 = item(31, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 1 })
    local r3 = item(32, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 3 })
    worn[11], worn[12] = r1, r2; put(r3)
    ns.Fire("BAG_UPDATE_DELAYED"); check(moves == 0, "off by default: nothing is equipped")
    combat = true; ns.profile.autoEquip = "all"; ns.Fire("BAG_UPDATE_DELAYED"); check(moves == 0, "nothing moves in combat")
    MerchantFrame = { IsShown = function() return true end }
    combat = false; ns.Fire("PLAYER_REGEN_ENABLED"); check(moves == 0, "nothing moves at a merchant")
    MerchantFrame = nil; ns.Fire("MERCHANT_CLOSED")
    check(worn[11] == r1 and worn[12] == r3 and moves == 1, "the weaker ring is replaced once you are free")
    -- You take it off again: it stays off
    for s, e in pairs(bag) do if e.link == r2 then bag[s] = nil end end
    put(r3); wear(12, r2); ns.Fire("BAG_UPDATE_DELAYED")
    check(worn[12] == r2 and moves == 1, "what you take off for something weaker stays off")
    G.ResetLeft(); check(worn[12] == r3, "/ws gear reset allows it again")
    -- Bind on equip: told once, never put on
    reset("ROGUE", "combat"); worn[12], worn[11] = r2, r1; ns.Fire("PLAYER_ENTERING_WORLD")
    local boe = item(33, "INVTYPE_FINGER", 4, 0, { ITEM_MOD_AGILITY_SHORT = 9 }, { bind = 2 })
    bag[1] = { link = boe, unbound = true }; said = {}
    ns.profile.autoEquip = "all"; G.Run(); G.Run()
    check(moves == 0 and #said == 1 and said[1]:find("bind", 1, true), "an unbound upgrade is mentioned once, not equipped")
    -- Quest rewards only
    reset("ROGUE", "combat"); worn[11], worn[12] = r2, r2; ns.Fire("PLAYER_ENTERING_WORLD")
    ns.profile.autoEquip = "quest"; put(r3); G.Run(); check(moves == 0, "quest mode leaves other loot alone")
    local oldN, oldL, oldR = GetNumQuestChoices, GetQuestItemLink, GetNumQuestRewards
    GetNumQuestChoices = function() return 0 end
    GetNumQuestRewards = function() return 1 end
    GetQuestItemLink = function(kind) return kind == "reward" and r1 or nil end
    ns.Fire("QUEST_COMPLETE"); put(r1); ns.Fire("BAG_UPDATE_DELAYED")
    check((worn[11] == r1 or worn[12] == r1) and has(r3), "quest mode puts on the quest reward")
    GetNumQuestChoices, GetQuestItemLink, GetNumQuestRewards = oldN, oldL, oldR
    -- The game refuses, and another addon that disagrees
    reset("ROGUE", "combat"); put(r1); refuse = true; ns.profile.autoEquip = "all"
    for _ = 1, 6 do G.Run() end
    check(moves == 2 and not cursor, "gives up after two refusals with an empty cursor, tried " .. moves)
    reset("ROGUE", "combat"); worn[11], worn[12] = r1, r2; ns.Fire("PLAYER_ENTERING_WORLD"); put(r3); ns.profile.autoEquip = "all"; G.Run()
    for _ = 1, 5 do
        for s, e in pairs(bag) do if e.link == r2 then bag[s] = nil; put(worn[12]); wear(12, r2) end end
        ns.Fire("BAG_UPDATE_DELAYED")
    end
    check(moves == 1, "does not trade places forever with another gear addon, moves " .. moves)
    -- Hunter: no gun with arrows; no weapon swaps while fishing
    reset("HUNTER", "beast-mastery")
    local gun = item(40, "INVTYPE_RANGEDRIGHT", 2, 3, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 20 })
    local bow2 = item(41, "INVTYPE_RANGED", 2, 2, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 15 })
    worn[18] = bow; put(gun); put(bow2); ns.profile.autoEquip = "all"; G.Forget(); G.Run()
    check(worn[18] == bow2, "takes the bow, not the gun it has no bullets for")
    reset("HUNTER", "survival")
    worn[16] = item(42, "INVTYPE_2HWEAPON", 2, 20, {}); put(axe2); ns.profile.autoEquip = "all"; G.Forget(); G.Run()
    check(moves == 0, "keeps the fishing pole in hand")

    -- Spellbook proficiency beats the class table; red tooltip lines rule an item out
    reset("SHAMAN", "enhancement"); worn[16] = nil
    local book = { [198] = true, [227] = true }
    C_SpellBook = { IsSpellKnown = function(id) return book[id] or false end }
    G.Forget(true); check(G.Compare(axe2) == nil, "an unlearned two-handed axe is not an option")
    book[197] = true; ns.Fire("SPELLS_CHANGED"); check(G.Compare(axe2) ~= nil, "it is once learned")
    C_SpellBook = nil; G.Forget(true)
    C_TooltipInfo = { GetHyperlink = function() return { lines = { { leftText = "Classes: Mage", leftColor = { r = 1, g = 0.125, b = 0.125 } } } } end }
    check(G.Compare(axe2) == nil, "a red tooltip line rules it out")
    C_TooltipInfo = nil; G.Forget(true)

    -- Tooltip and status text
    reset("ROGUE", "combat"); worn[11], worn[12] = r1, r2; put(r3)
    check((G.TooltipLine(r3) or ""):find("3.0 for Combat", 1, true) and G.TooltipLine(r3):find("+2.0", 1, true), "tooltip shows rating and gain: " .. tostring(G.TooltipLine(r3)))
    check(not G.TooltipLine(r1):find("%("), "worn items show the rating alone")
    local text = table.concat(G.Status(), "\n")
    check(text:find("Total: 6.0", 1, true) and text:find("Upgrade in your bags: item:32", 1, true), "/ws gear lists the total and bag upgrades")
    check(ns.Gear.Breakdown(r1)[1].name == "Agility" and ns.Gear.Breakdown(r1)[1].value == 5, "breakdown names the stats that count")

    -- The gear window
    local GP = ns.GearPanel
    local function capture(o) o.SetText = function(self, t) self.text = tostring(t) end o.SetShown = function(self, v) self.on = v end
        o.SetEnabled = function(self, v) self.able = v end end
    for _, r in pairs(GP.rows) do for _, k in ipairs({ "name", "rating", "gain", "upIcon", "equip" }) do capture(r[k]) end end
    capture(GP.status)
    GP.frame.IsShown = function() return true end
    local pole = item(43, "INVTYPE_2HWEAPON", 2, 20, {})
    put(pole); bag[9] = { link = boe, unbound = true }
    G.Forget(); GP.Refresh()
    local row = GP.rows[12]
    check(row.name.text:find("item:31", 1, true) and row.rating.text == "1.0", "a row shows the item and its rating")
    check(row.upIcon.on and row.gain.text:find("+8.0", 1, true) and row.gain.text:find("binds", 1, true), "the best upgrade shows, marked when it binds: " .. row.gain.text)
    check(not GP.rows[11].equip.on and not GP.rows[16].equip.on, "no button without an upgrade, or for a fishing pole")
    check(GP.rows[5].name.text:find("Chest", 1, true) ~= nil and GP.status.text:find("1 upgrade ", 1, true), "empty slots are named, status counts: " .. GP.status.text)
    combat = true; GP.Refresh(); check(row.equip.able == false and GP.status.text:find("combat", 1, true), "buttons are off in combat")
    local ok, why2 = G.EquipUpgrade(row.up); check(not ok and why2 ~= nil and moves == 0, "and equipping is refused")
    combat = false; GP.Refresh()
    ok = G.EquipUpgrade(row.up); check(ok and worn[12] == boe, "the Equip button puts on an unbound item too")
    worn[12] = r2; for s in pairs(bag) do bag[s] = nil end
    ns.Fire("PLAYER_ENTERING_WORLD"); put(r3); put(gun); G.Forget()
    local stale = ns.Gear.Upgrades()[12]
    bag[stale.item.slot] = { link = pole }
    check(not G.EquipUpgrade(stale), "an item that moved is not mixed up with what is there now")
    bag[stale.item.slot] = { link = r3 }
    ns.profile.autoEquip = "off"; put(str); G.Forget(); moves = 0
    G.EquipAll(); check(worn[12] == r3 and worn[5] == str and ns.profile.autoEquip == "off", "Equip upgrades puts on everything with auto-equip off")
    local before = moves; put(great); ns.Fire("BAG_UPDATE_DELAYED"); check(moves == before, "and stops there")
    ns.UI.GearBadge(); check(worn[18] == gun and ns.UI.gearUpgrades == 1, "the button counts the upgrade left (chest): " .. tostring(ns.UI.gearUpgrades))
    GP.frame.IsShown = nil

    -- The header: short text, and one menu for everything else
    local head = ns.UI.HeaderText()
    check(not head:find("Waystride", 1, true) and not head:find("Normal", 1, true) and #head > 10, "header names only the mode: " .. head)
    local paused, getMode = ns.IsPaused, ns.GetMode
    ns.IsPaused = function() return true end; ns.GetMode = function() return "hardcore" end
    head = ns.UI.HeaderText()
    check(head:find("Paused", 1, true) and head:find("Paused", 1, true) < (head:find("Hardcore", 1, true) or 0), "paused and hardcore show, paused first: " .. head)
    ns.IsPaused, ns.GetMode = paused, getMode
    local menu, oldMenu = {}, MenuUtil
    local rootNode = { CreateTitle = function() end, CreateDivider = function() end, CreateButton = function(_, text, fn) menu[#menu + 1] = { text = text, fn = fn } end }
    MenuUtil = { CreateContextMenu = function(_, gen) menu = {}; gen(nil, rootNode) end }
    local function pick(word) for _, m in ipairs(menu) do if m.text:find(word, 1, true) then return m end end end
    ns.UI.OpenMenu({})
    for _, word in ipairs({ "Mode and focus", "Replan", "urn-in run", "Gear", "Info", "upcoming steps", "Settings" }) do check(pick(word) ~= nil, "menu has " .. word) end
    check(pick("Gear").text:find("1 upgrade)", 1, true), "menu counts upgrades: " .. pick("Gear").text)
    local was = ns.profile.collapsed
    pick("upcoming steps").fn(); check(ns.profile.collapsed == not was, "menu hides the upcoming steps")
    ns.UI.OpenMenu({}); pick("upcoming steps").fn(); check((ns.profile.collapsed or false) == (was or false), "and shows them again")
    MenuUtil = oldMenu
    said = {}; ns.HandleCommand("gear equip quest"); check(ns.profile.autoEquip == "quest", "/ws gear equip quest")
    ns.HandleCommand("gear nonsense"); check(said[#said]:find("combat", 1, true) ~= nil, "a wrong spec lists the choices")

    GetItemInfo, GetInventoryItemLink, C_Container, C_Item, ns.Print = keep.GetItemInfo, keep.inv, keep.C_Container, keep.C_Item, keep.print
    InCombatLockdown, GetTime, C_Timer.After = keep.combat, keep.time, keep.after
    GetCursorInfo, ClearCursor, EquipCursorItem = nil, nil, nil
    ns.State.classFile, ns.State.level, ns.profile.autoEquip, ns.char.gearSpec, ns.profile.rewardChoice = keep.classFile, keep.level, keep.equip, keep.spec, keep.reward
    ns.char.gearLeave, ns.char.questGear = nil, nil
    G.Forget(true)
end)()

;(function() -- flight path stops, sound cues, target button
    local Sv, P, TB = ns.Services, ns.Planner, ns.TargetButton
    local function stops() local n, s = 0, nil for _, st in ipairs(P.plan.steps) do if st.kind == "flightpath" then n, s = n + 1, st end end return n, s end
    local oldTaxi, oldPlan = ns.char.taxi, P.plan
    ns.char.taxi, ns.char.flightNpcs = nil, nil
    ns.profile.flightPathMinutes = 10
    refresh(); P.Replan(true)
    local n, st = stops()
    check(n == 1 and st.npc == 397, "flight: the unknown flight master of your faction is a stop, once: " .. n)
    check(st and P.Describe(st):find("Burok", 1, true) and pcall(ns.UI.Refresh), "flight: the card names it")
    ns.profile.flightPathMinutes = 0; P.Replan(true)
    check(stops() == 0, "flight: 0 minutes turns it off")
    ns.profile.flightPathMinutes = 10
    ns.char.taxi = { [9] = ns.Geo.FromUiMap(1411, 52.2, 43) }; P.Replan(true)
    check(stops() == 0, "flight: known from the flight map, no stop")
    ns.char.taxi = nil; P.Replan(true)
    ns.UI.Skip(Sv.FLIGHT)
    P.Replan(true); check(stops() == 0, "flight: right-click leaves it out")
    Sv.UnskipFlights(); P.Replan(true); check(stops() == 1, "flight: unskip brings it back")
    local _, step = stops()
    P.plan = { steps = { step }, quests = {}, seconds = 0, xp = 0 }
    ERR_NEWTAXIPATH = "New flight path discovered!"
    local guid = UnitGUID
    UnitGUID = function() return "Creature-0-1-1-1-397-0" end
    ns.Fire("UI_INFO_MESSAGE", 1, "Something else"); check(#P.plan.steps == 1, "flight: other messages do nothing")
    ns.Fire("UI_INFO_MESSAGE", 1, ERR_NEWTAXIPATH)
    check(#P.plan.steps == 0 and Sv.KnowsFlight(397, step.point), "flight: learning the path finishes the stop")
    UnitGUID = guid

    -- Sounds
    local played, paused, clock, oldTime = {}, ns.IsPaused, GetTime(), GetTime
    PlaySound = function(id) played[#played + 1] = id end
    GetTime = function() clock = clock + 5 return clock end
    ns.Fire("WS_STEP_DONE", { kind = "objective" }); check(#played == 1, "sound: an objective done")
    ns.Fire("WS_STEP_DONE", { kind = "turnin" }); check(#played == 1, "sound: none for a turn-in")
    ns.IsPaused = function() return true end; ns.Fire("WS_STEP_DONE", { kind = "objective" }); check(#played == 1, "sound: none while paused")
    ns.IsPaused = paused
    ns.profile.soundBags = false; ns.Fire("WS_BAGS_FULL"); check(#played == 1, "sound: bags switched off")
    ns.profile.soundBags = true; ns.Fire("WS_BAGS_FULL"); check(#played == 2, "sound: bags full")
    local qid; for id in pairs(ns.Data.index) do local r = ns.Data.Get(id) if r and r.objectives[1] then qid = id break end end
    local score = ns.Danger.Score
    ns.Danger.Score = function() return 50 end
    P.plan = { steps = { { quest = qid, kind = "pickup", point = ns.Geo.PlayerPoint() } }, quests = {}, seconds = 0, xp = 0 }
    ns.Fire("WS_PLAN_UPDATED", P.plan); ns.Fire("WS_PLAN_UPDATED", P.plan)
    check(#played == 3, "sound: a dangerous quest warns once: " .. #played)
    ns.Danger.Score, GetTime, PlaySound = score, oldTime, nil

    -- Target button
    local m = TB.Macro({ "Mottled Boar", "Dire Mottled Boar" }, true)
    check(m == "/cleartarget [nocombat][dead]\n/targetexact Mottled Boar\n/cleartarget [dead]\n/targetexact [noexists] Dire Mottled Boar\n/cleartarget [dead]", "target: macro text: " .. m)
    ns.profile.targetMark = true
    check(TB.Macro({ "Boar" }, true):find("/targetmarker [harm,nodead] !8", 1, true) and not TB.Macro({ "Grosk" }, false):find("marker", 1, true), "target: skull for mobs only")
    local long = {}; for i = 1, 5 do long[i] = ("x"):rep(60) .. i end
    m = TB.Macro(long, true)
    check(#m <= 250 and m:find("!8", 1, true), "target: stays within the game's limit: " .. #m)
    ns.profile.targetMark = false
    local names, mobs = TB.Names({ kind = "turnin", quest = qid, point = { who = "npc", name = "Grosk" } })
    check(names[1] == "Grosk" and not mobs, "target: the quest giver")
    check(#TB.Names({ kind = "turnin", quest = qid, point = { who = "object", name = "Crate" } }) == 0, "target: not an object")
    names, mobs = TB.Names({ kind = "grind", quest = -5, mob = "Evil\n/say Boar" })
    check(#names == 1 and not names[1]:find("\n", 1, true) and mobs, "target: a name cannot add a macro line")
    local get = ns.Data.Get
    ns.Data.Get = function(id) if id == -99 then return { objectives = { { kind = "kill", id = 300, npcs = { 300, 301 } } } } end return get(id) end
    names = TB.Names({ kind = "objective", quest = -99, index = 1 })
    check(names[1] == "Grumbo" and names[2] == "Innkeeper Grosk", "target: every mob that counts for the kill")
    ns.Data.Get = get
    local combat, attr = InCombatLockdown, WaystrideTargetButton and WaystrideTargetButton.SetAttribute
    InCombatLockdown = function() return true end
    check(pcall(TB.Update), "target: an update in combat waits"); InCombatLockdown = combat
    check(pcall(ns.Fire, "PLAYER_REGEN_ENABLED"), "target: and runs after")
    ns.char.taxi, ns.char.flightNpcs, P.plan = oldTaxi, nil, oldPlan
    ns.profile.flightPathMinutes = 2
end)()

;(function() -- Items for later quests, and advice after a death
    local Su, De, Sh, P, Geo, S = ns.Supplies, ns.Death, ns.Shopping, ns.Planner, ns.Geo, ns.State
    local keep = { wanted = Su.wanted, shops = Su.shops, ready = Su.ready, get = ns.Data.Get, cont = C_Container, item = C_Item, print = ns.Print, said = ns.char.keepSaid, buyItem = BuyMerchantItem,
                   num = GetMerchantNumItems, info = GetMerchantItemInfo, id = GetMerchantItemID, link = GetMerchantItemLink, money = GetMoney, level = S.level, plan = P.plan, me = Geo.PlayerPoint,
                   ghost = UnitIsGhost, dead = UnitIsDeadOrGhost, mode = ns.char.mode, incidents = ns.char.incidents, fire = ns.Fire, aura = C_UnitAuras, junk = ns.profile.sellJunk, chat = ns.profile.autoQuestChat, head = ns.Learn.head, active = S.active }
    local function pt(x, y) return Geo.FromUiMap(1411, x, y or 50) end
    local rec = { id = 9301, name = "Later On", objectives = { { kind = "item", id = 501, need = 5, how = "kill" } } }
    local rec2 = { id = 9302, name = "Cold Milk", objectives = { { kind = "item", id = 502, need = 3, how = "vendor" } } }
    ns.Data.Get = function(id) return id == 9301 and rec or id == 9302 and rec2 or keep.get(id) end
    Su.wanted, Su.ready = { [501] = { { quest = 9301, level = 13 } }, [502] = { { quest = 9302, level = 12 } } }, true
    Su.shops = { { item = 502, npc = 77, point = pt(50) } }
    S.level, S.active = 10, {}
    check(Su.TooltipLine(501) == "Keep 5: for Later On (level 13)" and Su.TooltipLine(503) == nil, "later items: the tooltip: " .. tostring(Su.TooltipLine(501)))
    local sold, said = {}, {}
    ns.profile.sellJunk = true
    C_Container = { GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end, GetContainerNumFreeSlots = function() return 5, 0 end, UseContainerItem = function(_, s) sold[#sold + 1] = s end,
        GetContainerItemInfo = function(_, s) return { quality = 0, itemID = s == 1 and 501 or 999, hyperlink = "[x]" } end }
    check(Sh.SellJunk() == 1 and sold[1] == 2, "later items: a grey one is not sold")
    ns.Print = function(t) said[#said + 1] = t end
    ns.char.keepSaid = nil; Su.CheckBags(); Su.CheckBags()
    check(#said == 1 and said[1]:find("Later On", 1, true), "later items: said once: " .. #said)
    C_Item = { GetItemCount = function(id) return id == 502 and 1 or 0 end }
    check(Su.CardLine({ point = pt(51) }):find("buy 2", 1, true) and Su.CardLine({ point = pt(70) }) == nil, "later items: buy it while in town")
    GetMerchantNumItems, GetMoney = function() return 2 end, function() return 1000 end
    GetMerchantItemInfo = function(i) return "Milk", nil, 10, 1, -1, true, true, false end
    GetMerchantItemID, GetMerchantItemLink = function(i) return i == 1 and 502 or 503 end, function() return "[Milk]" end
    local bought = 0; BuyMerchantItem = function(i, n) if i == 1 then bought = bought + n end end
    local list = Sh.ForQuests()
    check(#list == 1 and list[1].qty == 2, "later items: on the merchant's list"); Sh.BuyExtra(list[1])
    check(bought == 2, "later items: buys what is missing: " .. bought)
    S.completed[9302] = true; check(#Sh.ForQuests() == 0, "later items: not once the quest is done"); S.completed[9302] = nil
    rec2.objectives[1].guessed = true; list = Sh.ForQuests()
    check(list[1] == nil and Su.CardLine({ point = pt(51) }) == nil, "later items: one is enough when the count is not known")
    rec2.objectives[1].guessed = nil; rec.objectives[1].guessed = true
    check(Su.TooltipLine(501) == "Keep it: for Later On (level 13)", "later items: a guessed count is not stated"); rec.objectives[1].guessed = nil
    rec.handIn = 501; check(Su.For(501) == nil, "later items: not for repeatable hand-ins"); rec.handIn = nil
    ns.profile.keepItems = false; check(Su.TooltipLine(501) == nil and Sh.SellJunk() == 2, "later items: can be off"); ns.profile.keepItems = true
    ns.Data.Get = keep.get
    local t = os.clock(); Su.Build(true)
    check(Su.ready and next(Su.wanted) ~= nil, "later items: built from the quest data")
    ns.Print = keep.print

    -- Death
    check(De.Sickness(10) == 0 and De.Sickness(13) == 180 and De.Sickness(40) == 600, "death: sickness by level")
    ns.Fire = function(e, ...) if e ~= "WS_REPLAN" then keep.fire(e, ...) end end
    local me = pt(20); Geo.PlayerPoint = function() return me end
    local dead = true
    UnitIsGhost = function() return dead end; UnitIsDeadOrGhost = function() return dead end
    ns.char.mode, ns.char.incidents = "normal", {}
    local function fight(x) return { kind = "objective", quest = 9401, index = 1, point = pt(x), work = 60 } end
    local function hand(q, x) return { kind = "turnin", quest = q, point = pt(x), work = 5 } end
    local function card(steps) P.plan = { steps = steps, quests = {}, seconds = 0, xp = 0 }; P.PlaceDeath(P.plan); return P.plan.steps[1] end
    De.SetBody(pt(90)); S.level = 10
    local c = card({ hand(1, 25), fight(25) })
    check(c.kind == "corpse" and c.choice == "healer" and c.anywhere, "death: far body, work near the graveyard: the healer")
    check(pcall(ns.UI.Refresh) and ns.UI.InfoLine(c):find("no sickness", 1, true), "death: on the card")
    De.SetBody(pt(30)); c = card({ fight(35) })
    check(c.choice == "body" and c.point ~= nil, "death: a short run: the body")
    S.level = 30; De.SetBody(pt(90)); c = card({ fight(25) })
    check(c.choice == "body", "death: ten minutes of sickness and only fighting to do: the body")
    local many = {}; for i = 1, 40 do many[i] = { kind = "turnin", quest = 9500 + i, point = pt(20 + i % 2), work = 15 } end; many[#many + 1] = fight(25)
    c = card(many); check(c.choice == "healer", "death: enough to hand in meanwhile: the healer")
    P.PlaceDeath(P.plan); local n = 0; for _, st in ipairs(P.plan.steps) do if st.kind == "corpse" then n = n + 1 end end
    check(n == 1, "death: one card only")
    ns.char.mode = "hardcore"; check(card({ fight(35) }).kind == "objective", "death: not in hardcore"); ns.char.mode = "normal"
    ns.UI.Skip(De.STEP); check(card({ fight(35) }).kind == "objective" and not ns.char.skipped[De.STEP], "death: right-click hides it")
    De.SetBody(pt(90)); card({ fight(35) }); dead = false; P.Advance(); check(P.plan.steps[1].kind == "objective", "death: gone once you live")
    C_UnitAuras = { GetPlayerAuraBySpellID = function(id) return id == 15007 and { expirationTime = GetTime() + 300 } or nil end }
    c = card({ fight(22), hand(9401, 23), hand(1, 40) })
    check(c.quest == 1 and P.plan.steps[2].kind == "objective" and P.plan.steps[3].quest == 9401, "death: while sick, what needs no fighting first, in a legal order")
    -- Died twice at one spot: offer to leave the quest
    ns.Learn.head = { step = fight(22), onSpot = 0, idle = 0, have = 0, start = 0 }; ns.Learn.head.step.quest = 9401
    P.plan = { steps = { ns.Learn.head.step, hand(1, 40) }, quests = {}, seconds = 0 }
    check(ns.Stall.Offer() == nil, "death: no offer to leave at first")
    ns.Stall.Suggest(9401); check(ns.Stall.Offer() ~= nil and ns.Stall.CardLine():find("more than once", 1, true), "death: again and again: offer to come back later"); ns.Stall.Keep(9401)
    UnitIsGhost, UnitIsDeadOrGhost, C_UnitAuras, Geo.PlayerPoint, ns.Fire, S.active = keep.ghost, keep.dead, keep.aura, keep.me, keep.fire, keep.active
    ns.char.mode, ns.char.incidents, ns.char.keepSaid, S.level, P.plan, ns.Learn.head = keep.mode, keep.incidents, keep.said, keep.level, keep.plan, keep.head
    C_Container, C_Item, BuyMerchantItem, GetMerchantNumItems, GetMerchantItemInfo = keep.cont, keep.item, keep.buyItem, keep.num, keep.info
    GetMerchantItemID, GetMerchantItemLink, GetMoney, ns.profile.sellJunk = keep.id, keep.link, keep.money, keep.junk
    Su.wanted, Su.shops, Su.ready = keep.wanted, keep.shops, keep.ready
    De.SetBody(nil)
end)()

;(function() -- Level-up timing and the end of a session
    local LU, Se, Sv, P, Geo, S = ns.LevelUp, ns.Session, ns.Services, ns.Planner, ns.Geo, ns.State
    local keep = { xp = UnitXP, max = UnitXPMax, trainer = Sv.NearestTrainer, need = Sv.NeedsTraining, opens = LU.Opens, stepxp = LU.StepXP, trained = ns.char.trainedLevel,
                   level = S.level, first = ns.profile.trainFirst, inns = Sv.AllWith, minutes = ns.profile.sessionMinutes, wait = ns.Graph.HearthWait, home = ns.Hearth.Point,
                   fire = ns.Fire, stats = ns.char.stats, hearth = ns.char.hearth, ready = ns.NpcIndex.ready, rested = ns.Score.Rested }
    local function pt(x, y) return Geo.FromUiMap(1411, x, y or 50) end
    UnitXP, UnitXPMax = function() return 200 end, function() return 1000 end
    ns.Score.Rested = function() return 0 end
    LU.StepXP = function(st) return st.xp or 0, st.kill or 0 end
    LU.Opens = function() return {} end
    Sv.NeedsTraining = function() return false end
    Sv.NearestTrainer = function() local p = pt(20) p.name = "Trainer" return p end
    ns.profile.trainFirst, ns.char.trainedLevel, S.level = false, 10, 11
    local h = { first = 1, fits = function() return true end, bounds = function(r, i) return 1, #r end }
    local function secs(a, b) return Geo.Distance(a, b) / 7 end
    h.time = function(r, from) local t, pos = 0, from for _, st in ipairs(r) do t = t + secs(pos, st.point) + (st.work or 0) pos = st.point end return t end
    h.delta = function(r, i, st, from)
        local a, b = r[i - 1] and r[i - 1].point or from, r[i] and r[i].point
        return secs(a, st.point) + st.work + (b and secs(st.point, b) - secs(a, b) or 0)
    end
    local function step(kind, q, x, xp, kill) return { kind = kind, quest = q, point = pt(x), xp = xp, kill = kill, work = 5 } end
    -- The town is at 20. Handing the quest at 26 in on the way there gives the level in time.
    local function route() return { step("objective", 1, 30, 0, 500), step("turnin", 1, 20, 200), step("objective", 2, 60), step("turnin", 3, 26, 200), step("objective", 4, 90) } end
    local r = route()
    check(LU.DingAt(r, 11, 800) == 4 and LU.Need() == 800, "level-up: found in the route")
    ns.Score.Rested = function() return 200 end; check(LU.DingAt(r, 11, 800) == 2, "level-up: rested kills count double"); ns.Score.Rested = function() return 0 end
    check(LU.Apply(r, pt(40), 11, h), "level-up: the route changes")
    local order = {}; for i, st in ipairs(r) do order[i] = st.kind == "train" and "T" or tostring(st.quest) end
    check(table.concat(order, " ") == "1 3 1 T 2 4", "level-up: hand in first, then train in town: " .. table.concat(order, " "))
    check(r[3].dings == 12 and LU.CardLine(r[3]):find("level 12", 1, true), "level-up: said on the card")
    check(r[4].atLevel == 12, "level-up: training is for the new level")
    local head = P.plan; P.plan = { steps = { r[4] }, quests = {} }; P.Advance()
    check(P.plan.steps[1] == nil, "level-up: not leveled yet, so no training yet"); P.plan = { steps = { r[4] }, quests = {} }; S.level = 12; P.Advance()
    check(P.plan.steps[1] == r[4], "level-up: leveled, so train"); P.plan, S.level = head, 11
    S.level = 10; local odd = route(); LU.Apply(odd, pt(40), 10, h)
    check(#odd == 5 and odd[4].dings == 11, "level-up: no spells at 11, the order stays"); S.level = 11
    LU.Opens = function() return { pt(20), pt(20), pt(20) } end; odd = route()
    check(LU.Apply(odd, pt(40), 10, h) and odd[3].dings == 11 and odd[3].opens == 3, "level-up: level before the town where quests open")
    ns.profile.levelTiming = false; odd = route(); check(not LU.Apply(odd, pt(40), 11, h) and #odd == 5, "level-up: can be off"); ns.profile.levelTiming = true
    LU.Opens, LU.StepXP = keep.opens, keep.stepxp

    -- Sessions
    ns.Fire = function(e, ...) if e ~= "WS_REPLAN" then keep.fire(e, ...) end end
    ns.char.stats = { levels = {}, modes = {}, recent = {}, session = { secs = 600, xp = 0, last = time() } }
    ns.NpcIndex.ready = true
    ns.profile.sessionMinutes = 0; check(Se.Left() == nil and Se.Stop({}, pt(50), 11) == nil, "session: none by default")
    ns.profile.sessionMinutes = 60; check(Se.Left() == 3000, "session: the time played counts")
    ns.Graph.HearthWait, ns.Hearth.Point = function() return nil end, function() return nil end
    Sv.AllWith = function() return { { npc = 1, point = pt(55) }, { npc = 2, point = pt(65) } } end
    local st = Se.Stop({ step("turnin", 1, 50) }, pt(50), 11)
    check(st and st.kind == "rest" and st.point.npc == 1, "session: the nearest inn")
    local open = { { rec = { id = 71 }, stops = { { point = pt(66) } } }, { rec = { id = 72 }, stops = { { point = pt(66) } } }, { rec = { id = 1 }, stops = { { point = pt(55) } } } }
    st = Se.Stop({ step("turnin", 1, 50) }, pt(50), 11, open)
    check(st.point.npc == 1 or st.action:find("2 quests", 1, true), "session: an inn with quests for next time")
    ns.char.hearth = { name = "Home" }
    ns.Hearth.Point = function() return pt(66) end; ns.Graph.HearthWait = function() return 10 end
    st = Se.Stop({ step("turnin", 1, 50) }, pt(40), 11, open)
    check(st.anywhere and st.action:find("Hearthstone", 1, true) and st.action:find("Home", 1, true), "session: the Hearthstone when it is ready by then")
    ns.Graph.HearthWait = function() return 1500 end
    check(not Se.Stop({ step("turnin", 1, 50) }, pt(40), 11, open).anywhere, "session: not while it recharges")
    Se.LogOutIn(20); check(math.abs(Se.Left() - 1200) <= 1, "session: log out in 20 minutes")
    ns.UI.Skip(Sv.REST); check(Se.Left() == nil and not ns.char.skipped[Sv.REST], "session: playing on")
    do -- the whole planner keeps to the time left, quests in the log included
        local realInns, realHome, realWait = Sv.AllWith, ns.Hearth.Point, ns.Graph.HearthWait
        Sv.AllWith, S.level = keep.inns, keep.level
        UnitXP, UnitXPMax = keep.xp, keep.max
        ns.char.logoutAt = time() + 8 * 60
        local short = ns.Util.RunSync(function() return P.Build() end)
        check(short.seconds <= 8 * 60 + 30, "session: the route fits the time left: " .. math.floor(short.seconds))
        for _, x in ipairs(short.steps) do check(x.kind ~= "grind", "session: no grinding after the end") end
        ns.char.logoutAt = nil
        Sv.AllWith, ns.Hearth.Point, ns.Graph.HearthWait, S.level = realInns, realHome, realWait, 11
    end
    ns.char.stats.session = { secs = 0, xp = 0, last = time() }; check(Se.Left() == 3600, "session: a new one counts again")
    UnitXP, UnitXPMax, Sv.NearestTrainer, Sv.NeedsTraining, ns.char.trainedLevel, S.level = keep.xp, keep.max, keep.trainer, keep.need, keep.trained, keep.level
    ns.profile.trainFirst, Sv.AllWith, ns.profile.sessionMinutes, ns.Graph.HearthWait, ns.Hearth.Point = keep.first, keep.inns, keep.minutes, keep.wait, keep.home
    ns.Fire, ns.char.stats, ns.char.hearth, ns.NpcIndex.ready, ns.Score.Rested = keep.fire, keep.stats, keep.hearth, keep.ready, keep.rested
end)()

;(function() -- Danger on the way
    local T, NI, G, Geo = ns.Threat, ns.NpcIndex, ns.Graph, ns.Geo
    local mode, spawns, z, spots, me = ns.char.mode, ns.LibQuestieDB.Npc.spawns, nil, ns.harvest.dangerSpots, Geo.PlayerPoint
    local area = Geo.AreaForUiMap(1411)
    z = NI.byZone[area]
    local ready = NI.ready
    NI.ready = true
    NI.byZone[area] = { hostile = { 99001, 99004 }, elite = { 99002 }, service = { 99003 } }
    NI.info[99001] = { min = 15, max = 15, rank = 0 }
    NI.info[99002] = { min = 9, max = 9, rank = 1 }
    NI.info[99003] = { min = 55, max = 55, rank = 0, friendly = "H" }
    NI.info[99004] = { min = 11, max = 11, rank = 0 }
    ns.LibQuestieDB.Npc.spawns = function(id)
        if id == 99001 then return { [area] = { { 50, 50 }, { 51, 51 }, { 49, 49 }, { 50, 52 } } } end
        if id == 99002 then return { [area] = { { 50, 80 } } } end
        if id >= 99003 and id <= 99004 then return { [area] = { { 30, 20 }, { 40, 20 }, { 50, 20 } } } end
        return spawns(id)
    end
    ns.harvest.dangerSpots = {}
    ns.char.mode = "hardcore"
    T.Invalidate()
    local function pt(x, y) return Geo.FromUiMap(1411, x, y) end
    local a, b = pt(20, 50), pt(80, 50)
    local walk = 600 / Geo.GroundSpeed(10)
    local cost = G.Cost(a, b, 10, false)
    check(cost > walk + 30, "threat: a camp on the way costs extra: " .. cost)
    check(math.abs(G.Cost(pt(20, 20), pt(80, 20), 10, false) - walk) < 0.1, "threat: your own guards and mobs of your level do not")
    check(G.Cost(pt(20, 80), pt(80, 80), 10, false) > walk + 20, "threat: an elite does")
    check(G.Cost(pt(47, 50), pt(53, 50), 10, false) < 10, "threat: a short walk is free")
    T.plain = true; check(math.abs(G.Cost(a, b, 10, false) - walk) < 0.1, "threat: real times leave it out"); T.plain = false
    ns.State.faction, z.f = "Alliance", ns.State.faction
    T.Invalidate(); check(G.Cost(pt(20, 20), pt(80, 20), 10, false) > walk + 20, "threat: the other side's guards do")
    ns.State.faction, z.f = z.f, nil; T.Invalidate()
    ns.char.mode = "normal"; check(math.abs(G.Cost(a, b, 10, false) - walk) < 0.1, "threat: off in normal mode by default")
    ns.profile.saferWalks = "always"; check(G.Cost(a, b, 10, false) > walk + 30, "threat: or always"); ns.profile.saferWalks = "hardcore"
    ns.char.mode = "hardcore"
    check(G.Cost(pt(20, 50), pt(80, 50), 14, false) < walk + 0.1, "threat: gone once you outgrow it")
    local v = T.Around(a, b, 10)
    check(v and math.abs(v.y - a.y) + math.abs(v.x - a.x) > 50 and math.abs(v.my - 50) >= 6 and v.my < 73, "threat: a way around: " .. tostring(v and v.mx) .. " " .. tostring(v and v.my))
    local back = v and pt(v.mx, v.my)
    check(back and Geo.Distance(back, v) < 0.1, "threat: with the right map spot")
    check(T.Around(pt(20, 20), pt(80, 20), 10) == nil, "threat: no detour without danger")
    local spot = a; Geo.PlayerPoint = function() return spot end
    local p1 = T.Via(b); check(p1 ~= nil and T.Via(b) == p1, "threat: the arrow keeps its way around")
    check(ns.Travel.ArrowTarget({ kind = "turnin", quest = 1, point = b }) == p1, "threat: the arrow points there")
    spot = p1; check(T.Via(b) == nil, "threat: then on to the step"); spot = a
    check(T.CardLine({ point = b }):find("level 15", 1, true), "threat: on the card")
    ns.harvest.dangerSpots = { { map = 1411, mx = 50, my = 35, level = 10, death = true } }
    ns.Fire("WS_INCIDENT", "death")
    check(G.Cost(pt(20, 35), pt(80, 35), 10, false) > walk + 50 and T.CardLine({ point = pt(20, 35) }) == nil, "threat: where a character died")
    ns.harvest.dangerSpots, ns.char.mode, Geo.PlayerPoint, ns.LibQuestieDB.Npc.spawns, NI.byZone[area], NI.ready = spots, mode, me, spawns, z, ready
    for id = 99001, 99004 do NI.info[id] = nil end
    T.Invalidate(); T.Via(nil)
end)()

;(function() -- Step clock, measured speed, slow spots, rested XP
    local L, St, S, P, Geo, Sc = ns.Learn, ns.Stall, ns.State, ns.Planner, ns.Geo, ns.Score
    local keep = { me = Geo.PlayerPoint, active = S.active, plan = P.plan, print = ns.Print, fire = ns.Fire, speed = ns.char.speed,
                   get = ns.Data.Get, obj = ns.Harvester.ObjectiveSeconds, ex = GetXPExhaustion, afk = UnitIsAFK }
    local function pt(x) return Geo.FromUiMap(1411, x, 50) end
    local me = pt(10)
    Geo.PlayerPoint = function() return me end
    ns.Harvester.ObjectiveSeconds = function() return nil end
    local said, fired = {}, nil
    ns.Print = function(t) said[#said + 1] = t end
    ns.Fire = function(e, r) if e == "WS_REPLAN" then fired = r elseif e ~= "WS_PLAN_UPDATED" then keep.fire(e, r) end end
    ns.char.speed, L.head = nil, nil
    local rec1 = { id = 9201, name = "Slow One", objectives = { { kind = "kill", id = 1, need = 10, point = pt(60) } } }
    local rec2 = { id = 9202, name = "Same Place", objectives = { { kind = "kill", id = 1, need = 5, point = pt(61) } } }
    ns.Data.Get = function(id) return id == 9201 and rec1 or id == 9202 and rec2 or keep.get(id) end
    S.active = { [9201] = { objectives = { { have = 0, need = 10 } } }, [9202] = { objectives = { { have = 0, need = 5 } } } }
    local kill = { quest = 9201, kind = "objective", index = 1, objKind = "kill", point = pt(60), work = 200, left = 10 }
    local other = { quest = 1, kind = "turnin", point = pt(80), work = 5 }
    P.plan = { steps = { kill, other }, quests = {}, seconds = 0, xp = 0 }
    L.Follow()
    check(L.head and math.abs(L.head.travel - 440 / 7) < 0.1 and L.head.planned == 200, "clock: the way there and the work are planned")
    for _ = 1, 40 do L.Tick(2) end
    check(L.head.going == 80 and L.head.onSpot == 0, "clock: time on the way")
    me = pt(60); L.Tick(2)
    local copy = {}; for k, v in pairs(kill) do copy[k] = v end
    P.plan.steps[1] = copy; L.Follow()
    check(L.head.going == 82 and L.head.arrived and L.head.step == copy, "clock: a replan that keeps the step keeps the time")
    UnitIsAFK = function() return true end; L.Tick(100); UnitIsAFK = keep.afk
    check(L.head.onSpot == 2, "clock: time away does not count")
    for _ = 1, 119 do L.Tick(2) S.active[9201].objectives[1].have = math.min(9, math.floor(L.head.onSpot / 20)) end
    check(St.Offer() == nil, "slow spot: steady progress is fine")
    for _ = 1, 80 do L.Tick(2) end
    local o = St.Offer()
    check(o and o.quest == 9201 and o.instead == other, "slow spot: offered once nothing happens")
    check(#said == 1 and said[1]:find("Come back later", 1, true), "slow spot: said once: " .. #said)
    check(St.CardLine():find("No progress here", 1, true) and pcall(ns.UI.Refresh), "slow spot: on the card")
    St.Keep(9201); check(St.Offer() == nil, "slow spot: keep going asks later")
    P.plan.steps[2] = nil; for _ = 1, 400 do L.Tick(2) end; check(St.Offer() == nil, "slow spot: nothing else to do, no offer")
    P.plan.steps[2] = other; check(St.Offer() ~= nil, "slow spot: asked again after twice as long")
    ns.profile.stallHelp = "off"; check(St.Offer() == nil, "slow spot: can be turned off"); ns.profile.stallHelp = "ask"
    St.Later(9201)
    check(fired == "parked" and not St.Check(9201) and not St.Check(9202) and St.Check(1), "slow spot: the quest and its neighbour wait")
    S.active[9202].complete = true; check(St.Check(9202), "slow spot: a finished quest is handed in")
    ns.char.parked[9201] = time() - 1; check(St.Check(9201) and ns.char.parked[9201] == nil, "slow spot: back after the wait")
    St.Clear()
    do -- the planner leaves a parked quest out, and takes it back
        S.active, ns.Data.Get, Geo.PlayerPoint = keep.active, keep.get, keep.me
        local function has(id) for _, st in ipairs(ns.Util.RunSync(function() return P.Build() end).steps) do if st.quest == id then return true end end return false end
        local id; for _, st in ipairs(ns.Util.RunSync(function() return P.Build() end).steps) do if st.quest and st.quest > 0 then id = st.quest break end end
        ns.char.parked = { [id] = time() + 600 }
        check(id and not has(id), "slow spot: the planner leaves it out")
        St.Clear(); check(has(id), "slow spot: and takes it back")
        S.active = { [9201] = { objectives = { { have = 0, need = 10 } } }, [9202] = { objectives = { { have = 0, need = 5 } } } }
        ns.Data.Get = function(q) return q == 9201 and rec1 or q == 9202 and rec2 or keep.get(q) end
        Geo.PlayerPoint = function() return me end
    end
    -- Measured speed
    L.head, S.active[9201].objectives[1].have = nil, 0; L.Follow()
    for _ = 1, 150 do L.Tick(2) end; L.Finish(copy)
    check(ns.char.speed.kill and ns.char.speed.kill.ratio == 1.5 and L.Factor("kill") == 1, "speed: one sample is not enough")
    local base = Geo.GroundSpeed(10)
    for _ = 1, 4 do L.Sample("kill", 300, 200) L.Sample("travel", 120, 100) end; L.Sample("travel", 120, 100); L.Sample("travel", 900, 100)
    check(L.Factor("kill") == 1.5 and math.abs(L.Factor("travel") - 1.2) < 0.001, "speed: used after five")
    check(math.abs(Geo.GroundSpeed(10) - base / 1.2) < 0.001, "speed: travel uses it")
    S.active = {}
    local slow = Sc.ObjectiveSeconds(rec1, 1, rec1.objectives[1], 10); ns.profile.learnSpeed = false
    check(math.abs(slow - 1.5 * Sc.ObjectiveSeconds(rec1, 1, rec1.objectives[1], 10)) < 0.01, "speed: work uses it, and it can be off"); ns.profile.learnSpeed = true
    check(#L.Lines() == 2 and L.Lines()[2]:find("50% slower", 1, true), "speed: in words: " .. tostring(L.Lines()[2]))
    -- Rested XP
    GetXPExhaustion = function() return 100 end
    local v, rest = Sc.Value(keep.get(1), 10)
    check(rest.xp == 100 and rest.kills > 100 and rest.share > 0 and rest.share < 1, "rested: its share of the value is known")
    GetXPExhaustion = function() return nil end
    local v2, rest2 = Sc.Value(keep.get(1), 10)
    check(v2 < v and rest2.share == 0, "rested: none left")
    GetXPExhaustion, Geo.PlayerPoint, S.active, P.plan, ns.Print, ns.Fire = keep.ex, keep.me, keep.active, keep.plan, keep.print, keep.fire
    ns.Data.Get, ns.Harvester.ObjectiveSeconds, ns.char.speed, L.head = keep.get, keep.obj, keep.speed, nil
end)()

;(function() -- Hand-in quests: only with their item in your bags
    local F, D, S, Q, P = ns.Filter, ns.Data, ns.State, ns.LibQuestieDB.Quest, ns.Planner
    local keep = { count = C_Item.GetItemCount, get = D.Get, active = S.active, src = Q.sourceItemId, parts = Q.requiredSourceItems, print = ns.Print,
                   fire = ns.Fire, comp = IsQuestCompletable, qid = GetQuestID, plan = P.plan, item = D.ItemName, off = ns.char.notOffered }
    local bag = {}
    C_Item.GetItemCount = function(id) return bag[id] or 0 end
    Q.sourceItemId, Q.requiredSourceItems = function() return 901 end, function() return { 900 } end
    local parent = { id = 9100, name = "The Reports", objectives = { { kind = "item", id = 910, sourceNpc = 301 }, { kind = "item", id = 911, sourceNpc = 302 } } }
    local errand = { id = 9101, name = "Scout Update", parent = 9100, handIn = { 900 }, start = { npc = 301, name = "Scout" }, objectives = {} }
    D.Get = function(id) return id == 9100 and parent or id == 9101 and errand or keep.get(id) end
    D.ItemName = function(id) return id == 901 and "Bundle" or "Report" end
    S.active = { [9100] = { objectives = { { finished = false }, { finished = false } } } }
    F.watch = {}
    local ok, why = F.HandInCheck(errand)
    check(not ok and why == "you do not carry Report", "hand-in: left out without the item: " .. tostring(why))
    check(F.HandInCheck({ id = 1 }) == true, "hand-in: other quests are not touched")
    local step = { quest = 9101, kind = "pickup", point = { name = "Scout", who = "npc" } }
    local fired; ns.Fire = function(e, r) if e == "WS_REPLAN" then fired = r end end
    bag[901] = 1
    keep.fire("BAG_UPDATE_DELAYED"); check(fired == "bags", "hand-in: getting the bundle plans again"); fired = nil
    check(F.HandInCheck(errand) and F.ToOpen(errand) == 901, "hand-in: the item is still in its bundle")
    check(select(2, P.Parts(step)) == "Open the Bundle in your bags, then talk to Scout", "hand-in: the card says to open it: " .. tostring(select(2, P.Parts(step))))
    check(F.watch[901] == true and F.watch[900] == false, "hand-in: both are watched")
    bag[901], bag[900] = nil, 1
    check(F.HandInCheck(errand) and F.ToOpen(errand) == nil and select(2, P.Parts(step)) == "Accept from Scout", "hand-in: ready once it is open")
    check(F.watch[900] == false, "hand-in: a look at the card does not hide the change from the bag event")
    keep.fire("BAG_UPDATE_DELAYED"); check(fired == "bags" and next(F.watch) == nil, "hand-in: opening the bundle plans again: " .. tostring(fired))
    S.active[9100].objectives[1].finished = true; check(not F.HandInCheck(errand), "hand-in: not again after this NPC got theirs")
    S.active[9100].objectives[1].finished = false; S.active[9100].complete = true; check(not F.HandInCheck(errand), "hand-in: not when the bigger quest is finished")
    ns.Fire = keep.fire
    -- A turn-in page for a quest you do not have, without what it takes.
    ns.Print = function() end
    ns.char.notOffered = {}; S.active = {}
    GetQuestID, IsQuestCompletable = function() return 1 end, function() return false end
    P.plan = { steps = {}, quests = {}, seconds = 0, xp = 0 }
    ns.Fire("QUEST_PROGRESS"); check(ns.char.notOffered[1] ~= nil, "turn-in page only: set aside")
    ns.char.notOffered = {}; IsQuestCompletable = function() return true end
    ns.Fire("QUEST_PROGRESS"); check(ns.char.notOffered[1] == nil, "turn-in page with the items: kept")
    C_Item.GetItemCount, D.Get, S.active, Q.sourceItemId, Q.requiredSourceItems, ns.Print = keep.count, keep.get, keep.active, keep.src, keep.parts, keep.print
    IsQuestCompletable, GetQuestID, P.plan, D.ItemName, ns.char.notOffered, F.watch = keep.comp, keep.qid, keep.plan, keep.item, keep.off, {}
end)()

;(function() -- Hearthstone advice, quest log cleanup, route line
    local He, Lc, MP, P, Geo = ns.Hearth, ns.LogCleanup, ns.MapPins, ns.Planner, ns.Geo
    local keep = { count = C_Item.GetItemCount, cost = Geo.TravelTime, wait = ns.Graph.HearthWait, near = ns.Services.NearRoute, plan = P.plan,
                   print = ns.Print, hearth = ns.char.hearth, bind = GetBindLocation, sub = GetSubZoneText, min = ns.profile.hearthMinutes }
    -- A made-up trip: the inn is next to step 1, step 3 is far from step 2 but close to the inn.
    local function pt(x) local p = Geo.FromUiMap(1411, x, 50); p.name = "p" .. x return p end
    local me, a, far, back, inn = pt(10), pt(12), pt(90), pt(14), pt(13)
    local steps = { { quest = 1, kind = "pickup", point = a, work = 5 }, { quest = 1, kind = "objective", point = far, work = 60 }, { quest = 1, kind = "turnin", point = back, work = 5 } }
    Geo.TravelTime = function(p, q) return math.abs(p.mx - q.mx) * 10 end
    local wait = 0
    ns.Graph.HearthWait = function() return wait end
    ns.Services.NearRoute = function(_, _, _, _, _, _, skip) local m = { npc = 301, point = inn } return skip(m) and {} or { m } end
    ns.char.hearth, ns.char.innSkip, ns.profile.hearthMinutes, ns.profile.hearthHub = nil, nil, 5, false
    local index = 2
    local function suggest() return He.Suggest(steps, me, 10, function() return index, 20 end) end
    local s = suggest()
    check(s and s.index == 2 and s.stop.kind == "bind" and s.stop.saves == 760 - 60 - 10 - 20, "hearth: suggests the inn, with the time saved: " .. tostring(s and s.stop.saves))
    check(P.Describe(s.stop):find("Innkeeper Grosk", 1, true) and inn.npc == nil, "hearth: the card names the innkeeper, the shared point stays clean")
    index = 3; check(suggest() == nil, "hearth: an inn right before the trip saves nothing"); index = 2
    ns.profile.hearthMinutes = 20; check(suggest() == nil, "hearth: too little saved"); ns.profile.hearthMinutes = 0; check(suggest() == nil, "hearth: 0 turns it off"); ns.profile.hearthMinutes = 5
    wait = 3600; check(suggest() == nil, "hearth: still on cooldown by then"); wait = nil; check(suggest() == nil, "hearth: no Hearthstone"); wait = 0
    ns.char.hearth = { map = 1411, mx = 14, my = 50, name = "Close by" }; check(suggest() == nil, "hearth: already set close to there")
    ns.char.hearth = { map = 1411, mx = 13, my = 50, name = "Here" }; check(He.BoundAt(inn) and suggest() == nil, "hearth: already set at that inn")
    ns.char.hearth = nil; He.Skip(301); check(suggest() == nil, "hearth: a skipped inn stays out"); He.Unskip(); check(suggest() ~= nil, "hearth: unskip brings it back")
    ;(function() -- an inn you quest around
        local first = steps
        ns.profile.hearthMinutes, ns.profile.hearthHub = 0, true
        steps = { { quest = 1, kind = "pickup", point = a, work = 5 }, { quest = 1, kind = "objective", point = pt(20), work = 1500 }, { quest = 1, kind = "turnin", point = back, work = 5 } }
        local h = suggest()
        check(h and h.stop.around and h.stop.action:find("quest around here for about 27 min", 1, true), "hearth hub: suggested, with the time: " .. tostring(h and h.stop.action))
        wait = 3600; check(suggest() ~= nil, "hearth hub: also while on cooldown"); wait = nil; check(suggest() == nil, "hearth hub: not without a Hearthstone"); wait = 0
        steps[2].work = 700; check(suggest() == nil, "hearth hub: too short a stay"); steps[2].work = 1500
        steps[3].kind = "objective"; check(suggest() == nil, "hearth hub: nothing to hand in there later"); steps[3].kind = "turnin"
        ns.char.hearth = { map = 1411, mx = 40, my = 50 }; check(suggest() == nil, "hearth hub: your own inn is close enough")
        ns.char.hearth = { map = 1412, mx = 99, my = 50 }; check(suggest() ~= nil, "hearth hub: your own inn is far away"); ns.char.hearth = nil
        check(He.Suggest(steps, me, 10, function() return 2, 130 end) == nil, "hearth hub: too far out of the way")
        steps[4] = { quest = 2, kind = "turnin", point = pt(99), work = 5 }; ns.char.hearth = { map = 1411, mx = 98, my = 50 }
        check(suggest() == nil, "hearth hub: your Hearthstone saves a long trip where it is"); steps[4], ns.char.hearth = nil, nil
        He.Skip(301); check(suggest() == nil, "hearth hub: a skipped inn stays out"); He.Unskip()
        ns.profile.hearthHub = false; check(suggest() == nil, "hearth hub: can be turned off")
        ns.profile.hearthMinutes, ns.profile.hearthHub, steps = 5, true, first
    end)()
    Geo.TravelTime, ns.Graph.HearthWait, ns.Services.NearRoute = keep.cost, keep.wait, keep.near
    P.plan = { steps = { s.stop }, quests = {}, seconds = 0, xp = 0 }
    check(pcall(ns.UI.Refresh), "hearth: the card draws")
    ns.char.hearth = { map = 1411, mx = 13, my = 50 }; P.Advance(); check(#P.plan.steps == 0, "hearth: setting it finishes the stop")
    GetBindLocation, GetSubZoneText = function() return "Razor Hill" end, function() return "The Den" end
    ns.char.hearth = { map = 1411, mx = 13, my = 50, name = "Goldshire" }; He.Check(); check(ns.char.hearth == nil, "hearth: an old spot is forgotten")
    GetSubZoneText = function() return "Razor Hill" end; He.Check(); check(ns.char.hearth and ns.char.hearth.name == "Razor Hill", "hearth: learned by standing there")
    GetBindLocation, GetSubZoneText = keep.bind, keep.sub

    -- Quest log cleanup
    local oldActive, oldLevel, oldFailed = ns.State.active, ns.State.level, C_QuestLog.IsFailed
    local function q(level, extra) local e = { complete = false, title = nil, level = level, objectives = { { finished = false, have = 2, need = 6 } } } for k, v in pairs(extra or {}) do e[k] = v end return e end
    ns.State.level = 10
    ns.State.active = { [5] = q(3), [1] = q(8), [2] = q(10), [7] = q(20), [3] = q(3, { complete = true }), [6] = q(3) }
    ns.Data.Get(6).classQuest = true
    P.plan = { steps = { { quest = 1, kind = "objective" } }, quests = {}, seconds = 0, xp = 0 }
    C_QuestLog.IsFailed = function(id) return id == 1 end
    local by, list = {}, Lc.List()
    for _, e in ipairs(list) do by[e.id] = e end
    check(by[5] and by[5].kind == "grey" and by[5].why:find("Grey", 1, true) and by[5].progress == "2/6", "log: a grey quest with its progress")
    check(by[1] and by[1].kind == "failed" and by[1].inRoute and list[#list].id == 1, "log: failed; what the route still uses comes last")
    check(by[2] and by[2].kind == "stuck" and by[2].why:find("Elite", 1, true), "log: an elite quest you are alone for: " .. tostring(by[2] and by[2].why))
    check(not by[3] and not by[6], "log: finished and class quests are never listed")
    C_QuestLog.IsFailed = nil; ns.char.deferred = { [2] = 14 }
    local waits = true; for _, e in ipairs(Lc.List()) do if e.id == 2 or e.id == 1 then waits = false end end
    check(waits, "log: a quest you chose to wait on, or can do, is not listed"); ns.char.deferred = nil
    -- Dropping goes through a question, and only ever drops the quest asked for.
    local selected, marked, dropped, asked = 99, nil, {}, nil
    C_QuestLog.SetSelectedQuest = function(id) selected = id end
    C_QuestLog.GetSelectedQuest = function() return selected end
    C_QuestLog.SetAbandonQuest = function() marked = selected end
    C_QuestLog.GetAbandonQuest = function() return marked end
    C_QuestLog.AbandonQuest = function() dropped[#dropped + 1] = marked end
    StaticPopupDialogs, StaticPopup_Show = {}, function(_, name, _, data) asked = data end
    ns.Print = function() end
    Lc.Ask(by[5]); check(asked and asked.id == 5 and #dropped == 0, "log: Drop asks first")
    StaticPopupDialogs.WAYSTRIDE_DROP.OnAccept(nil, asked); check(#dropped == 1 and dropped[1] == 5 and selected == 99, "log: yes drops that quest and restores the selection")
    C_QuestLog.GetAbandonQuest = function() return 2 end; check(not Lc.Drop(5) and #dropped == 1, "log: nothing dropped when the game marked another quest")
    check(not Lc.Drop(4242) and #dropped == 1, "log: nor a quest you do not have")
    for _, k in ipairs({ "SetSelectedQuest", "GetSelectedQuest", "SetAbandonQuest", "GetAbandonQuest", "AbandonQuest" }) do C_QuestLog[k] = nil end
    check(not Lc.Drop(5), "log: says so without the game functions"); StaticPopupDialogs, StaticPopup_Show = nil, nil
    check(pcall(ns.HandleCommand, "questlog"), "log: the command opens the window")
    ns.Data.Get(6).classQuest = false
    ns.State.active, ns.State.level, C_QuestLog.IsFailed = oldActive, oldLevel, oldFailed

    -- Route line
    local other = pt(50); other = Geo.Copy(other); other.map = 9999
    local route = { { point = a }, { anywhere = true }, { point = far }, { point = other }, { point = back }, { point = inn }, { point = inn } }
    local pins, legs = MP.Layout(route, 1411, 0)
    check(#pins == 5 and pins[2].index == 3, "map: pins keep the route's numbers")
    check(#legs == 2 and legs[1].from == a and legs[1].to == far and legs[2].from == back, "map: no line across a trip to another map, or to the same spot: " .. #legs)
    pins, legs = MP.Layout(route, 1411, 1)
    check(#pins == 4 and #legs == 2 and legs[1].from == a, "map: carries on after the stops Shortest Path draws")
    local long = {}; for i = 1, 20 do long[i] = { point = pt(i) } end
    pins, legs = MP.Layout(long, 1411, 3); check(#pins == 8 and #legs == 8, "map: at most eight pins")

    -- The whole refresh, with a map that keeps track of what is drawn
    local drawn, spots, anchor = 0, {}, {}
    local create, provider, map = CreateFrame, ns.Nav.Provider, WorldMapFrame
    local base = getmetatable(UIParent).__index
    local function frame(over) return setmetatable({}, { __index = function(_, k) return over[k] or base(nil, k) end }) end
    local canvas = frame({ GetWidth = function() return 1000 end, GetHeight = function() return 600 end, GetEffectiveScale = function() return 0.5 end, CreateLine = function() end })
    local up = UIParent; UIParent = frame({ GetEffectiveScale = function() return 1 end })
    CreateFrame = function() return frame({ GetParent = function() return canvas end, SetPoint = function(_, _, _, _, x) anchor[#anchor + 1] = x end,
        CreateLine = function() return frame({ Show = function() drawn = drawn + 1 end, SetEndPoint = function(_, _, _, x) spots[#spots + 1] = x end }) end }) end
    WorldMapFrame = frame({ IsShown = function() return true end, GetMapID = function() return 1411 end }); WorldMapFrame.ScrollContainer = { Child = canvas }
    ns.Nav.Provider = function() return "own" end
    MP.pins = {}
    P.plan = { steps = { { quest = 1, kind = "pickup", point = a }, { quest = 1, kind = "turnin", point = far } }, quests = {}, seconds = 0, xp = 0 }
    local okM, err = pcall(MP.Refresh)
    check(okM and drawn == 2 and spots[1] == 900 and spots[2] == 120, "map: a line between the pins and one from you: " .. tostring(err) .. " " .. drawn)
    check(anchor[1] == 60, "map: pins sit on their spot when the map is zoomed: " .. tostring(anchor[1]))
    drawn = 0; ns.profile.mapRoute = false; MP.Refresh(); check(drawn == 0, "map: the line can be turned off"); ns.profile.mapRoute = true
    drawn = 0; ns.profile.mapPins = false; MP.Refresh(); check(drawn == 0, "map: and goes with the pins"); ns.profile.mapPins = true
    CreateFrame, UIParent, WorldMapFrame, ns.Nav.Provider = create, up, map, provider
    MP.pins, MP.lines, MP.first = {}, {}, nil
    P.plan, ns.Print, ns.char.hearth, ns.profile.hearthMinutes = keep.plan, keep.print, keep.hearth, keep.min
end)()

;(function() -- pace stats and mode comparison
    local Pc, P = ns.Pace, ns.Planner
    local keep = { xp = UnitXP, max = UnitXPMax, lvl = UnitLevel, time = time, get = GetTime, afk = UnitIsAFK, inst = IsInInstance, stats = ns.char.stats, seen = WaystrideDB.xpMax, plan = P.plan, level = ns.State.level }
    local xp, max, level, clock, afk, inside = 100, 1000, 10, 5000, false, false
    UnitXP, UnitXPMax, UnitLevel = function() return xp end, function() return max end, function() return level end
    time, GetTime, UnitIsAFK, IsInInstance = function() return clock end, function() return clock end, function() return afk end, function() return inside end
    ns.State.level, WaystrideDB.xpMax = 10, nil
    local function play(minutes) for _ = 1, minutes * 12 do clock = clock + 5; Pc.Tick() end end
    P.plan = { steps = {}, quests = {}, seconds = 3600, xp = 2000 }
    Pc.Reset()
    check(Pc.Levels()[1].part and Pc.Levels()[1].level == 10, "pace: a level joined halfway is marked")
    local n, cap, basis = Pc.Estimate()
    check(basis == "route" and math.abs(n - 900 / 2000 * 3600 / (P.Accuracy() and 1 / P.Accuracy() or 1)) < 1, "pace: before enough play the route's rate is used")
    play(20); xp = 400; Pc.OnXP()
    ns.Fire("QUEST_TURNED_IN", 1, 150)
    local l = Pc.Levels()[1]
    check(l.secs == 1200 and math.abs(l.perHour - 900) < 1 and l.quest == 0.5, "pace: time, xp per hour and quest share")
    afk = true; play(10); afk = false
    check(Pc.Session().secs == 1200, "pace: time away does not count")
    clock = clock + 5000; Pc.Tick(); check(Pc.Levels()[1].secs == 1260, "pace: a long gap counts for a minute at most")
    clock = clock - 60
    -- Level up; the game may still report the old level at that moment
    play(20); xp, max = 50, 1200; Pc.OnXP()
    check(Pc.Levels()[1].level == 11 and Pc.Levels()[2].done, "pace: the bar starting over is a level-up")
    level = 11; Pc.OnXP(); xp = 650; Pc.OnXP()
    local by = {}; for _, e in ipairs(Pc.Levels()) do by[e.level] = e end
    local st = ns.char.stats
    check(st.levels[10].xp == 900 and st.levels[11].xp == 650, "pace: xp is split over the two levels: " .. st.levels[10].xp .. "/" .. st.levels[11].xp)
    n, cap, basis = Pc.Estimate()
    check(basis == "measured" and n and cap > n * 40, "pace: the estimate goes by your own play")
    -- Needs per level: the classic numbers, scaled to what this account has seen
    WaystrideDB.xpMax = nil
    check(Pc.Need(1) == 400 and Pc.Need(10) == 7600 and Pc.Need(29) == 44300 and Pc.Need(30) == 47400 and Pc.Need(31) == 50800 and Pc.Need(59) == 209800, "pace: classic xp per level")
    WaystrideDB.xpMax = { [20] = Pc.Need(20) / 2 }; check(Pc.Need(20) == 11600 and Pc.Need(30) == 23700, "pace: scaled when the game differs")
    -- By mode, with the level taken out
    local main, foc = ns.char.mainQuests, ns.char.focus
    ns.char.stats.modes = { leveling = { secs = 3600, xp = 9500, norm = 3600 * 95 }, main = { secs = 3600, xp = 14500, norm = 3600 * 145 }, picked = { secs = 1800, xp = 100, norm = 1800 * 95 } }
    local modes = Pc.ByMode()
    check(#modes == 3 and math.abs(modes[1].versus - modes[2].versus) < 1e-6 and modes[1].versus > 0 and modes[3].versus < 0, "pace: modes played at different levels compare fairly")
    ns.char.stats.modes.main, ns.char.stats.modes.picked = nil, nil; check(Pc.ByMode()[1].versus == nil, "pace: one mode alone compares with nothing")
    ns.char.focus = { area = 14 }; check(Pc.Mode() == "picked", "pace: a focus counts apart"); ns.char.focus = nil
    ns.char.mainQuests = true; check(Pc.Mode() == "main", "pace: main quests"); inside = true; check(Pc.Mode() == "dungeon", "pace: dungeons apart"); inside = false
    ns.char.mainQuests, ns.char.focus = main, foc
    clock = clock + 2000; check(Pc.Session().secs == 0, "pace: a break starts a new session")
    ns.State.level, level, xp, max = 60, 60, 0, 1; Pc.Reset(); Pc.Tick(); check(Pc.Estimate() == nil, "pace: no estimate at the cap")
    local isShown = WaystridePace and WaystridePace.IsShown
    check(pcall(ns.HandleCommand, "pace") and pcall(ns.HandleCommand, "pace reset"), "pace: the command")
    UnitXP, UnitXPMax, UnitLevel, time, GetTime, UnitIsAFK, IsInInstance = keep.xp, keep.max, keep.lvl, keep.time, keep.get, keep.afk, keep.inst
    ns.State.level, WaystrideDB.xpMax = keep.level, keep.seen

    -- Comparing plans both modes without touching the route or the mode
    local spin = 0; while ns.Util.IsRunning("plan") and spin < 5000 do ns.Util.Step(); spin = spin + 1 end
    refresh(); P.Replan(true)
    local plan, was, forget = P.plan, ns.char.mainQuests, P.forget
    ns.char.focus = { area = 215 }
    local out
    P.turnIn = true
    check(P.Compare(function(o) out = o end) and not P.Compare(function() end), "compare: starts once")
    P.Replan(false, true) -- asked for meanwhile
    P.turnIn = false
    local guard = 0
    while not out and guard < 5000 do ns.Util.Step(); guard = guard + 1 end
    check(out and out.leveling.quests > 0 and out.leveling.perHour > 0 and out.main, "compare: both modes have a result")
    check(P.plan == plan and ns.char.mainQuests == was and ns.char.focus and P.trial == nil and P.forget == forget, "compare: route, mode and focus stay")
    check(ns.Util.IsRunning("plan"), "compare: a replan asked for meanwhile runs next")
    ns.char.focus = nil
    guard = 0; while ns.Util.IsRunning("plan") and guard < 5000 do ns.Util.Step(); guard = guard + 1 end
    check(ns.PacePanel.Describe(out.leveling):find("quest xp/h", 1, true) and ns.PacePanel.Describe({ quests = 0 }) == "no quests right now", "compare: described in words")
    local build = P.Build; P.Build = function() error("boom") end; out = "none"
    local errs, rep = 0, ns.ReportError; ns.ReportError = function() errs = errs + 1 end
    P.Compare(function(o) out = o end); guard = 0; while ns.Util.IsRunning("plan") and guard < 50 do ns.Util.Step(); guard = guard + 1 end
    check(out == nil and P.trial == nil and errs == 1, "compare: a failure is reported and leaves nothing behind"); P.Build, ns.ReportError = build, rep
    P.plan, ns.char.stats = keep.plan, keep.stats
end)()

-- Party: progress and a shared route ---------------------------------------------------
;(function()
    local Pt, P, S = ns.Party, ns.Planner, ns.State
    local spin = 0; while ns.Util.IsRunning("plan") and spin < 5000 do ns.Util.Step(); spin = spin + 1 end
    local keep = { group = IsInGroup, raid = IsInRaid, name = UnitName, get = GetTime, after = C_Timer.After, chat = C_ChatInfo, active = S.active, count = S.activeCount,
                   plan = P.plan, party = ns.char.party, print = ns.Print, focus = ns.char.focus, main = ns.char.mainQuests, popups = StaticPopupDialogs, show = StaticPopup_Show, sync = ns.profile.partySync, n = GetNumGroupMembers }
    local clock, timers, sent, said, inParty, inRaid, names, code = 1000, {}, {}, {}, true, false, { player = "Me", party1 = "Mira", party2 = "Tor" }, 0
    IsInGroup = function(cat) return inParty and cat == nil end
    IsInRaid = function() return inRaid end
    GetNumGroupMembers = function() return 3 end
    UnitName = function(u) return names[u] end
    GetTime = function() return clock end
    C_Timer.After = function(s, fn) timers[#timers + 1] = { at = clock + s, fn = fn } end
    C_ChatInfo = { SendAddonMessage = function(p, t, w) sent[#sent + 1] = { p, t, w, clock } return code end, RegisterAddonMessagePrefix = function() return 0 end }
    ns.Print = function(t) said[#said + 1] = t end
    local function run(secs)
        local stop = clock + secs
        while true do
            local best
            for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
            if not best then break end
            local t = table.remove(timers, best); clock = math.max(clock, t.at); t.fn()
        end
        clock = stop
        local g = 0; while ns.Util.IsRunning("plan") and g < 5000 do ns.Util.Step(); g = g + 1 end
    end
    local function body(kind)
        local parts
        for _, m in ipairs(sent) do
            local k, at, total, b = m[2]:match("^1(%u)%d+%.(%d+)%.(%d+):(.*)$")
            if k == kind then if at == "1" then parts = {} end parts[tonumber(at)] = b end
        end
        return parts and table.concat(parts)
    end
    local seq = 0
    local function from(who, kind, b, where) seq = seq + 1; Pt.OnMessage("Waystride", "1" .. kind .. seq .. ".1.1:" .. b, where or "PARTY", who) end
    ns.char.party, ns.char.focus, ns.char.mainQuests, ns.profile.partySync, Pt.members = nil, nil, nil, true, {}
    refresh(); P.Replan(true)
    S.active = { [1] = { title = "One", complete = false, objectives = { { have = 3, need = 8 } } } }; S.activeCount = 1

    -- Sending
    ns.Fire("GROUP_ROSTER_UPDATE"); run(20)
    check(body("H") and body("H"):find(";1;N;$") and body("Q") == "1:3/8" and not body("R"), "party: says hello with quest progress, no route unless leading")
    local okAll, gap, last = true, 99, nil
    for _, m in ipairs(sent) do
        okAll = okAll and m[1] == "Waystride" and m[3] == "PARTY" and #m[2] <= 255
        if last then gap = math.min(gap, m[4] - last) end last = m[4]
    end
    check(okAll and gap >= 1, "party: short messages, to the party only, at least a second apart")
    local n = #sent; ns.Fire("WS_PROGRESS"); run(10); check(#sent == n, "party: nothing new, nothing sent")
    S.active[1].objectives[1].have = 4; ns.Fire("WS_PROGRESS"); S.active[1].objectives[1].have = 5; ns.Fire("WS_PROGRESS"); run(10)
    check(#sent == n + 1 and body("Q") == "1:5/8", "party: quick progress goes out once, the newest")
    code = 3; n = #sent; S.active[1].objectives[1].have = 6; ns.Fire("WS_PROGRESS"); run(3); code = 0; run(10)
    check(#sent > n + 1 and body("Q") == "1:6/8", "party: a refused message is tried again"); n = #sent
    inRaid = true; ns.Fire("WS_PROGRESS"); S.active[1].objectives[1].have = 7; ns.Fire("WS_PROGRESS"); run(10); check(#sent == n, "party: silent in raids"); inRaid = false
    ns.profile.partySync = false; ns.Fire("WS_PROGRESS"); run(10); check(#sent == n, "party: silent when switched off"); ns.profile.partySync = true

    -- Receiving: only party members, only what makes sense
    from("Mira", "H", "11;n;0;N;"); from("Mira", "Q", "1:5/8,2:c")
    from("Stranger", "Q", "1:8/8"); from("Me", "Q", "1:8/8"); from("Tor", "Q", "1:8/8", "WHISPER")
    check(Pt.members.Mira and Pt.members.Mira.level == 11 and not Pt.members.Stranger and not Pt.members.Me and not Pt.members.Tor, "party: only current members, over the party channel")
    local junk = true
    for _, t in ipairs({ "", "1Q", "1Q1.1.1:", "1Z1.1.1:x", "1Q1.9.2:1:c", "1Q1.1.999:1:c", "2Q1.1.1:1:c", "1H1.1.1:999;n;0;N;", "1R1.1.1:99999999999p", "1Q1.1.1:1:////", "1H1.1.1:|cff;;;" }) do
        junk = junk and pcall(Pt.OnMessage, "Waystride", t, "PARTY", "Tor")
    end
    check(junk and Pt.members.Mira.level == 11, "party: junk does no harm")
    Pt.OnMessage("Waystride", "1Q77.2.2:3/8", "PARTY", "Tor"); Pt.OnMessage("Waystride", "1Q77.1.2:1:", "PARTY", "Tor")
    check(Pt.members.Tor.quests[1] and Pt.members.Tor.quests[1][1].have == 3, "party: long messages come together in any order")
    local line = Pt.CardLine({ quest = 1, kind = "objective", index = 1 })
    check(line and line:find("Mira 5/8", 1, true) and line:find("Tor 3/8", 1, true), "party: progress on the card: " .. tostring(line))
    check(Pt.CardLine({ quest = 2, kind = "turnin" }):find("Mira done", 1, true) and Pt.CardLine({ quest = 1, kind = "turnin" }):find("not done yet", 1, true) and not Pt.CardLine({ quest = 5, kind = "pickup" }), "party: who still needs a quest")

    -- Following: asked first, own rules, leader's order
    local popup; StaticPopupDialogs = {}; StaticPopup_Show = function(which, text, _, data) popup = { which, text, data } end
    S.active, S.activeCount = {}, 0; refresh(); P.Replan(true)
    local mine = {}; for _, st in ipairs(P.plan.steps) do if st.quest > 0 then mine[#mine + 1] = st end end
    local ids, seen = {}, {}; for _, st in ipairs(mine) do if not seen[st.quest] then seen[st.quest] = true; ids[#ids + 1] = st.quest end end
    check(#ids >= 2, "party: test route has quests")
    from("Mira", "H", "11;n;0;L;")
    check(popup and popup[2] == "Mira" and popup[3] == "Mira" and not Pt.Following() and P.plan.party == nil, "party: a leader is offered, never followed unasked")
    -- Mira does the quests in the opposite order, and one this character can't do
    local C = { pickup = "p", objective = "o", turnin = "t" }
    local cannot; for id in pairs(ns.Data.index) do if not seen[id] and not ns.Filter.Check(id, S.level, true) and (not cannot or id < cannot) then cannot = id end end
    local order = { cannot .. "p" }
    local flipped, later = {}, {}
    for i = #ids, 1, -1 do if ns.Filter.Check(ids[i], S.level) then flipped[#flipped + 1] = ids[i] else table.insert(later, 1, ids[i]) end end
    for _, id in ipairs(later) do flipped[#flipped + 1] = id end
    for _, id in ipairs(flipped) do for _, st in ipairs(mine) do if st.quest == id then order[#order + 1] = st.quest .. C[st.kind] .. (st.kind == "objective" and st.index or "") end end end
    StaticPopupDialogs.WAYSTRIDE_PARTY.OnAccept(nil, popup[3]); from("Mira", "R", table.concat(order, ",")); run(10); run(10)
    check(Pt.Following() == "Mira" and P.plan.party and P.plan.party.leader == "Mira", "party: following plans the leader's route")
    local got, gotSeen = {}, {}
    for _, st in ipairs(P.plan.steps) do if st.quest > 0 and not gotSeen[st.quest] and seen[st.quest] then gotSeen[st.quest] = true; got[#got + 1] = st.quest end end
    local firsts, fs = {}, {}
    for _, t in ipairs(order) do local q = tonumber(t:match("^%d+")); if seen[q] and not fs[q] then fs[q] = true; firsts[#firsts + 1] = q end end
    check(table.concat(got, ",") == table.concat(firsts, ","), "party: in the leader's order: " .. table.concat(got, ",") .. " / " .. table.concat(firsts, ","))
    check(not P.plan.quests[cannot] and body("C") == tostring(cannot), "party: a quest you can't do stays out, and the leader hears of it")
    check(ns.UI.HeaderText():find("Following Mira", 1, true), "party: the bar says whose route it is")
    -- The leader is past the pickup, you are not: it is still yours to do, and first
    local q = ids[1]
    from("Mira", "R", q .. "t"); run(10)
    local pos = {}; for i, st in ipairs(P.plan.steps) do if st.quest == q then pos[st.kind] = pos[st.kind] or i end end
    check(pos.pickup and pos.turnin and pos.pickup < pos.turnin, "party: steps you still need come in, in order")
    local ordered = true
    for _, id in ipairs(ids) do
        local at = {}; for i, st in ipairs(P.plan.steps) do if st.quest == id then if st.kind == "pickup" then at.p = i elseif st.kind == "turnin" then at.t = i else at.o = i end end end
        ordered = ordered and not (at.p and at.o and at.p > at.o) and not (at.o and at.t and at.o > at.t)
    end
    check(ordered, "party: every quest runs pickup, objective, turn-in")
    -- The leader handed in a quest just before you: its follow-up is not out of reach
    local pre, nxt; for _, st in ipairs(mine) do if st.kind == "pickup" and st.after and not pre then pre, nxt = next(st.after), st.quest end end
    check(pre and nxt, "party: test route has a follow-up")
    from("Mira", "R", pre .. "p," .. pre .. "t," .. nxt .. "p"); run(10); run(10)
    S.active = { [pre] = { title = "Pre", complete = true, objectives = {} } }; S.activeCount = 1; sent = {}
    from("Mira", "R", nxt .. "p," .. nxt .. "t"); run(10); run(10)
    local a1, a2; for i, st in ipairs(P.plan.steps) do if st.quest == pre and st.kind == "turnin" then a1 = i elseif st.quest == nxt and st.kind == "pickup" then a2 = i end end
    check(a1 and a2 and a1 < a2 and (body("C") or "") == "", "party: hand yours in, then the follow-up")
    S.active, S.activeCount = {}, 0
    from("Mira", "R", tostring(cannot) .. "p"); run(10)
    check(P.plan.party == nil and #P.plan.steps > 0, "party: nothing in it for you: your own route")
    from("Mira", "H", "11;n;0;N;"); run(10); check(not Pt.Following() and P.plan.party == nil, "party: the leader stops, your own route is back")
    check(not Pt.Follow("Mira") and not Pt.Follow("Nobody"), "party: only a leader can be followed")

    -- Leading
    sent = {}; check(Pt.Lead() and Pt.Leading(), "party: leading"); run(20)
    check(body("H"):find(";L;$") and body("R") and body("R"):match("^%d+[pot]"), "party: the route goes out: " .. tostring(body("R")))
    local lead = tonumber(body("R"):match("^%d+"))
    from("Mira", "H", "11;n;0;F;Me"); from("Mira", "C", tostring(lead))
    check(Pt.members.Mira.follows and Pt.Factor(lead) < 1 and Pt.Factor(99999) == 1, "party: quests a follower can't do count for less"); run(10)
    from("Mira", "C", ""); from("Mira", "Q", lead .. ":c"); check(Pt.Factor(lead) > 1, "party: quests a follower has count for more")
    from("Tor", "H", "9;n;0;F;Mira"); check(not Pt.members.Tor.follows, "party: following somebody else is not following you")
    local lines, a = Pt.Status(); check(table.concat(lines, "\n"):find("follows you", 1, true) and a[1] == "Stop leading", "party: the Group tab says so")
    check(pcall(ns.HandleCommand, "party") and pcall(ns.HandleCommand, "party stop") and not Pt.Leading() and Pt.Factor(lead) == 1, "party: the command")

    -- Leaving
    from("Mira", "H", "11;n;0;L;"); Pt.Follow("Mira"); run(10); names.party1 = nil; clock = clock + 100; ns.Fire("GROUP_ROSTER_UPDATE"); run(10)
    check(not Pt.Following() and not Pt.members.Mira and Pt.members.Tor, "party: a leader who left is no longer followed")
    Pt.Lead(); run(10); inParty = false; ns.Fire("GROUP_ROSTER_UPDATE"); run(10); check(not Pt.Leading() and not next(Pt.members), "party: no party, no leading")
    check(not Pt.Lead(), "party: cannot lead alone")

    IsInGroup, IsInRaid, UnitName, GetTime, C_Timer.After, C_ChatInfo, GetNumGroupMembers = keep.group, keep.raid, keep.name, keep.get, keep.after, keep.chat, keep.n
    S.active, S.activeCount, P.plan, ns.char.party, ns.Print, ns.char.focus, ns.char.mainQuests = keep.active, keep.count, keep.plan, keep.party, keep.print, keep.focus, keep.main
    StaticPopupDialogs, StaticPopup_Show, ns.profile.partySync, Pt.members = keep.popups, keep.show, keep.sync, {}
end)()

-- Gear finder --------------------------------------------------------------------------
;(function()
    local Gf, G, P, S, NI = ns.GearFinder, ns.Gear, ns.Planner, ns.State, ns.NpcIndex
    local spin = 0; while (ns.Util.IsRunning("plan") or ns.Util.IsRunning("gearfind")) and spin < 5000 do ns.Util.Step(); spin = spin + 1 end
    local keep = { item = ns.LibQuestieDB.Item, info = GetItemInfo, C_Item = C_Item, inv = GetInventoryItemLink, print = ns.Print, plan = P.plan, active = S.active, count = S.activeCount, file = S.classFile,
                   npc = NI.info, ready = NI.ready, spec = ns.char.gearSpec, dungeons = ns.Dungeons.List, geo = ns.Geo.dungeons, prep = ns.char.dungeonPrep, done = S.completed, focus = ns.profile.classChainFocus, choice = ns.profile.rewardChoice }
    local said, owned, loaded = {}, {}, {}
    ns.Print = function(t) said[#said + 1] = t end
    -- id = { class, sub, loc, item level, agility, source... }
    local gear = {
        [7001] = { 4, 2, "INVTYPE_LEGS", 10, 12, quests = { 8 } }, [7002] = { 4, 2, "INVTYPE_LEGS", 10, 3, quests = { 8 } },
        [7003] = { 4, 2, "INVTYPE_HAND", 10, 9, quests = { 43 } }, [7004] = { 4, 2, "INVTYPE_HAND", 10, 9, quests = { 3 } },
        [7005] = { 4, 4, "INVTYPE_HEAD", 10, 30, quests = { 8 } }, [7006] = { 4, 2, "INVTYPE_HEAD", 40, 30, quests = { 8 } },
        [7007] = { 4, 2, "INVTYPE_FEET", 11, 7, drops = { 8001 } }, [7008] = { 4, 2, "INVTYPE_FEET", 11, 20, drops = { 8002 } },
        [7009] = { 4, 2, "INVTYPE_FEET", 11, 20, drops = { 8003 } }, [7010] = { 4, 2, "INVTYPE_WAIST", 12, 6, vendors = { 8004, 8005 } },
        [7011] = { 4, 2, "INVTYPE_WRIST", 12, 8, drops = { 8006 } }, [7012] = { 4, 2, "INVTYPE_CHEST", 10, 1, quests = { 8 } },
        [7013] = { 4, 2, "INVTYPE_WAIST", 12, 9, vendors = { 8004 }, quality = 4 }, [7014] = { 4, 2, "INVTYPE_SHOULDER", 9, 5, quests = { 40 } },
    }
    local function id(l) return tonumber(tostring(l):match("%d+")) end
    ns.LibQuestieDB.Item = setmetatable({ GetAllIds = function() local o = {} for k in pairs(gear) do o[#o + 1] = k end return o end,
        class = function(i) return gear[i] and gear[i][1] end, subClass = function(i) return gear[i] and gear[i][2] end, itemLevel = function(i) return gear[i] and gear[i][4] end, requiredLevel = function() return 0 end,
        questRewards = function(i) return gear[i] and gear[i].quests end, npcDrops = function(i) return gear[i] and gear[i].drops or keep.item.npcDrops(i) end, vendors = function(i) return gear[i] and gear[i].vendors end }, { __index = keep.item })
    GetItemInfo = function(l) local g = loaded[id(l)] and gear[id(l)] or l == "worn" and { 4, 2, "INVTYPE_CHEST", 10, 5 } if not g then return nil end
        return "Item " .. tostring(l), l, g.quality or 2, g[4], 1, "", "", 1, g[3], 1, 100, g[1], g[2], 1 end
    C_Item = { GetItemStats = function(l) local g = l == "worn" and { [5] = 5 } or gear[id(l)] return g and { ITEM_MOD_AGILITY_SHORT = g[5] } end, GetItemCount = function(i) return owned[i] or 0 end,
               GetItemInfoInstant = function(i) return i, "", "", gear[i][3] end, RequestLoadItemDataByID = function(i) loaded[i] = true end }
    GetInventoryItemLink = function(_, slot) return slot == 5 and "worn" or nil end
    local spawn = { [14] = { { 55, 55 } } }
    for n = 8001, 8006 do npcs[n] = { name = "Npc " .. n, spawns = spawn, zoneID = 14 } end
    NI.ready = true
    NI.info = setmetatable({ [8001] = { min = 10, max = 10, rank = 4, flags = 0, zone = 14 }, [8002] = { min = 10, max = 10, rank = 0, flags = 0, zone = 14 }, [8003] = { min = 20, max = 20, rank = 4, flags = 0, zone = 14 },
        [8004] = { min = 30, max = 30, rank = 0, flags = 4, friendly = "H", zone = 14 }, [8005] = { min = 30, max = 30, rank = 0, flags = 4, friendly = "A", zone = 14 }, [8006] = { min = 12, max = 12, rank = 1, flags = 0, zone = 718 } }, { __index = keep.npc })
    ns.Geo.dungeons = { [718] = { "The Test Caverns" } }
    ns.Dungeons.List = function() return { { key = "TC", name = "Test Caverns", map = 1411, x = 40, y = 40, min = 8, max = 12, faction = 3, quests = {} } } end
    S.active, S.activeCount, S.classFile, ns.char.gearSpec, ns.char.gearGoal, ns.profile.classChainFocus = {}, 0, "HUNTER", nil, nil, true
    ns.Data.Invalidate(); G.Forget(true); Gf.Forget()
    P.forget = true; P.Replan(true)
    -- A plan in the background keeps notes of its own: let it finish before the finder is judged.
    local function settle() local n = 0 while ns.Util.IsRunning("plan") and n < 5000 do ns.Util.Step(); n = n + 1 end end
    local function look()
        Gf.Search(); local n = 0
        while ns.Util.IsRunning("gearfind") and n < 5000 do ns.Util.Step(); n = n + 1 end
        local by = {}; for _, e in ipairs(Gf.list) do by[e.id] = e end return by
    end
    local by = look()
    check(by[7001] and by[7001].source.quest == 8 and by[7001].slot == 7, "finder: a quest reward that beats an empty slot")
    check(Gf.list[1].gain >= Gf.list[#Gf.list].gain and by[7001].gain > by[7002].gain, "finder: the biggest first")
    check(not by[7005] and not by[7006], "finder: no plate for a hunter, no slips in the data")
    check(not by[7012], "finder: worse than what you wear is no find")
    check(not by[7003] and by[7004] and by[7004].source.how and by[7004].source.quest == 3, "finder: only quests within reach")
    check(by[7007] and by[7007].source.kind == "drop" and not by[7008] and not by[7009], "finder: rare mobs at your level, no common ones")
    check(by[7010] and by[7010].source.kind == "vendor" and by[7010].source.npc == 8004 and not by[7013] and Gf.Cost(by[7010]) == 500, "finder: vendors of your side, nothing that takes tokens")
    check(by[7011] and by[7011].source.kind == "dungeon" and by[7011].source.dungeon == "TC" and Gf.Describe(by[7011].source):find("Npc 8006", 1, true), "finder: dungeon drops name the dungeon and the boss")
    ns.SetMode("hardcore"); G.Forget(true); by = look(); check(not by[7011] and not by[7007], "finder: hardcore leaves out dungeons and mobs near your level"); ns.SetMode("normal"); by = look()
    settle()
    check(next(ns.Filter.assumeDone) == nil, "finder: leaves the planner's notes alone")
    ns.Filter.assumeDone[99] = true; look(); check(ns.Filter.assumeDone[99], "finder: also those of a plan in the making"); ns.Filter.assumeDone[99] = nil

    -- The route favors quests with an upgrade
    check(ns.Rewards.IsUpgrade(8) and not ns.Rewards.IsUpgrade(7) and ns.Score.UpgradeFactor({ id = 8 }) > 1, "finder: a quest you have not picked up counts as an upgrade")
    ns.profile.gearFinder = false; check(not ns.Rewards.IsUpgrade(8), "finder: not when switched off"); ns.profile.gearFinder = true

    -- Going for one: a quest and what leads to it, ahead of class quests
    local chain = by[7004]; local lead = {}
    Gf.Go(chain); P.Replan(true)
    for i, st in ipairs(P.plan.steps) do if st.quest and st.quest > 0 then lead[#lead + 1] = st.quest end end
    check(Gf.IsGoal(3) and Gf.IsGoal(1) and not Gf.IsGoal(6), "finder: the goal and the quests before it")
    local first = {}; for i, st in ipairs(P.plan.steps) do if st.kind == "objective" then first[st.quest] = first[st.quest] or i end end
    check(first[1] and first[3] and first[6] and first[1] < first[6] and first[3] < first[6], "finder: they lead the route: " .. table.concat(lead, ","))
    check(P.plan.quests[6], "finder: class quests come after")
    local steps = { { quest = 6, kind = "pickup" }, { quest = 13, kind = "pickup", before = 1 }, { quest = 13, kind = "turnin" }, { quest = 1, kind = "pickup" }, { quest = 1, kind = "turnin" } }
    P.FocusClass(steps, true)
    check(steps[1].quest == 13 and steps[3].quest == 1 and steps[5].quest == 6, "finder: a lead-in comes along instead of holding the goal back")
    Gf.Go(by[7014] or { id = 7014, source = { kind = "quest", quest = 40, name = "Old Errand" } }); P.Replan(true)
    check(P.plan.quests[40], "finder: a grey quest is fine when you are after its reward")
    ns.profile.rewardChoice = "upgrade"; loaded[7001], loaded[7002] = true, true
    ns.char.gearGoal = { id = 7002, name = "x", kind = "quest", quest = 8 }
    check(ns.AutoQuest.ChooseReward(2, function(i) return "item:" .. 7000 + i end) == 2, "finder: hands in for the reward you were after")
    S.completed = setmetatable({ [8] = true }, { __index = keep.done }); Gf.Check(); check(not Gf.Goal(), "finder: the quest is done, so is the goal"); S.completed = keep.done
    -- A vendor or a mob is a stop at the front, until you have the item
    Gf.Go(by[7010]); P.Replan(true)
    check(P.plan.steps[1].kind == "gear" and P.plan.steps[1].action:find("Npc 8004", 1, true) and pcall(ns.UI.Refresh), "finder: the vendor leads the route")
    P.Replan(true, true); local stops = 0; for _, st in ipairs(P.plan.steps) do if st.kind == "gear" then stops = stops + 1 end end; check(stops == 1, "finder: one stop, not one per plan")
    owned[7010] = 1; Gf.Check(); P.Replan(true); check(not Gf.Goal() and P.plan.steps[1].kind ~= "gear", "finder: got it, the normal route is back")
    Gf.Go(by[7011]); check(ns.char.dungeonPrep == "TC", "finder: a dungeon is prepared"); Gf.Clear(); check(not ns.char.dungeonPrep and not Gf.Clear(), "finder: and let go")

    -- The window
    local Fp = ns.FinderPanel
    check(#Fp.Shown() == #Gf.list, "finder: the window shows every find")
    Fp.off.quest = true; Fp.slot = 6; check(#Fp.Shown() == 1 and Fp.Shown()[1].e.id == 7010, "finder: filters"); Fp.off.quest, Fp.slot = nil, nil
    check(pcall(Fp.Refresh) and pcall(ns.HandleCommand, "gear find") and pcall(ns.HandleCommand, "gear find stop") and Fp.Status(3):find("3 upgrades", 1, true), "finder: the window and the command")

    for n = 8001, 8006 do npcs[n] = nil end
    ns.LibQuestieDB.Item, GetItemInfo, C_Item, GetInventoryItemLink, ns.Print = keep.item, keep.info, keep.C_Item, keep.inv, keep.print
    NI.info, NI.ready, ns.Dungeons.List, ns.Geo.dungeons, ns.char.dungeonPrep, ns.char.gearSpec, ns.char.gearGoal = keep.npc, keep.ready, keep.dungeons, keep.geo, keep.prep, keep.spec, nil
    P.plan, S.active, S.activeCount, S.classFile, ns.profile.classChainFocus, ns.profile.rewardChoice = keep.plan, keep.active, keep.count, keep.file, keep.focus, keep.choice
    G.Forget(true); Gf.Forget(); Gf.list, Gf.byQuest = {}, {}; ns.Data.Invalidate()
end)()

-- Pet skill route (Houndmaster's steps) ------------------------------------------------------
;(function()
    local T, P, S = ns.Taming, ns.Planner, ns.State
    local function idle() local n = 0; while ns.Util.IsRunning("plan") and n < 9000 do ns.Util.Step(); n = n + 1 end end
    idle()
    local keep = { plan = P.plan, print = ns.Print, class = S.classFile, faction = S.faction, info = ns.NpcIndex.info, near = ns.NpcIndex.NearestService, char = {} }
    for _, k in ipairs({ "focus", "cleanup", "explore", "farm", "taming" }) do keep.char[k] = ns.char[k]; ns.char[k] = nil end
    local said = {}
    ns.Print = function(t) said[#said + 1] = t end
    S.classFile = "MAGE"; T.Command(""); check(said[#said]:find("for hunters", 1, true), "taming: hunters only")
    S.classFile = "HUNTER"; T.Command(""); check(said[#said]:find("Houndmaster", 1, true), "taming: says it needs Houndmaster")
    check(not T.Active() and not T.TempPet() and T.Build() == nil and not T.Connect(), "taming: nothing without Houndmaster")
    local on, temp, skipped, guide, tell, shown = false, false, nil, nil, nil, 0
    local list = {
        { kind = "stable", title = "Learn pet skills", action = "Put your pet in the stable", note = "Careful", point = { map = 1411, x = 50, y = 40, name = "Shoja'my", npc = 9989 }, work = 30 },
        { kind = "tame", title = "Learn pet skills", action = "Tame Dire Mottled Boar", name = "Dire Mottled Boar", beast = 3099, point = { map = 1411, x = 52, y = 42, name = "Dire Mottled Boar", npc = 3099 }, work = 240 },
        { kind = "teach", title = "Learn pet skills", action = "Teach your pets" },
    }
    HoundmasterAPI = { version = 1, SetGuide = function(g) guide = g end, OnChange = function(f) tell = f end, Active = function() return on end, Steps = function() return list end,
        Start = function() on = true; tell("start"); return true end, Stop = function() local was = on; on = false; tell("stop"); return was end,
        Skip = function(s) skipped = s end, Show = function() shown = shown + 1 end, TempPet = function() return temp end }
    check(T.Connect() and not T.Connect() and guide and tell, "taming: connects once")
    T.Command(""); check(shown == 1, "taming: opens Houndmaster's window")
    ns.char.farm = { kind = "herb" }; T.Command("start"); idle()
    check(T.Active() and ns.char.farm == nil and P.plan.taming and #P.plan.steps == 3, "taming: replaces what was picked before")
    local a, b, c = P.plan.steps[1], P.plan.steps[2], P.plan.steps[3]
    check(a.quest == -301 and a.point.name == "Shoja'my" and P.Describe(a) == "Learn pet skills: Put your pet in the stable", "taming: a step with a place")
    check(c.anywhere and c.point == nil and P.NextLocated(P.plan) == a, "taming: a step without a place")
    check(ns.UI.InfoLine(a):find("Careful", 1, true), "taming: the note is on the card")
    local names, mobs = ns.TargetButton.Names(b); check(names[1] == "Dire Mottled Boar" and not mobs, "taming: the target button finds the beast and sets no skull")
    ns.UI.Skip(-302); check(skipped == list[2], "taming: skipping tells Houndmaster which step"); idle()
    list = { list[2] }; tell("step"); check(T.Skip(-999) == false, "taming: no such step"); P.Replan(true); check(#P.plan.steps == 1 and P.plan.steps[1].beast == 3099, "taming: a change there is a new plan here")
    check(ns.Pace.Mode() == "picked" and not ns.Main.Active(), "taming: other modes stand aside")
    ns.Focus.SetZone(14); idle(); check(not T.Active() and T.Waiting() and not P.plan.taming, "taming: a focus replaces it, Houndmaster keeps the route")
    T.Command("start"); idle(); check(T.Active() and ns.char.focus == nil and P.plan.taming, "taming: and back to it")
    list = {}; P.Replan(true); check(not P.plan.taming and ns.char.taming == nil, "taming: no steps left, back to leveling")
    T.Follow(); T.Command("stop"); idle(); check(not on and not T.Active(), "taming: stop"); T.Command("stop"); check(said[#said]:find("not on", 1, true), "taming: nothing to stop")
    -- The guide's answers.
    local p, q = { map = 1411, x = 50, y = 40 }, { map = 1411, x = 60, y = 40 }
    check(guide.travel(p, p) < 1 and guide.travel(p, q) > 5 and guide.travel(p, { map = 1 }) == nil, "taming: travel times")
    S.faction = "Alliance"; check(guide.allowed(1, 1411) == false and guide.allowed(1, 1429), "taming: not in the other faction's starting zones")
    ns.NpcIndex.info = { [5] = { friendly = "H" }, [6] = { friendly = "A" }, [7] = {} }
    check(guide.allowed(5, 1413) and guide.allowed(7, 1413) and not guide.allowed(6, 1436), "taming: no friendly beasts")
    ns.NpcIndex.NearestService = function(_, flag) return flag == "STABLEMASTER" and { npc = 5, name = "Erma", point = { map = 1429, mx = 42, my = 65 } } or nil end
    local st = guide.stable(p); check(st.name == "Erma" and st.map == 1429 and st.x == 42 and st.npc == 5, "taming: the nearest stable master")
    local mode, lv = ns.GetMode, S.level; S.level = 20; ns.GetMode = function() return "hardcore" end; check(guide.level() == 18, "taming: lower beasts in hardcore")
    ns.GetMode = function() return "normal" end; check(guide.level() == 20, "taming: up to your level"); ns.GetMode, S.level = mode, lv
    -- A beast kept to learn from is not leveled.
    local ue, ul = UnitExists, UnitLevel
    UnitExists, UnitLevel = function() return true end, function() return 5 end
    check(ns.Pet.Status() ~= nil, "taming: your own pet counts"); temp = true; check(ns.Pet.Status() == nil, "taming: no catch-up for a pet you give up again")
    UnitExists, UnitLevel = ue, ul
    HoundmasterAPI, T.connected = nil, nil
    ns.NpcIndex.info, ns.NpcIndex.NearestService, S.classFile, S.faction, ns.Print, P.plan = keep.info, keep.near, keep.class, keep.faction, keep.print, keep.plan
    for _, k in ipairs({ "focus", "cleanup", "explore", "farm", "taming" }) do ns.char[k] = keep.char[k] end
    ns.Planner.fresh = nil
end)()

-- Farming ---------------------------------------------------------------------------------
;(function()
    local Fa, P, S, NI, Ga, LQ = ns.Farm, ns.Planner, ns.State, ns.NpcIndex, ns.Gather, ns.LibQuestieDB
    local function idle() local n = 0; while (ns.Util.IsRunning("plan") or ns.Util.IsRunning("farm") or ns.Util.IsRunning("gearfind")) and n < 9000 do ns.Util.Step(); n = n + 1 end end
    idle()
    local keep = { item = LQ.Item, object = LQ.Object, npc = LQ.Npc, skills = Ga.Skills, info = NI.info, zones = NI.byZone, ready = NI.ready, print = ns.Print, plan = P.plan, C_Item = C_Item, levels = ns.Explore.Levels, me = ns.Geo.PlayerPoint, name = ns.Data.NpcName }
    local said, herb, mine, count = {}, 80, nil, 0
    ns.Print = function(t) said[#said + 1] = t end
    Ga.Skills = function() return herb, mine end
    -- A ring of nodes in Durotar (area 14), a crowd in one spot, and one far off.
    local ring, crowd = {}, {}
    for i = 0, 11 do ring[#ring + 1] = { 50 + 12 * math.cos(i * math.pi / 6), 50 + 12 * math.sin(i * math.pi / 6) } end
    for i = 1, 20 do crowd[i] = { 50 + i * 0.15, 50 } end
    local objs = { Peacebloom = { 9001, { [14] = ring } }, Mageroyal = { 9002, { [14] = crowd } }, ["Tin Vein"] = { 9003, { [14] = ring } }, Dreamfoil = { 9004, { [14] = ring } } }
    LQ.Object = setmetatable({ IdsByName = function(n) return objs[n] and { objs[n][1] } or {} end,
        GetRaw = function(id) for _, o in pairs(objs) do if o[1] == id then return o[2] end end end }, { __index = keep.object })
    local mobs = { [9101] = { "Defias Bandit", 17, 8 }, [9102] = { "Mottled Boar", 7, 8, "AH" }, [9103] = { "Harvest Golem", 17, 8 }, [9104] = { "Riverpaw Brute", 20, 16 }, [9105] = { "Razor Hill Grunt", 85, 8, "H" } }
    NI.info, NI.byZone, NI.ready = {}, { [14] = { hostile = {}, elite = {}, service = {} } }, true
    for id, m in pairs(mobs) do NI.info[id] = { min = m[3], max = m[3], rank = 0, flags = 0, friendly = m[4], zone = 14 }; if not m[4] then table.insert(NI.byZone[14].hostile, id) end end
    LQ.Npc = setmetatable({ factionID = function(id) return mobs[id] and mobs[id][2] end, spawns = function(id) return mobs[id] and { [14] = ring } or keep.npc.spawns(id) end }, { __index = keep.npc })
    ns.Data.NpcName = function(id) return mobs[id] and mobs[id][1] or keep.name(id) end
    LQ.Item = setmetatable({ name = function(id) return ({ [769] = "Chunk of Boar Meat", [770] = "Junk" })[id] end, IdsByName = function(n) return n == "Chunk of Boar Meat" and { 769 } or nil end,
        npcDrops = function(id) return id == 769 and { 9102, 9105 } or nil end }, { __index = keep.item })
    C_Item = setmetatable({ GetItemCount = function() return count end }, { __index = keep.C_Item })
    ns.Explore.Levels = function() return 1, 10 end

    -- What you type
    check(Fa.Parse("Herbs").kind == "herb" and Fa.Parse("ore").kind == "ore" and Fa.Parse("chests").kind == "chest", "farm: kinds")
    check(Fa.Parse("tin").node == "Tin Vein" and Fa.Parse("tin ore").node == "Tin Vein" and Fa.Parse("mageroyal").node == "Mageroyal", "farm: a node by part of its name")
    local wool = Fa.Parse("wool 40"); check(wool.kind == "cloth" and wool.id == 2592 and wool.want == 40, "farm: cloth with an amount")
    check(Fa.Parse("chunk of boar meat").id == 769 and Fa.Parse("|Hitem:769:0|h[x]|h").id == 769, "farm: an item by name or link")
    check(Fa.Parse("|Hitem:770|h") == nil and Fa.Parse("nonsense") == nil and Fa.Parse("") == nil, "farm: nothing to farm")
    check(Fa.ClothFor(9).id == 2589 and Fa.ClothFor(30).id == 4306 and Fa.ClothFor(60).id == 14047, "farm: cloth for your level")
    check(Fa.IsHumanoid(9101) and not Fa.IsHumanoid(9102) and not Fa.IsHumanoid(9103), "farm: humanoids by faction, no golems")

    -- Skins
    local skinning; local wasSkin = Ga.Skinning; Ga.Skinning = function() return skinning end
    check(Ga.SkinNeed(8) == 1 and Ga.SkinNeed(15) == 50 and Ga.SkinNeed(30) == 150, "farm: the skill a beast takes")
    check(Fa.Parse("skins").kind == "skin" and Fa.Parse("leather").kind == "skin" and Fa.Parse("light leather 20").id == 2318 and Fa.Parse("heavy").kind == "leather" and Fa.Parse("item:4304").kind == "leather", "farm: skins and leathers")
    mobs[9102][2] = 189; mobs[9106] = { "Adult Plainstrider", 189, 8, "AH" }; mobs[9107] = { "Gray Forest Wolf", 38, 16 }; mobs[9108] = { "Off-Duty Pack Kodo", 0, 8, "AH" }
    for id = 9106, 9108 do NI.info[id] = { min = mobs[id][3], max = mobs[id][3], rank = 0, flags = 0, friendly = mobs[id][4], zone = 14 } end
    check(Fa.IsBeast(9102) and Fa.IsBeast(9107) and not Fa.IsBeast(9106) and not Fa.IsBeast(9108) and not Fa.IsBeast(9101), "farm: beasts by faction and name")
    local function skin(text) Fa.Find(Fa.Parse(text)); idle(); return Fa.results[1] end
    check(not skin("skins") and Fa.why:find("not learned Skinning", 1, true), "farm: skins need Skinning")
    local lv = S.level; S.level = 20; skinning = 1
    local sk = skin("skins"); check(sk and sk.names == "Mottled Boar", "farm: neutral beasts, only those your skill can skin: " .. tostring(sk and sk.names or Fa.why))
    check(not skin("light leather") == false, "farm: a leather by the beast's level")
    NI.info[9102], NI.info[9106] = nil, nil; check(not skin("skins") and Fa.why:find("Skinning 60", 1, true), "farm: says what skill is missing: " .. tostring(Fa.why))
    skinning = 60; sk = skin("skins"); check(sk and sk.names == "Gray Forest Wolf", "farm: more skill, more beasts")
    Fa.Start(Fa.target, sk); idle(); P.Replan(true); check(P.plan.farm and P.plan.steps[1].action == "Kill and skin Gray Forest Wolf", "farm: the card says to skin them"); ns.char.farm = nil; idle()
    -- Only the leathers you ticked
    NI.info[9102] = { min = 8, max = 8, rank = 0, flags = 0, friendly = "AH", zone = 14 }; mobs[9107][3] = 18; NI.info[9107].min, NI.info[9107].max = 18, 18; skinning = 100
    sk = skin("skins"); check(sk and sk.names:find("Boar"), "farm: all leathers to begin with: " .. tostring(sk and sk.names))
    Fa.Pick("Light Leather", false); sk = skin("skins"); check(sk and sk.names == "Gray Forest Wolf", "farm: an unticked leather is left out: " .. tostring(sk and sk.names))
    sk = skin("light leather"); check(sk and sk.names == "Mottled Boar", "farm: asked for by name it still counts")
    Fa.PickAll("skin", false); check(not skin("skins") and Fa.why:find("Nothing is ticked", 1, true), "farm: no leather ticked"); Fa.PickAll("skin", true)
    NI.info[9102] = nil; mobs[9107][3] = 16; NI.info[9107].min, NI.info[9107].max = 16, 16; skinning = 60
    S.level = 12; check(not skin("light leather") and Fa.why:find("above your level", 1, true), "farm: says when the beasts are too high: " .. tostring(Fa.why))
    S.level = lv; Ga.Skinning = wasSkin; for id = 9106, 9108 do NI.info[id] = nil end
    NI.info[9102] = { min = 8, max = 8, rank = 0, flags = 0, friendly = "AH", zone = 14 }

    -- The loops
    local function find(text) Fa.Find(Fa.Parse(text)); idle(); return Fa.results[1] end
    local l = find("herbs")
    local seen, distinct = {}, 0
    for _, list in ipairs({ ring, crowd }) do for _, c in ipairs(list) do
        local p = ns.Geo.FromArea(14, c[1], c[2]); local k = math.floor(p.x / 5) .. ":" .. math.floor(p.y / 5)
        if not seen[k] then seen[k] = true; distinct = distinct + 1 end
    end end
    check(l and l.spots == distinct and distinct > 12 and distinct < 32, "farm: nodes on the same spot count once (" .. tostring(l and l.spots) .. " of " .. distinct .. ")")
    check(l and l.area == 14 and l.names:find("Peacebloom", 1, true) and not l.names:find("Dreamfoil", 1, true), "farm: only herbs your skill can pick")
    local function length(stops) local d = 0; for i = 1, #stops do d = d + ns.Geo.Distance(stops[i].p, stops[i % #stops + 1].p) end return d end
    local pb = find("peacebloom"); local around = 0
    for i = 1, #ring do local a, b = ring[i], ring[i % #ring + 1]; around = around + ns.Geo.Distance(ns.Geo.FromArea(14, a[1], a[2]), ns.Geo.FromArea(14, b[1], b[2])) end
    check(pb and pb.spots == 12 and length(pb.stops) <= around * 1.01, "farm: a ring of spots is walked as a ring")
    check(not find("ore") and Fa.why:find("Mining", 1, true) and not find("dreamfoil") and Fa.why:find("270", 1, true), "farm: says what skill is missing")
    -- Only the herbs and ore you ticked
    Fa.Pick("Mageroyal", false); l = find("herbs"); check(l and l.names == "Peacebloom" and l.spots == 12, "farm: an unticked herb is left out: " .. tostring(l and l.names))
    check(select(1, Fa.PickCount("herb")) == #ns.Gather.HERBS - 1 and Fa.PickCount("ore") == #ns.Gather.ORES, "farm: counted per profession")
    Fa.Pick("Peacebloom", false); l = find("peacebloom"); check(l and l.names == "Peacebloom", "farm: typed by name, the list does not matter")
    mine = 100; local realIds = Ga.Ids; Ga.Ids = function(n) return n == "Tin Vein" and { 9003 } or realIds(n) end -- looked up before these tests: none
    l = find("both"); check(l and l.names == "Tin Vein", "farm: both follows both lists: " .. tostring(l and l.names))
    Fa.Pick("Peacebloom", true); Fa.PickAll("ore", false); check(not find("ore") and Fa.why:find("Nothing is ticked", 1, true) and find("both").names == "Peacebloom", "farm: no ore ticked"); Fa.PickAll("ore", true); mine = nil; Ga.Ids = realIds
    Fa.PickAll("herb", false); Fa.Pick("Dreamfoil", true); check(not find("herbs") and Fa.why:find("Dreamfoil needs 270", 1, true), "farm: only what is above your skill ticked: " .. tostring(Fa.why))
    -- The loop you walk keeps what was ticked when you started, also after a reload
    Fa.Pick("Peacebloom", true); l = find("herbs"); Fa.Start(Fa.target, l); idle(); P.Replan(true)
    check(Fa.Farming(Fa.target, 14), "farm: this one is running")
    Fa.PickAll("herb", true); find("herbs"); check(not Fa.Farming(Fa.target, 14), "farm: other ticks, another loop to start")
    Fa.loop, Fa.left = nil, nil; P.Replan(true); check(P.plan.farm and Fa.loop.names == "Peacebloom", "farm: a reload keeps the picks of the loop: " .. tostring(Fa.loop and Fa.loop.names))
    ns.char.farm, Fa.loop, Fa.left = nil, nil, nil; idle()
    -- The menus
    do
        local Fp, items, oldMenu = ns.FarmPanel, {}, MenuUtil
        local root = { CreateTitle = function(_, x) items.title = x end, CreateDivider = function() end, SetScrollMode = function() end,
            CreateButton = function(_, x, f) items[x] = f end, CreateCheckbox = function(_, x, get, set) items[#items + 1] = { x, get, set } end }
        MenuUtil = { CreateContextMenu = function(_, gen) gen(nil, root) end }
        Fp.PickMenu(nil, Fp.LISTS[1])
        check(#items == #ns.Gather.HERBS and items.title:find("Herbalism 80", 1, true) and items[1][2]() and items[#items][1]:find("needs 300", 1, true), "farm: a tick for every herb")
        items.None(); idle(); check(Fa.PickCount("herb") == 0 and Fp.PickText(Fp.LISTS[1]) == "Herbs: none...", "farm: none")
        items[1][3](); idle(); check(items[1][2]() and Fa.target.kind == "herb" and Fa.results[1] and Fa.results[1].names == "Peacebloom" and Fp.PickText(Fp.LISTS[1]):find("1 of", 1, true), "farm: a tick looks for zones again")
        find("both"); items[1][3](); idle(); check(Fa.target.kind == "both", "farm: and stays with both")
        items.All(); idle(); check(Fp.PickText(Fp.LISTS[1]) == "Herbs: all..." and not next(ns.char.farmOff), "farm: all")
        for k = #items, 1, -1 do items[k] = nil end
        Fp.PickMenu(nil, Fp.LISTS[4]); check(#items == #ns.Fishing.FISH and items.title:find("Fishing not learned", 1, true), "farm: the fish")
        for k = #items, 1, -1 do items[k] = nil end
        Fp.PickMenu(nil, Fp.LISTS[3]); check(#items == 5 and items[1][1]:find("Light Leather", 1, true), "farm: the leathers")
        MenuUtil = oldMenu
    end
    -- Fishing
    do
        local Fi, rank, oldSkill, oldIds, oldPools, oldPlaces = ns.Fishing, nil, ns.Fishing.Skill, Ga.Ids, ns.Fishing.Pools, ns.Fishing.Places
        Fi.Skill = function() return rank end
        local quiet, busy = ns.Geo.FromUiMap(1411, 50, 50), ns.Geo.FromUiMap(1411, 60, 60)
        Fi.Places = function(map, water) return map == 1411 and water == "coast" and { { p = quiet, name = "Echo Isles", mobs = 0 }, { p = busy, name = "near Zansoa", mobs = 3 } } or {} end
        check(Fa.Parse("fishing").kind == "fish" and Fa.Parse("deviate fish 20").id == 6522 and Fa.Parse("deviate fish 20").want == 20 and Fa.Parse("item:6303").kind == "fish" and Fa.Parse("salmon").kind == "fish", "fish: what you type")
        check(not find("fish") and Fa.why:find("not learned Fishing", 1, true), "fish: needs Fishing")
        rank = 1; l = find("fish")
        check(l and l.area == 14 and l.stay and l.names == "Slitherskin Mackerel" and l.safe == 25 and #l.stops == 2, "fish: a place at the water: " .. tostring(l and l.names or Fa.why))
        local oldNeed = Fi.Need; Fi.Need = function() return 55 end
        check(not find("mackerel") and Fa.why:find("Fishing 55", 1, true), "fish: says what skill is missing: " .. tostring(Fa.why)); Fi.Need = oldNeed
        Fa.Pick("Raw Slitherskin Mackerel", false); check(not find("fish"), "fish: an unticked fish is left out")
        Fa.PickAll("fish", false); check(not find("fish") and Fa.why:find("Nothing is ticked", 1, true), "fish: none ticked"); Fa.PickAll("fish", true)
        count = 2; l = find("mackerel 5"); Fa.Start(Fa.target, l); idle(); P.Replan(true)
        check(P.plan.farm and P.plan.steps[1].action == "Fish at Echo Isles for Slitherskin Mackerel" and P.plan.steps[1].point.x == quiet.x, "fish: the card: " .. tostring(P.plan.steps[1] and P.plan.steps[1].action))
        ns.Geo.PlayerPoint = function() return quiet end; local many = #P.plan.steps
        Fa.Tick(100); Fa.Tick(9000); check(#P.plan.steps == many and pcall(ns.UI.Refresh) and Fa.CardLine() == "Skip for another place, 0/5 caught", "fish: you stay until you stop: " .. tostring(Fa.CardLine()))
        Fa.Skip(); idle(); check(P.plan.steps[1].action:find("near Zansoa", 1, true), "fish: skip shows another place")
        Fa.loop, Fa.left = nil, nil; P.Replan(true); check(P.plan.farm and Fa.loop.stay, "fish: goes on after a reload")
        count = 7; Fa.Tick(9001); check(not Fa.Active(), "fish: ends when you have enough"); idle(); ns.Geo.PlayerPoint = keep.me
        -- Pools: noted by GatherMate2, a round when every fish wanted has them
        GatherMate2FishDB = { [1440] = {} }
        for i = 1, #ring do GatherMate2FishDB[1440][math.floor(ring[i][1] * 100 + 0.5) * 1000000 + math.floor(ring[i][2] * 100 + 0.5) * 100] = 108 end
        check(#Fi.Pools(1440, { Fi.Find("raw sagefish") }) >= 12 and #Fi.Pools(1440, { Fi.Find("firefin") }) == #Fi.Pools(1440, { Fi.Find("firefin snapper") }), "fish: GatherMate2's pools count")
        local pool = Fi.Plan(1440, function(f) return f.id == 21071 end, function(list) return #list >= 12 and { stops = {} } or nil end)
        check(pool and not pool.stay, "fish: a round of pools")
        Fi.Places = function(_, water) return { { p = quiet, name = water, mobs = 0 } } end
        pool = Fi.Plan(1440, function() return true end, function() return { stops = {} } end)
        check(pool and pool.stay and not pool.names:find("Sagefish", 1, true), "fish: open water when you want what bites there")
        GatherMate2FishDB = nil
        Fi.Skill, Ga.Ids, Fi.Pools, Fi.Places = oldSkill, oldIds, oldPools, oldPlaces
    end
    ns.Explore.Levels = function() return 40, 50 end; check(not find("herbs") and Fa.why, "farm: no zone far above you"); ns.Explore.Levels = function() return 1, 10 end
    l = find("linen"); check(l and l.names == "Defias Bandit", "farm: cloth from humanoids at your level")
    local boar = find("chunk of boar meat"); check(boar and boar.names == "Mottled Boar", "farm: neutral mobs count, your own side's guards do not")
    ns.SetMode("hardcore"); local real = S.level; S.level = 8; check(not find("linen"), "farm: hardcore stays a level above the mobs"); S.level = real; ns.SetMode("normal"); idle()

    -- The route
    ns.char.focus = { area = 14, name = "x" }
    count = 5; pb = find("peacebloom"); Fa.Start(Fa.target, pb); idle(); P.Replan(true)
    check(P.plan.farm and #P.plan.steps == #pb.stops and P.plan.steps[1].kind == "farm" and not ns.char.focus, "farm: the loop is the route")
    check(pcall(ns.UI.Refresh) and ns.UI.HeaderText():find("Farming Peacebloom", 1, true) and Fa.CardLine():find("Lap 1", 1, true), "farm: header and card")
    check(not ns.Main.Active() and not ns.Completionist.Active() and ns.Pace.Mode() ~= "leveling", "farm: other modes step aside")
    local at = P.plan.steps[1].point; ns.Geo.PlayerPoint = function() return at end
    local n = #P.plan.steps; Fa.Tick(100); check(#P.plan.steps == n - 1, "farm: a node stop is done when you get there")
    P.Replan(true); check(#P.plan.steps == n - 1, "farm: a new plan keeps your place in the lap")
    ns.UI.Skip(Fa.STOP); check(#P.plan.steps == n - 2, "farm: skip goes to the next stop")
    for _ = 1, 40 do if (Fa.lap or 1) > 1 then break end; if P.plan.steps[1] then Fa.Skip() end; idle(); if not P.plan.steps[1] then P.Replan(true) end end
    check(Fa.lap == 2 and #P.plan.steps == n and Fa.Active(), "farm: then the next lap")
    Fa.loop = nil; P.Replan(true); check(P.plan.farm and #P.plan.steps > 0, "farm: goes on after a reload")
    -- Mobs: stay a while; an amount ends it
    ns.Geo.PlayerPoint = keep.me; count = 5; local t = Fa.Parse("linen 10"); Fa.Find(t); idle(); Fa.Start(t, Fa.results[1]); idle(); P.Replan(true)
    at = P.plan.steps[1].point; ns.Geo.PlayerPoint = function() return at end; n = #P.plan.steps
    Fa.Tick(100); Fa.Tick(110); check(#P.plan.steps == n, "farm: mobs take a while"); Fa.Tick(300); check(#P.plan.steps == n - 1, "farm: then on to the next group")
    count = 14; Fa.Tick(301); check(Fa.Active() and Fa.Got() == 9, "farm: counts from what you had"); count = 15; Fa.Tick(302); check(not Fa.Active(), "farm: ends when you have enough")
    idle(); P.Replan(true); check(not P.plan.farm, "farm: your route is back")
    -- The window
    check(pcall(ns.HandleCommand, "farm herbs") and pcall(ns.HandleCommand, "farm zzz") and pcall(ns.HandleCommand, "farm stop") and pcall(ns.HandleCommand, "farm"), "farm: the window and the commands")
    idle()

    LQ.Item, LQ.Object, LQ.Npc, Ga.Skills, NI.info, NI.byZone, NI.ready = keep.item, keep.object, keep.npc, keep.skills, keep.info, keep.zones, keep.ready
    ns.Print, C_Item, ns.Explore.Levels, ns.Geo.PlayerPoint, ns.Data.NpcName = keep.print, keep.C_Item, keep.levels, keep.me, keep.name
    ns.char.farm, ns.char.focus, ns.char.farmOff, Fa.loop, Fa.left, Fa.results = nil, nil, nil, nil, nil, {}; P.plan = keep.plan
end)()

-- Lead-in quests come before the quest they lead to -------------------------------------
;(function()
    local P, keep = ns.Planner, { plan = ns.Planner.plan, active = ns.State.active, count = ns.State.activeCount }
    ns.State.active, ns.State.activeCount = {}, 0
    for _, c in ipairs({ { 13, 8 }, { 8, 13 }, { 13, 11 }, { 7, 13 } }) do
        for _, field in ipairs({ "next", "breadcrumbFor" }) do
            ns.Data.Invalidate(); ns.Data.Get(c[1])[field] = c[2]
            P.forget = true; P.Replan(true)
            local at = {}
            for i, st in ipairs(P.plan.steps) do if st.quest == c[1] or st.quest == c[2] then at[st.quest .. st.kind] = i end end
            local first, second = at[c[1] .. (field == "next" and "pickup" or "turnin")], at[c[2] .. "pickup"]
            check(second and (not first or first < second), "lead-in: " .. c[1] .. " before " .. c[2] .. " (" .. field .. "): " .. tostring(first) .. "/" .. tostring(second))
        end
    end
    ns.Data.Invalidate()
    P.plan, ns.State.active, ns.State.activeCount = keep.plan, keep.active, keep.count
end)()

print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)

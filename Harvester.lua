-- Harvester: records what actually happens in game so the planner can correct
-- QuestieDB data, fill in Forever quests it lacks, and learn your real pace.
--
-- Stored account-wide in WaystrideHarvest:
--   quests[questId] = {
--     title, level, minLevel,
--     giver = { npc, kind, map, mx, my, area, n },   -- averaged location
--     ender = { ... },
--     xp = { [playerLevel] = xp },
--     obj = { [objectiveIndex] = { {map, mx, my, area}, ... } },  -- capped
--     races = { [raceId] = true }, classes = { [classId] = true }, factions = { [faction] = true },
--     secs = { duration samples },
--   }
--   pace = { secPerProgress = n, samples = n }
-- Flight masters known to this character go in WaystrideCharDB.taxi.

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local H = {}
ns.Harvester = H

local MAX_OBJ_POINTS = 40
local MAX_DURATIONS = 10

local pendingGiver, pendingEnder
local lastObjectives = {}    -- [questId] = { [i] = have }
local lastProgressAt = {}    -- [questId] = time of last objective increment

local function db()
    local h = ns.harvest
    h.quests = h.quests or {}
    h.pace = h.pace or { secPerProgress = ns.profile.secondsPerKill, samples = 0 }
    h.meta = h.meta or { version = 1 }
    return h
end

local function charPace()
    ns.char.pace = ns.char.pace or { samples = 0 }
    return ns.char.pace
end

local function questRec(questId)
    local q = db().quests[questId]
    if not q then
        q = {}
        db().quests[questId] = q
    end
    return q
end

local function playerSpot()
    local uiMap = C_Map.GetBestMapForUnit("player")
    if not uiMap then return nil end
    local pos = C_Map.GetPlayerMapPosition(uiMap, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if not U.Usable(x) then return nil end
    return { map = uiMap, mx = U.Round(x * 100, 0.01), my = U.Round(y * 100, 0.01), area = ns.Geo.AreaForUiMap(uiMap) }
end

local function questNpc()
    local guid = UnitGUID("questnpc") or UnitGUID("npc")
    return U.NpcIdFromGUID(guid)
end

-- Name of whoever or whatever offered the quest, so harvested quests can show it.
local function questNpcName()
    local name = UnitName("questnpc") or UnitName("npc")
    if U.Usable(name) and type(name) == "string" and name ~= "" then return name end
    return nil
end

-- Running average of a location so repeated visits refine it.
local function blendSpot(old, new)
    if not old or old.map ~= new.map then
        new.n = 1
        return new
    end
    local n = (old.n or 1)
    old.mx = U.Round((old.mx * n + new.mx) / (n + 1), 0.01)
    old.my = U.Round((old.my * n + new.my) / (n + 1), 0.01)
    old.n = math.min(n + 1, 20)
    if new.npc then old.npc, old.kind = new.npc, new.kind end
    if new.name then old.name = new.name end
    return old
end

local function pushCapped(list, value, cap)
    list[#list + 1] = value
    if #list > cap then table.remove(list, 1) end
end

ns.On("QUEST_DETAIL", function()
    local questId = GetQuestID and GetQuestID()
    if not questId or questId == 0 then return end
    local spot = playerSpot()
    if not spot then return end
    spot.npc, spot.kind = questNpc()
    spot.name = questNpcName()
    pendingGiver = { questId = questId, spot = spot }
end)

ns.On("QUEST_ACCEPTED", function(questId)
    local q = questRec(questId)
    q.title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questId) or q.title
    local S = ns.State
    if S.active[questId] and S.active[questId].level then q.level = S.active[questId].level end
    q.minLevel = math.min(q.minLevel or S.level, S.level)
    q.races = q.races or {}; q.races[S.raceId] = true
    q.classes = q.classes or {}; q.classes[S.classId] = true
    q.factions = q.factions or {}; q.factions[S.faction] = true
    if pendingGiver and pendingGiver.questId == questId then
        q.giver = blendSpot(q.giver, pendingGiver.spot)
    end
    pendingGiver = nil
    ns.char.acceptedAt = ns.char.acceptedAt or {}
    ns.char.acceptedAt[questId] = time()
    lastProgressAt[questId] = U.Now()
end)

ns.On("QUEST_COMPLETE", function()
    local questId = GetQuestID and GetQuestID()
    if not questId or questId == 0 then return end
    local spot = playerSpot()
    if not spot then return end
    spot.npc, spot.kind = questNpc()
    spot.name = questNpcName()
    pendingEnder = { questId = questId, spot = spot }
end)

ns.On("QUEST_TURNED_IN", function(questId, xpReward)
    local q = questRec(questId)
    local S = ns.State
    if U.Usable(xpReward) and xpReward and xpReward > 0 then
        q.xp = q.xp or {}
        q.xp[S.level] = xpReward
    end
    if pendingEnder and pendingEnder.questId == questId then
        q.ender = blendSpot(q.ender, pendingEnder.spot)
    end
    pendingEnder = nil
    local started = ns.char.acceptedAt and ns.char.acceptedAt[questId]
    if started then
        local secs = time() - started
        -- Ignore quests held across sessions or for hours; they say nothing about pace.
        if secs > 15 and secs < 3600 then
            q.secs = q.secs or {}
            pushCapped(q.secs, secs, MAX_DURATIONS)
        end
        ns.char.acceptedAt[questId] = nil
    end
    lastObjectives[questId] = nil
    lastProgressAt[questId] = nil
end)

-- Objective progress: where it happened, and how long it took.
ns.On("WS_PROGRESS", function()
    local S = ns.State
    local now = U.Now()
    for questId, info in pairs(S.active) do
        local prev = lastObjectives[questId]
        local snapshot = {}
        for i, o in ipairs(info.objectives) do
            snapshot[i] = o.have
            if prev and prev[i] and o.have > prev[i] then
                local spot = playerSpot()
                if spot then
                    local q = questRec(questId)
                    q.obj = q.obj or {}
                    q.obj[i] = q.obj[i] or {}
                    pushCapped(q.obj[i], { spot.map, spot.mx, spot.my, spot.area }, MAX_OBJ_POINTS)
                end
                local since = lastProgressAt[questId]
                local gained = o.have - prev[i]
                if since and gained > 0 then
                    local per = (now - since) / gained
                    -- Only learn from plausible samples, not AFK gaps.
                    if per > 2 and per < 180 then
                        -- Account-wide and per-character pace (your hunter is not your druid).
                        for _, pace in ipairs({ db().pace, charPace() }) do
                            pace.samples = math.min((pace.samples or 0) + 1, 200)
                            local w = 1 / pace.samples
                            pace.secPerProgress = (pace.secPerProgress or per) * (1 - w) + per * w
                        end
                        -- This objective's own pace: real drop rates and spawn times included.
                        local q = questRec(questId)
                        q.objSecs = q.objSecs or {}
                        local os = q.objSecs[i] or { 0, 0 }
                        local n = math.min(os[2] + 1, 50)
                        os[1] = os[1] + (per - os[1]) / n
                        os[2] = n
                        q.objSecs[i] = os
                    end
                end
                lastProgressAt[questId] = now
            end
        end
        lastObjectives[questId] = snapshot
    end
end)

-- Flight masters this character knows.
ns.On("TAXIMAP_OPENED", function()
    if not C_TaxiMap or not C_TaxiMap.GetAllTaxiNodes then return end
    local mapId = GetTaxiMapID and GetTaxiMapID()
    if not mapId then return end
    local nodes = C_TaxiMap.GetAllTaxiNodes(mapId)
    if not nodes then return end
    ns.char.taxi = ns.char.taxi or {}
    local unreachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable
    for _, node in ipairs(nodes) do
        if node.nodeID and node.position and node.state ~= unreachable then
            local px, py = node.position:GetXY()
            local point = ns.Geo.FromUiMap(mapId, px * 100, py * 100)
            if point then
                -- The zone the flight master stands in, for the travel graph.
                local zone = C_Map.GetMapInfoAtPosition and C_Map.GetMapInfoAtPosition(mapId, px, py)
                point.zoneMap = zone and zone.mapID or nil
                point.name = node.name
                point.nodeID = node.nodeID
                ns.char.taxi[node.nodeID] = point
            end
        end
    end
end)

-- Hearthstone: where it is bound. Learned when you bind it, and again when you
-- arrive after using it, so characters bound before installing still get it.
local HEARTH_SPELL = 8690
local hearthing = false

local function recordHearth()
    local spot = playerSpot()
    if not spot then return end
    spot.name = GetBindLocation and GetBindLocation() or nil
    ns.char.hearth = spot
    if ns.Graph then ns.Graph.Invalidate() end
end

H.RecordHearth = recordHearth

ns.On("HEARTHSTONE_BOUND", function() recordHearth() end)
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellId)
    if unit == "player" and spellId == HEARTH_SPELL then hearthing = true end
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    if hearthing then
        hearthing = false
        C_Timer.After(2, recordHearth)
    end
end)
ns.On("ZONE_CHANGED_NEW_AREA", function()
    if hearthing then
        hearthing = false
        C_Timer.After(2, recordHearth)
    end
end)

function H.Pace()
    local cp = ns.char and ns.char.pace
    if cp and (cp.samples or 0) >= 10 and cp.secPerProgress then return cp.secPerProgress end
    return db().pace.secPerProgress
end

-- Measured seconds per unit for one objective of one quest, once there are enough samples.
function H.ObjectiveSeconds(questId, index)
    local q = db().quests[questId]
    local os = q and q.objSecs and q.objSecs[index]
    if os and os[2] >= 3 then return os[1] end
    return nil
end

-- Near-deaths and deaths: where, on which quest. Feeds the danger score for every
-- character on the account, and the incident log.
local NEAR_DEATH = 0.30
local lastNear = 0

local function currentQuest()
    local plan = ns.Planner and ns.Planner.plan
    local step = plan and plan.steps[1]
    if step and step.quest and step.quest > 0 and ns.State.active[step.quest] then return step.quest end
    return nil
end

local function recordIncident(kind)
    local spot = playerSpot()
    local quest = currentQuest()
    local entry = { t = time(), kind = kind, quest = quest, level = ns.State.level, mode = ns.GetMode(),
                    map = spot and spot.map, mx = spot and spot.mx, my = spot and spot.my }
    ns.char.incidents = ns.char.incidents or {}
    table.insert(ns.char.incidents, 1, entry)
    while #ns.char.incidents > 50 do table.remove(ns.char.incidents) end
    local h = db()
    if quest then
        h.danger = h.danger or {}
        local d = h.danger[quest] or {}
        if kind == "death" then d.deaths = (d.deaths or 0) + 1 else d.near = (d.near or 0) + 1 end
        h.danger[quest] = d
    end
    if spot then
        h.dangerSpots = h.dangerSpots or {}
        pushCapped(h.dangerSpots, { map = spot.map, mx = spot.mx, my = spot.my, level = ns.State.level,
                                    death = kind == "death" or nil }, 200)
    end
    if ns.Danger then ns.Danger.Invalidate() end
    ns.Fire("WS_INCIDENT", kind)
end

ns.On("UNIT_HEALTH", function(unit)
    if unit ~= "player" then return end
    local hp, max = UnitHealth("player"), UnitHealthMax("player")
    if not U.Usable(hp) or not U.Usable(max) or not max or max <= 0 then return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
    if hp / max < NEAR_DEATH and (time() - lastNear) > 90 then
        lastNear = time()
        recordIncident("near")
    end
end)

ns.On("PLAYER_DEAD", function() recordIncident("death") end)

function H.Get(questId)
    return db().quests[questId]
end

function H.All()
    return db().quests
end

-- Average observed duration for a quest, or nil.
function H.AvgSeconds(questId)
    local q = db().quests[questId]
    if not q or not q.secs or #q.secs == 0 then return nil end
    local sum = 0
    for i = 1, #q.secs do sum = sum + q.secs[i] end
    return sum / #q.secs
end

-- Export a compact summary so it can be shared or turned into QuestieDB corrections later.
function H.Stats()
    local n, withGiver, withXp = 0, 0, 0
    for _, q in pairs(db().quests) do
        n = n + 1
        if q.giver then withGiver = withGiver + 1 end
        if q.xp then withXp = withXp + 1 end
    end
    return n, withGiver, withXp
end

ns.loaded.Harvester = true

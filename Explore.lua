-- Zone exploration: for Legacy completions. Routes every area of a zone you have
-- not uncovered on the map yet, nearest first, until the zone is fully explored.
--
-- The areas come from Legacy Forever's data (Data/Explore.lua). Whether an area is
-- explored is read from the game itself: each area uncovers one overlay on the zone
-- map, and C_MapExplorationInfo lists the overlays you have uncovered.
local _, ns = ...
if ns.disabled then return end

local Ex = {}
ns.Explore = Ex

-- The zone (uiMap) being explored, or nil.
function Ex.Zone()
    return ns.char and ns.char.explore and ns.char.explore.map or nil
end

function Ex.Name(map)
    map = map or Ex.Zone()
    if not map then return "?" end
    local z = ns.TravelData.zones and ns.TravelData.zones[map]
    if z and z[1] then return z[1] end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or ("map " .. map)
end

-- Level range of a zone from the travel data: min, max (nil when unknown).
-- Zones the travel data has no levels for, from the levels of their quests.
local LEVELS = { [2548] = { 36, 47 } } -- The Riverglades
function Ex.Levels(map)
    if LEVELS[map] then return LEVELS[map][1], LEVELS[map][2] end
    local z = ns.TravelData.zones and ns.TravelData.zones[map]
    if z then return z[5], z[6] end
end

local function key(t)
    return string.format("%d:%d:%d:%d", t.offsetX or 0, t.offsetY or 0, t.textureWidth or 0, t.textureHeight or 0)
end

-- Overlay keys you have uncovered in a zone. A zone you have never entered gives
-- nothing, which means nothing explored.
function Ex.Explored(map)
    local set = {}
    local api = rawget(_G, "C_MapExplorationInfo")
    if not api or not api.GetExploredMapTextures then return set end
    local ok, list = pcall(api.GetExploredMapTextures, map)
    if ok and type(list) == "table" then
        for _, t in ipairs(list) do set[key(t)] = true end
    end
    return set
end

local function areaKey(map, k) return map .. "/" .. k end

-- Areas the game credited to this character that the map does not show as uncovered.
local function found() return ns.char and ns.char.exploreFound or {} end

-- Has the game ticked off this area's line in the zone's exploration achievement?
-- nil when it cannot say. An alt can have ticked it, so alone it is no proof that
-- this character was there.
function Ex.Credited(achievement, criteria)
    if not achievement or not criteria or not GetAchievementNumCriteria or not GetAchievementCriteriaInfo then return nil end
    local ok, n = pcall(GetAchievementNumCriteria, achievement)
    for i = 1, ok and n or 0 do
        local okI, _, _, done, _, _, _, _, _, _, id = pcall(GetAchievementCriteriaInfo, achievement, i)
        if okI and id == criteria then return done == true end
    end
    return nil
end

-- The area behind a Legacy Forever target key ("achievement:criteria"): map, row.
local byCriteria, byCriteriaOf
function Ex.ByTarget(target)
    if byCriteriaOf ~= ns.ExploreData then
        byCriteria, byCriteriaOf = {}, ns.ExploreData
        for map, list in pairs(ns.ExploreData and ns.ExploreData.zones or {}) do
            for _, a in ipairs(list) do
                if a[6] then byCriteria[a[4] .. ":" .. a[6]] = { map, a } end
            end
        end
    end
    local hit = byCriteria[target or ""]
    if hit then return hit[1], hit[2] end
end

-- Areas of a zone still to explore: list of { key, x, y, name, achievement, criteria,
-- spares }, plus the zone's total.
function Ex.Missing(map)
    local data = ns.ExploreData and ns.ExploreData.zones[map]
    if not data then return {}, 0 end
    local seen = Ex.Explored(map)
    local out = {}
    for _, a in ipairs(data) do
        if not seen[a[1]] and not found()[areaKey(map, a[1])] then
            out[#out + 1] = { key = a[1], x = a[2], y = a[3], achievement = a[4], name = a[5] ~= "" and a[5] or nil,
                              criteria = a[6], spares = a[7] }
        end
    end
    return out, #data
end

function Ex.IsExplored(map, k)
    return Ex.Explored(map)[k] == true or found()[areaKey(map, k)] == true
end

-- Finding an area ----------------------------------------------------------------
-- The step ends when the game says the area is uncovered, not when you reach the
-- arrow. Where a spot uncovers nothing, the arrow moves on to another one in the area.

local NEAR, NEAR_SECONDS = 40, 10    -- close, but the spot itself may be out of reach
local AT, AT_SECONDS = 12, 3
local tried = {}                     -- areas where every spot failed, until you reload
local spots = {}                     -- area -> how many of its other spots were tried

function Ex.LeftOut(map, k)
    local c = ns.char.completionist
    return tried[areaKey(map, k)] == true or (c and c.skippedAreas and c.skippedAreas[areaKey(map, k)]) == true
end

function Ex.Retry() wipe(tried); wipe(spots) end

-- The nth of an area's other spots, or nil.
function Ex.Spot(step, i)
    local x, y = step.spares and step.spares[2 * i - 1], step.spares and step.spares[2 * i]
    if not x or not y then return nil end
    local p = ns.Geo.FromUiMap(step.map, x * 100, y * 100)
    if p then p.area = ns.Geo.AreaForUiMap(step.map) end
    return p
end

-- What a stop needs to know its area and the other spots in it.
function Ex.Prepare(stop, map, a)
    stop.map, stop.key, stop.areaName = map, a.key, a.name
    stop.achievement, stop.criteria, stop.spares = a.achievement, a.criteria, a.spares
    stop.wasCredited = Ex.Credited(a.achievement, a.criteria)
    -- A rebuilt route goes on with the spot the last one had come to.
    if spots[areaKey(map, a.key)] then stop.point = Ex.Spot(stop, spots[areaKey(map, a.key)]) or stop.point end
    return stop
end

-- Is a stop's area uncovered?
function Ex.Done(step)
    if Ex.IsExplored(step.map, step.key) then return true end
    if step.wasCredited == false and Ex.Credited(step.achievement, step.criteria) then
        ns.char.exploreFound = ns.char.exploreFound or {}
        ns.char.exploreFound[areaKey(step.map, step.key)] = true
        return true
    end
    return false
end

local waited = { step = nil, spot = nil, near = 0, at = 0 }
function Ex.Tick(dt)
    local plan = ns.Planner and ns.Planner.plan
    local step = plan and plan.steps[1]
    if not step or not step.key or not step.map or (step.kind ~= "explore" and step.kind ~= "legacy") then return end
    if Ex.Done(step) then ns.Planner.Advance() return end
    if waited.step ~= step or waited.spot ~= step.point then
        waited.step, waited.spot, waited.near, waited.at = step, step.point, 0, 0
    end
    if InCombatLockdown() or (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
    local d = ns.Geo.Distance(ns.Geo.PlayerPoint(), step.point)
    waited.near = d <= NEAR and waited.near + dt or 0
    waited.at = d <= AT and waited.at + dt or 0
    if waited.near < NEAR_SECONDS and waited.at < AT_SECONDS then return end
    local name = step.areaName or "this map area"
    local k = areaKey(step.map, step.key)
    spots[k] = (spots[k] or 0) + 1
    local p = Ex.Spot(step, spots[k])
    if p then
        step.point = p
        ns.Print("Nothing uncovered here. Trying another spot for " .. name .. ".")
        ns.Fire("WS_PLAN_UPDATED", plan)
    else
        tried[k] = true
        ns.Print("Could not uncover " .. name .. ", so it is left out for now. /ws unskip all brings it back.")
        ns.Fire("WS_REPLAN", "explored")
    end
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() Ex.Tick(1) end) end

-- Zones with exploration data: { map, name, missing, total, min, max }, by name.
function Ex.Zones()
    local out = {}
    for map in pairs(ns.ExploreData and ns.ExploreData.zones or {}) do
        local missing, total = Ex.Missing(map)
        local lo, hi = Ex.Levels(map)
        out[#out + 1] = { map = map, name = Ex.Name(map), missing = #missing, total = total, min = lo, max = hi }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- The zone you are standing in, as a uiMap with exploration data.
function Ex.Here()
    local uiMap = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local guard = 0
    while uiMap and guard < 6 do
        if ns.ExploreData and ns.ExploreData.zones[uiMap] then return uiMap end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(uiMap)
        uiMap = info and info.parentMapID
        guard = guard + 1
    end
    return nil
end

-- A zone by name.
function Ex.FindZone(text)
    text = (text or ""):lower()
    local best
    for _, z in ipairs(Ex.Zones()) do
        if z.name:lower():find(text, 1, true) and (not best or #z.name < #best.name) then best = z end
    end
    return best and best.map, best and best.name
end

-- A warning when the zone is above your level, or nil.
function Ex.DangerText(map, level)
    level = level or ns.State.level
    local lo, hi = Ex.Levels(map)
    if not lo or not hi then return nil end
    if level + 3 < lo then
        return string.format("%s is a level %d-%d zone; mobs there will be well above you.", Ex.Name(map), lo, hi)
    elseif level < hi - 2 then
        return string.format("%s is a level %d-%d zone; parts of it may be above you.", Ex.Name(map), lo, hi)
    end
    return nil
end

function Ex.Start(map)
    map = map or Ex.Here()
    if not map then ns.Print("No exploration data for this zone.") return end
    local missing, total = Ex.Missing(map)
    if total == 0 then ns.Print("No exploration data for " .. Ex.Name(map) .. ".") return end
    if #missing == 0 then ns.Print(Ex.Name(map) .. " is already fully explored.") return end
    ns.char.explore = { map = map }
    ns.char.cleanup = nil     -- exploring replaces a cleanup or a focus
    ns.char.focus = nil
    ns.char.farm, ns.char.taming = nil, nil
    local warn = Ex.DangerText(map)
    ns.Print(string.format("Exploring %s: %d of %d areas left. /ws explore off to go back to leveling.",
        Ex.Name(map), #missing, total))
    if warn then ns.Print(warn) end
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

function Ex.Stop(quiet)
    if not ns.char.explore then return end
    if not quiet then ns.Print("Exploration off.") end
    ns.char.explore = nil
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

-- Does the route have map areas in it? Completionist mode mixes them with quests.
function Ex.Following()
    return Ex.Zone() ~= nil or (ns.Completionist ~= nil and ns.Completionist.Active())
end

-- A new area uncovered: step the route on. Legacy detours have map areas too, so this
-- is not only for the exploring modes; Ex.Tick catches what comes without an event.
if CreateFrame then
    local ev = CreateFrame("Frame")
    if ev and ev.RegisterEvent and pcall(ev.RegisterEvent, ev, "MAP_EXPLORATION_UPDATED") then
        ev:SetScript("OnEvent", function()
            if ns.Planner and ns.Planner.Advance then ns.Planner.Advance() end
        end)
    end
end
ns.On("ZONE_CHANGED", function()
    if Ex.Following() and ns.Planner.Advance then ns.Planner.Advance() end
end)

ns.loaded.Explore = true

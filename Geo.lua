-- Geo: zone ID mapping, world coordinates, and travel-time estimates.
-- QuestieDB spawns are { [AreaId] = { {x, y}, ... } } with 0-100 coordinates.
-- We convert everything to continent world coordinates (yards) so distances
-- work across zone borders.

local _, ns = ...
if ns.disabled then return end

local Geo = {}
ns.Geo = Geo

local areaToUiMap, uiMapToArea, subZoneToParent
local worldCache = {}

local function decode(value)
    if type(value) == "table" then return value end
    if type(value) ~= "string" then return nil end
    local chunk = loadstring(value)
    if not chunk then return nil end
    local ok, t = pcall(chunk)
    if ok and type(t) == "table" then return t end
    return nil
end

local function merge(base, override)
    base = base or {}
    for k, v in pairs(override or {}) do base[k] = v end
    return base
end

function Geo.Init()
    local zoneData = ns.LibQuestieDB.Support.Get("ZoneDB")
    local p = type(zoneData) == "table" and zoneData.private or {}
    areaToUiMap = merge(decode(p.areaIdToUiMapId), decode(p.areaIdToUiMapIdOverride))
    uiMapToArea = merge(decode(p.uiMapIdToAreaId), decode(p.uiMapIdToAreaIdOverride))
    subZoneToParent = merge(decode(p.subZoneToParentZone), decode(p.subZoneToParentZoneOverride))
    Geo.dungeons = type(p.dungeons) == "table" and p.dungeons or {}
    Geo.instanceIdToAreaId = type(zoneData) == "table" and zoneData.instanceIdToAreaId or {}
end

function Geo.UiMapForArea(areaId)
    if not areaToUiMap then return nil end
    local ui = areaToUiMap[areaId]
    if not ui and subZoneToParent then
        local parent = subZoneToParent[areaId]
        if parent then ui = areaToUiMap[parent] end
    end
    return ui
end

function Geo.AreaForUiMap(uiMapId)
    return uiMapToArea and uiMapToArea[uiMapId]
end

-- Zone name for an area id, from its UiMap.
function Geo.AreaName(areaId)
    local ui = areaId and Geo.UiMapForArea(areaId)
    local info = ui and C_Map.GetMapInfo and C_Map.GetMapInfo(ui)
    return info and info.name or nil
end

function Geo.IsDungeonArea(areaId)
    return Geo.dungeons and Geo.dungeons[areaId] ~= nil
end

-- Returns a point table { c, x, y, map, mx, my, area } or nil.
-- mx/my stay in 0-100 for waypoint APIs; x/y are world yards.
function Geo.FromArea(areaId, mx, my)
    if not areaId or not mx or not my or mx < 0 or my < 0 then return nil end
    local key = areaId .. ":" .. mx .. ":" .. my
    local cached = worldCache[key]
    if cached ~= nil then return cached or nil end
    local uiMap = Geo.UiMapForArea(areaId)
    local point = uiMap and Geo.FromUiMap(uiMap, mx, my) or nil
    if point then point.area = areaId end
    worldCache[key] = point or false
    return point
end

-- Points from FromArea are cached and shared; copy before attaching names or IDs.
function Geo.Copy(p)
    if not p then return nil end
    local c = {}
    for k, v in pairs(p) do c[k] = v end
    return c
end

function Geo.FromUiMap(uiMapId, mx, my)
    if not uiMapId or not C_Map or not C_Map.GetWorldPosFromMapPos then return nil end
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, uiMapId, CreateVector2D(mx / 100, my / 100))
    if not ok or not continent or not world then return nil end
    local wx, wy = world:GetXY()
    return { c = continent, x = wx, y = wy, map = uiMapId, mx = mx, my = my }
end

function Geo.PlayerPoint()
    local uiMap = C_Map.GetBestMapForUnit("player")
    if not uiMap then return nil end
    local pos = C_Map.GetPlayerMapPosition(uiMap, "player")
    if not pos then return nil end
    local px, py = pos:GetXY()
    if not ns.Util.Usable(px) then return nil end
    local point = Geo.FromUiMap(uiMap, px * 100, py * 100)
    if point then point.area = Geo.AreaForUiMap(uiMap) end
    return point
end

function Geo.Distance(a, b)
    if not a or not b then return math.huge end
    if a.c ~= b.c then return math.huge end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- Spawn list -> a representative point. Picks the zone holding the most spawns,
-- then the spawn closest to that zone's centroid (a real spawn, not empty ground).
function Geo.SpawnCenter(spawns, preferArea)
    if type(spawns) ~= "table" then return nil, 0 end
    local bestArea, bestList, bestCount = nil, nil, 0
    if preferArea and type(spawns[preferArea]) == "table" and #spawns[preferArea] > 0 then
        bestArea, bestList = preferArea, spawns[preferArea]
    else
        for areaId, list in pairs(spawns) do
            local count = type(list) == "table" and #list or 0
            if count > bestCount then
                bestArea, bestList, bestCount = areaId, list, count
            end
        end
    end
    if not bestList then return nil, 0 end
    local sx, sy, n = 0, 0, 0
    for i = 1, #bestList do
        local c = bestList[i]
        if c[1] and c[1] >= 0 then sx, sy, n = sx + c[1], sy + c[2], n + 1 end
    end
    if n == 0 then return nil, 0 end
    sx, sy = sx / n, sy / n
    local pick, pickD = nil, math.huge
    for i = 1, #bestList do
        local c = bestList[i]
        if c[1] and c[1] >= 0 then
            local d = (c[1] - sx) ^ 2 + (c[2] - sy) ^ 2
            if d < pickD then pick, pickD = c, d end
        end
    end
    return Geo.FromArea(bestArea, pick[1], pick[2]), n
end

-- Travel ---------------------------------------------------------------------

function Geo.GroundSpeed(level)
    local p = ns.profile
    local speed = p.runSpeed
    if level >= p.mountLevel then speed = speed * p.mountSpeedMult end
    -- Real paths bend, and some players stop more: as measured for this character.
    return speed / (ns.Learn and ns.Learn.Factor("travel") or 1)
end

local function nearestNode(point, nodes)
    local best, bestD = nil, math.huge
    for _, node in pairs(nodes) do
        if node.c == point.c then
            local d = Geo.Distance(point, node)
            if d < bestD then best, bestD = node, d end
        end
    end
    return best, bestD
end

-- Seconds to get from a to b. Uses the travel graph (zone crossings, rides,
-- flights, Hearthstone) when it has the zones, else a straight line.
function Geo.TravelTime(a, b, level, useHearth)
    if ns.Graph then return ns.Graph.Cost(a, b, level, useHearth) end
    if not a or not b then return 600 end
    if a.c ~= b.c then return ns.profile.continentPenalty + 240 end
    return Geo.Distance(a, b) / Geo.GroundSpeed(level)
end

ns.loaded.Geo = true

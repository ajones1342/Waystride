-- Fishing: where to fish, for the farming window.
--
-- Which fish bite in which zone and the skill a zone takes are general knowledge of the
-- game. Where the water is comes from what is known to be at it: fishing trainers and
-- suppliers, named lakes and shores of the exploration data, and Stranglekelp, which only
-- grows off the coast. Pools are QuestieDB's, plus those GatherMate2 noted on your travels.

local _, ns = ...
if ns.disabled then return end

local U, Geo = ns.Util, ns.Geo
local Fi = {}
ns.Fishing = Fi

-- school: its pools, by name and by GatherMate2's number. only: from pools alone.
Fi.FISH = {
    { id = 6291, name = "Raw Brilliant Smallfish", water = "inland",
      maps = { 1412, 1420, 1426, 1429, 1438 } },
    { id = 6303, name = "Raw Slitherskin Mackerel", water = "coast",
      maps = { 1411, 1420, 1421, 1436, 1439 } },
    { id = 6289, name = "Raw Longjaw Mud Snapper", water = "inland",
      maps = { 1412, 1413, 1420, 1421, 1426, 1429, 1431, 1432, 1433, 1438 } },
    { id = 6317, name = "Raw Loch Frenzy", water = "inland",
      maps = { 1432 } },
    { id = 6308, name = "Raw Bristle Whisker Catfish", water = "inland",
      maps = { 1413, 1421, 1424, 1431, 1432, 1433, 1437, 1439, 1440, 1442 } },
    { id = 6361, name = "Raw Rainbow Fin Albacore", water = "coast",
      maps = { 1413, 1421, 1424, 1436, 1437, 1439, 1440 } },
    { id = 6358, name = "Oily Blackmouth", water = "coast", school = { ["Oily Blackmouth School"] = 107 },
      maps = { 1413, 1417, 1421, 1424, 1434, 1435, 1436, 1437, 1439, 1440, 1443, 1444, 1445, 1446, 1447 } },
    { id = 21071, name = "Raw Sagefish", water = "inland", school = { ["Sagefish School"] = 108 }, only = true,
      maps = { 1416, 1421, 1424, 1432, 1437, 1440, 1442 } },
    { id = 6522, name = "Deviate Fish", water = "inland", school = { ["School of Deviate Fish"] = 109 },
      maps = { 1413 } },
    { id = 6359, name = "Firefin Snapper", water = "coast", school = { ["Firefin Snapper School"] = 105 },
      maps = { 1417, 1424, 1425, 1434, 1435, 1437, 1440, 1443, 1444, 1445, 1446, 1447 } },
    { id = 6362, name = "Raw Rockscale Cod", water = "coast",
      maps = { 1417, 1434, 1435, 1443, 1445 } },
    { id = 8365, name = "Raw Mithril Head Trout", water = "inland",
      maps = { 1416, 1417, 1434, 1435, 1441, 1443, 1445 } },
    { id = 21153, name = "Raw Greater Sagefish", water = "inland", school = { ["Greater Sagefish School"] = 106 }, only = true,
      maps = { 1416, 1425, 1434, 1448 } },
    { id = 4603, name = "Raw Spotted Yellowtail", water = "coast",
      maps = { 1425, 1444, 1446, 1447 } },
    { id = 13422, name = "Stonescale Eel", water = "coast", school = { ["Stonescale Eel Swarm"] = 110 },
      maps = { 1444, 1446, 1447 } },
    { id = 13754, name = "Raw Glossy Mightfish", water = "coast",
      maps = { 1425, 1444, 1446, 1447 } },
    { id = 13758, name = "Raw Redgill", water = "inland",
      maps = { 1422, 1425, 1444, 1447, 1448, 1449, 1450 } },
    { id = 13759, name = "Raw Nightfin Snapper", water = "inland", note = "at night",
      maps = { 1422, 1425, 1444, 1447, 1448, 1449, 1450 } },
    { id = 13760, name = "Raw Sunscale Salmon", water = "inland", note = "by day",
      maps = { 1422, 1425, 1444, 1447, 1448, 1449, 1450 } },
    { id = 13889, name = "Raw Whitescale Salmon", water = "inland",
      maps = { 1423, 1452 } },
}

-- Skill at which nothing gets away; 95 less and you cannot fish there at all.
local SAFE = {}
for safe, maps in pairs({
    [25] = { 1411, 1412, 1420, 1426, 1429, 1438 },
    [75] = { 1413, 1421, 1432, 1436, 1439 },
    [150] = { 1424, 1431, 1433, 1437, 1440, 1442 },
    [225] = { 1416, 1417, 1434, 1435, 1441, 1443, 1445 },
    [300] = { 1422, 1425, 1444, 1446, 1447, 1448, 1449, 1450 },
    [425] = { 1423, 1451, 1452 },
}) do for _, m in ipairs(maps) do SAFE[m] = safe end end
function Fi.Safe(map) return SAFE[map] end
function Fi.Need(map) return math.max(1, SAFE[map] - 95) end

-- Water to stand at: an NPC by id, or a place of the exploration data by name.
local WATER = {
    [1411] = { coast = { 5941, 5942, "Echo Isles" } },
    [1412] = { inland = { 5938 } },
    [1413] = { coast = { 3497 }, inland = { "The Forgotten Pools", "The Stagnant Oasis", "Lushwater Oasis" } },
    [1416] = { inland = { "Misty Shore" } },
    [1417] = { coast = { "Faldir's Cove" } },
    [1420] = { inland = { 5690, "Brightwater Lake", "Stillwater Pond" } },
    [1421] = { coast = { 5748 }, inland = { "The Shining Strand", "Fenris Isle" } },
    [1422] = { inland = { "Darrowmere Lake", "Thondroril River" } },
    [1423] = { inland = { "Lake Mereldar", "Blackwood Lake" } },
    [1424] = { coast = { 2367, 2383, "Eastern Strand", "Western Strand" } },
    [1425] = { coast = { 14740 }, inland = { "Valorwind Lake" } },
    [1426] = { inland = { 1700, "Iceflow Lake", "Helm's Bed Lake" } },
    [1429] = { inland = { 1651, "Crystal Lake", "Stone Cairn Lake" } },
    [1432] = { inland = { 1683, "The Loch" } },
    [1433] = { inland = { 1680, "Lake Everstill" } },
    [1434] = { coast = { 2834, 2626, 2842, 15078 }, inland = { "Lake Nazferiti" } },
    [1435] = { coast = { "Misty Reed Strand" }, inland = { "Pool of Tears" } },
    [1436] = { coast = { 4305 } },
    [1437] = { coast = { 3179 } },
    [1438] = { inland = { "Lake Al'Ameth", "Pools of Arlithrien", "Wellspring Lake" } },
    [1439] = { coast = { 4307, 4200 }, inland = { "Cliffspring River" } },
    [1440] = { coast = { "The Zoram Strand", 12961 }, inland = { "Iris Lake", "Mystral Lake", "Lake Falathim", "Fallen Sky Lake" } },
    [1442] = { inland = { "Mirkfallon Lake" } },
    [1443] = { coast = { 12032 } },
    [1444] = { coast = { 7946, "The Forgotten Coast" } },
    [1445] = { coast = { 12919 } },
    [1446] = { coast = { "Steamwheedle Port", "Southbreak Shore", "Land's End Beach" } },
    [1447] = { coast = { "The Shattered Strand", "Southridge Beach" }, inland = { "Lake Mennar" } },
    [1448] = { inland = { "Bloodvenom Falls" } },
    [1449] = { inland = { "Golakka Hot Springs" } },
    [1452] = { inland = { "Lake Kel'Theril", "Frostfire Hot Springs" } },
}
local KELP = 6       -- places off the coast to consider, where Stranglekelp grows
local DANGER = 60    -- yards within which mobs disturb you
local SPOTS = 3      -- places offered per zone

-- Skill in Fishing, or nil when not learned.
function Fi.Skill()
    local known = ns.Professions and ns.Professions.Known()
    return known and known[356] and known[356].rank or nil
end

-- The lowest skill any zone with this fish takes.
function Fi.FishNeed(f)
    local need
    for _, m in ipairs(f.maps) do need = math.min(need or 999, Fi.Need(m)) end
    return need or 1
end

-- A fish by its item or part of its name.
function Fi.Find(text, id)
    for _, f in ipairs(Fi.FISH) do
        if id and f.id == id or not id and #text >= 3 and f.name:lower():find(text, 1, true) then return f end
    end
end

local function hostiles(area, p)
    local z, n = ns.NpcIndex.byZone[area], 0
    for _, list in ipairs({ z and z.hostile or {}, z and z.elite or {} }) do
        for _, id in ipairs(list) do
            for _, o in ipairs(ns.NpcIndex.Points(id, area)) do if Geo.Distance(o, p) <= DANGER then n = n + 1 end end
        end
        U.Yield()
    end
    return n
end

-- Places at a zone's coast or inland water, the quietest first: { p, name, mobs }.
local places = {}
function Fi.Places(map, water)
    local side = ns.State.faction
    local key = map .. water .. tostring(side)
    if places[key] then return places[key] end
    local area, out = Geo.AreaForUiMap(map), {}
    local function add(p, name)
        if not p then return end
        for _, o in ipairs(out) do if Geo.Distance(o.p, p) < 80 then return end end
        out[#out + 1] = { p = p, name = name, mobs = hostiles(area, p) }
    end
    for _, from in ipairs(WATER[map] and WATER[map][water] or {}) do
        if type(from) == "number" then
            local info = ns.NpcIndex.info[from]
            if not info or not info.friendly or ns.NpcIndex.FriendlyTo(info.friendly, side) then
                for a, list in pairs(ns.LibQuestieDB.Npc.spawns(from) or {}) do
                    if list[1] and Geo.UiMapForArea(a) then add(Geo.FromArea(a, list[1][1], list[1][2]), "near " .. (ns.Data.NpcName(from) or "the fisher")) end
                end
            end
        else
            for _, r in ipairs(ns.ExploreData.zones[map] or {}) do
                if r[5] == from then add(Geo.FromUiMap(map, r[2] * 100, r[3] * 100), from) end
            end
        end
    end
    if water == "coast" and area then
        local all = {}
        for _, id in ipairs(ns.Gather.Ids("Stranglekelp")) do
            for _, p in ipairs(ns.NpcIndex.ObjectPoints(id, area)) do all[#all + 1] = p end
        end
        for i = 1, #all, math.max(1, math.ceil(#all / KELP)) do add(all[i], "the shore") end
    end
    for i, o in ipairs(out) do o.at = i end
    table.sort(out, function(a, b) if a.mobs ~= b.mobs then return a.mobs < b.mobs end return a.at < b.at end)
    for i = #out, SPOTS + 1, -1 do out[i] = nil end
    places[key] = out
    return out
end

-- Pools of these fish in a zone: { p, name, need }.
function Fi.Pools(map, fish)
    local out, area = {}, Geo.AreaForUiMap(map)
    local noted = type(_G.GatherMate2FishDB) == "table" and _G.GatherMate2FishDB[map]
    for _, f in ipairs(fish) do
        for name, number in pairs(f.school or {}) do
            for _, id in ipairs(area and ns.Gather.Ids(name) or {}) do
                for _, p in ipairs(ns.NpcIndex.ObjectPoints(id, area)) do out[#out + 1] = { p = p, name = name, need = Fi.Need(map) } end
            end
            for coord, what in pairs(type(noted) == "table" and noted or {}) do
                if what == number and type(coord) == "number" then
                    local p = Geo.FromUiMap(map, math.floor(coord / 1000000) / 100, math.floor(coord % 1000000 / 100) / 100)
                    if p then p.area = p.area or area; out[#out + 1] = { p = p, name = name, need = Fi.Need(map) } end
                end
            end
        end
    end
    return out
end

-- What to do in one zone for the fish you want: a round of its pools when every fish you
-- want there has some, else a quiet place at the water where you stay. Nil when neither.
-- wanted(fish) says which; loopFor makes the round.
function Fi.Plan(map, wanted, loopFor)
    local want, total, open = {}, 0, {}
    for _, f in ipairs(Fi.FISH) do
        for _, m in ipairs(f.maps) do
            if m == map then
                if not f.only then total = total + 1 end
                if wanted(f) then
                    want[#want + 1] = f
                    if not f.only then open[#open + 1] = f end
                end
            end
        end
    end
    if #want == 0 then return nil end
    local pooled = true
    for _, f in ipairs(want) do pooled = pooled and f.school ~= nil end
    if pooled then
        local loop = loopFor(Fi.Pools(map, want))
        if loop then loop.share = 1 return loop end
    end
    -- The water with the most of them.
    local by = { coast = {}, inland = {} }
    for _, f in ipairs(open) do table.insert(by[f.water], f) end
    local best = #by.coast >= #by.inland and "coast" or "inland"
    for _, water in ipairs({ best, best == "coast" and "inland" or "coast" }) do
        local list = by[water]
        local spots = #list > 0 and Fi.Places(map, water) or {}
        if #spots > 0 then
            local stops, count, all = {}, {}, 0
            for _, f in ipairs(list) do count[#count + 1] = f.name:gsub("^Raw ", "") .. (f.note and " (" .. f.note .. ")" or "") end
            for _, f in ipairs(Fi.FISH) do
                if f.water == water and not f.only then for _, m in ipairs(f.maps) do if m == map then all = all + 1 end end end
            end
            for _, s in ipairs(spots) do stops[#stops + 1] = { p = s.p, n = 1, up = 1, names = {}, place = s.name, mobs = s.mobs } end
            return { stay = true, water = water, stops = stops, spots = #stops, seconds = 600, value = 1, need = Fi.Need(map),
                     names = table.concat(count, ", "), share = #list / math.max(1, all) }
        end
    end
    return nil
end

ns.loaded.Fishing = true

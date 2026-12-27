-- Graph: travel time between any two points, on foot and by every way across
-- the world this character can use.
--
-- Nodes are zone border crossings (from Shortest Path Forever's terrain, via
-- Leveling Advisor), boat/zeppelin/tram/portal departures and arrivals, flight
-- masters this character knows, and the Hearthstone. Walking happens inside a
-- zone in straight lines; leaving a zone on foot goes through one of its
-- crossings, so mountain walls are respected. Costs are seconds.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local G = { built = false }
ns.Graph = G

local RIDE_SECONDS = { boat = 300, zeppelin = 300, tram = 90, portal = 10 } -- wait included
local HEARTH_SECONDS = 60        -- cast and loading screen (25s), plus a margin so it is only used when it clearly helps
local HEARTH_ITEM = 6948
local FACTION_ID = { Alliance = 1, Horde = 2 }

local nodes, zoneIn = {}, {}
local rows = setmetatable({}, { __mode = "k" })   -- [source point] = { [useHearth] = dist, prev }
local pairCache = setmetatable({}, { __mode = "k" })

local function zoneName(map)
    local z = ns.TravelData and ns.TravelData.zones[map]
    if z then return z[1] end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or ("map " .. tostring(map))
end
G.ZoneName = zoneName

local function addNode(pt, inZones, outZones, kind, label)
    if not pt then return nil end
    local n = { pt = pt, outZ = outZones, kind = kind, label = label, edges = {} }
    nodes[#nodes + 1] = n
    n.id = #nodes
    for _, z in ipairs(inZones) do
        zoneIn[z] = zoneIn[z] or {}
        table.insert(zoneIn[z], n)
    end
    return n
end

function G.Invalidate()
    G.built = false
    wipe(rows)
    wipe(pairCache)
end

function G.Build()
    wipe(nodes)
    wipe(zoneIn)
    wipe(rows)
    wipe(pairCache)
    local data = ns.TravelData
    if not data then G.built = true return end
    local faction = FACTION_ID[ns.State.faction]

    for _, c in ipairs(data.crossings) do
        local from, to, x, y, flags = c[1], c[2], c[3], c[4], c[5]
        local pt = Geo.FromUiMap(from, x, y)
        if pt then
            pt.map = from
            addNode(pt, (flags % 2 == 1) and { from } or {}, (flags >= 2) and { to } or {},
                "pass", "toward " .. zoneName(to))
        end
    end

    for zone, z in pairs(data.zones) do
        for _, link in ipairs(z[4]) do
            local to, kind, x, y, fac = link[1], link[2], link[3], link[4], link[5]
            if not fac or fac == faction then
                local dep = Geo.FromUiMap(zone, x, y)
                -- Land where the ride back leaves from, else the middle of the zone.
                local ax, ay = 50, 50
                local back = data.zones[to]
                for _, l in ipairs(back and back[4] or {}) do
                    if l[1] == zone and l[2] == kind then ax, ay = l[3], l[4] end
                end
                local arr = Geo.FromUiMap(to, ax, ay)
                if dep and arr then
                    dep.map, arr.map = zone, to
                    local label = kind .. " to " .. zoneName(to)
                    local d = addNode(dep, { zone }, { zone }, kind, label)
                    local a = addNode(arr, {}, { to }, "arrive", "arrive in " .. zoneName(to))
                    d.edges[#d.edges + 1] = { node = a, cost = RIDE_SECONDS[kind] or 120, kind = kind, label = label }
                end
            end
        end
    end

    -- Flight masters this character knows.
    local flights = {}
    for _, t in pairs(ns.char and ns.char.taxi or {}) do
        if t.zoneMap then
            flights[#flights + 1] = addNode(t, { t.zoneMap }, { t.zoneMap }, "flight", "flight master " .. tostring(t.name))
        end
    end
    local fs = ns.profile.flightSpeed
    for _, a in ipairs(flights) do
        for _, b in ipairs(flights) do
            if a ~= b and a.pt.c == b.pt.c then
                a.edges[#a.edges + 1] = { node = b, cost = Geo.Distance(a.pt, b.pt) / fs + 25, kind = "flight",
                                          label = "fly to " .. tostring(b.pt.name) }
            end
        end
    end

    -- Hearthstone landing: only reachable from where you stand.
    local h = ns.char and ns.char.hearth
    G.hearthNode = nil
    if h and h.map then
        local pt = Geo.FromUiMap(h.map, h.mx, h.my)
        if pt then
            pt.map = h.map
            G.hearthNode = addNode(pt, {}, { h.map }, "hearth", "Hearthstone to " .. tostring(h.name or zoneName(h.map)))
        end
    end
    G.built = true
end

-- Seconds until the Hearthstone can be used, or nil without one (or when hidden).
function G.HearthWait()
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(HEARTH_ITEM)) or 0
    if not ns.Util.Usable(count) or count < 1 then return nil end
    local getCd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not getCd then return 0 end
    local start, duration = getCd(HEARTH_ITEM)
    if not ns.Util.Usable(start) then return nil end
    if not start or start == 0 then return 0 end
    return math.max(0, start + duration - GetTime())
end

function G.HearthReady()
    if not G.built then G.Build() end
    return G.hearthNode ~= nil and G.HearthWait() == 0
end

-- Dijkstra over the node graph from point a. Small binary heap.
local function search(a, speed, useHearth, level)
    local dist, prev, how = {}, {}, {}
    local heap = {}
    local function push(n, d)
        heap[#heap + 1] = { n, d }
        local i = #heap
        while i > 1 do
            local p = math.floor(i / 2)
            if heap[p][2] <= heap[i][2] then break end
            heap[p], heap[i] = heap[i], heap[p]
            i = p
        end
    end
    local function pop()
        local top = heap[1]
        local last = table.remove(heap)
        if #heap > 0 then
            heap[1] = last
            local i = 1
            while true do
                local l, r, s = 2 * i, 2 * i + 1, i
                if heap[l] and heap[l][2] < heap[s][2] then s = l end
                if heap[r] and heap[r][2] < heap[s][2] then s = r end
                if s == i then break end
                heap[s], heap[i] = heap[i], heap[s]
                i = s
            end
        end
        return top
    end
    -- Walking inside a zone, with what is dangerous on the way.
    local function risk(p, q, zone) return ns.Threat and level and ns.Threat.Extra(p, q, zone, level) or 0 end
    local function relax(n, d, from, kind)
        if not dist[n] or d < dist[n] then
            dist[n], prev[n], how[n] = d, from, kind
            push(n, d)
        end
    end
    for _, v in ipairs(zoneIn[a.map] or {}) do
        relax(v, Geo.Distance(a, v.pt) / speed + risk(a, v.pt, a.map), "start", "walk")
    end
    if useHearth and G.hearthNode then relax(G.hearthNode, HEARTH_SECONDS, "start", "hearth") end
    while #heap > 0 do
        local top = pop()
        local u, d = top[1], top[2]
        if d <= dist[u] then
            for _, z in ipairs(u.outZ) do
                -- Zones well above your level cost more to walk through (more in hardcore).
                local factor = (ns.Danger and level) and ns.Danger.ZoneWalkFactor(z, level) or 1
                for _, v in ipairs(zoneIn[z] or {}) do
                    -- A zone far above your level already costs more all over.
                    if v ~= u then relax(v, d + factor * Geo.Distance(u.pt, v.pt) / speed + (factor > 1 and 0 or risk(u.pt, v.pt, z)), u, "walk") end
                end
            end
            for _, e in ipairs(u.edges) do relax(e.node, d + e.cost, u, e.kind) end
        end
    end
    return dist, prev, how
end

local function rowKey(speed, useHearth, level)
    return (useHearth and "h" or "w") .. speed .. ":" .. tostring(level) .. ns.GetMode() .. (ns.Threat and ns.Threat.plain and "p" or "")
end

local function row(a, speed, useHearth, level)
    local r = rows[a]
    if not r then r = {}; rows[a] = r end
    local key = rowKey(speed, useHearth, level)
    if not r[key] then
        local dist, prev, how = search(a, speed, useHearth, level)
        r[key] = { dist = dist, prev = prev, how = how }
    end
    return r[key]
end

local function hasZone(list, z)
    for i = 1, #list do if list[i] == z then return true end end
    return false
end

-- Seconds from a to b, plus the last graph node used (nil when walking straight).
function G.Cost(a, b, level, useHearth)
    if not a or not b then return 600 end
    local speed = Geo.GroundSpeed(level)
    if not G.built then G.Build() end
    local straight = (a.c == b.c) and Geo.Distance(a, b) / speed or math.huge
    if a.map and a.map == b.map and straight < math.huge and ns.Threat then straight = straight + ns.Threat.Extra(a, b, a.map, level) end
    if a.map and a.map == b.map and not useHearth then return straight end
    if not (a.map and b.map and (zoneIn[a.map] or (useHearth and G.hearthNode))) then
        if straight < math.huge then return straight end
        return ns.profile.continentPenalty + 240
    end
    local cacheA = pairCache[a]
    local ck = rowKey(speed, useHearth, level)
    if cacheA and cacheA[b] and cacheA[b][ck] then return cacheA[b][ck][1], cacheA[b][ck][2] end
    local r = row(a, speed, useHearth, level)
    local best, bestNode = (a.map == b.map) and straight or math.huge, nil
    -- Array order keeps ties deterministic (two nodes at one spot cost the same).
    for _, n in ipairs(nodes) do
        local d = r.dist[n]
        if d and hasZone(n.outZ, b.map) then
            local factor = ns.Danger and ns.Danger.ZoneWalkFactor(b.map, level) or 1
            local t = d + factor * Geo.Distance(n.pt, b) / speed
            if t < best and factor == 1 and ns.Threat then t = t + ns.Threat.Extra(n.pt, b, b.map, level) end
            if t < best - 0.01 then best, bestNode = t, n end
        end
    end
    if best == math.huge then
        -- No known way: straight line on the same continent, otherwise a flat penalty.
        best = straight < math.huge and straight * 1.3 or (ns.profile.continentPenalty + 240)
    end
    pairCache[a] = cacheA or {}
    pairCache[a][b] = pairCache[a][b] or {}
    pairCache[a][b][ck] = { best, bestNode }
    return best, bestNode
end

-- The hops from a to b: { {kind, node, label}, ... } in travel order, ending before b.
function G.Path(a, b, level, useHearth)
    local _, last = G.Cost(a, b, level, useHearth)
    if not last then return {} end
    local r = row(a, Geo.GroundSpeed(level), useHearth, level)
    local hops = {}
    local n = last
    while n and n ~= "start" do
        table.insert(hops, 1, { kind = r.how[n], node = n, label = n.label })
        n = r.prev[n]
    end
    return hops
end

-- Rebuild when what this character knows changes.
ns.On("WS_READY", function() G.Invalidate() end)
ns.On("TAXIMAP_CLOSED", function() G.Invalidate() end)
ns.On("HEARTHSTONE_BOUND", function() G.Invalidate() end)

ns.loaded.Graph = true

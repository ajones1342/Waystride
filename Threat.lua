-- Threat: how dangerous the walk itself is. Per zone, a grid of the places near mobs well
-- above your level, elites, the other side's guards, and where this account died or nearly
-- did. Walking through them costs extra when routes are planned, so the route prefers the
-- safer order and way; the time shown leaves that extra out. The arrow bends around a camp
-- when that clearly helps, and the step card names what is on the way.
-- Only spawn points are known, not patrols, walls or hills: less risk, no guarantee.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local T = { plain = false }
ns.Threat = T

local CELL = 20            -- yards
local REACH = 30           -- yards a mob counts around its spawn
local SPOT_REACH = 50      -- yards around a death or close call
local CELL_CAP = 40        -- seconds one step of a walk can cost at most
local FREE_END = 50        -- yards at both ends: standing there is Danger.lua's business
local WALK_CAP = 4         -- extra at most this many times the walk
local VIA_MIN = 40         -- seconds of extra before a way around is looked for
local VIA_REACHED = 30     -- yards

local grids = {}                                      -- uiMap -> { cells, who }
local pairs_ = setmetatable({}, { __mode = "k" })     -- point -> point -> extra
local stamp

function T.Active()
    local s = ns.profile.saferWalks or "hardcore"
    return s == "always" or (s == "hardcore" and ns.GetMode() == "hardcore")
end

function T.Invalidate()
    wipe(grids)
    wipe(pairs_)
    if ns.Graph then ns.Graph.Invalidate() end
end

local function key(x, y) return math.floor(x / CELL) * 100003 + math.floor(y / CELL) end

local function mark(g, p, reach, weight, who)
    local n = math.ceil(reach / CELL)
    for dx = -n, n do
        for dy = -n, n do
            local x, y = p.x + dx * CELL, p.y + dy * CELL
            if (dx * dx + dy * dy) * CELL * CELL <= reach * reach then
                local k = key(x, y)
                g.cells[k] = math.min(CELL_CAP, (g.cells[k] or 0) + weight)
                if weight > (g.top[k] or 0) then g.top[k], g.who[k] = weight, who end
            end
        end
    end
end

-- What meeting this mob costs in the plan: 0 when it is no threat at this level.
function T.Weight(info, level)
    local top, above = info.max or 0, (info.max or 0) - level
    if top <= 0 then return 0 end
    if (info.rank or 0) > 0 and info.rank ~= 4 then
        return above >= -2 and math.min(25, 10 + 2 * math.max(0, above)) or 0
    end
    return above >= 3 and math.min(15, 3 + 2 * (above - 3)) or 0
end

local function build(map, level)
    local g = { cells = {}, who = {}, top = {} }
    local area = Geo.AreaForUiMap(map)
    local z = area and ns.NpcIndex.byZone[area]
    local faction = ns.State.faction
    local function add(list)
        for _, id in ipairs(list or {}) do
            local info = ns.NpcIndex.info[id]
            local w = info and T.Weight(info, level) or 0
            -- Friendly to one side only: a guard or townsman of the other one.
            if w > 0 and not ns.NpcIndex.FriendlyTo(info.friendly, faction) then
                local spawns = ns.LibQuestieDB.Npc.spawns(id)
                for _, c in ipairs(spawns and spawns[area] or {}) do
                    local p = c[1] and c[1] >= 0 and Geo.FromArea(area, c[1], c[2])
                    if p then mark(g, p, REACH, w, id) end
                end
            end
        end
    end
    if z then add(z.hostile) add(z.elite) add(z.service) end
    for _, s in ipairs(ns.harvest.dangerSpots or {}) do
        -- A place that was deadly at level 12 is not at level 20.
        if s.map == map and (not s.level or level < s.level + 5) then
            local p = Geo.FromUiMap(s.map, s.mx, s.my)
            if p then mark(g, p, SPOT_REACH, s.death and 20 or 8, s.death and "death" or "close") end
        end
    end
    return g
end

local function grid(map, level)
    local now = level .. ns.GetMode()
    if stamp ~= now then
        stamp = now
        wipe(grids)
        wipe(pairs_)
    end
    if not grids[map] then grids[map] = build(map, level) end
    return grids[map]
end

-- Walks the straight line a-b and calls fn(weight, cell) for each step along it.
local function along(g, a, b, fn)
    local dist = Geo.Distance(a, b)
    if dist == math.huge then return end
    local ux, uy = (b.x - a.x) / dist, (b.y - a.y) / dist
    local d = FREE_END
    while d <= dist - FREE_END do
        local k = key(a.x + ux * d, a.y + uy * d)
        if g.cells[k] then fn(g.cells[k], k) end
        d = d + CELL
    end
end

local function measure(a, b, map, level)
    if Geo.Distance(a, b) <= 2 * FREE_END then return 0 end
    local extra = 0
    along(grid(map, level), a, b, function(w) extra = extra + w end)
    return math.min(extra, WALK_CAP * Geo.Distance(a, b) / Geo.GroundSpeed(level))
end

-- Extra seconds the planner counts for walking a-b inside one zone.
function T.Extra(a, b, map, level)
    if T.plain or not map or a == b or a.c ~= b.c or not ns.NpcIndex.ready or not T.Active() then return 0 end
    grid(map, level) -- drops old answers after a level-up
    local row = pairs_[a]
    if not row then row = setmetatable({}, { __mode = "k" }); pairs_[a] = row end
    local v = row[b]
    if not v then v = measure(a, b, map, level); row[b] = v end
    return v
end

-- The worst thing on a straight walk: { npc, name, level, elite } or { spot = "death"/"close" }.
function T.Worst(a, b, level)
    if not a or not b or not a.map or a.map ~= b.map or not ns.NpcIndex.ready or not T.Active() then return nil end
    local g, best, who = grid(a.map, level), 0, nil
    along(g, a, b, function(_, k) if g.top[k] > best then best, who = g.top[k], g.who[k] end end)
    if not who then return nil end
    if type(who) == "string" then return { spot = who } end
    local info = ns.NpcIndex.info[who]
    return { npc = who, name = ns.Data.NpcName(who), level = info.max, elite = (info.rank or 0) > 0 and info.rank ~= 4 }
end

-- A way around --------------------------------------------------------------------------

-- World yards back to map coordinates.
local function toMap(map, x, y)
    local o, e, s = Geo.FromUiMap(map, 0, 0), Geo.FromUiMap(map, 100, 0), Geo.FromUiMap(map, 0, 100)
    if not (o and e and s) then return nil end
    local ax, ay, bx, by = e.x - o.x, e.y - o.y, s.x - o.x, s.y - o.y
    local det = ax * by - ay * bx
    if det == 0 then return nil end
    local dx, dy = x - o.x, y - o.y
    return (dx * by - dy * bx) / det * 100, (ax * dy - ay * dx) / det * 100
end

-- One point to walk by that avoids most of the danger on a-b, or nil.
function T.Around(a, b, level)
    if not a or not b or not a.map or a.map ~= b.map or a.c ~= b.c or not ns.NpcIndex.ready or not T.Active() then return nil end
    local risk = measure(a, b, a.map, level)
    if risk < VIA_MIN then return nil end
    local dist, speed = Geo.Distance(a, b), Geo.GroundSpeed(level)
    local ux, uy = (b.x - a.x) / dist, (b.y - a.y) / dist
    local best, bestCost
    for _, at in ipairs({ 0.5, 0.3, 0.7 }) do
        for _, off in ipairs({ 60, -60, 100, -100, 150, -150, 200, -200 }) do
            local x, y = a.x + ux * dist * at - uy * off, a.y + uy * dist * at + ux * off
            local mx, my = toMap(a.map, x, y)
            if mx and mx > 1 and mx < 99 and my > 1 and my < 99 and math.abs(off) < dist * 0.5 then
                local p = { c = a.c, x = x, y = y, map = a.map, mx = mx, my = my, area = a.area }
                -- Its own surroundings count too: it is on the way, not an end.
                local here = grid(a.map, level).cells[key(x, y)] or 0
                local left = measure(a, p, a.map, level) + measure(p, b, a.map, level) + 3 * here
                local cost = left + (Geo.Distance(a, p) + Geo.Distance(p, b) - dist) / speed
                if left <= risk * 0.4 and cost < risk * 0.7 and (not bestCost or cost < bestCost) then best, bestCost = p, cost end
            end
        end
    end
    return best
end

-- The arrow's next point toward a step's point: the way around until you are there.
local via -- { to, point }
function T.Via(to)
    local me = Geo.PlayerPoint()
    if not me or not to or not T.Active() then via = nil return nil end
    if via and via.to == to then
        if via.point and Geo.Distance(me, via.point) <= VIA_REACHED then via.point = nil end
        return via.point
    end
    local ok, p = pcall(T.Around, me, to, ns.State.level)
    via = { to = to, point = ok and p or nil }
    return via.point
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(1, function()
        if not via or not via.point or not ns.char then return end
        local me = Geo.PlayerPoint()
        if me and Geo.Distance(me, via.point) <= VIA_REACHED then ns.Nav.Refresh() end
    end)
end

-- For the step card.
function T.CardLine(step)
    if not step.point or step.anywhere or not T.Active() then return nil end
    local ok, w = pcall(T.Worst, Geo.PlayerPoint(), step.point, ns.State.level)
    if not ok or not w then return nil end
    if w.spot then
        return "|cffff8040On the way: " .. (w.spot == "death" and "a character died there" or "a close call there before") .. "|r"
    end
    return string.format("|cffff8040On the way: %s (%s%d)|r", tostring(w.name or "a mob"), w.elite and "elite " or "level ", w.level or 0)
end

ns.On("WS_NPC_INDEX_READY", T.Invalidate)
ns.On("WS_INCIDENT", T.Invalidate)

ns.loaded.Threat = true

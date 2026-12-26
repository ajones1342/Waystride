-- Completionist mode: finish every quest you can do in a zone, uncover its map, then
-- move on to the next zone, on its own, for as long as the mode is on.
--
-- A quest that is too dangerous at your level waits. The zone keeps its place in the
-- list, and the route comes back for the quest once it is safe enough. The same goes
-- for quests above your level and for exploring a zone that is above you.
--
-- The mode is per character (ns.char.completionist). A focus, a one-off zone cleanup,
-- an exploration or a turn-in run takes over while it is on; the mode picks up after.
-- The route itself is built by P.BuildCompletionist.
local _, ns = ...
if ns.disabled then return end

local Co = {}
ns.Completionist = Co
local U = ns.Util

Co.TOO_DANGEROUS = "too dangerous for now"

local function store()
    ns.char.completionist = ns.char.completionist or {}
    ns.char.completionist.visited = ns.char.completionist.visited or {}
    return ns.char.completionist
end

function Co.On()
    return ns.char ~= nil and ns.char.completionist ~= nil and ns.char.completionist.on == true
end

-- On, and nothing you picked by hand is running instead.
function Co.Active()
    return Co.On() and not ns.char.focus and not ns.char.cleanup and not ns.char.explore and not ns.char.farm
end

-- The zone being finished now, or nil.
function Co.Area()
    return Co.On() and ns.char.completionist.area or nil
end

function Co.SetOn(on)
    on = on and true or false
    if on == Co.On() then return end
    local c = store()
    c.on, c.area, c.catchup = on, nil, nil
    Co.last = nil
    if on then
        -- The mode starts now, so it replaces whatever was picked by hand before.
        ns.char.mainQuests = nil
        ns.char.focus, ns.char.cleanup, ns.char.explore, ns.char.farm = nil, nil, nil, nil
        ns.Print("Completionist mode on: every quest in a zone, then the next zone. Dangerous quests wait until they are safer.")
    else
        ns.Print("Completionist mode off. Back to leveling.")
    end
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

-- Which zone comes next:
--   history  zones you have quested in, lowest level first, then as "near"
--   level    every zone under your level with something to do, lowest level first
--   near     the most to do for the trip
Co.ORDERS = { "history", "level", "near" }
Co.ORDER_NAMES = { history = "My old zones first", level = "All, lowest level first", near = "Best nearby" }
function Co.Order()
    local o = ns.profile.completionistOrder
    return Co.ORDER_NAMES[o] and o or "history"
end

function Co.SetOrder(order)
    if not Co.ORDER_NAMES[order] then return end
    ns.profile.completionistOrder = order
    local c = ns.char.completionist
    if c then c.catchup, c.area = nil, nil end
    Co.last = nil
    ns.Print("Completionist zone order: " .. Co.ORDER_NAMES[order] .. ".")
    if Co.On() then
        ns.Planner.fresh = true
        ns.Planner.Replan(false, false)
    end
end

-- Danger ---------------------------------------------------------------------------

-- Is this quest too dangerous at a level? It stops waiting once its danger drops, once
-- you have out-levelled it, or at the level cap, where waiting would not help.
function Co.TooDangerous(rec, level)
    if not rec then return false end
    if level >= (ns.State.maxLevel or 60) then return false end
    if rec.level and ns.State.IsTrivial(rec.level, level) then return false end
    return ns.Danger.Score(rec, level) >= (ns.profile.completionistDanger or 45)
end

-- The level a too dangerous quest comes back at.
function Co.ReturnLevel(rec, level)
    local cap = ns.State.maxLevel or 60
    for l = level + 1, cap - 1 do
        if not Co.TooDangerous(rec, l) then return l end
    end
    return cap
end

-- Filter hook. "Do it now" (from the danger prompt) and finished quests always pass.
function Co.Check(rec, level)
    if not Co.Active() or ns.Planner.trial then return true end
    local active = ns.State.active[rec.id]
    if active and active.complete then return true end
    if ns.char.dangerOk and ns.char.dangerOk[rec.id] then return true end
    if Co.TooDangerous(rec, level) then return false, Co.TOO_DANGEROUS end
    return true
end

-- The level a quest turned away for this reason opens at, or nil when leveling alone
-- does not open it.
function Co.OpensAt(id, why, level)
    if not why then return nil end
    local lead = ns.profile.safetyLead or 0
    local n
    if why == "too low" then
        local idx = ns.Data.index[id]
        n = idx and idx.minLevel
    elseif why == Co.TOO_DANGEROUS then
        n = Co.ReturnLevel(ns.Data.Get(id), level)
    elseif why:find("waits for level") then
        n = tonumber(why:match("waits for level (%d+)"))
    elseif why:find("deferred to level") then
        n = tonumber(why:match("(%d+)"))
    elseif why:find("quest level") then
        n = tonumber(why:match("quest level (%d+)"))
        if n then n = n + (ns.GetMode() == "hardcore" and lead or -(ns.profile.maxAboveLevel or 0)) end
    elseif why:find("^hardcore: mobs level") then
        n = tonumber(why:match("(%d+)"))
        if n then n = n + lead - 1 end
    elseif why:find("^hardcore: danger") then
        n = level + 1
    end
    if not n then return nil end
    n = math.max(n, level + 1)
    return n <= (ns.State.maxLevel or 60) and n or nil
end

-- Would the mode do this quest now? Grey ones count; its elite and dungeon toggles decide.
function Co.Wants(id, level)
    local F = ns.Filter
    local saved = F.cleanup
    F.cleanup = ns.Cleanup.Flags()
    local okC, ok, why = U.Try(F.Check, id, level or ns.State.level, true)
    F.cleanup = saved
    if not okC then return false, "broken quest data" end
    return ok and true or false, why
end

-- Exploration -----------------------------------------------------------------------

local function areaKey(map, key) return map .. "/" .. key end

function Co.SkipArea(map, key)
    local c = store()
    c.skippedAreas = c.skippedAreas or {}
    c.skippedAreas[areaKey(map, key)] = true
end

function Co.UnskipAreas()
    if ns.char.completionist then ns.char.completionist.skippedAreas = nil end
end

-- Home zones and cities of each side, by uiMap: guards there attack the other side.
local HOME = {
    Alliance = { [1426] = true, [1429] = true, [1432] = true, [1436] = true, [1438] = true, [1439] = true,
                 [1453] = true, [1455] = true, [1457] = true },
    Horde = { [1411] = true, [1412] = true, [1413] = true, [1420] = true, [1421] = true,
              [1454] = true, [1456] = true, [1458] = true },
}
function Co.EnemyHome(area)
    local map = ns.Geo.UiMapForArea(area)
    local side = ns.State.faction == "Alliance" and "Horde" or "Alliance"
    return map ~= nil and HOME[side][map] == true
end

-- Zones this character has no business in: the other side's home zones, and another
-- race's starting zone.
function Co.OffLimits(area)
    local races = ns.Filter.raceLockedAreas[area]
    return Co.EnemyHome(area) or (races ~= nil and not races[ns.State.raceId or 0])
end

-- Map areas of a zone to uncover now: list, map, total, left. A zone above your level
-- waits: the list is empty and the fourth value still says how many are left. The
-- other side's home zones are never explored.
function Co.MapAreas(area, level)
    if not ns.profile.completionistExplore then return {}, nil, 0, 0 end
    local map = ns.Geo.UiMapForArea(area)
    if not map or Co.EnemyHome(area) then return {}, nil, 0, 0 end
    local missing, total = ns.Explore.Missing(map)
    local skipped = ns.char.completionist and ns.char.completionist.skippedAreas or {}
    local out = {}
    for _, a in ipairs(missing) do
        if not skipped[areaKey(map, a.key)] then out[#out + 1] = a end
    end
    local left = #out
    if left > 0 and level < (ns.State.maxLevel or 60) and ns.Explore.DangerText(map, level) then out = {} end
    return out, map, total, left
end

-- Level a zone's exploration opens at.
local function exploreOpens(map)
    local _, hi = ns.Explore.Levels(map)
    return hi and math.max(1, hi - 2) or nil
end

-- Zones -----------------------------------------------------------------------------

-- Every zone with something left for this character, from one pass over all quests:
--   zones   area -> { area, now, fresh, waiting, opens, xp, quests, point, areas }
--           now: quests to do now; fresh: those not grey; waiting: quests that open later;
--           opens: the lowest level one of them opens at; areas: map areas to uncover now
--   opens   the lowest level anything opens at, anywhere
-- Runs inside the planner coroutine.
function Co.Overview(level)
    local F, S = ns.Filter, ns.State
    local out = { level = level, zones = {}, opens = nil }
    local function zone(area)
        local z = out.zones[area]
        if not z then
            z = { area = area, now = 0, fresh = 0, waiting = 0, xp = 0, quests = {}, areas = 0 }
            out.zones[area] = z
        end
        return z
    end
    local function opens(z, n)
        if not n then return end
        z.opens = math.min(z.opens or n, n)
        out.opens = math.min(out.opens or n, n)
    end
    wipe(F.assumeDone)
    F.cleanup = ns.Cleanup.Flags()
    for id, idx in pairs(ns.Data.index) do
        local okC, ok, why, rec = U.Try(F.Check, id, level, true)
        if okC and ok and rec then
            local area = rec.start and rec.start.area or (idx.zone and idx.zone > 0 and idx.zone) or nil
            local okS, stops = U.Try(ns.Planner.StopsFor, rec, level)
            if area and okS and #stops > 0 then
                local z = zone(area)
                z.now = z.now + 1
                if not (rec.level and S.IsTrivial(rec.level, level)) then z.fresh = z.fresh + 1 end
                z.xp = z.xp + ns.Score.XP(rec, level)
                z.quests[#z.quests + 1] = id
                for _, st in ipairs(stops) do z.point = z.point or st.point end
            end
        elseif okC and not ok then
            local okO, n = U.Try(Co.OpensAt, id, why, level)
            if okO and n and Co.CanOpen(id, level, n) then
                local okR, r = U.Try(ns.Data.Get, id)
                local area = okR and r and r.start and r.start.area or (idx.zone and idx.zone > 0 and idx.zone) or nil
                if area then
                    local z = zone(area)
                    z.waiting = z.waiting + 1
                    opens(z, n)
                end
            end
        end
        U.Yield()
    end
    F.cleanup = nil
    -- Exploration counts in zones with quests to do now, or that you were sent to.
    local visited = store().visited
    for area in pairs(visited) do zone(area) end
    -- By level: every zone's map counts, quests there or not. Zones above you wait.
    local all = Co.Order() == "level"
    if all and ns.profile.completionistExplore then
        for map in pairs(ns.ExploreData and ns.ExploreData.zones or {}) do
            local area = ns.Geo.AreaForUiMap(map)
            if area and not Co.EnemyHome(area) then zone(area) end
        end
    end
    for area, z in pairs(out.zones) do
        local list, map, _, left = {}, nil, 0, 0
        if all or z.now > 0 or visited[area] then list, map, _, left = Co.MapAreas(area, level) end
        z.areas = #list
        if map and #list > 0 and not z.point then z.point = ns.Geo.FromUiMap(map, list[1].x * 100, list[1].y * 100) end
        if map and left > 0 and #list == 0 then opens(z, math.max(level + 1, exploreOpens(map) or level + 1)) end
        U.Yield()
    end
    Co.last = out
    return out
end

-- Will this quest really be possible at that level? Weeds out quests that are above
-- you now and turned away for good by something else (faction, prerequisites).
function Co.CanOpen(id, level, at)
    local F = ns.Filter
    local okC, ok, why = U.Try(F.Check, id, at, true)
    if not okC then return false end
    if ok then return true end
    -- Still waiting at that level for another reason that leveling fixes.
    return Co.OpensAt(id, why, at) ~= nil
end

-- Is going back to a zone worth a trip of its own? Yes with a handful of quests ready,
-- or when nothing more opens there soon; otherwise one quest a level would have you
-- crossing the world every time you level.
Co.BACK_QUESTS, Co.BACK_LEVELS = 5, 3
function Co.WorthReturn(z, level)
    return z.now >= Co.BACK_QUESTS or not z.opens or z.opens > level + Co.BACK_LEVELS
end

-- Zones to go to now, best first. Zones you left something behind in come first once
-- the return is worth it; then zones with quests at your level, and smaller returns
-- that are close by; then grey ones. Within each, the most to do for the trip wins.
function Co.Rank(overview, from, level)
    local visited = store().visited
    local list = {}
    for area, z in pairs(overview.zones) do
        -- The other side's home zones wait until there is no level left to gain.
        local safe = level >= (ns.State.maxLevel or 60) or not Co.EnemyHome(area)
        if safe and (z.now > 0 or z.areas > 0) then
            local seen = visited[area] and true or false
            local tier = seen and (Co.WorthReturn(z, level) and 1 or 2) or z.fresh > 0 and 2 or 3
            local trip = z.point and from and ns.Geo.TravelTime(from, z.point, level) or 3600
            -- Hardcore: a long trip is the riskier choice, so far zones go last.
            if ns.GetMode() == "hardcore" and z.point and from and (ns.profile.hardcoreMaxZones or 0) > 0 then
                local hops = ns.Planner.ZonesAway(from, z.point, level)
                if not hops or hops > ns.profile.hardcoreMaxZones then tier = tier + 3 end
            end
            local work = ((tier % 3 == 2 and not seen) and z.fresh or z.now) * 240 + z.areas * 60
            list[#list + 1] = { area = area, tier = tier, score = work / (work + trip), back = seen }
        end
    end
    table.sort(list, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.score ~= b.score then return a.score > b.score end
        return a.area < b.area
    end)
    return list
end

-- Catching up ------------------------------------------------------------------------
-- When the mode starts, the zones you have already quested in come first, from the
-- lowest level to the highest, ending with new zones as usual. Your completed quests
-- say where you have been: a zone counts from a few quests started there, so a single
-- errand does not.
Co.HISTORY_QUESTS = 3

-- Level range of a zone. Cities have none that means anything (and new zones may have
-- none at all): go by the average level of the quests given there.
local function zoneLevels(area, avg)
    local map = ns.Geo.UiMapForArea(area)
    local lo, hi
    if map then lo, hi = ns.Explore.Levels(map) end
    if not lo or not hi or hi - lo >= 30 then lo, hi = avg, avg end
    return lo, hi
end

local function lowestFirst(a, b)
    if a.lo ~= b.lo then return a.lo < b.lo end
    if a.hi ~= b.hi then return a.hi < b.hi end
    return a.area < b.area
end

-- Hardcore: zones past the zone limit go after the near ones, in the same order.
local function nearFirst(list, overview, from, level)
    local limit = ns.profile.hardcoreMaxZones or 0
    if ns.GetMode() ~= "hardcore" or limit <= 0 or not from then return list end
    local near, far = {}, {}
    for _, e in ipairs(list) do
        local point = overview.zones[e.area].point
        local hops = point and (ns.Planner.ZonesAway(from, point, level) or 99) or 0
        local to = hops > limit and far or near
        to[#to + 1] = e
    end
    for _, e in ipairs(far) do near[#near + 1] = e end
    return near
end

-- Zones you have quested in, plus the one you stand in: { area, lo, hi, done }, lowest
-- first. Runs inside the planner coroutine.
function Co.History(level, here)
    local seen = {}
    local ids = {}
    for id in pairs(ns.State.completed) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        local idx = ns.Data.index[id]
        if idx then
            local ok, rec = U.Try(ns.Data.Get, id)
            local area = ok and rec and rec.start and rec.start.area or (idx.zone and idx.zone > 0 and idx.zone) or nil
            -- Quests given in many places (Camping 101) are listed under one of them only,
            -- which can be a zone you have never been able to enter.
            if area and not Co.OffLimits(area) then
                local z = seen[area] or { area = area, done = 0, sum = 0, n = 0 }
                seen[area] = z
                z.done = z.done + 1
                local ql = ok and rec and rec.level
                if ql and ql > 0 then z.sum, z.n = z.sum + ql, z.n + 1 end
            end
        end
        U.Yield()
    end
    local out = {}
    for area, z in pairs(seen) do if z.done >= Co.HISTORY_QUESTS then out[#out + 1] = z end end
    if #out == 0 then return out end
    if here and not (seen[here] and seen[here].done >= Co.HISTORY_QUESTS) then
        out[#out + 1] = seen[here] or { area = here, done = 0, sum = 0, n = 0 }
    end
    for _, z in ipairs(out) do
        z.lo, z.hi = zoneLevels(z.area, z.n > 0 and math.floor(z.sum / z.n + 0.5) or level)
    end
    table.sort(out, lowestFirst)
    return out
end

local function catching()
    return Co.On() and Co.Order() == "history" and ns.char.completionist.catchup or nil
end

-- Fill the list once per start of the mode. True when it changed where the route goes.
function Co.StartCatchUp(level, here)
    local c = store()
    if c.catchup or Co.Order() ~= "history" then return false end
    -- Nothing completed: a new character, or the game has not sent the list yet.
    if next(ns.State.completed) == nil then return false end
    local history = Co.History(level, here)
    c.catchup = { queue = {} }
    -- Only the zone you are in anyway: nothing to catch up on.
    if #history == 0 or (#history == 1 and history[1].area == (c.area or here)) then return false end
    local names = {}
    for i, z in ipairs(history) do
        c.catchup.queue[i] = z.area
        -- Been there, so its map counts, and it is a zone to come back to.
        c.visited[z.area] = true
        names[i] = ns.Cleanup.Name(z.area)
    end
    c.area = nil
    ns.Print("Catching up on the zones you have quested in, lowest level first: " .. table.concat(names, ", ") .. ".")
    return true
end

-- Zones still to catch up on, in order. With an overview, those with nothing to do now
-- drop out for good; what waits there is picked up by the normal returns.
function Co.CatchUp(overview, from, level)
    local cu = catching()
    if not cu then return {} end
    if not overview then return cu.queue end
    local keep, list = {}, {}
    for _, area in ipairs(cu.queue) do
        local z = overview.zones[area]
        local safe = level >= (ns.State.maxLevel or 60) or not Co.EnemyHome(area)
        if safe and z and (z.now > 0 or z.areas > 0) then
            keep[#keep + 1] = area
            list[#list + 1] = { area = area, back = true }
        end
    end
    cu.queue = keep
    return nearFirst(list, overview, from, level)
end

-- By level: every zone under your level with something to do now, lowest first. A zone
-- you have finished once waits until going back is worth the trip.
function Co.ByLevel(overview, from, level)
    if Co.Order() ~= "level" or not overview then return {} end
    local visited, list = store().visited, {}
    for area, z in pairs(overview.zones) do
        local safe = level >= (ns.State.maxLevel or 60) or not Co.EnemyHome(area)
        local due = z.areas > 0 or z.now > 0 and (not visited[area] or Co.WorthReturn(z, level))
        if safe and due then
            local sum, n = 0, 0
            for _, id in ipairs(z.quests) do
                local rec = ns.Data.Get(id)
                if rec and rec.level and rec.level > 0 then sum, n = sum + rec.level, n + 1 end
            end
            local lo, hi = zoneLevels(area, n > 0 and math.floor(sum / n + 0.5) or level)
            if lo <= level then list[#list + 1] = { area = area, lo = lo, hi = hi, back = visited[area] and true or false } end
        end
    end
    table.sort(list, lowestFirst)
    return nearFirst(list, overview, from, level)
end

-- Zones the chosen order puts first, before Co.Rank decides.
function Co.First(overview, from, level)
    if Co.Order() == "level" then return Co.ByLevel(overview, from, level) end
    return Co.CatchUp(overview, from, level)
end

-- The same as areas, for display: what comes after the current zone.
function Co.Queue()
    if not Co.On() then return {} end
    if Co.Order() ~= "level" then return Co.CatchUp() end
    local out = {}
    for _, z in ipairs(Co.ByLevel(Co.last, ns.Geo.PlayerPoint(), ns.State.level)) do
        if z.area ~= Co.Area() then out[#out + 1] = z.area end
    end
    return out
end

-- Zones left with something waiting: { area, name, now, waiting, opens }, soonest first.
function Co.ComeBack()
    local out = {}
    local current = Co.Area()
    local queued = {}
    for _, area in ipairs(Co.Queue()) do queued[area] = true end
    for area in pairs(store().visited) do
        local z = Co.last and Co.last.zones[area]
        if area ~= current and not queued[area] and not Co.OffLimits(area) and z and (z.now > 0 or z.areas > 0 or z.opens) then
            out[#out + 1] = { area = area, name = ns.Cleanup.Name(area), now = z.now, areas = z.areas,
                              waiting = z.waiting, opens = z.opens }
        end
    end
    table.sort(out, function(a, b)
        local x, y = (a.now + a.areas > 0) and 0 or a.opens or 99, (b.now + b.areas > 0) and 0 or b.opens or 99
        if x ~= y then return x < y end
        return a.name < b.name
    end)
    return out
end

-- The planner moved to another zone (or to none): remember it and say so.
function Co.Enter(area, back)
    local c = store()
    if c.area == area then return end
    local left = c.area
    c.area = area
    if left then
        local z = Co.last and Co.last.zones[left]
        local waits = z and z.opens and string.format(" for now; more opens there at level %d", z.opens) or ""
        ns.Print(ns.Cleanup.Name(left) .. " is done" .. waits .. ".")
    end
    if area then
        c.visited[area] = true
        for i, a in ipairs(c.catchup and c.catchup.queue or {}) do
            if a == area then table.remove(c.catchup.queue, i) break end
        end
        ns.Print((back and "Back to " or "Now finishing ") .. ns.Cleanup.Name(area) .. ".")
    end
end

function Co.Status()
    if not Co.On() then return "Completionist mode is off. /ws completionist on starts it." end
    local area = Co.Area()
    local plan = ns.Planner.plan
    local c = plan and plan.completionist and plan.cleanup
    local text = "Completionist mode: " .. (area and ns.Cleanup.Name(area) or "between zones")
    if c and area then text = text .. string.format(", %d of %d quests done", c.done, c.total) end
    local queue = Co.Queue()
    if #queue > 0 then
        local names = {}
        for i = 1, math.min(#queue, 5) do names[i] = ns.Cleanup.Name(queue[i]) end
        text = text .. ". Next: " .. table.concat(names, ", ") .. (#queue > 5 and ", ..." or "")
    end
    local back = Co.ComeBack()
    if #back > 0 then
        local names = {}
        for i = 1, math.min(#back, 5) do
            local z = back[i]
            names[i] = z.name .. ((z.now + z.areas > 0) and " (ready)" or string.format(" (level %d)", z.opens))
        end
        text = text .. ". To come back to: " .. table.concat(names, ", ") .. (#back > 5 and ", ..." or "")
    end
    return text .. "."
end

ns.loaded.Completionist = true

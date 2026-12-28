-- Planner: builds the route.
--
-- Each quest becomes ordered stops: pick up, objectives, turn in. Picking which
-- quests to do and in what order is a prize-collecting routing problem with
-- precedence rules, which is too slow to solve exactly in the client. We use:
--   1. Rank candidates by standalone XP per minute and keep the best N.
--   2. Insert quests already in the log first (they are free XP from here).
--   3. Cheapest insertion: repeatedly add the quest whose stops add the most
--      value per extra second, respecting pickup < objectives < turn-in and the
--      quest log cap, until the time horizon is full.
--   4. Relocation passes: move single stops to cheaper positions.
-- Everything runs in a frame-budgeted coroutine and reruns on every state change.

local _, ns = ...
if ns.disabled then return end

local Geo, Sc, U = ns.Geo, ns.Score, ns.Util
local P = { plan = nil, pending = false }
ns.Planner = P

local MAX_CANDIDATES = 60   -- best overall, travel from here included
local PER_ZONE = 4          -- plus the best few in every zone, so other zones get a look
local MAIN_SHARE = 0.7      -- main quests mode: share of the planning time main quests may take
local CLUSTER_SHARE = 0.5   -- share of a new zone's other quests credited to the first one placed there

-- The Hearthstone only counts for the first leg, from where you stand.
local function travel(a, b, level)
    return (Geo.TravelTime(a, b, level, a ~= nil and a == P.from))
end

-- Stops for one quest. Objectives without a location fold their work into the turn-in.
local function makeStops(rec, level)
    local stops = {}
    local active = ns.State.active[rec.id]
    -- Dungeon quests: objectives happen inside, so the route only picks them up
    -- (when preparing that dungeon) and hands them in once complete.
    if rec.dungeon then
        if active then
            if not active.complete then return {} end
            local finish = rec.finish or rec.start
            return finish and { { quest = rec.id, kind = "turnin", point = finish, work = 5 } } or {}
        end
        -- Zone cleanup with dungeon quests on: pick them all up; the turn-in joins
        -- the route once the dungeon is done.
        local cl = ns.Filter.cleanup
        if (ns.Dungeons.IsPrepQuest(rec.id) or (cl and cl.dungeon)) and rec.start then
            return { { quest = rec.id, kind = "pickup", point = rec.start, work = 5 } }
        end
        return {}
    end
    local orphanWork = 0
    if not active then
        if rec.start then
            stops[#stops + 1] = { quest = rec.id, kind = "pickup", point = rec.start, work = 5 }
        else
            -- Started by an item in your bags: can be accepted anywhere.
            stops[#stops + 1] = { quest = rec.id, kind = "pickup", anywhere = true, work = 3 }
        end
    end
    if not (active and active.complete) then
        for i, o in ipairs(rec.objectives) do
            local secs, left = Sc.ObjectiveSeconds(rec, i, o, level)
            if secs > 0 then
                if o.point then
                    stops[#stops + 1] = { quest = rec.id, kind = "objective", index = i, point = o.point,
                                          work = secs, left = left, text = o.text, objKind = o.kind,
                                          source = o.source, how = o.how }
                elseif active then
                    -- In your log with no known place to do it: its own step, so the
                    -- route never says "turn in" before it is done.
                    stops[#stops + 1] = { quest = rec.id, kind = "objective", index = i, anywhere = true,
                                          work = secs, left = left, text = o.text, objKind = o.kind, unknown = true }
                else
                    orphanWork = orphanWork + secs
                end
            end
        end
    end
    local finish = rec.finish or rec.start
    if not finish and #stops > 0 then
        -- No known turn-in location; skip the quest rather than route to nowhere.
        return {}
    end
    if finish then
        stops[#stops + 1] = { quest = rec.id, kind = "turnin", point = finish, work = 5 + orphanWork }
    end
    -- Lead-in quests are gone once you take the quest they lead to: accept this one
    -- before its follow-up, and hand a breadcrumb in before its target.
    if stops[1] and stops[1].kind == "pickup" then stops[1].before = rec.next end
    if finish and #stops > 0 then stops[#stops].before = rec.breadcrumbFor end
    return stops
end
P.StopsFor = makeStops

-- Quests' order: must pickup b wait for stop a of another quest?
local function waitsFor(b, a)
    if b.kind ~= "pickup" or a.quest == b.quest then return false end
    return a.before == b.quest or (a.kind == "turnin" and b.after ~= nil and b.after[a.quest] == true)
end

-- "Anywhere" stops (using a quest item) cost no travel and leave you where you were.
local function routeTime(route, from, level)
    local t, pos = 0, from
    for i = 1, #route do
        local st = route[i]
        if st.anywhere then
            t = t + st.work
        else
            t = t + travel(pos, st.point, level) + st.work
            pos = st.point
        end
    end
    return t
end

-- Expected seconds for each step (travel to it plus its work), for accuracy tracking.
local function setEtas(route, from, level)
    local pos = from
    for _, st in ipairs(route) do
        local t = st.work
        if not st.anywhere then
            t = t + travel(pos, st.point, level)
            pos = st.point
        end
        st.eta = t
    end
end

local function pointBefore(route, pos, from)
    for j = pos - 1, 1, -1 do
        if not route[j].anywhere then return route[j].point end
    end
    return from
end

local function pointAt(route, pos)
    for j = pos, #route do
        if not route[j].anywhere then return route[j].point end
    end
    return nil
end

-- Max concurrent quests in the log along the route must stay under the cap.
local function logFits(route, cap)
    local open = ns.State.activeCount
    for i = 1, #route do
        local s = route[i]
        if s.kind == "pickup" then
            open = open + 1
            if open > cap then return false end
        elseif s.kind == "turnin" then
            open = open - 1
        end
    end
    return true
end

-- Cost of inserting stop between route[pos-1] and route[pos].
local function insertDelta(route, pos, stop, from, level)
    if stop.anywhere then return stop.work end
    local prev = pointBefore(route, pos, from)
    local nxt = pointAt(route, pos)
    local d = travel(prev, stop.point, level) + stop.work
    if nxt then d = d + travel(stop.point, nxt, level) - travel(prev, nxt, level) end
    return d
end

local function posOf(route, quest, kind)
    for i = 1, #route do
        local st = route[i]
        if st.quest == quest and st.kind == kind then return i end
    end
    return nil
end

-- Earliest legal slot for a pickup that must follow other quests' stops.
local function afterPos(route, stop)
    if stop and stop.kind == "pickup" then
        for i = #route, 1, -1 do if waitsFor(stop, route[i]) then return i + 1 end end
    end
    return 1
end

-- Insert all of a quest's stops greedily in order. Returns new route and added time.
local function tryInsert(route, stops, from, level)
    local r = {}
    for i = 1, #route do r[i] = route[i] end
    local minPos = afterPos(r, stops[1])
    local added = 0
    -- A lead-in goes ahead of the quest it leads to, with all stops up to that one.
    local lead, limit = 0, nil
    for i, stop in ipairs(stops) do
        local p = stop.before and posOf(r, stop.before, "pickup")
        if p then lead, limit = i, math.min(limit or p, p) end
    end
    for i, stop in ipairs(stops) do
        local bestPos, bestD = nil, math.huge
        -- Each stop placed before the limit moves it back by one.
        for pos = minPos, i <= lead and math.max(minPos, limit + i - 1) or #r + 1 do
            local d = insertDelta(r, pos, stop, from, level)
            if d < bestD then bestPos, bestD = pos, d end
        end
        table.insert(r, bestPos, stop)
        added = added + bestD
        minPos = bestPos + 1
    end
    return r, added
end

-- Allowed insert positions for route[i] once it has been removed, given its
-- quest's other stops. Must be called before the removal.
local function bounds(route, i)
    local stop = route[i]
    local q = stop.quest
    local lo, hi = 1, #route
    for j = i - 1, 1, -1 do if route[j].quest == q then lo = j + 1 break end end
    for j = i + 1, #route do if route[j].quest == q then hi = j - 1 break end end
    -- Cross-quest order: a follow-up's pickup stays after its prerequisite's turn-in.
    if stop.kind == "pickup" then
        for j = i - 1, lo, -1 do if waitsFor(stop, route[j]) then lo = j + 1 break end end
    end
    if stop.kind == "turnin" or stop.before then
        for j = i + 1, hi do if waitsFor(route[j], stop) then hi = j - 1 break end end
    end
    return lo, hi
end

local function relocate(route, from, level, cap)
    local improved = true
    local passes = 0
    while improved and passes < 3 do
        improved = false
        passes = passes + 1
        local base = routeTime(route, from, level)
        for i = 1, #route do
            local lo, hi = bounds(route, i)
            local stop = table.remove(route, i)
            local bestPos, bestT = i, base
            -- bounds() was computed before removal; its hi is already the last legal slot.
            for pos = lo, hi do
                table.insert(route, pos, stop)
                if logFits(route, cap) then
                    local t = routeTime(route, from, level)
                    if t < bestT - 1 then bestPos, bestT = pos, t end
                end
                table.remove(route, pos)
                U.Yield()
            end
            table.insert(route, bestPos, stop)
            if bestPos ~= i then improved = true; base = bestT end
        end
    end
    return route
end

-- Hubs ------------------------------------------------------------------------------
-- Accepts, turn-ins and errands close together are walked in the shortest order, from
-- where you come in towards where you go next, and quest givers you are next to anyway
-- are not left for a later trip. Runs on every plan, also when the order is kept: new
-- quests from a turn-in would otherwise just be squeezed into the old order.
P.HUB_YARDS = 250        -- stops this close to each other belong together
P.HUB_JOIN_YARDS = 120   -- a later stop this close to the hub can join it
local HUB_GAIN = 10      -- yards a new order must save, so ties do not reshuffle the route
local HUB_JOIN_SECONDS = 6 -- what taking a later stop along may cost
local HUB_KINDS = { pickup = true, turnin = true, vendor = true, shop = true, train = true }

local function hubStop(st)
    if not HUB_KINDS[st.kind] or st.anywhere or not st.point or ns.Services.LeadsRoute(st) then return false end
    local q = st.quest
    -- Timed quests keep the place P.GroupTimed gives them.
    return not (q and q > 0 and (ns.State.timers[q] or ns.State.IsTimed(q)))
end

-- Must a stay ahead of b?
local function comesFirst(a, b)
    if a.quest == b.quest and a.quest and a.quest > 0 then return true end
    return waitsFor(b, a)
end

-- Shortest order for the stops, from the entry point to the exit point (either may be
-- nil), keeping every accept and turn-in that depends on another behind it.
local function shortestOrder(stops, entry, exit)
    local n = #stops
    local function gap(a, b) return a and b and a.c == b.c and Geo.Distance(a, b) or 0 end
    local dist, into, out, pairsFirst = {}, {}, {}, {}
    for i = 1, n do
        dist[i], into[i], out[i] = {}, gap(entry, stops[i].point), gap(stops[i].point, exit)
        for j = 1, n do
            dist[i][j] = gap(stops[i].point, stops[j].point)
            if i < j and comesFirst(stops[i], stops[j]) then pairsFirst[#pairsFirst + 1] = { i, j } end
        end
    end
    local function length(o)
        local t = into[o[1]] + out[o[n]]
        for i = 2, n do t = t + dist[o[i - 1]][o[i]] end
        return t
    end
    local at = {}
    local function legal(o)
        for i = 1, n do at[o[i]] = i end
        for _, p in ipairs(pairsFirst) do if at[p[1]] > at[p[2]] then return false end end
        return true
    end
    local function improve(o)
        local best, guard, better = length(o), 0, true
        while better and guard < 40 do
            better, guard = false, guard + 1
            for i = 1, n do
                for k = i, n do
                    -- Turn a stretch around.
                    if k > i then
                        local c = {}
                        for j = 1, n do c[j] = (j >= i and j <= k) and o[i + k - j] or o[j] end
                        local l = length(c)
                        if l < best - 0.01 and legal(c) then o, best, better = c, l, true end
                    end
                    -- Move a stretch of up to three stops somewhere else.
                    if k - i < 3 then
                        for to = 0, n - (k - i + 1) do
                            local c = {}
                            for j = 1, n do if j < i or j > k then c[#c + 1] = o[j] end end
                            for j = i, k do table.insert(c, to + j - i + 1, o[j]) end
                            local l = length(c)
                            if l < best - 0.01 and legal(c) then o, best, better = c, l, true end
                        end
                    end
                end
                U.Yield()
            end
        end
        return o, best
    end
    local given = {}
    for i = 1, n do given[i] = i end
    local was = length(given)
    -- A second try from "always the nearest one next".
    local near, used, cur = {}, {}, nil
    for _ = 1, n do
        local pick, pd
        for i = 1, n do
            local open = not used[i]
            for _, p in ipairs(pairsFirst) do if open and p[2] == i and not used[p[1]] then open = false end end
            local d = open and (cur and dist[cur][i] or into[i])
            if open and (not pd or d < pd) then pick, pd = i, d end
        end
        used[pick], cur = true, pick
        near[#near + 1] = pick
    end
    local a, la = improve(given)
    local b, lb = improve(near)
    if lb < la - 0.01 then a, la = b, lb end
    if la > was - HUB_GAIN then return nil end
    local ordered = {}
    for i = 1, n do ordered[i] = stops[a[i]] end
    return ordered
end

-- Tidy every hub along the route, in place. Returns whether anything moved.
function P.TidyHubs(steps, from, level, cap)
    local changed = false
    cap = cap or ns.State.logCap or ns.profile.maxQuestLog
    local i = 1
    while i <= #steps do
        local last = i
        if hubStop(steps[i]) then
            local function close(st, yards)
                for k = i, last do if Geo.Distance(steps[k].point, st.point) <= yards then return true end end
                return false
            end
            while steps[last + 1] and hubStop(steps[last + 1]) and close(steps[last + 1], P.HUB_YARDS) do last = last + 1 end
            -- Later accepts and turn-ins right here that nothing in between holds up.
            local j = last + 1
            while j <= #steps do
                local st = steps[j]
                if (st.kind == "pickup" or st.kind == "turnin") and hubStop(st) and close(st, P.HUB_JOIN_YARDS) then
                    local lo, free = i, true
                    for k = i, j - 1 do
                        if comesFirst(steps[k], st) then
                            if k > last then free = false break end
                            lo = k + 1
                        end
                    end
                    if free then
                        table.remove(steps, j)
                        local saved = insertDelta(steps, j, st, from, level)
                        local pos, cost
                        for k = lo, last + 1 do
                            local d = insertDelta(steps, k, st, from, level)
                            if not cost or d < cost then pos, cost = k, d end
                        end
                        table.insert(steps, pos, st)
                        if cost <= saved + HUB_JOIN_SECONDS and logFits(steps, cap) then
                            last, changed = last + 1, true
                        else
                            table.remove(steps, pos)
                            table.insert(steps, j, st)
                        end
                    end
                end
                j = j + 1
                U.Yield()
            end
            if last > i then
                local stops = {}
                for k = i, last do stops[#stops + 1] = steps[k] end
                local ordered = shortestOrder(stops, pointBefore(steps, i, from), pointAt(steps, last + 1))
                if ordered then
                    for k = i, last do steps[k] = ordered[k - i + 1] end
                    if logFits(steps, cap) then
                        changed = true
                    else
                        for k = i, last do steps[k] = stops[k - i + 1] end
                    end
                end
            end
        end
        i = last + 1
    end
    return changed
end

-- A failure here never costs the route.
local function tidy(steps, from, level, cap)
    local copy = {}
    for i = 1, #steps do copy[i] = steps[i] end
    local ok, changed = U.Try(P.TidyHubs, copy, from, level, cap)
    if not ok then ns.ReportError("hub order", changed) return false end
    if changed then for i = 1, #copy do steps[i] = copy[i] end end
    return changed
end

-- Dangerous walks cost extra while a route is put together (Threat.lua). The times shown
-- are the real ones, without that.
local function realTimes(plan)
    local Th = ns.Threat
    if not plan or not plan.steps or not Th or not Th.Active() then return plan end
    local level = ns.State.level
    local feared = routeTime(plan.steps, P.from, level)
    Th.plain = true
    local ok, err = pcall(function()
        plan.seconds = math.max(0, plan.seconds - (feared - routeTime(plan.steps, P.from, level)))
        if plan.steps[1] and plan.steps[1].eta then setEtas(plan.steps, P.from, level) end
    end)
    Th.plain = false
    if not ok then ns.ReportError("route times", err) end
    return plan
end

function P.Build(opts) return realTimes(P.BuildRoute(opts)) end

-- opts.keep: keep the current route's order and only add or drop quests, so the
-- route does not reshuffle while you play. A full rebuild happens for settings,
-- skips and /ws replan.
function P.BuildRoute(opts)
    opts = opts or {}
    -- opts.style: a trial route in that mode, for P.Compare. It ignores whatever you
    -- picked by hand and the current route, and leaves both alone.
    local style = opts.style
    if P.turnIn and not style then return P.BuildTurnIn() end
    ns.Filter.cleanup = nil
    -- Following a party member's route; with nothing in it for you, your own goes on.
    local shared = not style and ns.Party and ns.Party.Route()
    if shared then
        local plan = P.BuildShared(shared)
        if plan then return plan end
    end
    if not style then
        if ns.Farm and ns.Farm.Active() then
            local plan = P.BuildFarm()
            if plan then return plan end
        end
        if ns.Taming and ns.char.taming then
            local plan = P.BuildTaming()
            if plan then return plan end
        end
        if ns.Explore and ns.Explore.Zone() then return P.BuildExplore() end
        if ns.Cleanup and ns.Cleanup.Area() then return P.BuildCleanup() end
        if ns.Completionist and ns.Completionist.Active() then return P.BuildCompletionist(opts) end
        P.fresh = nil
    end
    local S = ns.State
    local level = S.level
    local from = Geo.PlayerPoint()
    P.from = from
    local horizon = ns.profile.horizonMinutes * 60
    -- An evening that ends: only what still fits, less a few minutes to the inn.
    local ending = not style and ns.Session.Left() or nil
    if ending then horizon = math.max(0, ending - 180) end
    if ns.Services then ns.Services.visitedMerchant = false end
    -- Class training first (opted in): the trainer is the first stop, so everything
    -- after it is chosen and ordered from the trainer, not from where you stand.
    local trainStep
    if ns.profile.trainFirst then
        local okTrain, step = U.Try(ns.Services.TrainStep, from, level)
        if okTrain then trainStep = step else ns.ReportError("class training", step) end
    end
    local start = trainStep and trainStep.point or from
    -- A session length covers the trip to the trainer too.
    if trainStep and ending then
        horizon = math.max(0, horizon - routeTime({ trainStep }, from, level))
    end
    local cap = S.logCap or ns.profile.maxQuestLog
    local previous = {}
    if P.plan and not P.forget and not style then for id in pairs(P.plan.quests) do previous[id] = true end end
    if not style then P.forget = nil end

    -- Main quests mode: which quests are main has to be known before picking.
    local Mq = ns.Main and ns.Main.Active() and ns.Main or nil
    if style then Mq = style == "main" and ns.Main or nil end
    if Mq then Mq.Prepare() end

    local F = ns.Filter
    wipe(F.assumeDone)
    local candidates = F.Candidates(level)

    -- Standalone XP per second, used to keep the search small.
    local function score(rec, after)
        local stops = makeStops(rec, level)
        if #stops == 0 then return nil end
        if after and stops[1].kind == "pickup" then stops[1].after = after end
        local t = routeTime(stops, start, level) + 1
        local value, rest = Sc.Value(rec, level)
        if previous[rec.id] then value = value * ns.profile.stickiness end
        local work = 0
        for _, st in ipairs(stops) do work = work + st.work end
        local first = stops[1].point or (stops[2] and stops[2].point)
        if Mq then value = value * Mq.Lean(rec.id, first and first.area) end
        if ns.Party then value = value * ns.Party.Factor(rec.id) end
        return { rec = rec, stops = stops, value = value, rest = rest, rate = value / t, active = S.active[rec.id] ~= nil,
                 localRate = value / (work + 60), area = first and first.area }
    end
    local scored = {}
    for _, rec in ipairs(candidates) do
        local okCall, c = U.Try(score, rec)
        if not okCall then
            if not F.badQuests[rec.id] then
                F.badQuests[rec.id] = tostring(c)
                ns.ReportError("scoring quest " .. rec.id, c)
            end
        elseif c then
            scored[#scored + 1] = c
        end
        U.Yield()
    end
    table.sort(scored, function(a, b)
        if a.active ~= b.active then return a.active end
        return a.rate > b.rate
    end)

    -- What is on offer, zone by zone, for picking a focus (before any focus).
    local available = {}
    do
        local byArea = {}
        for _, c in ipairs(scored) do
            if not c.active and c.area then
                local z = byArea[c.area]
                if not z then
                    z = { area = c.area, count = 0, xp = 0, quests = {} }
                    byArea[c.area] = z
                    available[#available + 1] = z
                end
                z.count = z.count + 1
                z.xp = z.xp + Sc.XP(c.rec, level)
                z.quests[#z.quests + 1] = c.rec.id
            end
        end
        table.sort(available, function(a, b) return a.xp > b.xp end)
    end

    -- Focus: plan around one zone (and one quest in it) for a change of pace.
    -- Quests elsewhere, even ones in your log, wait until the focus is cleared.
    local focus = not style and ns.char.focus or nil
    local function inFocus(c)
        if not focus or not focus.area then return true end
        if focus.quest == c.rec.id or c.area == focus.area then return true end
        for _, st in ipairs(c.stops or {}) do
            if st.point and st.point.area == focus.area then return true end
        end
        return false
    end
    -- Hardcore: a quest several zones away is a long, risky trip; grinding near
    -- where you are is the safer way to the level. Quests in your log stay.
    local farCount, farExample = 0, nil
    local function nearEnough(c)
        if not P.TooFar(c, start, level) then return true end
        farCount = farCount + 1
        farExample = farExample or c.rec
        return false
    end
    local function allowed(c)
        if Mq and not c.active and Mq.TooEarly(c.rec.id, level) then return false end
        return inFocus(c) and nearEnough(c)
    end
    do
        local kept = {}
        for _, c in ipairs(scored) do if allowed(c) then kept[#kept + 1] = c end end
        scored = kept
    end

    local route, total, chosen = {}, 0, {}
    local pool, inPool = {}, {}

    -- Placing a quest in the route can unlock its follow-ups. Treat it as done,
    -- re-check the quests it unlocks, and add any that now pass to the pool with
    -- an ordering constraint: their pickup comes after this quest's turn-in.
    local function unlockFrom(id)
        F.assumeDone[id] = true
        local idx = ns.Data.unlocks[id] or {}
        local rec = ns.Data.Get(id)
        local ids = {}
        for _, b in ipairs(idx) do ids[#ids + 1] = b end
        if rec and rec.next then ids[#ids + 1] = rec.next end
        for _, b in ipairs(rec and rec.children or {}) do ids[#ids + 1] = b end
        for _, b in ipairs(ids) do
            if not chosen[b] and not inPool[b] and not S.active[b] then
                local ok, _, brec = F.Check(b, level)
                if ok then
                    local after = {}
                    local function need(list)
                        for _, pre in ipairs(list or {}) do
                            pre = math.abs(pre)
                            if F.assumeDone[pre] and not S.completed[pre] then after[pre] = true end
                        end
                    end
                    need(brec.preSingle)
                    need(brec.preGroup)
                    if rec and rec.next == b then after[id] = true end
                    local c = score(brec, next(after) and after or nil)
                    if c and allowed(c) then
                        pool[#pool + 1] = c
                        inPool[b] = true
                    end
                end
            end
        end
    end

    local byId = {}
    for _, c in ipairs(scored) do byId[c.rec.id] = c end

    -- Prerequisite chains: a good quest blocked only by out-levelled prerequisites
    -- becomes one bundle (prerequisites first, in order), ranked on the value of
    -- all its quests against the time all of them take.
    local bundles = {}
    if ns.profile.prereqChains then
        for id, idx in pairs(ns.Data.index) do
            if not byId[id] and F.Prefilter(id, idx, level) then
                local okC, ok, why = U.Try(F.Check, id, level)
                if okC and not ok and (why == "prerequisite" or why == "prerequisites") then
                    local okP, chain = U.Try(F.PrereqChain, id, level, ns.profile.prereqDepth)
                    -- Only chains that need an out-levelled quest. Chains of quests at
                    -- your level are already handled by normal chain unlocks.
                    local needsGrey = false
                    for _, q in ipairs(okP and chain or {}) do
                        local qi = ns.Data.index[q]
                        if qi and qi.level and ns.State.IsTrivial(qi.level, level) then needsGrey = true end
                    end
                    if okP and chain and needsGrey then
                        local rootRec = ns.Data.Get(id)
                        local members, entries, stops, value = {}, {}, {}, 0
                        local prev
                        local okB = true
                        for k = 1, #chain + 1 do
                            local q = chain[k] or id
                            local rec = ns.Data.Get(q)
                            local mstops = rec and makeStops(rec, level) or {}
                            if #mstops == 0 or mstops[1].kind ~= "pickup" then okB = false break end
                            if prev then mstops[1].after = { [prev] = true } end
                            if q ~= id then
                                mstops[1].unlocks = rootRec.name
                                mstops[1].chainPos, mstops[1].chainLen = k, #chain + 1
                            end
                            for _, st in ipairs(mstops) do stops[#stops + 1] = st end
                            local v = Sc.Value(rec, level)
                            value = value + v
                            members[#members + 1] = q
                            entries[q] = { rec = rec, stops = mstops, value = v }
                            prev = q
                        end
                        if okB then
                            if previous[id] then value = value * ns.profile.stickiness end
                            local t = routeTime(stops, start, level) + 1
                            local work = 0
                            for _, st in ipairs(stops) do work = work + st.work end
                            bundles[#bundles + 1] = { rec = rootRec, stops = stops, value = value, rate = value / t,
                                members = members, entries = entries, localRate = value / (work + 60),
                                area = stops[1].point and stops[1].point.area }
                        end
                    end
                end
            end
            U.Yield()
        end
        table.sort(bundles, function(a, b) return a.rate > b.rate end)
        for i = #bundles, (ns.profile.maxPrereqBundles or 30) + 1, -1 do bundles[i] = nil end
        -- Members can be kept in a stable route like any quest.
        for _, b in ipairs(bundles) do
            for q, e in pairs(b.entries) do if not byId[q] then byId[q] = e end end
        end
    end

    -- Stable routing: lay the previous route's remaining steps back down in the
    -- same order, for every quest that is still doable. New quests are added
    -- around them below.
    -- When training comes due (or the trainer changes), the old order no longer fits.
    local trainer = trainStep and trainStep.point.npc
    local keepSteps = opts.keep and P.plan and P.plan.steps
    if trainer and P.plan and P.plan.trainer ~= trainer then keepSteps = nil end
    if keepSteps and #keepSteps > 0 then
        local placed = {}
        for _, old in ipairs(keepSteps) do
            local c = byId[old.quest]
            if c then
                for _, st in ipairs(c.stops) do
                    if not placed[st] and st.kind == old.kind and (st.kind ~= "objective" or st.index == old.index) then
                        placed[st] = true
                        route[#route + 1] = st
                        chosen[c.rec.id] = c
                        break
                    end
                end
            end
        end
        -- A kept quest with a stop that did not fit the old order is planned again from scratch.
        for id, c in pairs(chosen) do
            local complete = true
            for _, st in ipairs(c.stops) do if not placed[st] then complete = false end end
            if not complete then
                chosen[id] = nil
                for i = #route, 1, -1 do if route[i].quest == id then table.remove(route, i) end end
            end
        end
        if not logFits(route, cap) or (ending and routeTime(route, start, level) > horizon * 1.1) then
            route, chosen = {}, {}
        end
    end

    -- Active quests first: their pickup cost is already paid. Wherever they are,
    -- they go in the route. With a session ending they have to fit in it like the rest.
    for _, c in ipairs(scored) do
        if chosen[c.rec.id] then
            -- already placed from the kept route
        elseif c.active and not ending then
            route = tryInsert(route, c.stops, start, level)
            chosen[c.rec.id] = c
        elseif c.active or #pool < MAX_CANDIDATES or (Mq and Mq.Is(c.rec.id)) then
            pool[#pool + 1] = c
            inPool[c.rec.id] = true
        end
        U.Yield()
    end
    -- Quests are not limited to your zone. Add the best few from every other zone,
    -- ranked without travel, so a strong zone elsewhere can win once travel is counted.
    local byZone = {}
    for _, c in ipairs(scored) do
        if not c.active and not inPool[c.rec.id] and c.area then
            byZone[c.area] = byZone[c.area] or {}
            table.insert(byZone[c.area], c)
        end
    end
    for _, list in pairs(byZone) do
        table.sort(list, function(a, b) return a.localRate > b.localRate end)
        for i = 1, math.min(PER_ZONE, #list) do
            pool[#pool + 1] = list[i]
            inPool[list[i].rec.id] = true
        end
    end

    for _, b in ipairs(bundles) do if allowed(b) then pool[#pool + 1] = b end end
    local nChainsChosen = 0
    -- "Prefer" ranks a chain as if it paid off half again, so good chains nearby
    -- make the route even when slightly slower than other quests.
    local chainBoost = ns.profile.prereqMode == "worth" and 1 or (ns.profile.prereqBoost or 1.5)

    -- Going to a new zone costs travel once, then the quests there are cheap. When
    -- scoring the first quest in a zone the route has not visited, credit it with a
    -- share of the other pool quests waiting there.
    local function areasInRoute()
        local seen = {}
        for _, st in ipairs(route) do if st.point and st.point.area then seen[st.point.area] = true end end
        return seen
    end
    local function clusterBonus(c, visited)
        if not c.area or visited[c.area] then return 0 end
        local values = {}
        for _, o in ipairs(pool) do
            if o ~= c and o.area == c.area and not chosen[o.rec.id] then values[#values + 1] = o.value end
        end
        table.sort(values, function(a, b) return a > b end)
        local sum = 0
        for i = 1, math.min(3, #values) do sum = sum + values[i] end
        return sum * CLUSTER_SHARE
    end
    total = routeTime(route, start, level)
    for id in pairs(chosen) do unlockFrom(id) end

    -- Quests that only one of can be done (breadcrumbs from several givers).
    local function altChosen(id)
        local okX, alts = pcall(ns.LibQuestieDB.Quest.exclusiveTo, id)
        for _, a in ipairs(okX and alts or {}) do if chosen[a] then return true end end
        -- Holiday quests the data lists twice under one name: route only one.
        if ns.Holiday and ns.Holiday.EventOf(id) then
            local rec = ns.Data.Get(id)
            for other in pairs(chosen) do
                if other ~= id and ns.Holiday.EventOf(other) then
                    local o = ns.Data.Get(other)
                    if o and rec and o.name == rec.name then return true end
                end
            end
        end
        return false
    end

    -- Class chain focus: every class quest you can do goes in, whatever the travel,
    -- and the follow-ups it opens join in the next round. They move to the front
    -- once the route is built (P.FocusClass).
    -- Not on an evening that ends: there they have to fit like the rest.
    local classSeconds = 0
    if not ending then
        local before = total
        for _ = 1, 6 do
            local added = false
            for _, c in ipairs(pool) do
                if P.IsFocus(c.rec) and not c.members and not chosen[c.rec.id] and not altChosen(c.rec.id) then
                    local r = tryInsert(route, c.stops, start, level)
                    if logFits(r, cap) then
                        route = r
                        chosen[c.rec.id] = c
                        unlockFrom(c.rec.id)
                        added = true
                    end
                end
                U.Yield()
            end
            if not added then break end
        end
        total = routeTime(route, start, level)
        -- The chain's time does not eat into the leveling route's time budget.
        classSeconds = math.max(0, total - before)
    end

    -- Keep adding the quest with the most value per extra second, up to a time limit.
    -- only: which quests may be added. detour: the most extra travel one may cost.
    -- floor: the least value per second one must bring.
    local restedXP = Sc.Rested()
    local function fill(limit, only, detour, floor)
        while true do
            local best, bestRate, bestRoute
            -- Rested XP the quests in the route leave over: a kill quest is only worth
            -- double for as far as it goes, so deliveries win once it is spent.
            local restLeft = restedXP
            if restedXP > 0 then
                for _, c in pairs(chosen) do restLeft = restLeft - (c.rest and c.rest.kills or 0) end
                restLeft = math.max(0, restLeft)
            end
            local visited = areasInRoute()
            for _, c in ipairs(pool) do
                local blocked = (only and not only(c)) or chosen[c.rec.id] ~= nil or altChosen(c.rec.id)
                for _, m in ipairs(c.members or {}) do if chosen[m] then blocked = true end end
                if not blocked then
                    local r, added = tryInsert(route, c.stops, start, level)
                    local near = true
                    if detour then
                        local work = 0
                        for _, st in ipairs(c.stops) do work = work + (st.work or 0) end
                        near = added - work <= detour
                    end
                    if near and (total + added <= limit + classSeconds or (#route == 0 and not only and not ending)) and logFits(r, cap) then
                        local value = c.value
                        if c.rest and c.rest.xp > restLeft then value = value * (1 - c.rest.share * (1 - restLeft / c.rest.xp)) end
                        if c.members then value = value * chainBoost end
                        local rate = (value + clusterBonus(c, visited)) / math.max(added, 1)
                        if rate > (bestRate or floor or 0) then best, bestRate, bestRoute = c, rate, r end
                    end
                end
                U.Yield()
            end
            if not best then break end
            route = bestRoute
            total = routeTime(route, start, level)
            if best.members then
                nChainsChosen = nChainsChosen + 1
                for _, m in ipairs(best.members) do
                    chosen[m] = best.entries[m]
                    unlockFrom(m)
                end
            else
                chosen[best.rec.id] = best
                unlockFrom(best.rec.id)
            end
        end
    end
    local mainShort = false
    if Mq then
        -- Main quests set the route and leave room for what lies along it. Then side
        -- quests near that route. Too few of either (you are too low for the next
        -- main quest): any quest at your level fills the rest, unless it is so far away
        -- that grinding here is clearly better. Then a grind step closes the route.
        fill(keepSteps and horizon or horizon * MAIN_SHARE, function(c) return Mq.Is(c.rec.id) end)
        if #route > 0 then fill(horizon, nil, (ns.profile.mainDetourMinutes or 3) * 60) end
        if total < horizon * 0.5 then fill(horizon, nil, nil, Mq.GrindRate(level) * 0.5) end
        mainShort = total < horizon * 0.5
    else
        fill(horizon)
    end
    wipe(F.assumeDone)

    if not keepSteps then route = relocate(route, start, level, cap) end

    -- Stops besides quests: dungeon entrance, training, vendor, end of session.
    for i = #route, 1, -1 do
        if route[i].quest and route[i].quest < 0 then table.remove(route, i) end
    end
    local questSteps = #route
    -- Extras never cost you the quest route: a failure here is reported and skipped.
    local okEntrance, entrance = U.Try(ns.Dungeons.EntranceStep)
    if okEntrance and entrance then route[#route + 1] = entrance end
    P.open = scored
    local okSvc, withServices = U.Try(ns.Services.Add, route, start, level, function(r, stops) return tryInsert(r, stops, start, level) end)
    if okSvc then route = withServices else ns.ReportError("extra stops", withServices) end
    -- Legacy exploration objectives nearby, when they add little time.
    if ns.Legacy then
        local limit = ns.profile.legacyDetourSeconds or 90
        local okL, stops = U.Try(ns.Legacy.NearbyStops, level)
        for _, stop in ipairs(okL and stops or {}) do
            local have = false
            for _, st in ipairs(route) do if stop.map and st.kind == "explore" and st.key == stop.key then have = true end end
            local r, added = tryInsert(route, { stop }, start, level)
            if added <= limit and not have then route = r end
        end
    end
    if trainStep then table.insert(route, 1, trainStep) end
    total = routeTime(route, from, level)

    setEtas(route, from, level)

    local xp, quests = 0, {}
    for id, c in pairs(chosen) do
        quests[id] = true
        xp = xp + Sc.XP(c.rec, level)
    end

    local plan = { steps = route, quests = quests, seconds = total, xp = xp, level = level,
                   candidates = #candidates, builtAt = time(),
                   prereqChains = #bundles, prereqChosen = nChainsChosen, available = available,
                   tooFar = farCount > 0 and { count = farCount, example = farExample and farExample.name } or nil }
    if Mq then
        plan.main = { main = 0, side = 0 }
        for id in pairs(quests) do
            local k = Mq.Is(id) and "main" or "side"
            plan.main[k] = plan.main[k] + 1
        end
    end
    if focus and focus.area then
        plan.focus = focus
        -- Nothing left in the focus zone at your level: back to normal planning.
        local any = false
        for _, st in ipairs(route) do if st.quest and st.quest > 0 then any = true break end end
        if not any then plan.focusEmpty = true end
    end

    local reordered = P.FocusClass(plan.steps)
    if P.GroupTimed(plan.steps) or reordered then plan.seconds = routeTime(plan.steps, from, level) end
    P.DropOrphans(plan.steps)
    if tidy(plan.steps, start, level, cap) then
        plan.seconds = routeTime(plan.steps, from, level)
        setEtas(plan.steps, from, level)
    end
    if trainStep then
        plan.trainer = trainer
        P.TrainFirst(plan.steps)
        plan.seconds = routeTime(plan.steps, from, level)
        setEtas(plan.steps, from, level)
    end
    plan.questSteps = questSteps
    P.AddLevelUp(plan, from, level, cap)
    P.AddFlights(plan, from, level)
    if ending then P.FitSession(plan, from, level, ending, chosen) else P.AddInn(plan, from, level) end
    P.AddPet(plan, start)
    if (questSteps == 0 or mainShort) and not ending then
        -- Nothing doable now, or in main quests mode too little to do. Find the next level where something opens up, and
        -- the best place to grind until then.
        for k = 1, 5 do
            if level + k > (S.maxLevel or 60) then break end
            if #F.Candidates(level + k) > 0 then plan.unlockLevel = level + k break end
        end
        local spotFrom = start
        if questSteps > 0 then
            for _, st in ipairs(plan.steps) do if st.point and st.point.c then spotFrom = st.point end end
        end
        local okSpot, spot = U.Try(ns.Dungeons.GrindSpot, level, spotFrom)
        if not okSpot then ns.ReportError("grind spot", spot) spot = nil end
        if spot then
            local untilLevel = plan.unlockLevel or (level + 1)
            plan.grind = spot
            plan.steps[#plan.steps + 1] = { quest = -5, kind = "grind", point = spot.point, mob = spot.name, work = 0, untilLevel = untilLevel,
                title = "Grind to level " .. untilLevel,
                action = string.format("Kill %s (level %d-%d)", tostring(spot.name), spot.min or 0, spot.max or 0),
                why = plan.tooFar and string.format("Hardcore: the %d quest%s you could do now %s more than %d zones away; grinding here is safer than the trip.",
                    plan.tooFar.count, plan.tooFar.count == 1 and "" or "s", plan.tooFar.count == 1 and "is" or "are", ns.profile.hardcoreMaxZones)
                    or (Mq and "Few quests at your level nearby. Grinding here gets you to the next ones sooner.") or nil }
        end
    end
    return plan
end

-- Where an extra stop costs least in a finished route, and the seconds it adds.
-- Running quest timers and training first keep their place at the front.
-- With `slack`, the first spot that costs at most that much more than the cheapest.
local function cheapestSpot(steps, stop, from, level, slack)
    local first = P.AfterTimers(steps)
    if steps[first] and ns.Services.LeadsRoute(steps[first]) then first = first + 1 end
    local at, cost
    local costs = {}
    for pos = first, #steps + 1 do
        local d = insertDelta(steps, pos, stop, from, level)
        costs[pos] = d
        if not cost or d < cost then at, cost = pos, d end
    end
    if slack and at then
        for pos = first, at do
            if costs[pos] <= cost + slack then return pos, costs[pos] end
        end
    end
    return at, cost
end

-- A session that ends: trims the route to the seconds left. Extra stops that cost the most
-- go first, then the quests that give least for their time. The inn is chosen last.
function P.FitSession(plan, from, level, left, chosen)
    local steps = plan.steps
    for i = #steps, 1, -1 do if steps[i].kind == "rest" then table.remove(steps, i) end end
    local function without(drop)
        local list = {}
        for _, st in ipairs(steps) do if not drop(st) then list[#list + 1] = st end end
        return list
    end
    local function needed(id)
        for _, a in ipairs(steps) do
            if a.quest == id and a.kind == "turnin" then
                for _, b in ipairs(steps) do if b.quest ~= id and waitsFor(b, a) then return true end end
            end
        end
        return false
    end
    local function stop()
        local ok, st = U.Try(ns.Session.Stop, steps, from, level, P.open)
        if not ok then ns.ReportError("end of session", st) return nil, 0 end
        if not st then return nil, 0 end
        return st, insertDelta(steps, #steps + 1, st, from, level)
    end
    local rest, last = stop()
    local total = routeTime(steps, from, level)
    while total + last > left and #steps > 0 do
        local best, bestRate, bestTime, extra
        local seen = {}
        for _, st in ipairs(steps) do
            local q = st.quest
            local optional = q and q < 0 and st.kind ~= "sell"
            if (optional or (q and q > 0 and not extra and not seen[q] and not ns.State.timers[q] and not needed(q))) then
                seen[q] = true
                local list = without(function(x) if optional then return x == st end return x.quest == q end)
                local time = routeTime(list, from, level)
                local saved = total - time
                if optional and saved > 30 then
                    if not extra or saved > bestRate then best, bestRate, bestTime, extra = list, saved, time, true end
                elseif not optional and not extra then
                    local value = chosen[q] and chosen[q].value or 1
                    local rate = saved / math.max(1, value)
                    if saved > 0 and (not best or rate > bestRate) then best, bestRate, bestTime = list, rate, time end
                end
            end
        end
        if not best then break end
        for i = #steps, 1, -1 do steps[i] = nil end
        for i, st in ipairs(best) do steps[i] = st end
        total = bestTime
        rest, last = stop()
        U.Yield()
    end
    if rest then steps[#steps + 1] = rest end
    plan.quests, plan.xp = {}, 0
    for _, st in ipairs(steps) do
        local q = st.quest
        if q and q > 0 and not plan.quests[q] then
            plan.quests[q] = true
            local rec = ns.Data.Get(q)
            if rec then plan.xp = plan.xp + Sc.XP(rec, level) end
        end
    end
    plan.seconds = routeTime(steps, from, level)
    setEtas(steps, from, level)
end

-- When the route levels you up, and a hand-in moved so it happens at a good place (LevelUp.lua).
function P.AddLevelUp(plan, from, level, cap)
    if not ns.LevelUp or #plan.steps == 0 then return end
    local ok, changed = U.Try(ns.LevelUp.Apply, plan.steps, from, level, {
        time = routeTime, delta = insertDelta, bounds = bounds, first = P.AfterTimers(plan.steps),
        fits = function(r) return logFits(r, cap) end })
    if not ok then ns.ReportError("level-up timing", changed) return end
    if changed then
        plan.seconds = routeTime(plan.steps, from, level)
        setEtas(plan.steps, from, level)
    end
end

-- An inn worth setting the Hearthstone at (Hearth.lua).
function P.AddInn(plan, from, level)
    if not ns.Hearth or (plan.questSteps or 0) == 0 then return end
    local steps = plan.steps
    local ok, best = U.Try(ns.Hearth.Suggest, steps, from, level, function(stop, slack) return cheapestSpot(steps, stop, from, level, slack) end)
    if not ok then ns.ReportError("Hearthstone advice", best) return end
    if not best then return end
    table.insert(steps, best.index, best.stop)
    plan.seconds = routeTime(steps, from, level)
    setEtas(steps, from, level)
end

-- Flight masters you do not know, where the finished route passes them. Last, because
-- any later change of order could leave one far off the way.
function P.AddFlights(plan, from, level)
    local steps = plan.steps
    local limit = (ns.profile.flightPathMinutes or 0) * 60
    -- With nothing else to do, a flight master alone is no reason to travel.
    if limit <= 0 or (plan.questSteps or 0) == 0 then return end
    local ok, stops = U.Try(ns.Services.FlightStops, steps, from, level, limit)
    if not ok then ns.ReportError("flight path stops", stops) return end
    local taken = 0
    for _, stop in ipairs(stops) do
        local at, cost = cheapestSpot(steps, stop, from, level)
        if at and cost - stop.work <= limit then
            table.insert(steps, at, stop)
            taken = taken + 1
            if taken == 2 then break end
        end
        U.Yield()
    end
    if taken > 0 then
        plan.seconds = routeTime(steps, from, level)
        setEtas(steps, from, level)
    end
end

-- A hunter pet that fell behind: its grind step goes near the front of the route.
function P.AddPet(plan, start)
    if not ns.Pet then return end
    local okPet, petStep = U.Try(ns.Pet.Step, start, plan.steps)
    if not okPet or not petStep then return end
    -- After any timed quest with its clock running, and training that comes first.
    local at = P.AfterTimers(plan.steps)
    if plan.steps[at] and ns.Services.LeadsRoute(plan.steps[at]) then at = at + 1 end
    table.insert(plan.steps, at, petStep)
    plan.seconds = plan.seconds + petStep.work
    plan.xp = plan.xp + (petStep.playerXP or 0)
    plan.pet = petStep
    plan.petSeconds, plan.petXP = petStep.work, petStep.playerXP or 0
end

local SENTENCE_VERBS = {
    kill = true, slay = true, collect = true, bring = true, escort = true, find = true, use = true,
    destroy = true, investigate = true, defeat = true, protect = true, speak = true, talk = true,
    obtain = true, gather = true, retrieve = true, deliver = true, explore = true, locate = true,
    attack = true, burn = true, free = true, rescue = true, survive = true, tame = true, place = true,
    activate = true, open = true, search = true, recover = true, discover = true, visit = true, travel = true,
}

-- Pieces of a step for display: quest name, and an action naming who or what
-- gives and takes the quest.
-- " (1 of 3, unlocks Name)" on a prerequisite's pickup step.
function P.UnlockNote(step)
    if not step.unlocks then return "" end
    if step.chainPos then
        return string.format(" (%d of %d, unlocks %s)", step.chainPos, step.chainLen, step.unlocks)
    end
    return " (unlocks " .. step.unlocks .. ")"
end

-- What the quest log says about a step's objective, without its count: "Find Aamelia
-- Windfield". nil when you do not have the quest or the log and our data do not line up.
function P.LogText(step)
    local a = ns.State.active[step.quest]
    local rec = a and ns.Data.Get(step.quest)
    local live = rec and #a.objectives == #rec.objectives and a.objectives[step.index or 0]
    local text = live and live.text
    if not U.Usable(text) or type(text) ~= "string" then return nil end
    text = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    return text:find("%S") and text or nil
end

local VERBS = { kill = "Kill ", item = "Collect ", object = "Use " }

function P.Parts(step)
    if step.title then return step.title, step.action or "" end
    local rec = ns.Data.Get(step.quest)
    local name = rec and rec.name or ("Quest " .. step.quest)
    local who = step.point and step.point.name
    local isObject = step.point and step.point.who == "object"
    if step.kind == "pickup" then
        if step.anywhere then
            return name, "Use " .. (rec and rec.startItemName or "the quest item") .. " to accept"
        end
        local tail = P.UnlockNote(step)
        local box = rec and rec.handIn and ns.Filter.ToOpen(rec)
        if box then return name, "Open the " .. tostring(ns.Data.ItemName(box)) .. " in your bags, then talk to " .. tostring(who or "the quest giver") end
        if who then return name, (isObject and "Accept at " or "Accept from ") .. who .. tail end
        return name, "Accept" .. tail
    end
    if step.kind == "turnin" then
        if who then return name, (isObject and "Turn in at " or "Turn in to ") .. who end
        return name, "Turn in"
    end
    local verb = VERBS[step.objKind] or ""
    if step.objKind == "npc" then verb = step.how == "talk" and "Talk to " or "Find " end
    if step.how == "vendor" then verb = "Buy " end
    local what = step.text
    -- Names the data only uses inside the game: "Credit", "<TXT>Northpass Quest Doodad".
    if step.objKind == "npc" and what and (what:find("<TXT>", 1, true) or what:find("Credit") or what:find("Doodad") or what:find("Bunny") or what:find("Trigger")) then
        what, verb = "See the quest text", ""
    end
    -- The quest log knows best: "Find Aamelia Windfield", "Flame of Azel charged". Only
    -- items keep our wording, which says where they come from.
    local log = step.objKind ~= "item" and P.LogText(step)
    if log then
        local victim = log:match("^(.-) slain$")
        if victim then
            what, verb = victim, "Kill "
        elseif log ~= what then
            what, verb = log, ""
        end
    end
    if not what or what == "" then what = "Objective" verb = "" end
    -- QuestieDB text is sometimes already a sentence ("Escort Pal'juh..."); only
    -- prefix bare names like "Mottled Boar".
    local first = what:match("^(%a+)")
    local _, words = what:gsub("%S+", "")
    if (first and SENTENCE_VERBS[first:lower()]) or (words > 4 and step.objKind ~= "npc") then verb = "" end
    what = verb .. what
    if step.source then what = what .. " from " .. step.source end
    if step.left and step.left > 1 then what = what .. " (" .. step.left .. ")" end
    if step.unknown then what = what .. " (no known location; check your bank or the quest text)" end
    return name, what
end

-- One-line label.
function P.Describe(step)
    if step.title then return step.title .. ": " .. (step.action or "") end
    local name, action = P.Parts(step)
    if step.kind == "objective" then return name .. ": " .. action end
    local rec = ns.Data.Get(step.quest)
    local who = step.point and step.point.name
    local isObject = step.point and step.point.who == "object"
    if step.kind == "pickup" then
        if step.anywhere then
            return "Accept: " .. name .. " (use " .. (rec and rec.startItemName or "the quest item") .. ")"
        end
        return "Accept: " .. name .. (who and ((isObject and " at " or " from ") .. who) or "")
            .. P.UnlockNote(step)
    end
    return "Turn in: " .. name .. (who and ((isObject and " at " or " to ") .. who) or "")
end

-- How to reach a step from where you stand: the hops of the travel graph, each
-- { kind = "walk"|"pass"|"flight"|"boat"|"zeppelin"|"tram"|"portal"|"hearth", node }.
function P.Hops(step)
    if not step or not step.point or step.anywhere then return {} end
    local me = Geo.PlayerPoint()
    if not me or not ns.Graph then return {} end
    return ns.Graph.Path(me, step.point, ns.State.level, ns.Graph.HearthReady())
end

-- First step with a location, for the arrow.
function P.NextLocated(plan)
    if not plan then return nil end
    for _, st in ipairs(plan.steps) do
        if st.point and not st.anywhere then return st end
    end
    return nil
end

-- Has the head of the route been done?
local function stepDone(step)
    local S = ns.State
    if step.kind == "train" then
        if step.skill then return ns.Professions.StopDone(step) end
        -- Planned for the level the route gives you: not there yet, so not now.
        if step.atLevel and S.level < step.atLevel then return true end
        return (ns.char.trainedLevel or 0) >= S.level
    end
    if step.kind == "vendor" or step.kind == "shop" then return ns.Services.visitedMerchant end
    if step.kind == "corpse" then return not (UnitIsGhost and UnitIsGhost("player")) end
    if step.kind == "sell" then return not ns.Services.selling end
    if step.kind == "farm" then return step.reached == true end
    if step.kind == "gear" then return ns.GearFinder.Have(step.item) end
    if step.kind == "flightpath" then return ns.Services.KnowsFlight(step.npc, step.point) end
    if step.kind == "bind" then return ns.Hearth.BoundAt(step.point) end
    if step.kind == "rest" then return false end
    if step.kind == "explore" then
        return ns.Explore.Done(step)
    end
    if step.kind == "legacy" then
        if step.map then return ns.Explore.Done(step) end
        local me = Geo.PlayerPoint()
        return me ~= nil and Geo.Distance(me, step.point) <= 40
    end
    if step.kind == "grind" then return S.level >= (step.untilLevel or S.level + 1) end
    if step.kind == "petgrind" then return ns.Pet.Behind() == nil end
    if step.kind == "dungeon" then
        local inside = IsInInstance and IsInInstance()
        return inside and true or false
    end
    if step.kind == "pickup" then return S.active[step.quest] ~= nil or S.completed[step.quest] end
    if step.kind == "turnin" then return S.completed[step.quest] == true end
    local a = S.active[step.quest]
    if S.completed[step.quest] then return true end
    if not a then return false end
    if a.complete then return true end
    local rec = ns.Data.Get(step.quest)
    local live = a.objectives[step.index]
    if rec and live and #a.objectives == #rec.objectives then return live.finished end
    return false
end

-- How the route's estimates compare with reality: actual / planned seconds for
-- finished steps, as a running average per character.
local function learnAccuracy(step)
    if step.kind == "farm" or not step.eta or step.eta < 20 or not step.headSince then return end
    local actual = GetTime() - step.headSince
    if actual <= 0 or actual > step.eta * 4 + 600 then return end -- AFK, detours
    local acc = ns.char.accuracy or { ratio = 1, n = 0 }
    acc.n = math.min(acc.n + 1, 100)
    acc.ratio = acc.ratio + (actual / step.eta - acc.ratio) / acc.n
    ns.char.accuracy = acc
end

function P.Accuracy()
    local acc = ns.char and ns.char.accuracy
    if not acc or acc.n < 5 then return nil end
    return acc.ratio, acc.n
end

-- Quests that go in whatever the travel and move to the front: class chains (with
-- class chain focus on) and holiday quests (opted in, event on).
function P.IsFocus(rec)
    -- Both modes take class chains, however far: left out when comparing them.
    if P.trial then return false end
    if not rec then return false end
    local f = ns.char and ns.char.focus
    if f and f.quest == rec.id then return true end
    if rec.classQuest and ns.profile.classChainFocus then return true end
    if ns.GearFinder and ns.GearFinder.IsGoal(rec.id) then return true end
    return ns.Holiday ~= nil and ns.Holiday.Wanted(rec.id)
end

-- Class chain focus: class quest steps move to the front in their own order.
-- A class quest whose pickup waits on a non-class quest still in the route stays
-- where it is, so every pickup still follows what it needs.
-- With `goal`, only the quests of the item you are going for move; those lead even
-- the class quests.
function P.FocusClass(steps, goal)
    local S = ns.State
    local isClass = {}
    for _, st in ipairs(steps) do
        local q = st.quest
        if q and q > 0 and isClass[q] == nil then
            local rec = ns.Data.Get(q)
            if goal then isClass[q] = ns.GearFinder.IsGoal(q) else isClass[q] = P.IsFocus(rec) end
        end
    end
    -- A lead-in to the item's quests comes along rather than holding them back.
    if goal then
        for _ = 1, 3 do
            for _, st in ipairs(steps) do if st.before and isClass[st.before] and st.quest > 0 then isClass[st.quest] = true end end
        end
    end
    -- Drop quests that depend on something staying behind; repeat until stable.
    local changed = true
    while changed do
        changed = false
        for _, st in ipairs(steps) do
            if isClass[st.quest] and st.after then
                for pre in pairs(st.after) do
                    if not isClass[pre] and not S.completed[pre] then
                        isClass[st.quest] = false
                        changed = true
                    end
                end
            end
            -- A lead-in that stays behind holds the quest it leads to.
            if st.before and isClass[st.before] and not isClass[st.quest] then
                isClass[st.before] = false
                changed = true
            end
        end
    end
    local front, rest = {}, {}
    for _, st in ipairs(steps) do
        if st.quest and isClass[st.quest] then front[#front + 1] = st else rest[#rest + 1] = st end
    end
    if #front == 0 then return false end
    for i = 1, #steps do steps[i] = nil end
    for _, st in ipairs(front) do steps[#steps + 1] = st end
    for _, st in ipairs(rest) do steps[#steps + 1] = st end
    if not goal and not P.trial and ns.GearFinder and ns.GearFinder.Goal() then P.FocusClass(steps, true) end
    return true
end

-- Timed quests: once a timer runs, nothing else matters as much. Steps of a timed
-- quest in your log move to the front of the route. A quest known to be timed but
-- not yet accepted keeps its steps together right after its pickup, so the timer
-- starts only when you are ready to finish it. Moving a quest's later steps
-- earlier keeps every pickup-before-turn-in rule intact.
function P.GroupTimed(steps)
    local S = ns.State
    local changed = false
    -- Active timers first, the one with least time left leading.
    local running = {}
    for _, st in ipairs(steps) do
        local q = st.quest
        if q and q > 0 and S.timers[q] and not running[q] then
            running[q] = true
            running[#running + 1] = q
        end
    end
    table.sort(running, function(a, b) return (S.TimeLeft(a) or 0) < (S.TimeLeft(b) or 0) end)
    if #running > 0 then
        local front, rest = {}, {}
        for _, q in ipairs(running) do
            for _, st in ipairs(steps) do if st.quest == q then front[#front + 1] = st end end
        end
        for _, st in ipairs(steps) do
            if not (st.quest and running[st.quest]) then rest[#rest + 1] = st end
        end
        for i = 1, #steps do steps[i] = nil end
        for _, st in ipairs(front) do steps[#steps + 1] = st end
        for _, st in ipairs(rest) do steps[#steps + 1] = st end
        changed = true
    end
    -- Known timed quests not yet accepted: pull their steps up behind the pickup.
    local i = 1
    while i <= #steps do
        local st = steps[i]
        local q = st.quest
        if st.kind == "pickup" and q and q > 0 and not S.active[q] and S.IsTimed(q) then
            local block = {}
            local j = i + 1
            while j <= #steps do
                if steps[j].quest == q then
                    block[#block + 1] = table.remove(steps, j)
                else
                    j = j + 1
                end
            end
            for k, b in ipairs(block) do table.insert(steps, i + k, b) end
            if #block > 0 then changed = true end
            i = i + #block + 1
        else
            i = i + 1
        end
    end
    return changed
end

-- Index of the first step that is not part of a timed quest with its clock running.
function P.AfterTimers(steps)
    local at = 1
    while steps[at] and steps[at].quest and ns.State.timers[steps[at].quest] do at = at + 1 end
    return at
end

-- Training first (opted in): the class training stop moves to the front of the
-- route; only a timed quest with its clock running stays ahead of it.
function P.TrainFirst(steps)
    for i, st in ipairs(steps) do
        if ns.Services.LeadsRoute(st) then
            local at = P.AfterTimers(steps)
            if i <= at then return false end
            table.insert(steps, at, table.remove(steps, i))
            return true
        end
    end
    return false
end

-- Bags full: the closest merchant leads the route, whatever kind of route it is; only a
-- timed quest with its clock running stays ahead. Takes the stop out again once it is
-- done. Returns whether the route changed.
function P.PlaceSell(plan)
    local steps, changed = plan.steps, false
    for i = #steps, 1, -1 do
        if steps[i].kind == "sell" then table.remove(steps, i) changed = true end
    end
    local ok, step = U.Try(ns.Services.SellStep, Geo.PlayerPoint(), ns.State.level)
    if not ok then ns.ReportError("sell stop", step) step = nil end
    if step then
        table.insert(steps, P.AfterTimers(steps), step)
        changed = true
    end
    return changed
end

-- The vendor or mob with the item you are after leads whatever route it is.
-- After a death: the card with body or spirit healer goes first. While you are sick from
-- the healer, what needs no fighting does.
function P.PlaceDeath(plan, tell)
    if not plan or not ns.Death then return end
    local steps, changed, level = plan.steps, false, ns.State.level
    for i = #steps, 1, -1 do if steps[i].kind == "corpse" then table.remove(steps, i) changed = true end end
    local cap = ns.State.logCap or ns.profile.maxQuestLog
    local tools = { waits = waitsFor, time = routeTime, fits = function(r) return logFits(r, cap) end }
    local ok, step = U.Try(ns.Death.Step, steps, level, tools)
    if not ok then ns.ReportError("after a death", step) step = nil end
    if step then
        table.insert(steps, 1, step)
        changed = true
    else
        local sick = ns.profile.deathHelp and #steps > 1 and ns.Death.SickLeft() or 0
        local from = sick > 30 and Geo.PlayerPoint()
        if from then
            local okO, order = U.Try(ns.Death.Order, steps, from, level, sick, tools)
            if okO and order ~= steps then
                for i, st in ipairs(order) do steps[i] = st end
                changed = true
            end
        end
    end
    if changed and tell then ns.Fire("WS_PLAN_UPDATED", plan) end
end

function P.PlaceGear(plan)
    for i = #plan.steps, 1, -1 do if plan.steps[i].kind == "gear" then table.remove(plan.steps, i) end end
    local step = ns.GearFinder and not P.turnIn and ns.GearFinder.Step()
    if step then table.insert(plan.steps, P.AfterTimers(plan.steps), step) end
end

-- Steps for a quest you do not have, with no pickup ahead of them in the route,
-- cannot be done: a turn-in or objective left behind when its pickup was dropped.
-- Removes them and returns how many went, noting the last one for /ws diag.
function P.DropOrphans(steps)
    local S = ns.State
    -- An empty log right after login may just not be loaded yet.
    if (S.activeCount or 0) == 0 then return 0 end
    local picked, dropped = {}, 0
    local i = 1
    while i <= #steps do
        local st = steps[i]
        local q = st.quest
        if st.kind == "pickup" and q then
            picked[q] = true
            i = i + 1
        elseif q and q > 0 and (st.kind == "turnin" or st.kind == "objective")
                and not S.active[q] and not picked[q] and not S.completed[q] then
            table.remove(steps, i)
            dropped = dropped + 1
            if ns.char then
                local rec = ns.Data.Get(q)
                ns.char.lastOrphan = { quest = q, name = rec and rec.name, kind = st.kind, at = time() }
            end
        else
            i = i + 1
        end
    end
    return dropped
end

function P.Advance()
    local plan = P.plan
    if not plan then return end
    local moved = false
    if P.DropOrphans(plan.steps) > 0 then
        moved = true
        ns.Fire("WS_REPLAN", "orphan")
    end
    -- Areas you uncovered in passing, wherever they are in the route.
    local areas = plan.explore or plan.areas
    for i = #plan.steps, 1, -1 do
        local st = plan.steps[i]
        if (st.kind == "explore" or st.kind == "legacy" and st.map) and stepDone(st) then
            if areas and st.kind == "explore" and areas.left > 0 then areas.left = areas.left - 1 end
            if i > 1 then table.remove(plan.steps, i); moved = true end
        end
    end
    while plan.steps[1] and stepDone(plan.steps[1]) do
        learnAccuracy(plan.steps[1])
        ns.Fire("WS_STEP_DONE", table.remove(plan.steps, 1))
        moved = true
    end
    if plan.steps[1] and not plan.steps[1].headSince then plan.steps[1].headSince = GetTime() end
    if moved then ns.Fire("WS_PLAN_UPDATED", plan) end
    -- Last area uncovered: the rebuild ends exploration and says so.
    if moved and (plan.explore or plan.completionist or plan.farm) and not plan.steps[1] then ns.Fire("WS_REPLAN", "explored") end
end

-- The party leader's route for this character: the leader's quests in the leader's order.
-- Stops this character has done already are left out, stops only this character still
-- needs go in where they cost least, and every quest passes this character's own checks.
-- leader = { { quest, kind, index } }. nil when nothing in it is for you.
local OWN_DETOUR = 120 -- seconds a quest of your own may add to the leader's route
function P.BuildShared(leader)
    local S, F = ns.State, ns.Filter
    local level, from = S.level, Geo.PlayerPoint()
    P.from = from
    if ns.Services then ns.Services.visitedMerchant = false end
    wipe(F.assumeDone)

    local order, stopsOf, cant = {}, {}, {}
    -- Quests begun together that the leader has handed in already come first: you are
    -- about to hand them in too, and what they unlock is in the leader's route.
    local leads = {}
    for _, st in ipairs(leader) do leads[st.quest] = true end
    local behind = {}
    for id in pairs(ns.Party.seen or {}) do if S.active[id] and not leads[id] then behind[#behind + 1] = id end end
    table.sort(behind)
    for _, id in ipairs(behind) do
        local okC, fine = U.Try(F.Check, id, level)
        local rec = okC and fine and ns.Data.Get(id)
        local stops = rec and makeStops(rec, level) or {}
        if #stops > 0 then
            stopsOf[id], order[#order + 1] = stops, id
            F.assumeDone[id] = true
        end
    end
    for _, st in ipairs(leader) do
        local id = st.quest
        if stopsOf[id] == nil then
            stopsOf[id] = false
            -- Grey quests too: the leader's route has them for what they unlock.
            local okC, fine = U.Try(F.Check, id, level, true)
            local rec = okC and fine and not S.completed[id] and ns.Data.Get(id) or nil
            if rec then
                local stops = makeStops(rec, level)
                if #stops > 0 then
                    if stops[1].kind == "pickup" then
                        local after = {}
                        for _, list in ipairs({ rec.preSingle or {}, rec.preGroup or {} }) do
                            for _, pre in ipairs(list) do
                                pre = math.abs(pre)
                                if F.assumeDone[pre] and not S.completed[pre] then after[pre] = true end
                            end
                        end
                        stops[1].after = next(after) and after or nil
                    end
                    stopsOf[id], order[#order + 1] = stops, id
                end
            elseif not S.completed[id] then
                cant[id] = true
            end
        end
        -- Follow the leader's order: only a turn-in opens follow-ups and closes others.
        if st.kind == "turnin" and stopsOf[id] then F.assumeDone[id] = true end
        U.Yield()
    end
    wipe(F.assumeDone)
    ns.Party.ReportCant(cant)

    -- What the leader still does too, in the leader's order.
    local route, placed = {}, {}
    for _, l in ipairs(leader) do
        for _, st in ipairs(stopsOf[l.quest] or {}) do
            if not placed[st] and st.kind == l.kind and (st.kind ~= "objective" or st.index == l.index) then
                placed[st] = true
                route[#route + 1] = st
                break
            end
        end
    end
    -- What only you still need, between the quest's other stops.
    for _, id in ipairs(order) do
        for _, stop in ipairs(stopsOf[id]) do
            if not placed[stop] then
                local lo, hi = 1, #route + 1
                lo = afterPos(route, stop)
                for i, other in ipairs(route) do
                    if other.quest == id then
                        if other.kind == "pickup" or stop.kind == "turnin" then lo = math.max(lo, i + 1)
                        elseif stop.kind == "pickup" or other.kind == "turnin" then hi = math.min(hi, i) end
                    elseif waitsFor(other, stop) then
                        hi = math.min(hi, i)
                    end
                end
                local at, cost = lo, nil
                for pos = lo, math.max(lo, hi) do
                    local d = insertDelta(route, pos, stop, from, level)
                    if not cost or d < cost then at, cost = pos, d end
                end
                table.insert(route, at, stop)
                placed[stop] = true
            end
        end
        U.Yield()
    end
    -- No room in the log: the last quests you do not have yet wait.
    local cap = S.logCap or ns.profile.maxQuestLog
    for i = #order, 1, -1 do
        if logFits(route, cap) then break end
        local id = order[i]
        if not S.active[id] then
            for j = #route, 1, -1 do if route[j].quest == id then table.remove(route, j) end end
            stopsOf[id] = false
        end
    end
    -- Your other quests come along when they are on the way.
    local quests = {}
    local own = {}
    for id in pairs(S.active) do if not stopsOf[id] then own[#own + 1] = id end end
    table.sort(own)
    for _, id in ipairs(own) do
        local okC, fine, _, rec = U.Try(F.Check, id, level)
        local stops = okC and fine and rec and makeStops(rec, level) or {}
        if #stops > 0 then
            local r, added = tryInsert(route, stops, from, level)
            local work = 0
            for _, st in ipairs(stops) do work = work + st.work end
            if #route > 0 and added - work <= OWN_DETOUR then route = r end
        end
        U.Yield()
    end
    if #route == 0 then return nil end

    local questSteps, xp = #route, 0
    for _, st in ipairs(route) do quests[st.quest] = true end
    for id in pairs(quests) do xp = xp + Sc.XP(ns.Data.Get(id), level) end
    local insert = function(r, stops) return tryInsert(r, stops, from, level) end
    local okS, withServices = U.Try(ns.Services.Add, route, from, level, insert)
    if okS then route = withServices else ns.ReportError("extra stops", withServices) end
    if ns.profile.trainFirst then
        local okT, step = U.Try(ns.Services.TrainStep, from, level)
        if okT and step then route = tryInsert(route, { step }, from, level) end
    end
    local plan = { steps = route, quests = quests, seconds = 0, xp = xp, level = level, candidates = #order, builtAt = time(),
                   questSteps = questSteps, party = { leader = ns.Party.Following(), cant = cant } }
    P.GroupTimed(plan.steps)
    P.DropOrphans(plan.steps)
    plan.seconds = routeTime(plan.steps, from, level)
    setEtas(plan.steps, from, level)
    P.AddFlights(plan, from, level)
    return plan
end

-- Turn-in run: the fastest trip to hand in every completed quest in your log,
-- using flights, rides and your Hearthstone. Ends by itself when nothing is left.
function P.BuildTurnIn()
    local S = ns.State
    local level = S.level
    local from = Geo.PlayerPoint()
    P.from = from
    local route = {}
    local xp = 0
    for id, info in pairs(S.active) do
        if info.complete then
            local rec = ns.Data.Get(id)
            local finish = rec and (rec.finish or rec.start)
            if finish then
                route = tryInsert(route, { { quest = id, kind = "turnin", point = finish, work = 5 } }, from, level)
                xp = xp + Sc.XP(rec, level)
            end
        end
        U.Yield()
    end
    route = relocate(route, from, level, 999)
    tidy(route, from, level, 999)
    local quests = {}
    for _, st in ipairs(route) do quests[st.quest] = true end
    return { steps = route, quests = quests, seconds = routeTime(route, from, level), xp = xp, level = level,
             candidates = #route, builtAt = time(), turnIn = true }
end

-- Zone cleanup: every quest left in the zone that you can do, in one route.
-- No time limit and no XP ranking; the log limit still applies, and whatever does
-- not fit comes in after you hand some in. Follow-ups whose earlier quests are in
-- the route join it in order, and quests that need earlier quests from elsewhere
-- bring that chain along.
-- Completionist mode passes opts: area; start (where the route starts, when training
-- leads it); explore (map area stops to fit in); holidays; keep (keep the last order).
function P.BuildCleanup(opts)
    opts = opts or {}
    local S, F, Cl = ns.State, ns.Filter, ns.Cleanup
    local level = S.level
    P.from = Geo.PlayerPoint()
    local from = opts.start or P.from
    local cap = S.logCap or ns.profile.maxQuestLog
    local area = opts.area or Cl.Area()
    wipe(F.assumeDone)
    local scan = Cl.Scan(area, level, opts.holidays)

    local route, chosen, xp, deferred = {}, {}, 0, 0
    local function afterFor(rec)
        local after
        for _, list in ipairs({ rec.preSingle or {}, rec.preGroup or {} }) do
            for _, pre in ipairs(list) do
                pre = math.abs(pre)
                if F.assumeDone[pre] and not S.completed[pre] then
                    after = after or {}
                    after[pre] = true
                end
            end
        end
        return after
    end
    -- Put one quest's stops in the route; false when the log would overflow.
    local function place(id, extraAfter, unlocks)
        if chosen[id] then return true end
        local rec = ns.Data.Get(id)
        if not rec then return false end
        local stops = makeStops(rec, level)
        if #stops == 0 then return false end
        if stops[1].kind == "pickup" then
            local after = afterFor(rec)
            if extraAfter then after = after or {}; after[extraAfter] = true end
            stops[1].after = after
            stops[1].unlocks = unlocks
        end
        local r = tryInsert(route, stops, from, level)
        if not logFits(r, cap) then deferred = deferred + 1 return false end
        route = r
        chosen[id] = true
        F.assumeDone[id] = true
        xp = xp + Sc.XP(rec, level)
        return true
    end

    F.cleanup = Cl.Flags()
    -- Keep the order of the last cleanup route for quests still in it, so the
    -- route does not reshuffle every time it updates.
    local old = not P.fresh and P.plan and P.plan.cleanup and P.plan.cleanup.area == area and P.plan.steps
    if opts.area and not opts.keep then old = nil end
    P.fresh = nil
    local exploreStop = {}
    for _, st in ipairs(opts.explore or {}) do exploreStop[st.key] = st end
    if old and #old > 0 then
        local doableSet = {}
        for _, id in ipairs(scan.doable) do doableSet[id] = true end
        local stopsOf = {}
        for _, st in ipairs(old) do
            local q = st.quest
            if q and q > 0 and doableSet[q] and not stopsOf[q] then
                local rec = ns.Data.Get(q)
                stopsOf[q] = rec and makeStops(rec, level) or {}
            end
        end
        local placed, kept = {}, {}
        for _, st in ipairs(old) do
            local list = st.quest and stopsOf[st.quest]
            if st.kind == "explore" then
                if exploreStop[st.key] then kept[#kept + 1] = exploreStop[st.key] end
            elseif list then
                for _, ns_ in ipairs(list) do
                    if not placed[ns_] and ns_.kind == st.kind and (ns_.kind ~= "objective" or ns_.index == st.index) then
                        placed[ns_] = true
                        kept[#kept + 1] = ns_
                        break
                    end
                end
            end
        end
        local whole = {}
        for q, list in pairs(stopsOf) do
            local all = #list > 0
            for _, s in ipairs(list) do if not placed[s] then all = false end end
            whole[q] = all
        end
        for _, s in ipairs(kept) do
            if s.kind == "explore" or whole[s.quest] then route[#route + 1] = s end
        end
        if logFits(route, cap) then
            for q, ok in pairs(whole) do
                if ok then
                    chosen[q] = true
                    F.assumeDone[q] = true
                    xp = xp + Sc.XP(ns.Data.Get(q), level)
                end
            end
        else
            route = {}
        end
    end
    -- Active quests in the zone first, then the rest nearest-first by insertion cost.
    table.sort(scan.doable, function(a, b) return (S.active[a] and 1 or 0) > (S.active[b] and 1 or 0) end)
    for _, id in ipairs(scan.doable) do
        U.Try(place, id)
        U.Yield()
    end
    -- Chains: earlier quests first. Members already placed only add their order.
    for _, c in ipairs(scan.chained) do
        local prev
        local name = ns.Data.Get(c.id) and ns.Data.Get(c.id).name
        local okAll = true
        for k, q in ipairs(c.chain) do
            local okP, placed = U.Try(place, q, prev, name)
            if not (okP and placed) then okAll = false break end
            -- A dungeon quest in the chain: what follows waits until it is done.
            local qrec = ns.Data.Get(q)
            if qrec and qrec.dungeon then okAll = false break end
            local first = route
            for _, st in ipairs(first) do
                if st.quest == q and st.kind == "pickup" and not st.chainPos then
                    st.chainPos, st.chainLen = k, #c.chain + 1
                end
            end
            prev = q
        end
        if okAll then U.Try(place, c.id, prev) end
        U.Yield()
    end
    F.cleanup = nil
    -- Only the plan counts these as done; auto-accept and /ws why must not.
    wipe(F.assumeDone)
    -- Map areas to uncover fit in wherever they cost the least.
    do
        local inRoute = {}
        for _, st in ipairs(route) do if st.kind == "explore" then inRoute[st.key] = true end end
        for _, st in ipairs(opts.explore or {}) do
            if not inRoute[st.key] then route = tryInsert(route, { st }, from, level) end
            U.Yield()
        end
    end
    -- Completionist mode replans all the time; a kept order stays as it is.
    if not (opts.area and old and #old > 0) then route = relocate(route, from, level, cap) end

    local quests = {}
    for id in pairs(chosen) do quests[id] = true end
    local plan = { steps = route, quests = quests, seconds = routeTime(route, from, level), xp = xp, level = level,
                   candidates = #scan.doable + #scan.chained, builtAt = time(), cleanup = scan, deferred = deferred }
    if P.GroupTimed(plan.steps) then plan.seconds = routeTime(plan.steps, from, level) end
    P.DropOrphans(plan.steps)
    -- Completionist mode tidies up itself, with its extra stops in.
    if not opts.area and tidy(plan.steps, from, level, cap) then plan.seconds = routeTime(plan.steps, from, level) end
    plan.questSteps = #plan.steps
    return plan
end

-- Completionist mode: the zone being finished, quests and map areas together, with
-- the usual training, vendor and pet stops. When the zone has nothing left for now,
-- the next one is picked (ns.Completionist.Rank). When no zone has, the route grinds
-- to the level where something opens.
function P.BuildCompletionist(opts)
    local S, Co = ns.State, ns.Completionist
    local level = S.level
    local from = Geo.PlayerPoint()
    P.from = from
    ns.Services.visitedMerchant = false
    local trainStep
    if ns.profile.trainFirst then
        local okTrain, step = U.Try(ns.Services.TrainStep, from, level)
        if okTrain then trainStep = step else ns.ReportError("class training", step) end
    end
    local start = trainStep and trainStep.point or from
    local trainer = trainStep and trainStep.point.npc
    -- When training comes due, the old order no longer fits.
    local keep = opts and opts.keep and not (trainer and P.plan and P.plan.trainer ~= trainer)

    local function build(area)
        if not area then return nil end
        local list, map, total, left = Co.MapAreas(area, level)
        local plan = P.BuildCleanup({ area = area, start = start, keep = keep, holidays = ns.profile.holidayQuests,
                                      explore = map and P.ExploreStops(map, list) or nil })
        plan.areas = map and { map = map, total = total, left = left, now = #list } or nil
        return #plan.steps > 0 and plan or nil, plan
    end

    -- Zones you have already quested in come first, lowest level first.
    if Co.StartCatchUp(level, from and from.area) then keep = false end
    local overview, current = Co.last, false
    if not overview or overview.level ~= level or not keep then overview, current = Co.Overview(level), true end
    local area, back = Co.Area(), false
    local tried = {}
    -- The first zone is the one you stand in, when it has anything to do.
    if not area and from and from.area and #Co.First(overview, start, level) == 0 then
        local z = overview.zones[from.area]
        if z and (z.now > 0 or z.areas > 0) then area = from.area end
    end
    local plan, empty = build(area)
    if not plan then
        if area then tried[area] = true end
        if not current then overview = Co.Overview(level) end
        local list = Co.First(overview, start, level)
        for _, z in ipairs(Co.Rank(overview, start, level)) do list[#list + 1] = z end
        for _, z in ipairs(list) do
            if not tried[z.area] then
                tried[z.area] = true
                plan = build(z.area)
                if plan then area, back = z.area, z.back break end
            end
        end
    end
    Co.Enter(plan and area or nil, back)

    if not plan then
        plan = { steps = {}, quests = {}, seconds = 0, xp = 0, level = level, candidates = 0, builtAt = time(),
                 questSteps = 0, cleanup = empty and empty.cleanup or nil }
    end
    plan.completionist = { area = Co.Area(), opens = overview.opens }
    plan.available = {}
    for _, z in pairs(overview.zones) do
        if z.now > 0 then plan.available[#plan.available + 1] = { area = z.area, count = z.now, xp = z.xp, quests = z.quests } end
    end
    table.sort(plan.available, function(a, b) return a.xp > b.xp end)

    -- Stops besides quests: a failure here is reported and never costs the route.
    P.open = nil
    local okSvc, withServices = U.Try(ns.Services.Add, plan.steps, start, level, function(r, stops) return tryInsert(r, stops, start, level) end)
    if okSvc then plan.steps = withServices else ns.ReportError("extra stops", withServices) end
    if trainStep then
        plan.trainer = trainer
        table.insert(plan.steps, 1, trainStep)
    end
    P.GroupTimed(plan.steps)
    P.TrainFirst(plan.steps)
    tidy(plan.steps, from, level)
    plan.seconds = routeTime(plan.steps, from, level)
    setEtas(plan.steps, from, level)
    P.AddFlights(plan, from, level)
    P.AddInn(plan, from, level)
    P.AddPet(plan, start)

    if plan.questSteps == 0 and level < (S.maxLevel or 60) then
        local untilLevel = overview.opens or (level + 1)
        plan.unlockLevel = untilLevel
        -- Quests to do, yet none could be placed: the log has no room for them.
        local noRoom = false
        for a, z in pairs(overview.zones) do if z.now > 0 and not Co.EnemyHome(a) then noRoom = true end end
        local okSpot, spot = U.Try(ns.Dungeons.GrindSpot, level, start)
        if not okSpot then ns.ReportError("grind spot", spot) spot = nil end
        if spot then
            plan.grind = spot
            plan.steps[#plan.steps + 1] = { quest = -5, kind = "grind", point = spot.point, mob = spot.name, work = 0, untilLevel = untilLevel,
                title = "Grind to level " .. untilLevel,
                action = string.format("Kill %s (level %d-%d)", tostring(spot.name), spot.min or 0, spot.max or 0),
                why = noRoom and "Completionist: your quest log is full of quests that have to wait. Drop one to make room for quests you can do now."
                    or "Completionist: everything you can safely do is done. More opens at level " .. untilLevel .. "." }
        end
    end
    return plan
end

-- Order stops in one zone as a short open walk: nearest first from where you stand
-- (or the best starting end when you are elsewhere), then 2-opt to undo crossings.
function P.OrderOpenPath(stops, from)
    local n = #stops
    if n < 2 then return stops end
    local function d(a, b) return Geo.Distance(a, b) end
    local here = from and stops[1].point and from.c == stops[1].point.c and from or nil
    local function nn(startIdx)
        local used, order, cur = {}, {}, here
        if not cur then used[startIdx] = true order[1] = startIdx cur = stops[startIdx].point end
        while #order < n do
            local best, bd
            for i = 1, n do
                if not used[i] then
                    local dd = d(cur, stops[i].point)
                    if not bd or dd < bd then best, bd = i, dd end
                end
            end
            used[best] = true
            order[#order + 1] = best
            cur = stops[best].point
        end
        return order
    end
    local function length(order)
        local total = here and d(here, stops[order[1]].point) or 0
        for i = 2, #order do total = total + d(stops[order[i - 1]].point, stops[order[i]].point) end
        return total
    end
    local order
    if here then
        order = nn()
    else
        local bestLen
        for s = 1, n do
            local o = nn(s)
            local l = length(o)
            if not bestLen or l < bestLen then order, bestLen = o, l end
        end
    end
    -- 2-opt on the open path (the start stays fixed when you are in the zone).
    local improved, guard = true, 0
    while improved and guard < 50 do
        improved, guard = false, guard + 1
        for i = 1, n - 1 do
            for k = i + 1, n do
                local cand = {}
                for j = 1, i - 1 do cand[#cand + 1] = order[j] end
                for j = k, i, -1 do cand[#cand + 1] = order[j] end
                for j = k + 1, n do cand[#cand + 1] = order[j] end
                if length(cand) + 0.01 < length(order) then order, improved = cand, true end
            end
        end
    end
    local out = {}
    for i, idx in ipairs(order) do out[i] = stops[idx] end
    return out
end

-- A stop for each map area to uncover.
function P.ExploreStops(map, missing, warn)
    local Ex = ns.Explore
    local route = {}
    for i, a in ipairs(missing) do
        local p = Geo.FromUiMap(map, a.x * 100, a.y * 100)
        if p then
            p.area = Geo.AreaForUiMap(map)
            route[#route + 1] = Ex.Prepare({ quest = -100 - i, kind = "explore", point = p, work = 5,
                                  title = "Explore " .. Ex.Name(map),
                                  action = a.name and ("Discover " .. a.name) or "Uncover this part of the map",
                                  warn = warn }, map, a)
        end
        U.Yield()
    end
    return route
end

-- Zone exploration: every area of the zone you have not uncovered, in the order
-- that walks them fastest from where you stand.
-- The farming loop as the route. Nil ends it: the loop can no longer be made.
function P.BuildFarm()
    local level, from = ns.State.level, Geo.PlayerPoint()
    local steps = ns.Farm.Build()
    if not steps then
        ns.Print("No farming loop here any more. Back to your route.")
        ns.char.farm = nil
        return nil
    end
    P.from, P.fresh = from, nil
    return { steps = steps, quests = {}, seconds = routeTime(steps, from, level), xp = 0, level = level,
             candidates = #steps, builtAt = time(), questSteps = #steps, farm = true }
end

-- Houndmaster's skill route as the route. Nil ends it: nothing left to do.
function P.BuildTaming()
    local level, from = ns.State.level, Geo.PlayerPoint()
    local steps = ns.Taming.Build()
    if not steps then
        ns.char.taming = nil
        return nil
    end
    P.from, P.fresh = from, nil
    return { steps = steps, quests = {}, seconds = routeTime(steps, from, level), xp = 0, level = level,
             candidates = #steps, builtAt = time(), questSteps = #steps, taming = true }
end

function P.BuildExplore()
    local Ex = ns.Explore
    local level = ns.State.level
    local from = Geo.PlayerPoint()
    P.from = from
    P.fresh = nil
    local map = Ex.Zone()
    local missing, total = Ex.Missing(map)
    local warn = Ex.DangerText(map, level)
    local todo = {}
    for _, a in ipairs(missing) do if not Ex.LeftOut(map, a.key) then todo[#todo + 1] = a end end
    local route = P.OrderOpenPath(P.ExploreStops(map, todo, warn), from)
    return { steps = route, quests = {}, seconds = routeTime(route, from, level), xp = 0, level = level,
             candidates = #route, builtAt = time(), questSteps = #route,
             explore = { map = map, total = total, left = #missing, warn = warn } }
end

-- Zones you pass through from a to b: walking across a border or taking a boat
-- enters a zone; a flight only counts where it lands. nil when there is no known
-- way at all (another continent the travel data does not connect).
function P.ZonesAway(a, b, level)
    if not a or not b then return nil end
    if a.map and a.map == b.map then return 0 end
    local G = ns.Graph
    local cost, last = G.Cost(a, b, level, false)
    if not last then
        -- No graph route: a straight walk on the same continent, or no known way.
        if a.c ~= b.c or cost >= (ns.profile.continentPenalty or 300) + 240 then return nil end
        return (a.map and b.map and a.map ~= b.map) and 1 or 0
    end
    local seen, n = { [a.map or 0] = true }, 0
    local function enter(z)
        if z and not seen[z] then seen[z] = true; n = n + 1 end
    end
    for _, hop in ipairs(G.Path(a, b, level, false)) do
        local node = hop.node
        if node then
            if hop.kind == "flight" then
                enter(node.outZ[1])          -- flown over: only where it lands
            else
                for _, z in ipairs(node.outZ) do enter(z) end
            end
        end
    end
    enter(b.map)
    return n
end

-- Hardcore: whether a candidate's first stop is too many zones away to be worth
-- the trip. Quests in your log and focus quests (class chains, the chosen quest)
-- never are.
function P.TooFar(c, from, level)
    if ns.GetMode() ~= "hardcore" then return false end
    local limit = ns.profile.hardcoreMaxZones or 0
    if limit <= 0 or not from or not c or c.active then return false end
    if c.rec and (P.IsFocus(c.rec) or (ns.char.focus and ns.char.focus.area)) then return false end
    local first = c.stops and c.stops[1]
    local point = first and first.point
    if not point then return false end
    local zones = P.ZonesAway(from, point, level)
    return zones == nil or zones > limit
end

function P.StartTurnIn()
    P.turnIn = true
    P.Replan()
end

function P.StopTurnIn()
    P.turnIn = false
    P.Replan()
end

function P.Replan(sync, keep)
    if not ns.Data.indexed then P.pending = true return end
    local opts = { keep = keep }
    if sync then
        local okBuild, result = U.Try(function() return U.RunSync(function() return P.Build(opts) end) end)
        if not okBuild then
            ns.ReportError("planning", result)
            result = { steps = {}, quests = {}, seconds = 0, xp = 0, level = ns.State.level, candidates = 0,
                       builtAt = time(), failed = tostring(result) }
        end
        P.PlaceGear(result)
        P.PlaceSell(result)
        P.PlaceDeath(result)
        P.plan = result
        ns.Fire("WS_PLAN_UPDATED", P.plan)
        return
    end
    if U.IsRunning("plan") then
        P.pending = true
        P.pendingKeep = (P.pendingKeep == nil) and keep or (P.pendingKeep and keep)
        return
    end
    -- The coroutine runner catches errors itself (a pcall here would stop it from
    -- yielding); on failure the route shows the error instead of "no quests".
    local function failed(err)
        P.plan = { steps = {}, quests = {}, seconds = 0, xp = 0, level = ns.State.level, candidates = 0,
                   builtAt = time(), failed = tostring(err) }
        ns.Fire("WS_PLAN_UPDATED", P.plan)
        if P.pending then
            P.pending = false
            P.Replan(false, false)
        end
    end
    U.RunAsync("plan", function() return P.Build(opts) end, function(plan)
        P.plan = plan
        if plan.steps[1] then plan.steps[1].headSince = plan.steps[1].headSince or GetTime() end
        if plan.focusEmpty and ns.char.focus then
            ns.Print(string.format("Nothing left to do in %s at your level. Back to normal planning.",
                tostring(ns.char.focus.name or ns.Geo.AreaName(ns.char.focus.area) or "the focus zone")))
            ns.char.focus = nil
            P.Replan()
            return
        end
        if plan.explore and plan.explore.left > 0 and not plan.steps[1] then
            ns.Print(string.format("%s: only areas left out are still to explore (%d). /ws unskip all, then /ws explore, tries them again.",
                ns.Explore.Name(plan.explore.map), plan.explore.left))
            ns.char.explore = nil
            P.Replan()
            return
        end
        if plan.explore and plan.explore.total > 0 and plan.explore.left == 0 then
            ns.Print(ns.Explore.Name(plan.explore.map) .. " is fully explored.")
            ns.char.explore = nil
            P.Replan()
            return
        end
        if plan.cleanup and not plan.completionist and plan.cleanup.total > 0 and plan.cleanup.done >= plan.cleanup.total then
            ns.Print(ns.Cleanup.Name(plan.cleanup.area) .. " is complete: every quest there is done.")
            ns.char.cleanup = nil
            P.Replan()
            return
        end
        if plan.turnIn and #plan.steps == 0 then
            P.turnIn = false
            ns.Print("Turn-in run finished.")
            P.Replan()
            return
        end
        P.PlaceGear(plan)
        P.PlaceSell(plan)
        P.PlaceDeath(plan)
        if plan.steps[1] then plan.steps[1].headSince = plan.steps[1].headSince or GetTime() end
        ns.Fire("WS_PLAN_UPDATED", plan)
        if P.pending then
            local k = P.pendingKeep
            P.pending, P.pendingKeep = false, nil
            P.Replan(false, k)
        end
    end, 5, failed)
end

-- What a new route from here would give in leveling and in main quests mode:
-- done({ leveling = r, main = r }) with r = { seconds, xp, perHour, quests, grind }, or
-- done(nil) when it fails. Runs in the background as the planning job, so it never mixes
-- with a real replan; one asked for meanwhile follows it. False when planning is busy.
function P.Compare(done)
    if not ns.Data.indexed or U.IsRunning("plan") then return false end
    local function finish(out)
        P.trial = nil
        ns.Filter.cleanup = nil
        local ok, err = pcall(done, out)
        if not ok then ns.ReportError("comparing routes", err) end
        if P.pending then
            local k = P.pendingKeep
            P.pending, P.pendingKeep = false, nil
            P.Replan(false, k)
        end
    end
    P.trial = true
    U.RunAsync("plan", function()
        local out, slower = {}, P.Accuracy() or 1
        for _, style in ipairs({ "leveling", "main" }) do
            local plan = P.Build({ style = style })
            local secs, xp, n = (plan.seconds - (plan.petSeconds or 0)) * slower, plan.xp - (plan.petXP or 0), 0
            for _ in pairs(plan.quests) do n = n + 1 end
            out[style] = { seconds = secs, xp = xp, quests = n, grind = plan.grind ~= nil, perHour = secs > 0 and xp / secs * 3600 or nil }
        end
        return out
    end, finish, 5, function() finish(nil) end)
    return true
end

-- Coalesce bursts of events into one replan. Settings, skips and manual requests
-- rebuild from scratch; everything else keeps the current order.
local FULL = { setting = true, mode = true, skip = true, unskip = true, manual = true }
local scheduled, fullWanted = false, false
ns.On("WS_REPLAN", function(reason, questId)
    -- Accepting a quest the route already planned needs no replan: the step just advances.
    if reason == "accepted" and P.plan and P.plan.quests[questId] then return end
    if FULL[reason] then fullWanted = true end
    if scheduled then return end
    scheduled = true
    C_Timer.After(0.75, function()
        scheduled = false
        local keep = not fullWanted
        fullWanted = false
        P.Replan(false, keep)
    end)
end)

ns.On("WS_PROGRESS", function() P.Advance() end)

-- Main quests mode: going somewhere else is a choice. Once the next step is clearly
-- further away than it was, the route is planned again from where you are, without
-- holding on to the old one.
local WANDER_SECONDS = 120
local headStep, headBest
function P.Wandered()
    if not (ns.Main and ns.Main.Active()) or P.turnIn or ns.IsPaused() then return false end
    if UnitOnTaxi and UnitOnTaxi("player") then return false end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return false end
    if IsInInstance and IsInInstance() then return false end
    local step, me = P.NextLocated(P.plan), Geo.PlayerPoint()
    if not step or not me then return false end
    local cost = Geo.TravelTime(me, step.point, ns.State.level)
    if step ~= headStep then headStep, headBest = step, cost return false end
    headBest = math.min(headBest, cost)
    if cost <= headBest + WANDER_SECONDS then return false end
    headStep, headBest = nil, nil
    return true
end

local function checkWander(orElse)
    if U.IsRunning("plan") then if orElse then orElse() end return end
    local ok, away = pcall(P.Wandered)
    if ok and away then
        ns.Print("You left the route, so it was planned again from here.")
        P.forget = true
        P.Replan(false, false)
    elseif orElse then
        orElse()
    end
end
ns.On("WS_PLAN_UPDATED", function() pcall(P.Wandered) end)
ns.On("ZONE_CHANGED", function() checkWander() end)
ns.On("WS_REPLAN", function(reason) if reason == "landed" then checkWander() end end)
ns.On("ZONE_CHANGED_NEW_AREA", function() checkWander(function() ns.Fire("WS_REPLAN", "zone") end) end)

ns.On("WS_READY", function()
    ns.Geo.Init()
    ns.Data.Init()
    U.RunAsync("index", ns.Data.BuildIndexAsync, function()
        ns.Print("Quest index ready. Planning route.")
        P.Replan()
        -- NPCs next: danger, grind spots and service stops get better once it is done.
        U.RunAsync("npcs", ns.NpcIndex.BuildAsync, function() P.Replan(false, true) end, 4)
    end, 6)
end)

ns.loaded.Planner = true

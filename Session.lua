-- Session: the end of the evening. With a session length set, or after /ws logout, the
-- route ends at an inn when the time is up. The inn is one that costs little to reach and
-- has quests around it for next time; when the Hearthstone is ready by then and your own
-- inn is as good, it brings you there and recharges while you are away.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local Se = {}
ns.Session = Se

local NEAR_INNS = 10
local EXTRA = 6 * 60         -- an inn may be this much farther than the nearest
local AROUND = 800           -- yards
local EACH, MOST = 45, 8     -- seconds a quest near the inn is worth, and how many count
local USE = 60               -- Hearthstone cast and loading screen
local RECHARGE = 60          -- its cooldown runs while you are away: nearly free

-- Seconds left to play, or nil without an end.
function Se.Left()
    if not ns.char then return nil end
    local at = ns.char.logoutAt
    if at then return math.max(0, at - time()) end
    local minutes = ns.profile.sessionMinutes or 0
    if minutes <= 0 then return nil end
    local s = ns.Pace.Session()
    if s.over then return nil end
    return math.max(0, minutes * 60 - s.secs)
end

function Se.LogOutIn(minutes)
    ns.char.logoutAt = minutes and time() + minutes * 60 or nil
    ns.Fire("WS_REPLAN", "manual")
end

-- Playing on: no more log-out stop this session.
function Se.PlayOn()
    ns.char.logoutAt = nil
    if ns.char.stats and ns.char.stats.session then ns.char.stats.session.over = true end
    ns.Fire("WS_REPLAN", "skip")
end

-- Quests to start or go on with next time: { point, ... }, those in the route left out.
local function later(route, open)
    local used, out = {}, {}
    for _, st in ipairs(route) do if st.quest then used[st.quest] = true end end
    for _, c in ipairs(open or {}) do
        local p = c.rec and not used[c.rec.id] and c.stops and c.stops[1] and c.stops[1].point
        if p then out[#out + 1] = p end
    end
    return out
end

local function around(points, place)
    local n = 0
    for _, p in ipairs(points) do if Geo.Distance(p, place) <= AROUND then n = n + 1 end end
    return n
end

-- The stop that ends the route, or nil.
function Se.Stop(route, from, level, open)
    if not Se.Left() or not ns.NpcIndex.ready then return nil end
    local last, secs, pos = from, 0, from
    for _, st in ipairs(route) do
        if st.point and not st.anywhere then
            secs = secs + Geo.TravelTime(pos, st.point, level)
            pos, last = st.point, st.point
        end
        secs = secs + (st.work or 0)
    end
    if not last then return nil end
    local points, inns = later(route, open), {}
    for _, m in ipairs(ns.Services.AllWith("INNKEEPER")) do
        local d = Geo.Distance(last, m.point)
        if d < math.huge then inns[#inns + 1] = { point = m.point, npc = m.npc, d = d } end
    end
    table.sort(inns, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.npc < b.npc end)
    local best, nearest
    for i = 1, math.min(NEAR_INNS, #inns) do
        inns[i].t = Geo.TravelTime(last, inns[i].point, level)
        nearest = math.min(nearest or math.huge, inns[i].t)
    end
    for i = 1, math.min(NEAR_INNS, #inns) do
        local inn = inns[i]
        if inn.t <= nearest + EXTRA then
            inn.n = around(points, inn.point)
            inn.score = inn.t - EACH * math.min(MOST, inn.n)
            if not best or inn.score < best.score then best = inn end
        end
    end
    -- Your Hearthstone, when it will be ready.
    local home, wait = ns.Hearth.Point(), ns.Graph.HearthWait()
    if home and wait and wait <= secs then
        local n = around(points, home)
        local score = USE - RECHARGE - EACH * math.min(MOST, n)
        if not best or score < best.score then best = { point = home, hearth = true, n = n } end
    end
    if not best then return nil end
    local tail = best.n > 0 and string.format(" %d quest%s wait%s nearby for next time.", best.n, best.n == 1 and "" or "s", best.n == 1 and "s" or "") or ""
    local step = { quest = ns.Services.REST, kind = "rest", title = "End of session", work = 0 }
    if best.hearth then
        local h = ns.char.hearth
        step.anywhere, step.work = true, USE
        step.action = string.format("Use your Hearthstone and log out in %s: it recharges while you are away, and you gain rested XP.%s", tostring(h and h.name or "your inn"), tail)
    else
        step.point = Geo.Copy(best.point)
        step.point.npc, step.point.who, step.point.name = best.npc, "npc", ns.Data.NpcName(best.npc)
        step.action = string.format("Log out at %s to gain rested XP.%s", tostring(step.point.name), tail)
    end
    return step
end

-- "Log out in 20 minutes" was for that evening only.
ns.On("WS_READY", function()
    if ns.char.logoutAt and time() > ns.char.logoutAt + 15 * 60 then ns.char.logoutAt = nil end
end)

ns.loaded.Session = true

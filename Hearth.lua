-- Hearth: suggests an inn to set your Hearthstone at when that saves a long trip later.
-- For the inns the route passes, it compares the best later use of the Hearthstone from
-- there with the best use from where it is set now. The stop joins the route when the
-- difference, less the detour, reaches "Suggest an inn when it saves" (hearthMinutes).
-- The planner adds it once the order is final (P.AddInn). Binding is always your click.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local He = {}
ns.Hearth = He

He.BIND = -9
local USE_SECONDS = 60       -- cast, loading screen and a margin, as in Graph.lua
local COOLDOWN = 3600
local AHEAD = 3 * 3600       -- later steps are too likely to change
local MAX_DETOUR = 300
local SAME_PLACE = 150       -- yards

-- World point of where the Hearthstone is set, or nil when Waystride has not seen it.
function He.Point()
    local h = ns.char and ns.char.hearth
    return h and h.map and Geo.FromUiMap(h.map, h.mx, h.my) or nil
end

function He.BoundAt(point)
    local p = He.Point()
    return p ~= nil and point ~= nil and p.c == point.c and Geo.Distance(p, point) <= SAME_PLACE
end

-- The most seconds one use from `home` saves on a leg of the route, from step `first` on.
-- legs[i] = { from, to, start, cost, index }.
local function bestUse(legs, home, first, ready, level)
    local best, at = 0, nil
    for _, l in ipairs(legs) do
        if l.index >= first and l.start >= ready and l.start <= AHEAD and l.cost > USE_SECONDS then
            local saved = l.cost - USE_SECONDS - Geo.TravelTime(home, l.to, level)
            if saved > best then best, at = saved, l.index end
        end
    end
    return best, at
end

-- The inn worth setting the Hearthstone at: { stop, index }, or nil.
-- spot(stop) returns the cheapest place in the route and the seconds it adds.
function He.Suggest(steps, from, level, spot)
    local need = (ns.profile.hearthMinutes or 0) * 60
    local wait = need > 0 and from and ns.Graph.HearthWait()
    if not wait then return nil end

    local legs, t, pos = {}, 0, from
    for i, st in ipairs(steps) do
        if st.point and not st.anywhere then
            local cost = Geo.TravelTime(pos, st.point, level)
            -- The trip from where you stand may already use the Hearthstone.
            if i == 1 and wait == 0 and He.Point() then
                local quick = Geo.TravelTime(from, st.point, level, true)
                if quick < cost - 1 then cost, wait = quick, COOLDOWN end
            end
            legs[#legs + 1] = { to = st.point, start = t, cost = cost, index = i }
            t, pos = t + cost, st.point
        end
        t = t + (st.work or 0)
        if t > AHEAD then break end
    end
    if #legs < 2 then return nil end

    local home = He.Point()
    local now = home and bestUse(legs, home, 2, wait, level) or 0
    local best, bestNet
    for _, inn in ipairs(ns.Services.NearRoute("INNKEEPER", steps, from, level, MAX_DETOUR, 4, function(m)
        return (ns.char.innSkip and ns.char.innSkip[m.npc]) or He.BoundAt(m.point)
    end)) do
        local stop = { quest = He.BIND, kind = "bind", point = inn.point, npc = inn.npc, work = 15 }
        local index, added = spot(stop)
        if index and added <= MAX_DETOUR then
            local saved, leg = bestUse(legs, inn.point, index + 1, wait, level)
            local net = saved - now - added
            if leg and net >= need and (not bestNet or net > bestNet) then best, bestNet = { stop = stop, index = index }, net end
        end
        ns.Util.Yield()
    end
    if not best then return nil end
    local stop = best.stop
    local name = ns.Data.NpcName(stop.npc)
    stop.point = Geo.Copy(stop.point)
    stop.point.name, stop.point.npc, stop.point.who = name, stop.npc, "npc"
    stop.saves = bestNet
    stop.title = "Set your Hearthstone"
    stop.action = string.format("Talk to %s: saves about %d min later", tostring(name), math.floor(bestNet / 60 + 0.5))
    return best
end

-- Right-click on the card: leave this inn out.
function He.Skip(npc)
    ns.char.innSkip = ns.char.innSkip or {}
    ns.char.innSkip[npc] = true
end
function He.Unskip() ns.char.innSkip = nil end

ns.On("HEARTHSTONE_BOUND", function()
    ns.Fire("WS_PROGRESS")
    ns.Fire("WS_REPLAN", "hearth")
end)

-- The game knows the name of the place the Hearthstone is set to, but not where it is.
-- Set somewhere else while Waystride was off: forget the old spot. Standing in the place
-- it is set to: remember it.
local function check()
    local name = GetBindLocation and GetBindLocation()
    if not ns.char or not ns.Util.Usable(name) or type(name) ~= "string" or name == "" then return end
    local h = ns.char.hearth
    if h and h.name and h.name ~= name then
        ns.char.hearth, h = nil, nil
        ns.Graph.Invalidate()
    end
    local here = GetSubZoneText and GetSubZoneText()
    if not h and ns.Util.Usable(here) and here == name then ns.Harvester.RecordHearth() end
end
He.Check = check
ns.On("WS_READY", check)
for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do ns.On(event, check) end

ns.loaded.Hearth = true

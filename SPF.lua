-- SPF: optional bridge to Shortest Path Forever (cjber, GPL-3.0-or-later).
--
-- When Shortest Path Forever is installed, Waystride hands it the next few steps
-- of the route through its public API (ShortestPathForever.API, version 1 or 2).
-- Shortest Path then plans the actual journey: walking paths over real terrain,
-- flights, boats, zeppelins, the tram, portals and the Hearthstone, with
-- directions in the objective tracker and the route drawn on both maps.
--
-- Stops are held: Shortest Path does not move past a stop on arrival, because
-- Waystride decides when a step is done (quest accepted, objectives finished,
-- quest turned in) and then sends the next stops.

local addonName, ns = ...
if ns.disabled then return end

local OWNER = addonName
local B = { lastKey = nil, pending = false }
ns.SPF = B

local function api()
    local spf = rawget(_G, "ShortestPathForever")
    local a = spf and spf.API
    if type(a) ~= "table" then return nil end
    -- The API asks callers to accept versions 1 and 2 and refuse anything newer.
    if a.version ~= 1 and a.version ~= 2 then return nil end
    return a
end

function B.Available()
    local a = api()
    return a ~= nil and type(a.NavigateRoute) == "function"
end

local OBJECTIVE_RADIUS = 60 -- yards: inside this, Shortest Path stops giving walking directions

local function stopFor(step)
    local p = step.point
    if not p or not p.map or step.anywhere then return nil end
    local stop = {
        map = p.map, x = p.mx / 100, y = p.my / 100,
        title = ns.Planner.Describe(step),
        hold = true,
    }
    if step.kind == "objective" then
        stop.questID = step.quest
        stop.radius = OBJECTIVE_RADIUS
    elseif step.kind == "turnin" then
        stop.handins = { step.quest }
    end
    return stop
end

local function keyFor(stops)
    local parts = {}
    for i, st in ipairs(stops) do
        parts[i] = string.format("%d:%.4f:%.4f:%s", st.map, st.x, st.y, st.title)
    end
    return table.concat(parts, "|")
end

-- Send the next steps. Returns true when Shortest Path is guiding them.
function B.Push(plan)
    local a = api()
    if not a then return false end
    local stops = {}
    local want = math.max(1, ns.profile.spfStops or 3)
    for _, step in ipairs(plan and plan.steps or {}) do
        local st = stopFor(step)
        if st then stops[#stops + 1] = st end
        if #stops >= want then break end
    end
    if #stops == 0 then
        B.Cancel()
        return false
    end
    local key = keyFor(stops)
    if key == B.lastKey then return true end
    if InCombatLockdown() then
        B.pending = true
        return true
    end
    local ok, started = pcall(a.NavigateRoute, OWNER, stops)
    if ok and started then
        B.lastKey = key
        B.pending = false
        return true
    end
    return false
end

-- One place, for a clicked step.
function B.PushPoint(point, title)
    local a = api()
    if not a or not point or not point.map then return false end
    if InCombatLockdown() then return false end
    local ok, started = pcall(a.NavigateRoute, OWNER, {
        { map = point.map, x = point.mx / 100, y = point.my / 100, title = title, hold = true },
    })
    if ok and started then B.lastKey = "manual" return true end
    return false
end

function B.Cancel()
    local a = api()
    if a and B.lastKey and type(a.Cancel) == "function" then pcall(a.Cancel, OWNER) end
    B.lastKey = nil
end

-- Travel seconds from where you stand to a point, as Shortest Path estimates them.
function B.Estimate(point)
    local a = api()
    if not a or type(a.Estimate) ~= "function" or not point or not point.map then return nil end
    if (a.minor or 0) < 13 and a.version == 2 then return nil end
    local ok, secs = pcall(a.Estimate, "player", nil, nil, point.map, point.mx / 100, point.my / 100)
    if ok and type(secs) == "number" then return secs end
    return nil
end

-- Where Shortest Path's planned flight lands, so auto flight picks the same one.
function B.FlightTarget()
    local a = api()
    if not a or type(a.Journey) ~= "function" then return nil end
    local ok, j = pcall(a.Journey)
    if not ok or type(j) ~= "table" or j.owner ~= OWNER then return nil end
    for _, leg in ipairs(j.legs or {}) do
        if leg.mode == "flight" and leg.to and leg.to.map then
            return ns.Geo.FromUiMap(leg.to.map, leg.to.x * 100, leg.to.y * 100)
        end
        if leg.mode ~= "walk" then break end
    end
    return nil
end

-- With Waypoint UI loaded, Shortest Path's own arrow can be hidden: it keeps moving
-- the game's user waypoint along each bend of the route, and Waypoint UI draws it.
function B.ApplyArrowPreference()
    local a = api()
    if not a or type(a.SetArrowShown) ~= "function" then return end
    local hide = ns.profile.spfHideArrow and ns.Nav.WaypointUILoaded()
    pcall(a.SetArrowShown, OWNER, not hide)
end

ns.On("WS_READY", function() C_Timer.After(3, B.ApplyArrowPreference) end)

-- Combat blocked a push: send it once combat ends.
ns.On("PLAYER_REGEN_ENABLED", function()
    if B.pending and ns.Nav.Provider() == "spf" then
        B.lastKey = nil
        B.Push(ns.Planner.plan)
    end
end)

ns.loaded.SPF = true

-- Travel: flight paths.
--
-- When the next step is far enough that flying is faster, the arrow points at the
-- flight master first. When you open a flight map, Waystride picks the
-- destination that gets you to the next step fastest and takes the flight.
-- Hold Shift while opening the flight map to choose yourself. Turn it off in
-- settings or with /ws autoflight off.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local T = {}
ns.Travel = T

local plannedFlightTarget   -- defined further down, used by the flight map handler

local NEAR_NODE = 45      -- yards: close enough to the flight master to count as there
local MIN_SAVING = 30     -- seconds: only fly when it saves at least this much

-- The step whose location we are travelling to.
local function target()
    return ns.Planner.NextLocated(ns.Planner.plan)
end

-- Best flight from the open flight map, or nil when walking is as good.
function T.ChooseFlight(nodes, mapId, here, dest, level)
    local current
    local reachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable
    local currentState = Enum and Enum.FlightPathState and Enum.FlightPathState.Current
    local candidates = {}
    for _, node in ipairs(nodes) do
        local px, py = node.position:GetXY()
        local point = Geo.FromUiMap(mapId, px * 100, py * 100)
        if point then
            point.name, point.slot = node.name, node.slotIndex
            if node.state == currentState then
                current = point
            elseif node.state == reachable then
                candidates[#candidates + 1] = point
            end
        end
    end
    if not current then return nil end
    local p = ns.profile
    local speed = Geo.GroundSpeed(level)
    local walk = Geo.Distance(here, dest) / speed
    if dest.c ~= here.c then walk = math.huge end
    local best, bestTime
    for _, node in ipairs(candidates) do
        if node.c == dest.c then
            local t = Geo.Distance(current, node) / p.flightSpeed + 25 + Geo.Distance(node, dest) / speed
            if not bestTime or t < bestTime then best, bestTime = node, t end
        end
    end
    if best and bestTime + MIN_SAVING < walk then return best, bestTime, walk end
    return nil
end

-- The reachable flight master on the open map nearest a point.
function T.NearestReachable(nodes, mapId, target)
    local reachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable
    local best, bestD
    for _, node in ipairs(nodes) do
        if node.state == reachable then
            local px, py = node.position:GetXY()
            local point = Geo.FromUiMap(mapId, px * 100, py * 100)
            if point then
                local d = Geo.Distance(point, target)
                if not bestD or d < bestD then
                    best, bestD = point, d
                    point.name, point.slot = node.name, node.slotIndex
                end
            end
        end
    end
    return best
end

ns.On("TAXIMAP_OPENED", function()
    if not ns.profile.autoFlight or IsShiftKeyDown() or ns.IsPaused() then return end
    if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and TakeTaxiNode) then return end
    local step = target()
    if not step then return end
    local mapId = (GetTaxiMapID and GetTaxiMapID()) or (C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    local nodes = mapId and C_TaxiMap.GetAllTaxiNodes(mapId)
    local here = Geo.PlayerPoint()
    if not nodes or not here then return end
    local node
    local planned = plannedFlightTarget(step)
    if planned then
        node = T.NearestReachable(nodes, mapId, planned)
    end
    node = node or T.ChooseFlight(nodes, mapId, here, step.point, ns.State.level)
    if not node or not node.slot then return end
    -- A short delay lets the flight map finish opening before we pick a node.
    C_Timer.After(0.3, function()
        if IsShiftKeyDown() then return end
        local ok = pcall(TakeTaxiNode, node.slot)
        if ok then
            ns.Print("Flying to " .. tostring(node.name) .. ". Hold Shift when talking to a flight master to choose yourself.")
        end
    end)
end)

local RIDES = { boat = true, zeppelin = true, tram = true, portal = true }

local function capital(t) return (t:gsub("^%l", string.upper)) end

-- What a hop means in words.
local function hopText(h)
    local n = h.node
    if h.kind == "hearth" then return "Hearthstone to " .. tostring(ns.char.hearth and ns.char.hearth.name or "your inn") end
    if h.kind == "flight" then return "fly to " .. tostring(n.pt.name) end
    if RIDES[h.kind] then return h.kind .. " to " .. ns.Graph.ZoneName(n.outZ[1]) end
    return nil
end

-- Where the arrow should point for a step, and its label: the next place on the
-- way (a pass out of the zone, a dock, a flight master) or the step itself.
function T.ArrowTarget(step)
    if not step then return nil end
    local hops = ns.Planner.Hops(step)
    local me = Geo.PlayerPoint()
    for i, h in ipairs(hops) do
        if h.kind == "hearth" then
            return step.point, "Use your Hearthstone, then: " .. ns.Planner.Describe(step)
        end
        if h.kind == "walk" then
            local n = h.node
            local nextHop = hops[i + 1]
            local near = me and Geo.Distance(me, n.pt) <= NEAR_NODE
            if not near then
                if n.kind == "pass" then
                    local around = i == 1 and ns.Threat.Via(n.pt)
                    if around then return around, "Go around: danger ahead" end
                    return n.pt, capital(n.label)
                end
                if n.kind == "flight" then return n.pt, capital(n.label) .. (nextHop and hopText(nextHop) and (", " .. hopText(nextHop)) or "") end
                if RIDES[n.kind] then return n.pt, capital(n.label) end
                return n.pt, ns.Planner.Describe(step)
            elseif nextHop and nextHop.kind ~= "walk" then
                -- Standing at the dock or flight master: point at it and say what to take.
                return n.pt, capital(hopText(nextHop) or n.label)
            end
        end
    end
    local around = #hops == 0 and not step.anywhere and ns.Threat.Via(step.point)
    if around then return around, "Go around: danger ahead" end
    return step.point, ns.Planner.Describe(step)
end

-- Text for the step card's travel line, or nil when it is a plain walk.
function T.LegText(step)
    local parts = {}
    for _, h in ipairs(ns.Planner.Hops(step)) do
        local t = hopText(h)
        if t then parts[#parts + 1] = t end
    end
    if #parts == 0 then return nil end
    return capital(table.concat(parts, ", then "))
end

-- The flight destination to pick: Shortest Path's planned flight when it is guiding,
-- else the flight in Waystride's own path, else the node nearest the step.
function plannedFlightTarget(step)
    local spf = ns.SPF and ns.SPF.FlightTarget and ns.SPF.FlightTarget()
    if spf then return spf end
    for _, h in ipairs(ns.Planner.Hops(step)) do
        if h.kind == "flight" then return h.node.pt end
    end
    return nil
end
T.plannedFlightTarget = plannedFlightTarget

-- Landing changes everything about distance; replan on arrival.
ns.On("PLAYER_CONTROL_GAINED", function()
    if UnitOnTaxi and not UnitOnTaxi("player") then ns.Fire("WS_REPLAN", "landed") end
end)

ns.loaded.Travel = true

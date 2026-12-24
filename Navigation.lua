-- Navigation: points a "GPS" arrow at the current step.
--
-- Providers, chosen by the "arrow" setting:
--   auto     Shortest Path Forever if installed, else TomTom's Crazy Arrow, else Blizzard's waypoint
--   spf      Shortest Path Forever: full journey planning with terrain-aware paths
--   tomtom   TomTom only
--   blizzard The client's user waypoint with super-tracking (on-screen marker and distance;
--            Waypoint UI shows this one as its 3D navigator)
--   own      Waystride's small built-in arrow
--   off      no arrow, steps only

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local N = { current = nil }
ns.Nav = N

-- TomTom ------------------------------------------------------------------------

local tomtomUid

local function tomtomAvailable()
    return TomTom and TomTom.AddWaypoint and true or false
end

local function tomtomClear()
    if tomtomUid and TomTom and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid)
    end
    tomtomUid = nil
end

local function tomtomSet(point, title)
    tomtomClear()
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, point.map, point.mx / 100, point.my / 100, {
        title = title, from = "Waystride", persistent = false,
        minimap = true, world = true, crazy = true, silent = true,
    })
    if ok and uid then
        tomtomUid = uid
        if TomTom.SetCrazyArrow then
            local arrival = TomTom.profile and TomTom.profile.arrow and TomTom.profile.arrow.arrival or 15
            pcall(TomTom.SetCrazyArrow, TomTom, uid, arrival, title)
        end
        return true
    end
    return false
end

-- Blizzard user waypoint --------------------------------------------------------

local blizzardSet = false

local function blizzardClear()
    if blizzardSet and C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
    blizzardSet = false
end

local function blizzardSetPoint(point)
    if not C_Map.SetUserWaypoint or not UiMapPoint then return false end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(point.map) then return false end
    local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(point.map, point.mx / 100, point.my / 100))
    if not ok then return false end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
    blizzardSet = true
    return true
end

-- Built-in arrow ----------------------------------------------------------------

local arrow = CreateFrame("Frame", "WaystrideArrow", UIParent)
arrow:SetSize(56, 70)
arrow:SetPoint("TOP", UIParent, "TOP", 0, -120)
arrow:SetMovable(true)
arrow:EnableMouse(true)
arrow:RegisterForDrag("LeftButton")
arrow:SetScript("OnDragStart", arrow.StartMoving)
arrow:SetScript("OnDragStop", arrow.StopMovingOrSizing)
arrow:SetClampedToScreen(true)
arrow:Hide()

local tex = arrow:CreateTexture(nil, "ARTWORK")
tex:SetSize(48, 48)
tex:SetPoint("TOP")
tex:SetTexture("Interface\\Minimap\\MinimapArrow")
tex:SetVertexColor(0.4, 0.8, 1)

local label = arrow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
label:SetPoint("TOP", tex, "BOTTOM", 0, -2)
label:SetWidth(220)

-- East and north unit vectors of the player's map, expressed in world space.
-- Avoids guessing which way the world axes run.
local function mapAxes(uiMap, mx, my)
    local o = Geo.FromUiMap(uiMap, mx, my)
    local e = Geo.FromUiMap(uiMap, mx + 1, my)
    local s = Geo.FromUiMap(uiMap, mx, my + 1)
    if not (o and e and s) then return nil end
    local ex, ey = e.x - o.x, e.y - o.y
    local nx, ny = o.x - s.x, o.y - s.y
    local el = math.sqrt(ex * ex + ey * ey)
    local nl = math.sqrt(nx * nx + ny * ny)
    if el == 0 or nl == 0 then return nil end
    return ex / el, ey / el, nx / nl, ny / nl
end

local elapsed = 0
arrow:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < 0.05 then return end
    elapsed = 0
    local target = N.current and N.current.point
    local me = Geo.PlayerPoint()
    local facing = GetPlayerFacing and GetPlayerFacing()
    if not target or not me or not ns.Util.Usable(facing) or not facing or me.c ~= target.c then
        tex:SetAlpha(0.3)
        label:SetText(N.current and N.current.title or "")
        return
    end
    local ex, ey, nx, ny = mapAxes(me.map, me.mx, me.my)
    if not ex then return end
    local dx, dy = target.x - me.x, target.y - me.y
    local east = dx * ex + dy * ey
    local north = dx * nx + dy * ny
    -- Facing is radians counterclockwise from north; so is this bearing.
    local bearing = math.atan2(-east, north)
    tex:SetRotation(bearing - facing)
    tex:SetAlpha(1)
    local dist = math.sqrt(dx * dx + dy * dy)
    label:SetText(string.format("%s\n%d yd", N.current.title or "", dist))
end)

-- Public ------------------------------------------------------------------------

-- Waypoint UI draws the game's super-tracked waypoint as a 3D marker, so the
-- Blizzard waypoint is the best target when it is loaded.
function N.WaypointUILoaded()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return isLoaded and (isLoaded("WaypointUI") or isLoaded("Waypoint UI")) and true or false
end

local function provider()
    local mode = ns.profile.arrow
    local spf = ns.SPF and ns.SPF.Available()
    if mode == "auto" then
        if spf then return "spf" end
        if N.WaypointUILoaded() then return "blizzard" end
        return tomtomAvailable() and "tomtom" or "blizzard"
    end
    if mode == "spf" and not spf then return tomtomAvailable() and "tomtom" or "blizzard" end
    if mode == "tomtom" and not tomtomAvailable() then return "blizzard" end
    return mode
end

function N.Clear(keepSpf)
    tomtomClear()
    blizzardClear()
    arrow:Hide()
    if not keepSpf and ns.SPF then ns.SPF.Cancel() end
    N.current = nil
end

function N.Point(point, title)
    if not point or not point.map then N.Clear() return end
    local c = N.current
    if c and c.point == point then return end
    N.Clear()
    N.current = { point = point, title = title }
    local which = provider()
    if which == "off" then return end
    if which == "spf" and ns.SPF.PushPoint(point, title) then return end
    if which == "tomtom" and tomtomSet(point, title) then return end
    if which == "own" then arrow:Show() return end
    if not blizzardSetPoint(point) then
        -- Some maps refuse user waypoints; the built-in arrow still works there.
        arrow:Show()
    end
end

function N.Provider()
    return provider()
end

-- Point at the next located step, or at the flight master when flying is faster.
function N.Refresh(plan)
    plan = plan or ns.Planner.plan
    if ns.IsPaused() then N.Clear() return end
    if provider() == "spf" then
        -- Shortest Path plans the journey to the next few steps itself.
        N.Clear(true)
        if ns.SPF.Push(plan) then return end
    elseif ns.SPF then
        ns.SPF.Cancel()
    end
    local step = ns.Planner.NextLocated(plan)
    if not step then N.Clear() return end
    local point, title = ns.Travel.ArrowTarget(step)
    N.Point(point, title)
end

ns.On("WS_PLAN_UPDATED", function(plan) N.Refresh(plan) end)
ns.On("WS_PAUSE", function() N.Refresh() end)
ns.On("ZONE_CHANGED", function() N.Refresh() end)

ns.loaded.Navigation = true

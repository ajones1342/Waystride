-- Pet skill route (hunters): which beasts to tame for a while to learn the skills your own
-- pets can use. The Houndmaster addon decides what to learn and keeps track of it; here its
-- steps become the route, with travel times from our graph. Without Houndmaster nothing shows.
local addonName, ns = ...
local T = {}
ns.Taming = T
local U, Geo = ns.Util, ns.Geo

T.STEP = -300 -- special quest ids -301, -302, ... in the order of the route
local HARDCORE_LEAD = 2 -- levels: you hold the beast's attention for the whole cast, without a pet
-- The other faction's starting zones, full of guards and nothing for you.
local ENEMY_START = { Alliance = { [1411] = true, [1412] = true, [1420] = true }, Horde = { [1426] = true, [1429] = true, [1438] = true } }

-- Houndmaster's door for other addons, or nil.
function T.Api()
    local api = rawget(_G, "HoundmasterAPI")
    return type(api) == "table" and api.Steps and api.SetGuide and api or nil
end

-- Houndmaster has a route going, whether or not it is the one shown here.
function T.Waiting()
    local api = T.Api()
    return api ~= nil and api.Active() == true
end

function T.Active() return ns.char ~= nil and ns.char.taming == true and T.Waiting() end

-- A pet tamed only to learn from: not one to level.
function T.TempPet()
    local api = T.Api()
    return api ~= nil and api.TempPet ~= nil and api.TempPet() == true
end

local points = {}
local function world(p)
    if not p or not (p.map and p.x and p.y) then return nil end
    local key = p.map .. ":" .. p.x .. ":" .. p.y
    if points[key] == nil then
        local w = Geo.FromUiMap(p.map, p.x, p.y)
        if w then w.area = Geo.AreaForUiMap(p.map) end
        points[key] = w or false
    end
    return points[key] or nil
end

-- What Houndmaster asks while it puts the beasts in order. None of these may yield: it calls
-- them protected.
local guide = {}
function guide.travel(a, b)
    local from, to = world(a), world(b)
    if not from or not to then return nil end
    local ok, t = U.Try(Geo.TravelTime, from, to, ns.State.level)
    return ok and t or nil
end

function guide.allowed(npc, map)
    local faction = ns.State.faction
    if ENEMY_START[faction] and ENEMY_START[faction][map] then return false end
    local info = ns.NpcIndex.info and ns.NpcIndex.info[npc]
    if info and info.friendly and ns.NpcIndex.OffLimits(info.friendly, faction) then return false end
    return true
end

function guide.stable(from)
    local at = world(from) or Geo.PlayerPoint()
    local ok, svc = U.Try(ns.NpcIndex.NearestService, at, "STABLEMASTER", ns.State.level, ns.State.faction)
    if not ok or not svc then return nil end
    return { map = svc.point.map, x = svc.point.mx, y = svc.point.my, name = svc.name, npc = svc.npc }
end

function guide.level()
    local level = ns.State.level or 1
    return ns.GetMode() == "hardcore" and level - HARDCORE_LEAD or level
end

guide.yield = U.Yield

-- The route's steps, or nil when there is none any more.
function T.Build()
    local api = T.Api()
    if not api or not api.Active() then return nil end
    local steps = {}
    for i, s in ipairs(api.Steps()) do
        local p = world(s.point)
        if p then
            p = Geo.Copy(p)
            p.name, p.npc, p.who = s.point.name, s.point.npc, "npc"
        end
        steps[i] = { quest = T.STEP - i, kind = "taming", point = p, anywhere = p == nil or nil, work = s.work or 30,
                     title = s.title, action = s.action, note = s.note, beast = s.beast, mob = s.name, hm = s }
    end
    return #steps > 0 and steps or nil
end

-- Makes Houndmaster's route the one you follow.
function T.Follow()
    if not T.Waiting() then return false end
    local c = ns.char
    c.focus, c.cleanup, c.explore, c.farm = nil, nil, nil, nil
    c.taming = true
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
    return true
end

function T.Skip(questId)
    local api, plan = T.Api(), ns.Planner.plan
    for _, st in ipairs(api and plan and plan.steps or {}) do
        if st.quest == questId and st.hm then
            api.Skip(st.hm)
            ns.Fire("WS_REPLAN", "skip")
            return true
        end
    end
    return false
end

function T.Command(arg)
    local api = T.Api()
    if ns.State.classFile ~= "HUNTER" then ns.Print("The pet skill route is for hunters.") return end
    if not api then ns.Print("The pet skill route comes from the Houndmaster addon, version 0.7 or newer. It is not loaded.") return end
    if arg == "stop" or arg == "off" then
        if not api.Stop() then ns.Print("The pet skill route is not on.") end
    elseif arg == "start" then
        if not T.Follow() then api.Start() end
    else api.Show() end
end

function T.Changed(what)
    if not ns.char then return end
    if what == "start" then T.Follow()
    elseif what == "stop" then
        if ns.char.taming then
            ns.char.taming = nil
            ns.Planner.fresh = true
            ns.Planner.Replan(false, false)
        end
    elseif T.Active() then ns.Fire("WS_REPLAN", "taming") end
end

function T.Connect()
    local api = T.Api()
    if not api or T.connected == api then return false end
    T.connected = api
    api.SetGuide(guide)
    api.OnChange(T.Changed)
    return true
end
T.guide = guide
ns.On("PLAYER_LOGIN", T.Connect)

ns.loaded.Taming = true

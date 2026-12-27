-- Learn: how fast this character really is. It follows the step you are on across
-- replans and times the way there and the work on the spot. Travel, kills, item drops
-- and things to pick up each get their own factor against the planner's estimate, kept
-- per character and used once there are a few samples. Stall.lua reads the same clock.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local L = { head = nil }
ns.Learn = L

local TICK = 2
local ARRIVED = 60          -- yards from the step's point
local AT_WORK = 150         -- this close to it, or to where you last made progress
local MIN_SAMPLES, MAX_SAMPLES = 5, 20
local RANGE = { travel = { 0.8, 1.6 }, kill = { 0.6, 1.8 }, item = { 0.6, 1.8 }, object = { 0.6, 1.8 } }

local function store()
    ns.char.speed = ns.char.speed or {}
    return ns.char.speed
end

-- Actual time over estimated time for one kind: 1 until there are enough samples.
-- In steps of 0.05, so travel times stay cached between small changes.
function L.Factor(kind)
    if not ns.char or ns.profile.learnSpeed == false then return 1 end
    local s, r = ns.char.speed and ns.char.speed[kind], RANGE[kind]
    if not s or not r or s.n < MIN_SAMPLES then return 1 end
    return ns.Util.Clamp(ns.Util.Round(s.ratio, 0.05), r[1], r[2])
end

function L.Sample(kind, actual, planned)
    if not RANGE[kind] or not planned or planned < 20 or not actual or actual <= 0 then return end
    local x = actual / planned
    if x < 0.2 or x > 5 then return end -- a detour, a break, or a wrong estimate
    local all = store()
    local s, before = all[kind] or { ratio = 1, n = 0 }, L.Factor(kind)
    s.n = math.min(s.n + 1, MAX_SAMPLES)
    s.ratio = s.ratio + (x - s.ratio) / s.n
    all[kind] = s
    -- Travel times are remembered; a new speed makes the old ones wrong.
    if kind == "travel" and L.Factor(kind) ~= before and ns.Graph then ns.Graph.Invalidate() end
end

function L.Reset() ns.char.speed = nil if ns.Graph then ns.Graph.Invalidate() end end

function L.Key(step) return tostring(step.kind) .. ":" .. tostring(step.quest) .. ":" .. tostring(step.index or "") end

-- Units done on the step's objective, from the quest log.
local function done(step)
    local a = step.quest and ns.State.active[step.quest]
    local rec = a and ns.Data.Get(step.quest)
    if not a or not rec then return 0 end
    if #a.objectives == #rec.objectives and a.objectives[step.index or 0] then return a.objectives[step.index].have or 0 end
    local n = 0
    for _, o in ipairs(a.objectives) do n = n + (o.have or 0) end
    return n
end

local function baseSpeed(level)
    local p = ns.profile
    return p.runSpeed * (level >= p.mountLevel and p.mountSpeedMult or 1)
end

-- Follow the step at the head of the route. A replan that keeps it keeps the clock.
function L.Follow()
    local step = ns.Planner.plan and ns.Planner.plan.steps[1]
    if not step then L.head = nil return end
    local key = L.Key(step)
    if L.head and L.head.key == key then L.head.step = step return end
    local h = { key = key, step = step, going = 0, onSpot = 0, idle = 0, have = 0, start = 0 }
    if step.kind == "objective" then
        h.have = done(step)
        h.start = h.have
        h.left = step.left
        if step.work and not step.unknown and not ns.Harvester.ObjectiveSeconds(step.quest, step.index) then
            h.planned = step.work / L.Factor(step.objKind or "")
        end
    end
    local me = not step.anywhere and step.point and Geo.PlayerPoint()
    if me and me.map and me.map == step.point.map then
        local d = Geo.Distance(me, step.point) - ARRIVED
        if d > 0 then h.travel = d / baseSpeed(ns.State.level) else h.arrived = true end
    end
    L.head = h
end

local function away()
    if ns.IsPaused() then return true end
    local afk = UnitIsAFK and UnitIsAFK("player")
    if ns.Util.Usable(afk) and afk then return true end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return true end
    if UnitOnTaxi and UnitOnTaxi("player") then return true end
    return IsInInstance and IsInInstance() and true or false
end

function L.Tick(dt)
    local h = L.head
    if not h or not ns.char or away() then return end
    local p, me = h.step.point, Geo.PlayerPoint()
    if not p or h.step.anywhere or not me then return end
    local d = Geo.Distance(me, p)
    if not h.arrived then
        h.going = h.going + dt
        if d <= ARRIVED then h.arrived = true end
    end
    if h.step.kind ~= "objective" then return end
    local have = done(h.step)
    if have > h.have then
        h.have, h.idle, h.last, h.arrived = have, 0, me, true
    end
    if d <= AT_WORK or (h.last and Geo.Distance(me, h.last) <= AT_WORK) then
        h.onSpot, h.idle = h.onSpot + dt, h.idle + dt
    end
    if ns.Stall then ns.Stall.Watch(h) end
end

function L.Finish(step)
    local h = L.head
    if not h or h.key ~= L.Key(step) then return end
    if h.travel and h.arrived then L.Sample("travel", h.going, h.travel) end
    if h.planned and h.onSpot > 0 then L.Sample(step.objKind, h.onSpot, h.planned) end
    L.head = nil
end

-- What was learned, in words: { "travel 15% slower than planned (8 steps)", ... }.
local NAMES = { travel = "Travel", kill = "Kills", item = "Item drops", object = "Things to pick up" }
function L.Lines()
    local out = {}
    for _, kind in ipairs({ "travel", "kill", "item", "object" }) do
        local s = ns.char.speed and ns.char.speed[kind]
        if s then
            local pct = math.floor((s.ratio - 1) * 100 + 0.5)
            out[#out + 1] = string.format("%s: %s (%d step%s%s)", NAMES[kind],
                pct == 0 and "as planned" or string.format("%d%% %s than planned", math.abs(pct), pct > 0 and "slower" or "faster"),
                s.n, s.n == 1 and "" or "s", s.n < MIN_SAMPLES and ", not used yet" or "")
        end
    end
    return out
end

ns.On("WS_STEP_DONE", function(step) L.Finish(step) end)
ns.On("WS_PLAN_UPDATED", function() L.Follow() end)
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(TICK, function() L.Tick(TICK) end) end

ns.loaded.Learn = true

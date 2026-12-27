-- LevelUp: when and where the route levels you up, from the XP of its turn-ins and kills.
-- With that known, a hand-in can come a little earlier so you level before a town instead
-- of just after it: before the class trainer when the next level brings new spells, or
-- where quests open up at the next level. The visit to the trainer is planned ahead too.

local _, ns = ...
if ns.disabled then return end

local Geo, Sc = ns.Geo, ns.Score
local LU = {}
ns.LevelUp = LU

local TRAIN_DETOUR = 8 * 60   -- farther than this, the trainer waits until you level
local OPENED = 40             -- seconds a quest opening right where you are is worth
local HERE = 150              -- yards
local MOVE_COST = 180         -- the most travel a hand-in may add
local GAIN = 45               -- the least a move has to win
local TRIES = 10

-- XP still needed for the next level, or nil.
function LU.Need()
    local xp, max = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
    if not ns.Util.Usable(xp) or not ns.Util.Usable(max) or type(xp) ~= "number" or type(max) ~= "number" or max <= 0 then return nil end
    return math.max(0, max - xp)
end

-- Quest XP and kill XP a step gives.
function LU.StepXP(step, level)
    local rec = step.quest and step.quest > 0 and ns.Data.Get(step.quest)
    if not rec then return 0, 0 end
    if step.kind == "turnin" then return Sc.XP(rec, level), 0 end
    local o = step.kind == "objective" and rec.objectives and rec.objectives[step.index or 0]
    if not o or (o.kind ~= "kill" and (o.kind ~= "item" or o.how == "object" or o.how == "vendor")) then return 0, 0 end
    local n = step.left or o.need or 1
    if o.kind == "item" then n = n / ns.profile.defaultDropRate end
    return 0, n * Sc.KillXP(o.mobLevel, level)
end

-- The step at which the route takes you to the next level, or nil. xp: steps' XP, if known.
function LU.DingAt(steps, level, need, known)
    local rested, total = Sc.Rested(), 0
    for i, st in ipairs(steps) do
        local v = known and known[st]
        if not v then
            local quest, kill = LU.StepXP(st, level)
            v = { quest, kill }
            if known then known[st] = v end
        end
        local extra = math.min(rested, v[2])
        rested = rested - extra
        total = total + v[1] + v[2] + extra
        if total >= need then return i end
    end
end

-- Where quests start that open at the next level: { point, ... }.
function LU.Opens(level)
    local out = {}
    for id, idx in pairs(ns.Data.index) do
        if idx.minLevel == level + 1 and not ns.State.active[id] and ns.Filter.Prefilter(id, idx, level + 1) then
            local okCall, ok, _, rec = ns.Util.Try(ns.Filter.Check, id, level + 1)
            if okCall and ok and rec and rec.start and rec.start.x then out[#out + 1] = rec.start end
        end
    end
    ns.Util.Yield()
    return out
end

local function openedAfter(steps, at, opens)
    local n = 0
    for _, p in ipairs(opens) do
        for i = at, #steps do
            local q = steps[i].point
            if q and not steps[i].anywhere and Geo.Distance(p, q) <= HERE then n = n + 1 break end
        end
    end
    return n
end

-- Plans the level-up into a finished route. h: the planner's own tools { time, delta,
-- bounds, fits, first }. Returns true when steps changed.
function LU.Apply(steps, from, level, h)
    for _, st in ipairs(steps) do st.dings, st.opens = nil, nil end
    if not ns.profile.levelTiming or level >= (ns.State.maxLevel or 60) then return false end
    local need, known = LU.Need(), {}
    if not need then return false end
    local at = LU.DingAt(steps, level, need, known)
    if not at then return false end

    local Sv = ns.Services
    local trainer
    if ns.profile.trainStops and not ns.profile.trainFirst and (level + 1) % 2 == 0 and level + 1 >= 4
        and (ns.char.trainedLevel or 0) < level + 1 and not Sv.NeedsTraining(level) then
        local p = steps[at].point or from
        trainer = p and Sv.NearestTrainer(p, level)
    end
    local opens = LU.Opens(level)
    if not trainer and #opens == 0 then steps[at].dings = level + 1 return false end

    local stop = trainer and { quest = Sv.TRAIN, kind = "train", point = trainer, work = 40, atLevel = level + 1,
        title = "Class training", action = string.format("Train your level %d spells with %s", level + 1, tostring(trainer.name)) }
    -- The cheapest place for the trainer after the level-up, and its seconds.
    local function visit(list, ding)
        local pos, cost
        for i = ding + 1, #list + 1 do
            local d = h.delta(list, i, stop, from, level)
            if not cost or d < cost then pos, cost = i, d end
        end
        return pos, cost
    end
    local function rate(list, ding)
        local pos, cost, v = nil, 0, h.time(list, from, level)
        if stop then
            pos, cost = visit(list, ding)
            v = v + math.min(cost, TRAIN_DETOUR)
            if cost > TRAIN_DETOUR then pos = nil end
        end
        local n = openedAfter(list, ding, opens)
        return v - OPENED * n, pos, n
    end

    local best = { list = steps, at = at }
    best.value, best.pos, best.opens = rate(steps, at)
    -- Hand-ins after the level-up that could come before it at little cost.
    local moves = {}
    for i = at, #steps do
        local st = steps[i]
        if st.kind == "turnin" and not st.anywhere and not ns.State.timers[st.quest] then
            local lo = math.max(h.bounds(steps, i), h.first)
            local back = h.delta(steps, i + 1, st, from, level)
            for pos = lo, math.min(at, i - 1) do
                local add = h.delta(steps, pos, st, from, level)
                -- What leaving it out later saves is counted when the move is tried.
                if add <= MOVE_COST + st.work then moves[#moves + 1] = { i = i, pos = pos, add = add - back } end
            end
        end
    end
    table.sort(moves, function(a, b)
        if a.add ~= b.add then return a.add < b.add end
        if a.i ~= b.i then return a.i < b.i end
        return a.pos < b.pos
    end)
    local base = best.value
    for t = 1, math.min(TRIES, #moves) do
        local m, list = moves[t], {}
        for i, st in ipairs(steps) do list[i] = st end
        table.insert(list, m.pos, table.remove(list, m.i))
        local ding = h.fits(list) and LU.DingAt(list, level, need, known)
        if ding then
            local v, pos, n = rate(list, ding)
            if v < best.value and v <= base - GAIN then best = { list = list, at = ding, value = v, pos = pos, opens = n } end
        end
        ns.Util.Yield()
    end

    local changed = best.list ~= steps or best.pos ~= nil
    if best.list ~= steps then for i, st in ipairs(best.list) do steps[i] = st end end
    steps[best.at].dings = level + 1
    steps[best.at].opens = best.opens > 0 and best.opens or nil
    if best.pos then table.insert(steps, best.pos, stop) end
    return changed
end

function LU.CardLine(step)
    if not step.dings or step.dings ~= ns.State.level + 1 then return nil end
    return string.format("|cff9fe08fYou reach level %d here%s|r", step.dings,
        step.opens and string.format(", %d new quest%s nearby", step.opens, step.opens == 1 and "" or "s") or "")
end

ns.loaded.LevelUp = true

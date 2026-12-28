-- Pace: how fast you really level. Keeps, per character, the time played and XP earned
-- at each level and in each route mode, and works out XP per hour and the time left to
-- the level cap from them. Time while away (AFK) does not count. Shown in PacePanel.lua.

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local Pc = {}
ns.Pace = Pc

local TICK = 5
local NEW_SESSION = 15 * 60  -- a longer break than this starts a new session
local RECENT = 30            -- minutes
local MIN_SECS = 30 * 60     -- measured play needed before it replaces the route's own forecast
local BASIS = 3 * 3600       -- the estimate goes by about the last three hours of play

Pc.MODES = { "leveling", "main", "completionist", "picked", "dungeon", "paused" }
Pc.MODE_NAMES = { leveling = "Leveling", main = "Main quests", completionist = "Completionist",
                  picked = "Focus, cleanup, explore", dungeon = "Dungeons", paused = "Guidance paused" }

local function store()
    local s = ns.char.stats
    if not s then
        s = { levels = {}, modes = {}, recent = {} }
        ns.char.stats = s
    end
    return s
end

-- XP a kill or quest is worth grows with level, about like this (the XP of a mob of your
-- level). Dividing by it makes hours at different levels comparable.
local function worth(level) return 45 + 5 * level end

-- What you are doing now, for the comparison by mode.
function Pc.Mode()
    local inside = IsInInstance and IsInInstance()
    if inside then return "dungeon" end
    if ns.IsPaused() then return "paused" end
    local c = ns.char
    if c.focus or c.cleanup or c.explore or c.farm or c.taming or ns.Planner.turnIn then return "picked" end
    return ns.Main.Style()
end

-- Recording ---------------------------------------------------------------------------

local last          -- { xp, max, level }
local lastTick

local function bucket(list, key)
    local b = list[key]
    if not b then b = { secs = 0, xp = 0 }; list[key] = b end
    return b
end

local function session()
    local s, now = store(), time()
    if not s.session or now - (s.session.last or 0) > NEW_SESSION then
        s.session, s.recent = { secs = 0, xp = 0 }, {}
    end
    s.session.last = now
    return s.session
end

-- The minute of play being filled, newest last.
local function minute()
    local list = store().recent
    local m = list[#list]
    if not m or m.secs >= 60 then
        m = { secs = 0, xp = 0 }
        list[#list + 1] = m
        if #list > RECENT then table.remove(list, 1) end
    end
    return m
end

local function addTime(secs)
    local level = last and last.level or ns.State.level
    if not level or level >= (ns.State.maxLevel or 60) then return end
    local s = store()
    local sess, m = session(), minute()
    sess.secs, m.secs = sess.secs + secs, m.secs + secs
    local l = bucket(s.levels, level)
    l.secs = l.secs + secs
    local mode = bucket(s.modes, Pc.Mode())
    mode.secs = mode.secs + secs
    mode.norm = (mode.norm or 0) + secs * worth(level)
end

function Pc.Tick()
    local now = GetTime()
    local passed = lastTick and now - lastTick or 0
    lastTick = now
    if passed <= 0 or not ns.char or not last then return end
    local away = UnitIsAFK and UnitIsAFK("player")
    if U.Usable(away) and away then return end
    addTime(math.min(passed, 60)) -- a long loading screen, not an hour asleep
end

local function read()
    local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if not (U.Usable(xp) and U.Usable(max) and U.Usable(level)) or type(xp) ~= "number" or type(max) ~= "number" or max <= 0 then return nil end
    return xp, max, level
end

-- XP each level takes, as seen on this account. The rest is filled in by Pc.Need.
local function noteMax(level, max)
    if not WaystrideDB then return end
    WaystrideDB.xpMax = WaystrideDB.xpMax or {}
    WaystrideDB.xpMax[level] = max
end

function Pc.OnXP()
    local xp, max, level = read()
    if not xp or not ns.char then return end
    if not last then
        last = { xp = xp, max = max, level = level }
        return
    end
    local s = store()
    local function earn(amount, at)
        if amount <= 0 then return end
        local l = bucket(s.levels, at)
        l.xp = l.xp + amount
        local sess, m, mode = session(), minute(), bucket(s.modes, Pc.Mode())
        sess.xp, m.xp, mode.xp = sess.xp + amount, m.xp + amount, mode.xp + amount
    end
    -- The bar starting over is a level-up, even while the game still says the old level.
    if level > last.level or xp < last.xp then
        level = math.max(level, last.level + 1)
        earn(last.max - last.xp, last.level)
        bucket(s.levels, last.level).done = true
        earn(xp, level)
    else
        level = last.level
        earn(xp - last.xp, level)
    end
    last = { xp = xp, max = max, level = level }
    if UnitLevel("player") == level then noteMax(level, max) end
end

local function start()
    if not ns.char then return end
    local xp, max, level = read()
    if not xp then return end
    last, lastTick = { xp = xp, max = max, level = level }, GetTime()
    noteMax(level, max)
    -- Recording that starts inside a level only has the rest of it.
    local s = store()
    if not s.levels[level] and xp > 0 then bucket(s.levels, level).part = true end
end
Pc.Start = start

ns.On("WS_READY", start)
ns.On("PLAYER_XP_UPDATE", Pc.OnXP)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(1, Pc.OnXP) end)
ns.On("QUEST_TURNED_IN", function(_, xp)
    if not ns.char or not U.Usable(xp) or type(xp) ~= "number" or xp <= 0 then return end
    local level = last and last.level or ns.State.level
    if level >= (ns.State.maxLevel or 60) then return end
    local l = bucket(store().levels, level)
    l.quest = (l.quest or 0) + xp
end)
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(TICK, function() Pc.Tick() end) end

function Pc.Reset()
    ns.char.stats = nil
    last = nil
    start()
end

-- Reading it ----------------------------------------------------------------------------

local function perHour(b) return b and b.secs >= 60 and b.xp / b.secs * 3600 or nil end
Pc.PerHour = perHour

-- XP from the start of a level to the next. Seen on this account, or the classic
-- formula, scaled by the closest level seen when Forever's numbers differ.
local function formula(l)
    local diff = l <= 28 and 0 or l == 29 and 1 or l == 30 and 3 or l == 31 and 6 or 5 * (l - 30)
    return math.floor((8 * l + diff) * worth(l) / 100 + 0.5) * 100
end
function Pc.Need(level)
    local seen = WaystrideDB and WaystrideDB.xpMax or {}
    if seen[level] then return seen[level] end
    local near
    for l in pairs(seen) do
        if not near or math.abs(l - level) < math.abs(near - level) or (math.abs(l - level) == math.abs(near - level) and l > near) then near = l end
    end
    return formula(level) * (near and seen[near] / formula(near) or 1)
end

-- Your XP per hour for each unit of worth: from the last hours played, else what the
-- route promises. Returns the rate and "measured", "route" or nil.
local function rate()
    local levels, level = store().levels, last and last.level or ns.State.level
    local xp, norm, secs = 0, 0, 0
    for l = level, 1, -1 do
        local b = levels[l]
        if b then xp, norm, secs = xp + b.xp, norm + b.secs * worth(l), secs + b.secs end
        if secs >= BASIS then break end
    end
    if secs >= MIN_SECS and xp > 0 then return xp / norm, "measured" end
    local plan = ns.Planner.plan
    if plan and (plan.seconds or 0) > 0 and (plan.xp or 0) > 0 then
        return plan.xp / (plan.seconds * (ns.Planner.Accuracy() or 1)) / worth(level), "route"
    end
end

-- Seconds of play to the next level and to the cap: next, cap, basis. nil at the cap.
function Pc.Estimate()
    local level, cap = last and last.level or ns.State.level, ns.State.maxLevel or 60
    if not last or level >= cap then return nil end
    local r, basis = rate()
    if not r then return nil end
    local nextUp = (last.max - last.xp) / (r * worth(level))
    local total = nextUp
    for l = level + 1, cap - 1 do total = total + Pc.Need(l) / (r * worth(l)) end
    return nextUp, total, basis
end

function Pc.Session()
    local s = store()
    if not s.session or time() - (s.session.last or 0) > NEW_SESSION then return { secs = 0, xp = 0 } end
    return s.session
end

function Pc.Recent()
    local out = { secs = 0, xp = 0 }
    for _, m in ipairs(store().recent) do out.secs, out.xp = out.secs + m.secs, out.xp + m.xp end
    return out
end

-- Levels recorded, newest first: { level, secs, perHour, quest (share 0-1), part, done }.
function Pc.Levels()
    local out = {}
    for l, b in pairs(store().levels) do
        out[#out + 1] = { level = l, secs = b.secs, perHour = perHour(b), part = b.part, done = b.done,
                          quest = b.xp > 0 and math.min(1, (b.quest or 0) / b.xp) or nil }
    end
    table.sort(out, function(a, b) return a.level > b.level end)
    return out
end

-- Modes played: { mode, name, secs, perHour, versus }. versus: how much faster than your
-- average, with the level you were at taken out; only once there is enough to compare.
function Pc.ByMode()
    local modes = store().modes
    local xp, norm, played = 0, 0, 0
    for _, b in pairs(modes) do
        xp, norm = xp + b.xp, norm + (b.norm or 0)
        if b.secs >= MIN_SECS then played = played + 1 end
    end
    local out = {}
    for _, key in ipairs(Pc.MODES) do
        local b = modes[key]
        if b and b.secs >= 60 then
            out[#out + 1] = { mode = key, name = Pc.MODE_NAMES[key], secs = b.secs, perHour = perHour(b),
                              versus = played > 1 and b.secs >= MIN_SECS and xp > 0 and (b.xp / b.norm) / (xp / norm) - 1 or nil }
        end
    end
    return out
end

function Pc.FormatTime(secs)
    local m = math.floor((secs or 0) / 60 + 0.5)
    if m >= 6000 then return string.format("%dh", m / 60) end
    if m >= 60 then return string.format("%dh %02dm", m / 60, m % 60) end
    return m .. "m"
end
function Pc.FormatRate(r) return r and string.format("%.1fk", r / 1000) or "-" end

ns.loaded.Pace = true

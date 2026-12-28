-- Main quests mode: a zone's main quests set the route, and side quests close to
-- the way fill the gaps.
--
-- No quest data says which quests are "main". A quest counts as main when it
--   leads   sends you out of its zone into a higher level zone, or
--   top     is one of the highest XP quests of its zone, or
--   opens   has to be done first to unlock one of those.
--
-- The mode is per character (ns.char.mainQuests). It is one of three route modes:
-- leveling, main quests and completionist. The route is built by P.Build.
local _, ns = ...
if ns.disabled then return end

local M = {}
ns.Main = M
local U = ns.Util

M.TOP = 5             -- the highest XP quests of a zone that count, at most
M.LEAN_ZONE = 0.30   -- how far a character's own taste moves a zone's value
M.LEAN_QUEST = 0.20  -- and a single quest's
local TOP_SHARE = 5   -- and at most one in this many of the zone's quests
local ABOVE_ZONE = 5  -- a quest further above its zone's levels belongs to a later zone

-- Route modes -------------------------------------------------------------------

M.STYLES = { "leveling", "main", "completionist" }
M.STYLE_NAMES = { leveling = "Leveling", main = "Main quests", completionist = "Completionist" }

function M.On()
    return ns.char ~= nil and ns.char.mainQuests == true
end

-- On, and nothing you picked by hand is running instead.
function M.Active()
    return M.On() and not ns.Completionist.On() and not ns.char.focus and not ns.char.cleanup and not ns.char.explore and not ns.char.farm and not ns.char.taming
end

function M.Style()
    if ns.Completionist.On() then return "completionist" end
    return M.On() and "main" or "leveling"
end

function M.SetStyle(style)
    if not M.STYLE_NAMES[style] or style == M.Style() then return end
    if style == "completionist" then ns.Completionist.SetOn(true) return end
    if ns.Completionist.On() then ns.char.completionist.on = false end
    if style == "main" then
        ns.char.mainQuests = true
        ns.char.focus, ns.char.cleanup, ns.char.explore, ns.char.farm, ns.char.taming = nil, nil, nil, nil, nil
        ns.Print("Main quests mode on: quests that lead to higher zones and each zone's biggest quests come first, side quests on the way fill the gaps.")
    else
        ns.char.mainQuests = nil
        ns.Print("Leveling mode on: the fastest XP.")
    end
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

-- Which quests are main ------------------------------------------------------------

-- Levels of the zone an area lies in; nil for cities and zones without a range.
local function zoneLevels(area)
    local map = area and ns.Geo.UiMapForArea(area)
    if not map then return nil end
    local lo, hi = ns.Explore.Levels(map)
    if not lo or not hi or lo <= 0 or hi - lo >= 30 then return nil end
    return lo, hi
end

local function flags()
    local p = ns.profile
    if ns.GetMode() == "hardcore" then return p.hardcoreAllowElite and true or false, p.hardcoreAllowDungeon and true or false end
    return p.includeEliteQuests and true or false, p.includeDungeonQuests and true or false
end

local function repeatable(id)
    local ok, f = pcall(ns.LibQuestieDB.Quest.specialFlags, id)
    return ok and type(f) == "number" and f % 2 == 1
end

-- The record when this character could ever do the quest, whatever the level.
local function eligible(id, idx, elite, dungeon)
    local S = ns.State
    if idx.holiday or idx.startItem or idx.classes then return nil end
    if idx.races and not S.HasRace(idx.races) then return nil end
    if idx.factions and not idx.factions[S.faction] then return nil end
    if ns.Holiday and ns.Holiday.EventOf(id) then return nil end
    local rec = ns.Data.Get(id)
    if not rec or not rec.start or not rec.start.area or not rec.name then return nil end
    if not rec.level or rec.level <= 0 or rec.skill or rec.classQuest then return nil end
    if (rec.elite and not elite) or (rec.dungeon and not dungeon) then return nil end
    if ns.Completionist.OffLimits(rec.start.area) then return nil end
    if rec.start.npc then
        local ok, side = pcall(ns.LibQuestieDB.Npc.friendlyToFaction, rec.start.npc)
        local mine = S.faction == "Alliance" and "A" or "H"
        if ok and (side == "A" or side == "H") and side ~= mine then return nil end
    end
    if not ns.profile.pvpContent and ns.Filter.IsPvP(rec) then return nil end
    -- Repeatable hand-ins and the "Feralas Mission IV: ..." job boards are no story.
    if repeatable(id) or rec.name:find(" Mission [IVX]+:") then return nil end
    return rec
end

-- targets[id] = { kind = "leads", area } or { kind = "top", area }, for this
-- character. Goes through every quest once, so it is kept until something it
-- depends on changes. Runs inside the planner coroutine.
local function findTargets()
    local elite, dungeon = flags()
    local S = ns.State
    local key = table.concat({ tostring(S.raceId), tostring(S.faction), tostring(elite), tostring(dungeon),
        tostring(ns.profile.pvpContent and true or false) }, ":")
    if M.targets and M.key == key then return end
    local targets, zones = {}, {}
    for id, idx in pairs(ns.Data.index) do
        local ok, rec = U.Try(eligible, id, idx, elite, dungeon)
        rec = ok and rec or nil
        local lo, hi
        if rec then lo, hi = zoneLevels(rec.start.area) end
        if lo and rec.level <= hi + ABOVE_ZONE then
            local area = rec.start.area
            local to = rec.finish and rec.finish.area
            local tlo, thi = zoneLevels(to)
            if tlo and to ~= area and tlo > lo and thi > hi and not ns.Completionist.OffLimits(to) then
                targets[id] = { kind = "leads", area = to }
            end
            zones[area] = zones[area] or {}
            table.insert(zones[area], { id = id, name = rec.name, xp = ns.Score.XP(rec, rec.level) })
        end
        U.Yield()
    end
    for area, list in pairs(zones) do
        table.sort(list, function(a, b) if a.xp ~= b.xp then return a.xp > b.xp end return a.id < b.id end)
        -- Quests sharing a name are versions or parts of one: they take one place.
        local want, names, n = math.min(M.TOP, math.ceil(#list / TOP_SHARE)), {}, 0
        for _, q in ipairs(list) do
            if not names[q.name] then
                if n >= want then break end
                names[q.name], n = true, n + 1
            end
            if q.xp > 0 and not targets[q.id] then targets[q.id] = { kind = "top", area = area } end
        end
    end
    M.targets, M.key = targets, key
end

-- The quests still to do first: prerequisites of the targets, following one of
-- several alternatives. opens[id] = the target it leads up to.
local function findOpeners()
    local done = ns.State.completed
    local opens = {}
    local function walk(id, target, depth)
        if depth > 25 then return end
        local rec = ns.Data.Get(id)
        if not rec then return end
        local function need(pre)
            if done[pre] or opens[pre] then return end
            if not M.targets[pre] then opens[pre] = target end
            walk(pre, target, depth + 1)
        end
        if rec.preSingle and #rec.preSingle > 0 then
            for _, pre in ipairs(rec.preSingle) do if done[pre] then return end end
            for _, pre in ipairs(rec.preSingle) do
                local idx = ns.Data.index[pre]
                if idx and not (idx.races and not ns.State.HasRace(idx.races)) and not (idx.classes and not ns.State.HasClass(idx.classes)) then
                    need(pre)
                    break
                end
            end
        else
            for _, pre in ipairs(rec.preGroup or {}) do need(math.abs(pre)) end
        end
    end
    -- In id order, so the same quest always names the same target.
    local ids = {}
    for id in pairs(M.targets) do if not done[id] then ids[#ids + 1] = id end end
    table.sort(ids)
    for _, id in ipairs(ids) do walk(id, id, 0) end
    M.opens = opens
end

-- Called by the planner before it picks quests.
function M.Prepare()
    findTargets()
    local ok, err = U.Try(findOpeners)
    if not ok then M.opens = M.opens or {} ns.ReportError("main quests", err) end
end

function M.Is(id)
    return id ~= nil and ((M.targets and M.targets[id] ~= nil) or (M.opens and M.opens[id] ~= nil)) or false
end

-- A quest that leads to a zone still above you waits: its turn-in is among mobs you
-- cannot fight yet. Hardcore needs the zone's lowest level, normal mode allows the
-- same few levels above you as for quests.
function M.TooEarly(id, level)
    local t = M.targets and M.targets[id]
    if not t or t.kind ~= "leads" then return false end
    local lo = zoneLevels(t.area)
    if not lo then return false end
    return lo > level + (ns.GetMode() == "hardcore" and 0 or ns.profile.maxAboveLevel or 0)
end

-- XP per second from grinding mobs at your level, walking between them included.
function M.GrindRate(level)
    local pace = ns.Harvester.Pace() or ns.profile.secondsPerKill
    return ns.Score.KillXP(level, level) / (pace + 10)
end

-- Every character leans towards different zones and side quests, so two of them
-- standing in the same place do not all get the same route. The leaning is drawn
-- once and kept, so a character's own route stays steady: up to 30% on a zone and
-- 20% on a quest, not enough to pick a much worse one.
local function lean(seed, n, share)
    local h = (seed * 7919 + n * 104729) % 1000003
    h = (h * 48271 + 11) % 1000003
    return 1 + share * (h / 1000003 * 2 - 1)
end
function M.Lean(id, area)
    if not ns.char.routeSeed then ns.char.routeSeed = math.random(1, 1000000) end
    return lean(ns.char.routeSeed, area or 0, M.LEAN_ZONE) * lean(ns.char.routeSeed, 50000 + id, M.LEAN_QUEST)
end

local function zoneName(area) return ns.Geo.AreaName(area) or "another zone" end

-- Why a quest is main, as a short sentence part; nil for a side quest.
function M.Why(id)
    local t = M.targets and M.targets[id]
    if t and t.kind == "leads" then return "leads to " .. zoneName(t.area) end
    if t then return "one of the biggest in " .. zoneName(t.area) end
    local target = M.opens and M.opens[id]
    if target then
        local rec = ns.Data.Get(target)
        return "opens " .. (rec and rec.name or ("quest " .. target))
    end
    return nil
end

-- For the step card, while the mode is running.
function M.CardLine(id)
    if not M.Active() or not M.targets then return nil end
    local why = M.Why(id)
    if why then return "|cffffd100Main quest:|r " .. why end
    return "|cffaaaaaaSide quest|r"
end

-- The current zone's main quests, for /ws main.
function M.Status()
    if not M.On() then return { "Main quests mode is off. /ws main on turns it on." } end
    if not M.targets then return { "Main quests mode is on. The route is still being planned." } end
    local out = {}
    local here = (ns.Geo.PlayerPoint() or {}).area
    local list, done = {}, 0
    for id in pairs(M.targets) do
        local rec = ns.Data.Get(id)
        if rec and rec.start and rec.start.area == here then
            list[#list + 1] = rec
            if ns.State.completed[id] then done = done + 1 end
        end
    end
    table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.id < b.id end)
    if not here or #list == 0 then return { "Main quests mode is on. This zone has no main quests." } end
    out[1] = string.format("Main quests in %s: %d of %d done.", zoneName(here), done, #list)
    for _, rec in ipairs(list) do
        out[#out + 1] = string.format("  %s%s (level %d, %s)|r", ns.State.completed[rec.id] and "|cff66dd66Done: " or "|cffffffff",
            rec.name, rec.level, M.Why(rec.id))
    end
    return out
end

ns.loaded.Main = true

-- Dungeons: which dungeon to run, what to pick up first, and lockouts.
--
-- Dungeons are ranked by the XP of their quests you can do now, plus an estimate
-- of the run's kill XP, for your level. "Prepare" adds the pickups for that
-- dungeon's quests to the route, ending at the entrance. Lockouts are tracked from
-- the time you enter; Classic Hardcore locks each dungeon for 24 hours below level
-- 60, and Forever's Hardcore is expected to work the same way (the hours are a
-- setting).

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local Dn = {}
ns.Dungeons = Dn

Dn.ENTRANCE = -4 -- special step quest ID

local function list()
    local out = {}
    for key, d in pairs(ns.TravelData and ns.TravelData.dungeons or {}) do
        if (d[7] or 5) <= 5 then
            out[#out + 1] = { key = key, name = d[1], map = d[2], x = d[3], y = d[4], min = d[5], max = d[6],
                              faction = d[8], quests = d[9] or {}, run = d[10] }
        end
    end
    return out
end
Dn.List = list

function Dn.Get(key)
    for _, d in ipairs(list()) do if d.key == key then return d end end
    return nil
end

-- Seconds left on a lockout, or 0.
function Dn.LockedFor(key)
    local hours = ns.profile.lockoutHours or 0
    local t = ns.char.lockouts and ns.char.lockouts[key]
    if hours <= 0 or not t then return 0 end
    return math.max(0, t + hours * 3600 - time())
end

-- Quests of a dungeon this character can do now: { {rec, inLog}, ... }
local function doable(d, level)
    local out = {}
    for _, id in ipairs(d.quests) do
        if ns.Data.index[id] and not ns.State.completed[id] then
            local inLog = ns.State.active[id] ~= nil
            local idx = ns.Data.index[id]
            local ok = inLog or ns.Filter.Prefilter(id, idx, level)
            local rec = ok and ns.Data.Get(id)
            if rec and (inLog or (rec.start and not rec.parent)) then
                -- Dungeon quests are excluded from the normal route, so check the
                -- prerequisites here without the dungeon rule.
                local fine = inLog
                if not fine then
                    local saved = ns.profile.includeDungeonQuests
                    ns.profile.includeDungeonQuests = true
                    local hcSaved = ns.profile.hardcoreAllowDungeon
                    ns.profile.hardcoreAllowDungeon = true
                    fine = ns.Filter.Check(id, level)
                    ns.profile.includeDungeonQuests = saved
                    ns.profile.hardcoreAllowDungeon = hcSaved
                end
                if fine then out[#out + 1] = { rec = rec, inLog = inLog } end
            end
        end
    end
    return out
end
Dn.Doable = doable

-- Ranked suggestions for your level.
function Dn.Suggest(level)
    level = level or ns.State.level
    local fac = ns.State.faction == "Alliance" and 1 or 2
    local out = {}
    local credits = ns.Legacy and ns.Legacy.DungeonCredits() or {}
    for _, d in ipairs(list()) do
        if (d.faction == 3 or d.faction == fac) and level >= d.min - 2 and level <= d.max then
            local quests = doable(d, level)
            local xp = 0
            for _, q in ipairs(quests) do xp = xp + ns.Score.XP(q.rec, level) end
            -- A run's kills: roughly a mob a minute at about the dungeon's middle level.
            local runMin = (d.run or 3600) / 60
            local mid = math.floor((d.min + d.max) / 2)
            local killXp = runMin * ns.Score.KillXP(mid, level) * 0.6
            -- A final boss that still counts toward a Legacy Spelunker challenge makes the run worth more.
            local legacy = ns.Legacy and ns.Legacy.CountsFor(d.name, credits)
            local value = (xp + killXp) * (legacy and 1.2 or 1)
            out[#out + 1] = { d = d, quests = quests, xp = xp + killXp, value = value, questXp = xp,
                              locked = Dn.LockedFor(d.key), legacy = legacy }
        end
    end
    table.sort(out, function(a, b)
        if (a.locked > 0) ~= (b.locked > 0) then return a.locked == 0 end
        return a.value > b.value
    end)
    return out
end

-- Route support: is this quest part of the dungeon being prepared?
function Dn.Prepared()
    return ns.char.dungeonPrep and Dn.Get(ns.char.dungeonPrep)
end

function Dn.IsPrepQuest(id)
    local d = Dn.Prepared()
    if not d then return false end
    for _, q in ipairs(d.quests) do if q == id then return true end end
    return false
end

function Dn.Prepare(key)
    ns.char.dungeonPrep = key
    ns.Fire("WS_REPLAN", "setting")
end

function Dn.EntranceStep()
    local d = Dn.Prepared()
    if not d then return nil end
    local p = Geo.FromUiMap(d.map, d.x, d.y)
    if not p then return nil end
    p.name = d.name
    return { quest = Dn.ENTRANCE, kind = "dungeon", point = p, work = 0, title = d.name,
             action = "Meet your group at the entrance", dungeon = d.key }
end

-- Lockouts: note the time you enter a dungeon.
ns.On("PLAYER_ENTERING_WORLD", function()
    local inInstance, kind = IsInInstance()
    if not inInstance or kind ~= "party" then return end
    local name = GetInstanceInfo()
    for _, d in ipairs(list()) do
        if d.name == name then
            ns.char.lockouts = ns.char.lockouts or {}
            if Dn.LockedFor(d.key) == 0 then ns.char.lockouts[d.key] = time() end
            if ns.char.dungeonPrep == d.key then
                ns.char.dungeonPrep = nil
                ns.Fire("WS_REPLAN", "setting")
            end
        end
    end
end)

-- Grind advice --------------------------------------------------------------------

-- The best spot to grind when no quest is suitable: plain mobs a little below your
-- level (hardcore) or at your level (normal), packed enough to keep you busy but
-- not so tight they pull in groups, close to you.
-- opts (pet catch-up): lo and hi mob levels, xpLevel to value kills for, radius.
function Dn.GrindSpot(level, from, opts)
    if not ns.NpcIndex.ready or not from then return nil end
    local hardcore = ns.GetMode() == "hardcore"
    local lo, hi = level - (hardcore and 3 or 2), level - (hardcore and 1 or 0)
    local slack = hardcore and 0 or 1
    if opts then lo, hi, slack = opts.lo, opts.hi, 0 end
    local radius = opts and opts.radius or 6000
    local best, bestScore
    for area, z in pairs(ns.NpcIndex.byZone) do
        local ui = Geo.UiMapForArea(area)
        local probe = ui and Geo.FromUiMap(ui, 50, 50)
        if probe and probe.c == from.c and Geo.Distance(probe, from) < radius then
            for _, id in ipairs(z.hostile) do
                local info = ns.NpcIndex.info[id]
                -- IDs 200000-249999 are Season of Discovery ports and scripted quest mobs
                -- (such as Agon, 211200) with recorded paths, not mob camps. Forever's own
                -- creatures (Zephras Isle, Riverglades) are numbered from 250000 up.
                if (id < 200000 or id >= 250000) and info.max >= lo and info.min <= hi and info.max <= hi + slack and (not opts or info.min >= lo) then
                    local pts = ns.NpcIndex.Points(id, area, 30)
                    local n = pts.total or #pts
                    if n >= 6 and pts[1] then
                        -- Center of the spawns.
                        local cx, cy, k = 0, 0, 0
                        for _, p in ipairs(pts) do cx, cy, k = cx + p.mx, cy + p.my, k + 1 end
                        local center = Geo.FromUiMap(pts[1].map, cx / k, cy / k)
                        if center then
                            center.area = area
                            local t = Geo.TravelTime(from, center, level)
                            local density = math.min(n, 30)
                            local score = density / (t + 120)
                            if opts and opts.xpLevel then
                                score = score * ns.Score.KillXP(math.floor((info.min + info.max) / 2 + 0.5), opts.xpLevel)
                            end
                            if hardcore and ns.Danger then
                                local fake = { id = -id, objectives = { { kind = "kill", id = id, point = center, mobLevel = info.max } } }
                                score = score * ns.Danger.ValueFactor(fake, level)
                            end
                            if not bestScore or score > bestScore then
                                center.name = ns.Data.NpcName(id)
                                best, bestScore = { point = center, npc = id, name = center.name,
                                                    min = info.min, max = info.max, seconds = t }, score
                            end
                        end
                    end
                end
            end
        end
        ns.Util.Yield()
    end
    return best
end

ns.loaded.Dungeons = true

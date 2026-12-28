-- Zone cleanup: for completionists. Routes every quest left in one zone that this
-- character can do, grey ones included, chains in order, until the zone is done.
--
-- A quest belongs to a zone when its quest data files it there or its quest giver
-- stands there. Repeatable quests never finish, so they are left out. Elite and
-- dungeon/raid quests join only with the "Include elite and dungeon/raid quests"
-- toggle. Quests above your level wait in a "later" list with the level they open at.
local _, ns = ...
if ns.disabled then return end

local Cl = {}
ns.Cleanup = Cl
local U = ns.Util

Cl.members = {}   -- area -> list of quest ids, built once per session per zone

-- Which extras the cleanup takes: { elite = bool, dungeon = bool }. Older saves
-- had one switch for both (cleanupGroup); it is carried over once.
function Cl.Flags()
    local p = ns.profile
    if p.cleanupGroup ~= nil then
        p.cleanupElite, p.cleanupDungeon, p.cleanupGroup = p.cleanupGroup, p.cleanupGroup, nil
    end
    return { elite = p.cleanupElite and true or false, dungeon = p.cleanupDungeon and true or false }
end

function Cl.SetFlag(which, on)
    Cl.Flags()
    if which == "elite" then ns.profile.cleanupElite = on else ns.profile.cleanupDungeon = on end
    if Cl.Area() or ns.Completionist.On() then ns.Fire("WS_REPLAN", "setting") end
end

-- The zone being cleaned up, or nil.
function Cl.Area()
    return ns.char and ns.char.cleanup and ns.char.cleanup.area or nil
end

function Cl.Name(area)
    area = area or Cl.Area()
    return area and (ns.Geo.AreaName(area) or ("zone " .. area)) or "?"
end

local function repeatable(id)
    local ok, flags = pcall(ns.LibQuestieDB.Quest.specialFlags, id)
    return ok and type(flags) == "number" and flags % 2 == 1
end

-- Quest ids that belong to a zone.
function Cl.Members(area)
    if Cl.members[area] then return Cl.members[area] end
    local list = {}
    for id, idx in pairs(ns.Data.index) do
        local mine = idx.zone == area
        if not mine and not idx.holiday then
            local ok, rec = U.Try(ns.Data.Get, id)
            mine = ok and rec and rec.start and rec.start.area == area or false
        end
        if mine and not idx.holiday and not repeatable(id) then list[#list + 1] = id end
        U.Yield()
    end
    table.sort(list)
    Cl.members[area] = list
    return list
end

-- Holiday quests that belong to a zone. Only completionist mode asks for them, with
-- the Holiday event quests setting on.
Cl.holidayMembers = {}
function Cl.HolidayMembers(area)
    if Cl.holidayMembers[area] then return Cl.holidayMembers[area] end
    local list = {}
    for id, idx in pairs(ns.Data.index) do
        if idx.holiday and not repeatable(id) then
            local ok, rec = U.Try(ns.Data.Get, id)
            if idx.zone == area or (ok and rec and rec.start and rec.start.area == area) then list[#list + 1] = id end
        end
        U.Yield()
    end
    table.sort(list)
    Cl.holidayMembers[area] = list
    return list
end

-- Reasons that mean the quest can never be done by this character now: it counts
-- as finished for the zone total.
local GONE = { ["follow-up done"] = true, exclusive = true, ["breadcrumb target done"] = true }
-- Reasons that leave the quest out of the zone total altogether.
local NOT_MINE = { race = true, class = true, faction = true, holiday = true,
                   ["quest giver serves the other faction"] = true, ["race-locked starting zone"] = true }

local function nameOf(id)
    local rec = ns.Data.Get(id)
    return rec and rec.name or ("Quest " .. id)
end

-- "needs <quest> (<why that one is out>)" for the first earlier quest in the way.
function Cl.BlockerText(rec, level)
    local F, S = ns.Filter, ns.State
    local pres = {}
    for _, p in ipairs(rec and rec.preSingle or {}) do pres[#pres + 1] = p end
    for _, p in ipairs(rec and rec.preGroup or {}) do pres[#pres + 1] = math.abs(p) end
    for _, p in ipairs(pres) do
        if not S.completed[p] and not S.active[p] then
            local okC, ok, why = U.Try(F.Check, p, level, true)
            if okC and not ok then
                if why == "prerequisite" or why == "prerequisites" then why = "needs earlier quests too" end
                return string.format("needs %s (%s)", nameOf(p), why or "?")
            end
        end
    end
    return "needs an earlier quest you cannot do yet"
end

-- Sort a zone's quests for this character:
--   doable   ids you can do now
--   chained  { id, chain } quests that need earlier quests first (the chain is in order)
--   later    { id, name, level } above your level for now
--   skipped  { id, name, why } elite or dungeon/raid with the toggle off
--   blocked  { id, name, why } anything else in the way
-- plus total and done counts for the zone. withHolidays adds the zone's holiday quests.
function Cl.Scan(area, level, withHolidays)
    local F, S = ns.Filter, ns.State
    level = level or S.level
    local out = { area = area, total = 0, done = 0, doable = {}, chained = {}, later = {}, skipped = {}, blocked = {} }
    -- No pcall around this loop: it yields, and a coroutine cannot yield through one.
    -- Each check is guarded on its own, and the planner clears F.cleanup before
    -- every normal build in case this stops halfway.
    local ids = Cl.Members(area)
    if withHolidays then
        local all = {}
        for _, id in ipairs(ids) do all[#all + 1] = id end
        for _, id in ipairs(Cl.HolidayMembers(area)) do all[#all + 1] = id end
        ids = all
    end
    F.cleanup = Cl.Flags()
    do
        for _, id in ipairs(ids) do
            local okC, ok, why = U.Try(F.Check, id, level, true)
            if not okC then
                why, ok = "broken quest data", false
            end
            if ok then
                out.total = out.total + 1
                out.doable[#out.doable + 1] = id
            elseif why == "completed" or GONE[why] then
                out.total, out.done = out.total + 1, out.done + 1
            elseif NOT_MINE[why] or (why and (why:find("^PvP") or why:find("^another version of this holiday"))) or why == "profession quest" then
                -- not this character's quest
            else
                out.total = out.total + 1
                local idx = ns.Data.index[id]
                if why == "too low" then
                    out.later[#out.later + 1] = { id = id, name = nameOf(id), level = idx.minLevel }
                elseif why == ns.Completionist.TOO_DANGEROUS then
                    out.later[#out.later + 1] = { id = id, name = nameOf(id), danger = true,
                                                  level = ns.Completionist.ReturnLevel(ns.Data.Get(id), level) }
                elseif why and why:find("quest level") then
                    local q = tonumber(why:match("(%d+)")) or (idx.level or level)
                    local lead = ns.GetMode() == "hardcore" and ns.profile.safetyLead or -ns.profile.maxAboveLevel
                    out.later[#out.later + 1] = { id = id, name = nameOf(id), level = math.max(level + 1, q + lead) }
                elseif why == "elite" or why == "dungeon" or why == "hardcore: elite" or why == "hardcore: dungeon" then
                    out.skipped[#out.skipped + 1] = { id = id, name = nameOf(id), why = why:gsub("^hardcore: ", "") }
                elseif why == "prerequisite" or why == "prerequisites" then
                    local okP, chain = U.Try(F.PrereqChain, id, level, 6)
                    local rec = ns.Data.Get(id)
                    local okM, modeOk, modeWhy = U.Try(F.ModeCheck, rec, level)
                    if okP and chain then
                        out.chained[#out.chained + 1] = { id = id, chain = chain }
                    elseif okM and not modeOk and modeWhy and (modeWhy:find("elite") or modeWhy:find("dungeon")) then
                        -- Blocked by its own elite or dungeon status first.
                        out.skipped[#out.skipped + 1] = { id = id, name = nameOf(id), why = (modeWhy:gsub("^hardcore: ", "")) }
                    else
                        out.blocked[#out.blocked + 1] = { id = id, name = nameOf(id), why = Cl.BlockerText(rec, level) }
                    end
                else
                    out.blocked[#out.blocked + 1] = { id = id, name = nameOf(id), why = why or "?" }
                end
            end
            U.Yield()
        end
    end
    F.cleanup = nil
    table.sort(out.later, function(a, b) return (a.level or 0) < (b.level or 0) end)
    Cl.last = out
    return out
end

function Cl.Start(area)
    area = area or (ns.Geo.PlayerPoint() or {}).area
    if not area then ns.Print("Cannot tell which zone you are in.") return end
    ns.char.cleanup = { area = area }
    ns.char.focus = nil     -- a cleanup replaces any focus or exploration
    ns.char.explore = nil
    ns.char.farm, ns.char.taming = nil, nil
    ns.Print("Zone cleanup: " .. Cl.Name(area) .. ". /ws cleanup off to go back to leveling.")
    ns.Planner.Replan()
end

function Cl.Stop(quiet)
    if not ns.char.cleanup then return end
    if not quiet then ns.Print("Zone cleanup off.") end
    ns.char.cleanup = nil
    ns.Planner.Replan()
end

-- Zone by name, from the travel data's zone list.
function Cl.FindZone(text)
    text = text:lower()
    local best
    for uiMap, z in pairs(ns.TravelData.zones or {}) do
        local name = z[1]
        if name and name:lower():find(text, 1, true) then
            local area = ns.Geo.AreaForUiMap(uiMap)
            if area and (not best or #name < #best[2]) then best = { area, name } end
        end
    end
    return best and best[1], best and best[2]
end

ns.loaded.Cleanup = true

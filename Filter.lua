-- Filter: which quests this character can and should do right now.
-- Mirrors QuestieDB.IsDoable's prerequisite rules, then applies the mode rules.

local _, ns = ...
if ns.disabled then return end

local F = {}
ns.Filter = F

-- PvP: battleground quests stay out unless "Include PvP" is on.
local PVP_SORTS = { [-25] = true }
local PVP_AREAS = { [2597] = true, [3277] = true, [3358] = true } -- Alterac Valley, Warsong Gulch, Arathi Basin
local PVP_MAPS = { [1459] = true, [1460] = true, [1461] = true }

function F.IsPvP(rec)
    if rec.zone and (PVP_SORTS[rec.zone] or PVP_AREAS[rec.zone]) then return true end
    local p = rec.start
    if p and (PVP_MAPS[p.map] or (p.area and PVP_AREAS[p.area])) then return true end
    for _, o in ipairs(rec.objectives or {}) do
        local q = o.point
        if q and (PVP_MAPS[q.map] or (q.area and PVP_AREAS[q.area])) then return true end
    end
    return false
end

-- Starting zones only one race can reach. QuestieDB leaves these quests race-open
-- (Zephras Isle quests have requiredRaces 0), so lock them by start area here.
F.raceLockedAreas = {
    [16593] = { [95] = true, [96] = true }, -- Zephras Isle: Alliance and Horde Skyborne
}

-- While planning, quests already placed in the route count as done so their
-- follow-ups can be evaluated. The planner sets and clears this table.
F.assumeDone = {}
F.SECONDARY = { [185] = "Cooking", [129] = "First Aid", [356] = "Fishing" }

local function done(id) return ns.State.completed[id] or F.assumeDone[id] end
local function inLog(id) return ns.State.active[id] ~= nil end

local function anyDoneOrActive(list)
    if type(list) ~= "table" then return false end
    for _, id in ipairs(list) do
        if done(id) or inLog(id) then return true end
    end
    return false
end

local function preSingleOk(list)
    if type(list) ~= "table" or #list == 0 then return true end
    for _, id in ipairs(list) do if done(id) then return true end end
    return false
end

-- Negative IDs must be complete. A positive ID also counts as met when one of the
-- quests exclusive with it is complete (the "one of these" chains).
local function preGroupOk(list)
    if type(list) ~= "table" or #list == 0 then return true end
    for _, id in ipairs(list) do
        if id < 0 then
            if not done(-id) then return false end
        elseif not done(id) then
            local ex = ns.LibQuestieDB.Quest.exclusiveTo(id)
            local met = false
            for _, alt in ipairs(ex or {}) do if done(alt) then met = true break end end
            if not met then return false end
        end
    end
    return true
end

local function repStanding(factionId)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionId)
        if data then return data.currentStanding end
    end
    return nil
end

function F.HasItem(itemId)
    if not itemId then return false end
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemId))
        or (GetItemCount and GetItemCount(itemId)) or 0
    return ns.Util.Usable(count) and count > 0
end

-- Items a hand-in quest waits for: [item] = carried. A change plans the route again.
F.watch = {}
local function carries(itemId)
    local has = F.HasItem(itemId)
    -- Keep the first answer: the bag event compares with it, also when the card asked since.
    if F.watch[itemId] == nil then F.watch[itemId] = has end
    return has
end

-- The container from the parent quest that holds this item and is still in your bags
-- (Bundle of Reports), or nil.
local function sealedIn(rec, itemId)
    if not rec.parent then return nil end
    local Q = ns.LibQuestieDB.Quest
    local okS, box = pcall(Q.sourceItemId, rec.parent)
    local okP, parts = pcall(Q.requiredSourceItems, rec.parent)
    if not (okS and okP and box and box > 0 and box ~= itemId and type(parts) == "table") then return nil end
    for _, part in ipairs(parts) do
        if part == itemId then return carries(box) and box or nil end
    end
end

-- The container to open before this hand-in quest can be done, or nil.
function F.ToOpen(rec)
    for _, itemId in ipairs(rec and rec.handIn or {}) do
        if not carries(itemId) then
            local box = sealedIn(rec, itemId)
            if box then return box end
        end
    end
end

-- Hand-in quests: only while you carry what they take, and not again once the bigger
-- quest has what it needed from this NPC.
function F.HandInCheck(rec)
    if not rec.handIn then return true end
    local parent = rec.parent and ns.Data.Get(rec.parent)
    local active = rec.parent and ns.State.active[rec.parent]
    if parent and active and rec.start and rec.start.npc then
        if active.complete then return false, "already handed in for " .. tostring(parent.name) end
        for i, o in ipairs(parent.objectives or {}) do
            local have = active.objectives and active.objectives[i]
            if o.sourceNpc == rec.start.npc and have and have.finished then
                return false, "already handed in for " .. tostring(parent.name)
            end
        end
    end
    for _, itemId in ipairs(rec.handIn) do
        if not carries(itemId) and not sealedIn(rec, itemId) then
            return false, "you do not carry " .. tostring(ns.Data.ItemName(itemId) or "the item it takes")
        end
    end
    return true
end

local function spellKnown(spellId)
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(spellId) end
    if IsSpellKnown then return IsSpellKnown(spellId) end
    return false
end

-- Cheap checks against the index only. Lets us skip building full records for
-- thousands of quests that are clearly out of range.
function F.Prefilter(id, idx, level, allowGrey)
    local S = ns.State
    if done(id) then return false, "completed" end
    if ns.char.skipped[id] then return false, "skipped" end
    if inLog(id) then return true end
    -- Holiday quests: only with "Holiday event quests" on, while their event is.
    local event = ns.Holiday and ns.Holiday.EventOf(id)
    if (idx.holiday or event) and not ns.State.active[id] then
        if not (event and ns.Holiday.Wanted(id)) then return false, "holiday" end
        local pick = ns.Holiday.PreferredVersion(id)
        if pick ~= id then return false, "another version of this holiday quest (" .. pick .. ") is used" end
    end
    if idx.startItem and not F.HasItem(idx.startItem) then return false, "starting item not in bags" end
    if idx.races and not S.HasRace(idx.races) then return false, "race" end
    if idx.classes and not S.HasClass(idx.classes) then return false, "class" end
    if idx.factions and not idx.factions[S.faction] then return false, "faction" end
    if idx.minLevel and idx.minLevel > level then return false, "too low" end
    if idx.maxLevel and level > idx.maxLevel then return false, "too high" end
    if not allowGrey and idx.level and S.IsTrivial(idx.level, level) and not (ns.GearFinder and ns.GearFinder.IsGoal(id)) then return false, "grey" end
    return true
end

-- Mode rules: how dangerous or out of band a quest is.
-- Starting zones that hold quests above level 6, by race: Skyborne start on
-- Zephras Isle (area 16593) on either side.
F.HOME_ZONES = { [95] = 16593, [96] = 16593 }

function F.HomeZone()
    return F.HOME_ZONES[ns.State.raceId or 0]
end

-- Whether a quest is picked up and handed in inside your race's starting zone.
function F.InHomeZone(rec)
    local home = F.HomeZone()
    if not home then return false end
    local homeMap = ns.Geo.UiMapForArea(home)
    local function inside(p)
        if not p then return false end
        if p.area == home then return true end
        return homeMap ~= nil and (p.map == homeMap or (p.area and ns.Geo.UiMapForArea(p.area) == homeMap))
    end
    local zone = rec.zone == home
    if rec.start then zone = inside(rec.start) end
    if zone and rec.finish and not inside(rec.finish) then zone = false end
    return zone and true or false
end

function F.ModeCheck(rec, level)
    local p = ns.profile
    local qLevel = rec.level or rec.minLevel or level
    -- Holiday quests are listed at level 60 but open to anyone past their
    -- required level, and their errands are safe: go by the required level.
    if ns.Holiday and ns.Holiday.Wanted(rec.id) then qLevel = math.min(qLevel, level) end
    if ns.GetMode() == "hardcore" then
        local cl = F.cleanup
        if rec.elite and not (cl and cl.elite or (not cl and p.hardcoreAllowElite)) then return false, "hardcore: elite" end
        if rec.dungeon and not (cl and cl.dungeon or (not cl and p.hardcoreAllowDungeon)) and not ns.Dungeons.IsPrepQuest(rec.id) then
            return false, "hardcore: dungeon"
        end
        if level <= p.hardcoreFreeLevel then
            -- Starting zones: no level lead yet, just the normal-mode level window.
            if qLevel > level + p.maxAboveLevel then return false, "quest level " .. qLevel end
            return true
        end
        -- Your race's own starting zone is built for you at your level (Zephras Isle
        -- runs up to level 13), so there the cap is your level instead of the lead.
        local lead = F.InHomeZone(rec) and 0 or p.safetyLead
        if qLevel + lead > level then return false, "hardcore: quest level " .. qLevel end
        local okDanger, why = ns.Danger.Allowed(rec, level)
        if not okDanger then return false, why end
        local mobCap = level - (p.safetyLead - 1)
        for _, o in ipairs(rec.objectives or {}) do
            if o.mobLevel and o.mobLevel > mobCap then
                return false, "hardcore: mobs level " .. o.mobLevel
            end
        end
    else
        if qLevel > level + p.maxAboveLevel then return false, "quest level " .. qLevel end
        local cl = F.cleanup
        if cl then
            -- Zone cleanup: its own elite and dungeon/raid toggles decide.
            if rec.elite and not cl.elite then return false, "elite" end
            if rec.dungeon and not cl.dungeon then return false, "dungeon" end
            return true
        end
        if rec.elite and not p.includeEliteQuests and not (p.groupElites and ns.Group and ns.Group.Size() >= 3) then
            return false, "elite"
        end
        if rec.dungeon and not p.includeDungeonQuests and not ns.Dungeons.IsPrepQuest(rec.id) then return false, "dungeon" end
    end
    return true
end

-- Full check on a built record. Returns ok, reason.
function F.Check(id, level, allowGrey)
    level = level or ns.State.level
    local idx = ns.Data.index[id]
    if not idx then return false, "unknown" end
    local ok, why = F.Prefilter(id, idx, level, allowGrey)
    if ok and ns.Defer then ok, why = ns.Defer.Check(id, level) end
    if ok and ns.Stall then ok, why = ns.Stall.Check(id) end
    if ok and ns.Offered then ok, why = ns.Offered.Check(id, level) end
    if not ok then return false, why end
    local rec = ns.Data.Get(id)
    if not rec then return false, "no data" end

    if inLog(id) then
        -- Already accepted. Keep it unless hardcore says it is unsafe right now.
        local active = ns.State.active[id]
        if active and active.complete then
            -- Finished: the risky part is done, so the turn-in is always routed.
            return true, nil, rec
        end
        if ns.GetMode() == "hardcore" then
            local safe, reason = F.ModeCheck(rec, level)
            if not safe then return false, reason .. " (in log)" end
        else
            -- Normal mode: a quest still in progress that is above your level
            -- window waits until you catch up. A finished one can be handed in.
            local active = ns.State.active[id]
            local qLevel = rec.level or rec.minLevel or level
            if not (active and active.complete) and qLevel > level + ns.profile.maxAboveLevel then
                return false, "in log, quest level " .. qLevel .. " (waits for level " .. (qLevel - ns.profile.maxAboveLevel) .. ")"
            end
        end
        if ns.Completionist then
            local fine, reason = ns.Completionist.Check(rec, level)
            if not fine then return false, reason end
        end
        return true, nil, rec
    end

    if not rec.start then
        if not rec.itemStarted then return false, "no start location" end
        if not F.HasItem(rec.startItem) then return false, "starting item not in bags" end
    end
    -- Some quests have no race restriction but a quest giver who serves one faction.
    if rec.start and rec.start.npc and not inLog(id) then
        local okF, friendly = pcall(ns.LibQuestieDB.Npc.friendlyToFaction, rec.start.npc)
        if okF and (friendly == "A" or friendly == "H") then
            local mine = ns.State.faction == "Alliance" and "A" or "H"
            if friendly ~= mine then return false, "quest giver serves the other faction" end
        end
    end
    local lock = rec.start and rec.start.area and F.raceLockedAreas[rec.start.area]
    if lock and not lock[ns.State.raceId] then return false, "race-locked starting zone" end
    if not preSingleOk(rec.preSingle) then return false, "prerequisite" end
    if not rec.preSingle and not preGroupOk(rec.preGroup) then return false, "prerequisites" end
    if rec.parent and not inLog(rec.parent) then return false, "parent not active" end
    local okItems, missing = F.HandInCheck(rec)
    if not okItems then return false, missing end
    if rec.next and (done(rec.next) or inLog(rec.next)) then return false, "follow-up done" end
    if anyDoneOrActive(rec.exclusive) then return false, "exclusive" end
    if rec.breadcrumbFor and (done(rec.breadcrumbFor) or inLog(rec.breadcrumbFor)) then return false, "breadcrumb target done" end
    if rec.breadcrumbs then
        for _, b in ipairs(rec.breadcrumbs) do if inLog(b) then return false, "breadcrumb active" end end
    end
    if F.OtherVersionInLog(rec) then return false, "another version of this quest is in your log" end
    if rec.skill then
        -- Secondary crafts (Cooking, First Aid, Fishing): everyone is assumed to
        -- pick them up, so their quests count once your skill allows. A primary
        -- profession quest is left out.
        local skillId, need = rec.skill[1], rec.skill[2] or 1
        if not F.SECONDARY[skillId] then return false, "profession quest" end
        local known = ns.Professions and ns.Professions.Known and ns.Professions.Known()[skillId]
        local have = known and known.rank or 1
        if have < need then return false, string.format("%s %d needed", F.SECONDARY[skillId], need) end
    end
    if not ns.profile.pvpContent and F.IsPvP(rec) then return false, "PvP (turn on Include PvP)" end
    if rec.minRep then
        local s = repStanding(rec.minRep[1])
        if not s or s < rec.minRep[2] then return false, "reputation" end
    end
    if rec.maxRep then
        local s = repStanding(rec.maxRep[1])
        if s and s >= rec.maxRep[2] then return false, "reputation" end
    end
    if rec.spell then
        local known = spellKnown(math.abs(rec.spell))
        if (rec.spell > 0) ~= known then return false, "spell" end
    end

    local safe, reason = F.ModeCheck(rec, level)
    if not safe then return false, reason end
    -- Completionist mode: too dangerous now, so the route comes back for it.
    if ns.Completionist then
        local fine, later = ns.Completionist.Check(rec, level)
        if not fine then return false, later end
    end
    return true, nil, rec
end

-- Every doable quest record. Runs inside the planner coroutine.
-- Prerequisite chains: a quest at your level blocked only by quests you
-- out-levelled. Returns the prerequisites to do first, in order (deepest first),
-- or nil when the chain cannot be done (wrong race or class, item-started, too
-- deep, and so on). Every link must pass all checks except "grey". Quests already
-- in your log count as on their way, so they are left to the normal route.
function F.PrereqChain(id, level, maxDepth)
    maxDepth = maxDepth or 3
    local chain, marked = {}, {}
    local function satisfied(q) return done(q) or F.assumeDone[q] end
    local function mark(q)
        if not F.assumeDone[q] then
            F.assumeDone[q] = true
            marked[#marked + 1] = q
        end
    end
    local function rollback(nChain, nMarked)
        while #chain > nChain do table.remove(chain) end
        while #marked > nMarked do F.assumeDone[table.remove(marked)] = nil end
    end
    local resolve
    local function resolveQuest(q, depth)
        if satisfied(q) then return true end
        if inLog(q) or depth > maxDepth or not ns.Data.index[q] then return false end
        local rec = ns.Data.Get(q)
        if not rec or not resolve(rec, depth + 1) then return false end
        if not F.Check(q, level, true) then return false end
        chain[#chain + 1] = q
        mark(q)
        return true
    end
    resolve = function(rec, depth)
        if type(rec.preSingle) == "table" and #rec.preSingle > 0 then
            for _, p in ipairs(rec.preSingle) do if satisfied(p) then return true end end
            for _, p in ipairs(rec.preSingle) do
                local nc, nm = #chain, #marked
                if resolveQuest(p, depth) then return true end
                rollback(nc, nm)
            end
            return false
        end
        for _, p in ipairs(rec.preGroup or {}) do
            local q = math.abs(p)
            if not satisfied(q) then
                local alt = false
                if p > 0 then
                    for _, x in ipairs(ns.LibQuestieDB.Quest.exclusiveTo(p) or {}) do if done(x) then alt = true end end
                end
                if not alt and not resolveQuest(q, depth) then return false end
            end
        end
        return true
    end
    local root = ns.Data.Get(id)
    local ok = root and resolve(root, 1) and F.Check(id, level, F.cleanup ~= nil)
    local result = { unpack(chain) }
    rollback(0, 0)
    if ok and #result > 0 then return result end
    return nil
end

-- A quest while your log already has a quest of the same name that is not one of
-- its own earlier quests: you are on another version of it (a different race's,
-- a holiday quest the data lists twice, or one the data does not know yet). Only
-- quests with no earlier quests are checked; later quests in a chain share their
-- name with the quests before them.
function F.OtherVersionInLog(rec)
    if (rec.preSingle and #rec.preSingle > 0) or (rec.preGroup and #rec.preGroup > 0) then return false end
    local upstream = {}
    for _, b in ipairs(rec.breadcrumbs or {}) do upstream[b] = true end
    for id, a in pairs(ns.State.active) do
        if id ~= rec.id and a.title and a.title == rec.name and not upstream[id] then return true end
    end
    return false
end

-- Quests in your log that wait until you level: { id, name, level, opens }.
function F.WaitingInLog(level)
    level = level or ns.State.level
    local out = {}
    for id in pairs(ns.State.active) do
        local okC, ok, why = ns.Util.Try(F.Check, id, level)
        if okC and not ok and why and why:find("waits for level") then
            local rec = ns.Data.Get(id)
            out[#out + 1] = { id = id, name = rec and rec.name or ("Quest " .. id), level = rec and rec.level,
                              opens = tonumber(why:match("waits for level (%d+)")) }
        end
    end
    table.sort(out, function(a, b) return (a.opens or 0) < (b.opens or 0) end)
    return out
end

-- One quest with broken data must not stop the whole route: errors are counted,
-- the first is reported, and the quest is skipped.
F.badQuests = {}
function F.Candidates(level)
    local out = {}
    local U = ns.Util
    for id, idx in pairs(ns.Data.index) do
        if F.Prefilter(id, idx, level) then
            local okCall, ok, _, rec = ns.Util.Try(F.Check, id, level)
            if not okCall then
                if not F.badQuests[id] then
                    F.badQuests[id] = tostring(ok)
                    ns.ReportError("quest " .. id, ok)
                end
            elseif ok then
                out[#out + 1] = rec
            end
        end
        U.Yield()
    end
    return out
end

-- Why quests are being turned away at a level: counts of each reason, with a few
-- example quests. For /ws diag.
function F.Diagnose(level)
    level = level or ns.State.level
    local reasons, examples, passed, total = {}, {}, 0, 0
    for id, idx in pairs(ns.Data.index) do
        total = total + 1
        local okPre, why = F.Prefilter(id, idx, level)
        if not okPre then
            -- Too high or too low is the normal case; keep those out of the way.
            if why ~= "too low" and why ~= "too high" and why ~= "grey" and why ~= "completed" and why ~= "race" and why ~= "class" then
                reasons[why] = (reasons[why] or 0) + 1
            end
        else
            local okCall, ok, reason = ns.Util.Try(F.Check, id, level)
            if not okCall then
                reason = "error: " .. tostring(ok)
                ok = false
            end
            if ok then
                passed = passed + 1
            else
                reason = tostring(reason)
                reasons[reason] = (reasons[reason] or 0) + 1
                examples[reason] = examples[reason] or {}
                if #examples[reason] < 3 then table.insert(examples[reason], id) end
            end
        end
    end
    local list = {}
    for r, n in pairs(reasons) do list[#list + 1] = { reason = r, count = n, examples = examples[r] or {} } end
    table.sort(list, function(a, b) return a.count > b.count end)
    return { passed = passed, total = total, reasons = list }
end

-- Why a quest is or is not being suggested. Used by /ws why <id>.
function F.Explain(id)
    local ok, reason
    if ns.Completionist and ns.Completionist.Active() then ok, reason = ns.Completionist.Wants(id)
    else ok, reason = F.Check(id) end
    if ok then return "available" end
    return reason or "unknown"
end

ns.loaded.Filter = true

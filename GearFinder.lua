-- GearFinder: upgrades you could go and get now: quest rewards, dungeon drops, vendors
-- and rare or elite mobs. QuestieDB says where an item comes from, Gear.lua rates it for your
-- spec, and the usual quest and danger rules decide what is within reach.
--
-- Runs in the background: list the gear with a known source once, keep what you could
-- wear and reach, let the client load those items, rate them.
--
-- A goal (ns.char.gearGoal) is the item you are after. A quest goal and the quests that
-- lead to it go to the front of the route like class quests; a vendor or a mob becomes a
-- stop at the front; a dungeon is prepared as from the Dungeons tab.

local _, ns = ...
if ns.disabled then return end

local U, Geo = ns.Util, ns.Geo
local Gf = { list = {}, byQuest = {}, loading = 0 }
ns.GearFinder = Gf

Gf.STOP = -50               -- "quest" id of the route stop for a vendor or a mob
local MAX_DROPPERS = 3      -- more mobs than this: a random drop, nothing to go after
local ILVL_SLACK = 5        -- item levels below what you wear that can still rate higher
local ILVL_OVER = 10        -- item levels above you, or above the mob: more is a slip in the data
local ASK_AT_ONCE, ASK_TRIES = 25, 4 -- items requested from the client per half second
local CHAIN = 4             -- earlier quests a reward may need
local WAIT = 6              -- seconds things must be quiet before looking again

local function itemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if f then return f(item) end
end

-- The filter's "assume done" notes belong to a planner run that may be half finished:
-- ask with a clean set and put the planner's back. fn must not yield.
local function apart(fn, ...)
    local F = ns.Filter
    local assume, cleanup = F.assumeDone, F.cleanup
    F.assumeDone, F.cleanup = {}, nil
    local ok, a, b = pcall(fn, ...)
    F.assumeDone, F.cleanup = assume, cleanup
    if not ok then ns.ReportError("gear finder", a) return nil end
    return a, b
end

-- What there is ---------------------------------------------------------------------------

-- Every weapon and armor piece with a source: { id, class, sub, ilvl, req, quests, drops, vendors }
local stock
local function buildStock()
    local I, out = ns.LibQuestieDB.Item, {}
    for _, id in ipairs(I.GetAllIds()) do
        local class = I.class(id)
        if class == 2 or class == 4 then
            local q, d, v = I.questRewards(id), I.npcDrops(id), I.vendors(id)
            q, d, v = q and #q > 0 and q or nil, d and #d > 0 and #d <= MAX_DROPPERS and d or nil, v and #v > 0 and v or nil
            if q or d or v then
                out[#out + 1] = { id = id, class = class, sub = I.subClass(id) or 0, ilvl = I.itemLevel(id) or 0, req = I.requiredLevel(id) or 0,
                                  quests = q, drops = d, vendors = v }
            end
        end
        U.Yield()
    end
    stock = out
end

-- Dungeons by zone: the travel data goes by name, and lists wings apart.
local ALIAS = { ["temple of atalhakkar"] = "sunken temple" }
local function plain(name) return (tostring(name):lower():gsub("^the ", ""):gsub("[^%w ]", "")) end
local wings = {}
local function dungeonsOf(area)
    if wings[area] then return wings[area] end
    local out, d = {}, Geo.dungeons and Geo.dungeons[area]
    local name = d and d[1] and plain(d[1])
    name = name and (ALIAS[name] or name)
    for _, e in ipairs(name and ns.Dungeons.List() or {}) do
        if plain(e.name):find(name, 1, true) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.min < b.min end)
    wings[area] = out
    return out
end

local questDungeon
local function dungeonOfQuest(id)
    if not questDungeon then
        questDungeon = {}
        for _, d in ipairs(ns.Dungeons.List()) do for _, q in ipairs(d.quests) do questDungeon[q] = questDungeon[q] or d end end
    end
    return questDungeon[id]
end

local function dungeonOk(d, level)
    if ns.GetMode() == "hardcore" and not ns.profile.hardcoreAllowDungeon then return false end
    return (d.faction == 3 or d.faction == (ns.State.faction == "Alliance" and 1 or 2)) and level >= d.min and level <= d.max + 5
end

-- Within reach ------------------------------------------------------------------------------

local RANK = { log = 1, route = 2, quest = 3, vendor = 4, drop = 5, dungeon = 6 }
Gf.KINDS = { "quest", "dungeon", "vendor", "drop" }
Gf.KIND_NAMES = { quest = "Quests", dungeon = "Dungeons", vendor = "Vendors", drop = "Rare mobs" }

local function questSource(id, level)
    local S, F = ns.State, ns.Filter
    if S.completed[id] or not ns.Data.index[id] then return nil end
    local ok, why, rec = F.Check(id, level)
    if ok then
        local plan = ns.Planner.plan
        local how = S.active[id] and "log" or plan and plan.quests[id] and "route" or "quest"
        return { kind = "quest", rank = RANK[how], quest = id, name = rec.name, how = how, area = rec.start and rec.start.area }
    end
    if why == "dungeon" or why == "hardcore: dungeon" then
        local d = dungeonOfQuest(id)
        rec = d and dungeonOk(d, level) and ns.Data.Get(id)
        return rec and { kind = "dungeon", rank = RANK.dungeon, dungeon = d.key, name = d.name, quest = id, questName = rec.name } or nil
    end
    if why == "prerequisite" or why == "prerequisites" then
        local chain = F.PrereqChain(id, level, CHAIN)
        rec = chain and ns.Data.Get(id)
        local first = rec and ns.Data.Get(chain[1])
        return rec and { kind = "quest", rank = RANK.quest + #chain / 10, quest = id, name = rec.name, how = "chain", before = #chain,
                         area = first and first.start and first.start.area } or nil
    end
    return nil
end

local function mobSource(npc, level, ilvl)
    local info = ns.NpcIndex.info[npc]
    if not info or not info.max or info.max <= 0 or ilvl > info.max + ILVL_OVER then return nil end
    if info.zone and Geo.IsDungeonArea(info.zone) then
        for _, d in ipairs(dungeonsOf(info.zone)) do
            if dungeonOk(d, level) then
                local all = #dungeonsOf(info.zone) > 1 and Geo.dungeons[info.zone][1] or d.name
                return { kind = "dungeon", rank = RANK.dungeon, dungeon = d.key, name = all, npc = npc, npcName = ns.Data.NpcName(npc) }
            end
        end
        return nil
    end
    if ns.NpcIndex.FriendlyTo(info.friendly, ns.State.faction) then return nil end
    local hard = ns.GetMode() == "hardcore"
    -- 1 elite, 2 rare elite, 3 boss, 4 rare. Common mobs drop such things too seldom to go for.
    if (info.rank or 0) == 0 then return nil end
    local elite = info.rank == 1 or info.rank == 2 or info.rank == 3
    if info.rank == 3 or (hard and elite) then return nil end
    if info.max > level + (hard and -ns.profile.safetyLead or ns.profile.maxAboveLevel) then return nil end
    local point = Geo.SpawnCenter(ns.LibQuestieDB.Npc.spawns(npc))
    if not point then return nil end
    return { kind = "drop", rank = RANK.drop, npc = npc, npcName = ns.Data.NpcName(npc), level = info.max, elite = elite, rare = info.rank == 2 or info.rank == 4,
             point = point, area = point.area }
end

local function vendorSource(list, me)
    local best, bestD
    local VENDOR = (ns.LibQuestieDB.Enum.npcFlags or {}).VENDOR
    for i = 1, math.min(#list, 20) do
        local info = ns.NpcIndex.info[list[i]]
        if info and ns.NpcIndex.HasFlag(info.flags, VENDOR) and ns.NpcIndex.FriendlyTo(info.friendly, ns.State.faction) and not (info.zone and Geo.IsDungeonArea(info.zone)) then
            local p = Geo.SpawnCenter(ns.LibQuestieDB.Npc.spawns(list[i]))
            if p then
                local d = me and me.c ~= p.c and 1e9 or me and Geo.Distance(me, p) or 0
                if not best or d < bestD then best, bestD = { kind = "vendor", rank = RANK.vendor, npc = list[i], npcName = ns.Data.NpcName(list[i]), point = p, area = p.area }, d end
            end
        end
    end
    return best
end

-- Every way to get an item now, the easiest first.
local function sources(e, level, me)
    local out = {}
    for _, q in ipairs(e.quests or {}) do out[#out + 1] = questSource(q, level) end
    if ns.NpcIndex.ready then
        for _, n in ipairs(e.drops or {}) do out[#out + 1] = mobSource(n, level, e.ilvl) end
        out[#out + 1] = e.vendors and vendorSource(e.vendors, me) or nil
    end
    table.sort(out, function(a, b) return a.rank < b.rank end)
    return out
end

-- Worth loading: a kind you wear, not far below what you have on.
local function promising(e, level)
    if e.req > level or e.ilvl > level + ILVL_OVER then return false end
    local loc
    if C_Item and C_Item.GetItemInfoInstant then loc = select(4, C_Item.GetItemInfoInstant(e.id)) end
    return ns.Gear.CouldWear(e.class, e.sub, loc) and e.ilvl >= ns.Gear.LowestWorn(loc) - ILVL_SLACK
end

local function have(id)
    local count = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    local n = count and count(id, true)
    return U.Usable(n) and (n or 0) > 0
end
Gf.Have = have

-- Looking --------------------------------------------------------------------------------------

local found = {}      -- candidates of the last look: { id, sources, tries }
local rateSoon

-- Rate what the client has loaded and ask for the rest.
local function rateAll()
    local list, byQuest, waiting, asked = {}, {}, 0, 0
    for _, c in ipairs(found) do
        local link = "item:" .. c.id
        local _, _, quality, _, _, _, _, _, _, icon, price = itemInfo(link)
        if not quality then
            if c.tries < ASK_TRIES then
                waiting = waiting + 1
                if asked < ASK_AT_ONCE and C_Item and C_Item.RequestLoadItemDataByID then
                    asked, c.tries = asked + 1, c.tries + 1
                    pcall(C_Item.RequestLoadItemDataByID, c.id)
                end
            end
        else
            local r = ns.Gear.Compare(link)
            -- Loaded, but its stats are not: ask again.
            if r and r.byLevel and c.tries < ASK_TRIES then waiting, c.tries = waiting + 1, c.tries + 1 end
            if r and r.upgrade and not r.byLevel then
                local src = {}
                for _, s in ipairs(c.sources) do
                    -- Better than uncommon at a vendor takes honor, reputation or tokens.
                    if s.kind ~= "vendor" or quality <= 2 then
                        src[#src + 1] = s
                        if s.kind == "quest" and (not byQuest[s.quest] or byQuest[s.quest].gain < r.gain) then byQuest[s.quest] = { gain = r.gain, link = link } end
                    end
                end
                if src[1] then
                    list[#list + 1] = { id = c.id, link = link, icon = icon, gain = r.gain, text = r.text, slot = r.slot, over = r.over, quality = quality,
                                        price = price, sources = src, source = src[1] }
                end
            end
        end
        U.Yield()
    end
    table.sort(list, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.id < b.id end)
    Gf.list, Gf.byQuest, Gf.loading = list, byQuest, waiting
end

local function show() ns.Fire("WS_GEAR_FOUND") end

local function rate()
    if U.IsRunning("gearfind") then return end
    U.RunAsync("gearfind", rateAll, function()
        show()
        if Gf.loading > 0 then rateSoon() end
    end, 2)
end

local rating = false
function rateSoon()
    if rating then return end
    rating = true
    C_Timer.After(0.5, function() rating = false; rate() end)
end

-- Read the item data again on the next look.
function Gf.Forget() stock, found, Gf.chain = nil, {}, nil end

function Gf.Search()
    if not ns.Data.indexed or not ns.State.level then return end
    if U.IsRunning("gearfind") then Gf.again = true return end
    Gf.searching = true
    U.RunAsync("gearfind", function()
        if not stock then buildStock() end
        local level, me, out, tries = ns.State.level, Geo.PlayerPoint(), {}, {}
        for _, c in ipairs(found) do tries[c.id] = c.tries end
        for _, e in ipairs(stock) do
            if promising(e, level) and not have(e.id) then
                local src = apart(sources, e, level, me)
                if src and src[1] then out[#out + 1] = { id = e.id, sources = src, tries = math.min(tries[e.id] or 0, ASK_TRIES - 1) } end
            end
            U.Yield()
        end
        found = out
        rateAll()
    end, function()
        Gf.searching, Gf.ready = false, true
        show()
        if Gf.loading > 0 then rateSoon() end
        if Gf.again then Gf.again = false; Gf.Soon() end
    end, 2, function() Gf.searching = false end)
end

local turn = 0
-- Look again once things have been quiet for a moment.
function Gf.Soon(delay)
    if not ns.profile or not (ns.profile.gearFinder or (ns.FinderPanel and ns.FinderPanel.IsShown())) then return end
    turn = turn + 1
    local mine = turn
    C_Timer.After(delay or WAIT, function() if mine == turn then Gf.Search() end end)
end

-- For the planner and the step card: is a reward of this quest an upgrade?
function Gf.QuestUpgrade(id)
    local b = ns.profile.gearFinder and Gf.byQuest[id]
    if not b then return nil end
    return b.link, b.gain
end

-- In words --------------------------------------------------------------------------------------

function Gf.Describe(s)
    local zone = s.area and Geo.AreaName(s.area)
    local where = zone and (" in " .. zone) or ""
    if s.kind == "quest" then
        local how = s.how == "log" and "in your log" or s.how == "route" and "on your route"
            or s.how == "chain" and string.format("after %d other%s%s", s.before, s.before == 1 and "" or "s", where) or zone or "ready to pick up"
        return string.format("Quest: %s (%s)", tostring(s.name), how)
    elseif s.kind == "dungeon" then
        return string.format("%s: %s", s.name, s.questName and ("quest " .. s.questName) or "drops from " .. tostring(s.npcName))
    elseif s.kind == "vendor" then
        return string.format("Sold by %s%s", tostring(s.npcName), where)
    end
    return string.format("Drops from %s (%s%s%d)%s", tostring(s.npcName), s.rare and "rare " or "", s.elite and "elite " or "level ", s.level, where)
end

-- What a vendor asks: gear sells back for a fifth of its price.
function Gf.Cost(e)
    if e.source.kind ~= "vendor" or not e.price or e.price <= 0 then return nil end
    return e.price * 5
end

-- The goal ---------------------------------------------------------------------------------------

function Gf.Goal() return ns.char and ns.char.gearGoal or nil end

local function goalChanged()
    Gf.chain = nil
    ns.Planner.forget = true
    ns.Fire("WS_REPLAN", "setting")
    show()
end

local function nameOf(e) return (itemInfo(e.link or ("item:" .. e.id))) or ns.LibQuestieDB.Item.name(e.id) or ("item " .. e.id) end

function Gf.Go(e, s)
    s = s or e.source
    Gf.Clear(true)
    ns.char.gearGoal = { id = e.id, name = nameOf(e), kind = s.kind, quest = s.kind == "quest" and s.quest or nil, dungeon = s.dungeon,
                         npc = s.npc, npcName = s.npcName, point = s.point and Geo.Copy(s.point) or nil }
    if s.dungeon then ns.Dungeons.Prepare(s.dungeon) end
    ns.Print(string.format("Going for %s. %s.", ns.char.gearGoal.name, Gf.Describe(s)))
    if ns.Party and ns.Party.Following() and s.kind == "quest" then ns.Print("You follow a party member's route, so this waits until you stop following.") end
    goalChanged()
end

function Gf.Clear(quiet)
    local g = Gf.Goal()
    if not g then return false end
    ns.char.gearGoal = nil
    if g.dungeon and ns.char.dungeonPrep == g.dungeon then ns.Dungeons.Prepare(nil) end
    if not quiet then ns.Print("No longer going for " .. tostring(g.name) .. "."); goalChanged() end
    return true
end

-- Is this quest the goal, or one of the quests that lead to it?
function Gf.IsGoal(id)
    local g = Gf.Goal()
    if not g or not g.quest then return false end
    if id == g.quest then return true end
    if not Gf.chain then
        Gf.chain = {} -- set first: the filter asks this function too
        for _, q in ipairs(apart(ns.Filter.PrereqChain, g.quest, ns.State.level, CHAIN) or {}) do Gf.chain[q] = true end
    end
    return Gf.chain[id] == true
end

-- The stop at the vendor or mob, for the front of the route.
function Gf.Step()
    local g = Gf.Goal()
    if not g or not g.point or (g.kind ~= "vendor" and g.kind ~= "drop") or have(g.id) then return nil end
    return { quest = Gf.STOP, kind = "gear", point = g.point, work = g.kind == "vendor" and 20 or 60, title = g.name, item = g.id,
             action = g.kind == "vendor" and ("Buy it from " .. tostring(g.npcName)) or ("Kill " .. tostring(g.npcName) .. " until it drops") }
end

-- Got it, or it can no longer be had.
function Gf.Check()
    local g = Gf.Goal()
    if not g then return end
    if have(g.id) then
        ns.Print("You have " .. tostring(g.name) .. ".")
    elseif g.quest and ns.State.completed[g.quest] then
        ns.Print("The quest for " .. tostring(g.name) .. " is done.")
    else
        return
    end
    Gf.Clear(true)
    goalChanged()
end

for _, event in ipairs({ "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "PLAYER_EQUIPMENT_CHANGED", "SPELLS_CHANGED", "WS_GEAR", "WS_PROFILE_CHANGED" }) do
    pcall(ns.On, event, function() Gf.chain = nil; Gf.Soon() end)
end
ns.On("QUEST_TURNED_IN", function() C_Timer.After(2, Gf.Check) end)
ns.On("BAG_UPDATE_DELAYED", function() if Gf.Goal() then Gf.Check() end end)
ns.On("WS_REPLAN", function(reason) if reason == "mode" or reason == "setting" then Gf.chain = nil; Gf.Soon() end end)
ns.On("WS_NPC_INDEX_READY", function() Gf.Soon() end)

ns.loaded.GearFinder = true

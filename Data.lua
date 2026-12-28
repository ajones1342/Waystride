-- Data: turns QuestieDB rows plus harvested corrections into planner records.
--
-- QuestieDB supplies the static world: who starts a quest, where its mobs and
-- objects spawn, prerequisites, race/class masks and base XP. The harvest
-- overrides that with what this account has actually observed, and adds Forever
-- quests QuestieDB does not know about yet.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local D = { index = {}, cache = {}, unlocks = {}, startItems = {}, indexed = false }
ns.Data = D

local LQ -- LibQuestieDB
local xpDb
local FIELDS = { "name", "requiredLevel", "questLevel", "requiredRaces", "requiredClasses",
                 "requiredMaxLevel", "zoneOrSort", "preQuestSingle", "preQuestGroup", "startedBy" }

-- Quest sort IDs (negative zoneOrSort) for holiday and seasonal quests. These only
-- exist during events, so they never belong in a leveling route.
local HOLIDAY_SORTS = { [-21] = true, [-41] = true, [-378] = true, [-402] = true, [-404] = true,
                        [-22] = true, [-284] = true, [-364] = true, [-366] = true, [-369] = true,
                        [-370] = true, [-374] = true, [-375] = true, [-376] = true, [-1001] = true,
                        [-1002] = true, [-1003] = true, [-1005] = true }

-- Default counts when neither the client nor the objective text gives one.
local DEFAULT_NEED = { npc = 1, kill = 8, item = 8, object = 4, event = 1 }

function D.Init()
    LQ = ns.LibQuestieDB
    local support = LQ.Support.Get("QuestXP")
    xpDb = type(support) == "table" and support.db or {}
end

-- Lightweight index of every quest, built once in a coroutine so login never hitches.
function D.BuildIndexAsync()
    local ids = LQ.Quest.GetAllIds()
    local U = ns.Util
    for i = 1, #ids do
        local id = ids[i]
        local v = LQ.Quest.GetAll(id, FIELDS)
        if v then
            D.index[id] = {
                minLevel = v[2] ~= 0 and v[2] or nil,
                level = v[3] ~= 0 and v[3] or nil,
                races = v[4] ~= 0 and v[4] or nil,
                classes = v[5] ~= 0 and v[5] or nil,
                maxLevel = v[6] ~= 0 and v[6] or nil,
                zone = v[7],
                holiday = v[7] and HOLIDAY_SORTS[v[7]] or nil,
                source = "questie",
            }
            -- Quests started only by an item: plannable while that item is in your bags.
            local sb = v[10]
            if type(sb) == "table" and not (sb[1] and #sb[1] > 0) and not (sb[2] and #sb[2] > 0)
                and sb[3] and sb[3][1] then
                D.index[id].startItem = sb[3][1]
                D.startItems[#D.startItems + 1] = sb[3][1]
            end
            -- Reverse prerequisite map: completing A may unlock each quest in unlocks[A].
            for slot = 8, 9 do
                for _, pre in ipairs(v[slot] or {}) do
                    pre = math.abs(pre)
                    D.unlocks[pre] = D.unlocks[pre] or {}
                    table.insert(D.unlocks[pre], id)
                end
            end
        end
        U.Yield()
    end
    D.AddHarvestOnlyToIndex()
    D.indexed = true
end

-- Quests seen in game that QuestieDB does not have.
function D.AddHarvestOnlyToIndex()
    for id, h in pairs(ns.Harvester.All()) do
        if not D.index[id] and h.giver then
            D.index[id] = {
                minLevel = h.minLevel, level = h.level, source = "harvest",
                factions = h.factions,
            }
        end
    end
end

local function readQuest(id, key)
    local ok, v = pcall(LQ.Quest[key], id)
    if ok then return v end
    return nil
end

-- First usable starter or finisher location. NPC IDs in slot 1, object IDs in slot 2.
-- Display name for a starter or finisher.
function D.NpcName(id) local ok, n = pcall(LQ.Npc.name, id) return ok and n or nil end
function D.ObjectName(id) local ok, n = pcall(LQ.Object.name, id) return ok and n or nil end
function D.ItemName(id)
    local ok, n = pcall(LQ.Item.name, id)
    if ok and n then return n end
    if C_Item and C_Item.GetItemNameByID then return C_Item.GetItemNameByID(id) end
    return nil
end

-- First usable starter or finisher location. NPC IDs in slot 1, object IDs in slot 2.
-- The returned point is a copy carrying who or what is there.
local function locate(list, preferArea)
    if type(list) ~= "table" then return nil end
    local npcs, objects = list[1], list[2]
    if npcs then
        for _, npcId in ipairs(npcs) do
            local p = Geo.Copy(Geo.SpawnCenter(LQ.Npc.spawns(npcId), preferArea))
            if p then p.npc = npcId; p.name = D.NpcName(npcId); p.who = "npc"; return p end
        end
    end
    if objects then
        for _, objId in ipairs(objects) do
            local p = Geo.Copy(Geo.SpawnCenter(LQ.Object.spawns(objId), preferArea))
            if p then p.object = objId; p.name = D.ObjectName(objId); p.who = "object"; return p end
        end
    end
    return nil
end

local function countsFromText(texts)
    local counts = {}
    if type(texts) ~= "table" then return counts end
    for i, line in ipairs(texts) do
        -- "Lesser Heal (Rank 2)" is no count.
        local n = tonumber(string.match((line:gsub("%([Rr]ank %d+%)", "")), "(%d+)"))
        if n and n > 0 and n < 100 then counts[#counts + 1] = n end
    end
    return counts
end

local function npcInfo(npcId)
    local v = LQ.Npc.GetAll(npcId, { "rank", "minLevel", "maxLevel" })
    if not v then return 0, nil end
    return v[1] or 0, v[3] ~= 0 and v[3] or (v[2] ~= 0 and v[2] or nil)
end

-- Where to farm an item: the dropping NPC or object with spawns nearest the quest giver.
local function itemSource(itemId, near)
    local best, bestD, bestNpc
    local drops = LQ.Item.npcDrops(itemId)
    if drops then
        for i = 1, math.min(#drops, 12) do
            local p = Geo.SpawnCenter(LQ.Npc.spawns(drops[i]), near and near.area)
            if p then
                local d = near and Geo.Distance(near, p) or 0
                if not best or d < bestD then best, bestD, bestNpc = p, d, drops[i] end
            end
        end
    end
    if not best then
        local objs = LQ.Item.objectDrops(itemId)
        if objs then
            for i = 1, math.min(#objs, 8) do
                local p = Geo.SpawnCenter(LQ.Object.spawns(objs[i]), near and near.area)
                if p then
                    local d = near and Geo.Distance(near, p) or 0
                    if not best or d < bestD then best, bestD = p, d end
                end
            end
            if best then return best, nil, "object", objs end
        end
    end
    if not best then
        -- Sold by a vendor (Ice Cold Milk): the nearest one on your side.
        local okV, vendors = pcall(LQ.Item.vendors, itemId)
        local NI = ns.NpcIndex
        for i = 1, math.min(okV and vendors and #vendors or 0, 20) do
            local npc = vendors[i]
            local info = NI and NI.info and NI.info[npc]
            if not info or not NI.FriendlyTo or NI.FriendlyTo(info.friendly, ns.State.faction) then
                local p = Geo.SpawnCenter(LQ.Npc.spawns(npc), near and near.area)
                if p then
                    local d = near and Geo.Distance(near, p) or 0
                    if not best or d < bestD then best, bestD, bestNpc = p, d, npc end
                end
            end
        end
        if best then return best, bestNpc, "vendor" end
    end
    return best, bestNpc, "kill"
end

-- Bars a quest may ask for, and the ore they are smelted from (Mining).
local SMELTED = { [2840] = 2770, [3576] = 2771, [2841] = 2770, [3575] = 2772, [2842] = 2775, [3577] = 2776,
                  [3860] = 3858, [12359] = 10620 }
D.SMELTED = SMELTED

-- What a creature objective asks for, by QuestieDB's icon for it: talk to someone (5),
-- or free, find, follow or inspect them (3, 4, 17). Everything else is a kill, and so are
-- those whose quest text says to kill that very creature.
local NPC_ICONS = { [5] = "talk", [3] = "act", [4] = "act", [17] = "act" }
local KILL_WORDS = { "%f[%a]kill", "%f[%a]slay", "%f[%a]defeat" }
local TALK_WORDS = { "%f[%a]speak", "%f[%a]talk", "%f[%a]listen", "%f[%a]learn" }
local function npcTask(o, texts)
    local how = NPC_ICONS[o[3] or 0]
    local name = how and LQ.Npc.name(o[1])
    if not name then return how end
    local text = type(texts) == "table" and table.concat(texts, " "):lower() or ""
    local function says(words)
        for _, w in ipairs(words) do
            local _, at = text:find(w)
            local hit = at and text:find(name:lower(), at, true)
            if hit and hit - at <= 40 then return true end
        end
    end
    if says(KILL_WORDS) then return nil end
    return says(TALK_WORDS) and "talk" or how
end

-- The quest log's objectives in the order our data has them. The data lists creatures,
-- objects, items, credit groups and events in turn; the game lists them its own way, so
-- they are matched by name and type. Unclear cases stay in the game's order.
local LIVE_TYPE = { monster = 1, object = 2, item = 3, event = 5 }
local function readList(id)
    local ok, all = pcall(LQ.Quest.objectives, id)
    if not ok or type(all) ~= "table" then return nil end
    local out = {}
    local function add(slot, name) out[#out + 1] = { slot = slot, name = type(name) == "string" and name ~= "" and name:lower() or nil } end
    for _, o in ipairs(all[1] or {}) do add(1, o[2] or LQ.Npc.name(o[1])) end
    for _, o in ipairs(all[2] or {}) do add(2, o[2] or LQ.Object.name(o[1])) end
    for _, o in ipairs(all[3] or {}) do add(3, o[2] or LQ.Item.name(o[1])) end
    for _, o in ipairs(all[5] or {}) do add(1, o[3] or LQ.Npc.name(o[2])) end
    local okT, trigger = pcall(LQ.Quest.triggerEnd, id)
    if okT and type(trigger) == "table" and trigger[2] then add(5, trigger[1]) end
    return out
end
function D.Arrange(id, live)
    if not LQ or #live < 2 then return live end
    local ok, want = pcall(readList, id)
    if not ok or not want or #want ~= #live then return live end
    local function score(i, j)
        local text = ns.Util.Usable(live[j].text) and type(live[j].text) == "string" and live[j].text:lower() or ""
        local s = i == j and 0.001 or 0 -- only to settle ties
        if want[i].name and text:find(want[i].name, 1, true) then s = s + 10 + #want[i].name / 100 end
        if LIVE_TYPE[live[j].type or ""] == want[i].slot then s = s + 4 end
        return s
    end
    local pairs_, same, got = {}, 0, 0
    for i = 1, #want do
        same = same + score(i, i)
        for j = 1, #live do pairs_[#pairs_ + 1] = { i, j, score(i, j) } end
    end
    table.sort(pairs_, function(a, b)
        if a[3] ~= b[3] then return a[3] > b[3] end
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    local out, used = {}, {}
    for _, p in ipairs(pairs_) do
        if not out[p[1]] and not used[p[2]] then out[p[1]] = live[p[2]]; used[p[2]] = true; got = got + p[3] end
    end
    return got > same + 0.01 and out or live
end

local function buildObjectives(id, start)
    local out = {}
    local objectives = readQuest(id, "objectives") or {}
    local counts = countsFromText(readQuest(id, "objectivesText"))
    local ci = 1
    local guessed
    local numObjectives = #(objectives[1] or {}) + #(objectives[2] or {}) + #(objectives[3] or {}) + #(objectives[5] or {})
    local texts = readQuest(id, "objectivesText")
    -- A lone objective whose text has no number ("Tame a boar") is a single action.
    local single = numObjectives == 1 and #counts == 0 and type(texts) == "table" and #texts > 0
    -- "Speak with Joe and kill 10 boars": the 10 is not for Joe.
    local tasks, npcTasks = {}, 0
    for i, o in ipairs(objectives[1] or {}) do
        tasks[i] = npcTask(o, texts)
        if tasks[i] then npcTasks = npcTasks + 1 end
    end
    local countedTasks = #counts >= numObjectives or npcTasks == numObjectives
    local function nextCount(kind)
        guessed = false
        if single then return 1 end
        local n = counts[ci]
        ci = ci + 1
        guessed = n == nil
        return n or DEFAULT_NEED[kind]
    end

    for i, o in ipairs(objectives[1] or {}) do        -- creatures
        local p = Geo.SpawnCenter(LQ.Npc.spawns(o[1]), start and start.area)
        local rank, mobLevel = npcInfo(o[1])
        local task = tasks[i]
        local kind = task and "npc" or "kill"
        out[#out + 1] = { kind = kind, how = task, id = o[1], text = o[2] or LQ.Npc.name(o[1]),
                          need = (not task or countedTasks) and nextCount(kind) or 1, point = p,
                          elite = rank > 0 and task ~= "talk", mobLevel = mobLevel }
    end
    for _, o in ipairs(objectives[2] or {}) do        -- objects
        local p = Geo.SpawnCenter(LQ.Object.spawns(o[1]), start and start.area)
        out[#out + 1] = { kind = "object", id = o[1], text = o[2] or LQ.Object.name(o[1]), need = nextCount("object"), point = p }
    end
    for _, o in ipairs(objectives[3] or {}) do        -- items
        local p, npcId, how, objectIds = itemSource(o[1], start)
        local madeFrom, partId
        if not p and SMELTED[o[1]] then
            partId = SMELTED[o[1]]
            p, npcId, how, objectIds = itemSource(partId, start)
            madeFrom = p and ("smelted from " .. tostring(LQ.Item.name(partId))) or nil
            if not p then partId = nil end
        end
        if not p then
            -- Items that are put together from others (Samophlange Manual from its
            -- pages and cover): go where the parts drop.
            local okR, parts = pcall(LQ.Quest.requiredSourceItems, id)
            if okR and type(parts) == "table" then
                for _, part in ipairs(parts) do
                    local pp, pnpc, phow, pobjs = itemSource(part, start)
                    if pp then
                        p, npcId, how, objectIds = pp, pnpc, phow, pobjs
                        madeFrom = "made from " .. tostring(LQ.Item.name(part))
                        partId = part
                        break
                    end
                end
            end
        end
        local rank, mobLevel = 0, nil
        if npcId then rank, mobLevel = npcInfo(npcId) end
        local sourceName = npcId and D.NpcName(npcId) or nil
        local itemText = o[2] or LQ.Item.name(o[1])
        if madeFrom and itemText then itemText = itemText .. " (" .. madeFrom .. ")" end
        out[#out + 1] = { kind = "item", how = how, id = o[1], text = itemText, need = nextCount("item"), point = p,
                          elite = rank > 0, mobLevel = mobLevel, source = sourceName, sourceNpc = npcId, madeFrom = madeFrom,
                          objects = objectIds, partId = partId }
        out[#out].guessed = guessed or nil -- the count is not known, only assumed
    end
    for _, o in ipairs(objectives[5] or {}) do        -- kill credit groups
        local p
        for _, npcId in ipairs(o[1] or {}) do
            p = Geo.SpawnCenter(LQ.Npc.spawns(npcId), start and start.area)
            if p then break end
        end
        out[#out + 1] = { kind = "kill", id = o[2], npcs = o[1], text = o[3] or LQ.Npc.name(o[2]), need = nextCount("kill"), point = p }
    end
    local trigger = readQuest(id, "triggerEnd")
    if trigger and trigger[2] then
        out[#out + 1] = { kind = "event", text = trigger[1], need = 1, point = Geo.SpawnCenter(trigger[2], start and start.area) }
    end
    return out
end

-- Harvested corrections win over QuestieDB when present.
local function applyHarvest(rec, h)
    if not h then return end
    if h.giver then
        local p = Geo.FromUiMap(h.giver.map, h.giver.mx, h.giver.my)
        if p then
            p.area = h.giver.area
            if h.giver.kind == "GameObject" then
                p.object, p.who = h.giver.npc, "object"
                p.name = h.giver.name or (h.giver.npc and D.ObjectName(h.giver.npc))
            else
                p.npc, p.who = h.giver.npc, "npc"
                p.name = h.giver.name or (h.giver.npc and D.NpcName(h.giver.npc))
            end
            rec.start = p
        end
    end
    if h.ender then
        local p = Geo.FromUiMap(h.ender.map, h.ender.mx, h.ender.my)
        if p then
            p.area = h.ender.area
            if h.ender.kind == "GameObject" then
                p.object, p.who = h.ender.npc, "object"
                p.name = h.ender.name or (h.ender.npc and D.ObjectName(h.ender.npc))
            else
                p.npc, p.who = h.ender.npc, "npc"
                p.name = h.ender.name or (h.ender.npc and D.NpcName(h.ender.npc))
            end
            rec.finish = p
        end
    end
    if h.obj then
        -- Client objective indices. Use observed centroids where we have them.
        for i, pts in pairs(h.obj) do
            if #pts > 0 then
                local sx, sy, map, area = 0, 0, pts[1][1], pts[1][4]
                local n = 0
                for _, pt in ipairs(pts) do
                    if pt[1] == map then sx, sy, n = sx + pt[2], sy + pt[3], n + 1 end
                end
                local p = Geo.FromUiMap(map, sx / n, sy / n)
                if p then
                    p.area = area
                    rec.objectives[i] = rec.objectives[i] or { kind = "event", need = 1 }
                    rec.objectives[i].point = p
                    rec.objectives[i].observed = true
                end
            end
        end
    end
    if h.xp then rec.observedXp = h.xp end
    if h.level and (not rec.level or rec.level == 0) then rec.level = h.level end
    rec.observedSecs = ns.Harvester.AvgSeconds(rec.id)
end

function D.Get(id)
    local rec = D.cache[id]
    if rec then return rec end
    local idx = D.index[id]
    if not idx then return nil end
    local h = ns.Harvester.Get(id)

    if idx.source == "harvest" then
        if not h then return nil end -- harvested data was removed or replaced
        rec = { id = id, name = h.title or ("Quest " .. id), level = h.level, minLevel = h.minLevel,
                factions = h.factions, objectives = {}, source = "harvest" }
        applyHarvest(rec, h)
        rec.finish = rec.finish or rec.start
        D.cache[id] = rec
        return rec
    end

    local v = LQ.Quest.GetAll(id, { "name", "startedBy", "finishedBy", "preQuestGroup", "preQuestSingle",
        "exclusiveTo", "nextQuestInChain", "childQuests", "parentQuest", "breadcrumbForQuestId", "breadcrumbs",
        "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredSpell", "sourceItemId" })
    if not v then return nil end

    rec = {
        id = id, name = v[1], source = "questie",
        level = idx.level, minLevel = idx.minLevel, maxLevel = idx.maxLevel,
        races = idx.races, classes = idx.classes, zone = idx.zone,
        preGroup = v[4], preSingle = v[5], exclusive = v[6],
        next = v[7] ~= 0 and v[7] or nil, children = v[8],
        parent = v[9] ~= 0 and v[9] or nil,
        breadcrumbFor = v[10] ~= 0 and v[10] or nil, breadcrumbs = v[11],
        skill = v[12], minRep = v[13], maxRep = v[14],
        spell = v[15] ~= 0 and v[15] or nil,
    }
    local startedBy = v[2] or {}
    rec.start = locate(startedBy)
    rec.itemStarted = (not rec.start) and startedBy[3] ~= nil
    if rec.itemStarted then
        rec.startItem = startedBy[3][1]
        rec.startItemName = D.ItemName(rec.startItem)
    end
    rec.finish = locate(v[3], rec.start and rec.start.area) or (rec.start and Geo.Copy(rec.start))
    rec.objectives = buildObjectives(id, rec.start)
    -- Repeatable quests that only take items with no known place to get them are offered
    -- just while you carry those (Warsong Report): Filter.lua checks your bags.
    if (tonumber(readQuest(id, "specialFlags")) or 0) % 2 == 1 and #rec.objectives > 0 then
        local items = {}
        for i, o in ipairs(rec.objectives) do
            if o.kind ~= "item" or o.point or not o.id then items = nil break end
            items[i] = o.id
        end
        rec.handIn = items
        -- One of several errands of a bigger quest: one item each.
        if items and rec.parent then for _, o in ipairs(rec.objectives) do o.need = 1 end end
    end

    local base = xpDb[id]
    if base and base[1] and base[1] > 0 and base[2] and base[2] > 0 then
        rec.xpLevel, rec.xpBase = base[1], base[2]
    end

    for _, o in ipairs(rec.objectives) do
        if o.elite then rec.elite = true end
        if o.point and o.point.area and Geo.IsDungeonArea(o.point.area) then rec.dungeon = true end
    end
    if idx.zone and idx.zone > 0 and Geo.IsDungeonArea(idx.zone) then rec.dungeon = true end
    -- A class quest is open to exactly one class. Wider masks come from watching
    -- who took a quest (WoW Forever's traces) and mean nothing about class.
    rec.classQuest = false
    if idx.classes and idx.classes > 0 and idx.classes ~= LQ.Enum.classKeys.ALL_CLASSES then
        local m, bits = idx.classes, 0
        while m > 0 do
            if m % 2 == 1 then bits = bits + 1 end
            m = math.floor(m / 2)
        end
        rec.classQuest = bits == 1
    end

    applyHarvest(rec, h)
    -- Holiday quests are listed at level 60 in the quest data, but anyone past
    -- the required level can take them and they scale to the player.
    if rec.level and rec.level >= 60 and (rec.minLevel or 60) < 60
        and (idx.holiday or (ns.HolidayData and ns.HolidayData.quests[id])) then
        rec.scales, rec.listedLevel, rec.level = true, rec.level, nil
    end
    D.cache[id] = rec
    return rec
end

function D.Invalidate(id)
    if id then D.cache[id] = nil else wipe(D.cache) end
end

-- New harvest data for a quest should be picked up on the next plan.
ns.On("QUEST_TURNED_IN", function(id) D.Invalidate(id) end)
ns.On("QUEST_ACCEPTED", function(id)
    D.Invalidate(id)
    if not D.index[id] then D.AddHarvestOnlyToIndex() end
end)

ns.loaded.Data = true

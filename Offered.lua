-- Learning from quest givers: when you talk to an NPC the route sends you to for a
-- quest, and the quest is not on offer, that quest is set aside for this
-- character. The quest data can be wrong about who gives a quest, or miss a
-- requirement (Hearts of the Lost on WoW Forever is one). It is tried again at
-- your next level or once you have finished another quest.
local _, ns = ...
if ns.disabled then return end

local OF = {}
ns.Offered = OF

local function store()
    ns.char.notOffered = ns.char.notOffered or {}
    return ns.char.notOffered
end

local function completedCount()
    local n = 0
    for _ in pairs(ns.State.completed or {}) do n = n + 1 end
    return n
end

-- Filter hook.
function OF.Check(id, level)
    local e = store()[id]
    if not e then return true end
    if e.level ~= level or e.done ~= completedCount() then
        store()[id] = nil
        return true
    end
    return false, "the quest giver did not offer it"
end

-- `offered`: set of quest ids the NPC shows right now. Quests in the route that
-- this NPC should start, and that are missing, are set aside.
function OF.Seen(npcId, offered)
    if not npcId then return 0 end
    local plan = ns.Planner.plan
    local S = ns.State
    local n = 0
    for _, st in ipairs(plan and plan.steps or {}) do
        local q = st.quest
        -- A pickup waiting on a turn-in you have not made yet is not expected yet.
        local waiting = false
        for pre in pairs(st.after or {}) do if not S.completed[pre] then waiting = true end end
        if st.kind == "pickup" and q and q > 0 and not waiting and not offered[q] and not S.active[q] and not S.completed[q] then
            local rec = ns.Data.Get(q)
            local giver = rec and rec.start and rec.start.npc
            if giver == npcId then
                store()[q] = { level = S.level, done = completedCount(), npc = npcId }
                n = n + 1
                ns.Print(string.format("%s did not offer %s. Setting it aside until you level or finish another quest.",
                    tostring(ns.Data.NpcName(npcId) or "This NPC"), rec.name or q))
            end
        end
    end
    if n > 0 then ns.Fire("WS_REPLAN", "not offered") end
    return n
end

local function npcId()
    local guid = UnitGUID and UnitGUID("npc")
    if not ns.Util.Usable(guid) then return nil end
    return ns.Util.NpcIdFromGUID(guid)
end

-- A quest window opened from a list shows one quest of several: only a quest
-- window that opens straight away says the NPC has nothing else.
local listAt = 0

ns.On("GOSSIP_SHOW", function()
    listAt = GetTime()
    local offered = {}
    local G = C_GossipInfo
    for _, q in ipairs(G and G.GetAvailableQuests and G.GetAvailableQuests() or {}) do offered[q.questID] = true end
    for _, q in ipairs(G and G.GetActiveQuests and G.GetActiveQuests() or {}) do offered[q.questID] = true end
    OF.Seen(npcId(), offered)
end)

ns.On("QUEST_GREETING", function()
    listAt = GetTime()
    local offered = {}
    for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
        local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
        if id then offered[id] = true end
    end
    OF.Seen(npcId(), offered)
end)

ns.On("QUEST_DETAIL", function()
    if GetTime() - listAt < 3 then return end
    local id = GetQuestID and GetQuestID()
    if id and id > 0 then OF.Seen(npcId(), { [id] = true }) end
end)

-- A quest you do not have that opens straight on its turn-in page, without what it
-- takes: there is nothing to accept yet.
ns.On("QUEST_PROGRESS", function()
    local id = GetQuestID and GetQuestID()
    if not id or id <= 0 or ns.State.active[id] or not IsQuestCompletable or IsQuestCompletable() then return end
    local rec = ns.Data.Get(id)
    -- Hand-in quests go by your bags (Filter.lua).
    if not rec or rec.handIn or store()[id] then return end
    store()[id] = { level = ns.State.level, done = completedCount(), npc = npcId() }
    for _, st in ipairs(ns.Planner.plan and ns.Planner.plan.steps or {}) do
        if st.kind == "pickup" and st.quest == id then
            ns.Print(string.format("%s needs something you do not have yet. Setting it aside until you level or finish another quest.", rec.name or id))
            ns.Fire("WS_REPLAN", "not offered")
            return
        end
    end
end)

ns.loaded.Offered = true

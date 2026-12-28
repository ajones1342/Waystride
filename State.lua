-- State: who the player is, what they have done, and what is in their log.

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local S = {
    completed = {},
    active = {},       -- [questId] = { complete = bool, objectives = { {finished, have, need, type, text} } }
    activeCount = 0,
}
ns.State = S

function S.RefreshPlayer()
    local _, _, raceId = UnitRace("player")
    local _, classFile, classId = UnitClass("player")
    S.raceId = raceId
    S.raceMask = ns.LibQuestieDB.Enum.raceMaskById[raceId]
    S.classFile = classFile
    S.classId = classId
    S.classFlag = classId and 2 ^ (classId - 1) or 0
    S.faction = UnitFactionGroup("player")
    S.level = UnitLevel("player")
    S.xp = UnitXP("player")
    S.xpMax = UnitXPMax("player")
    S.maxLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
end

function S.RefreshCompleted()
    wipe(S.completed)
    local ids = C_QuestLog.GetAllCompletedQuestIDs and C_QuestLog.GetAllCompletedQuestIDs()
    if ids then
        for i = 1, #ids do S.completed[ids[i]] = true end
    end
end

function S.RefreshLog()
    wipe(S.active)
    local count = 0
    local n = C_QuestLog.GetNumQuestLogEntries()
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and not info.isHidden and info.questID and info.questID > 0 then
            local id = info.questID
            local objs = {}
            local list = C_QuestLog.GetQuestObjectives(id) or {}
            for j = 1, #list do
                local o = list[j]
                objs[j] = { finished = o.finished, have = o.numFulfilled or 0, need = o.numRequired or 0,
                            type = o.type, text = o.text }
            end
            local shown = objs -- as the game lists them; objectives has our data's order
            if ns.Data and ns.Data.Arrange then objs = ns.Data.Arrange(id, objs) end
            S.active[id] = {
                complete = C_QuestLog.IsComplete(id) and true or false,
                objectives = objs, shown = shown,
                title = info.title,
                level = info.level,
            }
            count = count + 1
        end
    end
    S.activeCount = count
    S.RefreshTimers()
    local cap = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
    S.logCap = (U.Usable(cap) and cap and cap > 0) and cap or ns.profile.maxQuestLog
end

-- Timed quests in your log: S.timers[id] = { left = seconds, at = GetTime() }.
-- Forever's client lists timers with their quest; older clients only give time
-- left per log entry.
S.timers = {}
function S.RefreshTimers()
    wipe(S.timers)
    local now = GetTime()
    local function set(id, left)
        if id and U.Usable(left) and type(left) == "number" and left > 0 and S.active[id] then
            S.timers[id] = { left = left, at = now }
            -- Remember for later characters that this quest runs on a timer.
            local h = ns.harvest
            if h then
                h.timed = h.timed or {}
                if not h.timed[id] or left > h.timed[id] then h.timed[id] = math.floor(left) end
            end
        end
    end
    if C_QuestLog.GetQuestTimers then
        local ok, list = pcall(C_QuestLog.GetQuestTimers)
        if ok and type(list) == "table" then
            for _, t in ipairs(list) do
                if type(t) == "table" then set(t.questID, t.questTimer) end
            end
        end
    end
    if not next(S.timers) and C_QuestLog.GetTimeAllowed then
        for id in pairs(S.active) do
            local ok, total, elapsed = pcall(C_QuestLog.GetTimeAllowed, id)
            if ok and type(total) == "number" and total > 0 and type(elapsed) == "number" then
                set(id, total - elapsed)
            end
        end
    end
end

-- Seconds left on a timed quest in your log, or nil.
function S.TimeLeft(id)
    local t = id and S.timers[id]
    if not t then return nil end
    return math.max(0, t.left - (GetTime() - t.at))
end

-- Whether a quest is known to run on a timer once accepted.
function S.IsTimed(id)
    if S.timers[id] then return true end
    local h = ns.harvest
    return h and h.timed and h.timed[id] ~= nil or false
end

-- Inclusive green range: a quest stays green while (player level - quest level) <= range.
function S.GreenRange()
    if C_QuestLog.GetTrivialRange then
        local ok, r = pcall(C_QuestLog.GetTrivialRange)
        if ok and type(r) == "number" then return r end
    end
    if GetQuestGreenRange then return GetQuestGreenRange() end
    local l = S.level or 1
    if l <= 5 then return 5 end
    if l <= 39 then return 5 + math.floor(l / 10) end
    return 1 + math.floor(l / 5)
end

-- Highest mob level that is grey (no XP) for a character or pet of this level.
-- This is the kill XP rule; quests turn grey by S.IsTrivial instead.
function S.GreyLimit(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - 5 - math.floor(level / 10) end
    return level - 1 - math.floor(level / 5)
end

function S.IsTrivial(questLevel, level)
    level = level or S.level
    if not questLevel or questLevel <= 0 then return false end
    return (level - questLevel) > S.GreenRange()
end

function S.HasRace(mask) return U.MaskHas(mask, S.raceMask) end
function S.HasClass(mask) return U.MaskHas(mask, S.classFlag) end

function S.RefreshAll()
    S.RefreshPlayer()
    S.RefreshCompleted()
    S.RefreshLog()
end

ns.On("WS_INIT", function() S.RefreshAll() end)

ns.On("PLAYER_LEVEL_UP", function(level)
    S.level = level
    ns.Fire("WS_REPLAN", "level")
end)

ns.On("PLAYER_XP_UPDATE", function()
    S.xp = UnitXP("player")
    S.xpMax = UnitXPMax("player")
end)

ns.On("QUEST_ACCEPTED", function(questId)
    S.RefreshLog()
    ns.Fire("WS_REPLAN", "accepted", questId)
end)

ns.On("QUEST_TURNED_IN", function(questId)
    S.completed[questId] = true
    -- The log still holds the quest until QUEST_REMOVED; refresh there.
    ns.Fire("WS_REPLAN", "turnedin", questId)
end)

ns.On("QUEST_REMOVED", function(questId)
    S.RefreshLog()
    ns.Fire("WS_REPLAN", "removed", questId)
end)

-- A quest-starting item may have landed in your bags.
ns.On("BAG_UPDATE_DELAYED", function()
    local count = 0
    for _, itemId in ipairs(ns.Data.startItems) do
        if ns.Filter.HasItem(itemId) then count = count + 1 end
    end
    if count ~= S.startItemCount then
        S.startItemCount = count
        wipe(ns.Filter.watch)
        ns.Fire("WS_REPLAN", "bags")
        return
    end
    -- The same for items a hand-in quest takes.
    for itemId, had in pairs(ns.Filter.watch) do
        if ns.Filter.HasItem(itemId) ~= had then
            wipe(ns.Filter.watch)
            ns.Fire("WS_REPLAN", "bags")
            return
        end
    end
end)

-- Objective progress: refresh cheaply, then let the planner advance steps.
ns.On("QUEST_LOG_UPDATE", function()
    S.RefreshLog()
    ns.Fire("WS_PROGRESS")
end)

ns.loaded.State = true

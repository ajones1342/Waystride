-- Rewards: spots gear upgrades among the reward choices of quests in your log,
-- rated for your spec against what you wear (Gear.lua). Quests with an
-- upgrade rank higher. Only quests you have accepted can be checked; the game
-- does not show rewards for quests you have not seen.

local _, ns = ...
if ns.disabled then return end

local R = { cache = {} }
ns.Rewards = R

local function check(questId)
    if not (C_QuestLog.SetSelectedQuest and GetNumQuestLogChoices and GetQuestLogItemLink) then return false end
    local previous = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    C_QuestLog.SetSelectedQuest(questId)
    -- Selected only while its links are read: comparing may fail on one item.
    local links = {}
    for i = 1, GetNumQuestLogChoices(questId) or 0 do links[i] = GetQuestLogItemLink("choice", i) or false end
    if previous then C_QuestLog.SetSelectedQuest(previous) end
    local best = ns.Gear.BestReward(#links, function(i) return links[i] or nil end)
    return best ~= nil, best and links[best] or nil
end

function R.IsUpgrade(questId)
    if not ns.State.active[questId] then
        local link = ns.GearFinder and ns.GearFinder.QuestUpgrade(questId)
        return link ~= nil, link
    end
    local c = R.cache[questId]
    if c == nil then
        local ok, found, link = pcall(check, questId)
        c = ok and found and (link or true) or false
        R.cache[questId] = c
    end
    return c and true or false, type(c) == "string" and c or nil
end

ns.On("PLAYER_EQUIPMENT_CHANGED", function() wipe(R.cache) end)
ns.On("QUEST_ACCEPTED", function(id) R.cache[id] = nil end)

ns.loaded.Rewards = true

-- Rewards: spots gear upgrades among the reward choices of quests in your log,
-- by item level against what you have equipped in that slot. Quests with an
-- upgrade rank higher. Only quests you have accepted can be checked; the game
-- does not show rewards for quests you have not seen.

local _, ns = ...
-- The Midnight client moved GetItemInfo into C_Item.
local function GetItemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if f then return f(item) end
end
if ns.disabled then return end

local R = { cache = {} }
ns.Rewards = R

local SLOT_FOR = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
local MIN_GAIN = 3 -- item levels

local function ilvl(link)
    if not link then return 0 end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, v = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and v then return v end
    end
    local _, _, _, v = GetItemInfo(link)
    return v or 0
end

local function check(questId)
    if not (C_QuestLog.SetSelectedQuest and GetNumQuestLogChoices and GetQuestLogItemLink) then return false end
    local previous = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    C_QuestLog.SetSelectedQuest(questId)
    local found, best = false, nil
    local n = GetNumQuestLogChoices(questId) or 0
    for i = 1, n do
        local link = GetQuestLogItemLink("choice", i)
        if link and (not C_Item.IsEquippableItem or C_Item.IsEquippableItem(link)) then
            local equipLoc = select(9, GetItemInfo(link))
            local slots = equipLoc and SLOT_FOR[equipLoc]
            if slots then
                local mine = math.huge
                for _, slot in ipairs(slots) do mine = math.min(mine, ilvl(GetInventoryItemLink("player", slot))) end
                if mine == math.huge then mine = 0 end
                if ilvl(link) - mine >= MIN_GAIN then found, best = true, link break end
            end
        end
    end
    if previous then C_QuestLog.SetSelectedQuest(previous) end
    return found, best
end

function R.IsUpgrade(questId)
    if not ns.State.active[questId] then return false end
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

-- AutoQuest: accept and turn in quests for you, by Waystride's own rules.
--
-- Accept: only quests Waystride would route for this character (same race,
-- class, level, prerequisite, PvP and hardcore danger rules), or every quest when
-- "Only quests Waystride would do" is off. Quests Waystride does not know
-- (new Forever content not in QuestieDB yet) are accepted in normal mode and left
-- to you in hardcore, as are escort and ambush quests.
-- Turn in: completed quests, unless handing in costs gold.
-- Rewards: with several to choose from, take a clear upgrade your class can use,
-- else the one that sells for most, or leave the choice to you (setting).
-- Hold Shift when talking to a quest giver to do it yourself.

local _, ns = ...
-- The Midnight client moved GetItemInfo into C_Item.
local function GetItemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if f then return f(item) end
end
if ns.disabled then return end

local AQ = {}
ns.AutoQuest = AQ

local function paused()
    return ns.IsPaused() or (IsShiftKeyDown and IsShiftKeyDown())
end

local function say(msg)
    if ns.profile.autoQuestChat then ns.Print(msg) end
end

-- Should Waystride accept this quest for you?
function AQ.ShouldAccept(questId)
    local p = ns.profile
    if not p.autoAccept or paused() or not questId or questId <= 0 then return false end
    if ns.State.completed[questId] or ns.State.active[questId] then return false end
    -- Hardcore: never start an escort or ambush quest without you choosing to.
    local rec = ns.Data.index[questId] and ns.Data.Get(questId)
    if ns.GetMode() == "hardcore" and rec and ns.Danger.IsKillerType(rec) then return false end
    if not p.autoAcceptOnlyRoute then return true end
    if ns.Planner.plan and ns.Planner.plan.quests[questId] then return true end
    if not ns.Data.index[questId] then
        -- Unknown to the database: fine to take in normal mode, your call in hardcore.
        return ns.GetMode() ~= "hardcore"
    end
    -- Completionist mode wants grey quests too.
    if ns.Completionist and ns.Completionist.Active() then return (ns.Completionist.Wants(questId)) end
    local ok = ns.Filter.Check(questId, ns.State.level)
    return ok and true or false
end

function AQ.ShouldTurnIn(questId)
    local p = ns.profile
    if not p.autoTurnIn or paused() then return false end
    return true
end

-- Rewards -----------------------------------------------------------------------

-- The armor type each class should wear (item subclass: 1 cloth, 2 leather, 3 mail, 4 plate).
local BEST_ARMOR = {
    WARRIOR = function(l) return l >= 40 and 4 or 3 end, PALADIN = function(l) return l >= 40 and 4 or 3 end,
    HUNTER = function(l) return l >= 40 and 3 or 2 end, SHAMAN = function(l) return l >= 40 and 3 or 2 end,
    ROGUE = function() return 2 end, DRUID = function() return 2 end,
    PRIEST = function() return 1 end, MAGE = function() return 1 end, WARLOCK = function() return 1 end,
}
local ARMOR_SLOTS = { INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true,
                      INVTYPE_WAIST = true, INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true,
                      INVTYPE_HAND = true }
local SLOT_FOR = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}

local function ilvl(link)
    if not link then return 0 end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, v = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and v then return v end
    end
    return select(4, GetItemInfo(link)) or 0
end

local function usable(link, equipLoc, classId, subclassId)
    if C_Item and C_Item.IsUsableItem then
        local ok, can = pcall(C_Item.IsUsableItem, link)
        if ok and can == false then return false end
    end
    if ARMOR_SLOTS[equipLoc] and classId == 4 then -- armor
        local best = BEST_ARMOR[ns.State.classFile]
        if best and subclassId ~= best(ns.State.level) then return false end
    end
    return true
end

-- Item levels gained by equipping this item, when it is gear your class should
-- wear in a slot it fits; nil otherwise. Shared with vendor upgrade checks.
function AQ.UpgradeGain(link)
    local _, _, _, _, _, _, _, _, equipLoc, _, _, classId, subclassId = GetItemInfo(link)
    local slots = equipLoc and SLOT_FOR[equipLoc]
    if not slots or not usable(link, equipLoc, classId, subclassId) then return nil end
    local mine = math.huge
    for _, slot in ipairs(slots) do mine = math.min(mine, ilvl(GetInventoryItemLink("player", slot))) end
    if mine == math.huge then mine = 0 end
    return ilvl(link) - mine
end

-- Index of the reward to take, or nil to let the player choose. Also the reason.
function AQ.ChooseReward(count, linkFor)
    if count <= 1 then return count == 1 and 1 or nil, "only one" end
    local mode = ns.profile.rewardChoice
    if mode == "ask" then return nil, "your choice" end
    local bestUp, bestGain, bestValue, bestPrice = nil, 0, nil, -1
    for i = 1, count do
        local link = linkFor(i)
        if not link then return nil, "reward info not loaded" end
        local _, _, _, _, _, _, _, _, equipLoc, _, price, classId, subclassId = GetItemInfo(link)
        if equipLoc == nil and classId == nil then return nil, "reward info not loaded" end
        local slots = equipLoc and SLOT_FOR[equipLoc]
        if mode == "upgrade" and slots and usable(link, equipLoc, classId, subclassId) then
            local mine = math.huge
            for _, slot in ipairs(slots) do mine = math.min(mine, ilvl(GetInventoryItemLink("player", slot))) end
            if mine == math.huge then mine = 0 end
            local gain = ilvl(link) - mine
            if gain >= 3 and gain > bestGain then bestUp, bestGain = i, gain end
        end
        if (price or 0) > bestPrice then bestValue, bestPrice = i, price or 0 end
    end
    if bestUp then return bestUp, "upgrade" end
    if bestPrice > 0 then return bestValue, "sells for most" end
    return nil, "your choice"
end

-- Gossip and greeting windows: hand in what is complete, then pick up what we want.
local function gossipShow()
    if paused() then return end
    local G = C_GossipInfo
    if G and G.GetActiveQuests then
        for _, q in ipairs(G.GetActiveQuests() or {}) do
            if q.isComplete and AQ.ShouldTurnIn(q.questID) then
                G.SelectActiveQuest(q.questID)
                return
            end
        end
    end
    if G and G.GetAvailableQuests then
        for _, q in ipairs(G.GetAvailableQuests() or {}) do
            if AQ.ShouldAccept(q.questID) then
                G.SelectAvailableQuest(q.questID)
                return
            end
        end
    end
end

local function greetingShow()
    if paused() then return end
    for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
        local _, complete = GetActiveTitle(i)
        local id = GetActiveQuestID and GetActiveQuestID(i)
        if complete and AQ.ShouldTurnIn(id) then
            SelectActiveQuest(i)
            return
        end
    end
    for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
        local id = GetAvailableQuestInfo and select(5, GetAvailableQuestInfo(i))
        if id and AQ.ShouldAccept(id) then
            SelectAvailableQuest(i)
            return
        end
    end
end

ns.On("GOSSIP_SHOW", gossipShow)
ns.On("QUEST_GREETING", greetingShow)

ns.On("QUEST_DETAIL", function()
    local id = GetQuestID and GetQuestID()
    if AQ.ShouldAccept(id) then
        -- Let the harvester note the quest giver first (it runs on the same event).
        C_Timer.After(0.05, function()
            if QuestFrame and QuestFrame.IsShown and not QuestFrame:IsShown() then return end
            AcceptQuest()
            say("accepted " .. (C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id) or tostring(id)))
        end)
    end
end)

ns.On("QUEST_PROGRESS", function()
    if not AQ.ShouldTurnIn() then return end
    if IsQuestCompletable and IsQuestCompletable() then CompleteQuest() end
end)

ns.On("QUEST_COMPLETE", function()
    if not AQ.ShouldTurnIn() then return end
    local money = GetQuestMoneyToGet and GetQuestMoneyToGet() or 0
    if money and money > 0 then
        ns.Print("This turn-in costs gold, so Waystride left it to you.")
        return
    end
    local count = GetNumQuestChoices and GetNumQuestChoices() or 0
    local choice, why = AQ.ChooseReward(count, function(i) return GetQuestItemLink("choice", i) end)
    if count > 1 and not choice then
        say("pick a reward yourself (" .. why .. ").")
        return
    end
    C_Timer.After(0.05, function()
        GetQuestReward(count > 0 and choice or nil)
        if count > 1 then say("took reward " .. choice .. " (" .. why .. ").") end
    end)
end)

-- Shared quests and escort confirmations are never auto-accepted: they start fights.

ns.loaded.AutoQuest = true

-- AutoQuest: accept and turn in quests for you, by Waystride's own rules.
--
-- Accept: only quests Waystride would route for this character (same race,
-- class, level, prerequisite, PvP and hardcore danger rules), or every quest when
-- "Only quests Waystride would do" is off. Quests Waystride does not know
-- (new Forever content not in QuestieDB yet) are accepted in normal mode and left
-- to you in hardcore, as are escort and ambush quests.
-- Turn in: completed quests, unless handing in costs gold.
-- Rewards: with several to choose from, take the best upgrade for your spec (Gear.lua),
-- else the one that sells for most among those you can wear, or leave the choice to you
-- (setting). Only gear your class can use right now counts as an upgrade.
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

-- Index of the reward to take, or nil to let the player choose. Also the reason.
-- Which one is the best gear for your class and spec is Gear.lua's call.
-- amountFor(i): how many of it you get, for its worth at a merchant.
AQ.LOADING = "reward info not loaded"
function AQ.ChooseReward(count, linkFor, amountFor)
    if count <= 1 then return count == 1 and 1 or nil, "only one" end
    local mode = ns.profile.rewardChoice
    local prices = {}
    for i = 1, count do
        local link = linkFor(i)
        local _, _, _, _, _, _, _, _, equipLoc, _, price, classId = GetItemInfo(link or 0)
        if not link or (equipLoc == nil and classId == nil) then return nil, AQ.LOADING end
        prices[i] = (price or 0) * math.max(1, amountFor and amountFor(i) or 1)
    end
    if mode ~= "value" then
        local best, c = ns.Gear.BestReward(count, linkFor)
        if mode == "ask" then
            return nil, best and string.format("your choice; best for your spec: %s, %s", linkFor(best), c.text) or "your choice"
        end
        -- The item you are going for, picked in the gear finder.
        local goal = ns.GearFinder and ns.GearFinder.Goal()
        for i = 1, goal and count or 0 do
            if tonumber(tostring(linkFor(i)):match("item:(%d+)")) == goal.id then return i, "upgrade", "the one you were after" end
        end
        if best then
            local spec = ns.Gear.Spec()
            return best, "upgrade", c.text .. (spec and not c.byLevel and " for " .. spec.name or "")
        end
    end
    -- Gear you cannot wear is passed over while there is some you can. Things that are
    -- not gear (potions, bags) still count by their price. "Most gold" takes any.
    local skip, some = {}, false
    for i = 1, mode ~= "value" and count or 0 do
        local can = ns.Gear.Wearable(linkFor(i))
        if can then some = true elseif can == false then skip[i] = true end
    end
    local value, most
    for i = 1, count do
        if prices[i] > 0 then
            if not most or prices[i] > prices[most] then most = i end
            if not (some and skip[i]) and (not value or prices[i] > prices[value]) then value = i end
        end
    end
    if value then return value, value == most and "sells for most" or "sells for most of those you can wear" end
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

-- Rewards the client has not seen yet take a moment to load: ask again for a while.
local RETRY, TRIES = 0.25, 12
local function choiceLink(i) return GetQuestItemLink("choice", i) end
local function choiceAmount(i)
    if not GetQuestItemInfo then return 1 end
    local ok, _, _, n = pcall(GetQuestItemInfo, "choice", i)
    return ok and ns.Util.Usable(n) and tonumber(n) or 1
end

local completing = 0
local function complete(try, turn)
    if not AQ.ShouldTurnIn() then return end
    local money = GetQuestMoneyToGet and GetQuestMoneyToGet() or 0
    if money and money > 0 then
        ns.Print("This turn-in costs gold, so Waystride left it to you.")
        return
    end
    local count = GetNumQuestChoices and GetNumQuestChoices() or 0
    local choice, why, gain = AQ.ChooseReward(count, choiceLink, choiceAmount)
    if count > 1 and why == AQ.LOADING and try < TRIES then
        local id = GetQuestID and GetQuestID()
        C_Timer.After(RETRY, function()
            -- Only while the same quest is still open.
            if turn ~= completing or (GetQuestID and GetQuestID()) ~= id then return end
            if QuestFrame and QuestFrame.IsShown and not QuestFrame:IsShown() then return end
            complete(try + 1, turn)
        end)
        return
    end
    if count > 1 and not choice then
        say("pick a reward yourself (" .. why .. ").")
        return
    end
    local link = count > 1 and GetQuestItemLink("choice", choice) or nil
    C_Timer.After(0.05, function()
        GetQuestReward(count > 0 and choice or nil)
        if count > 1 then say(string.format("took %s (%s%s).", link or ("reward " .. choice), why, gain and ", " .. gain or "")) end
    end)
end
ns.On("QUEST_COMPLETE", function()
    completing = completing + 1
    complete(1, completing)
end)
ns.On("QUEST_FINISHED", function() completing = completing + 1 end)

-- Shared quests and escort confirmations are never auto-accepted: they start fights.

ns.loaded.AutoQuest = true

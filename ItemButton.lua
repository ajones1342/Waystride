-- ItemButton: a usable button for the current step's quest item (a quest's
-- special item, like a totem to place or a sample kit to use on a corpse).
--
-- It is a secure button, so it can be clicked in combat. Secure frames cannot be
-- moved, shown, hidden or changed during combat, so updates wait until combat
-- ends, and the button is placed beside the step list by screen position rather
-- than anchored to it (anchoring would lock the step list in combat too).
-- Bind a key to it under Key Bindings > AddOns > Waystride.

local _, ns = ...
if ns.disabled then return end

local IB = {}
ns.ItemButton = IB

local b = CreateFrame("Button", "WaystrideItemButton", UIParent, "SecureActionButtonTemplate")
b:SetSize(36, 36)
b:SetFrameStrata("MEDIUM")
b:RegisterForClicks("AnyUp", "AnyDown")
b:SetAttribute("type", "item")
b:Hide()

local icon = b:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
local border = b:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
border:SetPoint("CENTER")
border:SetSize(62, 62)
b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

local cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
cooldown:SetAllPoints()

local count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
count:SetPoint("BOTTOMRIGHT", -2, 2)

b:SetScript("OnEnter", function(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetHyperlink(self.link)
    GameTooltip:AddLine("Waystride: quest item for the current step", 0.5, 0.75, 1)
    GameTooltip:Show()
end)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function questItem(questId)
    if not questId or not C_QuestLog.GetLogIndexForQuestID or not GetQuestLogSpecialItemInfo then return nil end
    local logIndex = C_QuestLog.GetLogIndexForQuestID(questId)
    if not logIndex then return nil end
    local link, tex, charges = GetQuestLogSpecialItemInfo(logIndex)
    if not link then return nil end
    local itemId = tonumber(string.match(link, "item:(%d+)"))
    return itemId, link, tex, charges, logIndex
end

-- The first upcoming step on a quest that has a usable item.
local function currentItem()
    local plan = ns.Planner.plan
    for i, step in ipairs(plan and plan.steps or {}) do
        if i > 3 then break end
        if step.kind ~= "pickup" then
            local itemId, link, tex, charges, logIndex = questItem(step.quest)
            if itemId then return itemId, link, tex, charges, logIndex end
        end
    end
    return nil
end

local pending = false

function IB.Update()
    if InCombatLockdown() then pending = true return end
    pending = false
    local itemId, link, tex, charges, logIndex = currentItem()
    local list = _G.WaystrideFrame
    if not itemId or ns.IsPaused() or not ns.profile.uiShown or not (list and list:IsShown()) then
        b:SetAttribute("item", nil)
        b.link, b.logIndex = nil, nil
        b:Hide()
        return
    end
    b:SetAttribute("item", "item:" .. itemId)
    b.link, b.logIndex = link, logIndex
    icon:SetTexture(tex)
    count:SetText((charges and charges > 1) and charges or "")
    -- Place it just left of the step list's top-left corner, by screen position.
    b:ClearAllPoints()
    local left, top = list:GetLeft(), list:GetTop()
    if left and top then
        local scale = list:GetEffectiveScale() / UIParent:GetEffectiveScale()
        b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left * scale - 6, top * scale - 34)
    else
        b:SetPoint("CENTER", UIParent, "CENTER", -200, 0)
    end
    b:Show()
    IB.UpdateCooldown()
end

function IB.UpdateCooldown()
    if not b.logIndex or not GetQuestLogSpecialItemCooldown then return end
    local start, duration, enable = GetQuestLogSpecialItemCooldown(b.logIndex)
    if start and duration and enable and enable ~= 0 then cooldown:SetCooldown(start, duration) end
end

ns.On("WS_PLAN_UPDATED", function() IB.Update() end)
ns.On("WS_PAUSE", function() IB.Update() end)
ns.On("WS_PROGRESS", function() IB.Update() end)
ns.On("WS_FRAME_MOVED", function() IB.Update() end)
ns.On("PLAYER_REGEN_ENABLED", function() if pending then IB.Update() end end)
ns.On("BAG_UPDATE_COOLDOWN", function() IB.UpdateCooldown() end)

ns.loaded.ItemButton = true

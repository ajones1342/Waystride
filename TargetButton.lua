-- TargetButton: one button (or key) that targets what the current step is about: the
-- quest giver, the mobs to kill, or the mobs that drop the item.
--
-- Targeting is protected, so this is a secure button running a macro, like the quest
-- item button: it works in combat, but which names it looks for can only change
-- between fights. Marking is protected too, so the raid marker is part of the macro.
-- Bind a key to it under Key Bindings > AddOns > Waystride.

local _, ns = ...
if ns.disabled then return end

local TB = {}
ns.TargetButton = TB

local MAX_TEXT = 250   -- the game refuses longer macro text on a button
local MAX_NAMES = 5

local b = CreateFrame("Button", "WaystrideTargetButton", UIParent, "SecureActionButtonTemplate")
b:SetSize(36, 36)
b:SetFrameStrata("MEDIUM")
-- Both, acting on release: works whatever the player's "cast on key down" setting is.
b:RegisterForClicks("AnyUp", "AnyDown")
b:SetAttribute("useOnKeyDown", false)
b:SetAttribute("type", "macro")
b:Hide()

local icon = b:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints()
icon:SetTexture("Interface\\Icons\\Ability_Hunter_SniperShot")
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
local border = b:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
border:SetPoint("CENTER")
border:SetSize(62, 62)
b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

b:SetScript("OnEnter", function(self)
    if not self.names then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Target for the current step")
    for _, name in ipairs(self.names) do GameTooltip:AddLine(name, 1, 1, 1) end
    local key = GetBindingKey and GetBindingKey("CLICK WaystrideTargetButton:LeftButton")
    GameTooltip:AddLine(key and ("Key: " .. key) or "Bind a key under Key Bindings > AddOns > Waystride.", 0.5, 0.75, 1, true)
    GameTooltip:Show()
end)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- The names to look for in a step, best first. Second result: they are mobs.
function TB.Names(step)
    if not step then return {} end
    local out, seen = {}, {}
    local function add(name)
        -- A line break would start a macro line of its own; ";" splits options.
        name = name and tostring(name):gsub("[\r\n;%[%]]", "")
        if name and name ~= "" and not seen[name] and #out < MAX_NAMES then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    if step.kind == "objective" then
        local rec = ns.Data.Get(step.quest)
        local o = rec and rec.objectives[step.index]
        if not o then return out end
        if o.kind == "npc" then
            add(ns.Data.NpcName(o.id))
            return out, false
        end
        if o.kind == "kill" then
            for _, id in ipairs(o.npcs or {}) do add(ns.Data.NpcName(id)) end
            if #out == 0 then add(ns.Data.NpcName(o.id)) end
        elseif o.kind == "item" then
            add(o.source)
            -- Others that drop it in the same zone.
            local ok, drops = pcall(ns.LibQuestieDB.Item.npcDrops, o.partId or o.id)
            for _, id in ipairs(ok and o.source and drops or {}) do
                local info = ns.NpcIndex.info[id]
                if info and step.point and info.zone == step.point.area then add(ns.Data.NpcName(id)) end
            end
        end
        return out, true
    end
    if step.kind == "grind" or step.kind == "petgrind" then
        add(step.spot and step.spot.name or step.mob)
        return out, true
    end
    if step.kind == "taming" and step.mob then add(step.mob) return out, false end -- to tame, so no skull
    if step.point and step.point.who == "npc" then add(step.point.name) end
    return out, false
end

-- "!8" sets the skull without taking it off again. In a raid only leaders may mark.
local function markLine()
    if not ns.profile.targetMark then return nil end
    if IsInRaid and IsInRaid() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then return nil end
    return "/targetmarker [harm,nodead] !8"
end

-- In a fight a living target is only given up for one of the names; out of one, a press
-- that finds nothing leaves no target, so you can tell.
function TB.Macro(names, mobs)
    local mark = mobs and markLine()
    local text = "/cleartarget [nocombat][dead]"
    local room = MAX_TEXT - (mark and #mark + 1 or 0)
    for i, name in ipairs(names) do
        local lines = "\n/targetexact " .. (i > 1 and "[noexists] " or "") .. name .. "\n/cleartarget [dead]"
        if #text + #lines > room then break end
        text = text .. lines
    end
    return mark and (text .. "\n" .. mark) or text
end

local pending = false

function TB.Update()
    if InCombatLockdown() then pending = true return end
    pending = false
    local plan = ns.Planner.plan
    local names, mobs = {}, false
    if ns.profile.targetButton and not ns.IsPaused() then names, mobs = TB.Names(plan and plan.steps[1]) end
    if #names == 0 then
        b:SetAttribute("macrotext", nil)
        b.names = nil
        b:Hide()
        return
    end
    b:SetAttribute("macrotext", TB.Macro(names, mobs))
    b.names = names
    -- With the step list hidden the key still works; only the picture goes.
    local list = _G.WaystrideFrame
    if not ns.profile.uiShown or not (list and list:IsShown()) then b:Hide() return end
    -- Beside the step list, under the quest item button, by screen position.
    b:ClearAllPoints()
    local left, top = list:GetLeft(), list:GetTop()
    if left and top then
        local scale = list:GetEffectiveScale() / UIParent:GetEffectiveScale()
        b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left * scale - 6, top * scale - 76)
    else
        b:SetPoint("CENTER", UIParent, "CENTER", -200, -42)
    end
    b:Show()
end

for _, event in ipairs({ "WS_PLAN_UPDATED", "WS_PAUSE", "WS_PROGRESS", "WS_FRAME_MOVED", "WS_PROFILE_CHANGED", "WS_NPC_INDEX_READY" }) do
    ns.On(event, function() TB.Update() end)
end
ns.On("PLAYER_REGEN_ENABLED", function() if pending then TB.Update() end end)

ns.loaded.TargetButton = true

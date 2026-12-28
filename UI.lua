-- UI: the step list. A large card for the current step with a live objective
-- tracker, then the upcoming steps in smaller text.

local _, ns = ...
if ns.disabled then return end

local UI = {}
ns.UI = UI

local WIDTH = 360
local MAX_NEXT = 12
local MAX_OBJECTIVES = 6
local PAD = 10

local KIND_LABEL = {
    pickup = { "ACCEPT", 1.0, 0.82, 0.0 },
    objective = { "OBJECTIVE", 0.45, 0.8, 1.0 },
    turnin = { "TURN IN", 0.3, 1.0, 0.4 },
    train = { "TRAIN", 0.8, 0.6, 1.0 },
    vendor = { "VENDOR", 0.9, 0.9, 0.9 },
    sell = { "SELL", 1.0, 0.82, 0.2 },
    rest = { "END OF SESSION", 0.6, 0.8, 1.0 },
    grind = { "GRIND", 1.0, 0.55, 0.25 },
    petgrind = { "PET", 0.65, 0.9, 0.35 },
    dungeon = { "DUNGEON", 0.9, 0.4, 0.9 },
    legacy = { "LEGACY", 0.4, 0.8, 1.0 },
    explore = { "EXPLORE", 0.4, 0.8, 1.0 },
    shop = { "RESTOCK", 0.9, 0.9, 0.9 },
    flightpath = { "FLIGHT PATH", 0.5, 0.85, 1.0 },
    bind = { "HEARTHSTONE", 0.6, 0.8, 1.0 },
    gear = { "GEAR UPGRADE", 0.4, 1.0, 0.5 },
    taming = { "PET SKILLS", 0.65, 0.9, 0.35 },
    farm = { "FARM", 0.85, 0.75, 0.35 },
    corpse = { "YOU DIED", 0.75, 0.75, 0.85 },
}

-- Icon for a step: the yellow ! and ? for accept and turn in, and a hint of the
-- objective type otherwise.
local ICONS = {
    pickup = "Interface\\GossipFrame\\AvailableQuestIcon",
    turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
    kill = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull",
    item = "Interface\\Icons\\INV_Misc_Bag_08",
    object = "Interface\\Icons\\INV_Misc_Gear_01",
    event = "Interface\\Icons\\INV_Misc_Map_01",
    npc = "Interface\\GossipFrame\\GossipGossipIcon",
}
local SPECIAL_ICONS = {
    corpse = "Interface\\Icons\\Spell_Holy_Resurrection",
    train = "Interface\\Icons\\INV_Misc_Book_09", vendor = "Interface\\Icons\\INV_Misc_Coin_02", sell = "Interface\\Icons\\INV_Misc_Coin_02",
    rest = "Interface\\Icons\\Spell_Nature_Sleep", grind = "Interface\\Icons\\Ability_Warrior_Rampage",
    petgrind = "Interface\\Icons\\Ability_Hunter_BeastTaming",
    dungeon = "Interface\\Icons\\INV_Misc_Key_14",
    legacy = "Interface\\Icons\\INV_Misc_Map02",
    explore = "Interface\\Icons\\INV_Misc_Spyglass_02",
    shop = "Interface\\Icons\\INV_Misc_Bag_10",
    flightpath = "Interface\\Icons\\Ability_Hunter_EagleEye",
    bind = "Interface\\Icons\\INV_Misc_Rune_01",
    gear = "Interface\\Icons\\INV_Chest_Chain",
    taming = "Interface\\Icons\\Ability_Hunter_BeastTaming",
    farm = "Interface\\Icons\\INV_Misc_Flower_02",
}
local function stepIcon(step)
    if SPECIAL_ICONS[step.kind] then return SPECIAL_ICONS[step.kind] end
    if step.kind == "objective" then return ICONS[step.objKind] or ICONS.event end
    if step.anywhere then return "Interface\\Icons\\INV_Misc_Note_01" end
    return ICONS[step.kind]
end
local function setIcon(tex, path)
    tex:SetTexture(path)
    if path:find("\\Icons\\") then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else tex:SetTexCoord(0, 1, 0, 1) end
end

-- Frame ------------------------------------------------------------------------

local f = CreateFrame("Frame", "WaystrideFrame", UIParent, "BackdropTemplate")
f:SetSize(WIDTH, 120)
f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    ns.profile.framePos = { point, relPoint, x, y }
    ns.Fire("WS_FRAME_MOVED")
end)
f:SetClampedToScreen(true)
f:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
f:SetBackdropColor(0.02, 0.03, 0.05, 0.88)
f:SetBackdropBorderColor(0.55, 0.65, 0.8, 0.9)

-- Soft header band.
local band = f:CreateTexture(nil, "BORDER")
band:SetPoint("TOPLEFT", 4, -4)
band:SetPoint("TOPRIGHT", -4, -4)
band:SetHeight(22)
band:SetTexture("Interface\\Buttons\\WHITE8x8")
if band.SetGradient and CreateColor then
    band:SetGradient("VERTICAL", CreateColor(0.1, 0.18, 0.28, 0.0), CreateColor(0.15, 0.3, 0.45, 0.6))
else
    band:SetVertexColor(0.12, 0.22, 0.34, 0.5)
end
f:Hide()

-- Header
local logo = f:CreateTexture(nil, "ARTWORK")
logo:SetSize(16, 16)
logo:SetPoint("TOPLEFT", PAD - 2, -7)
logo:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
title:SetJustifyH("LEFT")
if title.SetWordWrap then title:SetWordWrap(false) end
title:SetText("Waystride")

-- Everything that is not needed at a glance sits behind one button.
local menuBtn = CreateFrame("Button", nil, f)
menuBtn:SetSize(16, 16)
menuBtn:SetPoint("TOPRIGHT", -8, -6)
menuBtn:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
menuBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
menuBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
-- The number of gear upgrades in your bags.
local badge = menuBtn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
badge:SetPoint("BOTTOMRIGHT", 4, -4)
badge:SetTextColor(0.3, 1, 0.4)
function UI.GearBadge()
    local n = 0
    for _, u in pairs(ns.Gear.Upgrades()) do if not u.left then n = n + 1 end end
    UI.gearUpgrades = n
    badge:SetText(n > 0 and n or "")
end

local function replanNow()
    ns.State.RefreshAll()
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
    ns.Print("Replanning from here.")
end

function UI.OpenMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then ns.Settings.Toggle() return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Waystride")
        -- A moment later, so this menu is closed before the next one opens.
        root:CreateButton("Mode and focus...", function() C_Timer.After(0, function() ns.Focus.OpenMenu(owner) end) end)
        root:CreateButton("Replan from here", replanNow)
        root:CreateButton(ns.char.logoutAt and "|cff66dd66Play on (no log-out stop)|r" or "Log out in 20 minutes", function()
            if ns.char.logoutAt then ns.Session.PlayOn() else ns.Session.LogOutIn(20) end
        end)
        root:CreateButton(ns.Planner.turnIn and "|cff66dd66Stop the turn-in run|r" or "Turn-in run (hand in every completed quest)", function()
            if ns.Planner.turnIn then ns.Planner.StopTurnIn() else ns.Planner.StartTurnIn() end
        end)
        if ns.Group.Size() > 1 then
            root:CreateButton(ns.Party.Leading() and "|cff66dd66Stop leading the party's route|r" or ns.Party.Following() and "|cff66dd66Stop following " .. ns.Party.Short(ns.Party.Following()) .. "|r"
                or "Lead the party's route", function() if not ns.Party.Stop() then ns.Party.Lead() end end)
            root:CreateButton("Party (progress and shared route)", function() ns.Panels.Show("group") end)
        end
        root:CreateDivider()
        local n = UI.gearUpgrades or 0
        root:CreateButton(n > 0 and string.format("Gear  |cff4dff66(%d upgrade%s)|r", n, n == 1 and "" or "s") or "Gear", function() ns.GearPanel.Toggle() end)
        root:CreateButton("Farming (herbs, ore, skins, fish, cloth, items)", function() ns.FarmPanel.Toggle() end)
        if ns.Taming.Api() then root:CreateButton("Learn pet skills (route of beasts to tame)", function() ns.Taming.Command("") end) end
        root:CreateButton("Gear finder (upgrades to go and get)", function() ns.FinderPanel.Toggle() end)
        local goal = ns.GearFinder.Goal()
        if goal then root:CreateButton("|cff66dd66Stop going for " .. tostring(goal.name) .. "|r", function() ns.GearFinder.Clear() end) end
        local drop = 0
        for _, e in ipairs(ns.LogCleanup.List()) do if not e.inRoute then drop = drop + 1 end end
        root:CreateButton(drop > 0 and string.format("Quest log cleanup  (%d)", drop) or "Quest log cleanup", function() ns.LogCleanup.Toggle() end)
        root:CreateButton("Pace (XP per hour, time to " .. (ns.State.maxLevel or 60) .. ")", function() ns.PacePanel.Toggle() end)
        root:CreateButton("Info (why this step, dungeons, forecast)", function() ns.Panels.Toggle() end)
        root:CreateDivider()
        root:CreateButton(ns.profile.collapsed and "Show upcoming steps" or "Hide upcoming steps", function()
            ns.profile.collapsed = not ns.profile.collapsed
            UI.Refresh()
        end)
        root:CreateButton("Settings", function() ns.Settings.Toggle() end)
    end)
end
menuBtn:SetScript("OnClick", function(self, button)
    if button == "RightButton" then ns.Settings.Toggle() else UI.OpenMenu(self) end
end)
menuBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Waystride menu")
    GameTooltip:AddLine("Replan, turn-in run, gear, quest log cleanup, pace, info and settings. Right-click opens settings.", 1, 1, 1, true)
    local n = UI.gearUpgrades or 0
    if n > 0 then GameTooltip:AddLine(string.format("%d gear upgrade%s in your bags.", n, n == 1 and "" or "s"), 0.3, 1, 0.4) end
    GameTooltip:Show()
end)
menuBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Pause: turn the guidance off for a while (arrow, auto actions, prompts).
local pause = CreateFrame("Button", nil, f)
pause:SetSize(16, 16)
pause:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
local function pauseArt()
    if ns.IsPaused() then
        pause:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    else
        pause:SetNormalTexture("Interface\\TimeManager\\PauseButton")
    end
end
pause:SetScript("OnClick", function() ns.SetPaused() end)
pause:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(ns.IsPaused() and "Resume guidance" or "Pause guidance")
    GameTooltip:AddLine(ns.IsPaused() and "Bring back the arrow, waypoints and automatic actions."
        or "Turn off the arrow, waypoints, map pins, quest item button, automatic quest accept and turn-in, flights, "
        .. "vendor actions and prompts until you resume or reload. The route keeps updating.", 1, 1, 1, true)
    GameTooltip:Show()
end)
pause:SetScript("OnLeave", function() GameTooltip:Hide() end)

pause:SetPoint("RIGHT", menuBtn, "LEFT", -6, 0)

local summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
summary:SetPoint("RIGHT", pause, "LEFT", -8, 0)
title:SetPoint("RIGHT", summary, "LEFT", -8, 0) -- long text is cut off, never drawn over the buttons

-- The mode text is a button too: it opens the mode and focus menu. It covers most
-- of the header, so it also passes drags on to the window.
local modeBtn = CreateFrame("Button", nil, f)
modeBtn:SetPoint("TOPLEFT", 4, -4)
modeBtn:SetPoint("RIGHT", summary, "LEFT", -4, 0)
modeBtn:SetHeight(21)
modeBtn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8", "ADD")
local modeHl = modeBtn:GetHighlightTexture()
if modeHl then modeHl:SetVertexColor(0.3, 0.5, 0.7, 0.25) end
modeBtn:RegisterForDrag("LeftButton")
modeBtn:SetScript("OnDragStart", function() f:StartMoving() end)
modeBtn:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
modeBtn:SetScript("OnClick", function(self) ns.Focus.OpenMenu(self) end)
modeBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Waystride")
    GameTooltip:AddLine(UI.HeaderText(), 1, 1, 1, true)
    GameTooltip:AddLine("Click to pick the route mode, or to base the route on a zone or a quest. Drag to move.", 1, 1, 1, true)
    GameTooltip:Show()
end)
modeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- XP bar: your current XP, with the XP this route will earn shown ahead of it.
local xpBar = CreateFrame("StatusBar", nil, f)
xpBar:SetPoint("TOPLEFT", PAD - 4, -27)
xpBar:SetPoint("TOPRIGHT", -(PAD - 4), -27)
xpBar:SetHeight(6)
xpBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
xpBar:SetStatusBarColor(0.58, 0.0, 0.55)
xpBar:SetMinMaxValues(0, 1)
local xpBg = xpBar:CreateTexture(nil, "BACKGROUND")
xpBg:SetAllPoints()
xpBg:SetColorTexture(0, 0, 0, 0.5)
local xpPlan = xpBar:CreateTexture(nil, "BORDER")
xpPlan:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
xpPlan:SetVertexColor(0.25, 0.55, 1, 0.6)
xpPlan:SetPoint("TOP")
xpPlan:SetPoint("BOTTOM")
xpBar:EnableMouse(true)
xpBar:SetScript("OnEnter", function(self)
    local S, plan = ns.State, ns.Planner.plan
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(string.format("Level %d: %d / %d xp", S.level or 0, S.xp or 0, S.xpMax or 0))
    local rested = GetXPExhaustion and GetXPExhaustion()
    if rested and ns.Util.Usable(rested) and rested > 0 then
        GameTooltip:AddLine(string.format("Rested: %d xp (doubles kill XP)", rested), 0.4, 0.6, 1)
    end
    if plan and plan.xp > 0 and plan.seconds > 0 then
        local rate = plan.xp / plan.seconds
        local need = (S.xpMax or 0) - (S.xp or 0)
        GameTooltip:AddLine(string.format("Next level in about %d min", math.ceil(need / rate / 60)), 1, 0.82, 0)
    end
    if plan and plan.petSeconds then
        local pm = math.ceil(plan.petSeconds / 60)
        GameTooltip:AddLine(string.format("Pet grind: +%d xp for you in about %s", plan.petXP or 0,
            pm >= 60 and string.format("%dh%02dm", pm / 60, pm % 60) or (pm .. "m")), 0.65, 0.9, 0.35)
    end
    if plan and plan.xp > 0 then
        GameTooltip:AddLine(string.format("This route: +%d xp in about %s", plan.xp, (plan.seconds >= 3600)
            and string.format("%dh%02dm", plan.seconds / 3600, (plan.seconds % 3600) / 60)
            or string.format("%dm", math.ceil(plan.seconds / 60))), 0.5, 0.75, 1)
        -- The quest route alone: a pet grind has its own line.
        local secs, xp = plan.seconds - (plan.petSeconds or 0), plan.xp - (plan.petXP or 0)
        if secs > 0 then GameTooltip:AddLine(string.format("About %.1fk xp per hour", xp / secs * 3.6), 0.5, 0.75, 1) end
    end
    local real = ns.Pace.PerHour(ns.Pace.Session())
    if real then GameTooltip:AddLine(string.format("You this session: %.1fk xp per hour (/ws pace)", real / 1000), 0.3, 1, 0.4) end
    GameTooltip:Show()
end)
xpBar:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function updateXpBar()
    local S, plan = ns.State, ns.Planner.plan
    local max = (S.xpMax and S.xpMax > 0) and S.xpMax or 1
    local cur = math.min((S.xp or 0) / max, 1)
    xpBar:SetValue(cur)
    local gain = plan and plan.xp or 0
    local w = xpBar:GetWidth()
    local ahead = math.min(gain / max, 1 - cur)
    if ahead > 0 and w > 0 then
        xpPlan:ClearAllPoints()
        xpPlan:SetPoint("TOPLEFT", xpBar, "TOPLEFT", w * cur, 0)
        xpPlan:SetPoint("BOTTOMLEFT", xpBar, "BOTTOMLEFT", w * cur, 0)
        xpPlan:SetWidth(math.max(1, w * ahead))
        xpPlan:Show()
    else
        xpPlan:Hide()
    end
end
summary:SetJustifyH("RIGHT")

-- Current step card
local card = CreateFrame("Frame", nil, f, "BackdropTemplate")
card:SetPoint("TOPLEFT", PAD - 6, -37)
card:SetPoint("TOPRIGHT", -(PAD - 6), -37)
card:SetHeight(100)
card:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
card:SetBackdropColor(0.07, 0.11, 0.17, 0.95)
card:SetBackdropBorderColor(0.35, 0.6, 0.85, 1)

-- Gentle glow on the left behind the icon.
local glow = card:CreateTexture(nil, "BORDER")
glow:SetPoint("TOPLEFT", 4, -4)
glow:SetPoint("BOTTOMLEFT", 4, 4)
glow:SetWidth(90)
glow:SetTexture("Interface\\Buttons\\WHITE8x8")

local icon = card:CreateTexture(nil, "ARTWORK")
icon:SetSize(28, 28)
icon:SetPoint("TOPLEFT", 12, -10)

local accent = card:CreateTexture(nil, "ARTWORK")
accent:SetPoint("TOPLEFT", 4, -4)
accent:SetPoint("BOTTOMLEFT", 4, 4)
accent:SetWidth(3)
accent:SetColorTexture(0.45, 0.8, 1, 1)

local kindText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
kindText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 0)

-- Rest warnings when the client hides health and mana numbers from addons
-- (Forever's newer client): Waystride cannot read them, but the game can still
-- fade a label in or out from them. A step curve turns the hidden percentage
-- into 1 below the line and 0 above it, and that becomes the label's alpha.
local restHp = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
restHp:SetPoint("LEFT", kindText, "RIGHT", 10, 0)
restHp:SetText("|cffff6060REST: HEALTH|r")
restHp:SetAlpha(0)
local restMp = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
restMp:SetPoint("LEFT", restHp, "RIGHT", 8, 0)
restMp:SetText("|cff6fa8ffREST: MANA|r")
restMp:SetAlpha(0)

local function stepCurve(line)
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
    local ok, curve = pcall(function()
        local c = C_CurveUtil.CreateCurve()
        if c.SetType and Enum and Enum.LuaCurveType then c:SetType(Enum.LuaCurveType.Step) end
        c:AddPoint(0, 1)
        c:AddPoint(line, 0)
        c:AddPoint(1, 0)
        return c
    end)
    return ok and curve or nil
end
local hpCurve, mpCurve

-- Sets the two labels from hidden values. Returns true when the game took it.
function UI.RestLabels(show)
    UI.restDisplay = nil
    if not show or InCombatLockdown() then restHp:SetAlpha(0) restMp:SetAlpha(0) return false end
    hpCurve = hpCurve or stepCurve(0.6)
    mpCurve = mpCurve or stepCurve(0.4)
    if not hpCurve then return false end
    local okH = pcall(function() restHp:SetAlpha(UnitHealthPercent("player", true, hpCurve)) end)
    local okM = mpCurve and pcall(function() restMp:SetAlpha(UnitPowerPercent("player", 0, false, mpCurve)) end)
    if not okH then restHp:SetAlpha(0) end
    if not okM then restMp:SetAlpha(0) end
    UI.restDisplay = (okH and "health" or "") .. ((okH and okM) and " and " or "") .. (okM and "mana" or "")
    return okH or okM
end

local distText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
distText:SetPoint("TOPRIGHT", -10, -10)
distText:SetJustifyH("RIGHT")

-- "12:34" for a timed quest's clock.
local function clock(secs)
    secs = math.max(0, math.floor(secs))
    if secs >= 3600 then return string.format("%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60) end
    return string.format("%d:%02d", secs / 60, secs % 60)
end
UI.Clock = clock

-- The timer line for a step's quest: red when the steps left look longer than
-- the time left, gold otherwise.
local function timerLine(step)
    local left = step and step.quest and ns.State.TimeLeft(step.quest)
    if not left then return nil end
    local need = 0
    local plan = ns.Planner.plan
    for _, st in ipairs(plan and plan.steps or {}) do
        if st.quest == step.quest then need = need + (st.eta or st.work or 0) end
    end
    local color = (need > 0 and need > left) and "|cffff5050" or "|cffffd040"
    return color .. "Timer " .. clock(left) .. "|r"
end
UI.TimerLine = timerLine

local questText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
questText:SetPoint("TOPLEFT", kindText, "BOTTOMLEFT", 0, -4)
questText:SetPoint("RIGHT", card, "RIGHT", -10, 0)
questText:SetJustifyH("LEFT")
questText:SetWordWrap(true)

local actionText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
actionText:SetPoint("TOPLEFT", questText, "BOTTOMLEFT", 0, -4)
actionText:SetPoint("RIGHT", card, "RIGHT", -10, 0)
actionText:SetJustifyH("LEFT")
actionText:SetWordWrap(true)

-- Pre-pull line: mob levels, danger, rest warning, Hearthstone, nodes along the way.
local infoText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
infoText:SetPoint("TOPLEFT", actionText, "BOTTOMLEFT", 0, -4)
infoText:SetPoint("RIGHT", card, "RIGHT", -10, 0)
infoText:SetJustifyH("LEFT")
infoText:SetWordWrap(true)

-- Objective tracker: one row per objective with a thin progress bar.
local objRows = {}
for i = 1, MAX_OBJECTIVES do
    local row = CreateFrame("Frame", nil, card)
    row:SetHeight(20)
    local check = row:CreateTexture(nil, "OVERLAY")
    check:SetSize(12, 12)
    check:SetPoint("TOPLEFT", 0, -1)
    check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    row.check = check
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 16, 0)
    text:SetPoint("RIGHT", row, "RIGHT", -44, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    row.text = text
    local count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    count:SetPoint("TOPRIGHT", 0, 0)
    count:SetJustifyH("RIGHT")
    row.count = count
    local bar = CreateFrame("StatusBar", nil, row)
    bar:SetPoint("BOTTOMLEFT", 16, 2)
    bar:SetPoint("BOTTOMRIGHT", 0, 2)
    bar:SetHeight(3)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    bar:SetMinMaxValues(0, 1)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.1)
    row.bar = bar
    row:Hide()
    objRows[i] = row
end

-- "Wait until 36": shown on the card for High or Deadly quests.
local deferBtn = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
deferBtn:SetSize(110, 20)
deferBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
deferBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
deferBtn:Hide()
local function deferClick(self, button)
    if not self.quest then return end
    local to = self.level
    if IsShiftKeyDown and IsShiftKeyDown() then to = to + 2 end
    if button == "RightButton" then
        ns.Defer.Accept(self.quest)
        ns.Print("Keeping " .. tostring(self.name) .. " in the route.")
    else
        ns.Defer.Defer(self.quest, to)
    end
end
deferBtn:SetScript("OnClick", deferClick)
UI.DeferClick = deferClick
deferBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
    GameTooltip:AddLine("Put this quest off", 1, 0.82, 0)
    GameTooltip:AddLine(string.format("Danger: %s%s", tostring(self.label), self.why and (" (" .. self.why .. ")") or ""), 1, 0.6, 0.3, true)
    GameTooltip:AddLine(string.format("Click: wait until level %d. Shift-click: level %d.", self.level, self.level + 2), 1, 1, 1, true)
    GameTooltip:AddLine("Right-click: keep it, and stop showing this button for it.", 1, 1, 1, true)
    GameTooltip:AddLine("It comes back as soon as it is no longer High danger, checked at every level-up. /ws undefer brings it back early.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end)
deferBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- "Come back later": in its place while the step gets nowhere (Stall.lua).
local laterBtn = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
laterBtn:SetSize(130, 20)
laterBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
laterBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
laterBtn:SetText("Come back later")
laterBtn:Hide()
laterBtn:SetScript("OnClick", function(self, button)
    if not self.offer then return end
    if button == "RightButton" then ns.Stall.Keep(self.offer.quest) else ns.Stall.Later(self.offer.quest) end
end)
laterBtn:SetScript("OnEnter", function(self)
    if not self.offer then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
    GameTooltip:AddLine("Come back later", 1, 0.82, 0)
    GameTooltip:AddLine("This goes much slower than it should. Click: leave it for 20 minutes and do this first:", 1, 1, 1, true)
    GameTooltip:AddLine(ns.Planner.Describe(self.offer.instead), 0.6, 0.85, 1, true)
    GameTooltip:AddLine("Right-click: keep at it, and ask again only after twice as long.", 1, 1, 1, true)
    GameTooltip:Show()
end)
laterBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
UI.LaterButton = laterBtn

UI.DeferButton = deferBtn
local function updateDefer(step)
    deferBtn:Hide()
    deferBtn.quest = nil
    laterBtn:Hide()
    local offer = step and ns.Planner.plan and ns.Planner.plan.steps[1] == step and ns.Stall.Offer() or nil
    laterBtn.offer = offer
    if offer then laterBtn:Show() return true end
    if not ns.Defer or not step or not step.quest or step.quest <= 0 then return false end
    local rec = ns.Data.Get(step.quest)
    if not rec or (ns.char.dangerOk and ns.char.dangerOk[rec.id]) then return false end
    local level = ns.State.level
    local score, why = ns.Danger.Score(rec, level)
    if score < ns.Defer.ASK_AT then return false end
    deferBtn.quest, deferBtn.name = rec.id, rec.name
    deferBtn.level = ns.Defer.SaferLevel(rec, level)
    deferBtn.label = ns.Danger.Label(score)
    deferBtn.why = why and #why > 0 and table.concat({ why[1], why[2] }, ", ") or nil
    deferBtn.caption = "Wait until " .. deferBtn.level
    deferBtn:SetText(deferBtn.caption)
    deferBtn:Show()
    return true
end

local xpText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
xpText:SetJustifyH("LEFT")

-- Up next
local nextHeader = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
nextHeader:SetText("UP NEXT")

local lines = {}
for i = 1, MAX_NEXT do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(WIDTH - 2 * PAD, 16)
    local zebra = b:CreateTexture(nil, "BACKGROUND")
    zebra:SetAllPoints()
    zebra:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.03 or 0)
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetSize(12, 12)
    ic:SetPoint("LEFT", 2, 0)
    b.icon = ic
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", ic, "RIGHT", 6, 0)
    t:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    b.text = t
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
    b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
    lines[i] = b
end

-- Tooltip and clicks, shared by the card and the list -------------------------

local function stepTooltip(self)
    if not self.step then return end
    local s = self.step
    local rec = ns.Data.Get(s.quest)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(rec and rec.name or ("Quest " .. s.quest))
    if rec then
        local level = ns.State.level
        local white = { 1, 1, 1, 1, 1, 1 }
        GameTooltip:AddDoubleLine("Quest level", rec.scales and ("yours (from " .. tostring(rec.minLevel or 1) .. ")") or tostring(rec.level or "?"), unpack(white))
        if rec.start and rec.start.name then GameTooltip:AddDoubleLine("Quest giver", rec.start.name, unpack(white)) end
        if rec.startItemName then GameTooltip:AddDoubleLine("Starts from item", rec.startItemName, unpack(white)) end
        if rec.finish and rec.finish.name then GameTooltip:AddDoubleLine("Turn in", rec.finish.name, unpack(white)) end
        GameTooltip:AddDoubleLine("XP", tostring(math.floor(ns.Score.XP(rec, level))), unpack(white))
        local chain = ns.Score.ChainValue(rec, level)
        if chain > 0 then GameTooltip:AddDoubleLine("Chain value", tostring(math.floor(chain)), unpack(white)) end
        GameTooltip:AddDoubleLine("Step time", string.format("%ds", s.work), unpack(white))
        if s.point and s.point.map and C_Map.GetMapInfo then
            local info = C_Map.GetMapInfo(s.point.map)
            if info and info.name then GameTooltip:AddDoubleLine("Zone", info.name, unpack(white)) end
        end
        if rec.classQuest then GameTooltip:AddLine("Class quest", 0.6, 0.9, 1) end
        if rec.source == "harvest" then GameTooltip:AddLine("From your harvested data", 0.6, 1, 0.6) end
    end
    GameTooltip:AddLine("Left-click to point the arrow here. Right-click to skip this quest.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function stepClick(self, button)
    if not self.step then return end
    if button == "RightButton" then
        UI.Skip(self.step.quest)
    elseif self.step.point and not self.step.anywhere then
        ns.Nav.Point(ns.Travel.ArrowTarget(self.step))
    end
end

for _, b in ipairs(lines) do
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnEnter", stepTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", stepClick)
end
card:EnableMouse(true)
card:SetScript("OnEnter", stepTooltip)
card:SetScript("OnLeave", function() GameTooltip:Hide() end)
card:SetScript("OnMouseUp", stepClick)

-- Rendering ---------------------------------------------------------------------

local function fmtTime(secs)
    if secs >= 3600 then return string.format("%dh%02dm", secs / 3600, (secs % 3600) / 60) end
    return string.format("%dm", math.ceil(secs / 60))
end

-- Objectives to show for the current step's quest: live from the quest log when
-- the quest is accepted, otherwise a preview from the database.
local objectivesForStep
local function objectivesFor(step)
    local out, live = objectivesForStep(step)
    -- Ground pickups for other quests near the way there.
    if ns.OnTheWay and #out < MAX_OBJECTIVES then
        local ok, extra = ns.Util.Try(ns.OnTheWay.Find, step, ns.Geo.PlayerPoint(), math.min(2, MAX_OBJECTIVES - #out))
        if ok then
            for _, e in ipairs(extra) do
                out[#out + 1] = { text = "|cffffd040On the way:|r " .. e.text, have = e.have, need = e.need, onTheWay = true }
            end
        end
    end
    return out, live
end

function objectivesForStep(step)
    if step.kind == "petgrind" and ns.Pet then return ns.Pet.Objectives(step), true end
    local out = {}
    local active = ns.State.active[step.quest]
    if active then
        local mine = step.kind == "objective" and active.objectives[step.index or 0] or nil
        for i, o in ipairs(active.shown or active.objectives) do
            out[i] = { text = o.text or "", have = o.have, need = o.need, done = o.finished, current = mine == o }
        end
        return out, true
    end
    local rec = ns.Data.Get(step.quest)
    if rec then
        for i, o in ipairs(rec.objectives) do
            local label = o.text or "Objective"
            if o.need and o.need > 1 then label = o.need .. " " .. label end
            out[i] = { text = label, preview = true }
        end
    end
    return out, false
end

-- Whether to rest before the next pull: "health" below 60%, "mana" below 40%,
-- else nil. Nil in combat and when the client hides the values.
-- Health or mana as a fraction 0-1, or nil when the client will not say.
-- Tries the plain values first, then the newer percent functions, since the
-- Midnight client can hide raw values from addons. `how` says which worked.
local function fraction(kind)
    local U = ns.Util
    local cur, max
    if kind == "health" then
        cur, max = UnitHealth("player"), UnitHealthMax("player")
    else
        cur, max = UnitPower("player", 0), UnitPowerMax("player", 0)
    end
    if U.Usable(cur) and U.Usable(max) and type(cur) == "number" and type(max) == "number" then
        if max <= 0 then return nil, "none" end
        return cur / max, "values"
    end
    local fn = kind == "health" and rawget(_G, "UnitHealthPercent") or rawget(_G, "UnitPowerPercent")
    if type(fn) == "function" then
        local ok, pct
        if kind == "health" then ok, pct = pcall(fn, "player") else ok, pct = pcall(fn, "player", 0) end
        if ok and U.Usable(pct) and type(pct) == "number" then
            return (pct > 1) and (pct / 100) or pct, "percent"
        end
    end
    return nil, "hidden"
end
UI.Fraction = fraction

function UI.RestNeed()
    local hp, hpHow = fraction("health")
    local mp, mpHow = fraction("mana")
    UI.restReading = { hp = hp, hpHow = hpHow, mp = mp, mpHow = mpHow, combat = InCombatLockdown() and true or false }
    -- Hidden numbers: let the game show the labels; readable ones use the info line.
    UI.RestLabels(ns.profile.restWarning and (hp == nil or mp == nil))
    if InCombatLockdown() then return nil end
    if hp and hp < 0.6 then return "health", hp end
    if mp and mp < 0.4 then return "mana", mp end
    return nil
end

-- The card's pre-pull line.
function UI.InfoLine(step)
    local parts = {}
    local level = ns.State.level
    if step.kind == "grind" and step.why then parts[#parts + 1] = "|cffffd040" .. step.why .. "|r" end
    if step.kind == "farm" then parts[#parts + 1] = ns.Farm.CardLine() end
    if step.kind == "taming" and step.note then parts[#parts + 1] = "|cffffd040" .. step.note .. "|r" end
    if step.kind == "explore" then
        local e = ns.Planner.plan and (ns.Planner.plan.explore or ns.Planner.plan.areas)
        if e then parts[#parts + 1] = string.format("%d of %d areas left", e.left, e.total) end
        if step.warn then parts[#parts + 1] = "|cffff8040" .. step.warn .. "|r" end
    end
    local rec = step.quest and step.quest > 0 and ns.Data.Get(step.quest)
    local mainLine = rec and ns.Main and ns.Main.CardLine(rec.id)
    if mainLine then parts[#parts + 1] = mainLine end
    local partyLine = ns.Party.CardLine(step)
    if partyLine then parts[#parts + 1] = partyLine end
    local slow = ns.Planner.plan and ns.Planner.plan.steps[1] == step and ns.Stall.CardLine()
    if slow then parts[#parts + 1] = slow end
    local death = ns.Death.CardLine(step)
    if death then parts[#parts + 1] = death end
    local shop = ns.Supplies.CardLine(step)
    if shop then parts[#parts + 1] = shop end
    local dings = ns.LevelUp.CardLine(step)
    if dings then parts[#parts + 1] = dings end
    local ahead = ns.Planner.plan and ns.Planner.plan.steps[1] == step and ns.Threat.CardLine(step)
    if ahead then parts[#parts + 1] = ahead end
    if step.kind == "objective" and (step.objKind == "kill" or step.objKind == "item" and step.how ~= "object" and step.how ~= "vendor") and ns.Score.Rested() > 0 then
        parts[#parts + 1] = "|cff6fa8ffRested: kills give double XP|r"
    end
    if rec and step.kind ~= "turnin" then
        local lo, hi
        for _, o in ipairs(rec.objectives or {}) do
            local npc = (o.kind == "kill" and o.id) or o.sourceNpc
            local info = npc and ns.NpcIndex.info[npc]
            if info and info.max > 0 then
                lo = math.min(lo or info.min, info.min)
                hi = math.max(hi or info.max, info.max)
            end
        end
        if lo then parts[#parts + 1] = (lo == hi) and ("Mobs " .. lo) or string.format("Mobs %d-%d", lo, hi) end
        local score = ns.Danger.Score(rec, level)
        local label, r, g, b = ns.Danger.Label(score)
        parts[#parts + 1] = string.format("|cff%02x%02x%02xDanger: %s|r", r * 255, g * 255, b * 255, label)

    end
    if step.kind == "petgrind" and step.spot then
        parts[#parts + 1] = string.format("Mobs %d-%d", step.spot.min or 0, step.spot.max or 0)
        if step.spot.stretched then
            parts[#parts + 1] = "|cffffa040Above your pet's level: the lowest that still give you XP|r"
        end
    elseif ns.Pet and ns.profile.petCatchUp == "info" then
        local petLine = ns.Pet.InfoLine()
        if petLine then parts[#parts + 1] = petLine end
    end
    if ns.profile.restWarning then
        local need, frac = UI.RestNeed()
        -- First on the line, so it is the first thing you read.
        if need == "health" then
            table.insert(parts, 1, string.format("|cffff6060Rest first: health %d%%|r", frac * 100))
        elseif need == "mana" then
            table.insert(parts, 1, string.format("|cff6fa8ffRest first: mana %d%%|r", frac * 100))
        end
    end
    if ns.GetMode() == "hardcore" and ns.Graph then
        if ns.char.hearth then
            parts[#parts + 1] = ns.Graph.HearthReady() and "Hearthstone ready" or "|cffffa040Hearthstone on cooldown|r"
        end
    end
    local pts = {}
    local plan = ns.Planner.plan
    for i = 1, 3 do
        local st = plan and plan.steps[i]
        if st and st.point then pts[#pts + 1] = st.point end
    end
    local nodes = ns.Gather.Near(pts)
    if #nodes > 0 then
        local list = {}
        for i = 1, math.min(3, #nodes) do list[i] = nodes[i][2] .. " " .. nodes[i][1] end
        parts[#parts + 1] = "Along the way: " .. table.concat(list, ", ")
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "   ")
end

local function layoutCard(step)
    local kind = KIND_LABEL[step.kind] or KIND_LABEL.objective
    card.kindLabel = kind[1]
    local tl = timerLine(step)
    kindText:SetText(tl and (kind[1] .. "   " .. tl) or kind[1])
    kindText:SetTextColor(kind[2], kind[3], kind[4])
    accent:SetColorTexture(kind[2], kind[3], kind[4], 1)
    card:SetBackdropBorderColor(kind[2] * 0.8, kind[3] * 0.8, kind[4] * 0.8, 1)
    if glow.SetGradient and CreateColor then
        glow:SetGradient("HORIZONTAL", CreateColor(kind[2], kind[3], kind[4], 0.18), CreateColor(kind[2], kind[3], kind[4], 0))
    else
        glow:SetVertexColor(kind[2], kind[3], kind[4], 0.08)
    end
    setIcon(icon, stepIcon(step))
    icon:Show()

    local name, action = ns.Planner.Parts(step)
    questText:SetText(name)
    local leg = ns.Travel and ns.Travel.LegText(step)
    actionText:SetText(leg and (action .. "\n|cff7fbfff" .. leg .. "|r") or action)

    local infoLine = UI.InfoLine(step)
    infoText:SetText(infoLine or "")
    local objectives, live = objectivesFor(step)
    local anchor = (infoLine and infoLine ~= "") and infoText or actionText
    local shown = 0
    for i = 1, MAX_OBJECTIVES do
        local row = objRows[i]
        local o = objectives[i]
        if o then
            shown = shown + 1
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, i == 1 and -8 or -2)
            row:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            row.text:SetText(o.text)
            if o.preview and not o.onTheWay then
                row.check:Hide()
                row.text:SetTextColor(0.6, 0.6, 0.6)
                row.count:SetText("")
                row.bar:Hide()
            else
                local need = (o.need and o.need > 0) and o.need or 1
                local have = math.min(o.have or 0, need)
                row.check:SetShown(o.done)
                if o.done then
                    row.text:SetTextColor(0.45, 1, 0.45)
                elseif o.current then
                    row.text:SetTextColor(1, 1, 1)
                else
                    row.text:SetTextColor(0.8, 0.8, 0.8)
                end
                row.count:SetText((o.need and o.need > 1) and (have .. "/" .. need) or "")
                row.bar:Show()
                row.bar:SetValue(have / need)
                if o.done then row.bar:SetStatusBarColor(0.3, 0.9, 0.3) else row.bar:SetStatusBarColor(0.35, 0.65, 1) end
            end
            row:Show()
            anchor = row
        else
            row:Hide()
        end
    end

    local rec = ns.Data.Get(step.quest)
    local xp = rec and ns.Score.XP(rec, ns.State.level) or 0
    xpText:ClearAllPoints()
    xpText:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
    local tag = live and "" or (shown > 0 and "Objectives preview. " or "")
    local upgrade = rec and ns.Rewards and ns.Rewards.IsUpgrade(rec.id)
    xpText:SetText(tag .. (xp > 0 and ("+" .. math.floor(xp) .. " xp") or "") .. (upgrade and "  |cff4dff66Gear upgrade|r" or ""))

    -- Height: measure from the card top to the bottom of the last element.
    local h = 10 + kindText:GetStringHeight() + 4 + questText:GetStringHeight() + 4 + actionText:GetStringHeight()
    if infoLine and infoLine ~= "" then h = h + 4 + infoText:GetStringHeight() end
    if shown > 0 then h = h + 8 + shown * 20 + (shown - 1) * 2 end
    h = h + 6 + xpText:GetStringHeight() + 10
    -- Room for the button under the last line when it shows.
    if updateDefer(step) then h = h + 16 end
    card:SetHeight(h)
    card.step = step
    return h
end

-- What the route is doing, in as few words as possible.
function UI.HeaderText()
    local parts, plan = {}, ns.Planner.plan
    local function add(color, name, done, total)
        parts[#parts + 1] = "|cff" .. color .. name .. "|r" .. (total and string.format(" |cffaaaaaa%d/%d|r", done, total) or "")
    end
    if ns.IsPaused() then add("ffd040", "Paused") end
    if ns.GetMode() == "hardcore" then add("ff5050", "Hardcore") end
    if ns.Party.Following() and ns.Party.Route() then
        add("4dff66", "Following " .. ns.Party.Short(ns.Party.Following()))
        return table.concat(parts, "  ")
    end
    if ns.Party.Leading() then add("4dff66", "Leading") end
    local fixed = #parts
    if ns.Planner.turnIn then add("4dff66", "Turn-in run") end
    if ns.Cleanup and ns.Cleanup.Area() then
        local c = plan and plan.cleanup
        add("d8b0ff", "Cleanup", c and c.done, c and c.total)
    end
    if ns.Completionist and ns.Completionist.Active() then
        local c = plan and plan.completionist and plan.completionist.area and plan.cleanup
        add("d8b0ff", "Completionist", c and c.done, c and c.total)
    end
    if ns.Main and ns.Main.Active() then add("ffd100", "Main quests") end
    local farm = ns.Farm and ns.Farm.Active()
    if farm then add("d9bf59", "Farming " .. tostring(farm.name)) end
    if ns.Taming and ns.Taming.Active() then add("a6e659", "Learning pet skills") end
    if ns.Explore and ns.Explore.Zone() then
        local e = plan and plan.explore
        add("66ccff", "Exploring", e and e.total - e.left, e and e.total)
    end
    if ns.Focus and ns.Focus.Get() then add("9fe0ff", "Focus: " .. tostring(ns.Focus.Name())) end
    if #parts == fixed then add("ffd100", "Leveling") end
    return table.concat(parts, "  ")
end

function UI.Refresh()
    if not ns.profile.uiShown then f:Hide() return end
    if ns.profile.framePos and not f.positioned then
        local p = ns.profile.framePos
        f:ClearAllPoints()
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
        f.positioned = true
    end
    f:Show()
    title:SetText(UI.HeaderText())
    pauseArt()
    -- Paused: the route stays visible but dimmed.
    card:SetAlpha(ns.IsPaused() and 0.55 or 1)

    local plan = ns.Planner.plan
    local steps = plan and plan.steps or {}
    local current = steps[1]
    local height = 37
    updateXpBar()

    if current then
        -- The pet grind has its own time on its card; the header is the quest route.
        local secs = plan.seconds - (plan.petSeconds or 0)
        -- With the kills panel on, the route time lives there. XP per hour is on the XP bar's tooltip.
        summary:SetText(ns.profile.killsPanel and "" or fmtTime(secs))
        card:Show()
        height = height + layoutCard(current) + 6
    else
        summary:SetText("")
        card:Show()
        card.step = nil
        kindText:SetText("")
        icon:Hide()
        accent:SetColorTexture(0.5, 0.5, 0.5, 1)
        card:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        if plan and plan.failed then
            questText:SetText("Planning failed")
        elseif not ns.Data.indexed then
            questText:SetText("Building quest index...")
        elseif plan and plan.completionist then
            questText:SetText(plan.unlockLevel and "Nothing safe left to do right now" or "Nothing left to do")
        elseif plan and plan.cleanup then
            questText:SetText("Nothing left to do here for now")
        elseif plan and plan.unlockLevel then
            questText:SetText("No safe quests right now")
        else
            questText:SetText("No suitable quests found")
        end
        if plan and plan.failed then
            actionText:SetText("|cffff8080" .. plan.failed:sub(1, 160) .. "|r\nType /ws diag and send the result to the author.")
        elseif plan and plan.completionist then
            actionText:SetText(plan.unlockLevel and ("More opens at level " .. plan.unlockLevel .. ".")
                or "Every quest and map area this mode can route is done. /ws cleanup shows what is in the way of the rest.")
        elseif plan and plan.cleanup then
            local c = plan.cleanup
            local soonest = c.later[1] and c.later[1].level
            actionText:SetText(string.format("%s: %d of %d done.%s /ws cleanup shows the rest, /ws cleanup off goes back to leveling.",
                ns.Cleanup.Name(c.area), c.done, c.total, soonest and (" More opens at level " .. soonest .. ".") or ""))
        elseif plan and plan.unlockLevel then
            actionText:SetText("Grind to level " .. plan.unlockLevel .. ".")
        elseif ns.Data.indexed then
            actionText:SetText("Type /ws diag to see why.")
        else
            actionText:SetText("")
        end
        infoText:SetText("")
        for _, row in ipairs(objRows) do row:Hide() end
        xpText:SetText("")
        distText:SetText("")
        updateDefer(nil)
        card.kindLabel = nil
        local h = 8 + kindText:GetStringHeight() + 4 + questText:GetStringHeight() + 4 + actionText:GetStringHeight() + 12
        card:SetHeight(h)
        height = height + h + 6
    end

    local shown = math.max(0, math.min(ns.profile.stepsShown, MAX_NEXT))
    local n = 0
    nextHeader:ClearAllPoints()
    nextHeader:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 4, -6)
    if #steps > 1 and shown > 0 and not ns.profile.collapsed then
        nextHeader:Show()
        height = height + 18
        for i = 1, shown do
            local step = steps[i + 1]
            local b = lines[i]
            if step then
                b.step = step
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", nextHeader, "BOTTOMLEFT", 0, -2 - (i - 1) * 17)
                local color = step.quest == current.quest and "|cffdddddd" or "|cffaaaaaa"
                local left = step.quest and ns.State.TimeLeft(step.quest)
                b.text:SetText((left and ("|cffffd040[" .. clock(left) .. "]|r ") or "") .. color .. ns.Planner.Describe(step) .. "|r")
                setIcon(b.icon, stepIcon(step))
                b:Show()
                n = i
            end
        end
        height = height + n * 17
    else
        nextHeader:Hide()
    end
    for i = n + 1, MAX_NEXT do lines[i].step = nil; lines[i]:Hide() end
    f:SetHeight(height + 8)
end

-- Distance to the current step, refreshed a few times a second.
local tick = 0
f:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < 0.3 then return end
    tick = 0
    local step = card.step
    if step and card.kindLabel then
        local tl = timerLine(step)
        kindText:SetText(tl and (card.kindLabel .. "   " .. tl) or card.kindLabel)
    end
    if not step or step.anywhere or not step.point then distText:SetText("") return end
    local me = ns.Geo.PlayerPoint()
    local d = me and ns.Geo.Distance(me, step.point)
    -- Name the zone when the step is somewhere else.
    local zone = ""
    if me and step.point.map and step.point.map ~= me.map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(step.point.map)
        if info and info.name then zone = info.name end
    end
    -- With Shortest Path Forever, show its travel time; otherwise yards.
    local secs = ns.SPF and ns.SPF.Estimate(step.point)
    local far
    if secs then
        far = secs >= 60 and string.format("%d min", math.ceil(secs / 60)) or string.format("%d s", secs)
    elseif d and d < math.huge then
        far = string.format("%d yd", d)
    end
    if far then
        distText:SetText(zone ~= "" and (zone .. "  " .. far) or far)
    else
        distText:SetText(zone)
    end
end)

function UI.Skip(questId)
    if questId == ns.Services.SELL then
        ns.Print("Leaving the merchant for now. The card comes back the next time your bags fill up.")
        ns.Services.SellDone()
        return
    end
    if questId == ns.Death.STEP then ns.Death.Skip() return end
    if questId == ns.Services.REST then
        ns.Print("Playing on: no log-out stop for the rest of this session.")
        ns.Session.PlayOn()
        return
    end
    if questId == ns.Farm.STOP then ns.Farm.Skip() return end
    if questId and questId < ns.Taming.STEP and ns.Taming.Skip(questId) then return end
    if questId == ns.Services.FLIGHT then
        for _, st in ipairs(ns.Planner.plan and ns.Planner.plan.steps or {}) do
            if st.kind == "flightpath" then
                ns.Services.SkipFlight(st.npc)
                ns.Print("Leaving out the flight path at " .. tostring(st.point.name) .. ". /ws unskip all brings it back.")
                ns.Fire("WS_REPLAN", "skip")
                return
            end
        end
        return
    end
    if questId == ns.Hearth.BIND then
        for _, st in ipairs(ns.Planner.plan and ns.Planner.plan.steps or {}) do
            if st.kind == "bind" then
                ns.Hearth.Skip(st.npc)
                ns.Print("Not suggesting " .. tostring(st.point.name) .. " for your Hearthstone. /ws unskip all brings it back.")
                ns.Fire("WS_REPLAN", "skip")
                return
            end
        end
        return
    end
    -- A map area you cannot reach can be left out.
    local plan = ns.Planner.plan
    if questId and questId < 0 and plan then
        for _, st in ipairs(plan.steps) do
            if st.quest == questId and (st.kind == "explore" or st.kind == "legacy") and st.map then
                ns.Completionist.SkipArea(st.map, st.key)
                ns.Print("Leaving out " .. (st.areaName or "this map area") .. ". /ws unskip all brings it back.")
                ns.Fire("WS_REPLAN", "skip")
                return
            end
        end
    end
    ns.char.skipped[questId] = true
    local rec = ns.Data.Get(questId)
    ns.Print("Skipping " .. (rec and rec.name or questId) .. ". /ws unskip " .. questId .. " to undo.")
    ns.Fire("WS_REPLAN", "skip")
end

function UI.Toggle()
    ns.profile.uiShown = not ns.profile.uiShown
    UI.Refresh()
    ns.Fire("WS_FRAME_MOVED")
end

ns.On("WS_PLAN_UPDATED", function() UI.Refresh() end)
ns.On("WS_PAUSE", function() UI.Refresh() end)
ns.On("WS_PROGRESS", function() UI.Refresh() end)
ns.On("PLAYER_XP_UPDATE", function() if f:IsShown() then updateXpBar() end end)
ns.On("WS_READY", function() UI.Refresh() end)

-- On the way pickups depend on where you stand: redraw now and then while walking.
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(4, function()
        if ns.profile and ns.profile.uiShown and (ns.profile.onTheWayYards or 0) > 0 and next(ns.State.active)
            and not InCombatLockdown() and ns.Planner.plan then
            UI.Refresh()
        end
    end)
end

-- Redraw the card when the rest warning should appear or go away: after a fight,
-- and when health or mana crosses the line while out of combat.
local lastRest
local function restCheck()
    if not ns.profile.uiShown or not ns.profile.restWarning then return end
    local need = UI.RestNeed()
    if need ~= lastRest then
        lastRest = need
        UI.Refresh()
    end
end
ns.On("PLAYER_REGEN_ENABLED", function() lastRest = false; restCheck() end)
ns.On("UNIT_HEALTH", function(unit) if unit == "player" then restCheck() end end)
ns.On("UNIT_POWER_UPDATE", function(unit) if unit == "player" then restCheck() end end)

ns.loaded.UI = true

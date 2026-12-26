-- GearPanel: the gear window. One row per slot with what you wear, its rating, and
-- the best upgrade in your bags with an Equip button. Spec and auto-equip are picked
-- at the top. Open with the step list's menu, /ws gear, or settings.
-- The ratings and the equipping itself live in Gear.lua.

local _, ns = ...
if ns.disabled then return end

local GP = { rows = {} }
ns.GearPanel = GP
local G = ns.Gear

local WIDTH, ROW, TOP = 520, 25, 92
local SLOTS = { 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14 }
local EMPTY = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrists",
                [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket", [15] = "Chest",
                [16] = "MainHand", [17] = "SecondaryHand", [18] = "Ranged" }

local w = CreateFrame("Frame", "WaystrideGear", UIParent, "BackdropTemplate")
w:SetSize(WIDTH, TOP + #SLOTS * ROW + 58)
w:SetPoint("CENTER", -120, 0)
w:SetFrameStrata("DIALOG")
w:SetMovable(true)
w:EnableMouse(true)
w:RegisterForDrag("LeftButton")
w:SetScript("OnDragStart", w.StartMoving)
w:SetScript("OnDragStop", w.StopMovingOrSizing)
w:SetClampedToScreen(true)
w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
                insets = { left = 6, right = 6, top = 6, bottom = 6 } })
w:Hide()
tinsert(UISpecialFrames, "WaystrideGear") -- Escape closes it
GP.frame = w

local function label(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local heading = label(w, "GameFontNormal", "CENTER")
heading:SetPoint("TOP", 0, -14)
heading:SetText("Waystride Gear")
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local function tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A button that opens a menu of choices, or steps through them without menus.
local function chooser(x, width, title, text, choices, get, set)
    local cap = label(w)
    cap:SetPoint("TOPLEFT", x, -38)
    cap:SetText(title)
    local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetPoint("TOPLEFT", x - 2, -52)
    b:SetScript("OnClick", function(self)
        local values, names = choices()
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateTitle(title)
                for i, v in ipairs(values) do
                    local on = v == get()
                    root:CreateButton(on and ("|cff66dd66" .. names[i] .. "  (on)|r") or names[i], function() set(v); GP.Refresh() end)
                end
            end)
        else
            local at = 1
            for i, v in ipairs(values) do if v == get() then at = i end end
            set(values[at % #values + 1])
            GP.Refresh()
        end
    end)
    tip(b, title, text)
    return b
end

local specBtn = chooser(20, 170, "Rated for", "The spec whose stats count. From talents uses the tree with the most points, or your class's usual leveling spec before you have any.",
    G.SpecChoices, function() return ns.char.gearSpec or "auto" end, G.SetSpec)
local equipBtn = chooser(200, 150, "Auto-equip", "Put on better gear when you are out of combat. Quest rewards: only what quests gave you. Best in my bags: any soulbound upgrade you carry.",
    function()
        local names = {}
        for i, m in ipairs(G.EQUIP) do names[i] = G.EQUIP_NAMES[m] end
        return G.EQUIP, names
    end, function() return ns.profile.autoEquip end, G.SetEquip)

local totalCap = label(w, nil, "RIGHT")
totalCap:SetPoint("TOPRIGHT", -24, -38)
totalCap:SetText("Total rating")
local total = label(w, "GameFontNormalLarge", "RIGHT")
total:SetPoint("TOPRIGHT", -24, -53)

local line = w:CreateTexture(nil, "ARTWORK")
line:SetPoint("TOPLEFT", 16, -(TOP - 10))
line:SetSize(WIDTH - 32, 1)
line:SetColorTexture(1, 0.82, 0, 0.35)

-- Rows ----------------------------------------------------------------------------------

local function icon(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(20, 20)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- What makes up a rating, under the item's own tooltip.
local function parts(link, off)
    local list = G.Breakdown(link, off)
    if not list or #list == 0 then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("What counts for " .. G.Spec().name, 1, 0.82, 0)
    for i = 1, math.min(#list, 6) do
        GameTooltip:AddDoubleLine(list[i].name .. "  " .. string.format("%.4g x %.4g", list[i].amount, list[i].weight),
            string.format("%.1f", list[i].value), 1, 1, 1, 1, 1, 1)
    end
end

for i, slot in ipairs(SLOTS) do
    local r = CreateFrame("Frame", nil, w)
    r:SetPoint("TOPLEFT", 16, -(TOP + (i - 1) * ROW))
    r:SetSize(WIDTH - 32, ROW)
    r.slot = slot
    if i % 2 == 0 then
        local band = r:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(1, 1, 1, 0.04)
    end
    r.icon = icon(r)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetScript("OnEnter", function(self)
        if not r.link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetInventoryItem("player", slot)
        parts(r.link, slot == 17)
        GameTooltip:Show()
    end)
    r.icon:SetScript("OnClick", function() ns.FinderPanel.Show(slot) end)
    r.name = label(r)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetWidth(170)
    r.rating = label(r, nil, "RIGHT")
    r.rating:SetPoint("LEFT", 204, 0)
    r.rating:SetWidth(44)
    r.upIcon = icon(r)
    r.upIcon:SetPoint("LEFT", 262, 0)
    r.upIcon:SetScript("OnEnter", function(self)
        local u = r.up
        if not u then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(u.item.bag, u.item.slot)
        parts(u.item.link, slot == 17)
        GameTooltip:Show()
    end)
    r.gain = label(r)
    r.gain:SetPoint("LEFT", r.upIcon, "RIGHT", 6, 0)
    r.gain:SetWidth(120)
    r.equip = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.equip:SetSize(64, 20)
    r.equip:SetPoint("RIGHT", -2, 0)
    r.equip:SetText("Equip")
    r.equip:SetScript("OnClick", function()
        if not r.up then return end
        local ok, why = G.EquipUpgrade(r.up)
        if not ok then ns.Print(why) end
    end)
    r.equip:SetScript("OnEnter", function(self)
        local u = r.up
        if not u then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Equip " .. u.item.link)
        if not u.item.bound then GameTooltip:AddLine("Not bound yet: putting it on binds it to you. The game asks first.", 1, 0.5, 0.25, true) end
        if u.left then GameTooltip:AddLine("Auto-equip leaves this one alone because you took it off.", 1, 1, 1, true) end
        if u.item.loc == "INVTYPE_2HWEAPON" and GetInventoryItemLink("player", 17) then
            GameTooltip:AddLine("Two-handed: your off hand goes to your bags.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    r.equip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    GP.rows[slot] = r
end

local status = label(w)
status:SetPoint("BOTTOMLEFT", 20, 26)
status:SetWidth(210)
GP.status = status

local all = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
all:SetSize(130, 24)
all:SetPoint("BOTTOMRIGHT", -18, 18)
all:SetText("Equip upgrades")
all:SetScript("OnClick", function()
    local ok, why = G.EquipAll()
    if not ok then ns.Print(why) end
end)
tip(all, "Equip upgrades", "Put on every soulbound upgrade in your bags, one after the other. Items that would bind to you, and items you took off yourself, are left for their own Equip button.")

local find = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
find:SetSize(110, 22)
find:SetPoint("TOPLEFT", 362, -52)
find:SetText("Find upgrades")
find:SetScript("OnClick", function() ns.FinderPanel.Toggle() end)
tip(find, "Find upgrades", "Upgrades you could go and get now from quests, dungeons, vendors and mobs. Click a slot's icon here to see only that slot.")

local reset = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
reset:SetSize(120, 24)
reset:SetPoint("RIGHT", all, "LEFT", -6, 0)
reset:SetText("Forget taken off")
reset:SetScript("OnClick", function() G.ResetLeft(); GP.Refresh() end)
tip(reset, "Forget taken off", "Auto-equip leaves off what you swapped for something weaker. This lets it use those items again.")

-- Filling it in ---------------------------------------------------------------------------

local function itemName(link)
    local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality = f(link)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return (c and c.hex or "|cffffffff") .. tostring(name or "Loading...") .. "|r"
end

local function itemIcon(link)
    local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    return f and f(link) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function GP.Refresh()
    if not w:IsShown() then return end
    local spec, from = G.Spec()
    if not spec then status:SetText("No gear ratings for this class.") return end
    specBtn:SetText(spec.name .. (from == "talents" and " (talents)" or from == "default" and " (default)" or ""))
    equipBtn:SetText(G.EQUIP_NAMES[ns.profile.autoEquip] or "Off")

    local ups, waiting = G.Upgrades()
    local fighting = InCombatLockdown()
    local worn, sum = G.Worn()
    total:SetText(string.format("%.0f", sum))
    local shown, free = 0, 0
    for slot, r in pairs(GP.rows) do
        local e, u = worn[slot], ups[slot]
        r.link, r.up = e and e.link, u
        if e then
            r.icon.tex:SetTexture(itemIcon(e.link))
            r.name:SetText(itemName(e.link))
            r.rating:SetText(e.rating and string.format("%.1f", e.rating) or "|cff888888-|r")
        else
            r.icon.tex:SetTexture("Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. EMPTY[slot])
            r.name:SetText("|cff777777" .. G.SLOT_NAMES[slot] .. "|r")
            r.rating:SetText("")
        end
        r.upIcon:SetShown(u ~= nil)
        r.equip:SetShown(u ~= nil)
        if u then
            shown = shown + 1
            if u.item.bound and not u.left then free = free + 1 end
            r.upIcon.tex:SetTexture(itemIcon(u.item.link))
            r.gain:SetText("|cff4dff66" .. u.text .. "|r" .. (not u.item.bound and " |cffff8040binds|r" or u.left and " |cffaaaaaataken off|r" or ""))
            r.equip:SetEnabled(not fighting)
        else
            r.gain:SetText("")
        end
    end
    status:SetText(fighting and "|cffff6060In combat: gear can't be changed.|r"
        or shown == 0 and (waiting and "Loading items..." or "Nothing better in your bags.")
        or string.format("%d upgrade%s in your bags.", shown, shown == 1 and "" or "s"))
    all:SetEnabled(free > 0 and not fighting)
    reset:SetShown(G.HasLeft())
end

function GP.Toggle() if w:IsShown() then w:Hide() else GP.Show() end end
function GP.Show() w:Show(); GP.Refresh() end

-- Several events come together (bags, gear): fill in once, a moment later.
local queued = false
local function soon()
    if queued then return end
    queued = true
    C_Timer.After(0.15, function()
        queued = false
        GP.Refresh()
        if ns.UI and ns.UI.GearBadge then ns.UI.GearBadge() end
    end)
end
GP.Soon = soon
for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
                         "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "WS_GEAR", "WS_PROFILE_CHANGED" }) do
    pcall(ns.On, event, soon)
end
-- Names, icons and stats that arrive late; only of interest while you look.
pcall(ns.On, "GET_ITEM_INFO_RECEIVED", function() if w:IsShown() then G.Forget(); soon() end end)

ns.loaded.GearPanel = true

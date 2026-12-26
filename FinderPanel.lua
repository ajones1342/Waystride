-- FinderPanel: the window of the gear finder. Upgrades within reach, the biggest first,
-- with where each comes from and a Go button that puts it at the front of the route.
-- Open it from the gear window, the step list's menu or /ws gear find.

local _, ns = ...
if ns.disabled then return end

local Fp = { rows = {}, page = 0, off = {} }
ns.FinderPanel = Fp
local Gf, G = ns.GearFinder, ns.Gear

local WIDTH, ROW, ROWS, TOP = 560, 34, 10, 72

local w = CreateFrame("Frame", "WaystrideFinder", UIParent, "BackdropTemplate")
w:SetSize(WIDTH, TOP + ROWS * ROW + 50)
w:SetPoint("CENTER", 80, 0)
w:SetFrameStrata("DIALOG")
w:SetMovable(true)
w:EnableMouse(true)
w:EnableMouseWheel(true)
w:RegisterForDrag("LeftButton")
w:SetScript("OnDragStart", w.StartMoving)
w:SetScript("OnDragStop", w.StopMovingOrSizing)
w:SetClampedToScreen(true)
w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
                insets = { left = 6, right = 6, top = 6, bottom = 6 } })
w:Hide()
tinsert(UISpecialFrames, "WaystrideFinder") -- Escape closes it

local function label(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
local function button(parent, width, text, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", click)
    return b
end

local heading = label(w, "GameFontNormal", "CENTER")
heading:SetPoint("TOP", 0, -14)
heading:SetText("Waystride Gear Finder")
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

-- Slots on offer: those with a find, in the gear window's order.
local ORDER = { 16, 17, 18, 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14 }
local function slotsFound()
    local seen, out = {}, {}
    for _, e in ipairs(Gf.list) do seen[e.slot] = true end
    for _, s in ipairs(ORDER) do if seen[s] or s == Fp.slot then out[#out + 1] = s end end
    return out
end
local function setSlot(slot) Fp.slot, Fp.page = slot, 0; Fp.Refresh() end

local slotBtn = button(w, 120, "All slots", function(self)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateButton("All slots", function() setSlot(nil) end)
            for _, s in ipairs(slotsFound()) do root:CreateButton(G.SLOT_NAMES[s], function() setSlot(s) end) end
        end)
    else
        local list, at = slotsFound(), 0
        for i, s in ipairs(list) do if s == Fp.slot then at = i end end
        setSlot(list[at + 1])
    end
end)
slotBtn:SetPoint("TOPLEFT", 18, -38)

local kindBtn = {}
for i, k in ipairs(Gf.KINDS) do
    kindBtn[k] = button(w, 82, Gf.KIND_NAMES[k], function() Fp.off[k] = not Fp.off[k] or nil; Fp.page = 0; Fp.Refresh() end)
    kindBtn[k]:SetPoint("TOPLEFT", 160 + (i - 1) * 86, -38)
end

-- The finds the buttons at the top let through; an item's easiest source of those.
function Fp.Shown()
    local out = {}
    for _, e in ipairs(Gf.list) do
        if not Fp.slot or e.slot == Fp.slot then
            for _, s in ipairs(e.sources) do
                if not Fp.off[s.kind] then out[#out + 1] = { e = e, s = s } break end
            end
        end
    end
    return out
end

local function coins(c)
    local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
    return g > 0 and string.format("%dg %ds", g, s) or s > 0 and string.format("%ds", s) or string.format("%dc", c)
end

for i = 1, ROWS do
    local r = CreateFrame("Frame", nil, w)
    r:SetPoint("TOPLEFT", 16, -(TOP + (i - 1) * ROW))
    r:SetSize(WIDTH - 32, ROW)
    if i % 2 == 0 then
        local band = r:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(1, 1, 1, 0.04)
    end
    r.icon = CreateFrame("Button", nil, r)
    r.icon:SetSize(26, 26)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon.tex = r.icon:CreateTexture(nil, "ARTWORK")
    r.icon.tex:SetAllPoints()
    r.icon:SetScript("OnEnter", function(self)
        if not r.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(r.item.e.link)
        if #r.item.e.sources > 1 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Where to get it", 1, 0.82, 0)
            for k = 1, math.min(#r.item.e.sources, 5) do GameTooltip:AddLine(Gf.Describe(r.item.e.sources[k]), 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    r.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.icon:SetScript("OnClick", function() if r.item and IsShiftKeyDown() and ChatEdit_InsertLink then ChatEdit_InsertLink((select(2, GetItemInfo(r.item.e.link)))) end end)
    r.name = label(r, "GameFontHighlight")
    r.name:SetPoint("TOPLEFT", 38, -3)
    r.name:SetWidth(270)
    r.where = label(r)
    r.where:SetPoint("TOPLEFT", 38, -18)
    r.where:SetWidth(400)
    r.where:SetTextColor(0.7, 0.7, 0.7)
    r.slot = label(r, nil, "RIGHT")
    r.slot:SetPoint("TOPRIGHT", -130, -4)
    r.slot:SetWidth(80)
    r.gain = label(r, "GameFontNormal", "RIGHT")
    r.gain:SetPoint("TOPRIGHT", -74, -3)
    r.gain:SetWidth(54)
    r.go = button(r, 60, "Go", function()
        if not r.item then return end
        local g = Gf.Goal()
        if g and g.id == r.item.e.id then Gf.Clear() else Gf.Go(r.item.e, r.item.s) end
    end)
    r.go:SetPoint("RIGHT", -4, 0)
    r.go:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Go for this item")
        GameTooltip:AddLine("Puts it at the front of your route: the quest and what leads to it, the vendor, the mob, or the dungeon's quests and entrance. Click Stop to go back to your route.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r.go:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Fp.rows[i] = r
end

local status = label(w)
status:SetPoint("BOTTOMLEFT", 20, 24)
status:SetWidth(330)
local nextBtn = button(w, 60, "Next", function() Fp.Turn(1) end)
nextBtn:SetPoint("BOTTOMRIGHT", -18, 18)
local prevBtn = button(w, 60, "Back", function() Fp.Turn(-1) end)
prevBtn:SetPoint("RIGHT", nextBtn, "LEFT", -4, 0)
w:SetScript("OnMouseWheel", function(_, d) Fp.Turn(-d) end)

function Fp.Turn(by)
    local pages = math.max(1, math.ceil(#Fp.Shown() / ROWS))
    Fp.page = math.max(0, math.min(pages - 1, Fp.page + by))
    Fp.Refresh()
end

function Fp.Status(shown)
    if not G.Spec() then return "No gear ratings for this class." end
    if Gf.searching and not Gf.ready then return "Looking for upgrades..." end
    if #Gf.list == 0 then return Gf.loading > 0 and "Loading items..." or Gf.ready and "No upgrades within reach right now." or "Looking for upgrades..." end
    if shown == 0 then return "Nothing with these filters." end
    local pages = math.ceil(shown / ROWS)
    return string.format("%d upgrade%s for %s%s%s", shown, shown == 1 and "" or "s", G.Spec().name,
        pages > 1 and string.format(", page %d of %d", Fp.page + 1, pages) or "", Gf.loading > 0 and " (loading more)" or "")
end

function Fp.Refresh()
    if not w:IsShown() then return end
    local list = Fp.Shown()
    Fp.page = math.min(Fp.page, math.max(0, math.ceil(#list / ROWS) - 1))
    slotBtn:SetText(Fp.slot and G.SLOT_NAMES[Fp.slot] or "All slots")
    for _, k in ipairs(Gf.KINDS) do kindBtn[k]:SetText(Fp.off[k] and ("|cff777777" .. Gf.KIND_NAMES[k] .. "|r") or Gf.KIND_NAMES[k]) end
    local goal = Gf.Goal()
    for i, r in ipairs(Fp.rows) do
        local x = list[Fp.page * ROWS + i]
        r.item = x
        r:SetShown(x ~= nil)
        if x then
            local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[x.e.quality]
            r.icon.tex:SetTexture(x.e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            r.name:SetText((c and c.hex or "|cffffffff") .. tostring((GetItemInfo or C_Item.GetItemInfo)(x.e.link)) .. "|r")
            local cost = x.s.kind == "vendor" and Gf.Cost({ source = x.s, price = x.e.price })
            r.where:SetText(Gf.Describe(x.s) .. (cost and ", about " .. coins(cost) or ""))
            r.slot:SetText(G.SLOT_NAMES[x.e.slot] or "")
            r.gain:SetText("|cff4dff66" .. x.e.text .. "|r")
            r.go:SetText(goal and goal.id == x.e.id and "Stop" or "Go")
        end
    end
    status:SetText(Fp.Status(#list))
    prevBtn:SetEnabled(Fp.page > 0)
    nextBtn:SetEnabled((Fp.page + 1) * ROWS < #list)
end

function Fp.IsShown() return w:IsShown() and true or false end
function Fp.Show(slot)
    Fp.slot, Fp.page = slot, 0
    w:Show()
    Fp.Refresh()
    Gf.Soon(0.1)
end
function Fp.Toggle() if w:IsShown() then w:Hide() else Fp.Show() end end

ns.On("WS_GEAR_FOUND", Fp.Refresh)

ns.loaded.FinderPanel = true

-- FarmPanel: the farming window. Pick what to farm, see the best zones for it, click Go.
-- Open it from the mode button's menu, the step list's menu or /ws farm.

local _, ns = ...
if ns.disabled then return end

local Fp = { rows = {} }
ns.FarmPanel = Fp
local Fa = ns.Farm

local WIDTH, ROW, ROWS, TOP = 560, 34, 8, 104

local w = CreateFrame("Frame", "WaystrideFarm", UIParent, "BackdropTemplate")
w:SetSize(WIDTH, TOP + ROWS * ROW + 50)
w:SetPoint("CENTER", 40, 0)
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
tinsert(UISpecialFrames, "WaystrideFarm") -- Escape closes it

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
heading:SetText("Waystride Farming")
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

function Fp.Search(text)
    local t, why = Fa.Parse(text)
    if not t then
        Fa.target, Fa.results, Fa.why, Fa.searching, Fa.turn = nil, {}, why, false, (Fa.turn or 0) + 1
        Fp.Refresh()
        return false
    end
    Fa.Find(t)
    Fp.Refresh()
    return true
end

local x = 18
for _, b in ipairs({ { "Herbs", 74 }, { "Ore", 60 }, { "Both", 60 }, { "Chests", 74 }, { "Skins", 64 } }) do
    local word = b[1]
    button(w, b[2], word, function() Fp.Search(word) end):SetPoint("TOPLEFT", x, -38)
    x = x + b[2] + 4
end
-- A row of icons, one for each cloth or leather.
local function icons(list, left, top, art, what)
    for i, c in ipairs(list) do
        local b = CreateFrame("Button", nil, w)
        b:SetSize(24, 24)
        b:SetPoint("TOPLEFT", left + (i - 1) * 28, top)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetTexture("Interface\\Icons\\" .. art[i])
        b:SetScript("OnClick", function() Fp.Search(c.name) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(c.name)
            GameTooltip:AddLine(string.format("%s of about level %d-%d.", what, c.lo, c.hi), 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
end
icons(Fa.CLOTH, 392, -37, { "INV_Fabric_Linen_01", "INV_Fabric_Wool_01", "INV_Fabric_Silk_01", "INV_Fabric_Mageweave_01", "INV_Fabric_PurpleFire_01" }, "Humanoids")
icons(Fa.LEATHER, 392, -67, { "INV_Misc_LeatherScrap_03", "INV_Misc_LeatherScrap_05", "INV_Misc_LeatherScrap_07", "INV_Misc_LeatherScrap_08", "INV_Misc_LeatherScrap_02" }, "Beasts to skin")

local box = CreateFrame("EditBox", "WaystrideFarmBox", w, "InputBoxTemplate")
box:SetSize(260, 20)
box:SetPoint("TOPLEFT", 26, -70)
box:SetAutoFocus(false)
box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
box:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Fp.Search(self:GetText()) end)
box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("What to farm")
    GameTooltip:AddLine("A herb or ore (\"mageroyal\", \"tin\"), a cloth or leather, or the full name of an item that mobs drop. Add a number to stop once you have that many: \"wool 40\".", 1, 1, 1, true)
    GameTooltip:Show()
end)
box:SetScript("OnLeave", function() GameTooltip:Hide() end)
button(w, 80, "Search", function() box:ClearFocus(); Fp.Search(box:GetText()) end):SetPoint("TOPLEFT", 296, -69)

local function mins(s) return math.max(1, math.floor(s / 60 + 0.5)) end

for i = 1, ROWS do
    local r = CreateFrame("Frame", nil, w)
    r:SetPoint("TOPLEFT", 16, -(TOP + (i - 1) * ROW))
    r:SetSize(WIDTH - 32, ROW)
    if i % 2 == 0 then
        local band = r:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(1, 1, 1, 0.04)
    end
    r.name = label(r, "GameFontHighlight")
    r.name:SetPoint("TOPLEFT", 6, -3)
    r.name:SetWidth(200)
    r.what = label(r)
    r.what:SetPoint("TOPLEFT", 6, -18)
    r.what:SetWidth(450)
    r.what:SetTextColor(0.7, 0.7, 0.7)
    r.info = label(r, nil, "RIGHT")
    r.info:SetPoint("TOPRIGHT", -74, -4)
    r.info:SetWidth(250)
    r.go = button(r, 60, "Go", function()
        if not r.loop then return end
        local a = Fa.Active()
        if a and a.area == r.loop.area and a.name == Fa.target.name then Fa.Stop() else Fa.Start(Fa.target, r.loop) end
    end)
    r.go:SetPoint("RIGHT", -4, 0)
    Fp.rows[i] = r
end

local status = label(w)
status:SetPoint("BOTTOMLEFT", 20, 24)
status:SetWidth(410)
local stop = button(w, 100, "Stop farming", function() Fa.Stop() end)
stop:SetPoint("BOTTOMRIGHT", -18, 18)

function Fp.Status()
    if Fa.searching then return "Looking for the best zones..." end
    if Fa.why then return Fa.why end
    if #Fa.results > 0 then return Fa.target.name .. ": the best zones for your level. Not every spot is up at once." end
    return "Pick what to farm, or type an item's name."
end

function Fp.Refresh()
    if not w:IsShown() then return end
    local a = Fa.Active()
    for i, r in ipairs(Fp.rows) do
        local l = Fa.results[i]
        r.loop = l
        r:SetShown(l ~= nil)
        if l then
            r.name:SetText(l.name)
            r.what:SetText(l.names)
            r.info:SetText(string.format("%d spots, %d min a lap, %s", l.spots, mins(l.seconds), l.away < 60 and "here" or mins(l.away) .. " min away"))
            r.go:SetText(a and a.area == l.area and a.name == Fa.target.name and "Stop" or "Go")
        end
    end
    stop:SetShown(a ~= nil)
    status:SetText(Fp.Status())
end

function Fp.Show() w:Show(); Fp.Refresh() end
function Fp.Toggle() if w:IsShown() then w:Hide() else Fp.Show() end end

ns.On("WS_FARM_FOUND", Fp.Refresh)

ns.loaded.FarmPanel = true

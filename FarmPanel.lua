-- FarmPanel: the farming window. Pick what to farm, see the best zones for it, click Go.
-- Open it from the mode button's menu, the step list's menu or /ws farm.

local _, ns = ...
if ns.disabled then return end

local Fp = { rows = {} }
ns.FarmPanel = Fp
local Fa = ns.Farm

local WIDTH, ROW, ROWS, TOP = 620, 34, 8, 136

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
for _, b in ipairs({ { "Herbs", 74 }, { "Ore", 60 }, { "Both", 60 }, { "Chests", 74 }, { "Skins", 64 }, { "Fish", 60 } }) do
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
icons(Fa.CLOTH, 452, -37, { "INV_Fabric_Linen_01", "INV_Fabric_Wool_01", "INV_Fabric_Silk_01", "INV_Fabric_Mageweave_01", "INV_Fabric_PurpleFire_01" }, "Humanoids")
icons(Fa.LEATHER, 452, -67, { "INV_Misc_LeatherScrap_03", "INV_Misc_LeatherScrap_05", "INV_Misc_LeatherScrap_07", "INV_Misc_LeatherScrap_08", "INV_Misc_LeatherScrap_02" }, "Beasts to skin")

local box = CreateFrame("EditBox", "WaystrideFarmBox", w, "InputBoxTemplate")
box:SetSize(260, 20)
box:SetPoint("TOPLEFT", 26, -70)
box:SetAutoFocus(false)
box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
box:SetScript("OnEnterPressed", function(self) self:ClearFocus(); Fp.Search(self:GetText()) end)
box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("What to farm")
    GameTooltip:AddLine("A herb or ore (\"mageroyal\", \"tin\"), a cloth or leather, a fish, or the full name of an item that mobs drop. Add a number to stop once you have that many: \"wool 40\".", 1, 1, 1, true)
    GameTooltip:Show()
end)
box:SetScript("OnLeave", function() GameTooltip:Hide() end)
button(w, 80, "Search", function() box:ClearFocus(); Fp.Search(box:GetText()) end):SetPoint("TOPLEFT", 296, -69)

-- One list per profession: tick what to gather. The menu stays open while you tick, and
-- the zones below follow.
local LISTS = {
    { kind = "herb", label = "Herbs", word = "herbs", skill = "Herbalism", rank = function() return (ns.Gather.Skills()) end },
    { kind = "ore", label = "Ore", word = "ore", skill = "Mining", rank = function() return (select(2, ns.Gather.Skills())) end },
    { kind = "skin", label = "Skins", word = "skins", skill = "Skinning", rank = function() return ns.Gather.Skinning() end },
    { kind = "fish", label = "Fish", word = "fish", skill = "Fishing", rank = function() return ns.Fishing.Skill() end },
}
local function again(l)
    local t = Fa.target
    Fp.Search(t and t.kind == "both" and l.kind ~= "skin" and "both" or l.word)
end
function Fp.PickMenu(owner, l)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local stay = MenuResponse and MenuResponse.Refresh
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local rank = l.rank()
        root:CreateTitle(l.label .. " to gather" .. (rank and string.format(" (%s %d)", l.skill, rank) or string.format(" (%s not learned)", l.skill)))
        root:CreateButton("All", function() Fa.PickAll(l.kind, true); again(l) return stay end)
        root:CreateButton("None", function() Fa.PickAll(l.kind, false); again(l) return stay end)
        root:CreateDivider()
        if root.SetScrollMode then root:SetScrollMode(460) end
        for _, e in ipairs(Fa.LISTS[l.kind]) do
            local text = e.name
            if e.lo then text = string.format("%s |cff999999(beasts %d-%d)|r", text, e.lo, e.hi)
            elseif e.note then text = string.format("%s |cff999999(%s)|r", text, e.note) end
            if e.need and (rank or 0) < e.need then text = string.format("|cff999999%s (needs %d)|r", e.name, e.need) end
            root:CreateCheckbox(text, function() return Fa.Picked(e.name) end, function() Fa.Pick(e.name, not Fa.Picked(e.name)); again(l) end)
        end
    end)
end
for i, l in ipairs(LISTS) do
    l.button = button(w, 142, l.label, function(self) Fp.PickMenu(self, l) end)
    l.button:SetPoint("TOPLEFT", 18 + (i - 1) * 146, -102)
    l.button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Which " .. l.word .. " to gather")
        GameTooltip:AddLine("Tick what you want. The " .. l.label .. " button" .. (l.kind ~= "skin" and " and Both look" or " looks") .. " for those only. Typing a name or picking a leather icon ignores the list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    l.button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
Fp.LISTS = LISTS
function Fp.PickText(l)
    local n, of = Fa.PickCount(l.kind)
    return l.label .. ": " .. (n == of and "all" or n == 0 and "none" or string.format("%d of %d", n, of)) .. "..."
end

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
        if Fa.Farming(Fa.target, r.loop.area) then Fa.Stop() else Fa.Start(Fa.target, r.loop) end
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
    if #Fa.results > 0 and Fa.target.kind == "fish" then return Fa.target.name .. ": the best zones for your skill and level." end
    if #Fa.results > 0 then return Fa.target.name .. ": the best zones for your level. Not every spot is up at once." end
    return "Pick what to farm, or type an item's name."
end

function Fp.Refresh()
    if not w:IsShown() then return end
    local a = Fa.Active()
    for _, l in ipairs(LISTS) do l.button:SetText(Fp.PickText(l)) end
    for i, r in ipairs(Fp.rows) do
        local l = Fa.results[i]
        r.loop = l
        r:SetShown(l ~= nil)
        if l then
            r.name:SetText(l.name)
            r.what:SetText(l.names .. (l.stay and (l.stops[1].mobs or 0) >= 15 and " |cffff8080(mobs close by)|r" or ""))
            local away = l.away < 60 and "here" or mins(l.away) .. " min away"
            r.info:SetText(l.stay and string.format("%s, no fish get away at %d, %s", l.water, l.safe, away)
                or string.format("%d spots, %d min a lap, %s", l.spots, mins(l.seconds), away))
            r.go:SetText(Fa.Farming(Fa.target, l.area) and "Stop" or "Go")
        end
    end
    stop:SetShown(a ~= nil)
    status:SetText(Fp.Status())
end

function Fp.Show() w:Show(); Fp.Refresh() end
function Fp.Toggle() if w:IsShown() then w:Hide() else Fp.Show() end end

ns.On("WS_FARM_FOUND", Fp.Refresh)

ns.loaded.FarmPanel = true

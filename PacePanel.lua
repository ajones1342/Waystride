-- PacePanel: the pace window. XP per hour now, time to the next level and to the cap,
-- the last levels one by one, and how the route modes compare, both in what you earned
-- and in what a new route from here would give. Open with the step list's menu or /ws pace.

local _, ns = ...
if ns.disabled then return end

local PP = {}
ns.PacePanel = PP
local Pc = ns.Pace

local WIDTH, ROW, LEVELS = 500, 19, 10

local w = CreateFrame("Frame", "WaystridePace", UIParent, "BackdropTemplate")
w:SetFrameStrata("DIALOG")
w:SetPoint("CENTER", 60, 20)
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
tinsert(UISpecialFrames, "WaystridePace") -- Escape closes it

local function text(x, y, width, font, justify)
    local fs = w:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(width)
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
local function head(x, y, width, label, justify)
    local fs = text(x, y, width, nil, justify)
    fs:SetText(label)
    fs:SetTextColor(0.65, 0.75, 0.9)
    return fs
end

local heading = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
heading:SetPoint("TOP", 0, -14)
heading:SetText("Waystride Pace")
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

-- Four numbers along the top.
local tiles = {}
for i = 1, 4 do
    local x = 20 + (i - 1) * 117
    tiles[i] = { cap = head(x, -40, 112, ""), value = text(x, -54, 112, "GameFontNormalLarge"), note = text(x, -74, 112) }
    tiles[i].note:SetTextColor(0.65, 0.65, 0.65)
end

-- Levels: time as a bar, so a slow level stands out.
local COL = { 20, 100, 170, 235, 300 }
local y = -100
head(COL[1], y, 76, "Level"); head(COL[2], y, 64, "Time", "RIGHT"); head(COL[3], y, 60, "XP/h", "RIGHT"); head(COL[4], y, 58, "Quests", "RIGHT")
local levelRows = {}
for i = 1, LEVELS do
    local top = y - 4 - i * ROW
    local r = { level = text(COL[1], top, 76), time = text(COL[2], top, 64, nil, "RIGHT"), rate = text(COL[3], top, 60, nil, "RIGHT"), quest = text(COL[4], top, 58, nil, "RIGHT") }
    r.bar = w:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("TOPLEFT", COL[5] + 12, top - 1)
    r.bar:SetHeight(10)
    r.bar:SetColorTexture(0.35, 0.65, 0.95, 0.75)
    levelRows[i] = r
end
local BAR = WIDTH - COL[5] - 12 - 24

y = y - 4 - (LEVELS + 1) * ROW - 12
head(20, y, 180, "What you earned by mode"); head(200, y, 74, "Time", "RIGHT"); head(280, y, 60, "XP/h", "RIGHT"); head(350, y, 126, "Against your average", "RIGHT")
local modeRows = {}
for i = 1, #Pc.MODES do
    local top = y - 4 - i * ROW
    modeRows[i] = { name = text(20, top, 180), time = text(200, top, 74, nil, "RIGHT"), rate = text(280, top, 60, nil, "RIGHT"), versus = text(350, top, 126, nil, "RIGHT") }
end

y = y - 4 - (#Pc.MODES + 1) * ROW - 10
local result = text(20, y, WIDTH - 190)
result:SetHeight(44)
if result.SetWordWrap then result:SetWordWrap(true) end
if result.SetJustifyV then result:SetJustifyV("TOP") end
local compare = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
compare:SetSize(140, 24)
compare:SetPoint("TOPRIGHT", -20, y)
compare:SetText("Compare routes")
compare:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Compare routes")
    GameTooltip:AddLine("Plans a leveling route and a main quests route from where you stand and shows what each would give. Class quest chains are left out, since both modes take them. Takes a few seconds; your route and mode stay as they are.", 1, 1, 1, true)
    GameTooltip:Show()
end)
compare:SetScript("OnLeave", function() GameTooltip:Hide() end)
w:SetSize(WIDTH, -y + 62)

-- Filling it in ---------------------------------------------------------------------------

local function tile(i, cap, value, note)
    tiles[i].cap:SetText(cap)
    tiles[i].value:SetText(value)
    tiles[i].note:SetText(note or "")
end

function PP.Refresh()
    if not w:IsShown() then return end
    local s, recent = Pc.Session(), Pc.Recent()
    tile(1, "This session", Pc.FormatRate(Pc.PerHour(s)), "xp/h over " .. Pc.FormatTime(s.secs))
    tile(2, "Lately", Pc.FormatRate(Pc.PerHour(recent)), "xp/h, last " .. Pc.FormatTime(recent.secs))
    local cap, level = ns.State.maxLevel or 60, ns.State.level or 1
    local nextUp, total, basis = Pc.Estimate()
    if nextUp then
        local from = basis == "measured" and "at your pace" or "if the route holds"
        tile(3, "To level " .. (level + 1), Pc.FormatTime(nextUp), from)
        tile(4, "To level " .. cap, "~" .. Pc.FormatTime(total), "played, " .. from)
    else
        tile(3, "Next level", "-", level >= cap and "at the cap" or "no route yet")
        tile(4, "To level " .. cap, "-", level >= cap and "at the cap" or "no route yet")
    end

    local levels, longest = Pc.Levels(), 1
    for i = 1, math.min(#levels, LEVELS) do longest = math.max(longest, levels[i].secs) end
    for i, r in ipairs(levelRows) do
        local l = levels[i]
        r.level:SetText(l and (l.level .. (l.level == level and " (now)" or l.part and " (part)" or "")) or (i == 1 and "Nothing yet" or ""))
        r.time:SetText(l and Pc.FormatTime(l.secs) or "")
        r.rate:SetText(l and Pc.FormatRate(l.perHour) or "")
        r.quest:SetText(l and l.quest and string.format("%d%%", l.quest * 100 + 0.5) or "")
        r.bar:SetWidth(math.max(1, BAR * (l and l.secs or 0) / longest))
        r.bar:SetShown(l ~= nil)
    end

    local modes, now = Pc.ByMode(), Pc.Mode()
    for i, r in ipairs(modeRows) do
        local m = modes[i]
        r.name:SetText(m and (m.mode == now and ("|cff66dd66" .. m.name .. "|r") or m.name) or (i == 1 and "Nothing yet" or ""))
        r.time:SetText(m and Pc.FormatTime(m.secs) or "")
        r.rate:SetText(m and Pc.FormatRate(m.perHour) or "")
        local v = m and m.versus and math.floor(m.versus * 100 + 0.5)
        r.versus:SetText(not m and "" or not v and "|cff888888needs 30 min in two|r" or v == 0 and "same"
            or string.format("%s%d%% %s|r", v > 0 and "|cff4dff66" or "|cffff9060", math.abs(v), v > 0 and "faster" or "slower"))
    end
    compare:SetEnabled(not PP.comparing)
end

local function describe(e)
    if not e or e.quests == 0 then return "no quests right now" end
    return string.format("%s quest xp/h, %d quests in %s%s", Pc.FormatRate(e.perHour), e.quests, Pc.FormatTime(e.seconds), e.grind and ", then grinding" or "")
end
PP.Describe = describe

compare:SetScript("OnClick", function()
    local ok = ns.Planner.Compare(function(out)
        PP.comparing = nil
        result:SetText(out and ("|cffffd100Leveling:|r " .. describe(out.leveling) .. "\n|cffffd100Main quests:|r " .. describe(out.main))
            or "The comparison failed. Try again in a moment.")
        PP.Refresh()
    end)
    PP.comparing = ok or nil
    result:SetText(ok and "Planning both routes..." or "The route is being planned right now. Try again in a moment.")
    PP.Refresh()
end)

function PP.Show()
    if not PP.comparing then result:SetText("What would a new route from here give in each mode?") end
    w:Show()
    PP.Refresh()
end
function PP.Toggle() if w:IsShown() then w:Hide() else PP.Show() end end

if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, function() PP.Refresh() end) end
ns.On("PLAYER_XP_UPDATE", function() PP.Refresh() end)

ns.loaded.PacePanel = true

-- LogCleanup: a window with the quests in your log that only take up space: failed ones,
-- grey ones, and ones you cannot do now (too high, elite, dungeon, no known place).
-- Finished quests, class quests and quests you chose to wait on are never listed. Nothing
-- is dropped without your click on Drop and your answer to the question after it.
-- Open with the step list's menu or /ws questlog.

local _, ns = ...
if ns.disabled then return end

local Lc = { rows = {} }
ns.LogCleanup = Lc

local WIDTH, ROW, TOP, MAX_ROWS = 560, 24, 66, 18

-- What is worth dropping ------------------------------------------------------------------

local function failed(id)
    if not C_QuestLog.IsFailed then return false end
    local ok, v = pcall(C_QuestLog.IsFailed, id)
    return ok and ns.Util.Usable(v) and v == true
end

local function canDrop(id)
    if not C_QuestLog.CanAbandonQuest then return true end
    local ok, v = pcall(C_QuestLog.CanAbandonQuest, id)
    return not ok or v ~= false
end

local function progress(a)
    local have, need = 0, 0
    for _, o in ipairs(a.objectives or {}) do
        need = need + (o.need or 0)
        have = have + math.min(o.have or 0, o.need or 0)
    end
    return need > 0 and string.format("%d/%d", have, need) or ""
end

-- Why a quest you cannot do now is stuck, or nil.
local function stuck(id, rec, a, level)
    if not rec then return nil end -- not in the data: nothing to judge it by
    local ok, fine, why = ns.Util.Try(ns.Filter.Check, id, level)
    if ok and not fine and why then
        if why:find("deferred", 1, true) then return nil end
        local opens = why:match("waits for level (%d+)")
        if opens then return "Too high: comes up at level " .. opens end
        if not why:find("elite", 1, true) and not why:find("dungeon", 1, true) then
            return "Not in the route: " .. why:gsub(" %(in log%)", "")
        end
    end
    if rec.dungeon then return "Dungeon quest" end
    if rec.elite and not (ns.Group and ns.Group.Size() >= 3) then return "Elite: bring a group" end
    for i, o in ipairs(rec.objectives or {}) do
        local live = a.objectives[i]
        if not o.point and not (live and live.finished) then return "No known place to do it" end
    end
    return nil
end

local ORDER = { failed = 1, grey = 2, stuck = 3 }

-- { { id, name, level, kind, why, progress, inRoute, locked } }, best to drop first.
function Lc.List()
    local S, out = ns.State, {}
    local level = S.level
    local plan = ns.Planner.plan
    -- Completionist and cleanup routes want grey quests too.
    local wantsGrey = ns.Completionist.On() or ns.Cleanup.Area() ~= nil
    for id, a in pairs(S.active) do
        local rec = ns.Data.index[id] and ns.Data.Get(id) or nil
        if not a.complete and not (rec and rec.classQuest) then
            local qLevel = a.level or (rec and rec.level)
            local kind, why
            if failed(id) then
                kind, why = "failed", "Failed: drop it to take it again"
            elseif not wantsGrey and S.IsTrivial(qLevel, level) then
                kind, why = "grey", "Grey"
                if rec then
                    why = string.format("Grey: %d XP", ns.Score.XP(rec, level))
                    if ns.Score.ChainValue(rec, level) > 0 then why = why .. ", leads to more quests" end
                end
            else
                why = stuck(id, rec, a, level)
                kind = why and "stuck"
            end
            if kind then
                local inRoute = false
                for _, st in ipairs(plan and plan.steps or {}) do if st.quest == id then inRoute = true break end end
                -- An elite or far quest the route does take is not stuck.
                if not (kind == "stuck" and inRoute) then
                    out[#out + 1] = { id = id, name = a.title or (rec and rec.name) or ("Quest " .. id), level = qLevel, kind = kind, why = why,
                                      progress = progress(a), inRoute = inRoute, locked = not canDrop(id) }
                end
            end
        end
    end
    table.sort(out, function(x, y)
        if x.inRoute ~= y.inRoute then return y.inRoute end
        if x.kind ~= y.kind then return ORDER[x.kind] < ORDER[y.kind] end
        if (x.level or 0) ~= (y.level or 0) then return (x.level or 0) < (y.level or 0) end
        return x.id < y.id
    end)
    return out
end

-- Dropping one ------------------------------------------------------------------------------

-- The game drops whichever quest is marked, so check that it is the one asked for.
function Lc.Drop(id)
    local C = C_QuestLog
    if not ns.State.active[id] then return false, "That quest is no longer in your log." end
    if not (C.SetSelectedQuest and C.SetAbandonQuest and C.AbandonQuest) then
        return false, "This game version does not let addons drop quests. Drop it in the quest log."
    end
    local before = C.GetSelectedQuest and C.GetSelectedQuest()
    C.SetSelectedQuest(id)
    C.SetAbandonQuest()
    local marked = C.GetAbandonQuest and C.GetAbandonQuest()
    if marked and marked ~= id then return false, "The game picked another quest, so nothing was dropped. Try again." end
    C.AbandonQuest()
    if before and before ~= id and before ~= 0 then C.SetSelectedQuest(before) end
    return true
end

function Lc.Ask(e)
    if not StaticPopupDialogs or not StaticPopup_Show then return end
    StaticPopupDialogs.WAYSTRIDE_DROP = StaticPopupDialogs.WAYSTRIDE_DROP or {
        text = "Drop %s?\n\nIts progress%s and its quest items are lost.",
        button1 = "Drop", button2 = "Keep",
        OnAccept = function(_, data)
            local ok, why = Lc.Drop(data.id)
            ns.Print(ok and ("Dropped " .. data.name .. ".") or why)
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("WAYSTRIDE_DROP", e.name, e.progress ~= "" and (" (" .. e.progress .. ")") or "", { id = e.id, name = e.name })
end

-- Window --------------------------------------------------------------------------------------

local w = CreateFrame("Frame", "WaystrideQuestLog", UIParent, "BackdropTemplate")
w:SetSize(WIDTH, 200)
w:SetPoint("CENTER", -60, 40)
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
tinsert(UISpecialFrames, "WaystrideQuestLog") -- Escape closes it

local function label(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local heading = label(w, "GameFontNormal", "CENTER")
heading:SetPoint("TOP", 0, -14)
heading:SetText("Waystride Quest Log Cleanup")
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)
local status = label(w)
status:SetPoint("TOPLEFT", 20, -40)
status:SetWidth(WIDTH - 40)

local function row(i)
    local r = Lc.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, w)
    r:SetPoint("TOPLEFT", 16, -(TOP + (i - 1) * ROW))
    r:SetSize(WIDTH - 32, ROW)
    if i % 2 == 0 then
        local band = r:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(1, 1, 1, 0.04)
    end
    r.name = label(r)
    r.name:SetPoint("LEFT", 4, 0)
    r.name:SetWidth(190)
    r.progress = label(r, nil, "RIGHT")
    r.progress:SetPoint("LEFT", 198, 0)
    r.progress:SetWidth(42)
    r.why = label(r)
    r.why:SetPoint("LEFT", 252, 0)
    r.why:SetWidth(206)
    r.drop = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.drop:SetSize(60, 20)
    r.drop:SetPoint("RIGHT", -2, 0)
    r.drop:SetText("Drop")
    r.drop:SetScript("OnClick", function() if r.entry then Lc.Ask(r.entry) end end)
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
        local e = r.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.name)
        GameTooltip:AddLine(e.why, 1, 1, 1, true)
        if e.inRoute then GameTooltip:AddLine("Still in your route, because you have it anyway.", 1, 0.82, 0, true) end
        if e.locked then GameTooltip:AddLine("The game does not let you drop this one.", 1, 0.5, 0.25, true) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Lc.rows[i] = r
    return r
end

local COLOR = { failed = "|cffff6060", grey = "|cff999999", stuck = "|cffffb060" }

function Lc.Refresh()
    if not w:IsShown() then return end
    local list = Lc.List()
    local shown = math.min(#list, MAX_ROWS)
    for i = 1, shown do
        local e, r = list[i], row(i)
        r.entry = e
        r.name:SetText(string.format("%s[%s]|r %s", COLOR[e.kind], tostring(e.level or "?"), e.name))
        r.progress:SetText(e.progress)
        r.why:SetText(e.why .. (e.inRoute and "  |cffffd100(in route)|r" or ""))
        r.drop:SetEnabled(not e.locked)
        r:Show()
    end
    for i = shown + 1, #Lc.rows do Lc.rows[i].entry = nil; Lc.rows[i]:Hide() end
    local S = ns.State
    local log = string.format("%d of %d quests in your log. ", S.activeCount or 0, S.logCap or 20)
    status:SetText(log .. (#list == 0 and "Nothing worth dropping."
        or #list > shown and string.format("The first %d of %d that only take up space:", shown, #list)
        or string.format("%d only take%s up space:", #list, #list == 1 and "s" or "")))
    w:SetHeight(TOP + math.max(shown, 1) * ROW + 22)
end

function Lc.Show() w:Show(); Lc.Refresh() end
function Lc.Toggle() if w:IsShown() then w:Hide() else Lc.Show() end end

local queued = false
local function soon()
    if queued or not w:IsShown() then return end
    queued = true
    C_Timer.After(0.2, function() queued = false; Lc.Refresh() end)
end
for _, event in ipairs({ "QUEST_REMOVED", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP", "WS_PLAN_UPDATED" }) do ns.On(event, soon) end

-- One line in chat per session when the log fills up and something can go.
local told = false
ns.On("QUEST_ACCEPTED", function()
    local S = ns.State
    if told or ns.IsPaused() or (S.activeCount or 0) < (S.logCap or 20) - 1 then return end
    local n = 0
    for _, e in ipairs(Lc.List()) do if not e.inRoute and not e.locked then n = n + 1 end end
    if n == 0 then return end
    told = true
    ns.Print(string.format("Your quest log is nearly full (%d of %d). %d quest%s only take%s up space: /ws questlog.",
        S.activeCount, S.logCap or 20, n, n == 1 and "" or "s", n == 1 and "s" or ""))
end)

ns.loaded.LogCleanup = true

-- Kills to level: a small movable panel showing how many more kills like the last
-- one it takes you, and your hunter pet, to reach the next level, with a progress
-- bar for each.
--
-- The last kill is measured from the XP it gave. Quest turn-ins are told apart by
-- the XP the turn-in reports, and only XP that arrives in combat or within a few
-- seconds after it counts as a kill. Rested XP is taken into account: the panel
-- works from the kill's base XP and spends your rested pool on the kills ahead.
local _, ns = ...
if ns.disabled then return end

local K = {}
ns.Kills = K
local U = ns.Util

local WIDTH, PAD = 230, 10
local AFTER_COMBAT = 3       -- seconds after combat in which XP still counts as a kill
local QUEST_WINDOW = 2       -- seconds in which XP matching a turn-in is that quest's

-- Kills needed for `need` XP at `base` XP a kill, with `rested` XP of rested pool
-- (rested gives each kill its base again until the pool runs out).
function K.KillsFor(need, base, rested)
    if not base or base <= 0 or not need or need <= 0 then return nil end
    rested = math.max(0, rested or 0)
    if need <= 2 * rested then return math.ceil(need / (2 * base)) end
    return math.ceil((need - rested) / base)
end

-- Base XP of a kill that gave `delta`, with `restedBefore` in the pool.
function K.BaseOf(delta, restedBefore)
    restedBefore = math.max(0, restedBefore or 0)
    if restedBefore <= 0 then return delta end
    if restedBefore >= delta / 2 then return delta / 2 end
    return delta - restedBefore
end

local function rested()
    local r = GetXPExhaustion and GetXPExhaustion()
    return (U.Usable(r) and type(r) == "number") and r or 0
end

-- Player tracking ----------------------------------------------------------------

local prev = {}            -- xp, max, level, rested at the last update
local combatEnded = -math.huge
local questXP = {}         -- recent turn-ins: { xp, at }

local function snapshot()
    prev.xp, prev.max, prev.level, prev.rested = UnitXP("player"), UnitXPMax("player"), UnitLevel("player"), rested()
end

function K.OnPlayerXP()
    local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if not (U.Usable(xp) and U.Usable(max) and type(xp) == "number") then return end
    if prev.xp == nil then snapshot() return end
    local delta
    if level > prev.level then
        delta = (prev.max - prev.xp) + xp
    else
        delta = xp - prev.xp
    end
    local restedBefore = prev.rested
    snapshot()
    if delta <= 0 then return end
    local now = GetTime()
    for i = #questXP, 1, -1 do
        local q = questXP[i]
        if now - q.at > QUEST_WINDOW then
            table.remove(questXP, i)
        elseif math.abs(q.xp - delta) <= 1 or delta <= q.xp then
            table.remove(questXP, i)
            return
        end
    end
    local inFight = InCombatLockdown() or (now - combatEnded) <= AFTER_COMBAT
    if not inFight then return end
    ns.char.lastKill = { base = K.BaseOf(delta, restedBefore), total = delta, at = time() }
    K.Refresh()
end

ns.On("PLAYER_REGEN_ENABLED", function() combatEnded = GetTime() end)
ns.On("QUEST_TURNED_IN", function(_, xpReward)
    if type(xpReward) == "number" and xpReward > 0 then questXP[#questXP + 1] = { xp = xpReward, at = GetTime() } end
end)
ns.On("PLAYER_XP_UPDATE", function() K.OnPlayerXP(); K.Refresh() end)
ns.On("PLAYER_ENTERING_WORLD", function() snapshot(); K.Refresh() end)
ns.On("UPDATE_EXHAUSTION", function() prev.rested = rested(); K.Refresh() end)

-- Pet tracking -------------------------------------------------------------------

local petPrev = {}

local function petSnapshot()
    local st = ns.Pet and ns.Pet.Status()
    if st and st.xpMax then
        petPrev.xp, petPrev.max, petPrev.level, petPrev.name = st.xp, st.xpMax, st.level, st.name
    else
        petPrev.xp = nil
    end
    return st
end

function K.OnPetXP()
    local before = { xp = petPrev.xp, max = petPrev.max, level = petPrev.level, name = petPrev.name }
    local st = petSnapshot()
    if not st or not st.xpMax or before.xp == nil or before.name ~= st.name then K.Refresh() return end
    local delta
    if st.level > before.level then
        delta = (before.max - before.xp) + st.xp
    else
        delta = st.xp - before.xp
    end
    if delta > 0 then
        -- capped: the pet was at your level when it earned this, so its bar keeps
        -- filling at your level even though the level-up waits for you.
        ns.char.lastPetKill = { xp = delta, name = st.name, at = time(), capped = (st.gap or 1) <= 0 }
    end
    K.Refresh()
end

ns.On("UNIT_PET_EXPERIENCE", function() K.OnPetXP() end)
ns.On("UNIT_PET", function(unit) if unit == "player" then petSnapshot(); K.Refresh() end end)
ns.On("UNIT_LEVEL", function(unit) if unit == "pet" then K.OnPetXP() end end)

-- What the panel shows -----------------------------------------------------------

-- { label, kills, frac, restedFrac, note } for you.
function K.PlayerRow()
    local S = ns.State
    local xp, max = UnitXP("player"), UnitXPMax("player")
    if not (U.Usable(xp) and U.Usable(max) and type(max) == "number" and max > 0) then return nil end
    local row = { label = string.format("You  %d > %d", S.level or 0, (S.level or 0) + 1), frac = xp / max }
    local r = rested()
    row.restedFrac = math.min(1, (xp + r) / max)
    local last = ns.char.lastKill
    if last and last.base and last.base > 0 then
        row.kills = K.KillsFor(max - xp, last.base, r)
        if last.total and last.total > last.base then
            row.note = string.format("Last kill %d xp, %d with rested", last.base, last.total)
        else
            row.note = string.format("Last kill %d xp", last.base)
        end
    end
    return row
end

-- Same for your hunter pet, or nil.
function K.PetRow()
    local st = ns.Pet and ns.Pet.Status()
    if not st then return nil end
    local row = { label = string.format("%s  %d > %d", st.name or "Pet", st.level, st.level + 1) }
    if not st.xpMax then
        row.note = "Pet XP not available"
        row.frac = 0
        return row
    end
    row.frac = (st.xp or 0) / st.xpMax
    local last = ns.char.lastPetKill
    if st.gap <= 0 then
        -- At your level the pet cannot level up until you do. Whether its bar still
        -- fills meanwhile is read from what it did after reaching your level.
        local left = st.xpMax - (st.xp or 0)
        if last and last.name == st.name and last.capped and last.xp > 0 and left > 0 then
            row.kills = math.ceil(left / last.xp)
            row.note = string.format("At your level: %d pet xp a kill, levels after you do", last.xp)
        else
            row.killsText = "|cff888888waits for you|r"
            row.note = "At your level: levels again after you do"
        end
        return row
    end
    if last and last.name == st.name and last.xp > 0 then
        row.kills = math.ceil((st.xpMax - (st.xp or 0)) / last.xp)
        row.note = string.format("Last kill %d pet xp", last.xp)
    end
    return row
end

local function fmtTime(secs)
    local m = math.max(1, math.ceil(secs / 60))
    if m >= 60 then return string.format("%dh%02dm", m / 60, m % 60) end
    return m .. "m"
end
K.FormatTime = fmtTime

-- Route pace: time to your next level at the route's rate, XP/hour, and the
-- route's own time and XP. The pet grind counts toward the level estimate (you
-- earn XP from it) but not toward the route's XP/hour.
function K.RateRow()
    local plan = ns.Planner and ns.Planner.plan
    if not plan or not plan.seconds or plan.seconds <= 0 or (plan.xp or 0) <= 0 then return nil end
    local xp, max = UnitXP("player"), UnitXPMax("player")
    if not (U.Usable(xp) and U.Usable(max) and type(max) == "number") then return nil end
    local secs = plan.seconds - (plan.petSeconds or 0)
    local routeXP = plan.xp - (plan.petXP or 0)
    local perHour = secs > 0 and routeXP / secs * 3600 or 0
    local rate = plan.xp / plan.seconds
    local row = {
        label = string.format("Level %d in ~%s", (ns.State.level or 0) + 1, fmtTime((max - xp) / rate)),
        right = string.format("~%dk xp/h", math.floor(perHour / 1000 + 0.5)),
        note = string.format("Route %s for +%dk xp", fmtTime(secs), math.floor(routeXP / 1000 + 0.5)),
    }
    if plan.petSeconds then row.note = row.note .. string.format(", pet grind %s", fmtTime(plan.petSeconds)) end
    return row
end

-- Frame --------------------------------------------------------------------------

local f = CreateFrame("Frame", "WaystrideKillsFrame", UIParent, "BackdropTemplate")
f:SetSize(WIDTH, 60)
f:SetPoint("RIGHT", UIParent, "RIGHT", -40, -120)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetClampedToScreen(true)
f:SetScript("OnDragStart", function(self) if not ns.profile.killsLocked then self:StartMoving() end end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    ns.profile.killsPos = { point, relPoint, x, y }
end)
if f.SetBackdrop then
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.02, 0.03, 0.05, 0.88)
    f:SetBackdropBorderColor(0.55, 0.65, 0.8, 0.9)
end
f:Hide()
K.frame = f

local header = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
header:SetPoint("TOPLEFT", PAD, -8)
header:SetText("KILLS TO LEVEL")
header:SetTextColor(0.6, 0.75, 0.9)

local function makeRow(color)
    local r = {}
    r.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.label:SetJustifyH("LEFT")
    r.kills = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.kills:SetJustifyH("RIGHT")
    r.bar = CreateFrame("StatusBar", nil, f)
    r.bar:SetHeight(10)
    r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.bar:SetStatusBarColor(color[1], color[2], color[3])
    r.bar:SetMinMaxValues(0, 1)
    local bg = r.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)
    r.restBar = r.bar:CreateTexture(nil, "BORDER")
    r.restBar:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    r.restBar:SetVertexColor(0.25, 0.55, 1, 0.5)
    r.restBar:SetPoint("TOPLEFT")
    r.restBar:SetPoint("BOTTOMLEFT")
    r.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.note:SetJustifyH("LEFT")
    r.note:SetWordWrap(true)
    return r
end

local rows = { makeRow({ 0.58, 0.0, 0.55 }), makeRow({ 0.35, 0.75, 0.3 }) }

-- Pace line at the top: no bar.
local pace = {
    label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight"),
    right = f:CreateFontString(nil, "OVERLAY", "GameFontNormal"),
    note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"),
}
pace.note:SetJustifyH("LEFT")
pace.note:SetWordWrap(true)

local function place(r, top)
    r.label:ClearAllPoints()
    r.label:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, top)
    r.kills:ClearAllPoints()
    r.kills:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, top)
    r.bar:ClearAllPoints()
    r.bar:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, top - 16)
    r.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, top - 16)
    r.note:ClearAllPoints()
    r.note:SetPoint("TOPLEFT", r.bar, "BOTTOMLEFT", 0, -2)
    r.note:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
end

-- Height of a note that wraps inside the panel; one line is 12.
local function noteExtra(fs)
    local h = fs.GetStringHeight and fs:GetStringHeight() or 0
    if type(h) ~= "number" or h <= 14 then return 0 end
    return h - 12
end

local function fill(r, data)
    if not data then
        r.label:Hide(); r.kills:Hide(); r.bar:Hide(); r.note:Hide()
        return false
    end
    r.label:SetText(data.label)
    if data.kills then
        r.kills:SetText(data.kills == 1 and "1 kill" or (data.kills .. " kills"))
    elseif data.killsText then
        r.kills:SetText(data.killsText)
    else
        r.kills:SetText("|cff888888kill a mob|r")
    end
    r.bar:SetValue(data.frac or 0)
    local w = r.bar:GetWidth() or 0
    if data.restedFrac and data.restedFrac > (data.frac or 0) and w > 0 then
        r.restBar:SetWidth(math.max(1, w * data.restedFrac))
        r.restBar:Show()
    else
        r.restBar:Hide()
    end
    r.note:SetText(data.note or "")
    r.label:Show(); r.kills:Show(); r.bar:Show(); r.note:Show()
    return true
end

function K.Refresh()
    if not ns.profile or not ns.char then return end
    if not ns.profile.killsPanel then f:Hide() return end
    if ns.profile.killsPos and not f.positioned then
        local p = ns.profile.killsPos
        f:ClearAllPoints()
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
        f.positioned = true
    end
    local top = -24
    local okR, rate = U.Try(K.RateRow)
    if okR and rate then
        pace.label:ClearAllPoints(); pace.label:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, top)
        pace.right:ClearAllPoints(); pace.right:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, top)
        pace.note:ClearAllPoints(); pace.note:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, top - 15)
        pace.note:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        pace.label:SetText(rate.label); pace.right:SetText(rate.right); pace.note:SetText(rate.note)
        pace.label:Show(); pace.right:Show(); pace.note:Show()
        top = top - 34 - noteExtra(pace.note)
    else
        pace.label:Hide(); pace.right:Hide(); pace.note:Hide()
    end
    place(rows[1], top)
    local okP, pr = U.Try(K.PlayerRow)
    local okPet, petr = U.Try(K.PetRow)
    if fill(rows[1], okP and pr or nil) then top = top - 44 - noteExtra(rows[1].note) end
    place(rows[2], top)
    if fill(rows[2], okPet and petr or nil) then top = top - 44 - noteExtra(rows[2].note) end
    f:SetHeight(-top + 2)
    f:Show()
end

function K.Toggle(on)
    if on == nil then on = not ns.profile.killsPanel end
    ns.profile.killsPanel = on
    K.Refresh()
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

ns.On("WS_READY", function() snapshot(); petSnapshot(); K.Refresh() end)
ns.On("WS_PLAN_UPDATED", function() K.Refresh() end)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(0.5, K.Refresh) end)

ns.loaded.Kills = true

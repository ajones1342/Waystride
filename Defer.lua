-- Dangerous quests: call them out and let the player choose to do them now or
-- wait until a level where they look safer. Class quest chains (Shaman totems,
-- Druid forms and the like) are the main case, since Waystride pushes them to
-- the front of the route.
--
-- The choice is per character: ns.char.deferred[questId] = level to wait for,
-- ns.char.dangerOk[questId] = true for "do it now". Waystride asks once per quest.
local _, ns = ...
if ns.disabled then return end

local DF = {}
ns.Defer = DF

DF.ASK_AT = 45          -- danger score that counts as dangerous ("High" and up)

local function charTables()
    ns.char.deferred = ns.char.deferred or {}
    ns.char.dangerOk = ns.char.dangerOk or {}
    return ns.char.deferred, ns.char.dangerOk
end

-- The lowest level, up to six above yours, where the quest's danger drops below
-- the line; three above yours when it never does.
function DF.SaferLevel(rec, level)
    level = level or ns.State.level
    local cap = ns.State.maxLevel or 60
    for l = level + 1, math.min(level + 6, cap) do
        if ns.Danger.Score(rec, l) < DF.ASK_AT then return l end
    end
    return math.min(level + 3, cap)
end

-- Level the quest is deferred to, or nil.
function DF.DeferredTo(id)
    local deferred = charTables()
    return deferred[id]
end

-- Filter hook: false with a reason while a deferred quest waits. Quests come
-- back through DF.Reassess at each level-up.
function DF.Check(id, level)
    local to = DF.DeferredTo(id)
    if to and level < to then return false, "deferred to level " .. to end
    return true
end

-- At each level-up: a deferred quest whose danger has dropped below High, or
-- whose chosen level has come, goes back into the route. Returns how many.
function DF.Reassess(level)
    level = level or ns.State.level
    local deferred, ok = charTables()
    local back = 0
    for id, to in pairs(deferred) do
        local rec = ns.Data.Get(id)
        local score = rec and ns.Danger.Score(rec, level) or 0
        if not rec or score < DF.ASK_AT or level >= to then
            deferred[id] = nil
            if rec then
                ok[id] = true
                back = back + 1
                ns.Print(string.format("%s is back in the route (Danger: %s at level %d).", rec.name or id,
                    ns.Danger.Label(score), level))
            end
        end
    end
    if back > 0 then ns.Fire("WS_REPLAN", "defer") end
    return back
end

function DF.Defer(id, toLevel)
    local rec = ns.Data.Get(id)
    if not rec then return end
    local deferred, ok = charTables()
    toLevel = toLevel or DF.SaferLevel(rec)
    deferred[id], ok[id] = toLevel, nil
    ns.Print(string.format("%s waits until level %d. /ws undefer to bring it back.", rec.name or id, toLevel))
    ns.Fire("WS_REPLAN", "defer")
end

function DF.Accept(id)
    local deferred, ok = charTables()
    deferred[id], ok[id] = nil, true
    ns.Fire("WS_REPLAN", "defer")
end

function DF.Undefer(id)
    local deferred = charTables()
    if id then deferred[id] = nil else wipe(deferred) end
    ns.Fire("WS_REPLAN", "defer")
end

-- Whether to ask about this quest: dangerous, no choice made yet, and a class
-- quest unless the setting asks about every quest.
function DF.ShouldAsk(rec, level)
    local mode = ns.profile.askDangerous or "class"
    if mode == "off" or not rec then return false end
    if mode == "class" and not rec.classQuest then return false end
    local deferred, ok = charTables()
    if ok[rec.id] or deferred[rec.id] then return false end
    return ns.Danger.Score(rec, level or ns.State.level) >= DF.ASK_AT
end

-- The first quest in the next few steps worth asking about.
function DF.NextToAsk(plan, level)
    for i = 1, math.min(#(plan and plan.steps or {}), 4) do
        local st = plan.steps[i]
        if st.quest and st.quest > 0 then
            local rec = ns.Data.Get(st.quest)
            if DF.ShouldAsk(rec, level) then return rec end
        end
    end
    return nil
end

-- Prompt --------------------------------------------------------------------------

local asked = {}   -- this session

local function prompt(rec)
    if not StaticPopupDialogs or not StaticPopup_Show then return end
    local level = ns.State.level
    local score, why = ns.Danger.Score(rec, level)
    local label = ns.Danger.Label(score)
    local safer = DF.SaferLevel(rec, level)
    StaticPopupDialogs.WAYSTRIDE_DANGER = StaticPopupDialogs.WAYSTRIDE_DANGER or {
        text = "%s",
        button1 = "Do it now",
        button2 = "Wait",
        OnAccept = function(_, data) DF.Accept(data.id) end,
        OnCancel = function(_, data, reason) if reason == "clicked" then DF.Defer(data.id, data.level) end end,
        timeout = 0, whileDead = false, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopupDialogs.WAYSTRIDE_DANGER.button2 = "Wait until " .. safer
    local reasons = {}
    for i = 1, math.min(3, #why) do reasons[#reasons + 1] = why[i] end
    local text = string.format("Waystride: %s%s looks dangerous at your level (Danger: %s).\n%s\n\nDo it now, or wait until level %d?",
        rec.classQuest and "the class quest " or "", rec.name or "This quest", label,
        #reasons > 0 and ("(" .. table.concat(reasons, ", ") .. ")") or "", safer)
    StaticPopup_Show("WAYSTRIDE_DANGER", text, nil, { id = rec.id, level = safer })
end

function DF.MaybeAsk()
    if InCombatLockdown() or ns.IsPaused() then return end
    local rec = DF.NextToAsk(ns.Planner.plan, ns.State.level)
    if rec and not asked[rec.id] then
        asked[rec.id] = true
        prompt(rec)
    end
end

ns.On("PLAYER_LEVEL_UP", function(newLevel)
    local l = tonumber(newLevel) or ns.State.level
    if C_Timer then C_Timer.After(1, function() DF.Reassess(l) end) else DF.Reassess(l) end
end)
ns.On("WS_PLAN_UPDATED", function() if C_Timer then C_Timer.After(1, DF.MaybeAsk) else DF.MaybeAsk() end end)
ns.On("PLAYER_REGEN_ENABLED", function() if C_Timer then C_Timer.After(2, DF.MaybeAsk) end end)

ns.loaded.Defer = true

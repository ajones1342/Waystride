-- Stall: an objective that goes far slower than it should, because others farm it, the
-- mobs are gone or the drops do not come. The card then offers "Come back later": the
-- quest leaves the route for a while and the next thing takes its place. By choice it
-- does so on its own. Learn.lua keeps the clock.

local _, ns = ...
if ns.disabled then return end

local St = {}
ns.Stall = St

local PARK = 20 * 60         -- seconds a quest stays out
local MIN_SPOT = 4 * 60      -- on the spot before saying anything
local SAME_SPOT = 60         -- yards: other quests here wait too
local patience = {}          -- quest -> how much longer to wait after "keep going"
local told
local forced                 -- a quest to offer leaving whatever the clock says (Death.lua)

local function parked()
    ns.char.parked = ns.char.parked or {}
    return ns.char.parked
end

-- Filter hook. A finished quest can always be handed in.
function St.Check(id)
    local at = ns.char.parked and ns.char.parked[id]
    if not at then return true end
    local left = at - time()
    local a = ns.State.active[id]
    if left <= 0 or left > PARK or (a and a.complete) then
        ns.char.parked[id] = nil
        return true
    end
    return false, string.format("slow spot, back in %d min", math.ceil(left / 60))
end

-- Something else in the route to do meanwhile.
local function instead(quest)
    for _, st in ipairs(ns.Planner.plan and ns.Planner.plan.steps or {}) do
        if st.quest and st.quest > 0 and st.quest ~= quest and st.point then return st end
    end
end

-- Is this going nowhere? h is Learn's record of the current step.
function St.Slow(h)
    local step = h.step
    if step.kind ~= "objective" or not step.work or (step.left or 0) <= 0 or step.unknown then return false end
    if step.objKind ~= "kill" and step.objKind ~= "item" and step.objKind ~= "object" and step.objKind ~= "npc" then return false end
    local more = patience[step.quest] or 1
    if h.onSpot < MIN_SPOT * more then return false end
    local per = step.work / step.left
    if h.idle >= math.max(150, 5 * per) * more then return true end
    -- Under a third of the expected progress over a longer time.
    return h.onSpot >= 2 * MIN_SPOT * more and (h.have - h.start) * per < h.onSpot * 0.33
end

-- { quest, name, minutes, instead } while the current step is stuck, or nil.
function St.Offer()
    local h = ns.Learn.head
    if ns.profile.stallHelp == "off" or not h then return nil end
    local quest = h.step.quest
    if h.step.kind ~= "objective" or not (forced == quest or St.Slow(h)) then return nil end
    if ns.State.timers[quest] then return nil end
    local other = instead(quest)
    if not other then return nil end
    local rec = ns.Data.Get(quest)
    return { quest = quest, name = rec and rec.name or ("Quest " .. quest), minutes = math.floor(h.onSpot / 60), idle = h.idle, instead = other }
end

function St.Suggest(quest)
    forced = quest
    if ns.UI then ns.UI.Refresh() end
end

function St.Watch()
    local o = St.Offer()
    if not o then
        if told then told = nil ns.UI.Refresh() end
        return
    end
    if told == o.quest then return end
    told = o.quest
    if ns.profile.stallHelp == "auto" then St.Later(o.quest) return end
    ns.Print(string.format("%s is going slowly here. \"Come back later\" on the card does %s first.", o.name, ns.Planner.Describe(o.instead)))
    ns.UI.Refresh()
end

-- Quests in your log with something left to do at the same place.
local function sameSpot(quest)
    local h = ns.Learn.head
    local p = h and h.step.quest == quest and h.step.point
    local out = {}
    if not p then return out end
    for id, a in pairs(ns.State.active) do
        local rec = id ~= quest and not a.complete and ns.Data.Get(id)
        for i, o in ipairs(rec and rec.objectives or {}) do
            local live = #a.objectives == #rec.objectives and a.objectives[i]
            if o.point and not (live and live.finished) and ns.Geo.Distance(o.point, p) <= SAME_SPOT then out[#out + 1] = id break end
        end
    end
    return out
end

function St.Later(quest)
    local rec = ns.Data.Get(quest)
    local list = sameSpot(quest)
    list[#list + 1] = quest
    for _, id in ipairs(list) do parked()[id] = time() + PARK end
    told, forced = nil, nil
    ns.Print(string.format("%s%s waits %d minutes. /ws undefer all brings it back now.", rec and rec.name or quest,
        #list > 1 and string.format(" (and %d more at the same place)", #list - 1) or "", PARK / 60))
    ns.Fire("WS_REPLAN", "parked")
    C_Timer.After(PARK + 1, function() if ns.char.parked and ns.char.parked[quest] then ns.Fire("WS_REPLAN", "parked") end end)
end

-- Keep at it: ask again only after twice as long.
function St.Keep(quest)
    patience[quest] = (patience[quest] or 1) * 2
    told, forced = nil, nil
    ns.UI.Refresh()
end

function St.Clear()
    ns.char.parked = nil
end

function St.CardLine()
    local o = St.Offer()
    if not o then return nil end
    if forced == o.quest then return "|cffffa040You died here more than once|r" end
    if o.idle >= 120 then return string.format("|cffffa040No progress here for %d min|r", math.floor(o.idle / 60)) end
    return string.format("|cffffa040Slow going: %d min here|r", o.minutes)
end

ns.loaded.Stall = true

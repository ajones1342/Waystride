-- Death: after you release in normal mode, compares running back to your body with the
-- spirit healer. The healer costs a repair and, above level 10, a while of resurrection
-- sickness, in which you can still travel, hand in and pick up quests: so what counts is
-- how much of that the route has to do near the graveyard. The answer is the step card.
-- While you are sick, the route puts what needs no fighting first.
-- Hardcore: nothing to decide.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local De = {}
ns.Death = De

De.STEP = -70
local GHOST = 1.25           -- ghosts run faster
local BODY = 30              -- seconds to find a safe spot, take the body and eat
local HEALER = 45
local REPAIR = 60            -- a quarter of the durability of everything
local LOOK = 40              -- steps of the route compared
local AGAIN, AGAIN_YARDS = 20 * 60, 100
local SICK = 15007
local QUIET = { turnin = true, pickup = true, train = true, vendor = true, sell = true, shop = true, bind = true, flightpath = true }

local body                   -- where you died
local quiet                  -- the card was dismissed for this death

-- Seconds of resurrection sickness at a level.
function De.Sickness(level)
    if level <= 10 then return 0 end
    return math.min(10, level - 10) * 60
end

-- Seconds of sickness left now.
function De.SickLeft()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    local ok, aura = pcall(function() return get and get(SICK) end)
    if not ok or type(aura) ~= "table" or not ns.Util.Usable(aura.expirationTime) or not aura.expirationTime then return 0 end
    return math.max(0, aura.expirationTime - GetTime())
end

-- The route with what needs no fighting first, for as long as the sickness lasts, and the
-- seconds of it that filled. h: the planner's { waits, fits }.
function De.Order(steps, from, level, seconds, h)
    local left, out, t, pos = {}, {}, 0, from
    for i, st in ipairs(steps) do left[i] = st end
    while t < seconds do
        local pick, cost
        for i, st in ipairs(left) do
            local free = QUIET[st.kind] and st.point ~= nil and not st.anywhere
            for j = 1, free and i - 1 or 0 do
                if left[j].quest == st.quest or h.waits(st, left[j]) then free = false break end
            end
            if free then
                local c = Geo.TravelTime(pos, st.point, level)
                -- Not a trip across the world just to look busy.
                if c <= seconds - t + 60 and (not cost or c < cost) then pick, cost = i, c end
            end
        end
        if not pick then break end
        local st = table.remove(left, pick)
        out[#out + 1] = st
        t, pos = t + cost + (st.work or 0), st.point
    end
    for _, st in ipairs(left) do out[#out + 1] = st end
    if not h.fits(out) then return steps, 0 end
    return out, math.min(t, seconds)
end

local function diedHereAgain()
    local n = 0
    for _, e in ipairs(ns.char.incidents or {}) do
        if e.kind == "death" and e.map and time() - (e.t or 0) <= AGAIN then
            local p = Geo.FromUiMap(e.map, e.mx, e.my)
            if p and body and Geo.Distance(p, body) <= AGAIN_YARDS then n = n + 1 end
        end
    end
    return n >= 2
end

-- { choice = "body"/"healer", body = seconds, saves = seconds, sick = minutes, again }.
function De.Compare(steps, me, corpse, level, h)
    local run = Geo.Distance(me, corpse) / (ns.profile.runSpeed * GHOST)
    if run == math.huge then return nil end
    local list = {}
    for i = 1, math.min(LOOK, #steps) do list[i] = steps[i] end
    local sick = De.Sickness(level)
    local order, used = De.Order(list, me, level, sick, h)
    local viaBody = run + BODY + h.time(list, corpse, level)
    local viaHealer = HEALER + REPAIR + (sick - used) + h.time(order, me, level)
    -- The same mobs again: count another death on the way as likely.
    local again = diedHereAgain()
    if again then viaBody = viaBody + run + BODY end
    return { choice = viaHealer + 30 < viaBody and "healer" or "body", body = run, saves = math.abs(viaHealer - viaBody), sick = math.floor(sick / 60), busy = used, again = again }
end

local function ghost()
    local g = UnitIsGhost and UnitIsGhost("player")
    return ns.Util.Usable(g) and g and true or false
end

local function clock(s) return s < 90 and string.format("%d seconds", s) or string.format("%d minutes", math.floor(s / 60 + 0.5)) end

-- The card while you are a ghost, or nil.
function De.Step(steps, level, h)
    if not ns.profile.deathHelp or quiet or not body or not ghost() or ns.GetMode() == "hardcore" then return nil end
    if IsInInstance and IsInInstance() then return nil end
    local me = Geo.PlayerPoint()
    if not me then return nil end
    local r = De.Compare(steps, me, body, level, h)
    if not r then return nil end
    local step = { quest = De.STEP, kind = "corpse", title = "You died", work = 0, choice = r.choice }
    if r.choice == "healer" then
        step.anywhere = true
        step.action = string.format("Ask the spirit healer: about %s quicker than the %s run to your body.", clock(r.saves), clock(r.body))
        step.note = r.sick > 0 and string.format("Costs durability and %d min of sickness%s", r.sick, r.busy >= 60 and string.format("; hand-ins and pickups near here fill %s of it", clock(r.busy)) or "") or "Costs durability, no sickness at your level"
    else
        step.point = body
        step.action = string.format("Run back to your body: about %s.", clock(r.body))
        step.note = r.saves >= 60 and string.format("The spirit healer would cost about %s more", clock(r.saves)) or "The spirit healer takes about as long, and costs durability"
    end
    if r.again then step.note = step.note .. ". You died here more than once: wait for a clear moment, or come back later" end
    return step
end

function De.Skip()
    quiet = true
    ns.Fire("WS_REPLAN", "skip")
end

function De.CardLine(step) return step.kind == "corpse" and step.note and ("|cffffd040" .. step.note .. "|r") or nil end

ns.On("PLAYER_DEAD", function()
    quiet = nil
    body = Geo.PlayerPoint()
end)

-- Released (still a ghost) or alive again.
local function changed()
    C_Timer.After(1.5, function()
        if not ns.char or not body then return end
        if ghost() then
            ns.Planner.PlaceDeath(ns.Planner.plan, true)
        elseif not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
            local again = diedHereAgain()
            body = nil
            local head = ns.Learn.head
            if again and head and head.step.kind == "objective" and ns.Stall then ns.Stall.Suggest(head.step.quest) end
            ns.Fire("WS_REPLAN", "manual")
        end
    end)
end
ns.On("PLAYER_ALIVE", changed)
ns.On("PLAYER_UNGHOST", changed)

-- For tests.
function De.SetBody(p) body, quiet = p, nil end

ns.loaded.Death = true

-- Score: XP a quest is worth to this character and the time its objectives take.

local _, ns = ...
if ns.disabled then return end

local Sc = {}
ns.Score = Sc

-- Forever's level-difference penalty, as implemented in Questie's QuestXP module:
-- multiplier clamps to 50%-100% on Forever, then XP rounds to Blizzard's steps.
function Sc.AdjustXP(xp, questLevel, charLevel)
    local mult = 2 * (questLevel - charLevel) + 20
    if mult < 5 then mult = 5 elseif mult > 10 then mult = 10 end
    xp = xp * mult / 10
    if xp <= 100 then xp = 5 * math.floor((xp + 2) / 5)
    elseif xp <= 500 then xp = 10 * math.floor((xp + 5) / 10)
    elseif xp <= 1000 then xp = 25 * math.floor((xp + 12) / 25)
    else xp = 50 * math.floor((xp + 25) / 50) end
    return xp
end

-- Rough curve for quests with no XP data at all, so they are not ignored.
local function guessBaseXP(qLevel)
    return math.max(60 * qLevel, 2.3 * qLevel * qLevel + 15 * qLevel)
end

function Sc.XP(rec, level)
    local S = ns.State
    if level >= (S.maxLevel or 60) then return 0 end
    if rec.observedXp and rec.observedXp[level] then return rec.observedXp[level] end
    local qLevel = rec.xpLevel or rec.level or rec.minLevel or level
    if rec.scales then qLevel = level end
    if qLevel <= 0 then qLevel = level end -- -1 marks scaling quests
    local base = rec.xpBase
    if not base and rec.observedXp then
        -- Back out a base value from an observation at another level.
        for obsLevel, xp in pairs(rec.observedXp) do
            local m = math.max(5, math.min(10, 2 * (qLevel - obsLevel) + 20)) / 10
            base = xp / m
            break
        end
    end
    base = base or guessBaseXP(qLevel)
    return Sc.AdjustXP(base, qLevel, level)
end

-- Follow-up XP this quest unlocks, discounted. One hop is enough to favor chain starters.
function Sc.ChainValue(rec, level)
    local w = ns.profile.chainWeight
    if w <= 0 then return 0 end
    local total = 0
    local seen = {}
    local function add(id)
        if not id or seen[id] or ns.State.completed[id] then return end
        seen[id] = true
        local nextRec = ns.Data.index[id] and ns.Data.Get(id)
        if nextRec and ns.Filter.ModeCheck(nextRec, level) then
            total = total + Sc.XP(nextRec, level)
        end
    end
    add(rec.next)
    for _, id in ipairs(rec.children or {}) do add(id) end
    return total * w
end

local function difficulty(mobLevel, level)
    if not mobLevel then return 1 end
    local diff = mobLevel - level
    if diff > 0 then return 1 + 0.12 * diff end
    return math.max(0.65, 1 + 0.05 * diff)
end

-- Remaining count for an objective, using live quest log data when the quest is active.
local function remaining(rec, i, o)
    local active = ns.State.active[rec.id]
    if not active then return o.need or 1 end
    if active.complete then return 0 end
    local live = active.objectives[i]
    if live and #active.objectives == #rec.objectives then
        if live.finished then return 0 end
        -- The quest is done without it.
        if ns.Util.Usable(live.text) and type(live.text) == "string" and live.text:lower():find("(optional)", 1, true) then return 0 end
        return math.max(0, (live.need or 0) - (live.have or 0))
    end
    -- Objective lists do not line up; scale by overall progress.
    local have, need = 0, 0
    for _, lo in ipairs(active.objectives) do have, need = have + lo.have, need + lo.need end
    if need == 0 then return o.need or 1 end
    return math.ceil((o.need or 1) * (1 - have / need))
end

-- Seconds of work at one objective, excluding travel to it.
function Sc.ObjectiveSeconds(rec, i, o, level)
    local p = ns.profile
    local left = remaining(rec, i, o)
    if left <= 0 then return 0, 0 end
    local pace = ns.Harvester.Pace() or p.secondsPerKill
    local measured = ns.Harvester.ObjectiveSeconds and ns.Harvester.ObjectiveSeconds(rec.id, i)
    if measured then return left * measured, left end
    local secs
    if o.kind == "kill" then
        secs = left * pace * difficulty(o.mobLevel, level)
    elseif o.kind == "item" then
        if o.how == "object" then
            secs = left * p.secondsPerObject * 1.5
        else
            secs = (left / p.defaultDropRate) * pace * difficulty(o.mobLevel, level)
        end
    elseif o.kind == "object" then
        secs = left * p.secondsPerObject
    elseif o.kind == "npc" then
        secs = left * (o.how == "talk" and 15 or p.secondsPerObject)
    else
        secs = 20
    end
    if o.elite then secs = secs * 2 end
    if ns.Learn then secs = secs * ns.Learn.Factor(o.kind) end
    return secs, left
end

-- Total work for a quest, blended with how long it really took on this account.
function Sc.WorkSeconds(rec, level)
    local total = 0
    for i, o in ipairs(rec.objectives) do
        total = total + (Sc.ObjectiveSeconds(rec, i, o, level))
    end
    if rec.observedSecs and not ns.State.active[rec.id] then
        total = 0.5 * total + 0.5 * rec.observedSecs * 0.7
    end
    return total
end

-- XP for killing one mob, Classic formula: more for higher mobs, nothing for grey.
local ZERO_DIFF = { { 7, 5 }, { 9, 6 }, { 11, 7 }, { 15, 8 }, { 19, 9 }, { 29, 11 }, { 39, 12 }, { 44, 13 }, { 49, 14 }, { 54, 15 }, { 59, 16 } }
function Sc.KillXP(mobLevel, level)
    if not mobLevel or mobLevel <= 0 then mobLevel = level end
    local base = level * 5 + 45
    if mobLevel >= level then return base * (1 + 0.05 * math.min(mobLevel - level, 4)) end
    local zd = 17
    for _, r in ipairs(ZERO_DIFF) do if level <= r[1] then zd = r[2] break end end
    local gray = ns.State.GreyLimit and ns.State.GreyLimit(level) or (level - 6)
    if mobLevel <= gray then return 0 end
    return math.max(0, base * (1 - (level - mobLevel) / zd))
end

-- Rested XP left: it doubles kill XP until it runs out, and does nothing for quest XP.
function Sc.Rested()
    local rested = GetXPExhaustion and GetXPExhaustion()
    return ns.Util.Usable(rested) and type(rested) == "number" and rested or 0
end

-- XP from the kills a quest makes you do, with rested XP; the kills; how much of the XP
-- is rested, and how much is not.
function Sc.KillValue(rec, level)
    local kills, xp = 0, 0
    for i, o in ipairs(rec.objectives or {}) do
        if o.kind == "kill" or (o.kind == "item" and o.how ~= "object") then
            local need = o.need or 1
            local active = ns.State.active[rec.id]
            if active and active.objectives[i] and #active.objectives == #rec.objectives then
                local lo = active.objectives[i]
                need = lo.finished and 0 or math.max(0, (lo.need or 0) - (lo.have or 0))
            end
            local n = (o.kind == "item") and need / ns.profile.defaultDropRate or need
            kills = kills + n
            xp = xp + n * Sc.KillXP(o.mobLevel, level)
        end
    end
    local rested = math.min(Sc.Rested(), xp)
    return xp + rested, kills, rested, xp
end

-- Reward upgrade bonus, from what the quest log shows for quests you have.
function Sc.UpgradeFactor(rec)
    if ns.Rewards and ns.Rewards.IsUpgrade(rec.id) then return 1.25 end
    return 1
end

-- Value used to rank quests: quest XP, kill XP (with rested), discounted chain XP,
-- boosted for class quests and gear upgrades, reduced by danger. Also returns
-- { share, xp, kills }: the share of the value that is rested XP, that XP, and the kill XP
-- that uses it up. The planner hands your rested XP out only once with it.
function Sc.Value(rec, level)
    local kill, _, rested, plain = Sc.KillValue(rec, level)
    local v = Sc.XP(rec, level) + kill + Sc.ChainValue(rec, level)
    local rest = { share = rested > 0 and v > 0 and rested / v or 0, xp = rested, kills = plain }
    if rec.classQuest then
        v = v * ns.profile.classQuestBonus
        -- Class chains (totems, forms, pets, stances): pushed to the front, travel
        -- and all, since they unlock abilities and often open only at set levels.
        if ns.profile.classChainFocus and not ns.Planner.trial then v = v * 2 + 1500 end
    end
    v = v * Sc.UpgradeFactor(rec)
    -- The gear you are after, and what leads to it.
    if ns.GearFinder and not ns.Planner.trial and ns.GearFinder.IsGoal(rec.id) then v = v * 2 + 1500 end
    if ns.Danger then v = v * ns.Danger.ValueFactor(rec, level) end
    -- Opted-in holiday quests while their event is on: done first.
    if ns.Holiday and ns.Holiday.Wanted(rec.id) then v = v * 3 + 1500 end
    -- Opted-in Artisan First Aid, Cooking or Fishing quests: worth the trip.
    if ns.Professions and ns.Professions.IsRankUpQuest(rec) then v = v * 5 + 2000 end
    return v, rest
end

ns.loaded.Score = true

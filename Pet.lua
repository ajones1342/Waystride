-- Hunter pet catch-up: when your pet falls behind your level, find a grind spot
-- where the mobs are green to yellow for the pet, and put it at the front of the
-- route until the pet is close to your level again.
--
-- Pet XP follows the Classic rules: a kill gives the pet XP by the pet's level
-- against the mob's, so mobs grey to you still level a low pet.
local addonName, ns = ...
local Pet = {}
ns.Pet = Pet
local U = ns.Util

-- Pet level, XP and how far behind you it is, or nil when there is no hunter pet.
function Pet.Status()
    local S = ns.State
    if S.classFile ~= "HUNTER" then return nil end
    if not (UnitExists and UnitExists("pet")) then return nil end
    if ns.Taming and ns.Taming.TempPet() then return nil end -- given up again soon
    local level = UnitLevel("pet")
    if not U.Usable(level) or type(level) ~= "number" or level <= 0 then return nil end
    local st = { level = level, gap = (S.level or level) - level }
    if GetPetExperience then
        local xp, xpMax = GetPetExperience()
        if U.Usable(xp) and U.Usable(xpMax) and type(xpMax) == "number" and xpMax > 0 then
            st.xp, st.xpMax = xp, xpMax
        end
    end
    local name = UnitName("pet")
    if U.Usable(name) then st.name = name end
    return st
end

-- The status when the pet needs catching up, else nil. Starts at petGapStart
-- levels behind and keeps going until the pet is within petGapStop, so it does
-- not switch on and off at every level.
function Pet.Behind()
    local p = ns.profile
    if not p.petCatchUp or p.petCatchUp == "off" then return nil end
    local st = Pet.Status()
    if not st then return nil end
    local stop = p.petGapStop or 1
    if st.gap <= stop then
        if ns.char then ns.char.petCatching = nil end
        return nil
    end
    if st.gap >= (p.petGapStart or 3) and ns.char then ns.char.petCatching = true end
    if ns.char and ns.char.petCatching then
        st.target = (ns.State.level or st.level) - stop
        return st
    end
    return nil
end

-- Mob levels for the pet grind: green to yellow for the pet (above its grey level,
-- at most two over it), and never grey to you, so every kill gives you XP too.
-- When the pet is so far behind that no level is both, the lowest levels that
-- still give you XP are used, and the third value says they run above the pet's
-- yellow range. Never at or above your own level, and in hardcore kept below you
-- by the safety lead.
function Pet.Band(petLevel)
    local S = ns.State
    local mine = S.GreyLimit(S.level or petLevel) + 1
    local lo = math.max(S.GreyLimit(petLevel) + 1, petLevel - 2, mine, 1)
    -- At least two levels wide, since most mob camps span two levels.
    local hi = math.max(petLevel + 2, lo + 1)
    local stretched = hi > petLevel + 2
    local lead = (ns.GetMode() == "hardcore") and math.max(2, ns.profile.safetyLead or 2) or 1
    hi = math.min(hi, (S.level or hi) - lead)
    if hi < lo then return nil end
    return lo, hi, stretched
end

-- Quest mobs in the route that suit the pet grind: within petQuestLevels levels
-- of the pet's range, still giving you XP and the pet XP, below your level and
-- not elite. Closest in level wins, then nearest. You go there for the quest
-- anyway, so distance only breaks ties.
function Pet.QuestMobSpot(steps, from, lo, hi, petLevel)
    if not steps or not from then return nil end
    local S = ns.State
    local slack = ns.profile.petQuestLevels or 2
    if slack < 0 then return nil end
    local floor = math.max(lo - slack, S.GreyLimit(S.level) + 1, petLevel and (S.GreyLimit(petLevel) + 1) or 1)
    local lead = (ns.GetMode() == "hardcore") and math.max(2, ns.profile.safetyLead or 2) or 1
    local ceiling = math.min(hi + slack, (S.level or hi) - lead)
    local best, bestKey
    for _, st in ipairs(steps) do
        if st.kind == "objective" and st.quest and st.quest > 0 and st.point then
            local rec = ns.Data.Get(st.quest)
            local o = rec and rec.objectives and rec.objectives[st.index]
            local npc = o and ((o.kind == "kill" and o.id) or (o.kind == "item" and o.sourceNpc))
            local info = npc and ns.NpcIndex.info[npc]
            if info and (info.rank or 0) == 0 and info.min and info.max and info.min >= floor and info.max <= ceiling then
                local off = math.max(0, lo - info.min) + math.max(0, info.max - hi)
                local d = st.point.c == from.c and ns.Geo.Distance(from, st.point) or 1e9
                local key = off * 1e10 + d
                if not bestKey or key < bestKey then
                    best = { point = st.point, npc = npc, name = ns.Data.NpcName(npc), min = info.min, max = info.max,
                             quest = st.quest, questName = rec.name }
                    bestKey = key
                end
            end
        end
    end
    return best
end

-- The best place to level the pet, with an estimate of the kills it takes.
-- Quest mobs close by come first; otherwise the best grind spot around.
function Pet.Spot(st, from, steps)
    st = st or Pet.Behind()
    if not st or not from then return nil end
    local lo, hi, stretched = Pet.Band(st.level)
    if not lo then return nil end
    local spot = Pet.QuestMobSpot(steps, from, lo, hi, st.level)
        or ns.Dungeons.GrindSpot(ns.State.level, from, { lo = lo, hi = hi, xpLevel = st.level, radius = 12000 })
    if not spot then return nil end
    local mid = math.floor(((spot.min or lo) + (spot.max or hi)) / 2 + 0.5)
    local perKill = ns.Score.KillXP(mid, st.level)
    spot.lo, spot.hi, spot.perKill, spot.stretched = lo, hi, perKill, stretched
    if st.xpMax and perKill > 0 then
        spot.killsToLevel = math.ceil((st.xpMax - (st.xp or 0)) / perKill)
        -- Later pet levels: assume each needs about what this one does. Pet levels
        -- usually need a little more each time, so this runs low.
        local more = math.max(0, (st.target or st.level + 1) - st.level - 1)
        spot.kills = spot.killsToLevel + math.ceil(st.xpMax / perKill) * more
    end
    return spot
end

-- The route step for a catch-up grind, or nil.
function Pet.Step(from, steps)
    if ns.profile.petCatchUp ~= "first" then return nil end
    local st = Pet.Behind()
    if not st then return nil end
    local okS, spot = U.Try(Pet.Spot, st, from, steps)
    if not okS then ns.ReportError("pet grind spot", spot) return nil end
    if not spot then return nil end
    local pace = (ns.Harvester.Pace and ns.Harvester.Pace()) or ns.profile.secondsPerKill
    local who = st.name or "your pet"
    -- Your own XP from the same kills: the mobs are below you but often not grey.
    local mid = math.floor(((spot.min or 0) + (spot.max or 0)) / 2 + 0.5)
    local playerXP = math.floor((spot.kills or 20) * ns.Score.KillXP(mid, ns.State.level))
    local zone = ns.Geo.AreaName(spot.point.area)
    return {
        quest = -6, kind = "petgrind", point = spot.point, work = (spot.kills or 20) * pace,
        petTarget = st.target, spot = spot, playerXP = playerXP,
        title = string.format("Level your pet to %d", st.target),
        action = string.format("Kill %s (level %d-%d)%s%s with %s", tostring(spot.name), spot.min or 0, spot.max or 0,
            spot.questName and (" for " .. spot.questName) or "", zone and (" in " .. zone) or "", who),
    }
end

-- Objective lines for the step card.
function Pet.Objectives(step)
    local st = Pet.Status()
    if not st then return { { text = "Call your pet", done = false } } end
    local out = {}
    out[1] = { text = "Pet level", have = st.level, need = step.petTarget or st.level, done = st.level >= (step.petTarget or 0) }
    if st.xpMax then
        local pct = math.floor((st.xp or 0) / st.xpMax * 100)
        local line = string.format("Pet XP %d%%", pct)
        if step.spot and step.spot.perKill and step.spot.perKill > 0 then
            line = line .. string.format(", about %d kills to level %d",
                math.ceil((st.xpMax - (st.xp or 0)) / step.spot.perKill), st.level + 1)
        end
        out[2] = { text = line, current = true }
    end
    if step.work and step.work > 0 then
        local mins = math.ceil(step.work / 60)
        local t = mins >= 60 and string.format("%dh%02dm", mins / 60, mins % 60) or (mins .. "m")
        local extra = (step.playerXP or 0) > 0 and string.format(", +%dk xp for you", math.floor(step.playerXP / 1000 + 0.5)) or ""
        out[#out + 1] = { text = string.format("About %s to level %d%s", t, step.petTarget or st.level, extra), preview = true }
    end
    return out
end

-- A short line for the card when the pet is behind but not being routed.
function Pet.InfoLine()
    local st = Pet.Status()
    if not st or st.gap < (ns.profile.petGapStart or 3) then return nil end
    return string.format("|cffffa040Pet %d levels behind|r (/ws pet)", st.gap)
end

-- Replan when the pet's catch-up state changes; refresh the card on pet XP.
local lastBehind
local function check()
    local b = Pet.Behind() ~= nil
    if b ~= lastBehind then
        lastBehind = b
        ns.Fire("WS_REPLAN", "pet")
    elseif ns.UI and ns.UI.Refresh then
        ns.UI.Refresh()
    end
end
ns.On("UNIT_PET", function(unit) if unit == "player" then check() end end)
-- A pet level-up moves its green to yellow range, so the spot is picked again.
ns.On("UNIT_LEVEL", function(unit)
    if unit ~= "pet" then return end
    lastBehind = Pet.Behind() ~= nil
    ns.Fire("WS_REPLAN", "pet")
end)
ns.On("UNIT_PET_EXPERIENCE", function() if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end end)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(1, check) end)

ns.loaded.Pet = true

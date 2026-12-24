-- Professions: what to learn, when to train, and where.
--
-- Reads skills from C_SkillInfo (Forever) or the Classic skill line API.
-- Recommends two primaries and the three secondaries (First Aid, Cooking,
-- Fishing) for this character's class, mode and level, notes which crafting
-- professions still owe Legacy Points, and adds a trainer stop to the route when
-- a skill is close to its rank cap and you are high enough level for the next
-- rank (Classic ranks: Journeyman at 10, Expert at 20, Artisan at 35).

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local Pr = {}
ns.Professions = Pr

Pr.SKILLS = {
    [171] = { name = "Alchemy", kind = "craft", noun = "Alchemist" },
    [164] = { name = "Blacksmithing", kind = "craft", noun = "Blacksmith" },
    [333] = { name = "Enchanting", kind = "craft", noun = "Enchanter" },
    [202] = { name = "Engineering", kind = "craft", noun = "Engineer" },
    [165] = { name = "Leatherworking", kind = "craft", noun = "Leatherworker" },
    [197] = { name = "Tailoring", kind = "craft", noun = "Tailor" },
    [182] = { name = "Herbalism", kind = "gather", noun = "Herbalism" },
    [186] = { name = "Mining", kind = "gather", noun = "Mining" },
    [393] = { name = "Skinning", kind = "gather", noun = "Skinning" },
    [129] = { name = "First Aid", kind = "secondary", noun = "First Aid" },
    [185] = { name = "Cooking", kind = "secondary", noun = "Cooking" },
    [356] = { name = "Fishing", kind = "secondary", noun = "Fishing" },
}
local BY_NAME = {}
for id, s in pairs(Pr.SKILLS) do BY_NAME[s.name] = id end

-- Classic rank ladder: cap you reach, the next rank, its level requirement.
local RANKS = {
    { cap = 75, next = "Journeyman", nextCap = 150, level = 10, tier = 2 },
    { cap = 150, next = "Expert", nextCap = 225, level = 20, tier = 3 },
    { cap = 225, next = "Artisan", nextCap = 300, level = 35, tier = 4 },
}

-- { [skillId] = { name, kind, rank, max } }
function Pr.Known()
    local out = {}
    local C = C_SkillInfo
    local n = (C and C.GetNumSkillLines and C.GetNumSkillLines()) or (GetNumSkillLines and GetNumSkillLines()) or 0
    for i = 1, n do
        local name, isHeader, rank, max, id
        if C and C.GetSkillLineInfo then
            local line = C.GetSkillLineInfo(i)
            if line then
                name, isHeader, rank, id = line.name, line.isHeader, line.rank, line.skillID
                max = line.maxRank or line.skillMaxRank
            end
        else
            local _, _, _, r, _, _, m
            name, isHeader, _, r, _, _, m = GetSkillLineInfo(i)
            rank, max = r, m
        end
        id = id or BY_NAME[name]
        if not isHeader and id and Pr.SKILLS[id] then
            out[id] = { name = Pr.SKILLS[id].name, kind = Pr.SKILLS[id].kind, rank = rank or 0, max = max or 75 }
        end
    end
    return out
end

local function count(known, kind)
    local n = 0
    for _, k in pairs(known) do if k.kind == kind or (kind == "primary" and k.kind ~= "secondary") then n = n + 1 end end
    return n
end

-- Crafting professions whose Legacy challenges are not all done yet.
local function legacyCrafts()
    local out = {}
    if not ns.Legacy then return out end
    for _, c in ipairs(ns.Legacy.Challenges()) do
        if c.category == "tradeskill" and not c.completed and c.detail then out[c.detail] = true end
    end
    return out
end

local SYNERGY = {
    WARRIOR = { "Mining", "Blacksmithing" }, PALADIN = { "Mining", "Blacksmithing" },
    HUNTER = { "Skinning", "Leatherworking" }, ROGUE = { "Skinning", "Leatherworking" },
    DRUID = { "Skinning", "Leatherworking" }, SHAMAN = { "Skinning", "Leatherworking" },
    MAGE = { "Tailoring", "Enchanting" }, PRIEST = { "Tailoring", "Enchanting" }, WARLOCK = { "Tailoring", "Enchanting" },
}
local CLOTH = { MAGE = true, PRIEST = true, WARLOCK = true }

-- Recommendations: { primaries = { {name, why} x2 }, secondaries = { {name, why} }, legacy = {names} }
function Pr.Recommend()
    local S = ns.State
    local level = S.level or 1
    local hardcore = ns.GetMode() == "hardcore"
    local known = Pr.Known()
    local rec = { primaries = {}, secondaries = {}, legacy = {} }
    local pair, why
    if hardcore then
        pair = { "Herbalism", "Alchemy" }
        why = "healing potions, Free Action and Swiftness potions are the best hardcore insurance"
    elseif level < (S.maxLevel or 60) then
        pair = CLOTH[S.classFile] and { "Herbalism", "Mining" } or { "Skinning", "Mining" }
        why = "two gathering professions pay for training, mounts and gear while you level, and need no crafting time"
    else
        pair = SYNERGY[S.classFile] or { "Mining", "Engineering" }
        why = "crafts gear and items your class uses at level 60"
    end
    for _, name in ipairs(pair) do rec.primaries[#rec.primaries + 1] = { name = name, why = why } end
    if not hardcore and level < (S.maxLevel or 60) then
        local syn = SYNERGY[S.classFile]
        if syn then rec.alternative = { syn[1], syn[2] } end
    end
    rec.secondaries = {
        { name = "First Aid", why = hardcore and "essential: bandages heal between pulls and save lives" or "bandages cut downtime between fights" },
        { name = "Cooking", why = "stat food from what you kill; pairs with Gourmand in the Legacy tree" },
        { name = "Fishing", why = "optional: raw fish for Cooking, and Luremaster in the Legacy tree" },
    }
    for name in pairs(legacyCrafts()) do rec.legacy[#rec.legacy + 1] = name end
    table.sort(rec.legacy)
    rec.known = known
    rec.primaryCount = count(known, "primary")
    return rec
end

-- Training due: { {skillId, name, rank, max, next, level, ok} } for skills near their cap.
function Pr.TrainingDue()
    local level = ns.State.level or 1
    local due = {}
    for id, k in pairs(Pr.Known()) do
        for _, r in ipairs(RANKS) do
            if k.max == r.cap and k.rank >= r.cap - 10 then
                due[#due + 1] = { id = id, name = k.name, kind = k.kind, rank = k.rank, max = k.max,
                                  next = r.next, nextCap = r.nextCap, level = r.level, tier = r.tier,
                                  ok = level >= r.level,
                                  -- Expert and Artisan First Aid, Cooking and Fishing come from a book or quest.
                                  special = k.kind == "secondary" and r.tier >= 3 }
            end
        end
    end
    return due
end

-- Does this NPC train the profession at the needed tier?
function Pr.TrainerMatch(skillId, tier)
    local s = Pr.SKILLS[skillId]
    return function(rec)
        local sub = rec.sub
        if not sub then return false end
        if sub:find("Master ") or sub:find("Supplies") or sub:find("Supplier") then return false end
        if s.kind ~= "craft" then
            return sub:find(s.noun .. " Trainer", 1, true) ~= nil and not sub:find("Junior", 1, true)
        end
        if not (sub:find(s.noun, 1, true) or sub:find(s.name, 1, true)) then return false end
        local t = sub:find("^Artisan") and 4 or (sub:find("^Expert") and 3 or 2)
        return t >= (tier or 2)
    end
end

-- Route stops: train a rank that is due, and learn missing secondaries (setting).
function Pr.Stops(from, level)
    local stops = {}
    if not ns.NpcIndex.ready or not from then return stops end
    local faction = ns.State.faction
    if ns.profile.professionStops then
        for _, d in ipairs(Pr.TrainingDue()) do
            if d.ok and not d.special then
                local svc = ns.NpcIndex.NearestService(from, "TRAINER", level, faction, Pr.TrainerMatch(d.id, d.tier))
                if svc then
                    stops[#stops + 1] = { quest = -20 - d.id, kind = "train", point = svc.point, work = 30, skill = d.id, oldMax = d.max,
                        title = d.name .. " training", action = string.format("Train %s %s (%d/%d) with %s",
                            d.next, d.name, d.rank, d.max, tostring(svc.name)) }
                end
            end
        end
    end
    for _, s in ipairs(Pr.RankUpStops(from, level)) do stops[#stops + 1] = s end
    if ns.profile.learnSecondaries and level >= 5 then
        local known = Pr.Known()
        for _, id in ipairs({ 129, 185 }) do
            if not known[id] then
                local svc = ns.NpcIndex.NearestService(from, "TRAINER", level, faction, Pr.TrainerMatch(id, 2))
                if svc then
                    stops[#stops + 1] = { quest = -20 - id, kind = "train", point = svc.point, work = 20, skill = id,
                        title = "Learn " .. Pr.SKILLS[id].name, action = "Learn " .. Pr.SKILLS[id].name .. " from " .. tostring(svc.name) }
                end
            end
        end
    end
    return stops
end

-- Secondary rank-ups (opt-in): Expert First Aid, Cooking and Fishing come from a
-- book sold by one vendor per faction, usable at skill 125 from level 20. The
-- vendors come from the quest data's vendor lists. Artisan comes from a quest at
-- skill 225 and level 35; those quests get a boost in Score instead.
Pr.EXPERT_BOOKS = { [129] = 16084, [185] = 16072, [356] = 16083 }
Pr.EXPERT_SKILL, Pr.EXPERT_LEVEL = 125, 20

function Pr.RankUpStops(from, level)
    local stops = {}
    if not ns.profile.secondaryRankUps or not ns.NpcIndex.ready or not from then return stops end
    local NI, faction = ns.NpcIndex, ns.State.faction
    for id, k in pairs(Pr.Known()) do
        local book = Pr.EXPERT_BOOKS[id]
        if book and k.max == 150 and k.rank >= Pr.EXPERT_SKILL and level >= Pr.EXPERT_LEVEL then
            local okV, vendors = pcall(ns.LibQuestieDB.Item.vendors, book)
            local best, bestT
            for _, npc in ipairs(okV and vendors or {}) do
                local info = NI.info[npc]
                if info and NI.FriendlyTo(info.friendly, faction) and info.zone then
                    local p = NI.Points(npc, info.zone, 2)[1]
                    if p and p.c == from.c or (p and not bestT) then
                        local t = ns.Geo.TravelTime(from, p, level)
                        if not bestT or t < bestT then best, bestT = { point = ns.Geo.Copy(p), npc = npc }, t end
                    end
                end
            end
            if best then
                local who = ns.Data.NpcName(best.npc)
                best.point.name, best.point.npc, best.point.who = who, best.npc, "npc"
                local bookName = ns.LibQuestieDB.Item.name(book) or "the Expert book"
                stops[#stops + 1] = { quest = -40 - id, kind = "train", point = best.point, work = 30, skill = id, oldMax = 150,
                    rankUp = true, title = "Expert " .. k.name,
                    action = string.format("Buy %s from %s and read it (%s %d/150, opens up to 225)", bookName, tostring(who), k.name, k.rank) }
            end
        end
    end
    return stops
end

-- Artisan rank-up quests: skill 225 in a secondary whose cap is still 225.
function Pr.IsRankUpQuest(rec)
    if not ns.profile.secondaryRankUps or not rec or not rec.skill then return false end
    local id, need = rec.skill[1], rec.skill[2]
    if not ns.Filter.SECONDARY[id] or need ~= 225 then return false end
    local k = Pr.Known()[id]
    return k ~= nil and k.max == 225
end

-- A profession stop is done when the skill moved past the old cap or is learned.
function Pr.StopDone(step)
    local k = Pr.Known()[step.skill]
    if not k then return false end
    if step.title:find("^Learn") then return true end
    return k.max > (step.oldMax or k.max - 1) or k.max >= 300
end

ns.On("SKILL_LINES_CHANGED", function() ns.Fire("WS_PROGRESS") end)

ns.loaded.Professions = true

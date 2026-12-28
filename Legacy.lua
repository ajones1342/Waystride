-- Legacy: perk recommendations and an unlock guide for Forever's Legacy system.
--
-- Legacy challenges are achievements. The client marks the ones that award
-- Legacy Points through C_Traits.GetTraitCurrencyForAchievement with the Legacy
-- Points currency (4225), the same way Legacy Forever (cjber, GPL-3.0) reads
-- them. Progress is read live each time; nothing is guessed.
--
-- The perk trees are not exposed in a form we can read reliably, so the perk
-- data below is from the published Forever guides (warcraft.wiki.gg, Icy Veins,
-- Bloxodes, December 2026). Each tree has an unconfirmed tier-4 capstone, which
-- is left out. Values may change with patches; check the in-game panel.
--
-- PvP is left out of recommendations and the guide unless "Include PvP" is on.

local _, ns = ...
if ns.disabled then return end

local L = {}
ns.Legacy = L

local LEGACY_POINTS = 4225
L.CAP = 16 -- points each character can spend at launch

-- Perk data. req: points already in the tree; pre: {perk, ranks}.
-- tags: what the perk helps with, used for weighting and the PvP rule.
L.trees = {
    { key = "adventure", name = "Adventure", perks = {
        { key = "wellRested", name = "Well Rested", tier = 1, ranks = 5, req = 0,
          effect = "+4% rested XP rate and cap per rank", tags = { "leveling" } },
        { key = "thrill", name = "Thrill of Adventure", tier = 1, ranks = 5, req = 0,
          effect = "Killing blows restore 1% health and mana per rank over 10s (not in instances or battlegrounds)", tags = { "leveling", "sustain" } },
        { key = "highAlert", name = "High Alert", tier = 2, ranks = 2, req = 5,
          effect = "Detect stealth as if 1 level higher per rank (not in battlegrounds)", tags = { "safety" } },
        { key = "talented", name = "Talented", tier = 2, ranks = 5, req = 5, pre = { "wellRested", 5 },
          effect = "Talent points start at level 9, down to level 5 at rank 5", tags = { "newalt" } },
        { key = "fieldGuide", name = "Field Guide", tier = 2, ranks = 3, req = 5,
          effect = "Camp feature cooldowns 8% shorter, 25% at rank 3", tags = { "camping" } },
        { key = "fieldMedicine", name = "Field Medicine", tier = 2, ranks = 2, req = 5,
          effect = "Recently Bandaged 5s shorter per rank (not in instances or battlegrounds)", tags = { "sustain" } },
        { key = "frequentFlier", name = "Frequent Flier", tier = 3, ranks = 1, req = 10, pre = { "fieldGuide", 3 },
          effect = "Flight paths cost half and fly 20% faster", tags = { "travel", "gold" } },
    } },
    { key = "resourcefulness", name = "Resourcefulness", perks = {
        { key = "gourmand", name = "Gourmand", tier = 1, ranks = 3, req = 0,
          effect = "Food buffs last 33% longer per rank", tags = { "buffs" } },
        { key = "quickDead", name = "The Quick and the Dead", tier = 1, ranks = 2, req = 0,
          effect = "+5% speed while dead per rank; free helpful spells after resurrecting", tags = { "death" } },
        { key = "reinforce", name = "Reinforce", tier = 1, ranks = 5, req = 0,
          effect = "8% less durability loss on death per rank", tags = { "death", "gold" } },
        { key = "greatHonor", name = "For Great Honor", tier = 2, ranks = 5, req = 5,
          effect = "+2% honor per rank", tags = { "pvp" } },
        { key = "permanence", name = "Permanence", tier = 2, ranks = 2, req = 5, pre = { "gourmand", 3 },
          effect = "Long party buffs and camp rest last 50% longer per rank", tags = { "buffs" } },
        { key = "diplomat", name = "Diplomat", tier = 2, ranks = 5, req = 5,
          effect = "+2% reputation per rank", tags = { "reputation" } },
        { key = "reagentEconomy", name = "Reagent Economy", tier = 3, ranks = 1, req = 10, pre = { "quickDead", 2 },
          effect = "Class abilities need no vendor reagents; tier 1 camp features need no materials", tags = { "reagents", "gold" } },
    } },
    { key = "professions", name = "Professions", perks = {
        { key = "overtime", name = "Working Overtime", tier = 1, ranks = 5, req = 0,
          effect = "+4% chance per rank for an extra skill point", tags = { "professions" } },
        { key = "harvest", name = "Bountiful Harvest", tier = 1, ranks = 5, req = 0,
          effect = "+20% scarce materials from Mining, Herbalism and Skinning per rank", tags = { "gathering", "gold" } },
        { key = "bartering", name = "Bartering", tier = 2, ranks = 2, req = 5,
          effect = "Vendor prices 5% lower per rank (not training or repairs)", tags = { "gold" } },
        { key = "performance", name = "Performance Bonus", tier = 2, ranks = 3, req = 5, pre = { "harvest", 5 },
          effect = "5% chance per rank to double Merchant Favor from crate turn-ins", tags = { "crates" } },
        { key = "masterChef", name = "Master Chef", tier = 3, ranks = 5, req = 10,
          effect = "+10% chance per rank for an extra cooking result", tags = { "cooking" } },
        { key = "study", name = "Dedicated Study", tier = 3, ranks = 1, req = 10, pre = { "bartering", 2 },
          effect = "Daily +1 skill to your lowest profession", tags = { "professions" } },
        { key = "luremaster", name = "Luremaster", tier = 3, ranks = 2, req = 10,
          effect = "25% chance per rank for an extra fish with a lure", tags = { "fishing" } },
    } },
}

local REAGENT_CLASSES = { MAGE = true, PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true, ROGUE = true, WARLOCK = true }

-- Points per rank for this character. Profile comes from mode, level, professions.
local function weights()
    local S = ns.State
    local level = S.level or 1
    local hardcore = ns.GetMode() == "hardcore"
    local leveling = level < (S.maxLevel or 60)
    local pvp = ns.profile.pvpContent
    local herb, mine = ns.Gather and ns.Gather.Skills()
    local gatherer = (herb or mine) and true or false
    local w = {
        wellRested = leveling and 6 or 0.3,
        thrill = hardcore and 8 or (leveling and 5 or 1.5),
        highAlert = hardcore and 4 or 1,
        talented = (level < 10) and 6 or 0,
        fieldGuide = 1.5,
        fieldMedicine = hardcore and 4 or 2,
        frequentFlier = 12,
        gourmand = leveling and 1.5 or 3,
        quickDead = hardcore and 0 or 1.2,
        reinforce = hardcore and 0 or (leveling and 1.5 or 2),
        greatHonor = pvp and 5 or 0,
        permanence = hardcore and 2 or 1.5,
        diplomat = leveling and 0.8 or 3,
        reagentEconomy = REAGENT_CLASSES[S.classFile] and 4 or 0.5,
        overtime = 1.5,
        harvest = gatherer and 3 or 0.3,
        bartering = 2,
        performance = 0.8,
        masterChef = 0.8,
        study = 2,
        luremaster = 0.5,
    }
    if pvp then w.highAlert = math.max(w.highAlert, 4) end
    local why = leveling and (hardcore and "hardcore leveling" or "leveling") or (hardcore and "hardcore, level 60" or "level 60")
    if gatherer then why = why .. ", gathering" end
    if pvp then why = why .. ", PvP" end
    return w, why
end

-- Exact build. For each tree, every combination of ranks is checked (at most a
-- few tens of thousands) against the gates: a perk needs its prerequisite and
-- the stated number of other points already in the same tree. That gives the
-- best value for each number of points in each tree; the three trees are then
-- combined for the best split of the cap.
local function bestPerTree(tree, w, cap)
    local perks = tree.perks
    local n = #perks
    local best = {}   -- best[k] = { value, ranks = {..} }
    local ranks = {}
    local function allowed(p)
        if p.tags[1] == "pvp" and not ns.profile.pvpContent then return false end
        return (w[p.key] or 0) > 0
    end
    local function valid()
        local byKey, belowTier = {}, {}
        for i, p in ipairs(perks) do byKey[p.key] = ranks[i] end
        for i, p in ipairs(perks) do
            if ranks[i] > 0 then
                if p.pre and (byKey[p.pre[1]] or 0) < p.pre[2] then return false end
                -- "N points in tree": every other point already spent in this tree counts.
                local others = 0
                for j = 1, #perks do if j ~= i then others = others + ranks[j] end end
                if others < p.req then return false end
            end
        end
        return true
    end
    local function walk(i, spent, value)
        if spent > cap then return end
        if i > n then
            if valid() and (not best[spent] or value > best[spent].value) then
                local copy = {}
                for j = 1, n do copy[j] = ranks[j] end
                best[spent] = { value = value, ranks = copy }
            end
            return
        end
        local p = perks[i]
        local top = allowed(p) and p.ranks or 0
        -- Zero-weight perks can still be needed as filler for a gate.
        if top == 0 and not (p.tags[1] == "pvp" and not ns.profile.pvpContent) then top = p.ranks end
        for r = 0, top do
            ranks[i] = r
            walk(i + 1, spent + r, value + r * (allowed(p) and (w[p.key] or 0) or 0))
        end
        ranks[i] = 0
    end
    walk(1, 0, 0)
    return best
end

function L.Recommend(cap)
    cap = cap or L.CAP
    local w, why = weights()
    local per = {}
    for t, tree in ipairs(L.trees) do per[t] = bestPerTree(tree, w, cap) end
    -- Combine trees: best total value for the cap, preferring fewer points on ties.
    local bestValue, bestSplit = -1, nil
    for a = 0, cap do
        local A = per[1][a]
        if A then
            for b = 0, cap - a do
                local B = per[2][b]
                if B then
                    for c = 0, cap - a - b do
                        local C = per[3][c]
                        if C then
                            local v = A.value + B.value + C.value
                            if v > bestValue + 1e-9 or (math.abs(v - bestValue) < 1e-9 and a + b + c > 0 and bestSplit and a + b + c < bestSplit.n) then
                                bestValue, bestSplit = v, { a, b, c, n = a + b + c }
                            end
                        end
                    end
                end
            end
        end
    end
    local lines, spent, inTree = {}, 0, {}
    if bestSplit then
        for t, tree in ipairs(L.trees) do
            local choice = per[t][bestSplit[t]]
            inTree[tree.key] = bestSplit[t]
            for i, p in ipairs(tree.perks) do
                p.tree = tree.key
                if choice.ranks[i] > 0 then
                    lines[#lines + 1] = { perk = p, ranks = choice.ranks[i], value = choice.ranks[i] * (w[p.key] or 0) }
                    spent = spent + choice.ranks[i]
                end
            end
        end
    end
    -- Buying order: lower tiers first, most valuable first within a tier.
    table.sort(lines, function(x, y)
        if x.perk.tier ~= y.perk.tier then return x.perk.tier < y.perk.tier end
        return x.value > y.value
    end)
    return lines, spent, why, inTree
end

-- Live progress -------------------------------------------------------------------

local CLASS_NAMES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local PROFESSIONS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }
local PVP_WORDS = { "honor", "rank ", "exalted", "battleground", "warsong", "arathi", "alterac", "darkspear",
                    "field of honor", "stormpike", "frostwolf", "silverwing", "defilers", "arathor", "outriders" }

local function categorize(name, desc)
    local t = ((name or "") .. " " .. (desc or "")):lower()
    for _, c in ipairs(CLASS_NAMES) do if t:find(c:lower(), 1, true) then return "class", c end end
    for _, p in ipairs(PROFESSIONS) do if t:find(p:lower(), 1, true) then return "tradeskill", p end end
    if t:find("spelunker") then return "dungeon" end
    if t:find("conqueror") or t:find("onyxia") or t:find("hyjal") or t:find("barrow deeps") then return "raid" end
    for _, wd in ipairs(PVP_WORDS) do if t:find(wd, 1, true) then return "pvp" end end
    if t:find("valthalak") or t:find("explore") then return "adventure" end
    return "other"
end
L.categorize = categorize

-- Every Legacy challenge the client lists: { id, name, desc, points, completed, category, detail, criteria }
function L.Challenges()
    local out = {}
    if not (GetCategoryList and GetCategoryNumAchievements and GetAchievementInfo) then return out end
    local traits = C_Traits and C_Traits.GetTraitCurrencyForAchievement
    if not traits then return out end
    for _, cat in ipairs(GetCategoryList() or {}) do
        for i = 1, GetCategoryNumAchievements(cat) or 0 do
            local id, name, _, completed, _, _, _, desc = GetAchievementInfo(cat, i)
            if id then
                local ok, points = pcall(traits, LEGACY_POINTS, id)
                if ok and points and points > 0 then
                    local category, detail = categorize(name, desc)
                    local c = { id = id, name = name, desc = desc, points = points, completed = completed and true or false,
                                category = category, detail = detail, criteria = {} }
                    local n = GetAchievementNumCriteria and GetAchievementNumCriteria(id) or 0
                    for k = 1, n do
                        local text, _, done, quantity, required = GetAchievementCriteriaInfo(id, k)
                        c.criteria[#c.criteria + 1] = { text = text, done = done and true or false, have = quantity, need = required }
                    end
                    out[#out + 1] = c
                end
            end
        end
    end
    return out
end

function L.Points()
    local earned, total = 0, 0
    for _, c in ipairs(L.Challenges()) do
        total = total + c.points
        if c.completed then earned = earned + c.points end
    end
    return earned, total
end

-- Unlock guide: the challenges this character is best placed to finish next, with
-- how. PvP challenges are left out unless PvP is on.
function L.Guide()
    local S = ns.State
    local level = S.level or 1
    local items = {}
    local challenges = L.Challenges()
    local thisClass = S.classFile and (S.classFile:sub(1, 1) .. S.classFile:sub(2):lower())
    for _, c in ipairs(challenges) do
        if not c.completed and (c.category ~= "pvp" or ns.profile.pvpContent) then
            local item = { c = c, how = nil, priority = 50 }
            if c.category == "class" then
                local target = tonumber((c.desc or ""):match("(%d+)")) or tonumber((c.name or ""):match("(%d+)"))
                if c.detail == thisClass then
                    item.priority = 10
                    item.how = target and string.format("Level this %s to %d (%d levels to go). Waystride's route gets you there.",
                        c.detail, target, math.max(0, target - level)) or ("Keep leveling this " .. c.detail .. ".")
                else
                    item.priority = 60
                    item.how = "Level a " .. tostring(c.detail) .. " alt" .. (target and (" to " .. target) or "") .. "."
                end
            elseif c.category == "dungeon" then
                local left = {}
                for _, cr in ipairs(c.criteria) do if not cr.done then left[#left + 1] = cr.text end end
                item.priority = 20
                item.how = #left > 0 and ("Final bosses still needed: " .. table.concat(left, ", ") .. ". See the Dungeons tab.")
                    or "Kill each dungeon's final boss in this band."
            elseif c.category == "adventure" then
                local left = 0
                for _, cr in ipairs(c.criteria) do if not cr.done then left = left + 1 end end
                item.priority = (c.name or ""):lower():find("explore") and 30 or 70
                item.how = left > 0 and string.format("%d parts left. Undiscovered areas along your route count.", left) or c.desc
            elseif c.category == "tradeskill" then
                item.priority = 40
                item.how = "Raise " .. tostring(c.detail) .. " on any character" .. ((c.desc and c.desc ~= "") and (": " .. c.desc) or ".")
            elseif c.category == "raid" then
                item.priority = level >= 60 and 35 or 90
                item.how = level >= 60 and (c.desc or "") or "Available at level 60."
            elseif c.category == "pvp" then
                item.priority = 80
                item.how = c.desc
            else
                item.how = c.desc
            end
            items[#items + 1] = item
        end
    end
    table.sort(items, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return (a.c.name or "") < (b.c.name or "")
    end)
    return items
end

-- Dungeons that still count toward a Spelunker challenge: name -> challenge name.
function L.DungeonCredits()
    local out = {}
    for _, c in ipairs(L.Challenges()) do
        if c.category == "dungeon" and not c.completed then
            for _, cr in ipairs(c.criteria) do
                if not cr.done and cr.text then out[cr.text:lower()] = c.name end
            end
        end
    end
    return out
end

function L.CountsFor(dungeonName, credits)
    credits = credits or L.DungeonCredits()
    local n = (dungeonName or ""):lower()
    for text, challenge in pairs(credits) do
        if text:find(n, 1, true) or n:find(text, 1, true) then return challenge end
    end
    return nil
end

-- Legacy Forever's public API, when installed: unfinished objectives near you.
function L.ForeverAPI()
    local lf = rawget(_G, "LegacyForever")
    local api = lf and lf.API
    if type(api) == "table" and (api.version == 1 or api.version == 2) then return api end
    return nil
end

-- Exploration and other placed objectives in your current zone, as route stops.
function L.NearbyStops(level)
    local api = L.ForeverAPI()
    if not api or type(api.Targets) ~= "function" or not ns.profile.legacyDetours then return {} end
    local ok, targets = pcall(api.Targets, nil, 5)
    if not ok or type(targets) ~= "table" then return {} end
    local stops = {}
    for i, t in ipairs(targets) do
        local place = t.place
        local isPvp = categorize(t.achievementName, t.text) == "pvp"
        -- Only exploration makes a cheap detour; kills, quests and instances do not.
        if t.kind == "explore" and (not isPvp or ns.profile.pvpContent) then
            -- Our own points: some of the published ones lie outside the area they stand for.
            local map, a = ns.Explore.ByTarget(t.key)
            local p
            if a then
                -- Uncovered on this character already: going there again credits nothing.
                if not ns.Explore.IsExplored(map, a[1]) and not ns.Explore.LeftOut(map, a[1]) then
                    p = ns.Geo.FromUiMap(map, a[2] * 100, a[3] * 100)
                end
            elseif place and place.map then
                p = ns.Geo.FromUiMap(place.map, place.x * 100, place.y * 100)
            end
            if p then
                local stop = { quest = -10 - i, kind = "legacy", point = p, work = 10, key = t.key,
                    title = "Legacy: " .. tostring(t.achievementName or "challenge"),
                    action = tostring(t.text or "Objective") }
                if a then
                    ns.Explore.Prepare(stop, map, { key = a[1], name = a[5] ~= "" and a[5] or nil,
                        achievement = a[4], criteria = a[6], spares = a[7] })
                end
                stops[#stops + 1] = stop
            end
        end
    end
    return stops
end

ns.loaded.Legacy = true

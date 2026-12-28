-- Danger: how risky a quest is for this character, 0 (safe) to 100 (deadly).
--
-- It adds up what is known:
--   mob level above yours, elite objectives, how packed the objective mobs are,
--   elites standing near the objective, quest types that kill people (escorts,
--   ambushes, waves, timed defenses), and what this account has lived through:
--   near-deaths and deaths recorded by the harvester on that quest or nearby.
-- The planner trades XP per minute against danger using the safety setting for
-- the current mode. Hardcore also refuses quests above a danger ceiling.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local DG = {}
ns.Danger = DG

local KILLER_WORDS = { "escort", "protect", "defend", "survive", "ambush", "waves", "hold off", "hold the",
                       "guard ", "keep .- alive", "until .- arrive" }
local PACK_RADIUS = 35     -- yards: mobs this close to the objective center count as a pack
local ELITE_RADIUS = 70    -- yards: elites this close to the objective are a threat
local SPOT_RADIUS = 60     -- yards: recorded near-deaths this close count

local cache = {}

function DG.Invalidate() wipe(cache) end

local function textOf(rec)
    local parts = { (rec.name or ""):lower() }
    for _, o in ipairs(rec.objectives or {}) do parts[#parts + 1] = (o.text or ""):lower() end
    return table.concat(parts, " | ")
end

-- Is this one of the quest types that kill careful players?
function DG.IsKillerType(rec)
    local t = textOf(rec)
    for _, w in ipairs(KILLER_WORDS) do
        if t:find(w) then return w:gsub("%.%-", "..."):gsub(" $", "") end
    end
    return nil
end

local function packSize(o)
    if not o.point or not o.id or o.kind == "object" then return 0 end
    local npc = o.kind == "kill" and o.id or o.sourceNpc
    if not npc then return 0 end
    local pts = ns.NpcIndex.Points(npc, o.point.area, 60)
    local n = 0
    for _, p in ipairs(pts) do
        if Geo.Distance(p, o.point) <= PACK_RADIUS then n = n + 1 end
    end
    -- Points are sampled from big lists; scale back up.
    if pts.total and #pts > 0 then n = n * (pts.total / #pts) end
    return n
end

local function elitesNear(point, level)
    if not point or not point.area or not ns.NpcIndex.ready then return 0, nil end
    local z = ns.NpcIndex.byZone[point.area]
    if not z then return 0, nil end
    local count, name = 0, nil
    for _, id in ipairs(z.elite) do
        local info = ns.NpcIndex.info[id]
        if info.max >= level - 2 then
            for _, p in ipairs(ns.NpcIndex.Points(id, point.area, 10)) do
                if Geo.Distance(p, point) <= ELITE_RADIUS then
                    count = count + 1
                    name = name or ns.Data.NpcName(id)
                    break
                end
            end
        end
    end
    return count, name
end

local function incidentsNear(point)
    if not point then return 0 end
    local n = 0
    for _, s in ipairs(ns.harvest.dangerSpots or {}) do
        if s.map == point.map then
            local p = Geo.FromUiMap(s.map, s.mx, s.my)
            if p and Geo.Distance(p, point) <= SPOT_RADIUS then n = n + (s.death and 2 or 1) end
        end
    end
    return n
end

-- Returns score (0-100) and a list of reasons in plain words.
function DG.Score(rec, level)
    if not rec then return 0, {} end
    level = level or ns.State.level
    local key = rec.id .. ":" .. level
    local c = cache[key]
    if c then return c[1], c[2] end

    local score, why = 0, {}
    local function add(points, reason)
        if points > 0 then
            score = score + points
            why[#why + 1] = reason
        end
    end

    local qLevel = rec.level or rec.minLevel or level
    if rec.scales then qLevel = level end
    if qLevel > level then add((qLevel - level) * 8, "quest is level " .. qLevel) end

    -- Friendly NPCs you talk to (the Great Bear Spirit is level 60) are no danger.
    local function friendly(o)
        local npc = ((o.kind == "kill" or o.kind == "npc") and o.id) or o.sourceNpc
        local info = npc and ns.NpcIndex.info[npc]
        return info and info.friendly and info.friendly ~= "" or false
    end
    local topMob
    for _, o in ipairs(rec.objectives or {}) do
        if o.mobLevel and not friendly(o) and (not topMob or o.mobLevel > topMob) then topMob = o.mobLevel end
    end
    if topMob and topMob > level then add((topMob - level) * 12, "mobs up to level " .. topMob) end
    if rec.elite then add(40, "elite objective") end

    local biggest = 0
    for _, o in ipairs(rec.objectives or {}) do
        local n = packSize(o)
        if n > biggest then biggest = n end
    end
    if biggest >= 5 then add(math.min(20, math.floor((biggest - 4) * 3)), string.format("packed mobs (%d close together)", biggest)) end

    local eliteCount, eliteName = 0, nil
    for _, o in ipairs(rec.objectives or {}) do
        local n, name = elitesNear(o.point, level)
        if n > eliteCount then eliteCount, eliteName = n, name end
    end
    if eliteCount > 0 then add(math.min(30, eliteCount * 15), "elite nearby: " .. tostring(eliteName)) end

    local killer = DG.IsKillerType(rec)
    if killer then add(20, "risky quest type (" .. killer .. ")") end

    local h = ns.harvest.danger and ns.harvest.danger[rec.id]
    if h then
        if (h.deaths or 0) > 0 then add(math.min(60, h.deaths * 40), "a character died on this quest") end
        if (h.near or 0) > 0 then add(math.min(45, h.near * 15), string.format("%d near-death%s on this quest", h.near, h.near == 1 and "" or "s")) end
    end
    local spots = 0
    for _, o in ipairs(rec.objectives or {}) do spots = math.max(spots, incidentsNear(o.point)) end
    if spots > 0 then add(math.min(30, spots * 10), "close calls recorded nearby") end

    score = math.max(0, math.min(100, score))
    cache[key] = { score, why }
    return score, why
end

function DG.Label(score)
    if score >= 70 then return "Deadly", 1, 0.2, 0.2 end
    if score >= 45 then return "High", 1, 0.5, 0.2 end
    if score >= 20 then return "Moderate", 1, 0.85, 0.3 end
    return "Low", 0.5, 1, 0.5
end

-- Multiplier on a quest's value: the safety setting decides how much danger costs.
function DG.ValueFactor(rec, level)
    local p = ns.profile
    local w = (ns.GetMode() == "hardcore") and p.riskHardcore or p.riskNormal
    if not w or w <= 0 then return 1 end
    local score = DG.Score(rec, level)
    return math.max(0.05, 1 - (w / 100) * (score / 100) * 1.5)
end

-- Hardcore ceiling.
function DG.Allowed(rec, level)
    if ns.GetMode() ~= "hardcore" then return true end
    local cap = ns.profile.hardcoreMaxDanger or 70
    local score = DG.Score(rec, level)
    if score >= cap then return false, string.format("hardcore: danger %d", score) end
    return true
end

-- Walking through a zone well above your level is dangerous: Graph multiplies
-- walking time there by this factor, so routes go around or fly over.
function DG.ZoneWalkFactor(map, level)
    local z = ns.TravelData and ns.TravelData.zones[map]
    local minL = z and z[5]
    if not minL or minL <= level + 2 then return 1 end
    if ns.GetMode() == "hardcore" then return 4 end
    return 1.5
end

ns.On("PLAYER_LEVEL_UP", function() DG.Invalidate() end)
ns.On("WS_NPC_INDEX_READY", function() DG.Invalidate() end)

ns.loaded.Danger = true

-- NpcIndex: a light index of every QuestieDB NPC, built once in the background.
--
-- Scalar fields only (levels, rank, flags, friendliness, zone); spawn lists are
-- read on demand and cached, because decoding every NPC's spawns up front would
-- cost far more than we need.
--
--   byZone[areaId] = { hostile = {ids}, elite = {ids}, service = {ids} }
--   info[id] = { min, max, rank, flags, friendly ("A", "H", "AH" or nil), zone }

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local NI = { info = {}, byZone = {}, ready = false }
ns.NpcIndex = NI

local FIELDS = { "minLevel", "maxLevel", "rank", "npcFlags", "friendlyToFaction", "zoneID", "subName" }

function NI.HasFlag(mask, flag)
    if not mask or mask <= 0 or not flag then return false end
    return (mask % (flag * 2)) >= flag
end

local function zoneList(area)
    local z = NI.byZone[area]
    if not z then
        z = { hostile = {}, elite = {}, service = {} }
        NI.byZone[area] = z
    end
    return z
end

function NI.FriendlyTo(friendly, faction)
    if not friendly then return false end
    local letter = faction == "Alliance" and "A" or "H"
    return friendly:find(letter, 1, true) ~= nil
end

-- Something your side cannot attack. Friendly to both ("AH") is how the data marks
-- neutral mobs such as boars; ask this only about NPCs that drop things.
function NI.OffLimits(friendly, faction)
    return NI.FriendlyTo(friendly, faction) and not NI.FriendlyTo(friendly, faction == "Alliance" and "Horde" or "Alliance")
end

function NI.BuildAsync()
    local LQ = ns.LibQuestieDB
    local flags = LQ.Enum.npcFlags or {}
    local serviceMask = { flags.VENDOR, flags.REPAIR, flags.INNKEEPER, flags.FLIGHT_MASTER, flags.TRAINER, flags.STABLEMASTER }
    local ids = LQ.Npc.GetAllIds()
    for i = 1, #ids do
        local id = ids[i]
        local v = LQ.Npc.GetAll(id, FIELDS)
        if v and v[6] and v[6] > 0 then
            local rec = { min = v[1], max = v[2], rank = v[3] or 0, flags = v[4] or 0, friendly = v[5], zone = v[6] }
            -- Titles ("Expert Alchemist", "Food & Drink", "Bowyer") only matter for friendly NPCs.
            if rec.friendly then rec.sub = v[7] end
            NI.info[id] = rec
            local z = zoneList(rec.zone)
            local isService = false
            for _, f in ipairs(serviceMask) do
                if NI.HasFlag(rec.flags, f) then isService = true break end
            end
            if isService and rec.friendly then
                z.service[#z.service + 1] = id
            elseif not rec.friendly or rec.friendly == "" then
                -- Neither faction's friend: something you fight.
                if rec.rank > 0 then z.elite[#z.elite + 1] = id
                elseif rec.max > 0 then z.hostile[#z.hostile + 1] = id end
            end
        end
        U.Yield()
    end
    NI.ready = true
    ns.Fire("WS_NPC_INDEX_READY")
end

-- World points of an NPC's spawns in one area, cached. Capped so huge spawn
-- lists (critters, common mobs) stay cheap.
local spawnCache = {}
function NI.Points(id, area, cap)
    local key = id .. ":" .. tostring(area)
    local cached = spawnCache[key]
    if cached then return cached end
    local out = {}
    local spawns = ns.LibQuestieDB.Npc.spawns(id)
    local list = spawns and spawns[area]
    if list then
        local step = math.max(1, math.floor(#list / (cap or 40)))
        for i = 1, #list, step do
            local c = list[i]
            if c[1] and c[1] >= 0 then
                local p = ns.Geo.FromArea(area, c[1], c[2])
                if p then out[#out + 1] = p end
            end
        end
        out.total = #list
    end
    spawnCache[key] = out
    return out
end

-- Raw spawns of an object, bypassing corrections (gathering nodes are hidden in
-- the composed view when Questie is loaded).
local objCache = {}
function NI.ObjectPoints(id, area)
    local key = id .. ":" .. tostring(area)
    if objCache[key] then return objCache[key] end
    local out = {}
    local ok, spawns = pcall(ns.LibQuestieDB.Object.GetRaw, id, "spawns")
    local list = ok and type(spawns) == "table" and spawns[area]
    if list then
        for _, c in ipairs(list) do
            if c[1] and c[1] >= 0 then
                local p = ns.Geo.FromArea(area, c[1], c[2])
                if p then out[#out + 1] = p end
            end
        end
    end
    objCache[key] = out
    return out
end

-- Nearest friendly service NPC (vendor, repair, innkeeper, flight master, trainer)
-- to a point, by travel time. match(rec) can narrow it by title.
function NI.NearestService(point, flagName, level, faction, match)
    if not NI.ready or not point then return nil end
    local flag = ns.LibQuestieDB.Enum.npcFlags[flagName]
    if not flag then return nil end
    local best, bestT
    for area, z in pairs(NI.byZone) do
        for _, id in ipairs(z.service) do
            local rec = NI.info[id]
            if NI.HasFlag(rec.flags, flag) and NI.FriendlyTo(rec.friendly, faction) and (not match or match(rec, id)) then
                local pts = NI.Points(id, area, 2)
                local p = pts[1]
                if p and p.c == point.c then
                    -- Cheap filter before the travel graph.
                    local d = ns.Geo.Distance(point, p)
                    if not bestT or d / 7 < bestT then
                        local t = ns.Geo.TravelTime(point, p, level)
                        if not bestT or t < bestT then
                            best, bestT = { point = ns.Geo.Copy(p), npc = id, name = ns.Data.NpcName(id) }, t
                        end
                    end
                end
            end
        end
    end
    if best then
        best.point.name, best.point.npc, best.point.who = best.name, best.npc, "npc"
    end
    return best, bestT
end

ns.loaded.NpcIndex = true

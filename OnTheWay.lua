-- On the way: things to pick up off the ground for other quests in your log,
-- lying near your path to the current step. Shown under the step's objectives.
local _, ns = ...
if ns.disabled then return end

local W = {}
ns.OnTheWay = W
local Geo = ns.Geo

local spawnCache = {}   -- object id -> list of world points

local function objectPoints(objectId)
    local pts = spawnCache[objectId]
    if pts then return pts end
    pts = {}
    local ok, spawns = pcall(ns.LibQuestieDB.Object.spawns, objectId)
    if ok and type(spawns) == "table" then
        for area, list in pairs(spawns) do
            for i = 1, math.min(#list, 60) do
                local s = list[i]
                local p = Geo.FromArea(area, s[1], s[2])
                if p then pts[#pts + 1] = p end
            end
        end
    end
    spawnCache[objectId] = pts
    return pts
end

-- Distance from p to the segment a-b, all on one continent.
local function toSegment(p, a, b)
    if p.c ~= a.c or p.c ~= b.c then return math.huge end
    local dx, dy = b.x - a.x, b.y - a.y
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)) or 0
    local cx, cy = a.x + t * dx, a.y + t * dy
    return math.sqrt((p.x - cx) ^ 2 + (p.y - cy) ^ 2)
end
W.ToSegment = toSegment

local npcCache = {}      -- npc id -> list of world points
local function npcPoints(npcId)
    local pts = npcCache[npcId]
    if pts then return pts end
    pts = {}
    local ok, spawns = pcall(ns.LibQuestieDB.Npc.spawns, npcId)
    if ok and type(spawns) == "table" then
        for area, list in pairs(spawns) do
            for i = 1, math.min(#list, 60) do
                local p = Geo.FromArea(area, list[i][1], list[i][2])
                if p then pts[#pts + 1] = p end
            end
        end
    end
    npcCache[npcId] = pts
    return pts
end

local function nearest(points, from, to)
    local best
    for _, p in ipairs(points) do
        local d = toSegment(p, from, to)
        if not best or d < best then best = d end
    end
    return best
end

-- Items you can gather or loot on the way for other quests: things on the ground
-- (crates, spores, herbs and ore you have the skill for), plus mob drops for
-- secondary craft quests (Cooking, First Aid, Fishing), which everyone is assumed
-- to pick up. Quests in your log count by the log; quests later in the route,
-- not accepted yet, count by what is in your bags.
-- Returns up to `max` { text, quest, have, need, dist }, nearest first.
function W.Find(step, from, max)
    local yards = ns.profile.onTheWayYards or 0
    if yards <= 0 or not step or not step.point or step.anywhere or not from then return {} end
    local to = step.point
    if from.c ~= to.c then return {} end
    local S, F = ns.State, ns.Filter
    local quests = {}
    for qid in pairs(S.active) do quests[qid] = "log" end
    local plan = ns.Planner and ns.Planner.plan
    for qid in pairs(plan and plan.quests or {}) do
        if not quests[qid] and qid > 0 then quests[qid] = "later" end
    end
    local out = {}
    for qid, where in pairs(quests) do
        local a = S.active[qid]
        if qid ~= step.quest and not (a and a.complete) then
            local rec = ns.Data.Get(qid)
            local craft = rec and rec.skill and F.SECONDARY[rec.skill[1]]
            for i, o in ipairs(rec and rec.objectives or {}) do
                local have, need, open
                if where == "log" then
                    local live = a.objectives[i]
                    open = not (live and live.finished)
                    have, need = live and live.have or 0, live and live.need or o.need
                elseif o.kind == "item" then
                    local item = o.partId or o.id
                    have = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(item))
                        or (GetItemCount and GetItemCount(item)) or 0
                    need = o.need or 1
                    open = have < need
                end
                if open then
                    local best, how
                    if o.kind == "object" and o.id then
                        best = nearest(objectPoints(o.id), from, to)
                        how = "ground"
                    elseif o.kind == "item" and o.how == "object" and o.objects then
                        for _, oid in ipairs(o.objects) do
                            if not ns.Gather or ns.Gather.CanGather(oid) then
                                local d = nearest(objectPoints(oid), from, to)
                                if d and (not best or d < best) then best = d end
                            end
                        end
                        how = "ground"
                    elseif craft and o.kind == "item" and o.sourceNpc then
                        best = nearest(npcPoints(o.sourceNpc), from, to)
                        how = "drop"
                    end
                    if best and best <= yards then
                        local text = o.text or "Objective"
                        if how == "drop" and o.source then text = text .. " from " .. o.source end
                        text = text .. " for " .. (rec.name or "?")
                        if where == "later" then text = text .. " |cffaaaaaa(later)|r" end
                        out[#out + 1] = { text = text, quest = qid, have = have or 0, need = need, dist = best }
                    end
                end
            end
        end
    end
    table.sort(out, function(x, y) return x.dist < y.dist end)
    for i = #out, (max or 2) + 1, -1 do out[i] = nil end
    return out
end

ns.loaded.OnTheWay = true

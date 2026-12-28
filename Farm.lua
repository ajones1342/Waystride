-- Farm: loops to farm herbs, ore, chests, cloth, leather, or an item that mobs drop, and
-- places to fish (Fishing.lua).
--
-- For something to farm, every zone for your level gets a loop: its spots in small
-- groups, the richest part of the zone, in the shortest round trip that fits a lap. The
-- zones are ranked by spots per minute, counting how far away they are.
-- While farming (ns.char.farm) the loop is the route. Laps repeat until you stop.
--
-- Spots are QuestieDB's spawn points. Not all are up at the same time.
-- QuestieDB has no creature types, so humanoids (for cloth) and beasts to skin go by
-- faction and name.

local _, ns = ...
if ns.disabled then return end

local U, Geo = ns.Util, ns.Geo
local Fa = { results = {} }
ns.Farm = Fa

Fa.STOP = -60                  -- "quest" id of a farming stop
local LAP = { node = 15 * 60, mob = 12 * 60 } -- longest lap, seconds
local CELL = { node = 120, mob = 80 }         -- size of a group of spots, yards
local REACH = { node = 1400, mob = 700 }      -- how far a loop may spread from its richest part
local MOST = { node = 45, mob = 16 }          -- stops in a loop
local WORK = { node = 5, mob = 22 }           -- seconds per spot that is up
local FULL = { node = 4, mob = 8 }            -- spots that count at one stop: of a crowd, only some are up
local NEAR = { node = 35, mob = 60 }          -- yards from a stop that count as there
local MIN_SPOTS = 8
local MAX_DROPPERS = 60        -- more kinds of mobs than this: it drops everywhere

local CLOTH = {
    { id = 2589, name = "Linen Cloth", lo = 5, hi = 16 }, { id = 2592, name = "Wool Cloth", lo = 17, hi = 27 },
    { id = 4306, name = "Silk Cloth", lo = 28, hi = 40 }, { id = 4338, name = "Mageweave Cloth", lo = 41, hi = 50 },
    { id = 14047, name = "Runecloth", lo = 51, hi = 63 },
}
Fa.CLOTH = CLOTH
-- Leather by the level of the beast, roughly: neighbors overlap in the game.
local LEATHER = {
    { id = 2318, name = "Light Leather", lo = 5, hi = 16 }, { id = 2319, name = "Medium Leather", lo = 17, hi = 27 },
    { id = 4234, name = "Heavy Leather", lo = 28, hi = 38 }, { id = 4304, name = "Thick Leather", lo = 39, hi = 49 },
    { id = 8170, name = "Rugged Leather", lo = 50, hi = 63 },
}
Fa.LEATHER = LEATHER
local BAND = {}
for _, list in ipairs({ CLOTH, LEATHER }) do for _, c in ipairs(list) do BAND[c.id] = c end end
-- Factions of humanoid tribes and gangs. Left out on purpose: Timbermaw (414), whose
-- reputation you would lose.
local HUMANOID = {}
for _, f in ipairs({ 17, 18, 19, 20, 24, 26, 28, 30, 37, 39, 40, 45, 46, 47, 51, 54, 59, 61, 62, 63, 67, 74, 82, 87, 89, 95, 109, 111, 119,
                     130, 131, 132, 133, 134, 230, 514, 554, 654, 795, 1434 }) do HUMANOID[f] = true end
-- Factions that hold a bit of everything: humanoids by name.
local MIXED = { [14] = true, [16] = true, [90] = true }
local TRIBES = { "^Grimtotem", "^Wastewander", "^Twilight", "^Dark Strand", "^Shadowsworn", "^Zanzil", "^Treasure Hunting", "^Argus" }
-- Not humanoids, though they run with them.
local BEASTS = { "Golem", "Reaver$", "Worg$", "Hound$", "Hydra$", "Battleboar", "Wendigo", "Zombie", "^Unliving", "Felbeast", "Packhound", "Bonepaw", "Panther", "Tiger", "Raptor", "Crocolisk", "Spider" }

-- Home zones of a side, with its guards on the roads: fine for the other side, but not first.
local HOME = { [1413] = "Horde", [1421] = "Horde", [1432] = "Alliance", [1436] = "Alliance", [1439] = "Alliance", [1433] = "Alliance" }
-- Beasts to skin. Whole factions: wolves and hyenas, bears, raptors, basilisks, gorillas,
-- nightsabers, whelps, mountain boars, gazelles.
local BEAST = {}
for _, f in ipairs({ 38, 44, 48, 49, 60, 66, 72, 188, 1094 }) do BEAST[f] = true end
-- In factions that hold a bit of everything, by name. Animals that may not be skinnable
-- (plainstriders, bats, owls, giraffes) are left out.
local BEAST_MIXED = { [0] = true, [7] = true, [14] = true, [15] = true, [16] = true, [50] = true, [103] = true, [189] = true }
local HIDES = { "Boar$", "Goretusk", "Longsnout", "Zhevra", "Kodo", "Stag$", "Courser", "Wild Buck", "Bear$", "Shardtooth", "Ursera$", "Crocolisk", "Daggermaw", "Tiger", "Tigress",
                "Panther", "Jaguar", "Jaguero", "Lion$", "Cougar", "Leopard", "Frostsaber", "Moonstalker", "^Savannah", "^Ridge Stalker", "^Ridge Huntress", "^Flatland Prowler",
                "Yeti", "Feral Scar", "Rage Scar", "Ice Thistle", "Thunder Lizard", "Thunderhead$", "Stormhide", "Stormsnout", "Lightning Hide", "Thresh", "Raptor", "Ravasaur", "Worg$", "Wolf$", "Coyote",
                "Diemetradon", "Cloud Serpent", "Wyvern", "Pridewing", "Chimaera", "^Chillwind", "Tortoise", "Snapjaw", "Whelp$", "Broodling", "Hatchling$", "Swine" }
local NOT_WILD = { "^Riding ", "^Swift ", "^Theresa ", "Kodobane", "^Pack ", "Off%-Duty", "Caravan", "Captured", "^Spectral", "Spider", "Silithid", "Plaguebat", "Frenzy", "Bloodpetal", "^Tainted", "Companion", "Widow", "Gloomrise", "Thunderhawk", "Hippogryph" }

function Fa.IsBeast(id)
    local ok, faction = pcall(ns.LibQuestieDB.Npc.factionID, id)
    faction = ok and faction or 0
    if not BEAST[faction] and not BEAST_MIXED[faction] then return false end
    local name = ns.Data.NpcName(id) or ""
    for _, p in ipairs(NOT_WILD) do if name:find(p) then return false end end
    if BEAST[faction] then return true end
    for _, p in ipairs(HIDES) do if name:find(p) then return true end end
    return false
end

local ENEMY_START = { Alliance = { [1411] = true, [1412] = true, [1420] = true }, Horde = { [1426] = true, [1429] = true, [1438] = true } }

function Fa.IsHumanoid(id)
    local ok, faction = pcall(ns.LibQuestieDB.Npc.factionID, id)
    if not ok or not faction then return false end
    local name = ns.Data.NpcName(id) or ""
    if HUMANOID[faction] then
        for _, p in ipairs(BEASTS) do if name:find(p) then return faction == 109 or faction == 47 end end
        return true
    end
    if MIXED[faction] then
        for _, p in ipairs(TRIBES) do if name:find(p) then return not name:find("Zombie") and not name:find("Runner$") end end
    end
    return false
end

-- What to farm -----------------------------------------------------------------------------

-- A target: { kind = herb/ore/both/chest/node/fish/skin/leather/cloth/item, name, id, node }
Fa.NAMES = { herb = "Herbs", ore = "Ore", both = "Herbs and ore", chest = "Chests", skin = "Skins", fish = "Fish" }

-- What to gather, per profession: everything your skill allows, less what you unticked.
-- Kept per character in ns.char.farmOff as { [name] = true }, so herbs you grow into are in.
Fa.LISTS = { herb = {}, ore = {}, skin = {}, fish = {} }
for _, f in ipairs(ns.Fishing.FISH) do table.insert(Fa.LISTS.fish, { name = f.name, need = ns.Fishing.FishNeed(f), note = f.note }) end
for _, e in ipairs(ns.Gather.HERBS) do table.insert(Fa.LISTS.herb, { name = e[1], need = e[2] }) end
for _, e in ipairs(ns.Gather.ORES) do table.insert(Fa.LISTS.ore, { name = e[1], need = e[2] }) end
for _, c in ipairs(LEATHER) do table.insert(Fa.LISTS.skin, { name = c.name, lo = c.lo, hi = c.hi }) end

function Fa.Picked(name) return not (ns.char and ns.char.farmOff and ns.char.farmOff[name]) end
function Fa.Pick(name, on)
    ns.char.farmOff = ns.char.farmOff or {}
    ns.char.farmOff[name] = not on and true or nil
end
function Fa.PickAll(kind, on) for _, e in ipairs(Fa.LISTS[kind]) do Fa.Pick(e.name, on) end end
-- How many are ticked, and of how many.
function Fa.PickCount(kind)
    local n = 0
    for _, e in ipairs(Fa.LISTS[kind]) do if Fa.Picked(e.name) then n = n + 1 end end
    return n, #Fa.LISTS[kind]
end

-- What a target of this kind leaves out, as it is ticked now; nil when nothing.
local PARTS = { herb = { "herb" }, ore = { "ore" }, both = { "herb", "ore" }, skin = { "skin" }, fish = { "fish" } }
local function leftOut(kind, id)
    local off
    if id then return nil end -- asked for by name
    for _, k in ipairs(PARTS[kind] or {}) do
        for _, e in ipairs(Fa.LISTS[k]) do if not Fa.Picked(e.name) then off = off or {}; off[e.name] = true end end
    end
    return off
end
-- Whether you are farming this very thing in this zone.
function Fa.Farming(t, area)
    local a = Fa.Active()
    if not a or not t or a.area ~= area or a.name ~= t.name then return false end
    for n in pairs(a.off or {}) do if not (t.off and t.off[n]) then return false end end
    for n in pairs(t.off or {}) do if not (a.off and a.off[n]) then return false end end
    return true
end
-- Which leather a beast of this level has.
local function leatherOf(level)
    for _, c in ipairs(LEATHER) do if level <= c.hi then return c.name end end
    return LEATHER[#LEATHER].name
end

local MOBS = { cloth = true, item = true, skin = true, leather = true }
local function mode(t) return MOBS[t.kind] and "mob" or "node" end
local function skins(t) return t.kind == "skin" or t.kind == "leather" end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- From what was typed: a kind, a herb, ore or cloth by (part of) its name, an item link,
-- id or exact name. A number at the end is how many you want.
function Fa.Parse(text)
    text = trim(text)
    local link = tonumber(text:match("item:(%d+)"))
    local want
    if not link then
        local rest, n = text:match("^(.-%D)%s+(%d+)$")
        if rest then text, want = trim(rest), tonumber(n) end
    end
    local low = text:lower()
    local t
    if low == "herbs" or low == "herb" or low == "herbalism" then t = { kind = "herb" }
    elseif low == "ore" or low == "ores" or low == "mining" then t = { kind = "ore" }
    elseif low == "both" or low == "herbs and ore" then t = { kind = "both" }
    elseif low == "chests" or low == "chest" or low == "treasure" then t = { kind = "chest" }
    elseif low == "skins" or low == "skin" or low == "skinning" or low == "leather" then t = { kind = "skin" }
    elseif low == "fish" or low == "fishing" or low == "fishes" then t = { kind = "fish" }
    elseif low == "cloth" then t = Fa.ClothFor(ns.State.level) end
    if t then t.name = t.name or Fa.NAMES[t.kind]; t.want = want; return t end
    if low == "" then return nil, "Say what to farm: herbs, ore, chests, skins, fish, cloth, or the name of an item." end
    for _, c in ipairs(CLOTH) do
        if link == c.id or (not link and #low >= 3 and c.name:lower():find(low, 1, true)) then return { kind = "cloth", id = c.id, name = c.name, want = want } end
    end
    for _, c in ipairs(LEATHER) do
        if link == c.id or (not link and #low >= 5 and c.name:lower():find(low, 1, true) == 1) then return { kind = "leather", id = c.id, name = c.name, want = want } end
    end
    if not link and #low >= 3 then
        local node = ns.Gather.FindNode((low:gsub("%s+ore$", "")))
        if node then return { kind = "node", node = node, name = node, want = want } end
    end
    local fish = ns.Fishing.Find(low, link)
    if fish then return { kind = "fish", id = fish.id, name = fish.name, want = want } end
    local I = ns.LibQuestieDB.Item
    local id = link or tonumber(low)
    if not id then
        local ok, ids = pcall(I.IdsByName, text)
        id = ok and ids and ids[1]
        if not id then
            ok, ids = pcall(I.IdsByName, (low:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end):gsub(" Of ", " of "):gsub(" The ", " the ")))
            id = ok and ids and ids[1]
        end
    end
    local name = id and I.name(id)
    if not name then return nil, "Nothing to farm called \"" .. text .. "\". Items need their full name, or shift-click one into the box." end
    if BAND[id] then return { kind = BAND[id].name:find("Leather") and "leather" or "cloth", id = id, name = name, want = want } end
    local node = ns.Gather.FindNode(name:lower(), true)
    if node then return { kind = "node", node = node, name = name, id = id, want = want } end
    local drops = I.npcDrops(id)
    if not drops or #drops == 0 then return nil, "No mob is known to drop " .. name .. "." end
    if #drops > MAX_DROPPERS then return nil, name .. " drops from too many kinds of mobs to plan a loop." end
    return { kind = "item", id = id, name = name, want = want }
end

-- The best cloth from mobs you can take on.
function Fa.ClothFor(level)
    local best = CLOTH[1]
    for _, c in ipairs(CLOTH) do if level >= c.lo + 2 then best = c end end
    return { kind = "cloth", id = best.id, name = best.name }
end

local CHESTS = { "Battered Chest", "Tattered Chest", "Solid Chest", "Large Battered Chest", "Large Solid Chest", "Large Iron Bound Chest", "Large Mithril Bound Chest" }

-- Where it is: per area, a list of { p = point, name, need }. Yields.
local function nodeSpots(t)
    local names, why = {}, nil
    if t.kind == "chest" then for _, n in ipairs(CHESTS) do names[#names + 1] = { n, 0 } end
    else names, why = ns.Gather.Known(t.kind, t.node, t.off) end
    local out = {}
    for _, e in ipairs(names) do
        for _, id in ipairs(ns.Gather.Ids(e[1])) do
            local ok, spawns = pcall(ns.LibQuestieDB.Object.GetRaw, id, "spawns")
            for area, list in pairs(ok and type(spawns) == "table" and spawns or {}) do
                if not Geo.IsDungeonArea(area) then
                    local into = out[area] or {}
                    out[area] = into
                    for i, c in ipairs(list) do
                        local p = c[1] and c[1] >= 0 and Geo.FromArea(area, c[1], c[2])
                        if p then into[#into + 1] = { p = p, name = e[1], need = e[2] } end
                        if i % 25 == 0 then U.Yield() end
                    end
                end
                U.Yield()
            end
        end
    end
    return out, why
end

local function mobSpots(t)
    local NI, level, hard = ns.NpcIndex, ns.State.level, ns.GetMode() == "hardcore"
    local top = level + (hard and -1 or 1)
    local ids, band = {}, BAND[t.id]
    local skill = skins(t) and ns.Gather.Skinning()
    if skins(t) and not skill then return {}, "You have not learned Skinning." end
    if t.kind == "skin" and t.off then
        local some = false
        for _, c in ipairs(LEATHER) do some = some or not t.off[c.name] end
        if not some then return {}, "Nothing is ticked. Pick what to gather with the lists above." end
    end
    local lowSkill, highBeast
    if t.kind == "item" then ids = ns.LibQuestieDB.Item.npcDrops(t.id) or {}
    elseif skill then
        -- Neutral animals too, which are in no list of enemies.
        for id, info in pairs(NI.info) do
            if (info.rank or 0) == 0 and (info.flags or 0) == 0 and (id < 200000 or id >= 250000) and info.max >= 3
                and (not band or (info.min >= band.lo and info.max <= band.hi))
                and not (t.kind == "skin" and t.off and t.off[leatherOf(info.max)]) and Fa.IsBeast(id) then
                if info.max > top then highBeast = true end
                if ns.Gather.SkinNeed(info.max) <= skill then ids[#ids + 1] = id
                elseif info.max <= top then lowSkill = math.min(lowSkill or 999, ns.Gather.SkinNeed(info.max)) end
            end
            U.Yield()
        end
        table.sort(ids)
    else
        for _, z in pairs(NI.byZone) do
            for _, id in ipairs(z.hostile) do
                local info = NI.info[id]
                -- 200000-249999 are Season of Discovery ports and scripted mobs.
                if info.min >= band.lo and info.max <= band.hi and (id < 200000 or id >= 250000) and Fa.IsHumanoid(id) then ids[#ids + 1] = id end
            end
            U.Yield()
        end
    end
    local out, tooHigh = {}, false
    for _, id in ipairs(ids) do
        local info = NI.info[id]
        if info and (info.rank or 0) == 0 and (info.max or 0) > 0 and not NI.OffLimits(info.friendly, ns.State.faction) then
            if info.max > top then tooHigh = true
            else
                for area, list in pairs(ns.LibQuestieDB.Npc.spawns(id) or {}) do
                    if not Geo.IsDungeonArea(area) then
                        for _, c in ipairs(list) do
                            local p = c[1] and c[1] >= 0 and Geo.FromArea(area, c[1], c[2])
                            if p then out[area] = out[area] or {}; table.insert(out[area], { p = p, name = ns.Data.NpcName(id), level = info.max, need = skill and ns.Gather.SkinNeed(info.max) or nil }) end
                        end
                    end
                end
            end
        end
        U.Yield()
    end
    if lowSkill and not next(out) then return out, string.format("%s needs Skinning %d.", t.kind == "skin" and "The next beast" or t.name, lowSkill) end
    return out, (tooHigh or highBeast) and (skill and "The beasts that have it are above your level." or "The mobs that drop it are above your level.") or nil
end

-- The loop ------------------------------------------------------------------------------------

local function names(count)
    local list = {}
    for n, k in pairs(count) do list[#list + 1] = { n, k } end
    table.sort(list, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local out = {}
    for i = 1, math.min(3, #list) do out[i] = list[i][1] end
    return table.concat(out, ", ") .. (#list > 3 and ", ..." or "")
end

-- Spots in groups: { p, n, names }. Different ores share spawn points: one spot.
local function groups(spots, size, full)
    local seen, cells, out = {}, {}, {}
    for i, s in ipairs(spots) do
        if i % 50 == 0 then U.Yield() end
        local at = math.floor(s.p.x / 5) .. ":" .. math.floor(s.p.y / 5)
        if not seen[at] then
            seen[at] = true
            local key = math.floor(s.p.x / size) .. ":" .. math.floor(s.p.y / size)
            local c = cells[key]
            if not c then c = { x = 0, y = 0, list = {}, names = {}, need = 0 }; cells[key] = c; out[#out + 1] = c end
            c.x, c.y = c.x + s.p.x, c.y + s.p.y
            c.list[#c.list + 1] = s
            c.names[s.name] = (c.names[s.name] or 0) + 1
            c.need = math.max(c.need, s.need or 0)
        end
    end
    for _, c in ipairs(out) do
        c.n = #c.list
        c.up = math.min(c.n, full)
        local best, bd
        for _, s in ipairs(c.list) do
            local d = (s.p.x - c.x / c.n) ^ 2 + (s.p.y - c.y / c.n) ^ 2
            if not bd or d < bd then best, bd = s.p, d end
        end
        c.p, c.list = best, nil
    end
    return out
end

local function round(list)
    local d = 0
    for i = 1, #list do d = d + Geo.Distance(list[i].p, list[i % #list + 1].p) end
    return d
end

-- Shortest round trip: nearest neighbor, then 2-opt.
local function circle(list)
    local left, out = {}, { list[1] }
    for i = 2, #list do left[#left + 1] = list[i] end
    while #left > 0 do
        local at, bi, bd = out[#out].p, 1, nil
        for i, c in ipairs(left) do local d = Geo.Distance(at, c.p) if not bd or d < bd then bi, bd = i, d end end
        out[#out + 1] = table.remove(left, bi)
    end
    local n, better, guard = #out, true, 0
    while better and guard < 30 do
        better, guard = false, guard + 1
        for i = 1, n - 1 do
            for k = i + 1, n do
                local a, b, c, d = out[i].p, out[i + 1].p, out[k].p, out[k % n + 1].p
                if k ~= i + 1 and Geo.Distance(a, c) + Geo.Distance(b, d) + 0.01 < Geo.Distance(a, b) + Geo.Distance(c, d) then
                    local lo, hi = i + 1, k
                    while lo < hi do out[lo], out[hi] = out[hi], out[lo]; lo, hi = lo + 1, hi - 1 end
                    better = true
                end
            end
        end
        U.Yield()
    end
    return out
end

-- The loop for one area: { stops, spots, seconds, names, need }, or nil when too poor.
local function loopFor(spots, m, level)
    local all = groups(spots, CELL[m], FULL[m])
    local speed = Geo.GroundSpeed(level)
    -- The richest part.
    local seed, most
    for _, c in ipairs(all) do
        local w = 0
        for _, o in ipairs(all) do if Geo.Distance(c.p, o.p) <= REACH[m] / 2 then w = w + o.up end end
        if not most or w > most then seed, most = c, w end
        U.Yield()
    end
    if not seed or most < MIN_SPOTS then return nil end
    local list = {}
    for _, c in ipairs(all) do if Geo.Distance(c.p, seed.p) <= REACH[m] then list[#list + 1] = c end end
    table.sort(list, function(a, b)
        if a.up ~= b.up then return a.up > b.up end
        return Geo.Distance(a.p, seed.p) < Geo.Distance(b.p, seed.p)
    end)
    for i = #list, MOST[m] + 1, -1 do list[i] = nil end
    list = circle(list)
    local function seconds()
        local n = 0
        for _, c in ipairs(list) do n = n + c.up end
        return round(list) / speed + n * WORK[m], n
    end
    -- Too long a lap: leave out the stops that add the most walking for the fewest spots.
    local secs, n = seconds()
    while secs > LAP[m] and #list > 4 do
        local worst, wv
        for i, c in ipairs(list) do
            local a, b = list[(i - 2) % #list + 1].p, list[i % #list + 1].p
            local v = (Geo.Distance(a, c.p) + Geo.Distance(c.p, b) - Geo.Distance(a, b) + 20) / c.up
            if not wv or v > wv then worst, wv = i, v end
        end
        table.remove(list, worst)
        secs, n = seconds()
        U.Yield()
    end
    if n < MIN_SPOTS then return nil end
    list = circle(list)
    secs, n = seconds()
    local count, need, total = {}, 0, 0
    for _, c in ipairs(list) do
        total = total + c.n
        for k, v in pairs(c.names) do count[k] = (count[k] or 0) + v end
        need = need + c.need
    end
    return { stops = list, spots = total, value = n, seconds = secs, names = names(count), need = need / #list }
end

local function zoneOk(area, m)
    local map = Geo.UiMapForArea(area)
    if not map then return false end
    if ENEMY_START[ns.State.faction] and ENEMY_START[ns.State.faction][map] then return false end
    if m == "mob" then return true end -- the mobs themselves were checked
    local lo, hi = ns.Explore.Levels(map)
    if not hi then
        local z = ns.NpcIndex.byZone[area]
        for _, id in ipairs(z and z.hostile or {}) do
            local info = ns.NpcIndex.info[id]
            lo, hi = math.min(lo or 99, info.min), math.max(hi or 0, info.max)
        end
    end
    -- You pass all over the zone: its middle has to suit you.
    return hi ~= nil and (lo + hi) / 2 <= ns.State.level + (ns.GetMode() == "hardcore" and -3 or 1)
end

function Fa.ZoneName(area) return Geo.AreaName(area) or ns.Explore.Name(Geo.UiMapForArea(area)) end

-- Zones for a target, the best first. Yields.
local function fishPlan(t, map)
    return ns.Fishing.Plan(map, function(f) return t.id == f.id or not t.id and not (t.off and t.off[f.name]) end,
        function(pools) return #pools >= MIN_SPOTS and loopFor(pools, "node", ns.State.level) or nil end)
end

local function lookFish(t)
    local skill, out, high, low, some = ns.Fishing.Skill(), {}, false, nil, false
    if not skill then return out, "You have not learned Fishing." end
    local me, level, maps = Geo.PlayerPoint(), ns.State.level, {}
    for _, f in ipairs(ns.Fishing.FISH) do
        if t.id == f.id or not t.id and not (t.off and t.off[f.name]) then
            some = true
            for _, map in ipairs(f.maps) do maps[map] = true end
        end
    end
    if not some then return out, "Nothing is ticked. Pick what to gather with the lists above." end
    for map in pairs(maps) do
        local area, need = Geo.AreaForUiMap(map), ns.Fishing.Need(map)
        if not area or not zoneOk(area, "node") then high = true
        elseif skill < need then low = math.min(low or 999, need)
        else
            local loop = fishPlan(t, map)
            if loop then
                loop.area, loop.name = area, Fa.ZoneName(area)
                loop.away = me and Geo.TravelTime(me, loop.stops[1].p, level) or 0
                loop.safe = ns.Fishing.Safe(map)
                -- Where few fish get away, most of the catch is what you want, and mobs leave you alone.
                loop.score = loop.share * (skill >= loop.safe and 1 or 0.4 + 0.6 * skill / loop.safe) / (1 + loop.away / 600)
                    / (1 + (loop.stops[1].mobs or 0) / 10)
                local home = HOME[map]
                if home and home ~= ns.State.faction then loop.score = loop.score * 0.6 end
                out[#out + 1] = loop
            end
        end
        U.Yield()
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.area < b.area end)
    if #out > 0 then return out end
    return out, low and string.format("The zones for it need Fishing %d.", low) or high and "Only in zones above your level, or none of your side's."
        or "No good place for it is known."
end

local function look(t)
    if t.kind == "fish" then return lookFish(t) end
    local m = mode(t)
    local spots, why = (m == "mob" and mobSpots or nodeSpots)(t)
    local me, level, out, high = Geo.PlayerPoint(), ns.State.level, {}, false
    local herb, mine = ns.Gather.Skills()
    local skill = m == "node" and t.kind ~= "chest" and math.max(herb or 1, mine or 1, 50)
        or t.kind == "skin" and math.max(1, math.min(ns.Gather.Skinning() or 1, ns.Gather.SkinNeed(level)))
    for area, list in pairs(spots) do
        if not zoneOk(area, m) then high = true
        elseif #list >= MIN_SPOTS then
            local loop = loopFor(list, m, level)
            if loop then
                loop.area, loop.name = area, Fa.ZoneName(area)
                loop.away = me and Geo.TravelTime(me, loop.stops[1].p, level) or 0
                -- Nodes and beasts near your skill are worth the most; a long trip has to pay off.
                loop.score = loop.value / loop.seconds * (skill and (0.25 + loop.need / skill) or 1) / (1 + loop.away / 600)
                local home = HOME[Geo.UiMapForArea(area)]
                if home and home ~= ns.State.faction then loop.score = loop.score * 0.6 end
                out[#out + 1] = loop
            end
        end
        U.Yield()
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.area < b.area end)
    if #out > 0 then why = nil else why = why or (high and "Only in zones above your level, or none of your side's.") or "No zone has enough of it for a loop." end
    return out, why
end

function Fa.Find(t, done)
    if not ns.NpcIndex.ready then Fa.why = "Still reading the mob data. Try again in a moment." ns.Fire("WS_FARM_FOUND") return end
    Fa.turn = (Fa.turn or 0) + 1
    local mine = Fa.turn
    t.off = leftOut(t.kind, t.id)
    Fa.target, Fa.results, Fa.why, Fa.searching = t, {}, nil, true
    local out, why
    local function start()
        if mine ~= Fa.turn then return end
        if U.IsRunning("farm") then C_Timer.After(0.2, start) return end
        U.RunAsync("farm", function() out, why = look(t) end, function()
            if mine ~= Fa.turn then return end
            Fa.results, Fa.why, Fa.searching = out, why, false
            ns.Fire("WS_FARM_FOUND")
            if done then done(out, why) end
        end, 3, function() Fa.searching = false; Fa.why = "The search failed." ns.Fire("WS_FARM_FOUND") end)
    end
    start()
end

-- Farming ---------------------------------------------------------------------------------------

function Fa.Active() return ns.char ~= nil and ns.char.farm or nil end

local function bags(id)
    local f = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    local n = id and f and f(id)
    return U.Usable(n) and n or 0
end

function Fa.Got()
    local a = Fa.Active()
    return a and a.id and math.max(0, bags(a.id) - (a.had or 0)) or nil
end

function Fa.Start(t, loop)
    ns.char.focus, ns.char.cleanup, ns.char.explore, ns.char.taming = nil, nil, nil, nil
    ns.char.farm = { kind = t.kind, name = t.name, id = t.id, node = t.node, want = t.want, off = t.off, had = t.id and bags(t.id) or nil, area = loop.area }
    Fa.loop, Fa.lap, Fa.left = loop, 0, nil
    if loop.stay then
        ns.Print(string.format("Fishing in %s: %s. The skip button shows another place. /ws farm stop to go back to your route.", loop.name, loop.names))
    else ns.Print(string.format("Farming %s in %s: %d spots, about %d minutes a lap. /ws farm stop to go back to your route.",
        t.name, loop.name, loop.spots, math.max(1, math.floor(loop.seconds / 60 + 0.5)))) end
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
    ns.Fire("WS_FARM_FOUND")
end

function Fa.Stop(quiet)
    if not Fa.Active() then return false end
    if not quiet then ns.Print("Farming off. Back to your route.") end
    ns.char.farm, Fa.loop, Fa.left = nil, nil, nil
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
    ns.Fire("WS_FARM_FOUND")
    return true
end

-- Steps of the current lap from where it stands; a new lap starts at the nearest stop.
function Fa.Steps()
    local a, loop = Fa.Active(), Fa.loop
    local m = mode(a)
    if not Fa.left or #Fa.left == 0 then
        Fa.lap = (Fa.lap or 0) + 1
        local me, at, bd = Geo.PlayerPoint(), 1, nil
        for i, c in ipairs(loop.stay and {} or loop.stops) do -- fishing: the quietest place first
            local d = me and me.c == c.p.c and Geo.Distance(me, c.p)
            if d and (not bd or d < bd) then at, bd = i, d end
        end
        Fa.left = {}
        for i = 0, #loop.stops - 1 do Fa.left[#Fa.left + 1] = loop.stops[(at + i - 1) % #loop.stops + 1] end
        -- A stop you stand on when a new lap begins is the one you just did.
        if Fa.lap > 1 and #Fa.left > 1 and bd and bd <= NEAR[m] then table.insert(Fa.left, table.remove(Fa.left, 1)) end
    end
    local steps = {}
    for _, c in ipairs(Fa.left) do
        local p = Geo.Copy(c.p)
        p.area = p.area or a.area
        local what = loop.stay and loop.names or names(c.names)
        steps[#steps + 1] = { quest = Fa.STOP, kind = "farm", point = p, stop = c, work = c.up * WORK[m], title = "Farm " .. a.name,
                              action = loop.stay and string.format("Fish %s for %s", c.place:find("^near") and c.place or "at " .. c.place, what)
                                  or m == "mob" and ((skins(a) and "Kill and skin " or "Kill ") .. what) or ("Look for " .. what .. (c.n > 1 and string.format(" (%d spots)", c.n) or "")) }
    end
    return steps
end

function Fa.Build()
    local a = Fa.Active()
    if not Fa.loop then
        local t = { kind = a.kind, name = a.name, id = a.id, node = a.node, off = a.off }
        local spots = a.kind ~= "fish" and (mode(a) == "mob" and mobSpots or nodeSpots)(t) or {}
        if a.kind == "fish" then Fa.loop = fishPlan(t, Geo.UiMapForArea(a.area))
        else Fa.loop = spots[a.area] and loopFor(spots[a.area], mode(a), ns.State.level) end
        if not Fa.loop then return nil end
        Fa.loop.area, Fa.loop.name = a.area, Fa.ZoneName(a.area)
    end
    return Fa.Steps()
end

-- At a stop: a node only needs a look, mobs take a while.
local function finish(step)
    step.reached = true
    for i, c in ipairs(Fa.left or {}) do if c == step.stop then table.remove(Fa.left, i) break end end
end

function Fa.Tick(now)
    local a = Fa.Active()
    if not a or ns.IsPaused() then return end
    if a.want and Fa.Got() and Fa.Got() >= a.want then
        ns.Print(string.format("You have your %d %s.", a.want, a.name))
        Fa.Stop()
        return
    end
    local plan = ns.Planner.plan
    local step = plan and plan.steps[1]
    if not step or step.kind ~= "farm" or (Fa.loop and Fa.loop.stay) then return end -- you fish until you stop
    local me, m = Geo.PlayerPoint(), mode(a)
    if not me or me.c ~= step.point.c or Geo.Distance(me, step.point) > NEAR[m] then return end
    now = now or GetTime()
    step.since = step.since or now
    if m == "node" or now - step.since >= math.min(120, step.work) then
        finish(step)
        ns.Planner.Advance()
    end
end

-- The skip button: on to the next stop.
function Fa.Skip()
    local plan = ns.Planner.plan
    local step = plan and plan.steps[1]
    if not step or step.kind ~= "farm" then return end
    finish(step)
    ns.Planner.Advance()
end

function Fa.CardLine()
    local a = Fa.Active()
    if not a or not Fa.loop then return nil end
    local got = Fa.Got()
    if Fa.loop.stay then
        return "Skip for another place" .. (got and string.format(", %d%s caught", got, a.want and ("/" .. a.want) or "") or "")
    end
    return string.format("Lap %d, %d of %d stops left%s", math.max(1, Fa.lap or 1), #(Fa.left or {}), #Fa.loop.stops,
        got and string.format(", %d%s gathered", got, a.want and ("/" .. a.want) or "") or "")
end

if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() Fa.Tick() end) end

ns.loaded.Farm = true

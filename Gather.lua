-- Gather: herb and ore nodes near the next steps, for characters with Herbalism or
-- Mining. Nodes come from QuestieDB object spawns (raw data, since Questie hides
-- gathering nodes in its own view). Waystride never detours for them; it only
-- tells you what is along the way.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local Ga = {}
ns.Gather = Ga

local HERBS = {
    { "Peacebloom", 1 }, { "Silverleaf", 1 }, { "Earthroot", 15 }, { "Mageroyal", 50 }, { "Briarthorn", 70 },
    { "Stranglekelp", 85 }, { "Bruiseweed", 100 }, { "Wild Steelbloom", 115 }, { "Grave Moss", 120 },
    { "Kingsblood", 125 }, { "Liferoot", 150 }, { "Fadeleaf", 160 }, { "Goldthorn", 170 },
    { "Khadgar's Whisker", 185 }, { "Wintersbite", 195 }, { "Firebloom", 205 }, { "Purple Lotus", 210 },
    { "Arthas' Tears", 220 }, { "Sungrass", 230 }, { "Blindweed", 235 }, { "Ghost Mushroom", 245 },
    { "Gromsblood", 250 }, { "Golden Sansam", 260 }, { "Dreamfoil", 270 }, { "Mountain Silversage", 280 },
    { "Plaguebloom", 285 }, { "Icecap", 290 }, { "Black Lotus", 300 },
}
local ORES = {
    { "Copper Vein", 1 }, { "Tin Vein", 65 }, { "Silver Vein", 75 }, { "Incendicite Mineral Vein", 65 },
    { "Lesser Bloodstone Deposit", 75 }, { "Iron Deposit", 125 }, { "Indurium Mineral Vein", 150 },
    { "Gold Vein", 155 }, { "Mithril Deposit", 175 }, { "Truesilver Deposit", 230 }, { "Dark Iron Deposit", 230 },
    { "Small Thorium Vein", 245 }, { "Rich Thorium Vein", 275 },
}
Ga.HERBS, Ga.ORES = HERBS, ORES
local NEAR = 90 -- yards from a step

-- Skill in Herbalism and Mining, or nil when not learned.
function Ga.Skills()
    if not ns.Professions then return nil, nil end
    local known = ns.Professions.Known()
    return known[182] and known[182].rank or nil, known[186] and known[186].rank or nil
end

-- Skill in Skinning, or nil when not learned.
function Ga.Skinning()
    local known = ns.Professions and ns.Professions.Known()
    return known and known[393] and known[393].rank or nil
end

-- Skinning skill a beast of this level takes.
function Ga.SkinNeed(level)
    if level <= 10 then return 1 end
    return level <= 20 and (level - 10) * 10 or level * 5
end

local idsByName = {}
local function ids(name)
    if idsByName[name] == nil then
        local ok, list = pcall(ns.LibQuestieDB.Object.IdsByName, name)
        idsByName[name] = ok and list or false
    end
    return idsByName[name] or {}
end

-- For a herb or ore node by name: "herb"/"ore" and the skill it needs; nil otherwise.
function Ga.NodeNeed(name)
    for _, e in ipairs(HERBS) do if e[1] == name then return "herb", e[2] end end
    for _, e in ipairs(ORES) do if e[1] == name then return "ore", e[2] end end
    return nil
end

-- Whether you can gather from this object: herbs and ore need the skill.
function Ga.CanGather(objectId)
    local okN, name = pcall(ns.LibQuestieDB.Object.name, objectId)
    if not okN or not name then return true end
    local kind, need = Ga.NodeNeed(name)
    if not kind then return true end
    local herb, mine = Ga.Skills()
    local have = kind == "herb" and herb or mine
    return have ~= nil and have >= need
end

Ga.Ids = ids

-- A herb or ore by part of its name ("tin", "mageroyal"); exact: the whole name only.
function Ga.FindNode(text, exact)
    for _, list in ipairs({ HERBS, ORES }) do
        for _, e in ipairs(list) do
            local n = e[1]:lower()
            if n == text or (not exact and n:find(text, 1, true)) then return e[1] end
        end
    end
    return nil
end

-- Nodes to farm with your skill: { {name, skill}, ... }, else an empty list and why.
-- kind: "herb", "ore", "both", or "node" for the one called `node`.
-- off: { [name] = true } for those to leave out.
function Ga.Known(kind, node, off)
    local herb, mine = Ga.Skills()
    local out, need, low, some = {}, nil, nil, false
    local function add(list, skill)
        for _, e in ipairs(list) do
            if (kind ~= "node" or e[1] == node) and not (off and off[e[1]]) then
                if skill then some = true end
                if skill and skill >= e[2] then out[#out + 1] = e
                else
                    need = need or e[2]
                    if skill and (not low or e[2] < low[1]) then low = { e[2], e[1] } end
                end
            end
        end
    end
    if kind ~= "ore" then add(HERBS, herb) end
    if kind ~= "herb" then add(ORES, mine) end
    if #out > 0 then return out end
    if kind ~= "node" and ((kind ~= "ore" and herb) or (kind ~= "herb" and mine)) then
        if not some then return out, "Nothing is ticked. Pick what to gather with the lists above." end
        return out, string.format("Your skill is too low for what you ticked: %s needs %d.", low[2], low[1])
    end
    if kind == "herb" then return out, "You have not learned Herbalism." end
    if kind == "ore" then return out, "You have not learned Mining." end
    if kind == "both" then return out, "You have not learned Herbalism or Mining." end
    return out, string.format("%s needs %s %d.", tostring(node), Ga.NodeNeed(node) == "herb" and "Herbalism" or "Mining", need or 1)
end

-- { {name, count}, ... } for nodes within reach of the given points.
function Ga.Near(points)
    if not ns.profile.gatherHints then return {} end
    local herb, mine = Ga.Skills()
    if not herb and not mine then return {} end
    local counts, order = {}, {}
    local function scan(list, skill)
        for _, entry in ipairs(list) do
            if skill >= entry[2] then
                for _, id in ipairs(ids(entry[1])) do
                    for _, pt in ipairs(points) do
                        if pt.area then
                            for _, n in ipairs(ns.NpcIndex.ObjectPoints(id, pt.area)) do
                                if Geo.Distance(n, pt) <= NEAR then
                                    if not counts[entry[1]] then order[#order + 1] = entry[1] end
                                    counts[entry[1]] = (counts[entry[1]] or 0) + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if herb then scan(HERBS, herb) end
    if mine then scan(ORES, mine) end
    local out = {}
    for _, name in ipairs(order) do out[#out + 1] = { name, counts[name] } end
    return out
end

ns.loaded.Gather = true

-- Gear: rates items for your class and spec, and can put the best ones on.
--
-- A rating is the item's stats times what each stat is worth to your spec while
-- leveling (WEIGHTS below), so 1 point is about 1 of the spec's main stat. The
-- quest reward choice, the "Gear upgrade" note, vendor upgrades, item tooltips and
-- auto-equip all use it. Items whose stats the client cannot give yet are compared
-- by item level instead.
--
-- Auto-equip (off by default) only acts out of combat and only with soulbound
-- items: it never binds an item to you or ends its trade time. An item you take
-- off for a weaker one is left off.

local _, ns = ...
if ns.disabled then return end

local G = {}
ns.Gear = G

local function GetItemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if f then return f(item) end
end

-- Call a client function that may be missing, fail, or hand back a hidden value.
local function ask(f, ...)
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, ...)
    if ok and ns.Util.Usable(v) then return v end
    return nil
end

local MAIN, OFF, RANGED = 16, 17, 18
local SLOT_FOR = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { MAIN, OFF }, INVTYPE_2HWEAPON = { MAIN }, INVTYPE_WEAPONMAINHAND = { MAIN },
    INVTYPE_WEAPONOFFHAND = { OFF }, INVTYPE_HOLDABLE = { OFF }, INVTYPE_SHIELD = { OFF },
    INVTYPE_RANGED = { RANGED }, INVTYPE_RANGEDRIGHT = { RANGED }, INVTYPE_THROWN = { RANGED },
}
local HANDS = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true,
                INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true }
local MIN_ILVL = 3     -- item levels that count as an upgrade when stats are not available
local MIN_SHARE = 0.02 -- a rating must beat what you wear by this share
local MIN_GAIN = 0.5   -- and by this many points,
-- or, for early gear that is only worth a point or so in all, by a large share:
local BIG_SHARE, SMALL_GAIN = 0.25, 0.1

-- Specs and stat weights ------------------------------------------------------------
-- Leveling values, in points of the spec's main stat. HIT, CRIT, HASTE, EXP, DODGE,
-- PARRY and BLOCK are per 1%. DPS is the main hand, OFFDPS a weapon in the off hand,
-- RDPS the ranged slot. SP is spell damage, HEAL healing. They are estimates for
-- solo play, not simulation results. Specs are listed in talent tree order.
local WEIGHTS = {
    WARRIOR = {
        { key = "arms", name = "Arms", w = { STR = 1, AGI = 0.7, STA = 0.45, SPI = 0.1, AP = 0.5, CRIT = 13, HIT = 11, HASTE = 4, EXP = 6, DPS = 7, OFFDPS = 1.5, RDPS = 0.2, ARMOR = 0.015 } },
        { key = "fury", name = "Fury", w = { STR = 1, AGI = 0.8, STA = 0.45, SPI = 0.1, AP = 0.5, CRIT = 15, HIT = 13, HASTE = 6, EXP = 8, DPS = 6, OFFDPS = 2.5, RDPS = 0.2, ARMOR = 0.015 } },
        { key = "protection", name = "Protection", shield = true, w = { STR = 0.6, AGI = 0.5, STA = 1, AP = 0.25, CRIT = 5, HIT = 6, HASTE = 2, EXP = 8, DPS = 3, OFFDPS = 0.8, RDPS = 0.2, ARMOR = 0.04, DEF = 0.8, DODGE = 6, PARRY = 6, BLOCK = 3, BLOCKVALUE = 0.4 } },
    },
    PALADIN = {
        { key = "holy", name = "Holy", w = { INT = 1, STA = 0.35, SPI = 0.4, MP5 = 2, HEAL = 0.8, SP = 0.2, SPELLCRIT = 8, CRIT = 8, HASTE = 6, DPS = 1, ARMOR = 0.01 } },
        { key = "protection", name = "Protection", shield = true, w = { STR = 0.5, AGI = 0.4, STA = 1, INT = 0.35, SPI = 0.1, AP = 0.2, SP = 0.4, CRIT = 4, HIT = 5, EXP = 6, DPS = 2.5, ARMOR = 0.04, DEF = 0.8, DODGE = 6, PARRY = 6, BLOCK = 5, BLOCKVALUE = 0.4, MP5 = 0.5 } },
        { key = "retribution", name = "Retribution", w = { STR = 1, AGI = 0.6, STA = 0.45, INT = 0.35, SPI = 0.25, AP = 0.45, SP = 0.4, CRIT = 12, HIT = 11, HASTE = 4, EXP = 6, DPS = 6.5, MP5 = 0.8, ARMOR = 0.015 } },
    },
    HUNTER = {
        { key = "beast-mastery", name = "Beast Mastery", w = { AGI = 1, STR = 0.1, STA = 0.35, INT = 0.35, SPI = 0.3, AP = 0.4, RAP = 0.4, CRIT = 11, HIT = 11, HASTE = 5, DPS = 0.3, OFFDPS = 0.1, RDPS = 4, MP5 = 0.8, ARMOR = 0.01 } },
        { key = "marksmanship", name = "Marksmanship", w = { AGI = 1, STR = 0.1, STA = 0.3, INT = 0.4, SPI = 0.3, AP = 0.4, RAP = 0.4, CRIT = 12, HIT = 11, HASTE = 5, DPS = 0.3, OFFDPS = 0.1, RDPS = 4, MP5 = 0.9, ARMOR = 0.01 } },
        { key = "survival", name = "Survival", w = { AGI = 1, STR = 0.25, STA = 0.4, INT = 0.35, SPI = 0.3, AP = 0.45, RAP = 0.3, CRIT = 12, HIT = 10, HASTE = 5, EXP = 3, DPS = 1.8, OFFDPS = 0.6, RDPS = 2.8, MP5 = 0.9, ARMOR = 0.01 } },
    },
    ROGUE = {
        { key = "assassination", name = "Assassination", dagger = true, w = { AGI = 1, STR = 0.55, STA = 0.4, AP = 0.5, CRIT = 11, HIT = 9, HASTE = 5, EXP = 7, DPS = 5, OFFDPS = 2, RDPS = 0.2, ARMOR = 0.012 } },
        { key = "combat", name = "Combat", w = { AGI = 1, STR = 0.6, STA = 0.4, AP = 0.55, CRIT = 10, HIT = 9, HASTE = 7, EXP = 8, DPS = 6, OFFDPS = 2.5, RDPS = 0.2, ARMOR = 0.012 } },
        { key = "subtlety", name = "Subtlety", dagger = true, w = { AGI = 1, STR = 0.55, STA = 0.4, AP = 0.5, CRIT = 11, HIT = 9, HASTE = 4, EXP = 7, DPS = 5, OFFDPS = 1.6, RDPS = 0.2, ARMOR = 0.012 } },
    },
    PRIEST = {
        { key = "discipline", name = "Discipline", w = { INT = 1, SPI = 0.8, STA = 0.35, HEAL = 0.8, SP = 0.4, MP5 = 2.2, SPELLCRIT = 7, CRIT = 7, HASTE = 7, RDPS = 1, ARMOR = 0.005 } },
        { key = "holy", name = "Holy", w = { INT = 0.9, SPI = 1, STA = 0.35, HEAL = 0.9, SP = 0.3, MP5 = 2, SPELLCRIT = 6, CRIT = 6, HASTE = 7, RDPS = 1, ARMOR = 0.005 } },
        { key = "shadow", name = "Shadow", w = { SP = 1, SHADOW = 1, INT = 0.5, SPI = 0.7, STA = 0.4, MP5 = 1.5, SPELLHIT = 9, HIT = 9, SPELLCRIT = 7, CRIT = 7, HASTE = 7, RDPS = 1.5, ARMOR = 0.005 } },
    },
    SHAMAN = {
        { key = "elemental", name = "Elemental", w = { SP = 1, NATURE = 0.7, FIRE = 0.3, INT = 0.5, SPI = 0.35, STA = 0.35, MP5 = 1.3, SPELLHIT = 9, HIT = 9, SPELLCRIT = 8, CRIT = 8, HASTE = 6, DPS = 0.3, ARMOR = 0.01 } },
        { key = "enhancement", name = "Enhancement", w = { STR = 1, AGI = 0.6, STA = 0.45, INT = 0.4, SPI = 0.25, AP = 0.5, SP = 0.3, CRIT = 13, HIT = 12, HASTE = 6, EXP = 7, DPS = 6.5, OFFDPS = 2, MP5 = 0.9, ARMOR = 0.015 } },
        { key = "restoration", name = "Restoration", w = { INT = 1, SPI = 0.5, STA = 0.35, HEAL = 0.9, SP = 0.25, MP5 = 2.2, SPELLCRIT = 7, CRIT = 7, HASTE = 7, DPS = 0.3, ARMOR = 0.01 } },
    },
    MAGE = {
        { key = "arcane", name = "Arcane", w = { SP = 1, ARCANE = 0.7, FROST = 0.2, FIRE = 0.1, INT = 0.7, SPI = 0.5, STA = 0.35, MP5 = 1.2, SPELLHIT = 10, HIT = 10, SPELLCRIT = 7, CRIT = 7, HASTE = 9, RDPS = 0.8, ARMOR = 0.005 } },
        { key = "fire", name = "Fire", w = { SP = 1, FIRE = 1, INT = 0.5, SPI = 0.45, STA = 0.35, MP5 = 1.1, SPELLHIT = 10, HIT = 10, SPELLCRIT = 8, CRIT = 8, HASTE = 8, RDPS = 0.8, ARMOR = 0.005 } },
        { key = "frost", name = "Frost", w = { SP = 1, FROST = 1, INT = 0.5, SPI = 0.45, STA = 0.35, MP5 = 1.1, SPELLHIT = 10, HIT = 10, SPELLCRIT = 7, CRIT = 7, HASTE = 6, RDPS = 0.8, ARMOR = 0.005 } },
    },
    WARLOCK = {
        { key = "affliction", name = "Affliction", w = { SP = 1, SHADOW = 1, INT = 0.35, SPI = 0.35, STA = 0.6, MP5 = 0.9, SPELLHIT = 7, HIT = 7, SPELLCRIT = 5, CRIT = 5, HASTE = 6, RDPS = 1, ARMOR = 0.005 } },
        { key = "demonology", name = "Demonology", w = { SP = 1, SHADOW = 0.9, FIRE = 0.2, INT = 0.35, SPI = 0.35, STA = 0.8, MP5 = 0.9, SPELLHIT = 8, HIT = 8, SPELLCRIT = 5, CRIT = 5, HASTE = 5, RDPS = 1, ARMOR = 0.005 } },
        { key = "destruction", name = "Destruction", w = { SP = 1, SHADOW = 0.7, FIRE = 0.4, INT = 0.35, SPI = 0.35, STA = 0.5, MP5 = 0.9, SPELLHIT = 9, HIT = 9, SPELLCRIT = 8, CRIT = 8, HASTE = 7, RDPS = 0.9, ARMOR = 0.005 } },
    },
    DRUID = {
        { key = "balance", name = "Balance", w = { SP = 1, ARCANE = 0.5, NATURE = 0.5, INT = 0.5, SPI = 0.4, STA = 0.35, MP5 = 1.3, SPELLHIT = 9, HIT = 9, SPELLCRIT = 7, CRIT = 7, HASTE = 6, DPS = 0.2, ARMOR = 0.01 } },
        { key = "feral", name = "Feral", w = { STR = 1, AGI = 0.9, STA = 0.5, INT = 0.2, SPI = 0.2, AP = 0.5, FERALAP = 0.5, CRIT = 11, HIT = 9, HASTE = 4, EXP = 6, DPS = 0.2, MP5 = 0.4, ARMOR = 0.02, DODGE = 3 } },
        { key = "restoration", name = "Restoration", w = { INT = 0.9, SPI = 0.9, STA = 0.35, HEAL = 0.9, SP = 0.25, MP5 = 2, SPELLCRIT = 5, CRIT = 5, HASTE = 7, DPS = 0.2, ARMOR = 0.01 } },
    },
}
-- The spec to assume before talents say otherwise: the usual leveling one.
local DEFAULT_SPEC = { WARRIOR = "arms", PALADIN = "retribution", HUNTER = "beast-mastery", ROGUE = "combat", PRIEST = "shadow",
                       SHAMAN = "enhancement", MAGE = "frost", WARLOCK = "affliction", DRUID = "feral" }
G.WEIGHTS = WEIGHTS

local function class()
    return (ns.State and ns.State.classFile) or (UnitClass and select(2, UnitClass("player")))
end

local function specByKey(key)
    for _, s in ipairs(WEIGHTS[class()] or {}) do if s.key == key then return s end end
end

-- Points spent in each talent tree, left to right, or nil when the client has none.
local function treePoints()
    local config = C_ClassTalents and ask(C_ClassTalents.GetActiveConfigID)
    if config and C_Traits then
        local info = ask(C_Traits.GetConfigInfo, config)
        local tree = type(info) == "table" and info.treeIDs and info.treeIDs[1]
        local groups = tree and ask(C_Traits.GetGroupDisplayInfoByTreeID, tree)
        if type(groups) == "table" and #groups > 0 then
            local ids, spent = {}, {}
            for i, d in ipairs(groups) do ids[i] = d.groupID end
            for _, g in ipairs(ask(C_Traits.GetGroupCurrencyInfo, config, ids) or {}) do
                local c = g.currencyInfos and g.currencyInfos[1]
                for i, id in ipairs(ids) do if g.traitNodeGroupID == id then spent[i] = c and c.spent or 0 end end
            end
            return spent
        end
    end
    return nil
end

local detected -- spec key, or false when talents do not say
local function detect()
    if detected == nil then
        local ok, spent = pcall(treePoints)
        if not ok or not spent then return nil end -- not loaded yet: ask again
        local best, most, tie = nil, 0, false
        for i, s in ipairs(WEIGHTS[class()] or {}) do
            local n = spent[i] or 0
            if n > most then best, most, tie = s.key, n, false elseif n > 0 and n == most then tie = true end
        end
        detected = best and not tie and best or false
    end
    return detected or nil
end

-- The spec items are rated for, and how it was picked: "chosen", "talents" or "default".
function G.Spec()
    local picked = ns.char and ns.char.gearSpec and specByKey(ns.char.gearSpec)
    if picked then return picked, "chosen" end
    local found = specByKey(detect())
    if found then return found, "talents" end
    return specByKey(DEFAULT_SPEC[class()]), "default"
end

-- Values and labels for the settings button.
function G.SpecChoices()
    local values, names = { "auto" }, { "From talents" }
    for _, s in ipairs(WEIGHTS[class()] or {}) do values[#values + 1], names[#names + 1] = s.key, s.name end
    return values, names
end

-- Item stats ------------------------------------------------------------------------

-- Client stat names, without ITEM_MOD_ and _SHORT, to ours.
local STAT = {
    STRENGTH = "STR", AGILITY = "AGI", STAMINA = "STA", INTELLECT = "INT", SPIRIT = "SPI", RESISTANCE0_NAME = "ARMOR",
    ATTACK_POWER = "AP", MELEE_ATTACK_POWER = "AP", RANGED_ATTACK_POWER = "RAP", FERAL_ATTACK_POWER = "FERALAP", DAMAGE_PER_SECOND = "DPS",
    SPELL_POWER = "SP", SPELL_DAMAGE_DONE = "SP", SPELL_HEALING_DONE = "HEAL",
    ARCANE_DAMAGE_DONE = "ARCANE", FIRE_DAMAGE_DONE = "FIRE", FROST_DAMAGE_DONE = "FROST", HOLY_DAMAGE_DONE = "HOLY",
    NATURE_DAMAGE_DONE = "NATURE", SHADOW_DAMAGE_DONE = "SHADOW",
    MANA_REGENERATION = "MP5", POWER_REGEN0 = "MP5", BLOCK_VALUE = "BLOCKVALUE", DEFENSE_SKILL_RATING = "DEF",
    CRIT_RATING = "CRIT", CRIT_MELEE_RATING = "CRIT", CRIT_RANGED_RATING = "CRIT", CRIT_SPELL_RATING = "SPELLCRIT", SPELL_CRIT_RATING = "SPELLCRIT",
    HIT_RATING = "HIT", HIT_MELEE_RATING = "HIT", HIT_RANGED_RATING = "HIT", HIT_SPELL_RATING = "SPELLHIT", SPELL_HIT_RATING = "SPELLHIT",
    HASTE_RATING = "HASTE", EXPERTISE_RATING = "EXP", DODGE_RATING = "DODGE", PARRY_RATING = "PARRY", BLOCK_RATING = "BLOCK",
}
-- Forever reports "+1% crit" and the like as rating; this much rating is 1%, at any level.
local PER_PCT = { CRIT = 14, SPELLCRIT = 14, HIT = 10, SPELLHIT = 10, HASTE = 10, EXP = 10, DODGE = 12, PARRY = 15, BLOCK = 5 }

local statCache = {}

-- Stats of an item by our names, or nil when the client has none to give yet.
function G.Stats(link)
    if not link then return nil end
    local s = statCache[link]
    if s then return s end
    local raw = ask((C_Item and C_Item.GetItemStats) or _G.GetItemStats, link)
    if type(raw) ~= "table" then return nil end
    s = {}
    for key, v in pairs(raw) do
        local name = STAT[(key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""))]
        if name and type(v) == "number" then s[name] = (s[name] or 0) + v / (PER_PCT[name] or 1) end
    end
    -- "Damage and healing" is reported as spell damage only.
    if s.SP and not s.HEAL then s.HEAL = s.SP end
    statCache[link] = s
    return s
end

-- Item facts in one table, or nil while the item is not loaded or is not gear.
local function facts(link)
    if not link then return nil end
    local _, _, quality, ilvl, reqLevel, _, _, _, loc, _, price, classId, sub, bind = GetItemInfo(link)
    if not loc or not SLOT_FOR[loc] then return nil end
    return { link = link, loc = loc, ilvl = ilvl or 0, req = reqLevel or 0, class = classId, sub = sub,
             quality = quality, price = price, bind = bind, hands = HANDS[loc] or false }
end
G.Facts = facts

-- What a spec's stats make of an item. `off`: a weapon held in the off hand.
local function rate(link, off, spec, parts)
    local stats = G.Stats(link)
    spec = spec or G.Spec()
    if not stats or not spec then return nil end
    local w, total = spec.w, 0
    local ranged = SLOT_FOR[select(9, GetItemInfo(link)) or ""]
    ranged = ranged and ranged[1] == RANGED
    for name, v in pairs(stats) do
        local key = name
        if name == "DPS" then key = ranged and "RDPS" or off and "OFFDPS" or "DPS" end
        local worth = v * (w[key] or 0)
        total = total + worth
        if parts and worth > 0 then parts[#parts + 1] = { key = key, amount = v, weight = w[key], value = worth } end
    end
    return total
end

-- The rating of an item for your spec, or nil when it is not gear or has no stats yet.
function G.Rating(link)
    local f = facts(link)
    if not f then return nil end
    return rate(link, f.loc == "INVTYPE_WEAPONOFFHAND")
end

-- What you can wear -------------------------------------------------------------------

-- Passive spells that show a weapon (w) or armor (a) type is learned, by item subclass.
local PROFICIENCY = { w0 = 196, w1 = 197, w2 = 264, w3 = 266, w4 = 198, w5 = 199, w6 = 200, w7 = 201, w8 = 202, w10 = 227,
                      w13 = 15590, w15 = 1180, w16 = 2567, w18 = 5011, w19 = 5009, a2 = 9077, a3 = 8737, a4 = 750, a6 = 9116 }
-- What each class can learn, for when the spellbook does not say.
local function set(...) local t = {} for _, v in ipairs({ ... }) do t[v] = true end return t end
local WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18), PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18), ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19), SHAMAN = set(0, 1, 4, 5, 10, 13, 15), MAGE = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19), DRUID = set(4, 5, 10, 13, 15),
}
local ARMOR = {
    WARRIOR = function(l) return l >= 40 and 4 or 3 end, PALADIN = function(l) return l >= 40 and 4 or 3 end,
    HUNTER = function(l) return l >= 40 and 3 or 2 end, SHAMAN = function(l) return l >= 40 and 3 or 2 end,
    ROGUE = function() return 2 end, DRUID = function() return 2 end,
}
local SHIELDS = set("WARRIOR", "PALADIN", "SHAMAN")

local function knows(spell)
    return ask((C_SpellBook and C_SpellBook.IsSpellKnown) or _G.IsPlayerSpell, spell) == true
end

local learned -- weapon and armor types from the spellbook; false when it does not list any
local function proficient(kind, sub)
    if learned == nil then
        learned = {}
        local any = false
        for key, spell in pairs(PROFICIENCY) do
            if knows(spell) then learned[key] = true; any = any or key:sub(1, 1) == "w" end
        end
        if not any then learned = nil end -- not loaded, or not reported on this client
    end
    if not (learned and PROFICIENCY[kind .. sub]) then return nil end
    if learned[kind .. sub] then return true end
    -- Wearing one proves it, whatever the spellbook says.
    for _, slot in ipairs(kind == "w" and { MAIN, OFF, RANGED } or { 5, 7, OFF }) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
        if link then
            local _, _, _, _, _, _, _, _, _, _, _, c, s = GetItemInfo(link)
            if c == (kind == "w" and 2 or 4) and s == sub then return true end
        end
    end
    return false
end

local function canDualWield()
    local v = ask(_G.CanDualWield)
    if v ~= nil then return v and true or false end
    return knows(674)
end

-- Does the item's tooltip have a red line (level, class, skill or type you lack)?
local function redLine(link)
    local data = C_TooltipInfo and ask(C_TooltipInfo.GetHyperlink, link)
    if type(data) ~= "table" or not data.lines or #data.lines == 0 then return nil end
    for _, line in ipairs(data.lines) do
        -- Still loading: that line is red too.
        if ns.Util.Usable(line.leftText) and line.leftText == RETRIEVING_ITEM_INFO then return nil end
        for _, side in ipairs({ "left", "right" }) do
            local c, text = line[side .. "Color"], line[side .. "Text"]
            if c and ns.Util.Usable(text) and text and text ~= "" and (c.r or 0) > 0.9 and (c.g or 1) < 0.3 and (c.b or 1) < 0.3 then return true end
        end
    end
    return false
end

-- Fishing poles, mining picks and the like: held as weapons, but tools.
local function tool(f) return f ~= nil and f.class == 2 and (f.sub == 20 or f.sub == 14) end

local wearCache = {}

-- Can your character wear this right now?
local function wearable(f)
    if wearCache[f.link] ~= nil then return wearCache[f.link] end
    local ok = f.req <= (ns.State.level or 1) and G.CouldWear(f.class, f.sub, f.loc)
    if ok then
        local red = redLine(f.link)
        if red == nil then
            -- The tooltip is still loading: a guess for now, asked again next time.
            return not (C_Item and ask(C_Item.IsUsableItem, f.link) == false)
        end
        ok = not red
    end
    wearCache[f.link] = ok and true or false
    return wearCache[f.link]
end

-- The same for an item link: nil when it is not gear, or not loaded.
function G.Wearable(link)
    local f = facts(link)
    if not f then return nil end
    return wearable(f)
end

-- Is this kind of weapon or armor for your class at your level? Needs no item loaded.
function G.CouldWear(kind, sub, loc)
    local cls, level, ok = class(), ns.State.level or 1, true
    local f = { class = kind, sub = sub, loc = loc }
    if loc and not SLOT_FOR[loc] then return false end
    if f.class == 2 then
        if f.sub == 20 or f.sub == 14 then return false end -- fishing poles and tools
        local known = proficient("w", f.sub)
        if known == nil then known = (WEAPONS[cls] or {})[f.sub] or false end
        ok = known
        -- A hunter's shots need a bow, gun or crossbow.
        if cls == "HUNTER" and f.sub == 16 then ok = false end
    elseif f.class == 4 then
        if f.sub == 6 then
            ok = SHIELDS[cls] or false
        elseif f.loc ~= "INVTYPE_CLOAK" and f.sub and f.sub >= 2 and f.sub <= 4 then
            local known = proficient("a", f.sub)
            if known == nil then known = f.sub <= (ARMOR[cls] and ARMOR[cls](level) or 1) end
            ok = known
        end
    end
    return ok and true or false
end

-- What you have ------------------------------------------------------------------------

local function wornLink(slot) return GetInventoryItemLink and GetInventoryItemLink("player", slot) or nil end

local function ilvl(link)
    if not link then return 0 end
    return ask(C_Item and C_Item.GetDetailedItemLevelInfo, link) or select(4, GetItemInfo(link)) or 0
end

-- The lowest item level you wear in the slots an item of this kind goes in.
function G.LowestWorn(loc)
    local low
    for _, slot in ipairs(loc and SLOT_FOR[loc] or {}) do
        local v = ilvl(wornLink(slot))
        if not low or v < low then low = v end
    end
    return low or 0
end

-- Gear in your bags: { facts + bag, slot, bound }.
local function bagGear()
    local C, out = C_Container, {}
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local info = C.GetContainerItemInfo(bag, slot)
            local link = type(info) == "table" and info.hyperlink
            local f = link and facts(link)
            if f then
                f.bag, f.slot, f.bound, f.locked, f.id = bag, slot, info.isBound == true, info.isLocked, info.itemID
                out[#out + 1] = f
            end
        end
    end
    return out
end

-- Weapons go by the pair: a two-hander is weighed against main hand plus off hand.
local MAINS = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_2HWEAPON = true }
local OFFS = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true, INVTYPE_WEAPON = true }

-- The best pair from `pool` (facts tables), optionally one that contains `must`.
local function bestHands(pool, must)
    local spec, dual = G.Spec(), canDualWield()
    local oldMain, oldOff = facts(wornLink(MAIN)), facts(wornLink(OFF))
    -- Keep to a shield as a tank with one on, and to a dagger where strikes need it.
    local needShield = spec and spec.shield and oldOff and oldOff.loc == "INVTYPE_SHIELD"
    local needDagger = spec and spec.dagger and oldMain and oldMain.sub == 15 and oldMain.class == 2
    local best
    local function try(m, o, total)
        if must and m ~= must and o ~= must then return end
        if not best or total > best.total + 0.001 then best = { main = m, off = o, total = total } end
    end
    local offs = {}
    for _, o in ipairs(pool) do
        -- What you hold stays in its hand: swapping hands would take one off first.
        if OFFS[o.loc] and o.worn ~= MAIN and (o.class ~= 2 or dual) and (not needShield or o.loc == "INVTYPE_SHIELD") then
            local v = rate(o.link, true)
            if v then offs[#offs + 1] = { o, v } end
        end
    end
    for _, m in ipairs(pool) do
        if MAINS[m.loc] and m.worn ~= OFF and (not needDagger or m.sub == 15) then
            local v = rate(m.link)
            if v then
                if m.loc == "INVTYPE_2HWEAPON" then
                    if not needShield then try(m, nil, v) end
                else
                    if not needShield then try(m, nil, v) end
                    for _, o in ipairs(offs) do if o[1] ~= m then try(m, o[1], v + o[2]) end end
                end
            end
        end
    end
    -- An off-hand item on its own counts when you hold no main hand weapon.
    if not oldMain then for _, o in ipairs(offs) do try(nil, o[1], o[2]) end end
    return best
end

local function wornHands()
    local total, pool = 0, {}
    for _, slot in ipairs({ MAIN, OFF }) do
        local f = facts(wornLink(slot))
        if f then
            local v = rate(f.link, slot == OFF)
            if not v then return nil end
            f.worn = slot
            pool[#pool + 1] = f
            total = total + v
        end
    end
    return total, pool
end

local function isUpgrade(gain, over)
    if gain >= MIN_GAIN then return gain >= over * MIN_SHARE end
    return gain >= SMALL_GAIN and gain >= over * BIG_SHARE
end

-- Compare an item with what you wear.
-- Returns { gain, over, rating, slot, upgrade, text } or nil when you cannot wear it.
-- `text` is the gain to show: "+5.2" rating, or "+4 item levels" without stats.
local compareCache = {}

local function compare(link)
    local f = facts(link)
    if not f or not wearable(f) then return nil end
    if tool(f) then return nil end
    local slots = SLOT_FOR[f.loc]
    if f.hands and f.loc == "INVTYPE_WEAPONOFFHAND" and not canDualWield() then return nil end
    local rating = rate(link, f.loc == "INVTYPE_WEAPONOFFHAND")
    local r = { rating = rating, slot = slots[1] }
    if rating then
        if f.hands then
            local over, pool = wornHands()
            if over then
                -- Something in your bags may fill the other hand; what it is worth
                -- without this item does not count as this item's gain.
                for _, b in ipairs(bagGear()) do
                    if b.hands and b.link ~= link and not tool(b) and wearable(b) then pool[#pool + 1] = b end
                end
                local without = bestHands(pool)
                if without and without.total > over then over = without.total end
                pool[#pool + 1] = f
                local best = bestHands(pool, f)
                if not best then return nil end
                r.slot = best.off == f and OFF or MAIN
                r.gain, r.over = best.total - over, over
            end
        else
            for _, slot in ipairs(slots) do
                local worn = wornLink(slot)
                local v = worn and rate(worn) or not worn and 0 or nil
                if not v then r.over = nil break end
                if not r.over or v < r.over then r.over, r.slot = v, slot end
            end
            if r.over then r.gain = rating - r.over end
        end
    end
    if r.gain then
        r.upgrade = isUpgrade(r.gain, r.over)
        -- Trinkets are mostly their effect, which has no stats to rate: only an empty slot is sure.
        if f.loc == "INVTYPE_TRINKET" then
            r.effect = true
            r.upgrade = wornLink(r.slot) == nil
        end
        r.text = string.format("%+.1f", r.gain)
        return r
    end
    -- No stats: by item level, against the weaker slot.
    if f.loc == "INVTYPE_WEAPON" and not canDualWield() then slots = { MAIN } end
    if f.hands and slots[1] == OFF then
        local main = facts(wornLink(MAIN))
        if main and main.loc == "INVTYPE_2HWEAPON" then slots = { MAIN } end
    end
    local mine = math.huge
    for _, slot in ipairs(slots) do
        local v = ilvl(wornLink(slot))
        if v < mine then mine, r.slot = v, slot end
    end
    r.gain, r.over, r.byLevel, r.rating = ilvl(link) - mine, mine, true, nil
    r.upgrade = r.gain >= MIN_ILVL
    r.text = string.format("%+d item levels", r.gain)
    return r
end

function G.Compare(link)
    if not link then return nil end
    local c = compareCache[link]
    if c == nil then
        c = compare(link) or false
        -- Without stats the item may still be loading: ask again next time.
        if c and not c.byLevel then compareCache[link] = c end
    end
    return c or nil
end

-- Forget what depends on your gear, bags, level or spec.
function G.Forget(all)
    wipe(compareCache)
    if all then wipe(wearCache); learned = nil end
end

-- The best quest reward for your spec: index and comparison. nil when none is an upgrade
-- you can use. A trinket's effect has no stats to rate, so one only counts in an empty slot.
function G.BestReward(count, linkFor)
    local best, pick = nil, nil
    for i = 1, count do
        local c = G.Compare(linkFor(i))
        if c then
            -- Ratings and item levels do not mix: a rated item goes before an unrated one.
            if c.upgrade and (not pick or (pick.byLevel and not c.byLevel)
                or ((pick.byLevel or false) == (c.byLevel or false) and c.gain > pick.gain)) then best, pick = i, c end
        end
    end
    return best, pick
end

-- Auto-equip ------------------------------------------------------------------------------

G.EQUIP = { "off", "quest", "all" }
G.EQUIP_NAMES = { off = "Off", quest = "Quest rewards", all = "Best in my bags" }

local STEP, SETTLE = 0.4, 1
local tries, told, ours = {}, {}, {}
local wornSeen = {}

local function leave() ns.char.gearLeave = ns.char.gearLeave or {} return ns.char.gearLeave end
local function questGear() ns.char.questGear = ns.char.questGear or {} return ns.char.questGear end
local function itemId(link) return link and tonumber(tostring(link):match("item:(%d+)")) or link end

-- Windows where moving items about would get in your way.
local BUSY = { "MerchantFrame", "BankFrame", "MailFrame", "TradeFrame", "AuctionFrame", "AuctionHouseFrame", "GuildBankFrame" }
-- `byHand`: you asked for it, so only what the game itself forbids counts.
local function busy(byHand)
    if InCombatLockdown() then return true end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return true end
    if (GetCursorInfo and GetCursorInfo()) or (SpellIsTargeting and SpellIsTargeting()) then return true end
    if byHand then return false end
    if ns.IsPaused() then return true end
    for _, name in ipairs(BUSY) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

-- A soulbound drop others may still be traded: equipping it ends that.
local function tradeable(f)
    local data = C_TooltipInfo and ask(C_TooltipInfo.GetBagItem, f.bag, f.slot)
    local text = _G.BIND_TRADE_TIME_REMAINING
    if type(data) ~= "table" or not data.lines or not text then return false end
    local start = text:match("^(.-)%%")
    if not start or start == "" then return false end
    for _, line in ipairs(data.lines) do
        if ns.Util.Usable(line.leftText) and line.leftText and line.leftText:find(start, 1, true) then return true end
    end
    return false
end

local AMMO = { [2] = "arrow", [18] = "arrow", [3] = "bullet" }

-- Bag gear auto-equip may use; upgrades that would bind to you are returned apart.
local function usableBagGear(mode)
    local out, unbound = {}, {}
    for _, f in ipairs(bagGear()) do
        local id = f.id or itemId(f.link)
        if not f.locked and not leave()[id] and (tries[f.link] or 0) < 2
            and (mode == "all" or questGear()[id]) and wearable(f) then
            local free = f.bound or f.bind == 0
            if free and not tradeable(f) then out[#out + 1] = f else unbound[#unbound + 1] = f end
        end
    end
    return out, unbound
end

-- The next item to put on: facts, slot, gain; or nil.
function G.NextEquip(mode)
    mode = mode or ns.profile.autoEquip
    if mode ~= "quest" and mode ~= "all" then return nil end
    local gear, unbound = usableBagGear(mode)
    local pick, slot, gain
    for _, f in ipairs(gear) do
        if not f.hands then
            local c = G.Compare(f.link)
            local ok = c and c.upgrade and not c.byLevel
            -- A gun is no use with a bag of arrows.
            if ok and c.slot == RANGED and class() == "HUNTER" then
                local worn = facts(wornLink(RANGED))
                if worn and AMMO[worn.sub] ~= AMMO[f.sub] then ok = false end
            end
            if ok and (not gain or c.gain > gain) then pick, slot, gain = f, c.slot, c.gain end
        end
    end
    if pick then return pick, slot, gain, unbound end
    -- Weapons last, as a pair, and never while you hold a tool such as a fishing pole.
    local held = facts(wornLink(MAIN))
    if tool(held) then return nil, nil, nil, unbound end
    local over, pool = wornHands()
    if over then
        for _, f in ipairs(gear) do
            if f.hands and not tool(f) then pool[#pool + 1] = f end
        end
        local best = bestHands(pool)
        if best and isUpgrade(best.total - over, over) then
            local g = best.total - over
            if best.main and best.main.bag then
                -- A two-hander sends the off hand to your bags.
                local room = best.off or not wornLink(OFF) or ns.Services.FreeSlots() > 0
                if room then return best.main, MAIN, g, unbound end
            elseif best.off and best.off.bag then
                return best.off, OFF, g, unbound
            end
        end
    end
    return nil, nil, nil, unbound
end

local scheduled = false
local onceMoved = 0
local once = false -- "Equip upgrades" was pressed: all upgrades, until none is left
local run
local function mode() return once and "all" or ns.profile and ns.profile.autoEquip or "off" end

function G.Schedule(delay)
    if scheduled or mode() == "off" then return end
    scheduled = true
    C_Timer.After(delay or SETTLE, function() scheduled = false; run() end)
end

-- Put one item on. `manual`: you pressed the button, so the game may ask about binding.
local function equip(f, slot, gain, manual)
    local C = C_Container
    if not (C and C.PickupContainerItem and EquipCursorItem) then return false end
    if not manual then tries[f.link] = (tries[f.link] or 0) + 1 end
    local now = GetTime()
    ours[slot] = now + 3
    if f.hands then ours[MAIN], ours[OFF] = now + 3, now + 3 end
    C.PickupContainerItem(f.bag, f.slot)
    EquipCursorItem(slot)
    -- Dropping an unbound item now would cancel the game's own question about it.
    if (f.bound or not manual) and GetCursorInfo and GetCursorInfo() and ClearCursor then ClearCursor() end
    C_Timer.After(STEP, function()
        if wornLink(slot) == f.link then
            tries[f.link] = nil
            -- Done: a change from here on is yours, or another addon's.
            ours[slot] = nil
            if f.hands then ours[MAIN], ours[OFF] = nil, nil end
            questGear()[f.id or itemId(f.link)] = nil
            if ns.profile.autoQuestChat then ns.Print(string.format("Equipped %s (+%.1f).", f.link, gain)) end
        end
        G.Schedule(STEP)
    end)
    return true
end

run = function()
    if mode() == "off" then return end
    if busy(once) then once = false return end
    local f, slot, gain, unbound = G.NextEquip(mode())
    if f then
        if not equip(f, slot, gain) then once = false end
        onceMoved = onceMoved + 1
        return
    end
    if once then
        once = false
        if onceMoved == 0 then ns.Print("Nothing to put on by itself. Use the Equip button of an item to put it on anyway.") end
        return
    end
    -- Say once about upgrades that are yours to decide on.
    for _, u in ipairs(unbound or {}) do
        local c = not told[u.link] and G.Compare(u.link)
        if c and c.upgrade and not c.byLevel then
            told[u.link] = true
            ns.Print(string.format("%s in your bags is an upgrade (%s). Putting it on would bind it to you or end its trade time, so that is up to you (/ws gear).", u.link, c.text))
        end
    end
end

local NOT_NOW = "Gear can't be changed right now (combat, dead, or something on the cursor)."

-- The Equip button of one upgrade from G.Upgrades.
function G.EquipUpgrade(u)
    if busy(true) then return false, NOT_NOW end
    -- The bags may have moved since the window was filled in.
    local info = C_Container.GetContainerItemInfo(u.item.bag, u.item.slot)
    if type(info) ~= "table" or info.hyperlink ~= u.item.link or info.isLocked then return false, "That item has moved. Try again." end
    leave()[u.item.id or itemId(u.item.link)] = nil
    return equip(u.item, u.slot, u.gain, true), "Your game client does not let addons equip items."
end

-- Every soulbound upgrade in your bags, whatever auto-equip is set to.
function G.EquipAll()
    if busy(true) then return false, NOT_NOW end
    wipe(tries)
    once, onceMoved = true, 0
    run()
    return true
end
G.Run = function() run() end

-- Remember what a quest hands out, so "Quest rewards" knows it in your bags.
ns.On("QUEST_COMPLETE", function()
    if ns.profile.autoEquip ~= "quest" or not GetQuestItemLink then return end
    for _, kind in ipairs({ "choice", "reward" }) do
        local count = kind == "choice" and GetNumQuestChoices or GetNumQuestRewards
        for i = 1, count and count() or 0 do
            local link = GetQuestItemLink(kind, i)
            if facts(link) then questGear()[itemId(link)] = true end
        end
    end
end)

local function noteWorn()
    for slot = 1, 18 do wornSeen[slot] = wornLink(slot) or false end
end

-- You changed a piece yourself for something weaker: leave the old one off.
ns.On("PLAYER_EQUIPMENT_CHANGED", function(slot)
    G.Forget()
    if type(slot) ~= "number" then return end
    local new, old = wornLink(slot), wornSeen[slot]
    wornSeen[slot] = new or false
    if not ns.char then return end
    if new then leave()[itemId(new)] = nil end
    if old and old ~= new and not (ours[slot] and ours[slot] >= GetTime()) then
        local a, b = rate(old, slot == OFF), new and rate(new, slot == OFF) or 0
        if a and b and a > b then leave()[itemId(old)] = true end
    end
    G.Schedule()
end)

ns.On("BAG_UPDATE_DELAYED", function() G.Forget(); G.Schedule() end)
-- pcall: a client that does not know one of these events raises an error.
for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "MERCHANT_CLOSED", "BANKFRAME_CLOSED",
                         "MAIL_CLOSED", "TRADE_CLOSED", "AUCTION_HOUSE_CLOSED", "WS_PAUSE" }) do
    pcall(ns.On, event, function() G.Schedule() end)
end
ns.On("PLAYER_LEVEL_UP", function() G.Forget(true); wipe(tries); G.Schedule(2) end)
pcall(ns.On, "SPELLS_CHANGED", function() G.Forget(true) end)
ns.On("PLAYER_ENTERING_WORLD", function() noteWorn(); detected = nil; G.Forget(true); G.Schedule(5) end)

local function specChanged()
    detected = nil
    G.Forget()
    if ns.Rewards then wipe(ns.Rewards.cache) end
    wipe(tries)
    G.Schedule()
    ns.Fire("WS_GEAR")
end
for _, event in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED" }) do pcall(ns.On, event, specChanged) end

-- Choose the spec yourself, or "auto".
function G.SetSpec(key)
    if key ~= "auto" and not specByKey(key) then return false end
    ns.char.gearSpec = key ~= "auto" and key or nil
    specChanged()
    return true
end

function G.SetEquip(mode)
    if not G.EQUIP_NAMES[mode] then return false end
    ns.profile.autoEquip = mode
    wipe(tries)
    noteWorn()
    ns.Fire("WS_GEAR")
    G.Schedule(0.1)
    return true
end

-- Let auto-equip use items again that you had taken off.
function G.ResetLeft()
    wipe(leave()); wipe(tries); wipe(told)
    G.Schedule(0.1)
end

-- Tooltips --------------------------------------------------------------------------------

local SPEC_FROM = { chosen = "your choice", talents = "from your talents", default = "leveling default until your talents show one" }

-- Lines for an item's tooltip: text, or nil when there is nothing to say.
function G.TooltipLine(link)
    local spec = G.Spec()
    local rating = spec and G.Rating(link)
    if not rating or tool(facts(link)) then return nil end
    local text = string.format("Waystride: %.1f for %s", rating, spec.name)
    for _, slot in ipairs(SLOT_FOR[facts(link).loc]) do if wornLink(slot) == link then return text end end
    local c = G.Compare(link)
    if not c then return text .. " |cffff6060(you can't use it)|r" end
    if c.byLevel then return text end
    if c.effect then return text .. " |cffaaaaaa(its effect is not rated)|r" end
    return text .. string.format(" |cff%s(%s)|r", c.upgrade and "4dff66" or c.gain < 0 and "ff8060" or "aaaaaa", c.text)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip)
        if (tip ~= GameTooltip and tip ~= ItemRefTooltip) or not (ns.profile and ns.char and ns.profile.gearTooltip) then return end
        local ok, line = pcall(function()
            local get = (TooltipUtil and TooltipUtil.GetDisplayedItem) or tip.GetItem
            local _, link = get(tip)
            if ns.Util.Usable(link) and link then return G.TooltipLine(link) end
        end)
        if ok and line then tip:AddLine(line, 0.44, 0.72, 1) end
    end)
end

-- For the gear window ---------------------------------------------------------------------

local STAT_NAMES = { STR = "Strength", AGI = "Agility", STA = "Stamina", INT = "Intellect", SPI = "Spirit", ARMOR = "Armor", AP = "Attack power",
    RAP = "Ranged attack power", FERALAP = "Feral attack power", DPS = "Weapon DPS", OFFDPS = "Off hand DPS", RDPS = "Ranged DPS",
    SP = "Spell damage", HEAL = "Healing", MP5 = "Mana per 5 sec", CRIT = "Crit %", SPELLCRIT = "Spell crit %", HIT = "Hit %", SPELLHIT = "Spell hit %",
    HASTE = "Haste %", EXP = "Expertise %", DODGE = "Dodge %", PARRY = "Parry %", BLOCK = "Block %", BLOCKVALUE = "Block value", DEF = "Defense",
    ARCANE = "Arcane damage", FIRE = "Fire damage", FROST = "Frost damage", HOLY = "Holy damage", NATURE = "Nature damage", SHADOW = "Shadow damage" }

-- The stats that make up a rating, the biggest first: { name, amount, weight, value }.
function G.Breakdown(link, off)
    local f, parts = facts(link), {}
    if not f or not rate(link, off, nil, parts) then return nil end
    for _, p in ipairs(parts) do p.name = STAT_NAMES[p.key] or p.key end
    table.sort(parts, function(a, b) return a.value > b.value end)
    return parts
end

-- What you wear: slot -> { link, rating }, and the total.
function G.Worn()
    local out, total = {}, 0
    for slot = 1, 18 do
        local link = slot ~= 4 and wornLink(slot)
        if link then
            out[slot] = { link = link, rating = rate(link, slot == OFF) }
            total = total + (out[slot].rating or 0)
        end
    end
    return out, total
end

-- The best upgrade in your bags per slot: slot -> { item, slot, gain, text, left }.
-- Second result: true while some items have no stats yet.
function G.Upgrades()
    local out, waiting = {}, false
    for _, f in ipairs(bagGear()) do
        local c = G.Compare(f.link)
        if c and c.byLevel then waiting = true end
        local have = c and out[c.slot]
        if c and c.upgrade and not c.byLevel and (not have or c.gain > have.gain) then
            out[c.slot] = { item = f, slot = c.slot, gain = c.gain, text = c.text, left = leave()[f.id or itemId(f.link)] == true }
        end
    end
    return out, waiting
end

function G.HasLeft() return next(leave()) ~= nil end

-- /ws gear list ----------------------------------------------------------------------------------

G.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
                     [10] = "Hands", [11] = "Ring 1", [12] = "Ring 2", [13] = "Trinket 1", [14] = "Trinket 2", [15] = "Back",
                     [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
local SLOT_NAMES = G.SLOT_NAMES

function G.Status()
    local spec, from = G.Spec()
    if not spec then return { "No gear ratings for this class." } end
    local out = { string.format("Gear rated for %s (%s). Auto-equip: %s.", spec.name, SPEC_FROM[from], G.EQUIP_NAMES[ns.profile.autoEquip] or "Off") }
    local total = 0
    for slot = 1, 18 do
        if SLOT_NAMES[slot] then
            local link = wornLink(slot)
            local v = link and rate(link, slot == OFF)
            if v then total = total + v end
            if link then out[#out + 1] = string.format("  %s: %s  %s", SLOT_NAMES[slot], link, v and string.format("%.1f", v) or "not rated") end
        end
    end
    out[#out + 1] = string.format("Total: %.1f", total)
    local ups = {}
    for _, f in ipairs(bagGear()) do
        local c = G.Compare(f.link)
        if c and c.upgrade then ups[#ups + 1] = { f, c } end
    end
    table.sort(ups, function(a, b) return a[2].gain > b[2].gain end)
    for _, u in ipairs(ups) do
        local kept = leave()[u[1].id or itemId(u[1].link)] and ", left off because you took it off" or not u[1].bound and ", not bound yet" or ""
        out[#out + 1] = string.format("  Upgrade in your bags: %s (%s%s)", u[1].link, u[2].text, kept)
    end
    return out
end

ns.loaded.Gear = true

-- Supplies: items a quest a few levels ahead will ask for. It keeps grey ones from being
-- sold, says so in the item's tooltip and once in chat when you first carry one, and
-- offers what a merchant in town sells for such a quest while you are there anyway.

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local Su = { wanted = {}, shops = {}, ready = false }
ns.Supplies = Su

local AHEAD = 5              -- levels
local ABOVE = 8              -- a quest's own level may be this much above yours
local HERE = 60              -- yards from the step to a merchant
local VENDORS = 20

local function count(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
    return U.Usable(n) and type(n) == "number" and n or 0
end

-- A quest you can expect to do: one the planner takes at that level, or that only waits
-- for an earlier quest or a few more levels.
local function expected(id, later, level)
    if ns.State.active[id] then return true end
    local okCall, ok, why = U.Try(ns.Filter.Check, id, later)
    if not okCall then return false end
    why = tostring(why)
    if not ok and not (why:find("^prerequisite") or why:find("^quest level") or why:find("waits for level", 1, true)) then return false end
    local rec = ns.Data.Get(id)
    return rec ~= nil and (rec.scales or (rec.level or 0) <= level + ABOVE) or false
end

-- Which items the quests up to a few levels above you ask for.
local function build()
    local LQ, level = ns.LibQuestieDB, ns.State.level
    local wanted, shops = {}, {}
    for id, idx in pairs(ns.Data.index) do
        -- Race, class, faction and level range; grey ones will not be done.
        local later = math.max(level, math.min(idx.minLevel or 1, level + AHEAD))
        if ns.State.active[id] or ns.Filter.Prefilter(id, idx, later) then
            local okO, objectives = pcall(LQ.Quest.objectives, id)
            local items = okO and type(objectives) == "table" and objectives[3]
            for _, o in ipairs(items and #items > 0 and expected(id, later, level) and items or {}) do
                if o[1] then
                    wanted[o[1]] = wanted[o[1]] or {}
                    table.insert(wanted[o[1]], { quest = id, level = idx.minLevel or 1 })
                end
            end
        end
        U.Yield()
    end
    -- Where to buy the ones only merchants have.
    for item, list in pairs(wanted) do
        table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.quest < b.quest end)
        local okV, vendors = pcall(LQ.Item.vendors, item)
        if okV and type(vendors) == "table" and #vendors > 0 then
            local okD, drops = pcall(LQ.Item.npcDrops, item)
            if not (okD and type(drops) == "table" and #drops > 0) then
                for i = 1, math.min(#vendors, VENDORS) do
                    local info = ns.NpcIndex.info[vendors[i]]
                    if info and ns.NpcIndex.FriendlyTo(info.friendly, ns.State.faction) then
                        shops[#shops + 1] = { item = item, npc = vendors[i], point = ns.Geo.SpawnCenter(LQ.Npc.spawns(vendors[i])) }
                    end
                end
            end
        end
        U.Yield()
    end
    return { wanted = wanted, shops = shops }
end

function Su.Build(sync)
    local function done(r) Su.wanted, Su.shops, Su.ready = r.wanted, r.shops, true end
    if sync then done(U.RunSync(build)) else U.RunAsync("supplies", build, done, 2) end
end

-- The first quest that wants an item: { quest, name, level, need }, or nil. need is nil
-- when the data does not say how many. Repeatable hand-ins and battlegrounds do not count.
function Su.For(item)
    if not item or not ns.profile.keepItems then return nil end
    for _, w in ipairs(Su.wanted[item] or {}) do
        local S = ns.State
        if not S.completed[w.quest] and not ns.char.skipped[w.quest] then
            local rec = ns.Data.Get(w.quest)
            local usual = rec and not rec.handIn and (S.active[w.quest] or not ns.Filter.IsPvP(rec))
            for _, o in ipairs(usual and rec.objectives or {}) do
                if o.kind == "item" and o.id == item then
                    return { quest = w.quest, name = rec.name, level = w.level, need = not o.guessed and o.need or nil, active = S.active[w.quest] ~= nil }
                end
            end
        end
    end
    return nil
end

-- How many are still missing. One when only the quest itself says how many.
local function missingOf(w, item)
    if not w then return 0 end
    return math.max(0, (w.need or 1) - count(item))
end

function Su.TooltipLine(item)
    local w = Su.For(item)
    if not w or w.active then return nil end
    return string.format("Keep %s: for %s%s", w.need and w.need > 1 and w.need or "it", w.name, w.level > ns.State.level and string.format(" (level %d)", w.level) or "")
end

-- What to buy from the merchants near a point: { { item, need, quest, npc } }.
function Su.Near(point)
    local out = {}
    for _, s in ipairs(point and Su.shops or {}) do
        if s.point and ns.Geo.Distance(point, s.point) <= HERE then
            local w = Su.For(s.item)
            local missing = w and not w.active and missingOf(w, s.item) or 0
            if missing > 0 then
                local twice = false
                for _, o in ipairs(out) do if o.item == s.item then twice = true end end
                if not twice then out[#out + 1] = { item = s.item, need = missing, quest = w, npc = s.npc } end
            end
        end
    end
    return out
end

function Su.CardLine(step)
    if step.anywhere or not step.point then return nil end
    local e = Su.Near(step.point)[1]
    if not e then return nil end
    return string.format("|cff9fe08fWhile here: buy %s%s from %s for %s%s|r", e.quest.need and e.need .. " " or "", tostring(ns.Data.ItemName(e.item)), tostring(ns.Data.NpcName(e.npc)),
        e.quest.name, e.quest.level > ns.State.level and string.format(" (level %d)", e.quest.level) or "")
end

-- Of the items a merchant has (index -> { id, name, link }): what a later quest needs.
function Su.AtMerchant(items)
    local out = {}
    for i, info in pairs(items) do
        local w = info.id and Su.For(info.id)
        local missing = missingOf(w, info.id)
        -- Only things sold for plain money, and only what the quest cannot get elsewhere.
        local listed = false
        for _, s in ipairs(Su.shops) do if s.item == info.id then listed = true break end end
        if missing > 0 and listed and not info.hasExtendedCost then
            out[#out + 1] = { index = i, qty = missing, link = missing .. " " .. tostring(info.link or info.name), text = "for " .. w.name }
        end
    end
    table.sort(out, function(a, b) return a.index < b.index end)
    return out
end

-- Say it once when you first carry something a later quest wants.
function Su.CheckBags()
    local C = C_Container
    if not Su.ready or not ns.char or not ns.profile.keepItems or not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return end
    ns.char.keepSaid = ns.char.keepSaid or {}
    for bag = 0, 4 do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local info = C.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if U.Usable(id) and id and Su.wanted[id] and not ns.char.keepSaid[id] then
                local line = Su.TooltipLine(id)
                if line then
                    ns.char.keepSaid[id] = true
                    ns.Print(tostring(info.hyperlink or ns.Data.ItemName(id)) .. ": " .. line:sub(1, 1):lower() .. line:sub(2) .. ".")
                end
            end
        end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
        if (tip ~= GameTooltip and tip ~= ItemRefTooltip) or not ns.profile or not ns.char then return end
        local ok, line = pcall(function() return U.Usable(data and data.id) and Su.TooltipLine(data.id) end)
        if ok and line then tip:AddLine(line, 0.6, 0.88, 0.56) end
    end)
end

local function rebuild() if ns.Data.indexed and ns.NpcIndex.ready then Su.Build() end end
ns.On("WS_NPC_INDEX_READY", rebuild)
ns.On("WS_INDEX_READY", rebuild)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(5, rebuild) end)
ns.On("BAG_UPDATE_DELAYED", function() Su.CheckBags() end)

ns.loaded.Supplies = true

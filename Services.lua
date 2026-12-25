-- Services: stops the route needs besides quests.
--   Train: at even levels, a trip to your class trainer when you are close to one;
--   with training first on, whenever training is due and at any distance.
--   Vendor and repair: when bags are nearly full or gear is nearly broken.
--   Sell: when bags are full, the closest merchant goes to the front of the route.
--   End of session: with a time budget set, the route ends at an innkeeper so you
--   log out rested.
-- These are inserted where they cost the least time.

local _, ns = ...
if ns.disabled then return end

local Geo = ns.Geo
local Sv = {}
ns.Services = Sv

local trainersByClass = {}

local function trainers(classFile)
    if trainersByClass[classFile] then return trainersByClass[classFile] end
    local out = {}
    local raw = ns.TravelData and ns.TravelData.trainers and ns.TravelData.trainers[classFile]
    for line in string.gmatch(raw or "", "[^\n]+") do
        local id, fac, map, x, y, name = line:match("^(%d+)\t(%d+)\t(%d+)\t([%d.]+)\t([%d.]+)\t(.+)$")
        if id then
            out[#out + 1] = { npc = tonumber(id), faction = tonumber(fac), map = tonumber(map),
                              x = tonumber(x), y = tonumber(y), name = name }
        end
    end
    trainersByClass[classFile] = out
    return out
end

function Sv.NearestTrainer(point, level)
    local S = ns.State
    local fac = S.faction == "Alliance" and 1 or 2
    local best, bestT
    for _, t in ipairs(trainers(S.classFile)) do
        if t.faction == 3 or t.faction == fac then
            local p = Geo.FromUiMap(t.map, t.x, t.y)
            if p and point and p.c == point.c then
                local tt = Geo.TravelTime(point, p, level)
                if not bestT or tt < bestT then
                    p.name, p.npc, p.who = t.name, t.npc, "npc"
                    p.area = Geo.AreaForUiMap(t.map)
                    best, bestT = p, tt
                end
            end
        end
    end
    return best, bestT
end

function Sv.NeedsTraining(level)
    if not ns.profile.trainStops then return false end
    if level < 4 then return false end
    if level % 2 ~= 0 then
        -- Training first: spells missed at the last even level are still waiting.
        if not ns.profile.trainFirst then return false end
        level = level - 1
    end
    return (ns.char.trainedLevel or 0) < level
end

-- The class training stop when it is due and a trainer is known, or nil.
function Sv.TrainStep(from, level)
    if not Sv.NeedsTraining(level) then return nil end
    local p = Sv.NearestTrainer(from, level)
    if not p then return nil end
    return { quest = Sv.TRAIN, kind = "train", point = p, work = 40,
             title = "Class training", action = "Train new spells with " .. tostring(p.name) }
end

-- Is this the class training stop, with training set to come first?
function Sv.LeadsRoute(step)
    return step.quest == Sv.TRAIN and ns.profile.trainFirst == true
end

function Sv.FreeSlots()
    local free = 0
    local getFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if not getFree then return 99 end
    -- Right after login the bags may not be loaded yet, which is not the same as full.
    local getSlots = C_Container and C_Container.GetContainerNumSlots
    if getSlots and (getSlots(0) or 0) == 0 then return 99 end
    for bag = 0, 4 do
        -- Quivers, ammo pouches and herb bags do not hold loot: only plain bags count.
        local n, family = getFree(bag)
        if ns.Util.Usable(n) and n and (family == nil or family == 0) then free = free + n end
    end
    return free
end

function Sv.LowestDurability()
    if not GetInventoryItemDurability then return 1 end
    local low = 1
    for slot = 1, 18 do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and max > 0 then low = math.min(low, cur / max) end
    end
    return low
end

-- Special steps use negative quest IDs so the planner keeps them apart.
Sv.TRAIN, Sv.VENDOR, Sv.REST = -1, -2, -3
Sv.SELL = -7

-- Sell when full -----------------------------------------------------------------------
-- Starts when the last bag slot fills and ends at a merchant, or once more slots are
-- free than "Vendor when free slots drop to". After a merchant visit or a skip it stays
-- quiet until a slot has been free again, so bags full of things you keep do not nag.
Sv.selling = false
local armed = true

local function greyItems()
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return 0 end
    local n = 0
    for bag = 0, 4 do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local info = C.GetContainerItemInfo(bag, slot)
            if info and info.quality == 0 and not info.hasNoValue then n = n + 1 end
        end
    end
    return n
end

-- The stop at the closest merchant while bags are full, or nil.
function Sv.SellStep(from, level)
    if not Sv.selling or not from or not ns.NpcIndex.ready then return nil end
    local svc = ns.NpcIndex.NearestService(from, "VENDOR", level, ns.State.faction)
    if not svc then return nil end
    local grey = greyItems()
    local what = grey > 0 and string.format("Sell %d grey item%s", grey, grey == 1 and "" or "s") or "Sell what you do not need"
    return { quest = Sv.SELL, kind = "sell", point = svc.point, work = 45, title = "Bags full",
             action = what .. " to " .. tostring(svc.name) }
end

local function setSelling(on)
    if Sv.selling == on then return end
    Sv.selling = on
    local plan = ns.Planner.plan
    if plan and ns.Planner.PlaceSell(plan) then ns.Fire("WS_PLAN_UPDATED", plan) end
end

function Sv.CheckBags()
    local free = Sv.FreeSlots()
    if free > 0 then armed = true end
    if not (ns.profile.vendorStops and ns.profile.sellWhenFull) or free > ns.profile.minFreeSlots then
        setSelling(false)
    elseif free == 0 and armed then
        setSelling(true)
    end
end

-- Merchant visited or card skipped: quiet until a slot has been free again.
function Sv.SellDone()
    armed = false
    setSelling(false)
end

ns.On("BAG_UPDATE_DELAYED", function() if ns.profile then Sv.CheckBags() end end)

-- Add service stops to a finished route. insert(route, stops) is the planner's
-- cheapest-insertion function and returns the new route and the seconds it added.
-- Optional stops only join when the detour is within the limit; the rest wait in
-- Sv.deferred for the info window ("next time you are near").
function Sv.Add(route, from, level, insertRaw)
    local S = ns.State
    local anchor = from
    Sv.deferred = {}
    local limit = ns.profile.serviceDetourSeconds or 420
    local function insert(r, stops, factor)
        local nr, added = insertRaw(r, stops)
        if added and added > limit * (factor or 1) then
            Sv.deferred[#Sv.deferred + 1] = { step = stops[1], seconds = added }
            return r
        end
        return nr
    end
    -- With training first on, the planner puts this stop at the front itself.
    if not ns.profile.trainFirst then
        local step = Sv.TrainStep(anchor, level)
        if step then route = insert(route, { step }, 2) end
    end
    if ns.profile.vendorStops then
        local free, dura = Sv.FreeSlots(), Sv.LowestDurability()
        local need = (dura <= 0.25) and "REPAIR" or ((free <= ns.profile.minFreeSlots) and "VENDOR" or nil)
        -- Bags full: the sell stop already leads the route.
        if need == "VENDOR" and Sv.selling then need = nil end
        if need and ns.NpcIndex.ready then
            local svc = ns.NpcIndex.NearestService(anchor, need, level, S.faction)
            if svc then
                local why = need == "REPAIR" and string.format("Repair (gear at %d%%)", dura * 100)
                    or string.format("Sell junk (%d bag slot%s free)", free, free == 1 and "" or "s")
                route = insert(route, { { quest = Sv.VENDOR, kind = "vendor", point = svc.point, work = 45,
                    title = need == "REPAIR" and "Repair" or "Vendor", action = why .. " at " .. tostring(svc.name) } })
            end
        end
    end
    -- Profession training and learning, and restocks at the right kind of vendor.
    if ns.Professions then
        -- Opted-in rank-ups may be far away (Booty Bay, Arathi): no detour limit.
        for _, stop in ipairs(ns.Professions.Stops(anchor, level)) do
            route = insert(route, { stop }, stop.rankUp and math.huge or nil)
        end
    end
    if ns.Shopping then
        for _, stop in ipairs(ns.Shopping.Stops(anchor, level)) do
            -- Out of something entirely is worth a longer trip.
            route = insert(route, { stop }, stop.urgent and 2 or 1)
        end
    end
    if (ns.profile.sessionMinutes or 0) > 0 and ns.NpcIndex.ready then
        local last = route[#route] and route[#route].point or from
        local inn = ns.NpcIndex.NearestService(last, "INNKEEPER", level, S.faction)
        if inn then
            route[#route + 1] = { quest = Sv.REST, kind = "rest", point = inn.point, work = 0,
                title = "End of session", action = "Log out at " .. tostring(inn.name) .. " to gain rested XP" }
        end
    end
    return route
end

ns.On("TRAINER_SHOW", function()
    -- Profession trainers do not count.
    if IsTradeskillTrainer and IsTradeskillTrainer() then return end
    ns.char.trainedLevel = UnitLevel("player")
    ns.Fire("WS_PROGRESS")
end)

ns.On("MERCHANT_SHOW", function()
    Sv.visitedMerchant = true
    Sv.SellDone()
    ns.Fire("WS_PROGRESS")
end)

ns.loaded.Services = true

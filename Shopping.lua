-- Shopping: restocks, vendor upgrades, junk and repairs.
--
-- Restocks: food, water (mana users), ammunition (hunters), pet food the pet
-- eats (hunters, from QuestieDB's pet diets), and class reagents. When any falls
-- below a quarter of its target, the route adds a stop at the right kind of
-- vendor. At a merchant, Waystride buys back up to the target, the best version
-- your level can use, within a share of your gold (setting).
-- Upgrades: at any merchant, gear that is a clear upgrade your class should wear
-- is listed beside the merchant window with a Buy button. Never bought for you.
-- Also sells grey items and repairs (settings).

local _, ns = ...
-- The Midnight client moved GetItemInfo into C_Item.
local function GetItemInfo(item)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if f then return f(item) end
end
if ns.disabled then return end

local Sh = {}
ns.Shopping = Sh

-- itemId, level. Classic vendor tiers.
local FOOD = {
    { 4540, 1 }, { 4541, 5 }, { 4542, 15 }, { 4544, 25 }, { 4601, 35 }, { 8950, 45 },   -- bread
    { 117, 1 }, { 2287, 5 }, { 3770, 15 }, { 3771, 25 }, { 4599, 35 }, { 8952, 45 },    -- meat
    { 4536, 1 }, { 4537, 5 }, { 4538, 15 }, { 4539, 25 }, { 4602, 35 }, { 8953, 45 },   -- fruit
    { 2070, 1 }, { 414, 5 }, { 422, 15 }, { 1707, 25 }, { 3927, 35 }, { 8932, 45 },     -- cheese
    { 4604, 1 }, { 4605, 5 }, { 4606, 15 }, { 4607, 25 }, { 4608, 35 }, { 8948, 45 },   -- fungus
    { 787, 1 }, { 4592, 5 }, { 4593, 15 }, { 4594, 25 }, { 21552, 35 }, { 8957, 45 },   -- fish
}
local WATER = { { 159, 1 }, { 1179, 5 }, { 1205, 15 }, { 1708, 25 }, { 1645, 35 }, { 8766, 45 } }
local ARROWS = { { 2512, 1 }, { 2515, 10 }, { 3030, 25 }, { 11285, 40 } }
local BULLETS = { { 2516, 1 }, { 2519, 10 }, { 3033, 25 }, { 11284, 40 } }
local REAGENTS = {
    ROGUE = { { 5140, 22, 10, "Flash Powder" } },
    MAGE = { { 17031, 20, 5, "Rune of Teleportation" }, { 17020, 56, 20, "Arcane Powder" } },
    PRIEST = { { 17028, 48, 20, "Holy Candle" } },
    PALADIN = { { 17033, 30, 5, "Symbol of Divinity" } },
    SHAMAN = { { 17030, 30, 3, "Ankh" } },
    DRUID = { { 17034, 20, 3, "Maple Seed" } },
}

-- Vendor titles for each need (from QuestieDB NPC subnames).
local VENDOR_TITLES = {
    food = { "Food & Drink", "Baker", "Butcher", "Bartender", "Innkeeper", "Cook", "Fruit" },
    water = { "Food & Drink", "Bartender", "Innkeeper" },
    ammo = { "Bowyer", "Gunsmith", "General Goods", "General Supplies", "Ammunition" },
    petfood = { "Food & Drink", "Baker", "Butcher", "Innkeeper", "Fruit", "Fisherman", "Cook" },
    reagent = { "Reagent", "Trade Supplies", "General Goods" },
}

local function inBags(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
    return ns.Util.Usable(n) and n or 0
end

-- Bought a moment ago, by Waystride or any other addon, and maybe not in the bags
-- yet: [id] = { base = in the bags before, n = ordered since, at = time }. Without
-- it, a merchant event that fires twice, or a second restocking addon, buys twice.
local ordered = {}
local ARRIVES = 5   -- seconds; after that the bags tell the truth

local function onTheWay(id)
    local o = ordered[id]
    local age = o and GetTime() - o.at
    if age and (age < 0 or age > ARRIVES) then ordered[id], o = nil, nil end
    return o
end

local function itemCount(id)
    local n, o = inBags(id), onTheWay(id)
    return o and math.max(n, o.base + o.n) or n
end

function Sh.Ordered(index, qty)
    local id = GetMerchantItemID and GetMerchantItemID(index)
    if not id then return end
    local o = onTheWay(id)
    if not o then
        o = { base = inBags(id), n = 0 }
        ordered[id] = o
    end
    o.n, o.at = o.n + (qty or 1), GetTime()
end
if hooksecurefunc and BuyMerchantItem then hooksecurefunc("BuyMerchantItem", Sh.Ordered) end

local function totalOf(list)
    local n = 0
    for _, e in ipairs(list) do n = n + itemCount(e[1]) end
    return n
end

local function isManaUser()
    local cls = ns.State.classFile
    return cls ~= "WARRIOR" and cls ~= "ROGUE"
end

local function rangedAmmo()
    if ns.State.classFile ~= "HUNTER" then return nil end
    local link = GetInventoryItemLink and GetInventoryItemLink("player", 18)
    if not link then return ARROWS end
    local subclass = select(13, GetItemInfo(link))
    -- Weapon subclasses: 2 bows, 18 crossbows use arrows; 3 guns use bullets.
    if subclass == 3 then return BULLETS end
    return ARROWS
end

-- Item IDs the hunter's pet eats.
local function petFoodIds()
    if ns.State.classFile ~= "HUNTER" then return nil end
    local data = ns.LibQuestieDB.Support.Get("PetFood")
    if not data then return nil end
    local ids = {}
    local names = (C_PetInfo and C_PetInfo.GetPetFoodTypes and C_PetInfo.GetPetFoodTypes())
        or (GetPetFoodTypes and { GetPetFoodTypes() }) or {}
    for _, name in ipairs(names) do
        local t = data.foodTypesByName and data.foodTypesByName[name]
        for _, id in ipairs(t and data.itemIdsByFoodType[t] or {}) do ids[id] = true end
    end
    if next(ids) == nil then return nil end
    return ids
end

-- What is low: { {need, label, have, target, vendor} }
function Sh.Needs()
    local p = ns.profile
    local out = {}
    local function add(key, label, have, target)
        if target > 0 and have < target * 0.25 then
            out[#out + 1] = { need = key, label = label, have = have, target = target }
        end
    end
    add("food", "food", totalOf(FOOD), p.foodTarget or 0)
    if isManaUser() then add("water", "water", totalOf(WATER), p.waterTarget or 0) end
    local ammo = rangedAmmo()
    if ammo then add("ammo", ammo == BULLETS and "bullets" or "arrows", totalOf(ammo), p.ammoTarget or 0) end
    local pet = petFoodIds()
    if pet and UnitExists and UnitExists("pet") then
        local have = 0
        for id in pairs(pet) do have = have + itemCount(id) end
        add("petfood", "pet food", have, p.petFoodTarget or 0)
    end
    for _, r in ipairs(REAGENTS[ns.State.classFile] or {}) do
        if (ns.State.level or 1) >= r[2] then add("reagent", r[4], itemCount(r[1]), r[3]) end
    end
    return out
end

local function titleMatch(keys)
    return function(rec)
        local sub = rec.sub
        if not sub then return false end
        for _, k in ipairs(keys) do
            for _, t in ipairs(VENDOR_TITLES[k] or {}) do
                if sub:find(t, 1, true) then return true end
            end
        end
        return false
    end
end

-- Route stop: one vendor for what is low, the most urgent need first.
function Sh.Stops(from, level)
    if not ns.profile.restockStops or not ns.NpcIndex.ready or not from then return {} end
    local needs = Sh.Needs()
    if #needs == 0 then return {} end
    local keys, labels, urgent = {}, {}, false
    for _, n in ipairs(needs) do
        keys[#keys + 1] = n.need; labels[#labels + 1] = n.label
        if n.have == 0 then urgent = true end
    end
    local svc = ns.NpcIndex.NearestService(from, "VENDOR", level, ns.State.faction, titleMatch({ keys[1] }))
    if not svc then return {} end
    return { { quest = -30, kind = "shop", point = svc.point, work = 30, needs = keys, urgent = urgent,
               title = "Restock", action = "Buy " .. table.concat(labels, ", ") .. " at " .. tostring(svc.name) } }
end

-- Merchant ------------------------------------------------------------------------

local function merchantItem(i)
    local info
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        info = C_MerchantFrame.GetItemInfo(i)
    elseif GetMerchantItemInfo then
        local name, _, price, stack, avail, purchasable, usable, extended = GetMerchantItemInfo(i)
        info = { name = name, price = price, stackCount = stack, numAvailable = avail, isPurchasable = purchasable,
                 isUsable = usable, hasExtendedCost = extended }
    end
    if not info then return nil end
    info.id = GetMerchantItemID and GetMerchantItemID(i)
    info.link = GetMerchantItemLink and GetMerchantItemLink(i)
    return info
end

local function bestAt(list, items)
    local level = ns.State.level or 1
    local best, bestLevel
    for i, info in pairs(items) do
        for _, e in ipairs(list) do
            if info.id == e[1] and e[2] <= level and (not bestLevel or e[2] > bestLevel) then best, bestLevel = i, e[2] end
        end
    end
    return best
end

local function buy(index, info, qty, budget)
    if qty <= 0 or not info or info.hasExtendedCost or info.isPurchasable == false then return 0, budget end
    local per = (info.price or 0) / math.max(1, info.stackCount or 1)
    if per > 0 then qty = math.min(qty, math.floor(budget / per)) end
    if info.numAvailable and info.numAvailable >= 0 then qty = math.min(qty, info.numAvailable * math.max(1, info.stackCount or 1)) end
    if qty <= 0 then return 0, budget end
    local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or qty
    local left = qty
    while left > 0 do
        local chunk = math.min(left, maxStack > 0 and maxStack or left)
        BuyMerchantItem(index, chunk)
        left = left - chunk
    end
    return qty, budget - qty * per
end

-- Buy back up to the targets. Returns a summary list.
function Sh.Restock()
    local p = ns.profile
    if not p.autoRestock then return {} end
    local n = GetMerchantNumItems and GetMerchantNumItems() or 0
    local items = {}
    for i = 1, n do items[i] = merchantItem(i) end
    local money = GetMoney and GetMoney() or 0
    local budget = money * (p.restockBudget or 25) / 100
    local bought = {}
    local function restock(list, target, label)
        if target <= 0 then return end
        local idx = bestAt(list, items)
        if not idx then return end
        local need = target - totalOf(list)
        local got
        got, budget = buy(idx, items[idx], need, budget)
        if got > 0 then bought[#bought + 1] = got .. " " .. (items[idx].name or label) end
    end
    restock(FOOD, p.foodTarget or 0, "food")
    if isManaUser() then restock(WATER, p.waterTarget or 0, "water") end
    local ammo = rangedAmmo()
    if ammo then restock(ammo, p.ammoTarget or 0, "ammo") end
    local pet = petFoodIds()
    if pet and (p.petFoodTarget or 0) > 0 then
        local have = 0
        for id in pairs(pet) do have = have + itemCount(id) end
        for i, info in pairs(items) do
            if pet[info.id] and have < p.petFoodTarget then
                local got
                got, budget = buy(i, info, p.petFoodTarget - have, budget)
                have = have + got
                if got > 0 then bought[#bought + 1] = got .. " " .. (info.name or "pet food") end
            end
        end
    end
    for _, r in ipairs(REAGENTS[ns.State.classFile] or {}) do
        if (ns.State.level or 1) >= r[2] then
            for i, info in pairs(items) do
                if info.id == r[1] then
                    local got
                    got, budget = buy(i, info, r[3] - itemCount(r[1]), budget)
                    if got > 0 then bought[#bought + 1] = got .. " " .. r[4] end
                end
            end
        end
    end
    return bought
end

-- Gear upgrades sold here: { {index, link, gain, price} }, using the reward rules.
function Sh.Upgrades()
    local out = {}
    if not ns.profile.vendorUpgrades then return out end
    local n = GetMerchantNumItems and GetMerchantNumItems() or 0
    local money = GetMoney and GetMoney() or 0
    for i = 1, n do
        local info = merchantItem(i)
        if info and info.link and not info.hasExtendedCost and info.isUsable ~= false then
            local _, _, _, _, reqLevel = GetItemInfo(info.link)
            if (reqLevel or 0) <= (ns.State.level or 1) and (info.price or 0) <= money * (ns.profile.upgradeBudget or 50) / 100 then
                local c = ns.Gear.Compare(info.link)
                if c and c.upgrade then out[#out + 1] = { index = i, link = info.link, gain = c.gain, text = c.text, price = info.price } end
            end
        end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    return out
end

function Sh.SellJunk()
    if not ns.profile.sellJunk then return 0 end
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo and C.UseContainerItem) then return 0 end
    local sold = 0
    for bag = 0, 4 do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local info = C.GetContainerItemInfo(bag, slot)
            -- Not what a quest still wants.
            if info and info.quality == 0 and not info.hasNoValue and not ns.Supplies.For(info.itemID) then
                C.UseContainerItem(bag, slot)
                sold = sold + 1
            end
        end
    end
    return sold
end

function Sh.Repair()
    if not ns.profile.autoRepair or not CanMerchantRepair or not CanMerchantRepair() then return 0 end
    local cost, can = GetRepairAllCost()
    if can and cost and cost > 0 and cost <= (GetMoney() or 0) then
        RepairAllItems()
        return cost
    end
    return 0
end

local function money(c)
    if GetCoinTextureString then return GetCoinTextureString(c) end
    return string.format("%dg %ds %dc", c / 10000, (c % 10000) / 100, c % 100)
end
Sh.Money = money

-- A small list beside the merchant window.
local WIDTH, ROW = 260, 32
local panel
local function ensurePanel()
    if panel or not MerchantFrame then return panel end
    panel = CreateFrame("Frame", "WaystrideMerchant", MerchantFrame, "BackdropTemplate")
    panel:SetSize(WIDTH, 40)
    panel:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 4, -20)
    panel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    panel:SetBackdropColor(0.02, 0.03, 0.05, 0.9)
    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 8, -8)
    panel.title:SetText("Waystride")
    panel.text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.text:SetPoint("TOPLEFT", 8, -26)
    panel.text:SetWidth(WIDTH - 16)
    panel.text:SetJustifyH("LEFT")
    panel.buttons = {}
    return panel
end

-- One upgrade, or as many as a later quest needs.
function Sh.BuyExtra(up)
    if not up.qty then BuyMerchantItem(up.index, 1) return end
    buy(up.index, merchantItem(up.index), up.qty, GetMoney and GetMoney() or 0)
end

-- What is sold here that a quest needs later.
function Sh.ForQuests()
    if not ns.profile.keepItems then return {} end
    local items = {}
    for i = 1, GetMerchantNumItems and GetMerchantNumItems() or 0 do items[i] = merchantItem(i) end
    return ns.Supplies.AtMerchant(items)
end

-- One row: the item, why below it, and a Buy button. Long names are cut off; pointing
-- at the row shows the item and the whole reason.
local function newRow(p)
    local r = CreateFrame("Frame", nil, p)
    r:SetSize(WIDTH - 16, ROW - 2)
    r:EnableMouse(true)
    r.buy = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.buy:SetSize(48, 22)
    r.buy:SetPoint("RIGHT", 0, 0)
    r.buy:SetText("Buy")
    r.item = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.item:SetPoint("TOPLEFT", 0, -3)
    r.why = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.why:SetPoint("TOPLEFT", 0, -16)
    r.why:SetTextColor(0.65, 0.65, 0.65)
    for _, fs in ipairs({ r.item, r.why }) do
        fs:SetWidth(WIDTH - 16 - 54)
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
    end
    r:SetScript("OnEnter", function(self)
        if not self.up then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetMerchantItem then GameTooltip:SetMerchantItem(self.up.index) else GameTooltip:AddLine(self.up.link) end
        GameTooltip:AddLine(Sh.RowText(self.up)[2], 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

-- What a row says: the item, with how many when more than one, and why.
function Sh.RowText(up)
    local why = tostring(up.text or "")
    return { (tostring(up.link):gsub("^1 ", "")), why:sub(1, 1):upper() .. why:sub(2) }
end

function Sh.ShowPanel(lines, upgrades)
    local p = ensurePanel()
    if not p then return end
    p.text:SetText(table.concat(lines, "\n"))
    local y = -30 - p.text:GetStringHeight()
    for _, b in ipairs(p.buttons) do b:Hide() end
    for i, up in ipairs(upgrades) do
        if i > 4 then break end
        local b = p.buttons[i]
        if not b then
            b = newRow(p)
            p.buttons[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 8, y)
        b.up = up
        local text = Sh.RowText(up)
        b.item:SetText(text[1])
        b.why:SetText(text[2])
        b.buy:SetScript("OnClick", function() Sh.BuyExtra(up) b:Hide() end)
        b:Show()
        y = y - ROW
    end
    p:SetHeight(-y + 8)
    p:SetShown(#lines > 0 or #upgrades > 0)
end

ns.On("MERCHANT_SHOW", function()
    if ns.IsPaused() then return end
    local lines = {}
    local sold = Sh.SellJunk()
    if sold > 0 then lines[#lines + 1] = string.format("Sold %d junk item%s.", sold, sold == 1 and "" or "s") end
    local repaired = Sh.Repair()
    if repaired > 0 then lines[#lines + 1] = "Repaired for " .. money(repaired) .. "." end
    -- Selling finishes first, then buying sees the freed space and money.
    C_Timer.After(0.4, function()
        local bought = Sh.Restock()
        if #bought > 0 then lines[#lines + 1] = "Bought " .. table.concat(bought, ", ") .. "." end
        local ups = Sh.Upgrades()
        local later = Sh.ForQuests()
        local head = #ups > 0 and (#later > 0 and "Worth buying here:" or "Upgrades sold here:") or #later > 0 and "For your quests:" or nil
        lines[#lines + 1] = head
        for i = #later, 1, -1 do table.insert(ups, 1, later[i]) end
        Sh.ShowPanel(lines, ups)
        if ns.profile.autoQuestChat then
            for _, l in ipairs(lines) do if l ~= head then ns.Print(l) end end
        end
        ns.Fire("WS_PROGRESS")
    end)
end)

ns.On("MERCHANT_CLOSED", function() if panel then panel:Hide() end end)

ns.loaded.Shopping = true

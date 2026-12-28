-- Focus: base the route on a zone, or on one quest and its zone, for a change of
-- pace. Quests elsewhere wait until the focus is cleared; the focus clears itself
-- once the zone has nothing left at your level.
local _, ns = ...
if ns.disabled then return end

local Fo = {}
ns.Focus = Fo

function Fo.Get() return ns.char and ns.char.focus end

function Fo.Name(f)
    f = f or Fo.Get()
    if not f then return nil end
    return f.name or ns.Geo.AreaName(f.area) or ("zone " .. tostring(f.area))
end

function Fo.SetZone(area, name)
    if not area then return end
    ns.char.focus = { area = area, name = name or ns.Geo.AreaName(area) }
    ns.char.cleanup, ns.char.explore, ns.char.farm, ns.char.taming = nil, nil, nil, nil
    ns.Print("Focus: " .. Fo.Name() .. ". Quests elsewhere wait until you clear it (/ws focus off).")
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

-- Focus on one quest: it goes first, and the rest of the route is built around
-- its zone.
function Fo.SetQuest(id)
    local rec = ns.Data.Get(id)
    if not rec then ns.Print("No quest " .. tostring(id) .. " in the quest data.") return end
    local area = (rec.start and rec.start.area) or ns.Data.index[id] and ns.Data.index[id].zone
    if ns.State.active[id] then
        for _, o in ipairs(rec.objectives or {}) do if o.point then area = o.point.area break end end
    end
    if not area or area <= 0 then ns.Print("Cannot tell where " .. tostring(rec.name) .. " is.") return end
    local ok, why = ns.Filter.Check(id, ns.State.level)
    ns.char.focus = { area = area, quest = id, name = ns.Geo.AreaName(area) }
    ns.char.cleanup, ns.char.explore, ns.char.farm, ns.char.taming = nil, nil, nil, nil
    ns.Print(string.format("Focus: %s in %s.%s", rec.name or id, Fo.Name(),
        ok and "" or (" It cannot be done yet (" .. tostring(why) .. "), so the route stays in its zone.")))
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

function Fo.Clear(quiet)
    if not ns.char.focus then return end
    ns.char.focus = nil
    if not quiet then ns.Print("Focus cleared. Back to normal planning.") end
    ns.Planner.fresh = true
    ns.Planner.Replan(false, false)
end

-- Zones on offer: { area, name, count, xp, quests } from the last route.
function Fo.Zones()
    local plan = ns.Planner.plan
    local out = {}
    for _, z in ipairs(plan and plan.available or {}) do
        out[#out + 1] = { area = z.area, name = ns.Geo.AreaName(z.area) or ("zone " .. z.area), count = z.count,
                          xp = z.xp, quests = z.quests }
    end
    return out
end

-- Every outdoor zone with quests for your side, by name, for cleanup.
local allZones
function Fo.AllZones()
    if allZones then return allZones end
    allZones = {}
    local seen = {}
    for uiMap, z in pairs(ns.TravelData.zones or {}) do
        local area = ns.Geo.AreaForUiMap(uiMap)
        if area and not seen[area] and z[1] then
            seen[area] = true
            allZones[#allZones + 1] = { area = area, name = z[1] }
        end
    end
    table.sort(allZones, function(a, b) return a.name < b.name end)
    return allZones
end

-- Find a zone or a quest by text: "westfall", "quest 1234", or a quest name.
function Fo.Find(text)
    local q = tonumber(text:match("^quest%s+(%d+)$") or text:match("^(%d+)$"))
    if q then return "quest", q end
    local lower = text:lower():gsub("^quest%s+", "")
    for _, z in ipairs(Fo.Zones()) do
        if z.name:lower():find(lower, 1, true) then return "zone", z.area, z.name end
    end
    if ns.Cleanup and ns.Cleanup.FindZone then
        local area, name = ns.Cleanup.FindZone(lower)
        if area then return "zone", area, name end
    end
    for _, z in ipairs(Fo.Zones()) do
        for _, id in ipairs(z.quests) do
            local rec = ns.Data.Get(id)
            if rec and rec.name and rec.name:lower():find(lower, 1, true) then return "quest", id end
        end
    end
    return nil
end

-- The menu from the mode text in the header: zones with what they offer, each with its
-- quests to pick one.
function Fo.OpenMenu(owner)
    local zones = Fo.Zones()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Panels.Show("focus")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Mode")
        for _, style in ipairs(ns.Main.STYLES) do
            local label = ({ leveling = "Leveling (fastest XP)", main = "Main quests (side quests on the way)",
                             completionist = "Completionist (every zone, one by one)" })[style]
            if style == ns.Main.Style() then label = "|cff66dd66" .. label .. "  (on)|r" end
            root:CreateButton(label, function() ns.Main.SetStyle(style) end)
        end
        if ns.Completionist.On() then
            for _, o in ipairs(ns.Completionist.ORDERS) do
                if o ~= ns.Completionist.Order() then
                    root:CreateButton("  Zone order: " .. ns.Completionist.ORDER_NAMES[o], function() ns.Completionist.SetOrder(o) end)
                end
            end
        end
        root:CreateDivider()
        root:CreateTitle("Base the route on")
        local f = Fo.Get()
        if f then root:CreateButton("Clear focus (" .. Fo.Name() .. ")", function() Fo.Clear() end) end
        local Cl = ns.Cleanup
        if Cl.Area() then root:CreateButton("Stop cleanup (" .. Cl.Name() .. ")", function() Cl.Stop() end) end
        local Ex = ns.Explore
        if Ex.Zone() then root:CreateButton("Stop exploring (" .. Ex.Name() .. ")", function() Ex.Stop() end) end
        local farm = ns.Farm.Active()
        if farm then root:CreateButton("Stop farming (" .. tostring(farm.name) .. ")", function() ns.Farm.Stop() end) end
        if ns.Taming.Active() then root:CreateButton("Stop the pet skill route", function() ns.Taming.Command("stop") end)
        elseif ns.Taming.Waiting() then root:CreateButton("Back to the pet skill route", function() ns.Taming.Follow() end) end
        if ns.Taming.Api() then root:CreateButton("Learn pet skills by taming...", function() ns.Taming.Command("") end) end
        root:CreateButton("Farm herbs, ore, skins, fish, cloth or items...", function() ns.FarmPanel.Show() end)
        local here = (ns.Geo.PlayerPoint() or {}).area
        if here then
            root:CreateButton("This zone (" .. tostring(ns.Geo.AreaName(here)) .. ")", function() Fo.SetZone(here) end)
        end
        root:CreateDivider()
        for i = 1, math.min(#zones, 15) do
            local z = zones[i]
            local sub = root:CreateButton(string.format("%s  (%d quests, ~%dk xp)", z.name, z.count, math.floor(z.xp / 1000 + 0.5)))
            sub:CreateButton("Focus on " .. z.name, function() Fo.SetZone(z.area, z.name) end)
            sub:CreateButton("Clean up " .. z.name .. " (every quest left)", function() Cl.Start(z.area) end)
            sub:CreateDivider()
            for j = 1, math.min(#z.quests, 20) do
                local rec = ns.Data.Get(z.quests[j])
                if rec then
                    sub:CreateButton(string.format("%s  (level %s)", rec.name or rec.id, tostring(rec.level or rec.minLevel or "?")),
                        function() Fo.SetQuest(rec.id) end)
                end
            end
        end
        if #zones == 0 then root:CreateTitle("(no route yet)") end
        -- Cleanup of any zone, grey ones included, with its two extras.
        root:CreateDivider()
        local clean = root:CreateButton("Clean up a zone")
        clean:CreateTitle("Every quest left, grey ones too")
        clean:CreateCheckbox("Include elite quests", function() return Cl.Flags().elite end,
            function() Cl.SetFlag("elite", not Cl.Flags().elite) end)
        clean:CreateCheckbox("Include dungeon and raid quests", function() return Cl.Flags().dungeon end,
            function() Cl.SetFlag("dungeon", not Cl.Flags().dungeon) end)
        clean:CreateDivider()
        if here then
            clean:CreateButton("This zone (" .. tostring(ns.Geo.AreaName(here)) .. ")", function() Cl.Start(here) end)
        end
        for _, z in ipairs(Fo.AllZones()) do
            clean:CreateButton(z.name, function() Cl.Start(z.area) end)
        end
        -- Exploration of any zone with areas left, for Legacy.
        local explore = root:CreateButton("Explore a zone")
        explore:CreateTitle("Uncover every map area (Legacy)")
        local hereMap = Ex.Here()
        if hereMap then
            local m, t = Ex.Missing(hereMap)
            explore:CreateButton(string.format("This zone (%s, %d of %d left)", Ex.Name(hereMap), #m, t),
                function() Ex.Start(hereMap) end)
        end
        local any = false
        for _, z in ipairs(Ex.Zones()) do
            if z.missing > 0 then
                any = true
                explore:CreateButton(string.format("%s  (%d of %d left%s)", z.name, z.missing, z.total,
                    z.min and string.format(", level %d-%d", z.min, z.max) or ""), function() Ex.Start(z.map) end)
            end
        end
        if not any then explore:CreateTitle("Every zone is fully explored") end
    end)
end

ns.loaded.Focus = true

-- Panels: the info window, with tabs.
--   Why        why the current step was chosen: XP, time, chain, danger reasons
--   Dungeons   dungeons for your level, quests to pick up, lockouts, Prepare
--   Cleanup    zone by zone missed quests: progress, what is left and why
--   Forecast   time to next level, route accuracy, session summary
--   Group      your party: progress, the shared route, quests you have in common
--   Log        near-deaths and deaths, newest first
-- Open with /ws info or the "i" button on the step list.

local _, ns = ...
if ns.disabled then return end

local Pn = { tab = "why" }
ns.Panels = Pn

local TABS = { { "why", "Why" }, { "dungeons", "Dungeons" }, { "legacy", "Legacy" }, { "professions", "Professions" },
               { "cleanup", "Cleanup" }, { "focus", "Focus" }, { "forecast", "Forecast" }, { "group", "Group" }, { "log", "Log" } }

local w = CreateFrame("Frame", "WaystrideInfo", UIParent, "BackdropTemplate")
w:SetSize(560, 460)
w:SetPoint("CENTER", 220, 0)
w:SetFrameStrata("DIALOG")
w:SetMovable(true)
w:EnableMouse(true)
w:RegisterForDrag("LeftButton")
w:SetScript("OnDragStart", w.StartMoving)
w:SetScript("OnDragStop", w.StopMovingOrSizing)
w:SetClampedToScreen(true)
w:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
                insets = { left = 6, right = 6, top = 6, bottom = 6 } })
w:Hide()
tinsert(UISpecialFrames, "WaystrideInfo")

local heading = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
heading:SetPoint("TOP", 0, -14)
heading:SetText("Waystride " .. (ns.version or ""))
local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local tabButtons = {}
for i, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    b:SetSize(58, 22)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 59, -34)
    b:SetText(t[2])
    b:SetScript("OnClick", function() Pn.Show(t[1]) end)
    tabButtons[t[1]] = b
end

local scroll = CreateFrame("ScrollFrame", nil, w, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 18, -64)
scroll:SetPoint("BOTTOMRIGHT", -34, 48)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(500, 10)
scroll:SetScrollChild(content)
local body = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
body:SetPoint("TOPLEFT")
body:SetWidth(500)
body:SetJustifyH("LEFT")
body:SetSpacing(3)

local actionA = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
actionA:SetSize(150, 24)
actionA:SetPoint("BOTTOMLEFT", 18, 16)
local actionB = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
actionB:SetSize(150, 24)
actionB:SetPoint("LEFT", actionA, "RIGHT", 8, 0)

local function fmtTime(secs)
    secs = math.max(0, secs or 0)
    if secs >= 3600 then return string.format("%dh %02dm", secs / 3600, (secs % 3600) / 60) end
    return string.format("%d min", math.ceil(secs / 60))
end

local function zoneOf(point)
    if not point or not point.map then return "?" end
    return ns.Graph and ns.Graph.ZoneName(point.map) or tostring(point.map)
end

-- Tab renderers return text and up to two { label, onClick } actions.

local function renderWhy()
    local plan = ns.Planner.plan
    local step = plan and plan.steps[1]
    if not step then return "No current step." end
    local lines = {}
    local rec = step.quest and step.quest > 0 and ns.Data.Get(step.quest)
    lines[#lines + 1] = "|cffffd100" .. ns.Planner.Describe(step) .. "|r"
    if not rec then
        lines[#lines + 1] = step.action or ""
        return table.concat(lines, "\n")
    end
    local level = ns.State.level
    lines[#lines + 1] = string.format("Quest level %s, in %s.",
        rec.scales and string.format("your level (holiday quest, from level %s)", tostring(rec.minLevel or 1)) or tostring(rec.level or "?"),
        zoneOf(step.point))
    lines[#lines + 1] = string.format("Quest XP: %d", ns.Score.XP(rec, level))
    local killXp, kills = ns.Score.KillValue(rec, level)
    if kills > 0 then lines[#lines + 1] = string.format("Kill XP: about %d from %d kills (rested included)", killXp, kills) end
    local chain = ns.Score.ChainValue(rec, level)
    if chain > 0 then lines[#lines + 1] = string.format("Chain value: %d (follow-ups it unlocks)", chain) end
    if rec.classQuest then lines[#lines + 1] = "Class quest: ranked higher." end
    if ns.Main and ns.Main.Active() and ns.Main.targets then
        local main = ns.Main.Why(rec.id)
        lines[#lines + 1] = main and ("Main quest: " .. main .. ".") or "Side quest: close to the way, or filling the time."
    end
    local up, link = ns.Rewards.IsUpgrade(rec.id)
    if up then lines[#lines + 1] = "Reward is a gear upgrade" .. (link and (": " .. link) or "") .. "." end
    lines[#lines + 1] = string.format("Work at this step: about %s.", fmtTime(step.work))
    local leg = ns.Travel.LegText(step)
    if leg then lines[#lines + 1] = "Travel: " .. leg .. "." end
    local score, why = ns.Danger.Score(rec, level)
    local label = ns.Danger.Label(score)
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("|cffffd100Danger: %s (%d)|r", label, score)
    if #why == 0 then lines[#lines + 1] = "Nothing risky known." end
    for _, r in ipairs(why) do lines[#lines + 1] = "  " .. r end
    if rec.source == "harvest" then lines[#lines + 1] = "\nThis quest comes from your harvested data." end
    local deferredList = {}
    for qid, l in pairs(ns.char.deferred or {}) do
        local r = ns.Data.Get(qid)
        deferredList[#deferredList + 1] = string.format("  %s  |cffaaaaaa(until level %d, /ws undefer %d)|r", r and r.name or qid, l, qid)
    end
    if #deferredList > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100Deferred until safer|r"
        for _, l in ipairs(deferredList) do lines[#lines + 1] = l end
    end
    local waiting = ns.Filter.WaitingInLog()
    if #waiting > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100Waiting in your log until you level|r"
        for i = 1, math.min(#waiting, 12) do
            local q = waiting[i]
            lines[#lines + 1] = string.format("  %s  |cffaaaaaa(level %s, from level %s)|r", q.name, tostring(q.level or "?"), tostring(q.opens or "?"))
        end
    end
    return table.concat(lines, "\n")
end

local function renderDungeons()
    local list = ns.Dungeons.Suggest()
    if #list == 0 then return "No dungeons fit your level right now." end
    local lines = {}
    local prep = ns.char.dungeonPrep
    for i, s in ipairs(list) do
        local d = s.d
        local head = string.format("|cffffd100%s|r (%d-%d), %s, about %s", d.name, d.min, d.max,
            zoneOf(ns.Geo.FromUiMap(d.map, d.x, d.y)), fmtTime(d.run or 3600))
        if s.locked > 0 then head = head .. string.format(" |cffff6060locked %s|r", fmtTime(s.locked)) end
        if s.legacy then head = head .. " |cff66ccffLegacy: " .. s.legacy .. "|r" end
        if prep == d.key then head = head .. " |cff4dff66preparing|r" end
        lines[#lines + 1] = head
        lines[#lines + 1] = string.format("  %d quests, about %dk XP with the run's kills", #s.quests, s.xp / 1000)
        local before = {}
        for _, q in ipairs(s.quests) do
            if not q.inLog then
                local giver = q.rec.start and q.rec.start.name
                before[#before + 1] = "    pick up " .. q.rec.name .. (giver and (" from " .. giver) or "")
            end
        end
        if #before > 0 then
            lines[#lines + 1] = "  Before you go:"
            for _, b in ipairs(before) do lines[#lines + 1] = b end
        end
        if i >= 6 then break end
    end
    local best = list[1]
    local a = best and best.locked == 0 and { "Prepare " .. best.d.key, function() ns.Dungeons.Prepare(best.d.key) Pn.Refresh() end }
    local b = prep and { "Stop preparing", function() ns.Dungeons.Prepare(nil) Pn.Refresh() end }
    return table.concat(lines, "\n"), a, b
end

local function renderLegacy()
    local L = ns.Legacy
    local lines = {}
    local earned, total = L.Points()
    if total > 0 then
        lines[#lines + 1] = string.format("Legacy Points earned on this account: %d of %d. Each character spends up to %d.", earned, total, L.CAP)
    else
        lines[#lines + 1] = "The game has not listed any Legacy challenges yet (the system opens with your first Legacy Point, usually your first level 25)."
    end
    local cap = (total > 0) and math.min(L.CAP, earned) or L.CAP
    local build, spent, why = L.Recommend(cap)
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format("|cffffd100Recommended perks for this character (%s), %d points:|r", why, spent)
    for i, b in ipairs(build) do
        local tree
        for _, t in ipairs(L.trees) do if t.key == b.perk.tree then tree = t.name end end
        lines[#lines + 1] = string.format("%d. %s %d/%d (%s): %s", i, b.perk.name, b.ranks, b.perk.ranks, tree or "?", b.perk.effect)
    end
    lines[#lines + 1] = "Each tree also has a tier 4 capstone that is not confirmed yet; check it in the Legacy panel (Y)."
    if not ns.profile.pvpContent then
        lines[#lines + 1] = "PvP perks and challenges are hidden. Turn on Include PvP in settings to see them."
    end
    local guide = L.Guide()
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Next Legacy challenges for you:|r"
    if #guide == 0 then lines[#lines + 1] = "Nothing left to unlock that fits your settings." end
    for i, item in ipairs(guide) do
        if i > 10 then break end
        lines[#lines + 1] = string.format("%s (%d point%s): %s", item.c.name, item.c.points, item.c.points == 1 and "" or "s", item.how or "")
    end
    -- Exploration: this zone, and the zones with the most left.
    local Ex = ns.Explore
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Exploration|r"
    local hereMap = Ex.Here()
    if Ex.Zone() then
        local e = ns.Planner.plan and ns.Planner.plan.explore
        lines[#lines + 1] = string.format("|cff66ccffExploring %s%s.|r", Ex.Name(),
            e and string.format(": %d of %d areas left", e.left, e.total) or "")
    end
    if hereMap then
        local m, t = Ex.Missing(hereMap)
        local names = {}
        for i = 1, math.min(6, #m) do names[#names + 1] = m[i].name or "unnamed area" end
        lines[#lines + 1] = string.format("%s: %d of %d areas left%s", Ex.Name(hereMap), #m, t,
            #names > 0 and (" (" .. table.concat(names, ", ") .. (#m > 6 and ", ..." or "") .. ")") or "")
    end
    local zs = {}
    for _, z in ipairs(Ex.Zones()) do if z.missing > 0 and z.map ~= hereMap then zs[#zs + 1] = z end end
    table.sort(zs, function(a, b) return (a.min or 99) < (b.min or 99) end)
    for i = 1, math.min(8, #zs) do
        local z = zs[i]
        lines[#lines + 1] = string.format("|cffaaaaaa%s: %d of %d left%s|r", z.name, z.missing, z.total,
            z.min and string.format(" (level %d-%d)", z.min, z.max) or "")
    end
    if #zs > 8 then lines[#lines + 1] = "|cffaaaaaa/ws explore list shows every zone; clicking the mode on the step list picks one.|r" end
    if not L.ForeverAPI() then
        lines[#lines + 1] = "\nInstall Legacy Forever to see challenge objectives on the map; Waystride then adds nearby exploration to your route."
    end
    local a = hereMap and not Ex.Zone() and { "Explore this zone", function() Ex.Start(hereMap); Pn.Refresh() end } or nil
    local b = Ex.Zone() and { "Stop exploring", function() Ex.Stop(); Pn.Refresh() end } or nil
    return table.concat(lines, "\n"), a, b
end

local function renderProfessions()
    local Pr = ns.Professions
    local rec = Pr.Recommend()
    local lines = {}
    local order = { 171, 164, 333, 202, 165, 197, 182, 186, 393, 129, 185, 356 }
    local any = false
    for _, id in ipairs(order) do
        local k = rec.known[id]
        if k then
            if not any then lines[#lines + 1] = "|cffffd100Your professions:|r" any = true end
            lines[#lines + 1] = string.format("  %s %d/%d", k.name, k.rank, k.max)
        end
    end
    if not any then lines[#lines + 1] = "No professions learned yet." end
    local due = Pr.TrainingDue()
    if #due > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100Training due:|r"
        for _, d in ipairs(due) do
            local note
            if d.special then note = "comes from a book or quest, not a trainer"
            elseif not d.ok then note = string.format("needs level %d", d.level)
            else note = "added to your route" end
            lines[#lines + 1] = string.format("  %s %s (%d/%d): %s", d.next, d.name, d.rank, d.max, note)
        end
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Recommended primaries:|r"
    for _, p in ipairs(rec.primaries) do
        lines[#lines + 1] = "  " .. p.name .. (rec.known[ns.Professions and (function() for id, s in pairs(Pr.SKILLS) do if s.name == p.name then return id end end end)()] and " (learned)" or "")
    end
    if rec.primaries[1] then lines[#lines + 1] = "  Why: " .. rec.primaries[1].why .. "." end
    if rec.alternative then
        lines[#lines + 1] = string.format("  Or for your class: %s and %s.", rec.alternative[1], rec.alternative[2])
    end
    lines[#lines + 1] = "|cffffd100Secondaries:|r"
    for _, sct in ipairs(rec.secondaries) do lines[#lines + 1] = "  " .. sct.name .. ": " .. sct.why end
    if #rec.legacy > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Crafting still owes Legacy Points (150, 225 and 300 skill, once per account): " .. table.concat(rec.legacy, ", ") .. "."
    end
    local deferred = ns.Services.deferred or {}
    if #deferred > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100Too far for now (added when you are nearer):|r"
        for _, d in ipairs(deferred) do
            lines[#lines + 1] = string.format("  %s, about %d min away", ns.Planner.Describe(d.step), math.ceil(d.seconds / 60))
        end
    end
    local needs = ns.Shopping.Needs()
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Supplies:|r"
    if #needs == 0 then lines[#lines + 1] = "  Stocked up." end
    for _, n in ipairs(needs) do
        lines[#lines + 1] = string.format("  Low on %s: %d of %d.", n.label, n.have, n.target)
    end
    return table.concat(lines, "\n")
end

local function renderForecast()
    local S, plan = ns.State, ns.Planner.plan
    local lines = {}
    local ratio, samples = ns.Planner.Accuracy()
    if plan and plan.seconds > 0 and plan.xp > 0 then
        local rate = plan.xp / (plan.seconds * (ratio or 1))
        local need = (S.xpMax or 0) - (S.xp or 0)
        lines[#lines + 1] = string.format("XP per hour on this route: about %dk", rate * 3600 / 1000)
        lines[#lines + 1] = string.format("Level %d in about %s.", S.level + 1, fmtTime(need / rate))
        -- Where you will be when it happens.
        local acc, t = 0, 0
        for _, st in ipairs(plan.steps) do
            t = t + (st.eta or 0) * (ratio or 1)
            if st.kind == "turnin" then
                local rec = ns.Data.Get(st.quest)
                acc = acc + (rec and ns.Score.XP(rec, S.level) or 0)
                if acc >= need then
                    lines[#lines + 1] = string.format("You will ding around \"%s\" in %s.", rec and rec.name or "?", zoneOf(st.point))
                    break
                end
            end
        end
    else
        lines[#lines + 1] = "No route to forecast."
    end
    local rested = GetXPExhaustion and GetXPExhaustion()
    if rested and ns.Util.Usable(rested) and rested > 0 then
        lines[#lines + 1] = string.format("Rested XP: %d (doubles kill XP until used).", rested)
    end
    lines[#lines + 1] = ""
    if ratio then
        local pct = math.floor((ratio - 1) * 100 + 0.5)
        lines[#lines + 1] = string.format("Route accuracy over %d steps: %s", samples,
            pct >= 0 and string.format("running %d%% slower than planned", pct) or string.format("running %d%% faster than planned", -pct))
    else
        lines[#lines + 1] = "Route accuracy: needs a few more finished steps."
    end
    local pace = ns.Harvester.Pace()
    lines[#lines + 1] = string.format("Your pace: %.1f s per objective.", pace or 0)
    if (ns.profile.sessionMinutes or 0) > 0 then
        lines[#lines + 1] = string.format("Session budget: %d min, ending at an inn.", ns.profile.sessionMinutes)
    end
    return table.concat(lines, "\n")
end

local function renderGroup()
    local size = ns.Group.Size()
    if size <= 1 then return "You are not in a group. Join one to see which quests you share." end
    local shared = ns.Group.Shared()
    local lines = { string.format("Group of %d.", size) }
    local status, a, b = ns.Party.Status()
    for _, l in ipairs(status) do lines[#lines + 1] = l end
    lines[#lines + 1] = ""
    if ns.profile.groupElites and size >= 3 and ns.GetMode() ~= "hardcore" then
        lines[#lines + 1] = "Elite quests are in the route while the group has 3 or more."
    end
    if #shared == 0 then lines[#lines + 1] = "No shared quests found." end
    for _, q in ipairs(shared) do
        lines[#lines + 1] = string.format("%s%s: %s", q.name, q.elite and " |cffff8040(elite)|r" or "", table.concat(q.members, ", "))
    end
    return table.concat(lines, "\n"), a, b
end

local function renderLog()
    local list = ns.char.incidents or {}
    if #list == 0 then return "No close calls recorded. Long may it last." end
    local lines = {}
    for _, e in ipairs(list) do
        local rec = e.quest and ns.Data.Get(e.quest)
        local ago = fmtTime(time() - (e.t or time()))
        local where = e.map and zoneOf({ map = e.map }) or "?"
        lines[#lines + 1] = string.format("%s%s|r at level %d in %s, %s ago%s",
            e.kind == "death" and "|cffff4040Death" or "|cffffa040Near-death", "", e.level or 0, where, ago,
            rec and (" (" .. rec.name .. ")") or "")
    end
    return table.concat(lines, "\n")
end

local function renderCleanup()
    local Cl = ns.Cleanup
    local Co = ns.Completionist
    local comp = Co.Active()
    local area = Cl.Area()
    if comp then area = Co.Area() end
    local stop = comp and { "Stop completionist", function() Co.SetOn(false); Pn.Refresh() end }
        or { "Stop cleanup", function() Cl.Stop(); Pn.Refresh() end }
    local here = (ns.Geo.PlayerPoint() or {}).area
    local startHere = { "Clean up this zone", function() Cl.Start(here); Pn.Refresh() end }
    -- Cycles: none, elite, dungeon/raid, both.
    local fl = Cl.Flags()
    local label = (fl.elite and fl.dungeon) and "Elite+dungeon" or fl.elite and "Elite: in" or fl.dungeon and "Dungeon: in" or "Extras: off"
    local groupBtn = { label, function()
        local e, d = fl.elite, fl.dungeon
        if not e and not d then e = true elseif e and not d then e, d = false, true
        elseif not e and d then e = true else e, d = false, false end
        Cl.SetFlag("elite", e)
        Cl.SetFlag("dungeon", d)
        Pn.Refresh()
    end }
    if comp and not area then
        return Co.Status(), stop, groupBtn
    end
    if not area then
        return "Zone cleanup routes every quest left in one zone that this character can do, grey ones included, "
            .. "with chains in order, until the zone is finished. Elite and dungeon/raid quests join only with "
            .. "the Elite/dungeon toggle on.\n\nStart it in the zone you are in with the button below, or name a zone "
            .. "with /ws cleanup <zone>.", startHere, groupBtn
    end
    local plan = ns.Planner.plan
    local c = plan and plan.cleanup
    if not c then return "Building the cleanup route for " .. Cl.Name(area) .. "...", stop, groupBtn end
    local lines = {}
    lines[#lines + 1] = string.format("|cffffd100%s|r: %d of %d quests done (%d%%).", Cl.Name(area), c.done, c.total,
        c.total > 0 and math.floor(c.done / c.total * 100) or 100)
    lines[#lines + 1] = string.format("In the route: %d quests%s, about %s.", (function() local n = 0 for _ in pairs(plan.quests or {}) do n = n + 1 end return n end)(),
        (plan.deferred or 0) > 0 and string.format(" (%d more once your log has room)", plan.deferred) or "", fmtTime(plan.seconds))
    if comp and plan.areas then
        lines[#lines + 1] = string.format("Map areas left: %d of %d%s.", plan.areas.left, plan.areas.total,
            plan.areas.left > plan.areas.now and " (when you come back at a higher level)" or "")
    end
    local function section(title, list, fmt)
        if #list == 0 then return end
        lines[#lines + 1] = ""
        lines[#lines + 1] = "|cffffd100" .. title .. "|r"
        for i = 1, math.min(#list, 25) do lines[#lines + 1] = fmt(list[i]) end
        if #list > 25 then lines[#lines + 1] = string.format("|cffaaaaaa...and %d more|r", #list - 25) end
    end
    if comp then
        section(Co.Order() == "level" and "Next zones, lowest level first" or "Zones to catch up on, in this order", Co.Queue(), function(a) return ns.Cleanup.Name(a) end)
        section("Zones to come back to", Co.ComeBack(), function(z)
            return z.name .. ((z.now + z.areas > 0) and "  |cff4dff66ready|r" or string.format("  |cffaaaaaaat level %d|r", z.opens)) end)
    end
    local chainNames = {}
    for _, ch in ipairs(c.chained) do
        local rec = ns.Data.Get(ch.id)
        chainNames[#chainNames + 1] = { name = rec and rec.name or ch.id, n = #ch.chain }
    end
    section("Unlocked by earlier quests (done first, in order)", chainNames, function(e)
        return string.format("%s  |cffaaaaaa(%d earlier)|r", e.name, e.n) end)
    section("Later", c.later, function(e) return string.format("%s  |cffaaaaaaat level %d%s|r", e.name, e.level or 0, e.danger and ", too dangerous now" or "") end)
    section("Elite and dungeon/raid left out (the Extras button adds them)", c.skipped,
        function(e) return string.format("%s  |cffaaaaaa%s|r", e.name, e.why) end)
    section("Can't be done right now", c.blocked, function(e) return string.format("%s  |cffaaaaaa%s|r", e.name, e.why) end)
    local a = stop
    if not comp and here and here ~= area then a = startHere end
    return table.concat(lines, "\n"), a, groupBtn
end

local function renderFocus()
    local Fo = ns.Focus
    local here = (ns.Geo.PlayerPoint() or {}).area
    local lines = {}
    local cur = Fo.Get()
    if cur then
        local rec = cur.quest and ns.Data.Get(cur.quest)
        lines[#lines + 1] = string.format("|cff9fe0ffFocus: %s%s|r. Quests elsewhere wait until you clear it.",
            rec and (rec.name .. " in ") or "", tostring(Fo.Name()))
    else
        lines[#lines + 1] = "Base the route on one zone, or one quest and its zone, for a change of pace. "
            .. "Click the mode on the step list, or /ws focus <zone or quest>."
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "|cffffd100Zones with quests for you now|r"
    local zones = Fo.Zones()
    for i = 1, math.min(#zones, 14) do
        local z = zones[i]
        local names = {}
        for j = 1, math.min(3, #z.quests) do
            local r = ns.Data.Get(z.quests[j])
            if r then names[#names + 1] = r.name end
        end
        lines[#lines + 1] = string.format("%s  |cffaaaaaa%d quests, ~%dk xp: %s%s|r", z.name, z.count,
            math.floor(z.xp / 1000 + 0.5), table.concat(names, ", "), #z.quests > 3 and ", ..." or "")
    end
    if #zones == 0 then lines[#lines + 1] = "(no route yet)" end
    local a = here and { "Focus on this zone", function() Fo.SetZone(here); Pn.Refresh() end } or nil
    local b = cur and { "Clear focus", function() Fo.Clear(); Pn.Refresh() end } or nil
    return table.concat(lines, "\n"), a, b
end

local RENDER = { why = renderWhy, dungeons = renderDungeons, legacy = renderLegacy, professions = renderProfessions,
                 forecast = renderForecast, cleanup = renderCleanup, focus = renderFocus,
                 group = renderGroup, log = renderLog }

local function setAction(b, spec)
    if spec then
        b:SetText(spec[1])
        b:SetScript("OnClick", spec[2])
        b:Show()
    else
        b:Hide()
    end
end

function Pn.Refresh()
    if not w:IsShown() then return end
    local text, a, b = RENDER[Pn.tab]()
    body:SetText(text or "")
    content:SetHeight(math.max(10, body:GetStringHeight() + 10))
    setAction(actionA, a)
    setAction(actionB, b)
    for key, btn in pairs(tabButtons) do btn:SetEnabled(key ~= Pn.tab) end
end

function Pn.Show(tab)
    Pn.tab = tab or Pn.tab
    w:Show()
    Pn.Refresh()
end

function Pn.Toggle(tab)
    if w:IsShown() and (not tab or tab == Pn.tab) then w:Hide() else Pn.Show(tab) end
end

ns.On("WS_PLAN_UPDATED", function() Pn.Refresh() end)
ns.On("GROUP_ROSTER_UPDATE", function() Pn.Refresh() end)
ns.On("WS_PARTY", function() Pn.Refresh() end)

-- Exposed for tests.
Pn.render = RENDER

ns.loaded.Panels = true

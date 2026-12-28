-- Commands: /ws and /waystride.

local _, ns = ...
if ns.disabled then return end

local HELP = {
    "/ws  show or hide the step list",
    "/ws config  open the settings window",
    "/ws info [why|dungeons|legacy|forecast|group|log]  open the info window",
    "/ws legacy  Legacy perk recommendations and the challenges to unlock next",
    "/ws professions  profession recommendations, training due and supplies",
    "/ws pvp on|off  include or avoid PvP quests, challenges and perks",
    "/ws pet [first|info|off]  hunter pet level check and catch-up grind spot",
    "/ws kills [on|off|lock|unlock|reset]  kills-to-level panel for you and your pet",
    "/ws holidays [on|off]  holiday event quests while an event is on (off by default)",
    "/ws focus [here|<zone>|<quest name or id>|off]  base the route on a zone or one quest for a while",
    "/ws pause, /ws resume  turn the guidance off for a while and back on",
    "/ws report  the current step, why it was picked, your quest log and the diagnosis, ready to copy",
    "/ws defer [level]  wait on the current step's quest until a safer level; /ws undefer [all] brings it back",
    "/ws cleanup [here|zone name|off|elite on/off|dungeon on/off]  route every quest left in a zone",
    "/ws completionist [on|off|level|history|near]  finish every quest zone by zone, coming back for dangerous ones; alone it shows progress",
    "/ws main [on|off]  main quests first, side quests on the way; alone it lists this zone's main quests",
    "/ws explore [here|zone name|list|off]  uncover every map area of a zone, for Legacy",
    "/ws addons [warn on|off|ignore <name> [off]]  recommended addons and the login note",
    "/ws profile [list|use <name>|copy <name>|new <name>|reset|delete <name>]  settings profiles (per character)",
    "/ws prepare <dungeon key|off>  pick up a dungeon's quests on the way (keys in the Dungeons tab)",
    "/ws logout [minutes|off]  you log out in that many minutes (20 when left out): the route ends at a good inn",
    "/ws session <minutes>  plan a session that ends at an inn (0 turns it off)",
    "/ws danger <questId>  show a quest's danger and why",
    "/ws export, /ws import  share harvested data",
    "/ws steps <n>  how many upcoming steps to list (0-12)",
    "/ws mode normal|hardcore  set this character's mode",
    "/ws lead <n>  hardcore: quests must be at least n levels below you",
    "/ws hcfree <n>  hardcore: ignore the level lead up to level n (default 6, 0 turns it off)",
    "/ws hczones <n>  hardcore: quests more than n zones away give way to grinding nearby (default 2, 0 turns it off)",
    "/ws above <n>  normal: allow quests up to n levels above you",
    "/ws elite on|off, /ws dungeon on|off  include elite or dungeon quests",
    "/ws horizon <minutes>  how far ahead to plan",
    "/ws arrow auto|spf|tomtom|blizzard|own|off  choose navigation (spf = Shortest Path Forever)",
    "/ws autoflight on|off  take the best flight automatically at flight masters",
    "/ws auto on|off  accept and turn in quests automatically (hold Shift to skip once)",
    "/ws reward upgrade|value|ask  how to pick among quest rewards (upgrade: best for your spec)",
    "/ws gear [list|auto|<spec>|equip off/quest/all|reset]  open the gear window; the rest changes it from chat",
    "/ws tame [start|stop]  hunters, with the Houndmaster addon: a route of beasts to tame for a while, to learn skills for your own pets",
    "/ws farm [herbs|ore|both|chests|skins|cloth|<name> [amount]|stop]  loops to farm herbs, ore, chests, skins, cloth or an item mobs drop",
    "/ws gear find [stop]  upgrades you could go and get now; stop drops the one you are going for",
    "/ws party [lead|follow|stop]  lead your party's route or follow someone else's; alone it shows everyone's progress",
    "/ws pace [reset]  XP per hour, time per level, time to the level cap and how the modes compare; reset starts over",
    "/ws speed [reset]  how your travel, kills and pickups compare with the plan; routes use it",
    "/ws questlog  quests in your log that only take up space, with a button to drop each",
    "/ws turnin  plan the fastest trip to hand in every completed quest (again to stop)",
    "/ws replan  rebuild the route now",
    "/ws skip <questId>, /ws unskip <questId|all>",
    "/ws why <name or questId>  explain why a quest is or is not in the route",
    "/ws harvest  show harvested data totals",
    "/ws status  show what loaded and what the planner is doing",
    "/ws diag  why quests are being turned away at your level",
}

local function onoff(v) return v == "on" or v == "1" or v == "true" end

local function setNumber(key, v, lo, hi)
    local n = tonumber(v)
    if not n or n < lo or n > hi then
        ns.Print(string.format("Expected a number from %d to %d.", lo, hi))
        return
    end
    ns.profile[key] = n
    ns.Print(key .. " = " .. n)
    ns.Fire("WS_REPLAN", "setting")
end

local MODULES = { "Core", "Util", "Geo", "State", "Harvester", "Data", "NpcIndex", "Filter", "Score", "Danger", "Threat", "Learn", "Stall", "Group",
    "Gear", "Rewards", "Graph", "Dungeons", "Legacy", "Professions", "Supplies", "Shopping", "Services", "Hearth", "Session", "LevelUp", "Death", "Gather", "Fishing", "Completionist", "Main", "Party", "Planner", "Travel", "SPF", "Navigation", "UI", "GearPanel", "GearFinder", "FinderPanel", "Farm", "FarmPanel", "Taming", "LogCleanup", "Pace", "PacePanel", "AutoQuest", "ItemButton", "TargetButton", "Sounds",
    "MapPins", "Panels", "Share", "Settings", "Commands" }

local function status()
    local missing = {}
    for _, m in ipairs(MODULES) do if not ns.loaded[m] then missing[#missing + 1] = m end end
    ns.Print("Version " .. ns.version .. ", QuestieDB contract " .. tostring(ns.contract))
    ns.Print(#missing == 0 and "All modules loaded." or ("Modules that failed to load: " .. table.concat(missing, ", ")))
    local n = 0
    for _ in pairs(ns.Data.index) do n = n + 1 end
    ns.Print(string.format("Quest index: %s (%d quests). Mode: %s. Level %s.",
        ns.Data.indexed and "ready" or "not built", n, ns.GetMode(), tostring(ns.State.level)))
    local plan = ns.Planner.plan
    if plan then
        ns.Print(string.format("Plan: %d candidates, %d steps.", plan.candidates, #plan.steps))
    else
        ns.Print("Plan: none yet.")
    end
    ns.Print("Arrow: " .. ns.Nav.Provider() .. ". Last error: " .. tostring(ns.lastError or "none"))
end

-- Diagnosis for "no suitable quests": what the planner sees and why quests are
-- turned away. Also saved to SavedVariables (WaystrideDB.lastDiag) for bug reports.
local function diag(quiet)
    local S = ns.State
    S.RefreshAll()
    local out = {}
    local function line(t) out[#out + 1] = t end
    local raceName = UnitRace("player")
    line(string.format("v%s, level %s %s %s (race %s, class %s), %s, mode %s",
        ns.version, tostring(S.level), tostring(raceName), tostring(S.classFile), tostring(S.raceId), tostring(S.classId),
        tostring(S.faction), ns.GetMode()))
    local uiMap = C_Map.GetBestMapForUnit("player")
    local me = ns.Geo.PlayerPoint()
    line(string.format("Map %s (area %s), position %s, green range %s, log %d/%s",
        tostring(uiMap), tostring(uiMap and ns.Geo.AreaForUiMap(uiMap)), me and "ok" or "MISSING",
        tostring(S.GreenRange()), S.activeCount or 0, tostring(S.logCap)))
    local n = 0
    for _ in pairs(ns.Data.index) do n = n + 1 end
    line(string.format("Quest index %s (%d), NPC index %s, completed quests known: %d",
        ns.Data.indexed and "ready" or "NOT READY", n, ns.NpcIndex.ready and "ready" or "not ready",
        (function() local c = 0 for _ in pairs(S.completed) do c = c + 1 end return c end)()))
    local d = ns.Filter.Diagnose(S.level)
    line(string.format("At level %d: %d quests pass all checks.", S.level, d.passed))
    for i, r in ipairs(d.reasons) do
        if i > 6 then break end
        local names = {}
        for _, id in ipairs(r.examples) do
            local rec = ns.Data.index[id] and ns.Data.Get(id)
            names[#names + 1] = (rec and rec.name or "?") .. " (" .. id .. ")"
        end
        line(string.format("  %d turned away: %s%s", r.count, r.reason, #names > 0 and (", e.g. " .. table.concat(names, ", ")) or ""))
    end
    local plan = ns.Planner.plan
    line(plan and string.format("Plan: %d candidates, %d steps%s", plan.candidates or 0, #plan.steps,
        plan.failed and (", FAILED: " .. plan.failed) or "") or "Plan: none")
    do
        local wpui = ns.Nav.WaypointUILoaded()
        local api = rawget(_G, "WaypointUIAPI")
        local nav = type(api) == "table" and api.Navigation
        local tracking = "n/a"
        if type(nav) == "table" and type(nav.IsUserNavigationTracked) == "function" then
            local ok, t = pcall(nav.IsUserNavigationTracked)
            tracking = ok and tostring(t) or "error"
        end
        local hasWp = C_Map.HasUserWaypoint and C_Map.HasUserWaypoint()
        local superWp = C_SuperTrack and C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()
        line(string.format("Nav: %s (setting %s), SPF %s, Waypoint UI %s (API %s, tracking %s), SPF arrow %s, game waypoint %s%s",
            ns.Nav.Provider(), ns.profile.arrow, ns.SPF and ns.SPF.Available() and "yes" or "no",
            wpui and "loaded" or "no", type(nav) == "table" and "yes" or "no", tracking,
            (ns.profile.spfHideArrow and wpui) and "hidden" or "shown",
            hasWp and "set" or "none", superWp and ", tracked" or ""))
    end
    do
        ns.UI.RestNeed()
        local r = ns.UI.restReading or {}
        local function pct(v, how) return v and string.format("%d%% (%s)", v * 100, how) or ("unreadable (" .. tostring(how) .. ")") end
        local labels = ""
        if r.hp == nil or r.mp == nil then
            labels = ns.UI.restDisplay and ns.UI.restDisplay ~= "" and (", labels shown by the game for " .. ns.UI.restDisplay)
                or ", the game would not show the labels either"
        end
        line(string.format("Rest check: health %s, mana %s, warnings %s%s%s", pct(r.hp, r.hpHow), pct(r.mp, r.mpHow),
            ns.profile.restWarning and "on" or "off", r.combat and ", in combat" or "", labels))
    end
    if ns.Pet then
        local st = ns.Pet.Status()
        if st then
            line(string.format("Pet: level %d, %d behind, catch-up %s%s", st.level, st.gap, ns.profile.petCatchUp or "off",
                ns.Pet.Behind() and " (active)" or ""))
        end
    end
    if ns.Cleanup and ns.Cleanup.Area() then
        local c = plan and plan.cleanup
        line(string.format("Zone cleanup: %s%s", ns.Cleanup.Name(),
            c and string.format(", %d/%d done, %d now, %d chains, %d later, %d elite/dungeon, %d blocked, %d over the log limit",
                c.done, c.total, #c.doable, #c.chained, #c.later, #c.skipped, #c.blocked, plan.deferred or 0) or ""))
    end
    if ns.Completionist and ns.Completionist.On() then
        line(ns.Completionist.Status() .. (ns.Completionist.Active() and "" or " Waiting for the focus, cleanup or exploration you started."))
    end
    if plan and plan.tooFar then
        line(string.format("Hardcore: %d quest(s) more than %d zones away left out for grinding nearby, e.g. %s",
            plan.tooFar.count, ns.profile.hardcoreMaxZones, tostring(plan.tooFar.example)))
    end
    line(string.format("Profile: %s (%d character(s) on it)", tostring(ns.profileName), #ns.ProfileUsers(ns.profileName or "")))
    if ns.Addons then
        local parts = {}
        for _, e in ipairs(ns.Addons.list) do
            parts[#parts + 1] = e.name .. " " .. ns.Addons.Status(e) .. ((ns.profile.addonIgnore or {})[e.key] and " (ignored)" or "")
        end
        line("Recommended addons: " .. table.concat(parts, ", ") .. (ns.profile.addonWarnings and "" or "; login note off"))
    end
    if ns.Explore and ns.Explore.Zone() then
        local e = plan and plan.explore
        line(string.format("Exploring: %s (map %d)%s", ns.Explore.Name(), ns.Explore.Zone(),
            e and string.format(", %d/%d areas left", e.left, e.total) or ""))
    end
    do
        local waiting = ns.Filter.WaitingInLog()
        if #waiting > 0 then
            line(string.format("In your log but above your level for now: %d (first opens at level %s)", #waiting, tostring(waiting[1].opens)))
        end
    end
    do
        local unknown = {}
        for id, a in pairs(ns.State.active) do
            if not ns.Data.index[id] then unknown[#unknown + 1] = string.format("%s (%d)", tostring(a.title), id) end
        end
        if #unknown > 0 then
            line("In your log but not in the quest data: " .. table.concat(unknown, ", "))
        end
    end
    if ns.Holiday then
        local names = {}
        for n in pairs(ns.Holiday.Active()) do names[#names + 1] = n end
        table.sort(names)
        line(string.format("Holidays on: %s (%s), holiday quests %s", #names > 0 and table.concat(names, ", ") or "none",
            ns.Holiday.calendar and "calendar" or "usual dates", ns.profile.holidayQuests and "on" or "off"))
    end
    if ns.char and ns.char.lastOrphan then
        local o = ns.char.lastOrphan
        line(string.format("Dropped a %s step for a quest not in your log: %s (%d), %s", o.kind, tostring(o.name), o.quest,
            date("%m-%d %H:%M", o.at)))
    end
    if plan and plan.prereqChains then
        line(string.format("Grey prerequisite chains: %d considered, %d in route", plan.prereqChains, plan.prereqChosen or 0))
    end
    local seen, shown = {}, 0
    for _, e in ipairs(WaystrideDB.errors or {}) do
        local key = e.where .. e.err
        if not seen[key] and shown < 3 then
            seen[key] = true
            shown = shown + 1
            line(string.format("Error (v%s) in %s: %s", tostring(e.v), e.where, e.err))
        end
    end
    if shown == 0 then line("No errors recorded.") end
    local text = table.concat(out, "\n")
    ns.profile.lastDiag = text
    if quiet then return text end
    -- A copy window (Ctrl+C), with chat as the fallback.
    if ns.Share and ns.Share.ShowText then
        ns.Share.ShowText("Waystride diagnosis: press Ctrl+C to copy", text)
        ns.Print("Diagnosis opened in a window. Ctrl+C copies it; /ws diag chat prints it here instead.")
    else
        for _, t in ipairs(out) do ns.Print(t) end
    end
end

-- /ws report: everything needed to replay a wrong step, in one copy window.
-- The current step and why, the next steps, the quest log with IDs and progress,
-- then the full diagnosis.
local function stepLine(i, st)
    local q = st.quest
    local parts = { string.format("%d. %s", i, ns.Planner.Describe(st)) }
    local meta = { "kind " .. tostring(st.kind) }
    if q then meta[#meta + 1] = "quest " .. q end
    if st.index then meta[#meta + 1] = "objective " .. st.index end
    if st.point then
        meta[#meta + 1] = string.format("area %s at %.1f, %.1f", tostring(st.point.area),
            st.point.mx or 0, st.point.my or 0)
    elseif st.anywhere then
        meta[#meta + 1] = "no location"
    end
    if st.after then
        local a = {}
        for k in pairs(st.after) do a[#a + 1] = tostring(k) end
        meta[#meta + 1] = "after " .. table.concat(a, ",")
    end
    if st.unlocks then meta[#meta + 1] = "unlocks " .. st.unlocks end
    return parts[1] .. "  [" .. table.concat(meta, ", ") .. "]"
end

function ns.Report()
    local S = ns.State
    S.RefreshAll()
    local out = {}
    local function line(t) out[#out + 1] = t end
    local plan = ns.Planner.plan
    line("WAYSTRIDE REPORT " .. (date and date("%Y-%m-%d %H:%M") or ""))
    line("")
    line("Current step and the next ones:")
    if plan and plan.steps[1] then
        for i = 1, math.min(10, #plan.steps) do line("  " .. stepLine(i, plan.steps[i])) end
        local cur = plan.steps[1]
        if cur.quest and cur.quest > 0 then
            local ok, why = ns.Util.Try(ns.Filter.Check, cur.quest, S.level)
            local rec = ns.Data.Get(cur.quest)
            line("")
            line(string.format("Current quest %d (%s): check %s%s", cur.quest, rec and rec.name or "?",
                tostring(ok), why and (", " .. tostring(why)) or ""))
            if rec then
                local function list(t) local o = {} for _, v in ipairs(t or {}) do o[#o + 1] = tostring(v) end return table.concat(o, ",") end
                line(string.format("  level %s, min %s, class quest %s, pre single {%s}, pre group {%s}, next %s, breadcrumb for %s, exclusive {%s}",
                    tostring(rec.level), tostring(rec.minLevel), tostring(rec.classQuest), list(rec.preSingle), list(rec.preGroup),
                    tostring(rec.next), tostring(rec.breadcrumbFor), list(rec.exclusive)))
            end
        end
    else
        line("  (no steps)")
    end
    if ns.Panels and ns.Panels.render and ns.Panels.render.why then
        local okW, why = pcall(ns.Panels.render.why)
        if okW and type(why) == "string" then
            line("")
            line("Why tab:")
            line(why)
        end
    end
    line("")
    line("Quest log:")
    local ids = {}
    for id in pairs(S.active) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local a = S.active[id]
        local rec = ns.Data.Get(id)
        local objs = {}
        for _, o in ipairs(a.objectives or {}) do
            objs[#objs + 1] = string.format("%s %s/%s%s", tostring(o.text or o.type), tostring(o.have), tostring(o.need), o.finished and " done" or "")
        end
        local name = tostring(a.title)
        if rec and rec.name and rec.name ~= a.title then name = name .. " (data: " .. rec.name .. ")" end
        if not rec then name = name .. " (not in the quest data)" end
        line(string.format("  %d %s%s%s: %s", id, name, a.complete and ", complete" or "",
            S.TimeLeft and S.TimeLeft(id) and string.format(", timer %ds", S.TimeLeft(id)) or "",
            #objs > 0 and table.concat(objs, "; ") or "no objectives"))
    end
    line("")
    line("Gear:")
    local okG, gearLines = pcall(ns.Gear.Status)
    for _, l in ipairs(okG and gearLines or { "  failed: " .. tostring(gearLines) }) do line(l) end
    line("")
    line("Diagnosis:")
    line(diag(true))
    return table.concat(out, "\n")
end

function ns.HandleCommand(msg)
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    arg = arg or ""

    if cmd == "" then
        ns.UI.Toggle()
    elseif cmd == "help" then
        for _, line in ipairs(HELP) do ns.Print(line) end
    elseif cmd == "mode" then
        if ns.SetMode(arg:lower()) then
            ns.Print("Mode: " .. ns.GetMode())
            ns.UI.Refresh()
        else
            ns.Print("Mode is normal or hardcore.")
        end
    elseif cmd == "lead" then
        setNumber("safetyLead", arg, 0, 10)
    elseif cmd == "info" then
        ns.Panels.Show(arg ~= "" and arg:lower() or nil)
    elseif cmd == "professions" or cmd == "prof" then
        ns.Panels.Show("professions")
    elseif cmd == "legacy" then
        ns.Panels.Show("legacy")
    elseif cmd == "pvp" then
        ns.profile.pvpContent = onoff(arg)
        ns.Print("PvP content " .. (ns.profile.pvpContent and "included" or "avoided"))
        ns.Fire("WS_REPLAN", "setting")
    elseif cmd == "cleanup" then
        local Cl = ns.Cleanup
        local sub, rest = arg:match("^(%S*)%s*(.-)$")
        if arg == "off" or arg == "stop" then
            Cl.Stop()
        elseif sub == "group" or sub == "elite" or sub == "dungeon" then
            local on = onoff(rest)
            if sub ~= "dungeon" then Cl.SetFlag("elite", on) end
            if sub ~= "elite" then Cl.SetFlag("dungeon", on) end
            local fl = Cl.Flags()
            ns.Print(string.format("Zone cleanup: elite quests %s, dungeon/raid quests %s.", fl.elite and "in" or "out", fl.dungeon and "in" or "out"))
        elseif arg == "" then
            ns.Panels.Show("cleanup")
        elseif arg == "here" then
            Cl.Start()
            ns.Panels.Show("cleanup")
        else
            local area, name = Cl.FindZone(arg)
            if not area then ns.Print("No zone matches \"" .. arg .. "\".") return end
            Cl.Start(area)
            ns.Panels.Show("cleanup")
        end
    elseif cmd == "profile" or cmd == "profiles" then
        local sub, rest = arg:match("^(%S*)%s*(.-)$")
        sub = sub:lower()
        if sub == "" or sub == "list" then
            ns.Print("This character uses profile " .. tostring(ns.profileName) .. ".")
            for _, name in ipairs(ns.ProfileNames()) do
                local users = ns.ProfileUsers(name)
                ns.Print(string.format("  %s%s: %s", name, name == ns.profileName and " (this one)" or "",
                    #users > 0 and table.concat(users, ", ") or "no characters"))
            end
        elseif sub == "use" or sub == "copy" or sub == "delete" then
            local name = ns.FindProfile(rest)
            if not name then ns.Print("No profile matches \"" .. rest .. "\". /ws profile list shows them.") return end
            if sub == "use" then
                ns.UseProfile(name)
                ns.Print("Now using profile " .. name .. ". Characters on it share its settings.")
            elseif sub == "copy" then
                if ns.CopyProfile(name) then ns.Print("Copied settings from " .. name .. " into " .. ns.profileName .. ".")
                else ns.Print("That is the profile you are on.") end
            else
                local ok, why = ns.DeleteProfile(name)
                ns.Print(ok and ("Deleted profile " .. name .. ".") or ("Can't delete " .. name .. ": " .. tostring(why) .. "."))
            end
        elseif sub == "new" then
            if rest == "" then ns.Print("/ws profile new <name>") return end
            if ns.NewProfile(rest) then ns.Print("Now using new profile " .. rest .. ", a copy of your current settings.")
            else ns.Print("A profile named " .. rest .. " already exists.") end
        elseif sub == "reset" then
            ns.ResetProfile()
            ns.Print("Profile " .. ns.profileName .. " reset to defaults.")
        else
            ns.Print("/ws profile [list|use <name>|copy <name>|new <name>|reset|delete <name>]")
        end
    elseif cmd == "addons" then
        local Ad = ns.Addons
        local sub, rest = arg:match("^(%S*)%s*(.-)$")
        if sub == "warn" then
            ns.profile.addonWarnings = onoff(rest)
            ns.Print("Login note about recommended addons: " .. (ns.profile.addonWarnings and "on" or "off"))
        elseif sub == "ignore" then
            local name, flag = rest:match("^(.-)%s+(%a+)$")
            if flag ~= "on" and flag ~= "off" then name, flag = rest, nil end
            local e = Ad.Find(name)
            if not e then ns.Print("Recommended addons: spf (Shortest Path Forever), legacy (Legacy Forever).") return end
            Ad.Ignore(e.key, flag ~= "off")
            ns.Print(e.name .. (flag == "off" and " is back in the login note." or " is left out of the login note."))
        else
            Ad.Warn(true)
            if #Ad.Missing(true) == 0 then Ad.ShowWindow() end
        end
    elseif cmd == "main" then
        if arg == "on" then ns.Main.SetStyle("main")
        elseif arg == "off" then if ns.Main.On() then ns.Main.SetStyle("leveling") end
        else for _, line in ipairs(ns.Main.Status()) do ns.Print(line) end end
    elseif cmd == "completionist" or cmd == "comp" then
        if arg == "on" or arg == "off" then ns.Completionist.SetOn(arg == "on")
        elseif ns.Completionist.ORDER_NAMES[arg] then
            ns.Completionist.SetOrder(arg)
            ns.Completionist.SetOn(true)
        else ns.Print(ns.Completionist.Status()) end
    elseif cmd == "explore" then
        local Ex = ns.Explore
        if arg == "off" or arg == "stop" then
            Ex.Stop()
        elseif arg == "list" then
            local n = 0
            for _, z in ipairs(Ex.Zones()) do
                if z.missing > 0 then
                    n = n + 1
                    ns.Print(string.format("  %s: %d of %d left%s", z.name, z.missing, z.total,
                        z.min and string.format(" (level %d-%d)", z.min, z.max) or ""))
                end
            end
            if n == 0 then ns.Print("Every zone is fully explored.") end
        elseif arg == "" or arg == "here" then
            if arg == "" and Ex.Zone() then
                local e = ns.Planner.plan and ns.Planner.plan.explore
                ns.Print(string.format("Exploring %s%s. /ws explore off to stop.", Ex.Name(),
                    e and string.format(": %d of %d areas left", e.left, e.total) or ""))
                return
            end
            Ex.Start()
        else
            local map = Ex.FindZone(arg)
            if not map then ns.Print("No zone with exploration data matches \"" .. arg .. "\".") return end
            Ex.Start(map)
        end
    elseif cmd == "tame" then ns.Taming.Command(arg)
    elseif cmd == "farm" then
        if arg == "stop" or arg == "off" then
            if not ns.Farm.Stop() then ns.Print("You are not farming.") end
        elseif arg == "" then ns.FarmPanel.Toggle()
        else ns.FarmPanel.Show(); ns.FarmPanel.Search(arg) end
    elseif cmd == "defer" then
        local step = ns.Planner.plan and ns.Planner.plan.steps[1]
        if not step or not step.quest or step.quest <= 0 then ns.Print("The current step is not a quest.") return end
        ns.Defer.Defer(step.quest, tonumber(arg))
    elseif cmd == "undefer" then
        local list = ns.char.deferred or {}
        if arg == "all" or arg == "" then
            local n = 0
            for _ in pairs(list) do n = n + 1 end
            if arg == "" and n > 1 then
                for id, l in pairs(list) do
                    local r = ns.Data.Get(id)
                    ns.Print(string.format("  %s (until %d): /ws undefer %d", r and r.name or id, l, id))
                end
                ns.Print("/ws undefer all brings them all back.")
                return
            end
            for _ in pairs(ns.char.parked or {}) do n = n + 1 end
            ns.Stall.Clear()
            ns.Defer.Undefer(nil)
            ns.Print(n .. " deferred quest" .. (n == 1 and "" or "s") .. " back in the route.")
        else
            if ns.char.parked and tonumber(arg) then ns.char.parked[tonumber(arg)] = nil end
            ns.Defer.Undefer(tonumber(arg))
            ns.Print("Back in the route.")
        end
    elseif cmd == "kills" then
        if arg == "lock" or arg == "unlock" then
            ns.profile.killsLocked = arg == "lock"
            ns.Print("Kills panel " .. arg .. "ed")
        elseif arg == "reset" then
            ns.profile.killsPos = nil
            ns.Kills.frame.positioned = nil
            ns.Kills.frame:ClearAllPoints()
            ns.Kills.frame:SetPoint("RIGHT", UIParent, "RIGHT", -40, -120)
            ns.Kills.Refresh()
        else
            ns.Kills.Toggle(arg == "" and nil or onoff(arg))
            ns.Print("Kills panel " .. (ns.profile.killsPanel and "on" or "off"))
        end
    elseif cmd == "pet" then
        if arg == "first" or arg == "info" or arg == "off" then
            ns.profile.petCatchUp = arg
            ns.Print("Pet catch-up: " .. arg)
            ns.Fire("WS_REPLAN", "setting")
            return
        end
        local st = ns.Pet.Status()
        if not st then ns.Print("No hunter pet out.") return end
        ns.Print(string.format("%s is level %d, %d below you%s.", st.name or "Your pet", st.level, st.gap,
            st.xpMax and string.format(" (%d%% to next level)", math.floor((st.xp or 0) / st.xpMax * 100)) or ""))
        local behind = ns.Pet.Behind()
        local probe = behind or (st.gap > 0 and { level = st.level, xp = st.xp, xpMax = st.xpMax, target = st.level + st.gap })
        if not probe then ns.Print("Your pet is caught up.") return end
        local okS, spot = ns.Util.Try(ns.Pet.Spot, probe, ns.Geo.PlayerPoint(), ns.Planner.plan and ns.Planner.plan.steps)
        if okS and spot then
            ns.Print(string.format("Best spot: %s (level %d-%d) in %s, mobs %d-%d are green to yellow for the pet.",
                tostring(spot.name), spot.min or 0, spot.max or 0, ns.Geo.AreaName(spot.point.area) or "?",
                spot.lo, spot.hi))
            if spot.killsToLevel then
                ns.Print(string.format("About %d kills to pet level %d, %d to reach level %d.", spot.killsToLevel, st.level + 1,
                    spot.kills or spot.killsToLevel, probe.target))
            end
        else
            ns.Print("No grind spot found for the pet's level nearby yet (the NPC index may still be building).")
        end
        if not behind then
            ns.Print(string.format("Catch-up starts at %d levels behind (setting: %s).", ns.profile.petGapStart or 3, ns.profile.petCatchUp or "off"))
        end
    elseif cmd == "dungeons" then
        ns.Panels.Show("dungeons")
    elseif cmd == "prepare" then
        local key = arg:upper()
        if key == "" or key == "OFF" then ns.Dungeons.Prepare(nil) ns.Print("Not preparing a dungeon.")
        elseif ns.Dungeons.Get(key) then ns.Dungeons.Prepare(key) ns.Print("Preparing " .. ns.Dungeons.Get(key).name .. ".")
        else ns.Print("Unknown dungeon key. See /ws dungeons.") end
    elseif cmd == "logout" then
        local n = tonumber(arg)
        if arg == "off" then
            ns.Session.PlayOn()
            ns.Print("Playing on: no log-out stop for the rest of this session.")
        elseif arg == "" or (n and n >= 1 and n <= 600) then
            ns.Session.LogOutIn(n or 20)
            ns.Print(string.format("The route now ends at an inn in about %d minutes.", n or 20))
        else
            ns.Print("/ws logout <minutes>, or /ws logout off.")
        end
    elseif cmd == "session" then
        setNumber("sessionMinutes", arg, 0, 240)
    elseif cmd == "danger" then
        local id = tonumber(arg)
        local rec = id and ns.Data.index[id] and ns.Data.Get(id)
        if rec then
            local score, why = ns.Danger.Score(rec, ns.State.level)
            ns.Print(string.format("%s: danger %d (%s)%s", rec.name, score, ns.Danger.Label(score),
                #why > 0 and (": " .. table.concat(why, "; ")) or ""))
        end
    elseif cmd == "export" then
        ns.Share.ShowExport()
    elseif cmd == "import" then
        ns.Share.ShowImport()
    elseif cmd == "config" or cmd == "settings" or cmd == "options" then
        ns.Settings.Toggle()
    elseif cmd == "steps" then
        setNumber("stepsShown", arg, 0, 12)
        ns.UI.Refresh()
    elseif cmd == "hcfree" then
        setNumber("hardcoreFreeLevel", arg, 0, 20)
    elseif cmd == "hczones" then
        setNumber("hardcoreMaxZones", arg, 0, 10)
    elseif cmd == "above" then
        setNumber("maxAboveLevel", arg, 0, 5)
    elseif cmd == "horizon" then
        setNumber("horizonMinutes", arg, 10, 180)
    elseif cmd == "elite" then
        if ns.GetMode() == "hardcore" then ns.profile.hardcoreAllowElite = onoff(arg)
        else ns.profile.includeEliteQuests = onoff(arg) end
        ns.Fire("WS_REPLAN", "setting")
    elseif cmd == "dungeon" then
        if ns.GetMode() == "hardcore" then ns.profile.hardcoreAllowDungeon = onoff(arg)
        else ns.profile.includeDungeonQuests = onoff(arg) end
        ns.Fire("WS_REPLAN", "setting")
    elseif cmd == "arrow" then
        local v = arg:lower()
        if v == "auto" or v == "spf" or v == "tomtom" or v == "blizzard" or v == "own" or v == "off" then
            ns.profile.arrow = v
            ns.Print("Arrow: " .. v .. " (using " .. ns.Nav.Provider() .. ")")
            local plan = ns.Planner.plan
            ns.Nav.Clear()
            ns.Nav.Refresh(plan)
        else
            ns.Print("Arrow is auto, spf, tomtom, blizzard, own or off.")
        end
    elseif cmd == "turnin" then
        if ns.Planner.turnIn then ns.Planner.StopTurnIn() ns.Print("Turn-in run stopped.")
        else ns.Planner.StartTurnIn() ns.Print("Turn-in run: handing in every completed quest.") end
    elseif cmd == "auto" then
        local v = onoff(arg)
        ns.profile.autoAccept, ns.profile.autoTurnIn = v, v
        ns.Print("Auto accept and turn-in " .. (v and "on" or "off"))
    elseif cmd == "reward" then
        local v = arg:lower()
        if v == "upgrade" or v == "value" or v == "ask" then
            ns.profile.rewardChoice = v
            ns.Print("Reward choice: " .. v)
        else
            ns.Print("Reward choice is upgrade, value or ask.")
        end
    elseif cmd == "party" then
        local word, who = arg:lower():match("^(%S*)%s*(.-)$")
        if word == "lead" then ns.Party.Lead()
        elseif word == "stop" then
            if not ns.Party.Stop() then ns.Print("You are not leading or following a route.") end
        elseif word == "follow" then
            local pick
            for _, m in ipairs(ns.Party.List()) do
                if m.leading and (who == "" or m.name:lower():find(who, 1, true) == 1) then pick = pick or m.name end
            end
            if pick then ns.Party.Follow(pick) else ns.Print("Nobody in your party is leading a route.") end
        else ns.Panels.Show("group") end
    elseif cmd == "pace" then
        if arg == "reset" then
            ns.Pace.Reset()
            ns.PacePanel.Refresh()
            ns.Print("Pace stats of this character start over.")
        else
            ns.PacePanel.Toggle()
        end
    elseif cmd == "questlog" then
        ns.LogCleanup.Toggle()
    elseif cmd == "gear" then
        local word, rest = arg:lower():match("^(%S*)%s*(.-)$")
        if word == "" then
            ns.GearPanel.Toggle()
        elseif word == "find" then
            if rest == "stop" then
                if not ns.GearFinder.Clear() then ns.Print("You are not going for an item.") end
            else ns.FinderPanel.Toggle() end
        elseif word == "list" then
            for _, l in ipairs(ns.Gear.Status()) do ns.Print(l) end
        elseif word == "equip" then
            if ns.Gear.SetEquip(rest) then ns.Print("Auto-equip: " .. ns.Gear.EQUIP_NAMES[rest] .. ".")
            else ns.Print("Auto-equip is off, quest or all.") end
        elseif word == "reset" then
            ns.Gear.ResetLeft()
            ns.Print("Auto-equip may use items you had taken off again.")
        elseif ns.Gear.SetSpec((arg:lower():gsub("%s+", "-"))) then
            ns.Print("Gear is rated for " .. ns.Gear.Spec().name .. ".")
        else
            local values = ns.Gear.SpecChoices()
            ns.Print("Rate gear for: " .. table.concat(values, ", ") .. ".")
        end
    elseif cmd == "autoflight" then
        ns.profile.autoFlight = onoff(arg)
        ns.Print("Auto flight " .. (ns.profile.autoFlight and "on" or "off"))
    elseif cmd == "speed" then
        if arg == "reset" then
            ns.Learn.Reset()
            ns.Print("Your measured speed starts over.")
            ns.Fire("WS_REPLAN", "setting")
            return
        end
        local lines = ns.Learn.Lines()
        if #lines == 0 then ns.Print("Nothing measured yet. It builds up as you finish steps.") end
        for _, l in ipairs(lines) do ns.Print(l) end
    elseif cmd == "replan" then
        ns.State.RefreshAll()
        ns.Planner.fresh = true
        ns.Planner.Replan(true, false)
        local plan = ns.Planner.plan
        if plan then ns.Print(string.format("%d candidates, %d steps.", plan.candidates, #plan.steps)) end
    elseif cmd == "skip" then
        local id = tonumber(arg)
        if id then ns.UI.Skip(id) end
    elseif cmd == "unskip" then
        if arg == "all" then
            wipe(ns.char.skipped)
            ns.Completionist.UnskipAreas()
            ns.Explore.Retry()
            ns.Services.UnskipFlights()
            ns.Hearth.Unskip()
        elseif tonumber(arg) then ns.char.skipped[tonumber(arg)] = nil end
        ns.Fire("WS_REPLAN", "unskip")
    elseif cmd == "why" then
        local id = tonumber(arg)
        if id then
            local rec = ns.Data.index[id] and ns.Data.Get(id)
            ns.Print((rec and rec.name or ("Quest " .. id)) .. ": " .. ns.Filter.Explain(id))
        elseif arg ~= "" then
            -- By name, or part of one.
            local want, exact, some = arg:lower(), {}, {}
            for q in pairs(ns.Data.index) do
                local okN, name = pcall(ns.LibQuestieDB.Quest.name, q)
                name = okN and type(name) == "string" and name:lower() or nil
                if name == want then exact[#exact + 1] = q elseif name and name:find(want, 1, true) then some[#some + 1] = q end
            end
            local list = #exact > 0 and exact or some
            table.sort(list)
            if #list == 0 then ns.Print("No quest named \"" .. arg .. "\".") end
            for i = 1, math.min(5, #list) do
                local q = ns.Data.Get(list[i])
                ns.Print(string.format("%s (%d): %s", q and q.name or "Quest", list[i], ns.Filter.Explain(list[i])))
            end
            if #list > 5 then ns.Print((#list - 5) .. " more. Type more of the name.") end
        end
    elseif cmd == "harvest" then
        local n, giver, xp = ns.Harvester.Stats()
        ns.Print(string.format("Harvested %d quests (%d with giver location, %d with XP). Pace %.1fs per objective.",
            n, giver, xp, ns.Harvester.Pace()))
    elseif cmd == "status" then
        status()
    elseif cmd == "diag" then
        if arg == "chat" then
            local share = ns.Share
            ns.Share = nil
            diag()
            ns.Share = share
        else
            diag()
        end
    elseif cmd == "holidays" then
        if arg ~= "" then
            ns.profile.holidayQuests = onoff(arg)
            ns.Fire("WS_REPLAN", "setting")
        end
        local names = {}
        for n in pairs(ns.Holiday.Active()) do names[#names + 1] = n end
        table.sort(names)
        local count = 0
        for id in pairs(ns.HolidayData.quests) do if ns.Holiday.QuestActive(id) then count = count + 1 end end
        ns.Print(string.format("Holidays on: %s. %d quests for them. Holiday quests in the route: %s.",
            #names > 0 and table.concat(names, ", ") or "none", count, ns.profile.holidayQuests and "on" or "off"))
        -- What is not available yet, and why: level, set days, or another version.
        local later, seen = {}, {}
        for id, e in pairs(ns.HolidayData.quests) do
            local idx = ns.Data.index[id]
            if idx and ns.Holiday.Active()[e[1]] and not ns.State.completed[id] and not ns.State.active[id] then
                local rec = ns.Data.Get(id)
                local okC, _, why = ns.Util.Try(ns.Filter.Check, id, ns.State.level)
                if not okC then why = nil end
                local name = rec and rec.name or tostring(id)
                if why and not seen[name] and (why == "too low" or (why == "holiday" and e[2])) then
                    seen[name] = true
                    later[#later + 1] = why == "too low" and string.format("%s opens at level %d", name, rec.minLevel or 0)
                        or (function()
                            local d, m = e[2]:match("(%d+)/(%d+)")
                            local months = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
                            return string.format("%s opens on %s %s", name, months[tonumber(m)] or m, d)
                        end)()
                end
            end
        end
        table.sort(later)
        if #later > 0 then ns.Print("Not yet: " .. table.concat(later, "; ") .. ".") end
    elseif cmd == "focus" then
        local Fo = ns.Focus
        if arg == "off" or arg == "clear" then
            Fo.Clear()
        elseif arg == "here" then
            Fo.SetZone((ns.Geo.PlayerPoint() or {}).area)
        elseif arg == "" then
            ns.Panels.Show("focus")
        else
            local kind, id, name = Fo.Find(arg)
            if kind == "quest" then Fo.SetQuest(id)
            elseif kind == "zone" then Fo.SetZone(id, name)
            else ns.Print("No zone or quest matches \"" .. arg .. "\".") end
        end
    elseif cmd == "pause" then
        ns.SetPaused(true)
    elseif cmd == "resume" then
        ns.SetPaused(false)
    elseif cmd == "report" then
        local text = ns.Report()
        if ns.Share and ns.Share.ShowText then
            ns.Share.ShowText("Waystride report: press Ctrl+C to copy", text)
        else
            for t in text:gmatch("[^\n]+") do ns.Print(t) end
        end
    elseif cmd == "clearerrors" then
        WaystrideDB.errors = {}
        ns.Print("Error history cleared.")
    elseif cmd == "debug" then
        ns.profile.debug = not ns.profile.debug
        ns.Print("Debug " .. (ns.profile.debug and "on" or "off"))
    else
        for _, line in ipairs(HELP) do ns.Print(line) end
    end
end

ns.loaded.Commands = true

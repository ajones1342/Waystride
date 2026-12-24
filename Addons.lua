-- Recommended addons: a note at login when one is missing or turned off.
-- Turn it off for all of them in settings or with /ws addons warn off, or for one
-- with /ws addons ignore <name>.
local _, ns = ...
if ns.disabled then return end

local Ad = {}
ns.Addons = Ad

-- Required: shown in the /ws addons window (Waystride already says at login when
-- it is missing). Optional: other arrows, listed in the window only, never warned about.
Ad.required = {
    { key = "questie", folders = { "Questie", "QuestieDB" }, name = "Questie",
      why = "the quest, NPC and object data (QuestieDB) Waystride plans from",
      url = "https://www.curseforge.com/wow/addons/questie" },
}
Ad.optional = {
    { key = "tomtom", folders = { "TomTom" }, name = "TomTom",
      why = "an arrow, used when Shortest Path Forever is not installed",
      url = "https://www.curseforge.com/wow/addons/tomtom" },
    { key = "waypointui", folders = { "WaypointUI", "Waypoint UI" }, name = "Waypoint UI",
      why = "the game's waypoint shown as a 3D navigator",
      url = "https://www.curseforge.com/wow/addons/waypointui" },
}

Ad.list = {
    { key = "spf", folders = { "ShortestPathForever" }, name = "Shortest Path Forever",
      why = "terrain-aware navigation along the route",
      url = "https://www.curseforge.com/wow/addons/shortest-path-forever" },
    { key = "legacy", folders = { "LegacyForever" }, name = "Legacy Forever",
      why = "Legacy challenge objectives on the map and exploration detours in your route",
      url = "https://www.curseforge.com/wow/addons/legacy-forever" },
}

local function api(name)
    return (C_AddOns and C_AddOns[name]) or rawget(_G, name)
end

-- "loaded", "disabled" (installed but not on) or "missing".
function Ad.Status(entry)
    local isLoaded, getInfo = api("IsAddOnLoaded"), api("GetAddOnInfo")
    local exists = api("DoesAddOnExist")
    for _, folder in ipairs(entry.folders) do
        if isLoaded then
            local ok, loaded = pcall(isLoaded, folder)
            if ok and loaded then return "loaded" end
        end
    end
    for _, folder in ipairs(entry.folders) do
        local present = false
        if exists then
            local ok, yes = pcall(exists, folder)
            present = ok and yes and true or false
        elseif getInfo then
            local ok, name, _, _, _, reason = pcall(getInfo, folder)
            present = ok and name ~= nil and reason ~= "MISSING"
        end
        if present then return "disabled" end
    end
    return "missing"
end

local function ignored()
    ns.profile.addonIgnore = ns.profile.addonIgnore or {}
    return ns.profile.addonIgnore
end

-- Recommended addons that are not running and not ignored: { entry, status }.
function Ad.Missing(all)
    local out = {}
    for _, e in ipairs(Ad.list) do
        local st = Ad.Status(e)
        if st ~= "loaded" and (all or not ignored()[e.key]) then out[#out + 1] = { entry = e, status = st } end
    end
    return out
end

function Ad.Find(text)
    text = (text or ""):lower():gsub("%s+", "")
    for _, e in ipairs(Ad.list) do
        if e.key == text or e.name:lower():gsub("%s+", ""):find(text, 1, true) then return e end
    end
end

function Ad.Ignore(key, on)
    ignored()[key] = on and true or nil
end

local function line(m)
    local state = m.status == "disabled" and "is installed but turned off" or "is not installed"
    local tail = ignored()[m.entry.key] and " (note turned off: /ws addons ignore " .. m.entry.key .. " off)" or ""
    return string.format("%s %s. It adds %s.%s", m.entry.name, state, m.entry.why, tail)
end

-- Every recommended addon with its state and CurseForge link, in a window you can
-- copy from (chat cannot open links).
function Ad.ShowWindow()
    local rows = { "Addons for Waystride. Select a link and press Ctrl+C to copy it.", "" }
    local function group(title, list, verb)
        rows[#rows + 1] = title
        for _, e in ipairs(list) do
            local st = Ad.Status(e)
            local state = st == "loaded" and "running" or st == "disabled" and "installed but turned off (enable it in the AddOns list)" or "not installed"
            rows[#rows + 1] = string.format("  %s: %s", e.name, state)
            rows[#rows + 1] = "    " .. verb .. " " .. e.why .. "."
            rows[#rows + 1] = "    " .. e.url
        end
        rows[#rows + 1] = ""
    end
    group("Required", Ad.required, "Provides")
    group("Recommended", Ad.list, "Adds")
    group("Optional", Ad.optional, "Adds")
    rows[#rows + 1] = "/ws addons warn off stops the login note. /ws addons ignore spf or legacy leaves out one."
    if ns.Share and ns.Share.ShowText then ns.Share.ShowText("Waystride: recommended addons", table.concat(rows, "\n")) end
end

function Ad.Warn(force)
    if not force and not ns.profile.addonWarnings then return end
    local missing = Ad.Missing(force)
    if #missing == 0 then
        if force then ns.Print("All recommended addons are running.") end
        return
    end
    for _, m in ipairs(missing) do ns.Print(line(m) .. " " .. m.entry.url) end
    if force then
        Ad.ShowWindow()
    else
        ns.Print("/ws addons opens these links in a window you can copy from. Stop this note: /ws addons ignore <name> for one, or /ws addons warn off (also in settings).")
    end
end

ns.On("WS_READY", function()
    if C_Timer and C_Timer.After then C_Timer.After(6, function() Ad.Warn() end) else Ad.Warn() end
end)

ns.loaded.Addons = true

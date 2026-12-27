-- Waystride: dynamic leveling route planner for WoW Forever.
-- Core: library binding, saved variables, event bus and startup.

local addonName, ns = ...

ns.name = addonName
-- Version: the WoW Forever client version this release is built for, then the
-- release number for that client (back to 1 when the client changes).
ns.clientVersion = "1.60.1"
ns.release = 1
ns.version = ns.clientVersion .. "-" .. ns.release

ns.loaded = {}

-- Key binding labels (Key Bindings > AddOns).
BINDING_HEADER_WAYSTRIDE = "Waystride"
_G["BINDING_NAME_CLICK WaystrideItemButton:LeftButton"] = "Use quest item for current step"
_G["BINDING_NAME_CLICK WaystrideTargetButton:LeftButton"] = "Target for current step"
BINDING_NAME_WAYSTRIDE_TOGGLE = "Show or hide the step list"
BINDING_NAME_WAYSTRIDE_PAUSE = "Pause or resume the guidance"
function WaystrideToggle() if ns.UI then ns.UI.Toggle() end end
ns.errors = {}

-- /ws is registered here, before anything can fail, so it always answers.
SLASH_WAYSTRIDE1 = "/ws"
SLASH_WAYSTRIDE2 = "/waystride"
SlashCmdList.WAYSTRIDE = function(msg)
    if ns.disabled then
        print("|cffff6060" .. addonName .. ":|r " .. tostring(ns.disabledReason))
        return
    end
    if ns.HandleCommand then
        ns.HandleCommand(msg or "")
    else
        print("|cffff6060" .. addonName .. ":|r a module failed to load. Type /console scriptErrors 1, then /reload, and note the first error.")
    end
end

-- QuestieDB. Prefer GetLibQuestieDB (contract 6); fall back to the older global so
-- released QuestieDB builds from before contract 6 still work.
local LibQuestieDB, refusal
if GetLibQuestieDB then
    LibQuestieDB, refusal = GetLibQuestieDB(6, addonName)
    if not LibQuestieDB then
        -- Installed QuestieDB may predate contract 6 but still have what we read.
        for contract = 5, 4, -1 do
            LibQuestieDB = GetLibQuestieDB(contract, addonName)
            if LibQuestieDB then break end
        end
    end
end
if not LibQuestieDB then LibQuestieDB = rawget(_G, "LibQuestieDB") end

local function missingApi(lib)
    if type(lib) ~= "table" then return "Questie (which provides QuestieDB) is not installed or not enabled." end
    if not (lib.Quest and lib.Quest.GetAll and lib.Quest.GetAllIds) then return "QuestieDB is too old (no Quest.GetAll)." end
    if not (lib.Npc and lib.Npc.spawns) then return "QuestieDB is too old (no Npc.spawns)." end
    if not (lib.Support and lib.Support.Get) then return "QuestieDB is too old (no Support data)." end
    if not (lib.Enum and lib.Enum.raceMaskById) then return "QuestieDB is too old (needs contract 3 or later)." end
    return nil
end

local problem = missingApi(LibQuestieDB)
if problem then
    ns.disabled = true
    ns.disabledReason = problem .. (refusal and (" " .. tostring(refusal)) or "")
        .. " Install or update QuestieDB from CurseForge or Wago, then /reload."
    local warn = CreateFrame("Frame")
    warn:RegisterEvent("PLAYER_LOGIN")
    warn:SetScript("OnEvent", function()
        print("|cffff6060" .. addonName .. ":|r " .. ns.disabledReason)
    end)
    return
end
ns.LibQuestieDB = LibQuestieDB
ns.contract = LibQuestieDB.contractVersion

ns.defaults = {
    profile = {
        mode = "normal",          -- "normal" or "hardcore"
        -- Normal mode level window, relative to player level.
        maxAboveLevel = 2,        -- quest level may be at most this far above you
        -- Hardcore mode: quest level + safetyLead must be <= player level.
        safetyLead = 2,
        hardcoreFreeLevel = 6,    -- at or below this level, hardcore skips the level lead
        hardcoreMaxZones = 2,     -- hardcore: quests more zones away than this give way to grinding nearby (0 = no limit)
        hardcoreAllowElite = false,
        hardcoreAllowDungeon = false,
        includeDungeonQuests = false,
        includeEliteQuests = true,
        horizonMinutes = 45,      -- how far ahead the planner looks
        maxQuestLog = 20,         -- overridden by the client value when available
        chainWeight = 0.35,       -- share of follow-up quest XP credited to a quest
        classQuestBonus = 2.0,    -- score multiplier for class quests
        mainDetourMinutes = 3,    -- main quests mode: extra travel a side quest may cost
        classChainFocus = true,   -- push class quest chains to the front of the route
        askDangerous = "class",   -- ask "now or later" for dangerous quests: "class", "all" or "off"
        stickiness = 1.15,        -- bonus for quests already in the current plan
        secondsPerKill = 22,
        secondsPerObject = 10,
        defaultDropRate = 0.4,
        runSpeed = 7,             -- yards per second on foot
        mountLevel = 40,
        mountSpeedMult = 1.6,
        flightSpeed = 32,         -- yards per second on a flight path
        continentPenalty = 300,   -- seconds added for a boat or zeppelin trip
        arrow = "auto",           -- "auto", "spf", "tomtom", "blizzard", "own", "off"
        autoFlight = true,        -- pick and take the best flight when a flight map opens
        spfStops = 3,             -- steps handed to Shortest Path Forever at once
        spfHideArrow = false,     -- with Waypoint UI loaded, hide Shortest Path's arrow and let Waypoint UI show the way
        riskNormal = 20,          -- how much danger costs, 0-100, normal mode
        riskHardcore = 70,        -- and hardcore mode
        hardcoreMaxDanger = 70,   -- hardcore refuses quests at or above this danger
        groupElites = true,       -- normal mode: elite quests join the route in groups of 3+
        trainStops = true,
        trainFirst = false,       -- opt-in: class training leads the route, however far the trainer is
        vendorStops = true,
        sellWhenFull = true,      -- bags full: the closest merchant goes to the front of the route
        minFreeSlots = 3,
        flightPathMinutes = 2,    -- learn flight paths that cost at most this many extra minutes (0: off)
        hearthHub = true,         -- suggest an inn the route keeps coming back to
        hearthMinutes = 5,        -- suggest an inn to set the Hearthstone at when it saves this many minutes (0: off)
        keepItems = true,         -- items a quest a few levels ahead needs: keep them, buy them in town
        deathHelp = true,         -- after a death in normal mode: body or spirit healer
        levelTiming = true,       -- time level-ups before the trainer or a town with new quests
        saferWalks = "hardcore",  -- plan around dangerous mobs on the way: "hardcore", "always" or "off"
        stallHelp = "ask",        -- an objective going far too slowly: "ask" on the card, "auto" leave it for later, "off"
        learnSpeed = true,        -- plan with this character's measured travel and work speed
        targetButton = true,      -- a button (and key) that targets the current step's mob or NPC
        targetMark = false,       -- it also puts a skull on the mob
        soundStep = true,         -- sound cues: step done, dangerous quest next, bags full
        soundDanger = true,
        soundBags = true,
        sessionMinutes = 0,       -- 0 = no session budget
        gatherHints = true,
        mapPins = true,
        gearFinder = true,        -- look for gear upgrades in the background and favor quests that reward one
        partySync = true,         -- share quest progress with party members who have Waystride
        mapRoute = true,          -- a line joins the pins in route order
        lockoutHours = 24,
        restWarning = true,
        addonWarnings = true,     -- note at login when a recommended addon is missing
        addonIgnore = {},         -- recommended addons the note leaves out, by key
        autoAccept = true,
        autoTurnIn = true,
        autoAcceptOnlyRoute = true, -- only accept quests Waystride would do
        rewardChoice = "upgrade", -- "upgrade" (best for your spec, else most valuable), "value", or "ask"
        gearTooltip = true,       -- show Waystride's rating on item tooltips
        autoEquip = "off",        -- opt-in: put better gear on, "quest" (quest rewards) or "all" (anything in your bags)
        autoQuestChat = true,     -- say in chat what was accepted or chosen
        serviceDetourSeconds = 420, -- longest detour for training, learning and restock stops
        cleanupElite = false,     -- zone cleanup includes elite quests
        cleanupDungeon = false,   -- zone cleanup includes dungeon and raid quests
        completionistExplore = true, -- completionist mode also uncovers each zone's map
        completionistOrder = "history", -- completionist zone order: history, level or near (Completionist.lua)
        completionistDanger = 45,    -- completionist mode comes back later for quests at or above this danger
        onTheWayYards = 60,       -- show ground pickups for other quests this close to your path (0: off)
        killsPanel = true,        -- kills-to-level panel for you and your pet
        killsLocked = false,      -- stop the kills panel from being dragged
        petCatchUp = "first",     -- hunter pet behind: "first" grind step, "info" note only, "off"
        petGapStart = 3,          -- start catching up at this many levels behind
        petGapStop = 1,
        petQuestLevels = 2,       -- quest mobs within this many levels of the pet's range go first (-1: off)           -- stop when the pet is within this many levels
        prereqChains = true,      -- do out-levelled prerequisites to unlock good quests
        prereqDepth = 3,          -- how many prerequisites deep to go
        prereqMode = "prefer",    -- "prefer": favour chains (prereqBoost); "worth": only when as fast as other quests
        prereqBoost = 1.5,          -- how strongly "prefer" favours a chain
        professionStops = true,
        holidayQuests = false,    -- opt-in: holiday event quests while the event is on, done first
        secondaryRankUps = false, -- opt-in: Expert books and Artisan quests for First Aid, Cooking and Fishing   -- train the next profession rank when close to the cap
        learnSecondaries = true,  -- add First Aid and Cooking when not learned
        restockStops = true,
        autoRestock = true,       -- buy food, water, ammo, pet food and reagents at merchants
        foodTarget = 20,
        waterTarget = 20,
        ammoTarget = 1000,
        petFoodTarget = 20,
        restockBudget = 25,       -- percent of your gold a restock may spend
        vendorUpgrades = true,
        upgradeBudget = 50,       -- only list vendor upgrades costing up to this percent of your gold
        sellJunk = true,
        autoRepair = true,
        pvpContent = false,       -- battleground quests, PvP Legacy challenges and perks stay out unless on
        legacyDetours = true,     -- with Legacy Forever, add nearby exploration objectives to the route
        legacyDetourSeconds = 90,
        stepsShown = 6,           -- upcoming steps listed under the current step (0-12)
        collapsed = false,
        uiShown = true,
    },
}

ns.char = nil      -- per-character saved state
ns.profile = nil   -- settings: this character's profile (WaystrideDB.profiles[name])
ns.profileName = nil
ns.harvest = nil   -- account-wide harvested corrections

-- Simple event bus over a hidden frame.
local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        if not event:find("^WS_") then
            frame:RegisterEvent(event)
        end
    end
    table.insert(handlers[event], fn)
end

function ns.Fire(event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then ns.ReportError(event, err) end
    end
end

frame:SetScript("OnEvent", function(_, event, ...) ns.Fire(event, ...) end)
ns.frame = frame
ns.loaded.Core = true

local function copyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            copyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function ns.Print(msg)
    print("|cff6fb7ff" .. addonName .. ":|r " .. tostring(msg))
end

-- Errors are shown once each, so a broken handler is visible without spamming chat.
-- Guidance pause: no arrow, waypoints, map pins or quest item button, no auto
-- accept, turn-in, flights or vendor actions, and no prompts. The route is still
-- kept up to date behind the scenes. It lasts until resumed or the next reload.
ns.paused = false
function ns.IsPaused() return ns.paused end
function ns.SetPaused(on)
    if on == nil then on = not ns.paused end
    ns.paused = on and true or false
    ns.Print(ns.paused and "Guidance paused. Click the play button or /ws resume to pick it back up."
        or "Guidance resumed.")
    ns.Fire("WS_PAUSE", ns.paused)
    if not ns.paused and ns.Planner then ns.Planner.Replan(false, true) end
end
_G.WaystridePauseToggle = function() ns.SetPaused() end

function ns.ReportError(where, err)
    local key = where .. tostring(err)
    if ns.errors[key] then return end
    ns.errors[key] = true
    ns.lastError = where .. ": " .. tostring(err)
    print("|cffff6060" .. addonName .. " error|r in " .. where .. ": " .. tostring(err))
    -- Kept in SavedVariables so a bug report can include it.
    if WaystrideDB then
        WaystrideDB.errors = WaystrideDB.errors or {}
        table.insert(WaystrideDB.errors, 1, { t = time and time() or 0, v = ns.version, where = where, err = tostring(err) })
        while #WaystrideDB.errors > 20 do table.remove(WaystrideDB.errors) end
    end
end

function ns.Debug(msg)
    if ns.profile and ns.profile.debug then ns.Print("|cff999999" .. tostring(msg) .. "|r") end
end

-- Profiles -------------------------------------------------------------------------
-- Settings live in named profiles. Each character starts with its own, named
-- "Name - Realm"; characters can switch to another one (and then share it) or copy
-- one into theirs. A character's first profile copies the settings that were shared
-- by every character before profiles existed (WaystrideDB.profile), so nothing resets.

local function deepCopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepCopy(v) end
    return out
end
ns.DeepCopy = deepCopy

local function charKey()
    local n = UnitName and UnitName("player")
    if not n or n == "" then return nil end
    local r = GetRealmName and GetRealmName()
    return n .. " - " .. ((r and r ~= "") and r or "?")
end
ns.CharKey = charKey

local function profiles()
    WaystrideDB.profiles = WaystrideDB.profiles or {}
    WaystrideDB.profileKeys = WaystrideDB.profileKeys or {}
    return WaystrideDB.profiles, WaystrideDB.profileKeys
end

local function activate(name)
    local all = profiles()
    copyDefaults(ns.defaults.profile, all[name])
    ns.profile, ns.profileName = all[name], name
end

-- Point this character at its profile, creating it the first time.
local function attach(key)
    local all, keys = profiles()
    local name = keys[key]
    if not name or not all[name] then
        name = key
        if not all[name] then all[name] = deepCopy(WaystrideDB.profile or {}) end
        keys[key] = name
    end
    activate(name)
end

function ns.ProfileNames()
    local list = {}
    for name in pairs(profiles()) do list[#list + 1] = name end
    table.sort(list)
    return list
end

-- Characters on a profile.
function ns.ProfileUsers(name)
    local _, keys = profiles()
    local list = {}
    for key, p in pairs(keys) do if p == name then list[#list + 1] = key end end
    table.sort(list)
    return list
end

function ns.FindProfile(text)
    text = (text or ""):lower()
    if text == "" then return nil end
    local exact, partial
    for _, name in ipairs(ns.ProfileNames()) do
        local l = name:lower()
        if l == text then exact = name elseif l:find(text, 1, true) and not partial then partial = name end
    end
    return exact or partial
end

local function changedProfile()
    ns.Fire("WS_PROFILE_CHANGED", ns.profileName)
    if ns.loaded and ns.Planner and ns.Planner.Replan and ns.State and ns.State.level then
        ns.Fire("WS_REPLAN", "profile")
    end
end

-- Switch this character to an existing profile (shared with whoever else uses it).
function ns.UseProfile(name)
    local all, keys = profiles()
    if not all[name] then return false end
    keys[charKey() or "Default"] = name
    activate(name)
    changedProfile()
    return true
end

-- A new profile for this character: a copy of the current settings, or defaults.
function ns.NewProfile(name, blank)
    local all = profiles()
    if not name or name == "" or all[name] then return false end
    all[name] = blank and {} or deepCopy(ns.profile)
    return ns.UseProfile(name)
end

-- Copy another profile's settings into this character's profile.
function ns.CopyProfile(from)
    local all = profiles()
    if not all[from] or from == ns.profileName then return false end
    local keepPos = ns.profile.framePos
    wipe(ns.profile)
    for k, v in pairs(deepCopy(all[from])) do ns.profile[k] = v end
    ns.profile.framePos = keepPos
    activate(ns.profileName)
    changedProfile()
    return true
end

function ns.ResetProfile()
    local keepPos = ns.profile.framePos
    wipe(ns.profile)
    ns.profile.framePos = keepPos
    activate(ns.profileName)
    changedProfile()
end

-- Delete a profile no character is on except, at most, this one (which then
-- gets its own fresh profile).
function ns.DeleteProfile(name)
    local all, keys = profiles()
    if not all[name] then return false, "no such profile" end
    for key, p in pairs(keys) do
        if p == name and key ~= charKey() then return false, "another character uses it (" .. key .. ")" end
    end
    all[name] = nil
    if name == ns.profileName then
        local key = charKey() or "Default"
        keys[key] = nil
        local fresh = key
        if all[fresh] then fresh = key .. " (new)" end
        all[fresh] = {}
        keys[key] = fresh
        activate(fresh)
        changedProfile()
    end
    return true
end

ns.On("ADDON_LOADED", function(name)
    if name ~= addonName then return end
    WaystrideDB = WaystrideDB or {}
    local key = charKey()
    attach(key or "Default")
    ns.pendingProfileKey = not key

    WaystrideCharDB = WaystrideCharDB or {}
    ns.char = WaystrideCharDB
    ns.char.skipped = ns.char.skipped or {}
    ns.char.mode = ns.char.mode or ns.profile.mode

    WaystrideHarvest = WaystrideHarvest or {}
    ns.harvest = WaystrideHarvest
    ns.Fire("WS_LOADED")
end)

ns.On("PLAYER_LOGIN", function()
    -- The character's name was not known yet when settings loaded.
    if ns.pendingProfileKey and charKey() then
        ns.pendingProfileKey = nil
        local _, keys = profiles()
        if keys.Default == ns.profileName then keys.Default = nil end
        attach(charKey())
    end
    ns.Print("loaded. Type /ws status if the step list does not appear.")
    ns.Fire("WS_INIT")
    ns.Fire("WS_READY")
end)

-- Mode is per character, so a hardcore character and a normal one can coexist.
function ns.GetMode()
    return (ns.char and ns.char.mode) or "normal"
end

function ns.SetMode(mode)
    if mode ~= "normal" and mode ~= "hardcore" then return false end
    ns.char.mode = mode
    ns.Fire("WS_REPLAN", "mode")
    return true
end

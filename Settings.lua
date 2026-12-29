-- Settings: a standalone settings window, opened from the gear on the step list,
-- the AddOns compartment menu on the minimap, /ws config, or the game's
-- Options > AddOns page.

local addonName, ns = ...
if ns.disabled then return end

local St = {}
ns.Settings = St

local WIDTH, HEIGHT = 440, 620
local controls = {}

local function changed(replan)
    if replan ~= false then ns.Fire("WS_REPLAN", "setting") end
    ns.UI.Refresh()
end

-- Window -------------------------------------------------------------------------

local w = CreateFrame("Frame", "WaystrideSettings", UIParent, "BackdropTemplate")
w:SetSize(WIDTH, HEIGHT)
w:SetPoint("CENTER")
w:SetFrameStrata("DIALOG")
w:SetMovable(true)
w:EnableMouse(true)
w:RegisterForDrag("LeftButton")
w:SetScript("OnDragStart", w.StartMoving)
w:SetScript("OnDragStop", w.StopMovingOrSizing)
w:SetClampedToScreen(true)
w:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
})
w:Hide()
tinsert(UISpecialFrames, "WaystrideSettings") -- Escape closes it

local header = w:CreateTexture(nil, "ARTWORK")
header:SetSize(260, 64)
header:SetPoint("TOP", 0, 12)
header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")

local heading = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
heading:SetPoint("TOP", header, "TOP", 0, -14)
heading:SetText("Waystride Settings")

local close = CreateFrame("Button", nil, w, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

-- Version in the header, under the title, where nothing covers it.
local version = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
version:SetPoint("TOPLEFT", 20, -16)
version:SetTextColor(0.75, 0.75, 0.75)
version:SetText("Version " .. (ns.version or "?"))

-- Scrolling area for the controls; buttons stay at the bottom.
local scroller = CreateFrame("ScrollFrame", nil, w, "UIPanelScrollFrameTemplate")
scroller:SetPoint("TOPLEFT", 8, -40)
scroller:SetPoint("BOTTOMRIGHT", -30, 76)
local panel = CreateFrame("Frame", nil, scroller)
panel:SetSize(WIDTH - 40, 10)
scroller:SetScrollChild(panel)

-- Layout helpers -------------------------------------------------------------------

local LEFT, RIGHT_COL = 14, 210
local y = -6
local INNER = WIDTH - 40

-- A checkbox in the left column leaves its row open for one on the right. Anything else
-- that follows starts a new row. `rows` notes what went where: { label, y, column }.
local halfRow = false
St.rows = {}
local function place(label, col)
    if halfRow and col ~= 2 then y = y - 26 end
    halfRow = col == 1
    St.rows[#St.rows + 1] = { label, y, col }
end

local function section(text)
    place(text)
    y = y - 10
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", LEFT, y)
    fs:SetText(text)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    line:SetSize(INNER - 2 * LEFT, 1)
    line:SetColorTexture(1, 0.82, 0, 0.35)
    y = y - 22
end

local function note(text)
    place(text)
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", LEFT + 4, y)
    fs:SetWidth(INNER - 2 * LEFT - 8)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    y = y - math.max(14, fs:GetStringHeight() + 4)
end

local function tooltip(frame, text)
    if not text then return end
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Checkbox bound to get/set functions. col 2 places it in the right column.
local function checkbox(label, get, set, tip, col)
    place(label, col)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", col == 2 and RIGHT_COL or LEFT, y + 4)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    tooltip(cb, tip)
    cb.Refresh = function() cb:SetChecked(get() and true or false) end
    controls[#controls + 1] = cb
    if col ~= 1 then y = y - 26 end
    return cb
end

-- Number with - and + buttons. Clicking holds no state beyond the profile value.
local function stepper(label, key, min, max, step, tip, suffix)
    place(label)
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", LEFT + 4, y)
    fs:SetText(label)

    local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    plus:SetSize(24, 20)
    plus:SetPoint("TOPRIGHT", panel, "TOPLEFT", INNER - LEFT, y + 3)
    plus:SetText("+")

    local value = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    value:SetPoint("RIGHT", plus, "LEFT", -6, 0)
    value:SetWidth(54)
    value:SetJustifyH("CENTER")

    local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    minus:SetSize(24, 20)
    minus:SetPoint("RIGHT", value, "LEFT", -6, 0)
    minus:SetText("-")

    local holder = { Refresh = function()
        local v = ns.profile[key] or min
        value:SetText(tostring(v) .. (suffix or ""))
        minus:SetEnabled(v > min)
        plus:SetEnabled(v < max)
    end }
    local function bump(delta)
        local v = math.max(min, math.min(max, (ns.profile[key] or min) + delta))
        if v ~= ns.profile[key] then
            ns.profile[key] = v
            holder.Refresh()
            changed(key ~= "stepsShown")
        end
    end
    minus:SetScript("OnClick", function() bump(IsShiftKeyDown() and -step * 5 or -step) end)
    plus:SetScript("OnClick", function() bump(IsShiftKeyDown() and step * 5 or step) end)
    local hit = CreateFrame("Frame", nil, panel)
    hit:SetPoint("TOPLEFT", fs, "TOPLEFT")
    hit:SetSize(200, 16)
    hit:EnableMouse(true)
    tooltip(hit, tip)
    controls[#controls + 1] = holder
    y = y - 26
end

-- Button that cycles through a list of values.
local function cycler(label, values, names, get, set, tip)
    place(label)
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", LEFT + 4, y)
    fs:SetText(label)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(140, 22)
    b:SetPoint("TOPRIGHT", panel, "TOPLEFT", INNER - LEFT, y + 4)
    local function indexOf(v) for i, x in ipairs(values) do if x == v then return i end end return 1 end
    b:SetScript("OnClick", function(self, button)
        local i = indexOf(get())
        i = (button == "RightButton") and (i - 2) % #values + 1 or i % #values + 1
        set(values[i])
        self:Refresh()
    end)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.Refresh = function(self) (self or b):SetText(names[indexOf(get())]) end
    tooltip(b, tip)
    controls[#controls + 1] = b
    y = y - 28
end

-- Controls ----------------------------------------------------------------------

local P = function() return ns.profile end

-- Profile: which settings this character uses.
section("Profile (settings are per character)")
do
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", LEFT + 4, y)
    fs:SetWidth(INNER - 2 * LEFT - 140)
    fs:SetJustifyH("LEFT")
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(120, 22)
    b:SetPoint("TOPRIGHT", panel, "TOPLEFT", INNER - LEFT, y + 4)
    b:SetText("Profiles...")
    b:SetScript("OnClick", function(self) St.ProfileMenu(self) end)
    tooltip(b, "Switch to another profile (characters on the same profile share settings), copy one into yours, start a new one, reset or delete.")
    local holder = { Refresh = function()
        local users = ns.ProfileUsers(ns.profileName or "")
        local others = #users - 1
        fs:SetText("Using |cffffd100" .. tostring(ns.profileName) .. "|r" ..
            (others > 0 and string.format("  |cffaaaaaa(shared with %d other character%s)|r", others, others == 1 and "" or "s") or ""))
    end }
    controls[#controls + 1] = holder
    y = y - 28
end

section("General")
cycler("Mode (this character)", { "normal", "hardcore" }, { "Normal", "|cffff5050Hardcore|r" },
    function() return ns.GetMode() end,
    function(v) ns.SetMode(v); changed(false) end,
    "Hardcore only routes quests well below your level and skips elites and dungeons. Set per character.")
cycler("Route mode (this character)", ns.Main.STYLES,
    { ns.Main.STYLE_NAMES.leveling, ns.Main.STYLE_NAMES.main, ns.Main.STYLE_NAMES.completionist },
    function() return ns.Main.Style() end,
    function(v) ns.Main.SetStyle(v); changed(false) end,
    "Leveling: the fastest XP. Main quests: quests that lead to a higher level zone, each zone's highest XP quests and what unlocks them come first, and side quests on the way fill the gaps. Completionist: finish every quest in a zone, grey ones too, then move to the next zone. A quest that is too dangerous waits, and the route comes back for it when it is safer. Slower than normal leveling.")
stepper("Main quests: side quest detour", "mainDetourMinutes", 0, 15, 1,
    "How much extra travel a side quest may cost in main quests mode. Higher takes more side quests along.", " min")
checkbox("Completionist: explore each zone", function() return P().completionistExplore end,
    function(v) P().completionistExplore = v; changed() end,
    "Also uncover every map area of a zone before moving on. A zone above your level is explored when you come back to it.")
cycler("Completionist: zone order", ns.Completionist.ORDERS,
    { ns.Completionist.ORDER_NAMES.history, ns.Completionist.ORDER_NAMES.level, ns.Completionist.ORDER_NAMES.near },
    function() return ns.Completionist.Order() end,
    function(v) ns.Completionist.SetOrder(v); changed(false) end,
    "My old zones first: the zones you have already quested in, lowest level first, then new ones. All, lowest level first: every zone under your level with quests for your race and class or map areas left. Best nearby: the zone you stand in, then the most to do for the trip.")
stepper("Completionist: come back at danger", "completionistDanger", 20, 100, 5,
    "Quests at or above this danger (0-100) wait until it drops as you level, or until you out-level them. 45 is where danger turns High.")
cycler("Navigation", { "auto", "spf", "tomtom", "blizzard", "own", "off" },
    { "Auto", "Shortest Path", "TomTom", "Blizzard waypoint", "Waystride arrow", "Off" },
    function() return P().arrow end,
    function(v)
        P().arrow = v
        ns.Nav.Clear()
        if ns.Planner.plan then ns.Fire("WS_PLAN_UPDATED", ns.Planner.plan) end
    end,
    "Auto uses Shortest Path Forever when it is installed (terrain-aware routes, boats, flights and your Hearthstone), then TomTom, then the game's own waypoint marker.")
checkbox("Show step list", function() return P().uiShown end, function(v) P().uiShown = v; changed(false) end, nil, 1)
checkbox("Collapse upcoming steps", function() return P().collapsed end, function(v) P().collapsed = v; changed(false) end, nil, 2)
stepper("Upcoming steps shown", "stepsShown", 0, 12, 1, "How many steps to list under the current step. 0 shows only the current step.")
stepper("Steps sent to Shortest Path", "spfStops", 1, 8, 1, "With Shortest Path Forever, how many upcoming steps it draws the route through.")
stepper("Plan ahead", "horizonMinutes", 10, 180, 5, "How many minutes of questing each route covers. Longer routes take a little more time to build.", " min")
checkbox("Auto-select flight paths", function() return P().autoFlight end,
    function(v) P().autoFlight = v end,
    "When you open a flight map, take the flight that gets you to the next step fastest. Hold Shift while talking to the flight master to choose yourself.")
stepper("Learn flight paths within", "flightPathMinutes", 0, 10, 1,
    "Stop at a flight master you do not know yet when it adds at most this much time to the route. 0 turns it off. Right-click the card to leave one out.", " min")
stepper("Suggest an inn when it saves", "hearthMinutes", 0, 20, 1,
    "Add a stop to set your Hearthstone at an inn on the way when using it from there saves at least this much time later. 0 turns it off. Right-click the card to leave that inn out.", " min")
checkbox("Suggest an inn where you quest", function() return P().hearthHub end,
    function(v) P().hearthHub = v; ns.Fire("WS_REPLAN", "setting") end,
    "Add a stop to set your Hearthstone at an inn on the way when you will be questing around it for a while and your Hearthstone is set far away. Right-click the card to leave that inn out.")
cycler("When a spot goes nowhere", { "ask", "auto", "off" }, { "Offer to leave", "Leave by itself", "Off" },
    function() return P().stallHelp or "ask" end, function(v) P().stallHelp = v; changed(false) end,
    "An objective can go far slower than it should: others farm it, the mobs are gone, or the drops do not come. Offer to leave puts a \"Come back later\" button on the card. The quest then waits 20 minutes while you do the next thing.")
checkbox("Warn when a recommended addon is missing", function() return P().addonWarnings end,
    function(v) P().addonWarnings = v end,
    "At login, say when Shortest Path Forever or Legacy Forever is not installed or turned off. /ws addons ignore <name> leaves out one.")
checkbox("Cleanup, completionist: elite quests", function() return ns.Cleanup.Flags().elite end,
    function(v) ns.Cleanup.SetFlag("elite", v) end, "Zone cleanup and completionist mode also route elite quests. Bring a group.")
checkbox("Cleanup, completionist: dungeon and raid quests", function() return ns.Cleanup.Flags().dungeon end,
    function(v) ns.Cleanup.SetFlag("dungeon", v) end, "Zone cleanup and completionist mode also pick up the quests for dungeons and raids.")
stepper("On the way pickups within", "onTheWayYards", 0, 200, 20,
    "Under the step's objectives, list things to pick up off the ground for other quests in your log that lie this close to your way there. 0 turns it off.", " yd")
checkbox("Holiday event quests", function() return P().holidayQuests end,
    function(v) P().holidayQuests = v; ns.Fire("WS_REPLAN", "setting") end,
    "Off by default. While Winter Veil, Hallow's End, the Darkmoon Faire or another event is on, put its quests in the route and do them first.")
checkbox("Secondary profession rank-ups", function() return P().secondaryRankUps end,
    function(v) P().secondaryRankUps = v; ns.Fire("WS_REPLAN", "setting") end,
    "Off by default. At First Aid, Cooking or Fishing 125 (level 20), send you to buy the Expert book from its vendor, "
    .. "and at 225 (level 35), put the Artisan quest in the route. Waystride does not level the skills for you.")
checkbox("Kills to level panel", function() return P().killsPanel end, function(v) ns.Kills.Toggle(v) end,
    "A small panel with your time to level, XP per hour, and how many kills like your last one it takes you, and your hunter pet, to level. Drag it anywhere.")
checkbox("Lock the kills panel", function() return P().killsLocked end, function(v) P().killsLocked = v end,
    "Stop the kills panel from moving when dragged.")
cycler("Hunter pet catch-up", { "first", "info", "off" }, { "Grind first", "Just tell me", "Off" },
    function() return P().petCatchUp or "first" end, function(v) P().petCatchUp = v; changed() end,
    "When your pet falls behind, put a grind spot first in the route where mobs are green to yellow for the pet, "
    .. "until it is close to your level. Just tell me only shows a note on the step card.")
stepper("Pet catch-up starts at", "petGapStart", 2, 10, 1, "How many levels behind the pet must be before catching up.", " levels")
stepper("Pet catch-up ends within", "petGapStop", 0, 3, 1, "Stop once the pet is this close to your level.", " levels")
stepper("Pet grind quest mobs within", "petQuestLevels", -1, 5, 1,
    "Quest mobs in your route within this many levels of the pet's range are used for the pet grind before any other spot, "
    .. "as long as they still give you XP. -1 turns this off.", " levels")
cycler("Grey prerequisites", { "prefer", "worth", "off" }, { "Prefer chains", "Only when faster", "Off" },
    function() return P().prereqChains == false and "off" or (P().prereqMode or "prefer") end,
    function(v) P().prereqChains = v ~= "off"; if v ~= "off" then P().prereqMode = v end; changed() end,
    "When a good quest needs earlier quests you have out-levelled, add them to the route in order to unlock it. "
    .. "Prefer chains takes a nearby chain even when it is a bit slower than other quests. Only when faster takes it only when it levels you as fast.")
stepper("Prerequisites deep", "prereqDepth", 1, 6, 1, "How long a chain of out-levelled prerequisites may be.")
checkbox("Focus class quest chains", function() return P().classChainFocus end, function(v) P().classChainFocus = v; changed() end,
    "Put class quest chains (Shaman totems, Druid forms, Warlock pets and the like) at the front of the route as soon as they open.")
cycler("Ask about dangerous quests", { "class", "all", "off" }, { "Class quests", "All quests", "Never" },
    function() return P().askDangerous or "class" end, function(v) P().askDangerous = v end,
    "When a quest coming up looks dangerous at your level (High or Deadly), ask whether to do it now or wait until a safer level.")
checkbox("Prefer class quests", function() return P().classQuestBonus > 1 end,
    function(v) P().classQuestBonus = v and 2.0 or 1.0; changed() end,
    "Rank class quests (pet taming, druid forms, totems) higher than their XP alone would.")

section("Target button")
checkbox("Show the target button", function() return P().targetButton end,
    function(v) P().targetButton = v; ns.TargetButton.Update() end,
    "A button beside the step list that targets the current step's mob or quest giver when one is near. Bind a key to it under Key Bindings > AddOns > Waystride. During a fight it keeps the names from before the fight.")
checkbox("Mark the mob with a skull", function() return P().targetMark end,
    function(v) P().targetMark = v; ns.TargetButton.Update() end,
    "The target button also puts a skull on the mob. Others in your group see it.", 1)

section("Sounds")
checkbox("Step done", function() return P().soundStep end,
    function(v) P().soundStep = v; if v then ns.Sounds.Play("step", true) end end,
    "When an objective, a grind or an area to explore is finished. Turning it on plays the sound.", 1)
checkbox("Dangerous quest", function() return P().soundDanger end,
    function(v) P().soundDanger = v; if v then ns.Sounds.Play("danger", true) end end,
    "When a quest with High or Deadly danger becomes the current step.", 2)
checkbox("Bags full", function() return P().soundBags end,
    function(v) P().soundBags = v; if v then ns.Sounds.Play("bags", true) end end,
    "When the sell card comes up because your last bag slot filled.")

section("Normal mode")
stepper("Quests up to levels above you", "maxAboveLevel", 0, 5, 1, "How far above your level a quest may be.")
checkbox("Include elite quests", function() return P().includeEliteQuests end, function(v) P().includeEliteQuests = v; changed() end, nil, 1)
checkbox("Include dungeon quests", function() return P().includeDungeonQuests end, function(v) P().includeDungeonQuests = v; changed() end, nil, 2)

section("Hardcore mode")
stepper("Quest levels below you", "safetyLead", 0, 10, 1, "Quests must be at least this many levels below you. Objective mobs must be within one level less than that.")
stepper("Hardcore: farthest quest, in zones", "hardcoreMaxZones", 0, 10, 1, "Quests more zones away than this give way to grinding near you; a long trip at low level is the riskier choice. Flights count only where they land. 0 turns it off.")
stepper("No level lead through level", "hardcoreFreeLevel", 0, 20, 1, "Starting zones have nothing below you to do, so the lead is skipped up to this level. 0 turns it off.")
checkbox("Allow elite quests", function() return P().hardcoreAllowElite end, function(v) P().hardcoreAllowElite = v; changed() end, nil, 1)
checkbox("Allow dungeon quests", function() return P().hardcoreAllowDungeon end, function(v) P().hardcoreAllowDungeon = v; changed() end, nil, 2)

section("Pace")
stepper("Seconds per kill (starting guess)", "secondsPerKill", 5, 90, 1, "Used until the harvester has measured your real pace.", "s")
stepper("Mount at level", "mountLevel", 1, 60, 1, "From this level, travel time assumes you are mounted.")
checkbox("Plan with my measured speed", function() return P().learnSpeed end, function(v) P().learnSpeed = v; ns.Graph.Invalidate(); changed() end,
    "Waystride times how this character travels, kills, collects and picks things up, and plans with that after a few steps of each. /ws speed shows it, /ws speed reset starts over.")
note("Your measured pace and harvested quest data are used automatically once you have played a little.")

section("Safety")
stepper("Danger cost, normal mode", "riskNormal", 0, 100, 10, "How much a quest's danger lowers its rank in normal mode. 0 ignores danger.", "%")
stepper("Danger cost, hardcore", "riskHardcore", 0, 100, 10, "How much a quest's danger lowers its rank in hardcore. Higher is safer and slower.", "%")
stepper("Hardcore danger ceiling", "hardcoreMaxDanger", 20, 100, 5, "Hardcore never routes a quest whose danger is at or above this (0-100).")
stepper("Dungeon lockout hours", "lockoutHours", 0, 72, 1, "Hours a dungeon stays locked after you enter it. Classic Hardcore uses 24. 0 stops tracking.")
cycler("Avoid danger on the way", { "hardcore", "always", "off" }, { "Hardcore", "Always", "Off" },
    function() return P().saferWalks or "hardcore" end, function(v) P().saferWalks = v; ns.Threat.Invalidate(); changed() end,
    "Plan walks away from mobs well above your level, elites, the other side's guards and places where you died or nearly did. Only where they spawn is known, not patrols or walls, so keep looking.")
checkbox("Rest warnings", function() return P().restWarning end, function(v) P().restWarning = v; changed(false) end,
    "Say \"Rest first\" on the current step when health or mana is low.")

section("Extra stops")
checkbox("Class training", function() return P().trainStops end, function(v) P().trainStops = v; changed() end,
    "At even levels, add a visit to your class trainer.", 1)
checkbox("Class training first", function() return P().trainFirst end, function(v) P().trainFirst = v; changed() end,
    "When class training is due, go to your trainer before anything else, however far it is on this continent, and plan the rest of the route from there. Only a running quest timer comes first. Needs Class training on.", 2)
checkbox("Vendor and repair", function() return P().vendorStops end, function(v) P().vendorStops = v; changed() end,
    "Add a vendor when bags are nearly full, or a repair when gear is nearly broken.")
checkbox("Sell card when bags are full", function() return P().sellWhenFull end,
    function(v) P().sellWhenFull = v; ns.Services.CheckBags(); changed() end,
    "When your last bag slot fills, the closest merchant becomes the next step, at any distance. Right-click the card to skip it until a slot has been free again. Needs Vendor and repair.", 1)
stepper("Vendor when free slots drop to", "minFreeSlots", 0, 16, 1, nil)
stepper("Session length (0 = off)", "sessionMinutes", 0, 240, 15, "How long you usually play. The route only holds what still fits, and ends at an inn with quests nearby for next time, so you log out rested. Right-click that step to play on. /ws logout 30 does it once.", " min")
checkbox("Items for later quests", function() return P().keepItems end, function(v) P().keepItems = v; changed(false) end,
    "Item tooltips and chat tell you to keep what a quest up to five levels ahead needs, grey ones are not sold, and the card and the merchant list say what to buy in town for one.")
checkbox("Advice after a death", function() return P().deathHelp end, function(v) P().deathHelp = v; changed(false) end,
    "Normal mode: after you release, the card says whether running back to your body or the spirit healer gets you further, with sickness and repairs counted. While you are sick, steps without fighting come first.")
checkbox("Time level-ups", function() return P().levelTiming end, function(v) P().levelTiming = v; changed() end,
    "Work out where the route levels you up, plan the visit to your class trainer for right after it, and hand a quest in a little earlier when that gets you the level before a town with new quests.")
checkbox("Elite quests in groups", function() return P().groupElites end, function(v) P().groupElites = v; changed() end,
    "Normal mode: add elite quests to the route while you are in a group of 3 or more.")
checkbox("Share with your party", function() return P().partySync end, function(v) ns.Party.SetOn(v) end,
    "Party members who also have Waystride see your quest progress and level, and you see theirs. Needed to lead or follow a shared route. Nothing is sent outside your party.")

section("Auto questing")
checkbox("Accept quests", function() return P().autoAccept end, function(v) P().autoAccept = v end,
    "Accept quests when you talk to the quest giver. Hold Shift to do it yourself.", 1)
checkbox("Turn in quests", function() return P().autoTurnIn end, function(v) P().autoTurnIn = v end,
    "Hand in completed quests. Never when handing in costs gold.", 2)
checkbox("Only quests Waystride would do", function() return P().autoAcceptOnlyRoute end, function(v) P().autoAcceptOnlyRoute = v end,
    "Skip quests that are grey, too high, PvP, unsafe in hardcore, or otherwise not for this character.")
cycler("Quest reward", { "upgrade", "value", "ask" }, { "Best for my spec", "Most gold", "Let me choose" },
    function() return P().rewardChoice end, function(v) P().rewardChoice = v end,
    "With several rewards: take the best gear upgrade for your class and spec, else the one that sells for most among those you can wear. Most gold always takes the most valuable. Let me choose leaves it to you and says in chat which one rates best.")
checkbox("Say what was done in chat", function() return P().autoQuestChat end, function(v) P().autoQuestChat = v end)

section("Gear")
do
    local values, names = ns.Gear.SpecChoices()
    cycler("Rate gear for (this character)", values, names,
        function() return ns.char and ns.char.gearSpec or "auto" end,
        function(v) ns.Gear.SetSpec(v); changed(false) end,
        "The spec whose stats count. From talents uses the tree with the most points, or your class's usual leveling spec before you have any.")
end
cycler("Auto-equip", ns.Gear.EQUIP, { ns.Gear.EQUIP_NAMES.off, ns.Gear.EQUIP_NAMES.quest, ns.Gear.EQUIP_NAMES.all },
    function() return P().autoEquip end, function(v) ns.Gear.SetEquip(v) end,
    "Put on better gear when you are out of combat. Quest rewards: only what quests gave you. Best in my bags: any soulbound upgrade you carry. "
    .. "It never binds an item to you, leaves trinkets alone unless the slot is empty, and leaves off what you take off for something weaker.")
do
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(140, 22)
    b:SetPoint("TOPRIGHT", panel, "TOPLEFT", INNER - LEFT, y + 4)
    b:SetText("Open gear window")
    b:SetScript("OnClick", function() ns.GearPanel.Show() end)
    tooltip(b, "What you wear, how it rates, and the upgrades in your bags with Equip buttons.")
end
checkbox("Find gear upgrades", function() return P().gearFinder end, function(v) P().gearFinder = v; ns.GearFinder.Soon(1); changed() end,
    "Look for upgrades you could get now, in the background, and favor quests that reward one. Off: the gear finder only looks while its window is open.")
checkbox("Gear rating on item tooltips", function() return P().gearTooltip end, function(v) P().gearTooltip = v end,
    "Show what an item is worth to your spec, and how it compares with what you wear.")

section("Professions and shopping")
checkbox("Profession training stops", function() return P().professionStops end, function(v) P().professionStops = v; changed() end,
    "When a profession is near its rank cap and you are high enough, add a stop at a trainer who teaches the next rank.", 1)
checkbox("Learn First Aid and Cooking", function() return P().learnSecondaries end, function(v) P().learnSecondaries = v; changed() end,
    "Add a stop to learn them from level 5 if you have not.", 2)
checkbox("Restock stops", function() return P().restockStops end, function(v) P().restockStops = v; changed() end,
    "When food, water, ammo, pet food or reagents run low, add a stop at the right kind of vendor.", 1)
checkbox("Buy restocks at merchants", function() return P().autoRestock end, function(v) P().autoRestock = v end,
    "At any merchant, buy back up to your targets, the best version for your level. Set per character (profile). Other addons, such as Good-to-Go, may buy from a list of their own.", 2)
stepper("Longest detour for extra stops", "serviceDetourSeconds", 60, 1800, 60,
    "Training, learning and restock stops only join the route when they add this much time or less. Class training and running out entirely get twice as long; Class training first has no limit.", "s")
stepper("Food to carry", "foodTarget", 0, 60, 5, nil)
stepper("Water to carry (mana users)", "waterTarget", 0, 60, 5, nil)
stepper("Ammunition to carry (hunters)", "ammoTarget", 0, 3000, 200, nil)
stepper("Pet food to carry (hunters)", "petFoodTarget", 0, 60, 5, nil)
stepper("Restock budget", "restockBudget", 5, 100, 5, "A restock never spends more than this share of the gold you carry.", "%")
checkbox("List vendor upgrades", function() return P().vendorUpgrades end, function(v) P().vendorUpgrades = v end,
    "Beside the merchant window, list gear upgrades your class should wear, with Buy buttons. Nothing is bought for you.", 1)
checkbox("Sell junk", function() return P().sellJunk end, function(v) P().sellJunk = v end, "Sell grey items at merchants.", 2)
checkbox("Repair at merchants", function() return P().autoRepair end, function(v) P().autoRepair = v end,
    "Repair everything when the merchant can and you have the gold.")

section("Legacy and PvP")
checkbox("Include PvP", function() return P().pvpContent end, function(v) P().pvpContent = v; changed() end,
    "Battleground quests, PvP Legacy challenges and PvP perks. Off keeps Waystride away from PvP.")
checkbox("Legacy exploration detours", function() return P().legacyDetours end, function(v) P().legacyDetours = v; changed() end,
    "With Legacy Forever installed, add nearby undiscovered areas that count toward Explore Azeroth when they cost little time.")
stepper("Longest Legacy detour", "legacyDetourSeconds", 0, 300, 15, "Extra seconds a detour may add to the route.", "s")

section("Display")
checkbox("World map pins", function() return P().mapPins end, function(v) P().mapPins = v; if ns.MapPins then ns.MapPins.Refresh() end end,
    "Numbered pins for the next steps on the world map. While Shortest Path draws the way to the first stops, the pins start after those.", 1)
checkbox("Route line", function() return P().mapRoute end, function(v) P().mapRoute = v; if ns.MapPins then ns.MapPins.Refresh() end end,
    "A line on the world map that joins the pins in route order. Needs World map pins.", 2)
checkbox("Gathering hints", function() return P().gatherHints end, function(v) P().gatherHints = v; changed(false) end,
    "With Herbalism or Mining, list nodes near the next steps.")
checkbox("Let Waypoint UI show the way", function() return P().spfHideArrow end,
    function(v) P().spfHideArrow = v; if ns.SPF then ns.SPF.ApplyArrowPreference() end end,
    "With Shortest Path Forever and Waypoint UI both installed, hide Shortest Path's arrow and let Waypoint UI's marker follow its route.")
panel:SetHeight(-y + 10)

-- Buttons
local function button(text, x, fn, tip, row)
    local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    b:SetSize(126, 24)
    b:SetPoint("BOTTOMLEFT", x, row == 2 and 18 or 46)
    b:SetText(text)
    b:SetScript("OnClick", fn)
    tooltip(b, tip)
    return b
end
button("Replan now", 18, function()
    ns.State.RefreshAll()
    ns.Planner.Replan(false, false)
end, "Build a fresh route. Normally the route keeps its order and only adds or drops quests as you play.")
button("Unskip all", 156, function()
    wipe(ns.char.skipped)
    ns.Completionist.UnskipAreas()
    ns.Services.UnskipFlights()
    ns.Print("Skipped quests restored.")
    changed()
end, "Bring back every quest you skipped with right-click.")
button("Reset settings", 294, function()
    ns.ResetProfile()
    ns.Print("Settings reset to defaults for profile " .. ns.profileName .. ".")
end, "Resets this character's profile. Mode stays as it is; it is set per character.")
button("Export data", 18, function() ns.Share.ShowExport() end, "Copy your harvested quest and danger data to share.", 2)
button("Import data", 156, function() ns.Share.ShowImport() end, "Paste data someone shared with you.", 2)
button("Info window", 294, function() ns.Panels.Toggle() end, "Why this step, dungeons, forecast, group and log.", 2)

-- Public --------------------------------------------------------------------------

function St.Refresh()
    for _, c in ipairs(controls) do c:Refresh() end
end

-- Menu of profile actions, from the Profiles... button.
function St.ProfileMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Print("Profiles: /ws profile list, use <name>, copy <name>, new <name>, reset, delete <name>.")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Profile: " .. tostring(ns.profileName))
        local names = ns.ProfileNames()
        local use = root:CreateButton("Use profile")
        local copy = root:CreateButton("Copy settings from")
        local del = root:CreateButton("Delete profile")
        for _, name in ipairs(names) do
            local n = #ns.ProfileUsers(name)
            local label = name .. (n > 0 and string.format("  (%d)", n) or "")
            if name ~= ns.profileName then
                use:CreateButton(label, function() ns.UseProfile(name); ns.Print("Now using profile " .. name .. ".") end)
                copy:CreateButton(label, function() ns.CopyProfile(name); ns.Print("Copied settings from " .. name .. ".") end)
            end
            del:CreateButton(label, function()
                local ok, why = ns.DeleteProfile(name)
                ns.Print(ok and ("Deleted profile " .. name .. ".") or ("Can't delete " .. name .. ": " .. tostring(why) .. "."))
            end)
        end
        root:CreateButton("New profile from these settings", function()
            local key = ns.CharKey() or "Profile"
            local name, i = key .. " 2", 2
            while ns.FindProfile(name) == name do i = i + 1; name = key .. " " .. i end
            ns.NewProfile(name)
            ns.Print("Now using new profile " .. name .. ". Rename isn't supported; /ws profile new <name> picks the name.")
        end)
        root:CreateButton("Reset this profile", function()
            ns.ResetProfile()
            ns.Print("Profile " .. ns.profileName .. " reset to defaults.")
        end)
    end)
end

ns.On("WS_PROFILE_CHANGED", function()
    St.Refresh()
    if ns.Kills and ns.Kills.frame then ns.Kills.frame.positioned = nil; ns.Kills.Refresh() end
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end)

function St.Toggle()
    if w:IsShown() then w:Hide() else St.Refresh(); w:Show() end
end

function St.Open()
    St.Refresh()
    w:Show()
end

w:SetScript("OnShow", St.Refresh)

-- Options > AddOns entry that opens the window.
ns.On("WS_READY", function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local canvas = CreateFrame("Frame")
    canvas.name = addonName
    local t = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("Waystride")
    local d = canvas:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
    d:SetText("Settings open in their own window.")
    local b = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
    b:SetSize(180, 24)
    b:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -12)
    b:SetText("Open Waystride settings")
    b:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        St.Open()
    end)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, canvas, addonName)
    if ok and category then pcall(Settings.RegisterAddOnCategory, category) end
end)

-- Minimap AddOns compartment menu (declared in the TOC).
function Waystride_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then
        ns.UI.Toggle()
    else
        St.Toggle()
    end
end

function Waystride_OnAddonCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
    GameTooltip:AddLine("Waystride")
    GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
    GameTooltip:AddLine("Right-click: show or hide the step list", 1, 1, 1)
    GameTooltip:Show()
end

function Waystride_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

ns.loaded.Settings = true

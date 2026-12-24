-- Holiday events (opt-in): while Winter Veil, Hallow's End, the Darkmoon Faire or
-- another event is on, its quests can join the route and go to the front.
--
-- Which quests belong to which event comes from Questie's holiday lists
-- (Data/Holidays.lua). Whether an event is on comes from the game calendar; when
-- the calendar cannot be read, from the usual dates. The Darkmoon Faire moves every
-- month, so it needs the calendar.
local _, ns = ...
if ns.disabled then return end

local H = {}
ns.Holiday = H

-- Calendar titles to event names.
local MATCH = {
    { "Winter Veil", "Winter Veil" }, { "Hallow", "Hallow's End" }, { "Darkmoon", "Darkmoon Faire" },
    { "Lunar", "Lunar Festival" }, { "Midsummer", "Midsummer" }, { "Brewfest", "Brewfest" },
    { "Love is in the Air", "Love is in the Air" }, { "Noblegarden", "Noblegarden" },
    { "Children", "Children's Week" }, { "Harvest Festival", "Harvest Festival" },
    { "Pilgrim", "Pilgrim's Bounty" }, { "Day of the Dead", "Day of the Dead" },
}
function H.EventForTitle(title)
    if type(title) ~= "string" then return nil end
    for _, m in ipairs(MATCH) do
        if title:find(m[1], 1, true) then return m[2] end
    end
    return nil
end

H.calendar = nil       -- set of event names from the calendar, or nil when unread

local function today()
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        if ok and type(t) == "table" and t.monthDay then return t.monthDay, t.month, t.year end
    end
    local t = date and date("*t") or os.date("*t")
    return t.day, t.month, t.year
end

local function dm(s)
    local d, m = s:match("(%d+)/(%d+)")
    return tonumber(d), tonumber(m)
end

-- Whether day/month falls inside start..finish (day/month), across new year too.
function H.InWindow(day, month, start, finish)
    local sd, sm = dm(start)
    local ed, em = dm(finish)
    local v, s, e = month * 100 + day, sm * 100 + sd, em * 100 + ed
    if s <= e then return v >= s and v <= e end
    return v >= s or v <= e
end

-- Event names on by the usual dates (no Darkmoon Faire).
function H.ByDate(day, month, year)
    if not day then day, month, year = today() end
    local data = ns.HolidayData or {}
    local on = {}
    for name, w in pairs(data.dates or {}) do
        if H.InWindow(day, month, w[1], w[2]) then on[name] = true end
    end
    local lunar = data.lunar and data.lunar[year]
    if lunar and H.InWindow(day, month, lunar[1], lunar[2]) then on["Lunar Festival"] = true end
    return on
end

-- Reading must not change the calendar's month: that fires the calendar's update
-- event again, which reads again, until the stack runs out (seen on 1.2.0).
local reading = false
function H.ReadCalendar()
    if not (C_Calendar and C_Calendar.GetNumDayEvents) or reading then return false end
    reading = true
    local ok, err = pcall(function()
        local day = today()
        local on = {}
        local n = C_Calendar.GetNumDayEvents(0, day) or 0
        for i = 1, n do
            local info = (C_Calendar.GetHolidayInfo and C_Calendar.GetHolidayInfo(0, day, i))
                or (C_Calendar.GetDayEvent and C_Calendar.GetDayEvent(0, day, i))
            local name = info and H.EventForTitle(info.name or info.title)
            if name then on[name] = true end
        end
        H.calendar = on
    end)
    reading = false
    return ok
end

-- Events on right now.
function H.Active()
    local on = {}
    if H.calendar then
        for k in pairs(H.calendar) do on[k] = true end
        -- The calendar may list only some days; fixed-date events still count.
        for k in pairs(H.ByDate()) do on[k] = true end
    else
        on = H.ByDate()
    end
    return on
end

function H.EventOf(id)
    local e = ns.HolidayData and ns.HolidayData.quests[id]
    return e and e[1] or nil
end

-- Whether a holiday quest can be done today: its event is on, and the quest's own
-- days (Winter Veil presents open on the 25th) have come.
function H.QuestActive(id)
    local e = ns.HolidayData and ns.HolidayData.quests[id]
    if not e then return false end
    if not H.Active()[e[1]] then return false end
    if e[2] and e[3] then
        local day, month = today()
        return H.InWindow(day, month, e[2], e[3])
    end
    return true
end

-- Holiday quests listed twice under one name for the same side: Questie carries
-- both the original Classic quest and a later re-issue (Season of Discovery IDs
-- in the 79000s, with lower level requirements). WoW Forever hands out the
-- original (Stolen Winter Veil Treats was 7042, not 79482), so the lowest ID of
-- such a pair is the one planned. A giver that does not offer it lets the other
-- one through (Offered learning).
local versions
function H.PreferredVersion(id)
    if not versions then
        versions = {}
        for qid in pairs(ns.HolidayData and ns.HolidayData.quests or {}) do
            local idx = ns.Data.index[qid]
            local rec = idx and ns.Data.Get(qid)
            if rec and rec.name then
                local key = rec.name .. "|" .. tostring(idx.races)
                versions[key] = versions[key] or {}
                table.insert(versions[key], qid)
            end
        end
        for _, list in pairs(versions) do table.sort(list) end
    end
    local idx = ns.Data.index[id]
    local rec = idx and ns.Data.Get(id)
    if not rec then return id end
    local list = versions[rec.name .. "|" .. tostring(idx.races)]
    if not list then return id end
    local gone = ns.char and ns.char.notOffered or {}
    for _, qid in ipairs(list) do
        if not gone[qid] then return qid end
    end
    return id
end

-- Planned and ranked first: opted in and on today.
function H.Wanted(id)
    return ns.profile.holidayQuests and H.QuestActive(id) or false
end

if C_Calendar and C_Calendar.OpenCalendar then
    ns.On("PLAYER_ENTERING_WORLD", function() pcall(C_Calendar.OpenCalendar) end)
    local lastRead = -math.huge
    ns.On("CALENDAR_UPDATE_EVENT_LIST", function()
        -- The event fires often (every calendar change); once a minute is plenty.
        if GetTime() - lastRead < 60 then return end
        lastRead = GetTime()
        local before = H.calendar and next(H.calendar) ~= nil
        if H.ReadCalendar() and ns.profile.holidayQuests then
            local now = H.calendar and next(H.calendar) ~= nil
            if now ~= before then ns.Fire("WS_REPLAN", "holiday") end
        end
    end)
end

ns.loaded.Holiday = true

-- Party: Waystrides in one party talk to each other over the party's addon channel.
--   Progress: everyone's quest progress, shown on the step card and in the Group tab.
--   Shared route: one player leads, others choose to follow. A follower's own planner
--   lays out the leader's quests in the leader's order (P.BuildShared), with the stops
--   the follower still needs, and only quests that pass the follower's own rules.
-- Only parties (up to five), never raids. Everything received is checked: numbers only,
-- from current party members only, and it never does more than change the route.
--
-- Messages: "1<kind><seq>.<part>.<parts>:<body>", kinds
--   H  level;mode;want reply;role;leader      Q  quest:c or quest:3/8.0/1, ...
--   R  the leader's steps, 123p,123o2,123t    C  quests a follower can't do, 12,34

local _, ns = ...
if ns.disabled then return end

local U = ns.Util
local Pt = { members = {} }
ns.Party = Pt

local PREFIX = "Waystride"
local PART = 220             -- a message holds 255 characters
local GAP = 1.1              -- seconds between messages, within the game's limit
local REPEAT = 5             -- seconds before the same kind is sent again
local MAX_STEPS, MAX_QUESTS, MAX_PARTS = 80, 40, 12
local GRACE = 15             -- seconds after login in which the party may not be known yet

-- Who ---------------------------------------------------------------------------------

local function plain(realm) return (realm or ""):gsub("[%s'%-]", "") end

local function key(name, realm)
    if not U.Usable(name) or type(name) ~= "string" or name == "" then return nil end
    if not realm then
        local n, r = name:match("^([^%-]+)%-(.+)$")
        name, realm = n or name, r
    end
    realm = plain(U.Usable(realm) and realm or "")
    local mine = plain(GetNormalizedRealmName and GetNormalizedRealmName() or (GetRealmName and GetRealmName()) or "")
    if realm == "" or realm == mine then return name end
    return name .. "-" .. realm
end

local function channel()
    if not ns.profile or not ns.profile.partySync or not IsInGroup or not IsInGroup() or (IsInRaid and IsInRaid()) then return nil end
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    return "PARTY"
end

local function roster()
    local out = {}
    for i = 1, 4 do
        local name = UnitName and key(UnitName("party" .. i))
        if name then out[name] = "party" .. i end
    end
    return out
end

function Pt.Short(name) return (tostring(name):gsub("%-.*$", ""):gsub("|", "")) end

local function state()
    ns.char.party = ns.char.party or {}
    return ns.char.party
end
function Pt.Leading() return ns.char ~= nil and ns.char.party ~= nil and ns.char.party.lead == true end
function Pt.Following() return ns.char and ns.char.party and ns.char.party.follow or nil end

-- Party members with Waystride, by name.
function Pt.List()
    local out = {}
    for name, m in pairs(Pt.members) do out[#out + 1] = m; m.name = name end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Sending -------------------------------------------------------------------------------

local queue, sent, seqs, lastBody = {}, {}, {}, {}
local pumping = false

local function pump()
    pumping = false
    local where = channel()
    if not where then queue = {} return end
    local now = GetTime()
    for i, e in ipairs(queue) do
        if e.at > 1 or now - (sent[e.kind] or -100) >= REPEAT then
            local send = C_ChatInfo and C_ChatInfo.SendAddonMessage
            local ok, code = pcall(send, PREFIX, e.parts[e.at], where)
            -- Refused (too fast, or not allowed right now): try again a few times.
            if ok and (code == nil or code == true or code == 0) or e.tries >= 4 then
                e.at, e.tries = e.at + 1, 0
                if e.at > #e.parts then table.remove(queue, i); sent[e.kind] = now end
            else
                e.tries = e.tries + 1
            end
            break
        end
    end
    if #queue > 0 then
        pumping = true
        C_Timer.After(GAP, pump)
    end
end

-- Queue one kind of message; a newer one replaces what has not gone out yet.
local function post(kind, body, always)
    if not channel() or (lastBody[kind] == body and not always) then return end
    lastBody[kind] = body
    local parts, seq = {}, ((seqs[kind] or 0) + 1) % 1000
    seqs[kind] = seq
    local total = math.max(1, math.ceil(#body / PART))
    for i = 1, total do
        parts[i] = string.format("1%s%d.%d.%d:%s", kind, seq, i, total, body:sub((i - 1) * PART + 1, i * PART))
    end
    for i = #queue, 1, -1 do if queue[i].kind == kind then table.remove(queue, i) end end
    queue[#queue + 1] = { kind = kind, parts = parts, at = 1, tries = 0 }
    if not pumping then
        pumping = true
        C_Timer.After(0.2, pump)
    end
end

local function hello(want)
    local role = Pt.Leading() and "L" or Pt.Following() and "F" or "N"
    post("H", string.format("%d;%s;%d;%s;%s", ns.State.level or 1, ns.GetMode() == "hardcore" and "h" or "n", want and 1 or 0, role, Pt.Following() or ""), true)
end

local function questBody()
    local ids = {}
    for id in pairs(ns.State.active) do ids[#ids + 1] = id end
    table.sort(ids)
    local out = {}
    for i = 1, math.min(#ids, MAX_QUESTS) do
        local a = ns.State.active[ids[i]]
        local st = "c"
        if not a.complete then
            local objs = {}
            for j, o in ipairs(a.objectives) do objs[j] = string.format("%d/%d", o.have or 0, o.need or 0) end
            st = table.concat(objs, ".")
        end
        out[i] = ids[i] .. ":" .. st
    end
    return table.concat(out, ",")
end

local CODE = { pickup = "p", objective = "o", turnin = "t" }
local KIND = { p = "pickup", o = "objective", t = "turnin" }

local function routeBody()
    local out = {}
    for _, st in ipairs(ns.Planner.plan and ns.Planner.plan.steps or {}) do
        if st.quest and st.quest > 0 and CODE[st.kind] then
            out[#out + 1] = st.quest .. CODE[st.kind] .. (st.kind == "objective" and st.index or "")
            if #out >= MAX_STEPS then break end
        end
    end
    return table.concat(out, ",")
end

local cantBody = ""
local function sendAll(always)
    post("Q", questBody(), always)
    if Pt.Leading() then post("R", routeBody(), always) end
    if Pt.Following() then post("C", cantBody, always) end
end

-- Leading and following ----------------------------------------------------------------

local function replan() ns.Planner.forget = true; ns.Fire("WS_REPLAN", "setting") end
local function changed()
    ns.Fire("WS_PARTY")
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

function Pt.Lead()
    if not channel() then
        ns.Print(ns.profile.partySync and "You are not in a party." or "Turn on \"Share with your party\" in settings first.")
        return false
    end
    local was = Pt.Following()
    ns.char.party = { lead = true }
    ns.Print("Your route now leads the party. Members with Waystride are asked whether they want to follow it.")
    hello(true); sendAll(true)
    if was then replan() end
    changed()
    return true
end

function Pt.Follow(name)
    local m = Pt.members[name]
    if not m or not m.leading then ns.Print("Nobody with that name is leading a route.") return false end
    ns.char.party = { follow = name }
    Pt.seen, cantBody = {}, ""
    ns.Print("Following " .. Pt.Short(name) .. "'s route. Quests you can't do are left out, and yours on the way stay in.")
    hello(false)
    replan(); changed()
    return true
end

function Pt.Stop(why)
    if not Pt.Leading() and not Pt.Following() then return false end
    local followed = Pt.Following()
    ns.char.party = nil
    Pt.seen = nil
    ns.Print(why or (followed and "No longer following. Back to your own route." or "You no longer lead the party's route."))
    hello(false)
    if followed then replan() end
    changed()
    return true
end

local function offer(name)
    if ns.IsPaused() or not StaticPopupDialogs or not StaticPopup_Show then
        ns.Print(Pt.Short(name) .. " is leading a route. /ws party follow joins it.")
        return
    end
    StaticPopupDialogs.WAYSTRIDE_PARTY = StaticPopupDialogs.WAYSTRIDE_PARTY or {
        text = "%s wants to lead the party's route with Waystride.\n\nFollow it? Your own mode and danger settings still apply, and you can stop at any time.",
        button1 = "Follow", button2 = "No thanks",
        OnAccept = function(_, data) Pt.Follow(data) end,
        timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("WAYSTRIDE_PARTY", Pt.Short(name), nil, name)
end

-- The leader's steps for the planner: { { quest, kind, index } }, or nil.
function Pt.Route()
    local m = Pt.Following() and Pt.members[Pt.Following()]
    return m and m.route and #m.route > 0 and m.route or nil
end

-- From the planner: quests of the leader's route this character can't do.
function Pt.ReportCant(cant)
    local ids = {}
    for id in pairs(cant) do ids[#ids + 1] = id end
    table.sort(ids)
    for i = #ids, MAX_QUESTS + 1, -1 do ids[i] = nil end
    cantBody = table.concat(ids, ",")
    post("C", cantBody)
end

-- How much the leader's planner favours a quest: less when followers can't do it, a
-- little more when they already have it.
function Pt.Factor(id)
    if not Pt.Leading() then return 1 end
    local f = 1
    for _, m in pairs(Pt.members) do
        if m.follows then
            if m.cant[id] then f = f * 0.6 elseif m.quests[id] then f = f * 1.15 end
        end
    end
    return f
end

-- Receiving -------------------------------------------------------------------------------

local function num(s, max)
    local n = s and #s <= 7 and s:match("^%d+$") and tonumber(s)
    return n and n <= (max or 9999999) and n or nil
end

local READ = {}

function READ.H(m, body, name)
    local level, mode, want, role, leader = body:match("^(%d+);([hn]);([01]);([LFN]);([^;|]*)$")
    level = num(level, 100)
    if not level then return end
    local led = m.leading
    m.level, m.hardcore, m.leading = level, mode == "h", role == "L"
    m.follows = role == "F" and Pt.Leading() and key(leader) == key(UnitName("player")) or false
    if want == "1" then hello(false); sendAll(true) end
    if m.leading and not led and Pt.Following() ~= name then offer(name) end
    if not m.leading and Pt.Following() == name then Pt.Stop(Pt.Short(name) .. " stopped leading. Back to your own route.") end
end

function READ.Q(m, body)
    local quests, n = {}, 0
    for id, st in body:gmatch("(%d+):([c%d/%.]*)") do
        id, n = num(id), n + 1
        if not id or n > MAX_QUESTS then break end
        local q = { done = st == "c" }
        if not q.done then
            for have, need in st:gmatch("(%d+)/(%d+)") do q[#q + 1] = { have = num(have) or 0, need = num(need) or 0 } end
        end
        quests[id] = q
    end
    m.quests = quests
end

function READ.R(m, body, name)
    if not m.leading then return end
    local route = {}
    for id, k, index in body:gmatch("(%d+)([pot])(%d*)") do
        id = num(id)
        if id and ns.Data.index[id] and #route < MAX_STEPS then
            route[#route + 1] = { quest = id, kind = KIND[k], index = num(index, 20) }
        end
    end
    if m.routeBody == body then return end
    m.route, m.routeBody = route, body
    if Pt.Following() == name then
        Pt.seen = Pt.seen or {}
        for _, st in ipairs(route) do Pt.seen[st.quest] = true end
        ns.Fire("WS_REPLAN", "party")
    end
end

function READ.C(m, body)
    m.cant = {}
    local mine = ns.Planner.plan and ns.Planner.plan.quests or {}
    local hit, n = false, 0
    for id in body:gmatch("%d+") do
        id, n = num(id), n + 1
        if id and n <= MAX_QUESTS then
            m.cant[id] = true
            if mine[id] then hit = true end
        end
    end
    -- Once per follower the route is planned again with them in mind; after that it
    -- only counts when the route changes anyway, so it does not keep reshuffling.
    if hit and m.follows and Pt.Leading() and not m.adapted then
        m.adapted = true
        replan()
    end
end

function Pt.OnMessage(prefix, text, where, sender)
    if prefix ~= PREFIX or not channel() then return end
    if not U.Usable(text) or type(text) ~= "string" or (where ~= "PARTY" and where ~= "INSTANCE_CHAT") then return end
    local name = key(sender)
    if not name or name == key(UnitName("player")) or not roster()[name] then return end
    local kind, seq, part, parts, body = text:match("^1([HQRC])(%d+)%.(%d+)%.(%d+):(.*)$")
    part, parts = num(part, MAX_PARTS), num(parts, MAX_PARTS)
    if not part or not parts or part < 1 or part > parts then return end
    local m = Pt.members[name]
    if not m then
        m = { quests = {}, cant = {}, buffer = {} }
        Pt.members[name] = m
    end
    local b = m.buffer[kind]
    if not b or b.seq ~= seq or b.parts ~= parts then
        b = { seq = seq, parts = parts, n = 0 }
        m.buffer[kind] = b
    end
    if not b[part] then b[part], b.n = body, b.n + 1 end
    if b.n < parts then return end
    m.buffer[kind] = nil
    READ[kind](m, table.concat(b, "", 1, parts), name)
    changed()
end

-- Showing it ---------------------------------------------------------------------------------

-- "Mira 3/8" for one member on one step, or nil.
local function on(m, step)
    local q = m.quests[step.quest]
    if not q then return nil end
    local name = Pt.Short(m.name)
    if q.done then return "|cff4dff66" .. name .. " done|r", true end
    local o = step.kind == "objective" and q[step.index]
    if o and o.need > 0 then
        if o.have >= o.need then return "|cff4dff66" .. name .. " done|r", true end
        return string.format("%s %d/%d", name, o.have, o.need), false
    end
    return name .. (step.kind == "pickup" and " has it" or " not done yet"), step.kind == "pickup"
end

function Pt.CardLine(step)
    if not channel() or not step.quest or step.quest <= 0 then return nil end
    local out, waiting = {}, false
    for _, m in ipairs(Pt.List()) do
        local text, ok = on(m, step)
        if text then
            out[#out + 1] = text
            if not ok then waiting = true end
        end
    end
    if #out == 0 then return nil end
    local line = "Party: " .. table.concat(out, ", ")
    return step.kind == "turnin" and waiting and ("|cffffb060" .. line .. "|r") or line
end

-- Lines and up to two buttons for the Group tab.
function Pt.Status()
    if not ns.profile.partySync then return { "Sharing with your party is off (\"Share with your party\" in settings)." } end
    if not channel() then return { "Sharing works in parties, not in raids." } end
    local lines, list, leader = {}, Pt.List(), nil
    if Pt.Leading() then lines[#lines + 1] = "|cff4dff66You lead the party's route.|r" end
    if Pt.Following() then lines[#lines + 1] = "|cff4dff66You follow " .. Pt.Short(Pt.Following()) .. "'s route.|r" end
    if #list == 0 then lines[#lines + 1] = "Nobody else in the party has shared anything with Waystride yet." end
    for _, m in ipairs(list) do
        local n = 0
        for _ in pairs(m.quests) do n = n + 1 end
        lines[#lines + 1] = string.format("|cffffd100%s|r%s: %d quest%s%s", Pt.Short(m.name),
            m.level and (" (level " .. m.level .. (m.hardcore and ", hardcore" or "") .. ")") or "", n, n == 1 and "" or "s",
            m.leading and ", leads a route" or m.follows and ", follows you" or "")
        if m.leading then leader = leader or m.name end
        if m.follows and Pt.Leading() and next(m.cant) then
            local names = {}
            for _, id in ipairs((function() local ids = {} for id in pairs(m.cant) do ids[#ids + 1] = id end table.sort(ids) return ids end)()) do
                local rec = ns.Data.index[id] and ns.Data.Get(id)
                if rec and #names < 5 and ns.Planner.plan and ns.Planner.plan.quests[id] then names[#names + 1] = rec.name end
            end
            if #names > 0 then lines[#lines + 1] = "   can't do: " .. table.concat(names, ", ") end
        end
    end
    local a, b
    if Pt.Leading() then a = { "Stop leading", function() Pt.Stop() end }
    elseif Pt.Following() then a = { "Stop following", function() Pt.Stop() end }
    else
        a = { "Lead the route", function() Pt.Lead() end }
        if leader then b = { "Follow " .. Pt.Short(leader), function() Pt.Follow(leader) end } end
    end
    return lines, a, b
end

-- Events --------------------------------------------------------------------------------------

local readyAt = 0
-- Forget who left, and end leading or following when the party it was for is gone.
function Pt.Prune()
    local here = channel() and roster() or {}
    for name in pairs(Pt.members) do if not here[name] then Pt.members[name] = nil end end
    if GetTime() - readyAt < GRACE then return end
    local follow = Pt.Following()
    if follow and not here[follow] then Pt.Stop(Pt.Short(follow) .. " is no longer in your party. Back to your own route.")
    elseif Pt.Leading() and not next(here) then Pt.Stop("The party is gone, so you no longer lead a route.") end
end

local greeting = false
local function greet()
    if greeting then return end
    greeting = true
    C_Timer.After(2, function()
        greeting = false
        Pt.Prune()
        if channel() then hello(true); sendAll(true) end
        changed()
    end)
end

function Pt.SetOn(on)
    ns.profile.partySync = on
    if on then greet() else
        -- Tell the others while the channel is still open to us.
        if Pt.Leading() or Pt.Following() then
            ns.profile.partySync = true
            Pt.Stop()
            C_Timer.After(1, function() ns.profile.partySync = false; Pt.members = {}; changed() end)
        else Pt.members = {}; changed() end
    end
end

ns.On("CHAT_MSG_ADDON", function(...) Pt.OnMessage(...) end)
local lastRoster = ""
ns.On("GROUP_ROSTER_UPDATE", function()
    local names = {}
    for name in pairs(channel() and roster() or {}) do names[#names + 1] = name end
    table.sort(names)
    local now = table.concat(names, ",")
    if now ~= lastRoster then lastRoster = now; greet() end
end)
ns.On("WS_READY", function()
    readyAt = GetTime()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    greet()
    C_Timer.After(GRACE + 1, function() Pt.Prune() end)
end)
ns.On("WS_PROGRESS", function() if channel() then post("Q", questBody()) end end)
ns.On("QUEST_ACCEPTED", function() if channel() then post("Q", questBody()) end end)
ns.On("QUEST_REMOVED", function() if channel() then post("Q", questBody()) end end)
ns.On("PLAYER_LEVEL_UP", function() if channel() then C_Timer.After(1, function() hello(false) end) end end)
ns.On("WS_PLAN_UPDATED", function(plan) if Pt.Leading() and channel() and not (plan and plan.failed) then post("R", routeBody()) end end)

ns.loaded.Party = true

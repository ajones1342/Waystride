-- Share: export harvested data as text and import someone else's.
-- Pooling data fills in Forever quests QuestieDB does not have yet, and spreads
-- danger reports (near-deaths, deaths) between hardcore friends.
-- Uses the client's own CBOR, compression and base64 (C_EncodingUtil).

local _, ns = ...
if ns.disabled then return end

local Sh = {}
ns.Share = Sh

local PREFIX = "WS1:"
local QUEST_FIELDS = { title = "string", level = "number", minLevel = "number", giver = "table", ender = "table",
                       xp = "table", obj = "table", objSecs = "table", secs = "table", factions = "table" }

local function encodingAvailable()
    local E = C_EncodingUtil
    return E and E.SerializeCBOR and E.DeserializeCBOR and E.CompressString and E.DecompressString
        and E.EncodeBase64 and E.DecodeBase64
end

function Sh.Export()
    if not encodingAvailable() then return nil, "This client cannot encode data for sharing." end
    local h = ns.harvest
    local payload = { v = 1, quests = {}, danger = h.danger, dangerSpots = h.dangerSpots }
    for id, q in pairs(h.quests or {}) do
        local out = {}
        for k in pairs(QUEST_FIELDS) do out[k] = q[k] end
        if out.obj then
            -- Keep exports small: ten points per objective.
            local trimmed = {}
            for i, pts in pairs(out.obj) do
                trimmed[i] = {}
                for j = math.max(1, #pts - 9), #pts do trimmed[i][#trimmed[i] + 1] = pts[j] end
            end
            out.obj = trimmed
        end
        payload.quests[id] = out
    end
    local E = C_EncodingUtil
    local method = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate or 0
    local ok, text = pcall(function()
        return PREFIX .. E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload), method))
    end)
    if not ok then return nil, "Export failed: " .. tostring(text) end
    return text
end

local function validSpot(s)
    return type(s) == "table" and type(s.map) == "number" and type(s.mx) == "number" and type(s.my) == "number"
end

-- Merge an import into this account's harvest. Your own observations win where
-- both have a value; imports fill gaps and add danger reports.
function Sh.Import(text)
    if not encodingAvailable() then return false, "This client cannot decode shared data." end
    if type(text) ~= "string" or text:sub(1, #PREFIX) ~= PREFIX then return false, "That is not a Waystride export." end
    local E = C_EncodingUtil
    local method = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate or 0
    local ok, payload = pcall(function()
        return E.DeserializeCBOR(E.DecompressString(E.DecodeBase64(text:sub(#PREFIX + 1)), method))
    end)
    if not ok or type(payload) ~= "table" or payload.v ~= 1 or type(payload.quests) ~= "table" then
        return false, "The text could not be read."
    end
    local h = ns.harvest
    h.quests = h.quests or {}
    local added, filled = 0, 0
    for id, q in pairs(payload.quests) do
        id = tonumber(id)
        if id and id > 0 and type(q) == "table" then
            local mine = h.quests[id]
            if not mine then mine = {}; h.quests[id] = mine; added = added + 1 end
            for k, kind in pairs(QUEST_FIELDS) do
                local v = q[k]
                if type(v) == kind and mine[k] == nil then
                    if (k ~= "giver" and k ~= "ender") or validSpot(v) then
                        mine[k] = v
                        filled = filled + 1
                    end
                end
            end
        end
    end
    if type(payload.danger) == "table" then
        h.danger = h.danger or {}
        for id, d in pairs(payload.danger) do
            id = tonumber(id)
            if id and type(d) == "table" then
                local mine = h.danger[id] or {}
                mine.near = math.max(mine.near or 0, tonumber(d.near) or 0)
                mine.deaths = math.max(mine.deaths or 0, tonumber(d.deaths) or 0)
                h.danger[id] = mine
            end
        end
    end
    if type(payload.dangerSpots) == "table" then
        h.dangerSpots = h.dangerSpots or {}
        for _, sp in ipairs(payload.dangerSpots) do
            if validSpot(sp) and #h.dangerSpots < 400 then h.dangerSpots[#h.dangerSpots + 1] = sp end
        end
    end
    ns.Data.AddHarvestOnlyToIndex()
    ns.Data.Invalidate()
    if ns.Danger then ns.Danger.Invalidate() end
    ns.Fire("WS_REPLAN", "setting")
    return true, string.format("Imported %d new quests and %d details.", added, filled)
end

-- A copy/paste window.
local box
local function window()
    if box then return box end
    local f = CreateFrame("Frame", "WaystrideShare", UIParent, "BackdropTemplate")
    f:SetSize(460, 260)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
                    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
                    insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "WaystrideShare")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", 0, -14)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -36)
    scroll:SetPoint("BOTTOMRIGHT", -34, 48)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(true)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(400)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(edit)
    f.edit = edit
    f.action = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.action:SetSize(120, 24)
    f.action:SetPoint("BOTTOM", 0, 16)
    box = f
    return f
end

-- Show text to copy: selected, so Ctrl+C copies it all. Typing does not change it.
function Sh.ShowText(title, text)
    local f = window()
    f:SetSize(620, 380)
    f.edit:SetWidth(560)
    text = (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    f.title:SetText(title)
    f.edit:SetText(text)
    f.edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(text) self:HighlightText() end
    end)
    f.edit:SetCursorPosition(0)
    f.edit:HighlightText()
    f.edit:SetFocus()
    f.action:SetText("Done")
    f.action:SetScript("OnClick", function() f:Hide() end)
    f:Show()
end

-- The import box must be editable again after ShowText.
local function editable(f)
    f.edit:SetScript("OnTextChanged", nil)
    f:SetSize(460, 260)
    f.edit:SetWidth(400)
end

function Sh.ShowExport()
    local text, err = Sh.Export()
    if not text then ns.Print(err) return end
    local f = window()
    editable(f)
    f.title:SetText("Waystride export: press Ctrl+C to copy")
    f.edit:SetText(text)
    f.edit:HighlightText()
    f.action:SetText("Done")
    f.action:SetScript("OnClick", function() f:Hide() end)
    f:Show()
end

function Sh.ShowImport()
    local f = window()
    editable(f)
    f.title:SetText("Waystride import: paste with Ctrl+V")
    f.edit:SetText("")
    f.action:SetText("Import")
    f.action:SetScript("OnClick", function()
        local ok, msg = Sh.Import(f.edit:GetText())
        ns.Print(msg)
        if ok then f:Hide() end
    end)
    f:Show()
end

ns.loaded.Share = true

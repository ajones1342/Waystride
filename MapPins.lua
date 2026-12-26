-- MapPins: numbered pins for the next steps on the world map, joined by a line in route
-- order. While Shortest Path Forever draws the way to the first few stops itself, the
-- pins and the line carry on from there.

local _, ns = ...
if ns.disabled then return end

local MP = { pins = {}, lines = {} }
ns.MapPins = MP

local MAX_PINS = 8
local ICON = {
    pickup = "Interface\\GossipFrame\\AvailableQuestIcon",
    turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
    objective = "Interface\\Minimap\\ObjectIconsAtlas",
}

local function pin(i, parent)
    local p = MP.pins[i]
    if p and p:GetParent() == parent then return p end
    p = CreateFrame("Frame", nil, parent)
    p:SetSize(18, 18)
    p:SetFrameStrata("HIGH")
    p:SetFrameLevel(20)
    p.dot = p:CreateTexture(nil, "ARTWORK")
    p.dot:SetAllPoints()
    p.num = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p:EnableMouse(true)
    p:SetScript("OnEnter", function(self)
        if not self.step then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Waystride step " .. self.index)
        GameTooltip:AddLine(ns.Planner.Describe(self.step), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    p:SetScript("OnLeave", function() GameTooltip:Hide() end)
    MP.pins[i] = p
    return p
end

-- What to draw on one map: pins { step, index } and legs { from, to, order }, points on
-- that map. skip: how many located steps someone else already draws. A leg is only
-- drawn when both ends are on this map and nothing in between is elsewhere.
function MP.Layout(steps, mapId, skip)
    local pins, legs, prev, seen = {}, {}, nil, 0
    for i, step in ipairs(steps or {}) do
        local pt = step.point
        if pt and not step.anywhere then
            seen = seen + 1
            if seen > skip then
                if pt.map == mapId then
                    if #pins >= MAX_PINS then break end
                    pins[#pins + 1] = { step = step, index = i }
                    if prev and prev.map == mapId and (prev.mx ~= pt.mx or prev.my ~= pt.my) then
                        legs[#legs + 1] = { from = prev, to = pt }
                    end
                end
            end
            prev = pt
        end
    end
    return pins, legs
end

-- Lines ---------------------------------------------------------------------------------

local holder
local function lineFrame(canvas)
    if holder and holder:GetParent() == canvas then return holder end
    holder = CreateFrame("Frame", nil, canvas)
    holder:SetAllPoints(canvas)
    holder:SetFrameStrata("HIGH")
    holder:SetFrameLevel(10) -- under the pins
    MP.lines = {}
    -- The first line starts at you, so it follows while the map is open.
    local since = 0
    holder:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 0.3 then return end
        since = 0
        MP.DrawFromPlayer()
    end)
    return holder
end

local function draw(i, x1, y1, x2, y2, alpha)
    local l = MP.lines[i]
    if not l then
        l = holder:CreateLine(nil, "ARTWORK")
        MP.lines[i] = l
    end
    l:SetColorTexture(0.35, 0.8, 1, alpha)
    l:SetThickness(3 * (MP.scale or 1))
    l:SetStartPoint("TOPLEFT", holder, MP.w * x1 / 100, -MP.h * y1 / 100)
    l:SetEndPoint("TOPLEFT", holder, MP.w * x2 / 100, -MP.h * y2 / 100)
    l:Show()
end

function MP.DrawFromPlayer()
    local to = MP.first
    if not to then return end
    local pos = C_Map.GetPlayerMapPosition(MP.mapId, "player")
    local x, y
    if pos then x, y = pos:GetXY() end
    if not x or not ns.Util.Usable(x) or (x == 0 and y == 0) then
        if MP.lines[1] then MP.lines[1]:Hide() end
        return
    end
    draw(1, x * 100, y * 100, to.mx, to.my, 0.9)
end

function MP.Refresh()
    for _, p in ipairs(MP.pins) do p:Hide() end
    for _, l in ipairs(MP.lines) do l:Hide() end
    MP.first = nil
    if not ns.profile.mapPins or ns.IsPaused() or not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    local canvas = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if not canvas then return end
    local mapId = WorldMapFrame:GetMapID()
    local plan = ns.Planner.plan
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    -- Keep pins and lines the same size whatever the zoom.
    local scale = math.max(0.4, math.min(2.5, 1 / (canvas:GetEffectiveScale() / UIParent:GetEffectiveScale())))
    local spf = ns.Nav.Provider() == "spf"
    local steps = plan and plan.steps or {}
    local pins, legs = MP.Layout(steps, mapId, spf and math.max(1, ns.profile.spfStops or 3) or 0)
    for i, e in ipairs(pins) do
        local step, pt = e.step, e.step.point
        local p = pin(i, canvas)
        p.step, p.index = step, e.index
        p:SetScale(scale)
        p:ClearAllPoints()
        -- Offsets count in the pin's own scale.
        p:SetPoint("CENTER", canvas, "TOPLEFT", w * pt.mx / 100 / scale, -h * pt.my / 100 / scale)
        p.num:ClearAllPoints()
        if step.kind == "objective" then
            p.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
            p.dot:SetVertexColor(0.3, 0.6, 1, 0.9)
            p.num:SetPoint("CENTER", 0, -1)
        else
            p.dot:SetTexture(ICON[step.kind] or ICON.pickup)
            p.dot:SetVertexColor(1, 1, 1, 1)
            p.num:SetPoint("LEFT", p, "RIGHT", -3, -3)
        end
        p.num:SetText(e.index)
        p:Show()
    end

    if not ns.profile.mapRoute or not canvas.CreateLine then return end
    lineFrame(canvas)
    MP.w, MP.h, MP.scale, MP.mapId = w, h, scale, mapId
    -- Line 1 is yours; the rest fade the later they come.
    for i, leg in ipairs(legs) do
        draw(i + 1, leg.from.mx, leg.from.my, leg.to.mx, leg.to.my, math.max(0.35, 0.85 - i * 0.08))
    end
    if not spf then
        local nextStep = ns.Planner.NextLocated(plan)
        if nextStep and nextStep.point.map == mapId then
            MP.first = nextStep.point
            MP.DrawFromPlayer()
        end
    end
end

ns.On("WS_READY", function()
    if not WorldMapFrame then return end
    WorldMapFrame:HookScript("OnShow", MP.Refresh)
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", MP.Refresh) end
end)
ns.On("WS_PLAN_UPDATED", function() MP.Refresh() end)
ns.On("WS_PAUSE", function() MP.Refresh() end)

ns.loaded.MapPins = true

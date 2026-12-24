-- MapPins: numbered pins for the next steps on the world map. Skipped while
-- Shortest Path Forever draws the route, since it pins the stops itself.

local _, ns = ...
if ns.disabled then return end

local MP = { pins = {} }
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
    p.dot = p:CreateTexture(nil, "ARTWORK")
    p.dot:SetAllPoints()
    p.num = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p.num:SetPoint("CENTER", 0, -1)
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

function MP.Refresh()
    for _, p in ipairs(MP.pins) do p:Hide() end
    if not ns.profile.mapPins or ns.IsPaused() or not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    if ns.Nav.Provider() == "spf" then return end
    local canvas = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
    if not canvas then return end
    local mapId = WorldMapFrame:GetMapID()
    local plan = ns.Planner.plan
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local shown = 0
    for i, step in ipairs(plan and plan.steps or {}) do
        if shown >= MAX_PINS then break end
        local pt = step.point
        if pt and not step.anywhere and pt.map == mapId then
            shown = shown + 1
            local p = pin(shown, canvas)
            p.step, p.index = step, i
            p:ClearAllPoints()
            p:SetPoint("CENTER", canvas, "TOPLEFT", w * pt.mx / 100, -h * pt.my / 100)
            if step.kind == "objective" then
                p.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
                p.dot:SetVertexColor(0.3, 0.6, 1, 0.9)
                p.num:SetText(i)
            else
                p.dot:SetTexture(ICON[step.kind] or ICON.pickup)
                p.dot:SetVertexColor(1, 1, 1, 1)
                p.num:SetText("")
            end
            -- Keep pins the same size whatever the zoom.
            local scale = 1 / (canvas:GetEffectiveScale() / UIParent:GetEffectiveScale())
            p:SetScale(math.max(0.4, math.min(2.5, scale)))
            p:Show()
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

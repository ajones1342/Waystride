-- Group: who in your party shares which quests, so group and elite quests can be
-- done together. In normal mode, elite quests join the route while you are in a
-- group of three or more (setting "Elite quests in groups").

local _, ns = ...
if ns.disabled then return end

local Gr = {}
ns.Group = Gr

function Gr.Size()
    if not IsInGroup or not IsInGroup() then return 1 end
    return GetNumGroupMembers and GetNumGroupMembers() or 1
end

local function units()
    local out = {}
    local raid = IsInRaid and IsInRaid()
    local n = Gr.Size()
    for i = 1, (raid and n or n - 1) do
        out[#out + 1] = raid and ("raid" .. i) or ("party" .. i)
    end
    return out
end

-- Quests in your log that party members also have: { {quest, name, members = {names}} }
function Gr.Shared()
    local out = {}
    if Gr.Size() <= 1 or not C_QuestLog.IsUnitOnQuest then return out end
    for questId, info in pairs(ns.State.active) do
        local members = {}
        for _, unit in ipairs(units()) do
            if not UnitIsUnit or not UnitIsUnit(unit, "player") then
                local ok, on = pcall(C_QuestLog.IsUnitOnQuest, unit, questId)
                if ok and on then members[#members + 1] = UnitName(unit) or unit end
            end
        end
        if #members > 0 then
            local rec = ns.Data.Get(questId)
            out[#out + 1] = { quest = questId, name = info.title or (rec and rec.name) or tostring(questId),
                              members = members, elite = rec and rec.elite }
        end
    end
    table.sort(out, function(a, b) return #a.members > #b.members end)
    return out
end

ns.On("GROUP_ROSTER_UPDATE", function()
    local size = Gr.Size()
    if (size >= 3) ~= ((Gr.lastSize or 1) >= 3) then ns.Fire("WS_REPLAN", "group") end
    Gr.lastSize = size
end)

ns.loaded.Group = true

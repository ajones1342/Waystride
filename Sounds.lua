-- Sounds: short cues so you can look away from the step list. A step is done, a
-- dangerous quest is up, the bags are full. Each has its own switch in settings.

local _, ns = ...
if ns.disabled then return end

local Snd = {}
ns.Sounds = Snd

local KIT = SOUNDKIT or {}
local CUES = {
    step = { setting = "soundStep", id = KIT.MAP_PING or 3175 },
    danger = { setting = "soundDanger", id = KIT.RAID_WARNING or 8959 },
    bags = { setting = "soundBags", id = KIT.LOOT_WINDOW_COIN_SOUND or 120 },
}
local GAP = 2 -- seconds between two of the same cue
local last = {}

-- Play a cue. `test`: from its settings checkbox, whatever else is going on.
function Snd.Play(name, test)
    local cue = CUES[name]
    if not cue or not PlaySound then return false end
    if not test then
        if not ns.profile[cue.setting] or ns.IsPaused() then return false end
        local now = GetTime()
        if last[name] and now - last[name] < GAP then return false end
        last[name] = now
    end
    pcall(PlaySound, cue.id, "Master")
    return true
end

-- Accepting, handing in, trainers and merchants have a window and a sound of their own.
local QUIET = { pickup = true, turnin = true, train = true, vendor = true, sell = true, shop = true, flightpath = true, bind = true, rest = true }
ns.On("WS_STEP_DONE", function(step) if not QUIET[step.kind] then Snd.Play("step") end end)
ns.On("WS_BAGS_FULL", function() Snd.Play("bags") end)

-- Once per quest and level, when it becomes the current step.
local warned = {}
ns.On("WS_PLAN_UPDATED", function()
    local plan = ns.Planner.plan
    local step = plan and plan.steps[1]
    if not step or not step.quest or step.quest <= 0 or step.kind == "turnin" then return end
    local level = ns.State.level
    if warned[step.quest] == level then return end
    local rec = ns.Data.Get(step.quest)
    if rec and ns.Danger.Score(rec, level) >= 45 and Snd.Play("danger") then warned[step.quest] = level end
end)

ns.loaded.Sounds = true

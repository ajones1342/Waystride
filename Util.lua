-- Util: mask tests, secret-value guard, and a frame-budgeted coroutine runner.

local _, ns = ...
if ns.disabled then return end

local U = {}
ns.Util = U

-- Bit test by arithmetic. Race masks exceed 32 bits (Skyborne uses bits 32 and 33),
-- so bit.band is not safe here. QuestieDB documents the same approach.
function U.MaskHas(mask, flag)
    if not mask or mask == 0 then return true end
    if not flag or flag == 0 then return false end
    return (mask % (flag * 2)) >= flag
end

-- Midnight-era clients can return "secret" values from some APIs. Never compute on them.
function U.Usable(v)
    if v == nil then return false end
    if issecretvalue and issecretvalue(v) then return false end
    return true
end

function U.NpcIdFromGUID(guid)
    if not U.Usable(guid) or type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" or kind == "GameObject" then
        return tonumber(id), kind
    end
    return nil
end

function U.Now()
    return (GetTimePreciseSec and GetTimePreciseSec()) or GetTime()
end

-- Runs a function as a coroutine, resuming it each frame for at most budgetMs.
-- The worker calls U.Yield() often; it only actually yields once the budget is spent.
local running = {}
local runner = CreateFrame("Frame")
local sliceStart = 0
local sliceBudget = 0.004

-- WoW's Lua cannot yield from inside pcall. Code run through U.Try never yields
-- (it is short), so a protected call can sit anywhere in a coroutine.
U.noYield = 0

function U.Yield()
    if U.noYield == 0 and coroutine.running() and (U.Now() - sliceStart) > sliceBudget then
        coroutine.yield()
    end
end

-- pcall that is safe inside the planner's coroutine.
function U.Try(fn, ...)
    U.noYield = U.noYield + 1
    local results = { pcall(fn, ...) }
    U.noYield = U.noYield - 1
    return unpack(results)
end

function U.RunAsync(key, fn, onDone, budgetMs, onError)
    running[key] = { co = coroutine.create(fn), done = onDone, budget = (budgetMs or 4) / 1000, fail = onError }
    runner:Show()
end

function U.IsRunning(key)
    return running[key] ~= nil
end

-- One frame's worth of work for every running job. Returns true while any remain.
function U.Step()
    local any = false
    -- Work from a copy of the job list: a job's callback can start or replace
    -- jobs (a finished index starts a plan), and changing a table while pairs()
    -- walks it breaks the walk ("invalid key to 'next'").
    local jobs = {}
    for key, job in pairs(running) do jobs[#jobs + 1] = { key, job } end
    for _, kj in ipairs(jobs) do
        local key, job = kj[1], kj[2]
        if running[key] ~= job then
            -- removed or replaced since this frame started; the new one runs next frame
        else
        any = true
        sliceStart = U.Now()
        sliceBudget = job.budget
        U.noYield = 0
        local ok, result = coroutine.resume(job.co)
        if not ok then
            running[key] = nil
            ns.ReportError("async " .. key, result)
            if job.fail then
                local okFail, err = pcall(job.fail, result)
                if not okFail then ns.ReportError("async " .. key .. " failure handler", err) end
            end
        elseif coroutine.status(job.co) == "dead" then
            running[key] = nil
            if job.done then
                local okDone, err = pcall(job.done, result)
                if not okDone then ns.ReportError("async " .. key .. " callback", err) end
            end
        end
        end
    end
    return any or next(running) ~= nil
end

runner:Hide()
runner:SetScript("OnUpdate", function(self)
    if not U.Step() then self:Hide() end
end)

-- Synchronous drain, used by tests and by /ws replan when the user wants it now.
function U.RunSync(fn)
    sliceStart = math.huge -- never yields
    local result = fn()
    sliceStart = 0
    return result
end

function U.Clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

function U.Round(v, step)
    step = step or 1
    return math.floor(v / step + 0.5) * step
end

ns.loaded.Util = true

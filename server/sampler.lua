local FILE = 'data/profile.bin'
local trapLength = Config.TrapWindow
local working = false

function LF.missingAces()
    local lines = {}

    for _, name in ipairs({ 'profiler', 'record', 'save' }) do
        if not IsPrincipalAceAllowed('resource.' .. LF.res, 'command.' .. name) then
            lines[#lines + 1] = ('add_ace resource.%s command.%s allow'):format(LF.res, name)
        end
    end

    return lines
end

function LF.canProfile()
    return #LF.missingAces() == 0
end

local function recording()
    local r = ProfilerIsRecording()
    return r == true or r == 1
end

local function start()
    if recording() then
        return false, 'a profiler recording is already running, type "profiler record stop" in the console'
    end

    ExecuteCommand('profiler record start')

    if recording() then
        return true
    end

    return false, 'the profiler did not start, check the server console'
end

local function stop()
    ExecuteCommand('profiler record stop')
end

local function breather()
    local t = os.clock()
    return function()
        if os.clock() - t > 0.002 then
            Wait(0)
            t = os.clock()
        end
    end
end

local function read(extra)
    LF.profileSaved = false
    SaveResourceFile(LF.res, FILE, '', -1)
    ExecuteCommand(('profiler save "%s/%s"'):format(GetResourcePath(LF.res), FILE))

    local raw, problem

    for try = 1, 20 do
        Wait(500)

        if LF.profileSaved or try % 5 == 0 then
            local data = LoadResourceFile(LF.res, FILE)

            if data and #data > 0 then
                local ok, result = pcall(LF.Profile.analyse, data, Config.SpikeMs, breather())

                if ok then
                    raw = result
                    break
                end

                problem = result
            end
        end
    end

    SaveResourceFile(LF.res, FILE, '', -1)

    if not raw then
        LF.profileProblem = tostring(problem or 'the profiler did not write its file')
        return
    end

    LF.profileProblem = nil

    local s = LF.Profile.summary(raw)

    for k, v in pairs(extra or {}) do
        s[k] = v
    end

    LF.samples[#LF.samples + 1] = s
    LF.trim(LF.samples, 12)

    for _, spike in ipairs(s.spikes) do
        spike.t = s.t
        LF.spikes[#LF.spikes + 1] = spike
    end

    LF.trim(LF.spikes, 300)

    local perSecond = raw.count / math.max(raw.us / 1e6, 0.1)
    trapLength = math.max(2, math.min(Config.TrapWindow, 300000 / math.max(perSecond, 1)))

    return s
end

function LF.scan()
    if working then
        return nil,
            LF.trapping and 'busy waiting for the next freeze, try again in a bit'
                or 'already checking, give it a few seconds'
    end

    if not LF.canProfile() then
        return nil, 'lines missing in server.cfg, see Problems'
    end

    working = true

    local keys = {}
    local cookie = AddStateBagChangeHandler(nil, nil, function(_, key)
        keys[key] = (keys[key] or 0) + 1
    end)

    local started, why = start()
    local result

    if started then
        local t = GetGameTimer()
        Wait(math.floor(Config.SampleLength * 1000))
        stop()
        RemoveStateBagChangeHandler(cookie)
        local seconds = math.max(GetGameTimer() - t, 100) / 1000
        local bags = {}

        for key, n in pairs(keys) do
            bags[#bags + 1] = { key = key, rate = n / seconds }
        end

        table.sort(bags, function(a, b)
            return a.rate > b.rate
        end)

        for i = #bags, 21, -1 do
            bags[i] = nil
        end

        local ok, value = pcall(read, { bags = bags })

        if ok then
            result = value
        else
            LF.profileProblem = tostring(value)
        end
    else
        RemoveStateBagChangeHandler(cookie)
    end

    working = false

    if not started then
        return nil, why
    end

    return result, not result and LF.profileProblem or nil
end

local function trap()
    working, LF.trapping = true, true
    local ok, err = pcall(function()
        for _ = 1, Config.TrapAttempts do
            if not start() then
                break
            end

            local before, t = LF.lastHitch, GetGameTimer()

            while LF.lastHitch == before and GetGameTimer() - t < trapLength * 1000 do
                Wait(0)
            end

            local caught = LF.lastHitch ~= before
            stop()

            if caught then
                read({ trap = true })
                break
            end

            Wait(0)
        end
    end)

    if not ok then
        LF.profileProblem = tostring(err)

        if recording() then
            stop()
        end
    end

    working, LF.trapping = false, false
end

local function recentHitches(seconds)
    local n, from = 0, LF.now() - seconds

    for i = #LF.hitches, 1, -1 do
        if LF.hitches[i].t < from then
            break
        end

        n = n + 1
    end

    return n
end

CreateThread(function()
    local nextScan, nextTrap = 0, 0

    while true do
        Wait(2000)

        if not LF.booting() and not working and LF.canProfile() then
            local now = LF.now()

            if now >= nextTrap and recentHitches(300) >= Config.TrapAfter then
                trap()
                nextTrap = LF.now() + Config.TrapCooldown
            elseif now >= nextScan then
                LF.scan()
                nextScan = LF.now() + Config.SampleEvery
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == LF.res and working and recording() then
        stop()
    end
end)

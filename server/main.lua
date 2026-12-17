local ACE = 'command.' .. Config.Command

local function allowed(src)
    return IsPlayerAceAllowed(src, ACE)
end

local function short(n)
    return math.floor(n * 10 + 0.5) / 10
end

local function snapshot(full)
    local found, state = LF.diagnose()
    local latest

    for i = #LF.samples, 1, -1 do
        if not LF.samples[i].trap then
            latest = LF.samples[i]
            break
        end
    end

    local data = {
        full = full,
        now = LF.now(),
        state = state,
        problems = found,
        canProfile = LF.canProfile(),
        trapping = LF.trapping or false,
        profileProblem = LF.profileProblem,
        players = GetNumPlayerIndices(),
        lowFps = Config.Limits.lowFps,
        hitchMs = Config.HitchMs,
        entities = { t = LF.entities.t, v = LF.entities.v, d = LF.entities.d, o = LF.entities.o, owners = {} },
        fps = {},
        changes = {},
        spikes = {},
        queries = {},
    }

    for i = 1, math.min(#(LF.entities.owners or {}), 40) do
        data.entities.owners[i] = LF.entities.owners[i]
    end

    if latest then
        data.sample = {
            t = latest.t,
            seconds = short(latest.seconds),
            scripts = {},
            events = {},
            bags = latest.bags or {},
        }

        for i = 1, math.min(#latest.scripts, 60) do
            local s = latest.scripts[i]
            data.sample.scripts[i] =
                { res = s.res, pct = math.floor(s.pct * 100 + 0.5) / 100, where = s.where }
        end

        for i = 1, #latest.events do
            local e = latest.events[i]
            data.sample.events[i] = {
                name = e.name,
                rate = short(e.rate),
                pct = math.floor(e.pct * 100 + 0.5) / 100,
                from = e.from,
                by = e.by,
            }
        end
    end

    for src, p in pairs(LF.fps) do
        if LF.now() - p.t <= 75 then
            data.fps[#data.fps + 1] = {
                id = src,
                name = GetPlayerName(src) or '?',
                avg = p.avg,
                low = p.low,
                ping = GetPlayerPing(src),
            }
        end
    end

    for i = #LF.markers, math.max(1, #LF.markers - 59), -1 do
        local m = LF.markers[i]
        local c = m.kind == 'change' and LF.compare(m) or nil
        data.changes[#data.changes + 1] = {
            id = m.id,
            t = m.t,
            kind = m.kind,
            text = m.kind == 'note' and m.names[1].name or LF.describe(m),
            compare = c or LF.compare(m),
        }
    end

    for i = #LF.spikes, math.max(1, #LF.spikes - 39), -1 do
        data.spikes[#data.spikes + 1] = LF.spikes[i]
    end

    for i = #LF.queries, math.max(1, #LF.queries - 29), -1 do
        data.queries[#data.queries + 1] = LF.queries[i]
    end

    if full then
        data.minutes, data.hitches = LF.minutes, LF.hitches
    else
        data.minutes, data.hitches = {}, {}

        for i = math.max(1, #LF.minutes - 2), #LF.minutes do
            data.minutes[#data.minutes + 1] = LF.minutes[i]
        end

        for i = math.max(1, #LF.hitches - 30), #LF.hitches do
            data.hitches[#data.hitches + 1] = LF.hitches[i]
        end
    end

    return data
end

local function send(src, event, full)
    TriggerLatentClientEvent(event, src, 500000, snapshot(full))
end

local function report()
    local found, state = LF.diagnose()
    local lines = { '', '^5lag-finder^0  ' .. state.text }

    for i, p in ipairs(found) do
        lines[#lines + 1] = ('%s%d. %s^0'):format(p.level == 'bad' and '^1' or '^3', i, p.title)
        lines[#lines + 1] = '   ' .. p.detail
        lines[#lines + 1] = '   ^2Fix:^0 ' .. p.fix
    end

    if #found == 0 then
        lines[#lines + 1] = '^2nothing wrong found^0'
    end

    print(table.concat(lines, '\n'))
end

local function note(text)
    text = tostring(text or ''):gsub('[%c]', ' '):gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 60)

    if text == '' then
        return false
    end

    LF.addMarker('note', text)

    return true
end

local function scan(reply)
    CreateThread(function()
        local result, why = LF.scan()
        reply(
            result and ('Checked %d scripts'):format(#result.scripts)
                or ("Couldn't check: %s"):format(why or 'unknown reason')
        )
    end)
end

RegisterCommand(Config.Command, function(src, args)
    if src > 0 then
        if args[1] == 'note' then
            note(table.concat(args, ' ', 2))
        end

        send(src, 'lag-finder:open', true)

        return
    end

    if args[1] == 'scan' then
        scan(function(text)
            print(text)
            report()
        end)
    elseif args[1] == 'note' then
        print(
            note(table.concat(args, ' ', 2)) and 'Note added to the timeline.'
                or ('Usage: %s note <text>'):format(Config.Command)
        )
    else
        report()
    end
end, true)

local ACTIONS = { refresh = true, scan = true, note = true, clear = true }
local lastAction = {}

RegisterNetEvent('lag-finder:action', function(name, value)
    local src = source

    if not allowed(src) then
        return
    end

    local now = GetGameTimer()
    local key = ('%s:%s'):format(src, name)

    if type(name) ~= 'string' or (lastAction[key] or -1000) > now - 400 then
        return
    end

    if not ACTIONS[name] then
        return
    end

    lastAction[key] = now

    if name == 'refresh' then
        send(src, 'lag-finder:data', false)
    elseif name == 'scan' then
        scan(function(text)
            if not GetPlayerName(src) then
                return
            end

            TriggerClientEvent('lag-finder:message', src, text)
            send(src, 'lag-finder:data', false)
        end)
    elseif name == 'note' and type(value) == 'string' then
        local ok = note(value)
        TriggerClientEvent('lag-finder:message', src, ok and 'Note added' or 'Type something first')
        send(src, 'lag-finder:data', false)
    elseif name == 'clear' then
        LF.clear()
        print(('%s cleared the history.'):format(GetPlayerName(src)))
        TriggerClientEvent('lag-finder:message', src, 'History cleared')
        send(src, 'lag-finder:data', true)
    end
end)

AddEventHandler('playerDropped', function()
    for name in pairs(ACTIONS) do
        lastAction[('%s:%s'):format(source, name)] = nil
    end
end)

local sent = {}

local function alert(url, problems)
    local fields = {}

    for i = 1, math.min(#problems, 5) do
        local p = problems[i]
        fields[i] = { name = p.title:sub(1, 256), value = (p.detail .. '\n**Fix:** ' .. p.fix):sub(1, 1024) }
    end

    PerformHttpRequest(
        url,

        function(status)
            if status >= 200 and status < 300 then
                return
            end

            print(('^3discord said no (%s), check lagfinder_webhook^0'):format(status))
        end,
        'POST',
        json.encode({
            username = 'lag-finder',
            allowed_mentions = { parse = {} },
            embeds = {
                {
                    title = #problems == 1 and 'New lag problem' or ('%d new lag problems'):format(#problems),
                    description = GetConvar('sv_projectName', GetConvar('sv_hostname', ''))
                        :gsub('%^%d', '')
                        :sub(1, 200),
                    color = 0xff3b47,
                    fields = fields,
                    timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ'),
                },
            },
        }),
        { ['Content-Type'] = 'application/json' }
    )
end

CreateThread(function()
    Wait(1000)
    local missing = LF.missingAces()

    if #missing > 0 then
        print(
            '^3add this to server.cfg so I can tell which script is freezing the server:^0\n'
                .. table.concat(missing, '\n')
        )
    end

    while true do
        Wait(60000)
        local url = GetConvar('lagfinder_webhook', '')

        if url ~= '' and not LF.booting() then
            local now, new = LF.now(), {}

            for _, p in ipairs((LF.diagnose())) do
                if
                    p.level == 'bad'
                    and (not sent[p.id] or now - sent[p.id] >= Config.DiscordRepeatMinutes * 60)
                then
                    sent[p.id] = now
                    new[#new + 1] = p
                end
            end

            if #new > 0 then
                alert(url, new)
            end
        end
    end
end)

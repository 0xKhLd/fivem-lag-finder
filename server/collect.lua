CreateThread(function()
    local last = GetGameTimer()

    while true do
        Wait(0)
        local now = GetGameTimer()
        local gap = now - last
        last = now

        if gap >= Config.HitchMs and not LF.booting() then
            LF.lastHitch = now
            LF.addHitch(gap)
        end
    end
end)

local function count(list, res)
    local entry = list[res]

    if not entry then
        entry = {}
        list[res] = entry
    end

    local minute = LF.now() // 60
    entry[minute] = (entry[minute] or 0) + 1
end

RegisterConsoleListener(function(channel, message)
    channel, message = tostring(channel), tostring(message)

    if channel == 'cmd' and message:find('Save complete', 1, true) then
        LF.profileSaved = true
        return
    end

    local script = channel:match('^script:([^:]+)')

    if script == LF.res then
        return
    end

    if message:find('SCRIPT ERROR', 1, true) then
        local file, text = message:match('SCRIPT ERROR: (@?[^:]+:%d+): ([^\n]*)')
        local res = file and file:match('^@([^/]+)/') or script

        if res then
            count(LF.errors, res)
            LF.errors[res].last = ((file or '') .. ' ' .. (text or message:gsub('%s+', ' '))):sub(1, 200)
            local m = LF.minute()
            m.er = m.er + 1
        end

        return
    end

    if script then
        count(LF.prints, script)
        local m = LF.minute()
        m.pr = m.pr + 1

        if script == 'oxmysql' then
            local plain = message:gsub('%^%d', '')
            local res, ms, rest = plain:match('(%S+) took ([%d%.]+)ms to execute a query!%s*(.*)')

            if res and not LF.booting() then
                local sql = rest:gsub('%s*[%[{].*$', '')
                    :gsub("'[^']*'", '?')
                    :gsub('"[^"]*"', '?')
                    :gsub('%s+', ' ')
                    :sub(1, 160)
                LF.queries[#LF.queries + 1] =
                    { t = LF.now(), res = res, ms = math.floor(tonumber(ms) or 0), sql = sql }
                LF.trim(LF.queries, 300)
            end
        end

        return
    end

    if message:find('network thread hitch', 1, true) and not LF.booting() then
        local m = LF.minute()
        m.net = m.net + 1
    end
end)

function LF.recent(entry, minutes)
    local now, total = LF.now() // 60, 0

    for minute, n in pairs(entry) do
        if type(minute) == 'number' then
            if minute < now - 30 then
                entry[minute] = nil
            elseif minute > now - minutes then
                total = total + n
            end
        end
    end

    return total
end

local function changed(kind)
    return function(res)
        if res ~= LF.res and not LF.booting() then
            LF.addMarker(kind, res)
        end
    end
end

AddEventHandler('onResourceStart', changed('start'))
AddEventHandler('onResourceStop', changed('stop'))

AddEventHandler('playerJoining', function()
    LF.joins[#LF.joins + 1] = LF.now()
    LF.trim(LF.joins, 500)
end)

local POOLS = { { 'v', 'GetAllVehicles' }, { 'd', 'GetAllPeds' }, { 'o', 'GetAllObjects' } }

local function scanEntities()
    local totals, owners, models = { v = 0, d = 0, o = 0 }, {}, {}
    local seen = 0

    for _, pool in ipairs(POOLS) do
        local ok, list = pcall(_G[pool[2]])

        if ok and type(list) == 'table' then
            totals[pool[1]] = #list

            for _, entity in ipairs(list) do
                seen = seen + 1

                if seen % 150 == 0 then
                    Wait(0)
                end

                local found, res, model = pcall(function()
                    if not DoesEntityExist(entity) then
                        return
                    end

                    return GetEntityScript(entity), GetEntityModel(entity)
                end)

                if found and res and res ~= '' then
                    local o = owners[res]

                    if not o then
                        o = { v = 0, d = 0, o = 0, n = 0 }
                        owners[res] = o
                    end

                    o[pool[1]], o.n = o[pool[1]] + 1, o.n + 1
                    local key = res .. '|' .. model
                    models[key] = (models[key] or 0) + 1
                end
            end
        end
    end

    local result = { t = LF.now(), v = totals.v, d = totals.d, o = totals.o, owners = {} }

    for key, n in pairs(models) do
        local res, model = key:match('^(.-)|(.+)$')
        local o = owners[res]

        if n > (o.topCount or 0) then
            o.topModel, o.topCount = tonumber(model), n
        end
    end

    for res, o in pairs(owners) do
        o.res = res
        result.owners[#result.owners + 1] = o
        local trend = LF.entityTrend[res] or {}
        LF.entityTrend[res] = trend
        trend[#trend + 1] = { t = result.t, n = o.n, p = GetNumPlayerIndices() }
        LF.trim(trend, 30)
    end

    for res in pairs(LF.entityTrend) do
        if not owners[res] then
            LF.entityTrend[res] = nil
        end
    end

    table.sort(result.owners, function(a, b)
        return a.n > b.n
    end)

    LF.entities = result

    local m = LF.minute()
    m.v, m.d, m.o = totals.v, totals.d, totals.o
end

CreateThread(function()
    LF.load()

    while true do
        Wait(60000)
        scanEntities()
    end
end)

local CELL = 250.0

RegisterNetEvent('lag-finder:fps', function(avg, low)
    local src = source

    if math.type(avg) ~= 'integer' or math.type(low) ~= 'integer' then
        return
    end

    if avg < 1 or avg > 1000 or low < 0 or low > avg then
        return
    end

    local p = LF.fps[src]
    local now = LF.now()

    if p and now - p.t < 20 then
        return
    end

    local base = p and p.base or avg
    LF.fps[src] = { t = now, avg = avg, low = low, base = base + (avg - base) * 0.1 }

    if not p then
        return
    end

    local ped = GetPlayerPed(src)

    if not ped or ped == 0 then
        return
    end

    local pos = GetEntityCoords(ped)
    local key = ('%d:%d'):format(pos.x // CELL, pos.y // CELL)
    local cell = LF.cells[key]

    if not cell then
        cell = {
            x = (pos.x // CELL + 0.5) * CELL,
            y = (pos.y // CELL + 0.5) * CELL,
            n = 0,
            ratio = 0,
            fps = 0,
            who = {},
            players = 0,
        }

        LF.cells[key] = cell
    end

    if not cell.who[src] then
        cell.who[src] = true
        cell.players = cell.players + 1
    end

    cell.n, cell.ratio, cell.fps = cell.n + 1, cell.ratio + avg / base, cell.fps + avg

    if cell.n >= 200 then
        cell.n, cell.ratio, cell.fps = cell.n / 2, cell.ratio / 2, cell.fps / 2
    end
end)

AddEventHandler('playerDropped', function()
    LF.fps[source] = nil
end)

CreateThread(function()
    local ticks = 0

    while true do
        Wait(10000)
        local now, m = LF.now(), LF.minute()
        local n, sum, low, ping, players = 0, 0, 0, 0, GetPlayers()

        for _, p in pairs(LF.fps) do
            if now - p.t <= 75 then
                n, sum = n + 1, sum + p.avg

                if p.avg < Config.Limits.lowFps then
                    low = low + 1
                end
            end
        end

        for _, id in ipairs(players) do
            ping = ping + GetPlayerPing(id)
        end

        m.p = #players
        m.ping = #players > 0 and ping // #players or nil
        m.f, m.fl, m.fn = n > 0 and math.floor(sum / n + 0.5) or nil, low, n
        ticks = ticks + 1

        if ticks % 30 == 0 then
            LF.save()
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res == LF.res then
        LF.save()
    end
end)

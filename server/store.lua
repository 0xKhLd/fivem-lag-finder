LF = {
    res = GetCurrentResourceName(),
    started = os.time(),
    minutes = {},
    hitches = {},
    markers = {},
    spikes = {},
    samples = {},
    prints = {},
    errors = {},
    queries = {},
    entities = {},
    entityTrend = {},
    joins = {},
    fps = {},
    cells = {},
}

local FILE = 'data/history.json'
local MAX_HITCHES, MAX_MARKERS = 2000, 200

function LF.now()
    return os.time()
end

function LF.booting()
    return LF.now() - LF.started < Config.BootGrace
end

function LF.trim(list, max)
    local extra = #list - max

    if extra <= 0 then
        return
    end

    table.move(list, extra + 1, #list, 1)

    for i = #list, max + 1, -1 do
        list[i] = nil
    end
end

function LF.minute()
    local t = LF.now() // 60 * 60
    local last = LF.minutes[#LF.minutes]

    if last and last.t >= t then
        return last
    end

    last = {
        t = t,
        n = 0,
        ms = 0,
        max = 0,
        p = GetNumPlayerIndices(),
        v = 0,
        d = 0,
        o = 0,
        pr = 0,
        er = 0,
        net = 0,
    }

    LF.minutes[#LF.minutes + 1] = last
    LF.trim(LF.minutes, Config.HistoryHours * 60)

    return last
end

function LF.addHitch(ms)
    local t = LF.now()
    local joined = LF.joins[#LF.joins]
    LF.hitches[#LF.hitches + 1] = { t = t, ms = ms, j = joined ~= nil and t - joined <= 5 }
    LF.trim(LF.hitches, MAX_HITCHES)
    local m = LF.minute()
    m.n, m.ms, m.max = m.n + 1, m.ms + ms, math.max(m.max, ms)
end

function LF.addMarker(kind, name)
    local t = LF.now()
    local last = LF.markers[#LF.markers]

    if kind ~= 'note' and last and last.kind ~= 'note' and t - last.t <= 20 then
        for _, entry in ipairs(last.names) do
            if entry.name == name then
                if entry.kind == 'stop' and kind == 'start' then
                    entry.kind = 'restart'
                else
                    entry.kind = kind
                end

                return last
            end
        end

        last.names[#last.names + 1] = { name = name, kind = kind }

        return last
    end

    local marker = {
        id = (last and last.id or 0) + 1,
        t = t,
        kind = kind == 'note' and 'note' or 'change',
        names = { { name = name, kind = kind } },
    }

    LF.markers[#LF.markers + 1] = marker
    LF.trim(LF.markers, MAX_MARKERS)

    return marker
end

function LF.save()
    SaveResourceFile(
        LF.res,
        FILE,
        json.encode({
            version = 1,
            minutes = LF.minutes,
            hitches = LF.hitches,
            markers = LF.markers,
            spikes = LF.spikes,
        }),
        -1
    )
end

function LF.load()
    local raw = LoadResourceFile(LF.res, FILE)

    if not raw or raw == '' then
        return
    end

    local ok, data = pcall(json.decode, raw)

    if not ok or type(data) ~= 'table' or data.version ~= 1 then
        print('^3The saved history could not be read, starting with an empty one.^0')
        return
    end

    local oldest = LF.now() - Config.HistoryHours * 3600

    for _, key in ipairs({ 'minutes', 'hitches', 'markers', 'spikes' }) do
        for _, entry in ipairs(data[key] or {}) do
            if type(entry.t) == 'number' and entry.t >= oldest and entry.t <= LF.now() then
                LF[key][#LF[key] + 1] = entry
            end
        end
    end
end

function LF.clear()
    for _, key in ipairs({
        'minutes',
        'hitches',
        'markers',
        'spikes',
        'samples',
        'prints',
        'errors',
        'queries',
        'entityTrend',
        'joins',
        'cells',
    }) do
        LF[key] = {}
    end

    LF.save()
end

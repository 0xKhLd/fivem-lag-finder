LF.Profile = {}

local byte, sub, unpack = string.byte, string.sub, string.unpack

local BEGIN_TICK, ENTER_RESOURCE, EXIT_RESOURCE, ENTER_SCOPE, EXIT_SCOPE, END_TICK = 0, 1, 2, 3, 4, 5

local FIXED = {
    [0xcc] = '>I1',
    [0xcd] = '>I2',
    [0xce] = '>I4',
    [0xcf] = '>i8',
    [0xd0] = '>i1',
    [0xd1] = '>i2',
    [0xd2] = '>i4',
    [0xd3] = '>i8',
    [0xca] = '>f',
    [0xcb] = '>d',
}

local STRINGS =
    { [0xd9] = '>s1', [0xda] = '>s2', [0xdb] = '>s4', [0xc4] = '>s1', [0xc5] = '>s2', [0xc6] = '>s4' }

local function scalar(data, pos)
    local b = byte(data, pos)

    if not b then
        error('file ends too early')
    end

    if b < 0x80 then
        return b, pos + 1
    end

    if b >= 0xa0 and b < 0xc0 then
        local stop = pos + b - 0xa0
        return sub(data, pos + 1, stop), stop + 1
    end

    if b >= 0xe0 then
        return b - 256, pos + 1
    end

    local format = FIXED[b] or STRINGS[b]

    if format then
        return unpack(format, data, pos + 1)
    end

    if b == 0xc0 then
        return nil, pos + 1
    end

    if b == 0xc2 or b == 0xc3 then
        return b == 0xc3, pos + 1
    end

    error(('unexpected byte 0x%02x'):format(b))
end

local function header(data, pos, small, b16, b32)
    local b = byte(data, pos)

    if not b then
        error('file ends too early')
    end

    if b >= small and b < small + 16 then
        return b - small, pos + 1
    end

    if b == b16 then
        return unpack('>I2', data, pos + 1)
    end

    if b == b32 then
        return unpack('>I4', data, pos + 1)
    end

    error(('unexpected byte 0x%02x'):format(b))
end

local function array(data, pos)
    return header(data, pos, 0x90, 0xdc, 0xdd)
end

local function map(data, pos)
    return header(data, pos, 0x80, 0xde, 0xdf)
end

local function source(label)
    local path, line = label:match('([^%s%[%]]+%.lua)%[(%d+)%.%.%d+%]')

    if not path then
        return
    end

    local res, file = path:match('^@+([^/]+)/(.+)$')

    return res, file or path, tonumber(line)
end

local function newAnalysis(spikeUs)
    local out = { scripts = {}, events = {}, hot = {}, spikes = {}, frames = 0, count = 0, us = 0 }
    local stack, depth = {}, 0
    local tickEnd, outside = nil, 0
    local sources = {}

    local function open(when, owner, label, event, file, line)
        depth = depth + 1
        local e = stack[depth]

        if not e then
            e = {}
            stack[depth] = e
        end

        e.t, e.owner, e.label, e.event, e.file, e.line, e.child, e.maxChild =
            when, owner, label, event, file, line, 0, 0
    end

    local function close(when)
        if depth == 0 then
            return
        end

        local e = stack[depth]
        depth = depth - 1
        local total = when - e.t
        local own = total - e.child

        if e.owner then
            out.scripts[e.owner] = (out.scripts[e.owner] or 0) + own

            if e.file then
                local key = e.owner .. '|' .. e.file .. ':' .. e.line
                out.hot[key] = (out.hot[key] or 0) + own
            end
        end

        if e.event then
            local handler = out.events[e.event].by[e.owner]
            handler.us = handler.us + total
        end

        if total >= spikeUs and e.maxChild < total * 0.6 and e.owner then
            local event, file, line = e.event, e.file, e.line

            for i = depth, 1, -1 do
                local up = stack[i]
                event = event or up.event

                if not file and up.owner == e.owner then
                    file, line = up.file, up.line
                end
            end

            out.spikes[#out.spikes + 1] = {
                ms = total // 1000,
                res = e.owner,
                label = e.label,
                event = event,
                file = file,
                line = line,
            }
        end

        if depth > 0 then
            local parent = stack[depth]
            parent.child = parent.child + total

            if total > parent.maxChild then
                parent.maxChild = total
            end
        elseif tickEnd then
            outside = outside + total
        end
    end

    function out.add(what, when, where, why)
        out.count = out.count + 1

        if when > out.us then
            out.us = when
        end

        if what == ENTER_RESOURCE then
            local name = why:match('^event:(.+)$')

            if name then
                local ev = out.events[name]

                if not ev then
                    ev = { by = {}, from = {} }
                    out.events[name] = ev
                end

                local handler = ev.by[where]

                if not handler then
                    handler = { n = 0, us = 0 }
                    ev.by[where] = handler
                end

                handler.n = handler.n + 1
                local sender = '?'

                for i = depth, 1, -1 do
                    if stack[i].owner then
                        sender = stack[i].owner
                        break
                    end
                end

                ev.from[sender] = (ev.from[sender] or 0) + 1
            end

            open(when, where, why, name)
        elseif what == ENTER_SCOPE then
            local s = sources[where]

            if not s then
                s = { source(where) }
                sources[where] = s
            end

            local owner = s[1]

            if not owner and depth > 0 then
                owner = stack[depth].owner
            end

            open(when, owner, where, nil, s[2], s[3])
        elseif what == EXIT_RESOURCE or what == EXIT_SCOPE then
            close(when)
        elseif what == BEGIN_TICK then
            out.frames = out.frames + 1

            if tickEnd then
                local idle = when - tickEnd - outside

                if idle >= Config.HitchMs * 1000 then
                    out.spikes[#out.spikes + 1] = { ms = idle // 1000, label = 'outside' }
                end
            end

            tickEnd, outside = nil, 0
        elseif what == END_TICK then
            tickEnd, outside = when, 0
        end
    end

    return out
end

function LF.Profile.analyse(data, spikeMs, breathe)
    local out = newAnalysis(spikeMs * 1000)
    local keys, pos = map(data, 1)

    for _ = 1, keys do
        local key
        key, pos = scalar(data, pos)
        local size
        size, pos = array(data, pos)

        if key == 'events' then
            for i = 1, size do
                local fields, _, what, when, where, why
                fields, pos = array(data, pos)

                if fields ~= 6 then
                    error('unknown event format')
                end

                _, pos = scalar(data, pos)
                what, pos = scalar(data, pos)
                when, pos = scalar(data, pos)
                where, pos = scalar(data, pos)
                why, pos = scalar(data, pos)
                _, pos = scalar(data, pos)
                out.add(what, when, where, why)

                if breathe and i % 250 == 0 then
                    breathe()
                end
            end

            break
        end

        for i = 1, size do
            _, pos = scalar(data, pos)

            if breathe and i % 1000 == 0 then
                breathe()
            end
        end
    end

    out.add = nil

    return out
end

function LF.Profile.summary(raw)
    local seconds = math.max(raw.us / 1e6, 0.1)
    local s = {
        t = LF.now(),
        seconds = seconds,
        scripts = {},
        events = {},
        spikes = raw.spikes,
        frames = raw.frames,
        count = raw.count,
    }

    local hot = {}

    for key, us in pairs(raw.hot) do
        local res, where = key:match('^(.-)|(.+)$')

        if not hot[res] or us > hot[res].us then
            hot[res] = { us = us, where = where }
        end
    end

    for res, us in pairs(raw.scripts) do
        s.scripts[#s.scripts + 1] = {
            res = res,
            pct = us / (seconds * 10000),
            where = hot[res] and hot[res].where or nil,
        }
    end

    table.sort(s.scripts, function(a, b)
        return a.pct > b.pct
    end)

    for name, ev in pairs(raw.events) do
        local runs, us, handlers = 0, 0, {}

        for res, h in pairs(ev.by) do
            runs = math.max(runs, h.n)
            us = us + h.us
            handlers[#handlers + 1] = { res = res, us = h.us }
        end

        table.sort(handlers, function(a, b)
            return a.us > b.us
        end)

        local sender, most = nil, 0

        for who, n in pairs(ev.from) do
            if n > most then
                sender, most = who, n
            end
        end

        local names = {}

        for i = 1, math.min(#handlers, 3) do
            names[i] = handlers[i].res
        end

        s.events[#s.events + 1] = {
            name = name,
            rate = runs / seconds,
            pct = us / (seconds * 10000),
            from = sender ~= '?' and sender or nil,
            by = names,
        }
    end

    table.sort(s.events, function(a, b)
        return a.rate > b.rate
    end)

    for i = #s.events, 41, -1 do
        s.events[i] = nil
    end

    return s
end

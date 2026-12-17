local L = Config.Limits
local RANK = { bad = 3, warn = 2, info = 1 }

local function level(value, limit)
    return value >= limit.bad and 'bad' or value >= limit.warn and 'warn' or nil
end

local function plural(n, word, many)
    return ('%d %s'):format(n, n == 1 and word or many or word .. 's')
end

local function duration(ms)
    return ms >= 1000 and ('%.1f s'):format(ms / 1000) or ('%d ms'):format(ms)
end

local function joinNames(names)
    if #names <= 1 then
        return names[1] or ''
    end

    return table.concat(names, ', ', 1, #names - 1) .. ' and ' .. names[#names]
end

local function placeOf(spike)
    if spike.file then
        return ('%s, line %d'):format(spike.file, spike.line or 0)
    end

    if spike.event then
        return ('the event "%s"'):format(spike.event)
    end
end

local function window(from, to)
    local w = { minutes = 0, hitches = 0, ms = 0, players = 0, fps = 0, fpsN = 0 }

    for _, m in ipairs(LF.minutes) do
        if m.t >= from and m.t + 60 <= to then
            w.minutes, w.players = w.minutes + 1, w.players + m.p

            if m.f then
                w.fps, w.fpsN = w.fps + m.f * m.fn, w.fpsN + m.fn
            end
        end
    end

    for _, h in ipairs(LF.hitches) do
        if h.t >= from and h.t < to then
            w.hitches, w.ms = w.hitches + 1, w.ms + h.ms
        end
    end

    w.rate = w.minutes > 0 and w.hitches / w.minutes * 10 or 0
    w.players = w.minutes > 0 and w.players / w.minutes or 0
    w.fps = w.fpsN > 0 and w.fps / w.fpsN or nil

    return w
end

function LF.compare(marker)
    local from, to = marker.t - 1800, math.min(marker.t + 1815, LF.now())

    for _, other in ipairs(LF.markers) do
        if other.kind == 'change' and other.id ~= marker.id then
            if other.t < marker.t then
                from = math.max(from, other.t + 15)
            elseif other.t > marker.t then
                to = math.min(to, other.t)
            end
        end
    end

    local before, after = window(from, marker.t), window(marker.t + 15, to)
    local c = { before = before, after = after, enough = before.minutes >= 5 and after.minutes >= 5 }

    if c.enough then
        if after.hitches >= 3 and after.rate >= math.max(before.rate * 3, 2) then
            c.verdict = 'worse'
        elseif before.hitches >= 3 and before.rate >= math.max(after.rate * 3, 2) then
            c.verdict = 'better'
        end

        if before.fps and after.fps and before.fpsN >= 20 and after.fpsN >= 20 then
            if after.fps <= before.fps * 0.85 then
                c.fps = 'worse'
            elseif before.fps <= after.fps * 0.85 then
                c.fps = 'better'
            end
        end

        c.morePlayers = after.players >= before.players * 1.5 and after.players - before.players >= 5
    end

    return c
end

local VERB = { start = 'started', restart = 'restarted', stop = 'stopped' }

local function describe(marker)
    local parts = {}

    for _, kind in ipairs({ 'restart', 'start', 'stop' }) do
        local names, total = {}, 0

        for _, n in ipairs(marker.names) do
            if n.kind == kind then
                total = total + 1

                if total <= 4 then
                    names[total] = n.name
                end
            end
        end

        if total > 4 then
            names[#names + 1] = ('%d more'):format(total - 4)
        end

        if total > 0 then
            parts[#parts + 1] = VERB[kind] .. ' ' .. joinNames(names)
        end
    end

    return joinNames(parts)
end

LF.describe = describe

local function average(list, key, value, pick)
    local sum = {}

    for _, s in ipairs(list) do
        for _, entry in ipairs(s[key] or {}) do
            local a = sum[entry[pick]]

            if not a then
                a = { total = 0 }
                sum[entry[pick]] = a
            end

            a.total, a.last = a.total + entry[value], entry
        end
    end

    local out = {}

    for name, a in pairs(sum) do
        out[#out + 1] = { name = name, value = a.total / #list, last = a.last }
    end

    table.sort(out, function(a, b)
        return a.value > b.value
    end)

    return out
end

local function routine()
    local list = {}

    for i = #LF.samples, 1, -1 do
        if not LF.samples[i].trap then
            list[#list + 1] = LF.samples[i]
        end

        if #list == 3 then
            break
        end
    end

    return list
end

local rules = {}

function rules.permission(add)
    local lines = LF.missingAces()

    if #lines == 0 then
        return
    end

    add(
        'setup',
        'warn',
        #lines == 1 and 'Missing a line in server.cfg' or ('Missing %d lines in server.cfg'):format(#lines),
        "I can count freezes without it, but I can't tell you which script did it.",
        'Add this to the cfg, and paste it in the server console so it works right away:\n'
            .. table.concat(lines, '\n')
    )
end

function rules.culprits(add, hitches)
    local groups = {}
    local from = LF.now() - 3600

    for _, s in ipairs(LF.spikes) do
        if s.t >= from then
            local key = s.label == 'outside' and 'outside' or (s.res .. '|' .. (placeOf(s) or ''))
            local g = groups[key]

            if not g then
                g = { n = 0, max = 0, spike = s }
                groups[key] = g
            end

            g.n, g.max, g.t = g.n + 1, math.max(g.max, s.ms), s.t
        end
    end

    for key, g in pairs(groups) do
        local s = g.spike

        if key == 'outside' then
            if g.max >= Config.HitchMs and #hitches > 0 then
                add(
                    'spike:outside',
                    g.n >= 3 and 'bad' or 'warn',
                    'Some freezes are not from your scripts',
                    ('The server stopped for up to %s with no script running. Caught %s in the last hour.'):format(
                        duration(g.max),
                        plural(g.n, 'time')
                    ),
                    'Check the machine: CPU, other servers running on it, full disk, cheap VPS.',
                    nil,
                    g.max
                )
            end
        elseif g.max >= Config.HitchMs or g.n >= 5 then
            local place = placeOf(s)
            add(
                'spike:' .. key,
                (g.max >= 500 or g.n >= 3) and 'bad' or 'warn',
                ('%s freezes the server for up to %s'):format(s.res, duration(g.max)),
                ('Caught %s in the last hour%s.'):format(
                    plural(g.n, 'time'),
                    place and ', in ' .. place or ''
                ),
                s.file
                        and 'Open that function. Usually a big loop, file saving, a huge json.encode or looping all players. Put a Wait(0) inside the loop.'
                    or "Check what it does at that moment. If it's escrowed, send this to whoever made it.",
                s.res,
                10000 + g.max
            )
        end
    end
end

function rules.changes(add)
    for i = #LF.markers, 1, -1 do
        local marker = LF.markers[i]

        if marker.t < LF.now() - 6 * 3600 then
            break
        end

        if marker.kind == 'change' then
            local c = LF.compare(marker)
            local at, what = os.date('%H:%M', marker.t), describe(marker)
            local load = c.morePlayers
                    and (' You also had more players on (%d, was %d), so it could partly be that.'):format(
                        math.floor(c.after.players + 0.5),
                        math.floor(c.before.players + 0.5)
                    )
                or ''
            local res = #marker.names == 1 and marker.names[1].name or nil

            if c.verdict == 'worse' then
                add(
                    'change:' .. marker.id,
                    c.morePlayers and 'warn' or 'bad',
                    ('Freezes %s after you %s'):format(
                        c.before.hitches == 0 and 'started' or 'got worse',
                        what
                    ),
                    ('%.1f freezes every 10 min since %s, it was %.1f before.%s'):format(
                        c.after.rate,
                        at,
                        c.before.rate,
                        load
                    ),
                    'Stop it for 10 minutes or put the old version back, and see if it goes away.',
                    res,
                    9000 + c.after.rate
                )
            end

            if c.fps == 'worse' then
                add(
                    'changefps:' .. marker.id,
                    'warn',
                    ('Player FPS dropped after you %s'):format(what),
                    ('Average is %d FPS since %s, it was %d before.%s'):format(
                        math.floor(c.after.fps),
                        at,
                        math.floor(c.before.fps),
                        load
                    ),
                    'Check it in resmon in game, and any map or textures it streams.',
                    res,
                    5000
                )
            end
        end
    end
end

function rules.scripts(add)
    local list = routine()

    if #list == 0 then
        return
    end

    for _, s in ipairs(average(list, 'scripts', 'pct', 'res')) do
        local lvl = level(s.value, L.threadPercent)

        if not lvl then
            break
        end

        add(
            'script:' .. s.name,
            lvl,
            ('%s uses %d%% of the server thread'):format(s.name, math.floor(s.value + 0.5)),
            'Every script shares one thread, so this one slows down the rest.'
                .. (s.last.where and (' Most of it is in %s.'):format(s.last.where) or ''),
            'Look for a server loop with Wait(0) or a tiny Wait, and make it wait longer.',
            s.name,
            1000 + s.value
        )
    end
end

function rules.events(add)
    local list = routine()

    if #list == 0 then
        return
    end

    local players = math.max(GetNumPlayerIndices(), 1)

    for _, e in ipairs(average(list, 'events', 'rate', 'name')) do
        local lvl = level(e.value, L.eventsPerSec)

        if not lvl then
            break
        end

        local from, rate = e.last.from, math.floor(e.value + 0.5)
        add(
            'event:' .. e.name,
            lvl,
            from and ('%s sends %d events per second'):format(from, rate)
                or ('Players send "%s" %d times per second'):format(e.name, rate),
            from and ('The event is "%s", handled by %s.'):format(e.name, joinNames(e.last.by))
                or ('About %.1f per player each second. Handled by %s.'):format(
                    e.value / players,
                    joinNames(e.last.by)
                ),
            from and 'Only send it when the value changed, or send everything together once a second.'
                or ('Find TriggerServerEvent("%s") in a client script and slow it down. If no script sends it that much, someone might be spamming it with a menu.'):format(
                    e.name
                ),
            from or e.last.by[1],
            800 + e.value
        )
    end

    for _, b in ipairs(average(list, 'bags', 'rate', 'key')) do
        local lvl = level(b.value, L.stateBagPerSec)

        if not lvl then
            break
        end

        add(
            'bag:' .. b.name,
            lvl,
            ('The state bag "%s" changes %d times per second'):format(b.name, math.floor(b.value + 0.5)),
            'Each change gets sent to the players around it.',
            ('Search for state.%s or state:set("%s") and only set it when the value changed.'):format(
                b.name,
                b.name
            ),
            nil,
            700 + b.value
        )
    end
end

function rules.database(add)
    local groups, from = {}, LF.now() - 1800
    for _, q in ipairs(LF.queries) do
        if q.t >= from and q.ms >= L.slowQueryMs.warn then
            local g = groups[q.res]

            if not g then
                g = { n = 0, max = 0 }
                groups[q.res] = g
            end

            g.n = g.n + 1

            if q.ms > g.max then
                g.max, g.sql = q.ms, q.sql
            end
        end
    end

    for res, g in pairs(groups) do
        if g.n >= 3 or g.max >= L.slowQueryMs.bad then
            add(
                'db:' .. res,
                g.n >= 3 and g.max >= L.slowQueryMs.bad and 'bad' or 'warn',
                ('%s has slow database queries'):format(res),
                ('%s in the last 30 minutes, the slowest took %s: %s'):format(
                    plural(g.n, 'slow query', 'slow queries'),
                    duration(g.max),
                    g.sql
                ),
                "Doesn't freeze the server, but players wait for it. Add an index on the column after WHERE, or delete old rows.",
                res,
                600 + g.n
            )
        end
    end
end

function rules.console(add)
    for res, entry in pairs(LF.prints) do
        local perMinute = LF.recent(entry, 5) / 5
        local lvl = level(perMinute, L.printsPerMin)
        if lvl then
            add(
                'print:' .. res,
                lvl,
                ('%s prints %d lines per minute in the console'):format(res, math.floor(perMinute)),
                'Printing is slow, and this much of it adds up.',
                'Turn off debug in its config, or remove the print.',
                res,
                400 + perMinute
            )
        end
    end

    for res, entry in pairs(LF.errors) do
        local n = LF.recent(entry, 10)
        local lvl = level(n, L.errorsPer10Min)

        if lvl then
            add(
                'error:' .. res,
                lvl,
                ('%s threw %d errors in 10 minutes'):format(res, n),
                ('Last one: %s'):format(entry.last or 'unknown'),
                'Fix that line. If it started after an update, put the old version back.',
                res,
                500 + n
            )
        end
    end
end

function rules.entities(add)
    for _, o in ipairs(LF.entities.owners or {}) do
        local trend = LF.entityTrend[o.res] or {}
        local first, last = trend[1], trend[#trend]
        local growing = false
        if
            #trend >= 10
            and last.n >= first.n + 30
            and last.n >= first.n * 1.5
            and last.p <= first.p * 1.3 + 2
        then
            local up = 0

            for i = 2, #trend do
                if trend[i].n >= trend[i - 1].n then
                    up = up + 1
                end
            end

            growing = up >= (#trend - 1) * 0.8
        end

        local lvl = level(o.n, L.entitiesOwned)

        if growing then
            add(
                'leak:' .. o.res,
                lvl == 'bad' and 'bad' or 'warn',
                ('%s spawns stuff and never deletes it'):format(o.res),
                ("Went from %d to %d entities in %d minutes, and it's not because of more players."):format(
                    first.n,
                    last.n,
                    math.max((last.t - first.t) // 60, 1)
                ),
                'Delete its props, peds and vehicles when the player leaves and when the resource stops.',
                o.res,
                550 + o.n
            )
        elseif lvl then
            add(
                'entities:' .. o.res,
                lvl,
                ('%s has %d entities spawned'):format(o.res, o.n),
                ('%d vehicles, %d peds, %d objects, and the server syncs all of them.'):format(o.v, o.d, o.o),
                'Spawn them client side when someone is close, or delete the ones nobody uses.',
                o.res,
                300 + o.n
            )
        end
    end
end

function rules.fps(add)
    local now, n, low, sum = LF.now(), 0, 0, 0

    for _, p in pairs(LF.fps) do
        if now - p.t <= 75 then
            n, sum = n + 1, sum + p.avg

            if p.avg < L.lowFps then
                low = low + 1
            end
        end
    end

    if n >= 4 and low >= n * 0.4 then
        add(
            'fps',
            low >= n * 0.7 and 'bad' or 'warn',
            ('%d of %d players are below %d FPS'):format(low, n, L.lowFps),
            ("Average is %d FPS. With this many people low, it's probably the server and not their PCs."):format(
                sum // n
            ),
            'Open resmon in game, check the highest ms, then look at big maps, clothing and textures.',
            nil,
            450
        )
    end

    for key, c in pairs(LF.cells) do
        if c.n >= 12 and c.players >= 3 and c.ratio / c.n <= 0.65 then
            add(
                'area:' .. key,
                'warn',
                ('FPS drops by %d%% in one area of the map'):format(
                    math.floor((1 - c.ratio / c.n) * 100 + 0.5)
                ),
                ('Around %d, %d. %d players had %d FPS there on average.'):format(
                    c.x // 1,
                    c.y // 1,
                    c.players,
                    c.fps // c.n
                ),
                'Usually a custom map there, too many props, or huge textures.',
                nil,
                350,
                { x = c.x, y = c.y }
            )
        end
    end
end

function rules.patterns(add, hitches)
    if #hitches < 6 then
        return
    end

    local near, joins, from = 0, 0, LF.now() - 3600

    for _, h in ipairs(hitches) do
        if h.j then
            near = near + 1
        end
    end

    for _, t in ipairs(LF.joins) do
        if t >= from then
            joins = joins + 1
        end
    end

    local byChance = math.min(joins * 6 / math.min(3600, math.max(LF.now() - LF.started, 60)), 1)

    if near / #hitches >= 0.5 and near / #hitches >= byChance * 2.5 then
        add(
            'joins',
            'warn',
            'The server freezes when players join',
            ('%d of the last %d freezes happened within 5 seconds of someone joining.'):format(near, #hitches),
            'Check what loads on join: inventory, clothing, Discord and ban checks.',
            nil,
            2000
        )
    end

    local gaps = {}

    for i = 2, #hitches do
        local gap = hitches[i].t - hitches[i - 1].t

        if gap >= 10 then
            gaps[#gaps + 1] = gap
        end
    end

    if #gaps >= 5 then
        table.sort(gaps)
        local middle = gaps[(#gaps + 1) // 2]
        local close = 0

        for _, g in ipairs(gaps) do
            if math.abs(g - middle) <= math.max(middle * 0.06, 2) then
                close = close + 1
            end
        end

        if close >= #gaps * 0.7 then
            local every = middle >= 120 and ('%d minutes'):format((middle + 30) // 60)
                or ('%d seconds'):format(middle)
            add(
                'timer',
                'warn',
                ('A freeze comes back every %s'):format(every),
                "That's a timer. Usually autosave, paychecks or a cleanup loop.",
                ('Search for a Wait or SetTimeout of about %d.'):format(middle * 1000),
                nil,
                2100
            )
        end
    end
end

function LF.diagnose()
    local found, hitches, from = {}, {}, LF.now() - 3600

    for _, h in ipairs(LF.hitches) do
        if h.t >= from then
            hitches[#hitches + 1] = h
        end
    end

    local function add(id, lvl, title, detail, fix, res, score, pos)
        found[#found + 1] = {
            id = id,
            level = lvl,
            title = title,
            detail = detail,
            fix = fix,
            res = res,
            score = score or 0,
            pos = pos,
        }
    end

    for name, rule in pairs(rules) do
        local ok, err = pcall(rule, add, hitches)

        if not ok then
            print(('^1The check "%s" failed: %s^0'):format(name, err))
        end
    end

    table.sort(found, function(a, b)
        if RANK[a.level] ~= RANK[b.level] then
            return RANK[a.level] > RANK[b.level]
        end

        if a.score ~= b.score then
            return a.score > b.score
        end

        return a.id < b.id
    end)

    local total, worst = 0, 0

    for _, h in ipairs(hitches) do
        total, worst = total + h.ms, math.max(worst, h.ms)
    end

    local minutes = math.max(math.min((LF.now() - LF.started - Config.BootGrace) / 60, 60), 0)
    local state = { hitches = #hitches, worst = worst, lost = total, minutes = math.floor(minutes) }

    if LF.booting() then
        state.level, state.text = 'info', 'Server is still loading'
    elseif #hitches == 0 then
        state.level = found[1] and found[1].level == 'bad' and 'warn' or 'ok'
        state.text = minutes < 2 and 'No freezes yet, give it a few minutes'
            or ('No freezes in the last %s'):format(
                (state.minutes >= 60 and 'hour' or plural(math.max(state.minutes, 1), 'minute'))
            )
    else
        state.level = (#hitches >= 10 or worst >= 1000) and 'bad' or 'warn'
        state.text = ('Froze %s in the last %s, longest was %s'):format(
            plural(#hitches, 'time'),
            (state.minutes >= 60 and 'hour' or plural(math.max(state.minutes, 1), 'minute')),
            duration(worst)
        )
    end

    return found, state
end

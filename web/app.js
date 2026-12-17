const $ = (id) => document.getElementById(id)
const inGame = typeof GetParentResourceName === 'function'

let data = null
let minutes = []
let hitches = []

let tab = 'problems'
let hours = 1
let search = ''

let timer
let toastTimer
let clearArmed

function post(name, body = {}) {
    if (!inGame) return
    fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', body: JSON.stringify(body) }).catch(
        () => {},
    )
}

const action = (name, value) => post('action', { name, value })

const arr = (v) => (Array.isArray(v) ? v : Object.values(v || {}))

function el(tag, cls, ...kids) {
    const e = document.createElement(tag)

    if (cls) e.className = cls

    for (const k of kids) if (k != null) e.append(k)

    return e
}

const clock = (t) =>
    new Date(t * 1000).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false })

const dur = (ms) => (ms >= 1000 ? (ms / 1000).toFixed(1) + ' s' : Math.round(ms) + ' ms')

const hit = (...words) => !search || words.join(' ').toLowerCase().includes(search)

function toast(text) {
    $('toast').textContent = text
    $('toast').classList.add('on')
    clearTimeout(toastTimer)
    toastTimer = setTimeout(() => $('toast').classList.remove('on'), 3500)
}

function merge(d) {
    if (d.full) {
        minutes = arr(d.minutes)
        hitches = arr(d.hitches)
    } else {
        const m = arr(d.minutes)
        const h = arr(d.hitches)

        if (m.length) minutes = minutes.filter((x) => x.t < m[0].t).concat(m)

        if (h.length) hitches = hitches.filter((x) => x.t < h[0].t).concat(h)
    }

    data = d
}

const cv = $('trace')
const g = cv.getContext('2d')

const PAD = 24
const BASE = 76
const FPS_TOP = 100
const FPS_BOTTOM = 148

function span() {
    const to = data.now
    const from = to - hours * 3600
    const w = cv.clientWidth - PAD * 2

    return { from, to, w, x: (t) => PAD + ((t - from) / (to - from)) * w }
}

function line(points, color) {
    g.strokeStyle = color
    g.beginPath()
    let last

    for (const [t, x, y] of points) {
        if (last && t - last <= 180) g.lineTo(x, y)
        else g.moveTo(x, y)
        last = t
    }

    g.stroke()
}

function drawTrace() {
    if (!data || !cv.clientWidth) return
    const dpr = window.devicePixelRatio || 1
    cv.width = cv.clientWidth * dpr
    cv.height = cv.clientHeight * dpr
    g.setTransform(dpr, 0, 0, dpr, 0, 0)
    const s = span()
    g.font = '11px "Cascadia Mono", Consolas, monospace'
    g.lineJoin = 'round'
    g.lineWidth = 1

    const step = hours === 1 ? 600 : hours === 6 ? 3600 : 14400
    const tz = new Date().getTimezoneOffset() * 60
    g.fillStyle = '#7d8284'
    g.textAlign = 'center'

    for (let t = Math.ceil((s.from - tz) / step) * step + tz; t <= s.to; t += step) {
        const x = Math.round(s.x(t)) + 0.5
        g.strokeStyle = 'rgba(232,234,235,.05)'
        g.beginPath()
        g.moveTo(x, 8)
        g.lineTo(x, 152)
        g.stroke()

        if (x > PAD + 16 && x < PAD + s.w - 16) g.fillText(clock(t), x, 168)
    }

    for (const c of arr(data.changes)) {
        if (c.t < s.from) continue
        const x = Math.round(s.x(c.t)) + 0.5
        g.strokeStyle = '#8b9092'
        g.setLineDash([2, 3])
        g.beginPath()
        g.moveTo(x, 12)
        g.lineTo(x, 152)
        g.stroke()
        g.setLineDash([])
        g.fillStyle = '#8b9092'
        g.beginPath()
        g.moveTo(x - 4, 6)
        g.lineTo(x + 4, 6)
        g.lineTo(x, 12)
        g.fill()
    }

    const seen = minutes.filter((m) => m.t >= s.from - 60)
    g.strokeStyle = '#a5a9ab'
    let runStart = null
    let prev = null

    const run = () => {
        if (runStart == null) return

        g.beginPath()
        g.moveTo(Math.max(s.x(runStart), PAD), BASE)
        g.lineTo(Math.min(s.x(prev + 60), PAD + s.w), BASE)
        g.stroke()
    }

    for (const m of seen) {
        if (prev != null && m.t - prev > 180) {
            run()
            runStart = null
        }

        if (runStart == null) runStart = m.t
        prev = m.t
    }

    run()

    g.strokeStyle = '#f0525a'
    g.lineWidth = 1.5
    const px = new Map()

    for (const h of hitches) {
        if (h.t < s.from) continue
        const x = Math.round(s.x(h.t))
        px.set(x, Math.max(px.get(x) || 0, h.ms))
    }

    for (const [x, ms] of px) {
        const a = Math.min(Math.log2(ms / data.hitchMs + 1) / 6, 1) * 58 + 6
        g.beginPath()
        g.moveTo(x - 3, BASE)
        g.lineTo(x - 1, BASE - a)
        g.lineTo(x + 1, BASE + a * 0.3)
        g.lineTo(x + 3, BASE)
        g.stroke()
    }

    g.lineWidth = 1

    const fps = seen.filter((m) => m.f)
    const topFps = Math.max(60, ...fps.map((m) => m.f))
    const topP = Math.max(8, ...seen.map((m) => m.p || 0)) * 2.5

    const y = (v, top) => FPS_BOTTOM - (v / top) * (FPS_BOTTOM - FPS_TOP)

    const inView = (m) => Math.min(Math.max(s.x(m.t + 30), PAD), PAD + s.w)
    line(
        seen.map((m) => [m.t, inView(m), y(m.p || 0, topP)]),
        '#5c6163',
    )

    line(
        fps.map((m) => [m.t, inView(m), y(m.f, topFps)]),
        '#d5d8d9',
    )
}

cv.addEventListener('mousemove', (e) => {
    if (!data) return
    const s = span()
    const t = s.from + ((e.offsetX - PAD) / s.w) * (s.to - s.from)

    const near = (5 / s.w) * (s.to - s.from)
    const m = minutes.find((x) => t >= x.t && t < x.t + 60)
    const rows = [clock(t)]

    for (const c of arr(data.changes)) if (Math.abs(c.t - t) < near) rows.push(c.text)
    const hs = hitches.filter((h) => Math.abs(h.t - t) < near)

    if (hs.length)
        rows.push(
            hs.length === 1
                ? `froze for ${dur(hs[0].ms)}`
                : `froze ${hs.length} times, longest ${dur(Math.max(...hs.map((h) => h.ms)))}`,
        )
    if (m) rows.push(`${m.p} players` + (m.f ? `, ${m.f} FPS` : ''))
    else if (rows.length === 1) rows.push('nothing recorded')
    const tip = $('tip')
    tip.textContent = rows.join('\n')
    tip.hidden = false
    tip.style.left = Math.min(e.offsetX + 14, cv.clientWidth - tip.offsetWidth - 8) + 'px'
})

cv.addEventListener('mouseleave', () => {
    $('tip').hidden = true
})

function table(cols, rows) {
    const head = el('tr')

    for (const c of cols) head.append(el('th', c.n ? 'n' : '', c.name))
    const body = el('tbody')

    for (const r of rows) {
        const tr = el('tr')
        r.forEach((v, i) => {
            const [text, cls] = Array.isArray(v) ? v : [v, '']
            tr.append(
                el('td', `${cols[i].n ? 'n' : ''} ${cols[i].cls || ''} ${cls}`.trim(), String(text ?? '')),
            )
        })

        body.append(tr)
    }

    return el('table', '', el('thead', '', head), body)
}

const empty = (text) => el('p', 'empty', text)

const hint = (text) => el('p', 'hint', text)

function noSample() {
    if (!data.canProfile) return 'Something is missing in server.cfg, see Problems'

    if (data.profileProblem) return `Couldn't read the last check: ${data.profileProblem}`

    return 'No check yet. The first one runs about 90 seconds after start, or press Check now'
}

const views = {
    problems() {
        const list = arr(data.problems).filter((p) => hit(p.title, p.detail, p.res))

        if (!list.length)
            return [
                empty(
                    search
                        ? 'Nothing matches'
                        : 'Nothing wrong right now. Leave it running while people play, most lag only shows up with players on',
                ),
            ]
        return list.map((p) => {
            const spike = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
            spike.setAttribute('viewBox', '0 0 12 20')
            spike.setAttribute('class', 'spike')
            spike.innerHTML =
                p.level === 'bad' ? '<path d="M0 14h3L6 2l2 16 1-4h3"/>' : '<path d="M0 12h3l3-6 2 8 1-2h3"/>'
            const text = el('div', '', el('h2', '', p.title), el('p', '', p.detail), el('p', 'fix', p.fix))

            if (p.pos) {
                const b = el('button', 'link', 'Set waypoint')
                b.onclick = () => {
                    post('waypoint', p.pos)
                    toast('Waypoint set')
                }

                text.append(b)
            }

            return el('div', `problem ${p.level}`, spike, text)
        })
    },

    scripts() {
        const out = []

        if (data.sample) {
            const rows = arr(data.sample.scripts).filter((s) => hit(s.res, s.where))
            out.push(
                hint(
                    `Server side only, from a ${data.sample.seconds} second check at ${clock(data.sample.t)}. For client scripts use resmon`,
                ),
            )

            out.push(
                table(
                    [
                        { name: 'Script' },
                        { name: 'Busiest place', cls: 'code' },
                        { name: 'Server thread', n: 1 },
                    ],
                    rows.map((s) => [
                        s.res,
                        s.where || '',
                        [s.pct.toFixed(2) + '%', s.pct >= 20 ? 'red' : s.pct >= 8 ? 'amber' : ''],
                    ]),
                ),
            )
        } else out.push(empty(noSample()))
        const spikes = arr(data.spikes).filter((s) => hit(s.res, s.file, s.event))

        if (spikes.length) {
            out.push(el('h3', '', 'Caught blocking the server'))
            out.push(
                table(
                    [
                        { name: 'When', cls: 'dim' },
                        { name: 'Script' },
                        { name: 'Where', cls: 'code' },
                        { name: 'Blocked for', n: 1 },
                    ],
                    spikes.map((s) => [
                        clock(s.t),
                        s.res || 'not a script',
                        s.file ? `${s.file}:${s.line}` : s.event || '',
                        [dur(s.ms), s.ms >= data.hitchMs ? 'red' : ''],
                    ]),
                ),
            )
        }

        const q = arr(data.queries).filter((s) => hit(s.res, s.sql))

        if (q.length) {
            out.push(el('h3', '', 'Slow database queries'))
            out.push(
                table(
                    [
                        { name: 'When', cls: 'dim' },
                        { name: 'Script' },
                        { name: 'Query', cls: 'code' },
                        { name: 'Took', n: 1 },
                    ],
                    q.map((s) => [clock(s.t), s.res, s.sql, dur(s.ms)]),
                ),
            )
        }

        return out
    },

    events() {
        if (!data.sample) return [empty(noSample())]
        const out = [
            table(
                [
                    { name: 'Event' },
                    { name: 'Sent by', cls: 'dim' },
                    { name: 'Handled by', cls: 'dim' },
                    { name: 'Per second', n: 1 },
                ],
                arr(data.sample.events)
                    .filter((e) => hit(e.name, e.from, ...arr(e.by)))
                    .map((e) => [
                        e.name,
                        e.from || 'players',
                        arr(e.by).join(', '),
                        [e.rate.toFixed(1), e.rate >= 300 ? 'red' : e.rate >= 100 ? 'amber' : ''],
                    ]),
            ),
        ]
        const bags = arr(data.sample.bags).filter((b) => hit(b.key))

        if (bags.length) {
            out.push(el('h3', '', 'State bags'))
            out.push(
                table(
                    [{ name: 'Key' }, { name: 'Per second', n: 1 }],
                    bags.map((b) => [b.key, b.rate.toFixed(1)]),
                ),
            )
        }

        return out
    },

    entities() {
        const e = data.entities

        if (!e || !e.t) return [empty('Counting starts a minute after the script starts')]

        return [
            hint(`${e.v} vehicles, ${e.d} peds and ${e.o} objects on the server at ${clock(e.t)}`),
            table(
                [
                    { name: 'Spawned by' },
                    { name: 'Most common model', cls: 'code' },
                    { name: 'Vehicles', n: 1 },
                    { name: 'Peds', n: 1 },
                    { name: 'Objects', n: 1 },
                    { name: 'Total', n: 1 },
                ],
                arr(e.owners)
                    .filter((o) => hit(o.res))
                    .map((o) => [o.res, `${o.topModel} x${o.topCount}`, o.v, o.d, o.o, o.n]),
            ),
        ]
    },

    players() {
        const list = arr(data.fps)
            .filter((p) => hit(p.name, p.id))
            .sort((a, b) => a.avg - b.avg)
        if (!list.length)
            return [empty(search ? 'Nothing matches' : 'No FPS yet, players send it every 30 seconds')]
        return [
            table(
                [
                    { name: 'Player' },
                    { name: 'ID', n: 1 },
                    { name: 'Ping', n: 1 },
                    { name: 'Lowest FPS', n: 1 },
                    { name: 'Average FPS', n: 1 },
                ],
                list.map((p) => [p.name, p.id, p.ping, p.low, [p.avg, p.avg < data.lowFps ? 'amber' : '']]),
            ),
        ]
    },

    changes() {
        const input = el('input')
        input.id = 'note'
        input.placeholder = 'Note, like "changed the traffic density"'
        input.maxLength = 60
        const add = el('button', '', 'Add note')
        const send = () => {
            if (input.value.trim()) {
                action('note', input.value)
                input.value = ''
            }
        }

        add.onclick = send
        input.onkeydown = (e) => {
            if (e.key === 'Enter') send()
        }

        const clear = el('button', 'clear', 'Clear history')
        clear.onclick = () => {
            if (clearArmed) {
                clearArmed = false
                action('clear')
                clear.textContent = 'Clear history'

                return
            }

            clearArmed = true
            clear.textContent = 'Sure? Click again'
            setTimeout(() => {
                clearArmed = false
                clear.textContent = 'Clear history'
            }, 3000)
        }

        const rows = arr(data.changes)
            .filter((c) => hit(c.text))
            .map((c) => {
                const k = c.compare || {}
                const b = k.before || {}
                const a = k.after || {}

                const pair = (x, y, cls) => (k.enough ? [`${x} → ${y}`, cls] : ['', ''])
                const color = { worse: 'red', better: 'green' }

                return [
                    clock(c.t),
                    k.enough ? c.text : `${c.text} (not enough data yet)`,
                    pair((b.rate || 0).toFixed(1), (a.rate || 0).toFixed(1), color[k.verdict] || ''),
                    b.fps && a.fps ? pair(Math.round(b.fps), Math.round(a.fps), color[k.fps] || '') : '',
                    pair(Math.round(b.players || 0), Math.round(a.players || 0), ''),
                ]
            })
        const out = [el('div', 'noteform', input, add, clear)]
        out.push(
            rows.length
                ? table(
                      [
                          { name: 'When', cls: 'dim' },
                          { name: 'What happened' },
                          { name: 'Freezes / 10 min', n: 1 },
                          { name: 'FPS', n: 1 },
                          { name: 'Players', n: 1 },
                      ],
                      rows,
                  )
                : empty(
                      search
                          ? 'Nothing matches'
                          : 'When you restart a script it shows up here, with freezes and FPS before and after',
                  ),
        )

        return out
    },
}

function draw() {
    if (!data) return
    const st = data.state
    $('state').textContent = st.text
    const bits = [`${data.players} player${data.players === 1 ? '' : 's'} online`]

    if (data.trapping) bits.push('recording until the next freeze')
    else if (data.sample) bits.push(`last check ${clock(data.sample.t)}`)
    $('sub').textContent = bits.join(', ')

    for (const b of document.querySelectorAll('#tabs button')) b.classList.toggle('on', b.dataset.tab === tab)

    for (const b of document.querySelectorAll('#range button'))
        b.classList.toggle('on', +b.dataset.h === hours)
    drawTrace()

    if (document.activeElement?.id === 'note' || String(getSelection())) return
    const view = $('view')
    const top = view.scrollTop

    view.replaceChildren(...views[tab]())
    view.scrollTop = top
}

function close() {
    $('app').hidden = true
    clearInterval(timer)
    post('close')
}

$('tabs').onclick = (e) => {
    if (e.target.dataset.tab) {
        tab = e.target.dataset.tab
        getSelection().removeAllRanges()
        $('view').scrollTop = 0
        draw()
    }
}

$('range').onclick = (e) => {
    if (e.target.dataset.h) {
        hours = +e.target.dataset.h
        draw()
    }
}

$('search').oninput = (e) => {
    search = e.target.value.trim().toLowerCase()
    draw()
}

$('close').onclick = close

$('scan').onclick = () => {
    $('scan').disabled = true
    $('scan').textContent = 'Checking'
    action('scan')
}

addEventListener('keydown', (e) => {
    if (e.key === 'Escape') close()
})

addEventListener('resize', drawTrace)

addEventListener('message', ({ data: msg }) => {
    if (msg.type === 'open') {
        merge(msg.data)
        $('app').hidden = false
        $('scan').disabled = false
        $('scan').textContent = 'Check now'
        clearInterval(timer)
        timer = setInterval(() => action('refresh'), 5000)
        draw()
    } else if (msg.type === 'data') {
        merge(msg.data)
        draw()
    } else if (msg.type === 'message') {
        $('scan').disabled = false
        $('scan').textContent = 'Check now'
        toast(msg.text)
    }
})

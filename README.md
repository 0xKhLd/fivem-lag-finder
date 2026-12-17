# lag-finder
<img width="1188" height="798" alt="image" src="https://github.com/user-attachments/assets/a5308dae-cb6b-4de4-a74b-0821b053fd35" />


a fivem resource for finding what's causing server hitches. it records server activity during freezes and reports the resource, file and line causing the issue.

## requirements

- onesync enabled
- recent fxserver artifacts (developed on build 38435)
- oxmysql (optional, for slow query detection)

no framework required. works with qb, qbx and esx.

## installation

put `lag-finder` in your resources folder and add this to your `server.cfg`:

```
add_ace resource.lag-finder command.profiler allow
add_ace resource.lag-finder command.record allow
add_ace resource.lag-finder command.save allow

ensure lag-finder
```

all three permissions are required. don't rename the resource.

## commands

| command | description |
|---|---|
| `/lagfinder` | open the menu |
| `lagfinder` | print detected issues |
| `lagfinder scan` | run a manual scan |
| `lagfinder note <text>` | add a note to the timeline |

the last three commands are for the server console.

admins with `command allow` already have access. for moderators:

```
add_ace group.mod command.lagfinder allow
```

## discord

optional, for sending detected issues to discord.

```
set lagfinder_webhook "your webhook"
```

## config

| option | description |
|---|---|
| `HitchMs` | hitch threshold (ms) |
| `BootGrace` | seconds to ignore after startup |
| `SampleEvery` | time between scans |
| `SampleLength` | scan duration |
| `TrapAfter` | hitches within 5 minutes before recording starts |
| `TrapWindow` | recording duration |
| `TrapAttempts` | recording attempts before cooldown |
| `TrapCooldown` | cooldown duration |
| `SpikeMs` | execution time threshold (ms) |
| `HistoryHours` | hours of history to keep |
| `DiscordRepeatMinutes` | cooldown between duplicate alerts |
| `Limits` | warning and critical thresholds |

## notes

- run it with players online. an empty server won't show much.
- only profiles server-side scripts.
- for client-side performance issues, check the affected resource with `resmon`.

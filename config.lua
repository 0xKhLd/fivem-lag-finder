Config = {}

Config.Command = 'lagfinder'

Config.HitchMs = 150
Config.BootGrace = 90

Config.SampleEvery = 300
Config.SampleLength = 2

Config.TrapAfter = 2
Config.TrapWindow = 10
Config.TrapAttempts = 12
Config.TrapCooldown = 60

Config.SpikeMs = 50
Config.HistoryHours = 24
Config.DiscordRepeatMinutes = 60

Config.Limits = {
    lowFps = 40,

    threadPercent  = { warn = 8, bad = 20 },
    eventsPerSec   = { warn = 100, bad = 300 },
    stateBagPerSec = { warn = 100, bad = 300 },

    printsPerMin   = { warn = 120, bad = 600 },
    errorsPer10Min = { warn = 5, bad = 50 },

    slowQueryMs    = { warn = 200, bad = 1000 },
    entitiesOwned  = { warn = 300, bad = 800 },
}

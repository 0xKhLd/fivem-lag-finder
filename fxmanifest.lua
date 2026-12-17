fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'lag-finder'
author 'flint'
description 'finds what is lagging your server'
version '1.0.0'

dependencies {
    '/onesync',
}

server_scripts {
    'config.lua',
    'server/store.lua',
    'server/profile.lua',
    'server/collect.lua',
    'server/sampler.lua',
    'server/diagnose.lua',
    'server/main.lua',
}

client_script 'client/main.lua'

ui_page 'web/index.html'

files {
    'web/index.html',
    'web/style.css',
    'web/app.js',
}

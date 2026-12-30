fx_version 'cerulean'
use_experimental_fxv2_oal 'yes'
lua54 'yes'
game 'gta5'

name 'possible_drones'
author 'Possible'
description 'Possible Drones - a camera drone players fly from a handheld controller, synced for everyone nearby'
version '1.0.0'

dependencies {
    '/onesync',
    'ox_lib',
}

shared_script '@ox_lib/init.lua'

ox_libs {
    'locale',
}

client_script 'client/init.lua'
server_script 'server/init.lua'

ui_page 'web/dist/browser/index.html'

files {
    'client/*.lua',
    'config/shared.lua',
    'bridge/client.lua',
    'locales/*.json',
    'stream/possible_drones.ytyp',
    'web/dist/browser/index.html',
    'web/dist/browser/**/*',
}

data_file 'DLC_ITYP_REQUEST' 'stream/possible_drones.ytyp'

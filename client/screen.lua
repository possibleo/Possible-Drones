local config = require 'config.shared'
local Camera = require 'client.camera'
local Keys = require 'client.keys'
local Rotation = require 'client.rotation'

local Screen = {}

local LOW_BATTERY <const> = 0.15
local LABELS <const> = {
    'ui_up', 'ui_down', 'ui_view', 'ui_light', 'ui_vision', 'ui_beacons', 'ui_hands', 'ui_home', 'ui_pack', 'ui_height',
    'ui_speed', 'ui_distance', 'ui_condition', 'ui_returning', 'ui_no_signal', 'ui_warn_zone', 'ui_warn_landing',
    'ui_warn_signal', 'ui_warn_battery', 'ui_warn_weak', 'ui_warn_low',
}

---@param action string
---@param data? any
function Screen.send(action, data)
    SendNUIMessage({ action = action, data = data })
end

---@param kind table
---@param keybinds table<string, CKeybind>
function Screen.show(kind, keybinds)
    local pad = not IsUsingKeyboard(0)
    local keys = {
        up = pad and 'RT' or Keys.getName(22),
        down = pad and 'LT' or Keys.getName(36),
    }
    local labels = {}

    for name, keybind in pairs(keybinds) do
        keys[name] = Keys.getName(keybind.hash) or config.Keys[name].key
    end

    for i = 1, #LABELS do
        labels[LABELS[i]] = locale(LABELS[i])
    end

    Screen.send('show', {
        keys = keys,
        labels = labels,
        night = kind.Night,
        thermal = kind.Thermal,
        beacons = kind.Beacons,
    })
end

---@param session Session
---@param zone string?
---@param signal number
---@param charge number
function Screen.update(session, zone, signal, charge)
    local craft, home = session.craft, session.home
    local warning = zone and 'zone' or charge <= 0.0 and 'landing' or session.forced
        or (signal < 0.35 and 'weak') or (charge < LOW_BATTERY and 'low') or nil

    Screen.send('telemetry', {
        height = craft.coords.z - home.z,
        speed = #craft.velocity,
        climb = craft.velocity.z,
        distance = #(craft.coords - GetEntityCoords(cache.ped)),
        heading = (360.0 - craft.yaw) % 360.0,
        home = -Rotation.delta(craft.yaw, math.deg(math.atan(craft.coords.x - home.x, home.y - craft.coords.y))),
        roll = craft.roll,
        tilt = session.tilt,
        battery = charge,
        signal = signal,
        health = session.health,
        zoom = config.Camera.Zoom[Camera.zoom],
        view = Camera.view,
        vision = Camera.vision,
        light = session.light,
        beacons = session.beacons,
        returning = session.mode == 'home',
        warning = warning,
        zone = zone,
    })
end

return Screen

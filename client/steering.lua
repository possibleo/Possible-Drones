local config = require 'config.shared'
local Camera = require 'client.camera'
local Flight = require 'client.flight'
local Rotation = require 'client.rotation'

local Steering = {}

local TAKEOFF_HEIGHT <const> = 1.3
local BATTERY_RESERVE <const> = 14.0 -- seconds
local NOWHERE <const> = vec3(0.0, 0.0, 0.0)

---@return boolean
function Steering.isAllowed()
    return not IsPauseMenuActive() and not IsNuiFocused()
end

---@param positive number
---@param negative number
---@return number
local function axis(positive, negative)
    return GetDisabledControlNormal(0, positive) - GetDisabledControlNormal(0, negative)
end

---@param session Session
---@param dt number
---@return vector3 wish, boolean moving
local function readSticks(session, dt)
    if session.stowed or not Steering.isAllowed() then return NOWHERE, false end

    local flight, craft = config.Flight, session.craft
    local keyboard = IsUsingKeyboard(0)
    local side, ahead = GetDisabledControlNormal(0, 30), -GetDisabledControlNormal(0, 31)
    local up = keyboard and axis(22, 36) or axis(24, 25)
    local turn = keyboard and axis(44, 38) or 0.0

    if Camera.view ~= 'pilot' then
        local pace = (keyboard and 5.5 or 95.0 * dt) * flight.MouseSensitivity / Camera.getMagnification()

        craft.yaw = (craft.yaw - GetDisabledControlNormal(0, 1) * pace) % 360.0
        session.tilt = lib.math.clamp(session.tilt - GetDisabledControlNormal(0, 2) * pace, -config.Camera.TiltDown,
            config.Camera.TiltUp)
    end

    if turn ~= 0.0 then craft.yaw = (craft.yaw + turn * flight.TurnSpeed * dt) % 360.0 end

    local size = math.sqrt(side * side + ahead * ahead)

    if size > 1.0 then side, ahead = side / size, ahead / size end

    local top = GetDisabledControlNormal(0, 21) > 0.5 and flight.BoostSpeed or flight.Speed
    local yaw = math.rad(Camera.view == 'pilot' and GetGameplayCamRot(2).z or craft.yaw)

    return vec3(
        (math.cos(yaw) * side - math.sin(yaw) * ahead) * top,
        (math.sin(yaw) * side + math.cos(yaw) * ahead) * top,
        up * flight.ClimbSpeed
    ), size > 0.1 or math.abs(up) > 0.1
end

---@param session Session
---@param dt number
---@return vector3 wish
local function flyHome(session, dt)
    local flight, craft, home = config.Flight, session.craft, session.home
    local across, distance = Flight.towards(craft, home, flight.Speed)

    if distance < 0.35 then
        local delta = Rotation.delta(craft.yaw, session.homeYaw)
        local most = flight.TurnSpeed * dt

        craft.yaw = (craft.yaw + lib.math.clamp(delta, -most, most)) % 360.0

        return vec3(across.x, across.y, -flight.ClimbSpeed)
    end

    local cruise = distance < 12.0 and home.z + math.min(2.0 + distance * 0.3, 4.0)
        or math.max(home.z + flight.ReturnHeight, session.cruise or 0.0)
    local climb = lib.math.clamp((cruise - craft.coords.z) * 1.2, -flight.ClimbSpeed, flight.ClimbSpeed)

    Flight.turnTo(craft, home, dt)

    if craft.coords.z < cruise - 2.0 and distance >= 12.0 then
        if craft.velocity.z > 0.4 or not session.climbingSince then
            session.climbingSince = craft.time

            return vec3(0.0, 0.0, climb)
        end

        if craft.time - session.climbingSince < 1.5 then return vec3(0.0, 0.0, climb) end
    end

    if #across > 4.0 and #craft.velocity.xy < 1.0 then
        session.blockedFor = (session.blockedFor or 0.0) + dt

        if session.blockedFor > 1.0 then
            session.cruise = craft.coords.z + 8.0
            session.climbingSince = nil
            session.blockedFor = 0.0
        end
    else
        session.blockedFor = 0.0
    end

    return vec3(across.x, across.y, climb)
end

---@param session Session
---@param forced? 'signal' | 'battery'
function Steering.startHome(session, forced)
    session.mode = 'home'
    session.forced = forced
    session.cruise = nil
    session.climbingSince = nil
    session.released = false
end

---@param session Session
---@param dt number
---@param signal number
---@param charge number
---@return vector3 wish
function Steering.steer(session, dt, signal, charge)
    local craft = session.craft

    if session.mode == 'takeoff' then
        if craft.throttle < 0.2 then
            craft.throttle += dt * 0.25

            return NOWHERE
        end

        if craft.coords.z < session.home.z + TAKEOFF_HEIGHT and craft.time < 6.0 then return vec3(0.0, 0.0, 1.5) end

        session.mode = 'manual'
    end

    local wish, moving = readSticks(session, dt)

    if charge <= 0.0 then return vec3(wish.x * 0.4, wish.y * 0.4, -2.5) end

    if session.mode == 'manual' then
        if signal <= 0.0 then
            Steering.startHome(session, 'signal')
        elseif charge * session.batteryTime < #(craft.coords - session.home) / config.Flight.Speed * 1.3 + BATTERY_RESERVE then
            Steering.startHome(session, 'battery')
        end
    elseif session.forced == 'signal' then
        if signal > 0.35 and not session.stowed then session.mode, session.forced = 'manual', nil end
    elseif not moving then
        session.released = true
    elseif session.released then
        if session.forced == 'battery' then return wish end

        session.mode = 'manual'
    end

    if session.mode == 'home' then return flyHome(session, dt) end

    local ceiling = session.home.z + config.Flight.MaxAltitude

    if craft.coords.z > ceiling - 3.0 then
        wish = vec3(wish.x, wish.y, math.min(wish.z, (ceiling - craft.coords.z) * 2.0))
    end

    return wish
end

return Steering

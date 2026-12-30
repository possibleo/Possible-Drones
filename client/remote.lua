local Rig = require 'client.rig'
local Rotation = require 'client.rotation'
local Wreck = require 'client.wreck'

local Remote = {}

---@class Snapshot
---@field at number the pilot's clock
---@field coords vector3
---@field rotation vector3
---@field tilt number
---@field throttle number

---@class RemoteDrone
---@field rig? Rig nil while its models load
---@field snapshots Snapshot[] oldest first
---@field clock number how far the pilot's clock is from ours
---@field velocity vector3
---@field flags number

---@type table<number, RemoteDrone>
local drones = {}

local DELAY <const> = 170            -- ms behind the pilot
local KEEP <const> = 12
local LIGHT <const>, BEACONS <const> = 1, 4

local running = false

---@param a Snapshot
---@param b Snapshot
---@param t number
---@return vector3 coords, vector3 rotation, number tilt, number throttle
local function blend(a, b, t)
    local ra, rb = a.rotation, b.rotation

    return a.coords + (b.coords - a.coords) * t,
        vec3(
            ra.x + Rotation.delta(ra.x, rb.x) * t,
            ra.y + Rotation.delta(ra.y, rb.y) * t,
            ra.z + Rotation.delta(ra.z, rb.z) * t
        ),
        a.tilt + (b.tilt - a.tilt) * t,
        a.throttle + (b.throttle - a.throttle) * t
end

---@param drone RemoteDrone
local function sample(drone)
    local list = drone.snapshots
    local at = GetGameTimer() + drone.clock - DELAY

    while #list > 2 and list[2].at <= at do
        table.remove(list, 1)
    end

    local a, b = list[1], list[2]

    if not b or at <= a.at then return blend(a, a, 0.0) end

    return blend(a, b, math.min((at - a.at) / math.max(1, b.at - a.at), 1.0))
end

---@param pilotId number
---@param drone RemoteDrone
local function checkHit(pilotId, drone)
    local body = drone.rig.body

    if not HasEntityBeenDamagedByEntity(body, cache.ped, true) then return end

    ClearEntityLastDamageEntity(body)
    TriggerServerEvent('possible_drones:hit', pilotId)
end

local function run()
    if running then return end

    running = true

    CreateThread(function()
        while next(drones) do
            local dt = GetFrameTime()

            for pilotId, drone in pairs(drones) do
                if drone.rig then
                    local coords, rotation, tilt, throttle = sample(drone)

                    if dt > 0 then drone.velocity = (coords - drone.rig.coords) / dt end

                    drone.rig:update(coords, rotation, tilt, throttle, dt)

                    if drone.flags & LIGHT ~= 0 then drone.rig:drawLight() end

                    drone.rig:updateBeacons(drone.flags & BEACONS ~= 0)

                    checkHit(pilotId, drone)
                end
            end

            Wait(0)
        end

        running = false
    end)
end

RegisterNetEvent('possible_drones:add', function(pilotId, kind, x, y, z, pitch, roll, yaw, tilt, throttle, flags)
    if drones[pilotId] then return end

    local coords, rotation = vec3(x, y, z), vec3(pitch, roll, yaw)
    local drone = {
        snapshots = { { at = 0, coords = coords, rotation = rotation, tilt = tilt, throttle = throttle } },
        clock = 0,
        velocity = vec3(0.0, 0.0, 0.0),
        flags = flags,
        fresh = true,
    }

    drones[pilotId] = drone

    local rig = Rig.new(coords, rotation, kind)

    if drones[pilotId] ~= drone then return rig:delete() end

    drone.rig = rig
    run()
end)

RegisterNetEvent('possible_drones:move', function(pilotId, sentAt, x, y, z, pitch, roll, yaw, tilt, throttle, flags)
    local drone = drones[pilotId]

    if not drone then return end

    local list = drone.snapshots
    local clock = sentAt - GetGameTimer()

    -- The fastest packets give the closest clock offset
    if drone.fresh or clock > drone.clock then
        drone.clock = clock
    else
        drone.clock += (clock - drone.clock) * 0.02
    end

    if drone.fresh then
        drone.fresh = nil
        list[1].at = sentAt - 80
    elseif sentAt <= list[#list].at then
        return
    end

    -- Nothing is sent while hovering, so hold the last position until just before this one
    local last = list[#list]

    if sentAt - last.at > 400 then
        list[#list + 1] = {
            at = sentAt - 90,
            coords = last.coords,
            rotation = last.rotation,
            tilt = last.tilt,
            throttle = last.throttle,
        }
    end

    list[#list + 1] = {
        at = sentAt,
        coords = vec3(x, y, z),
        rotation = vec3(pitch, roll, yaw),
        tilt = tilt,
        throttle = throttle,
    }
    drone.flags = flags

    if #list > KEEP then table.remove(list, 1) end
end)

---@param pilotId number
---@return RemoteDrone?
local function take(pilotId)
    local drone = drones[pilotId]

    drones[pilotId] = nil

    return drone
end

RegisterNetEvent('possible_drones:remove', function(pilotId)
    local drone = take(pilotId)

    if drone and drone.rig then drone.rig:delete() end
end)

RegisterNetEvent('possible_drones:destroy', function(pilotId)
    local drone = take(pilotId)

    if drone and drone.rig then Wreck.run(drone.rig, drone.velocity) end
end)

function Remote.clear()
    for _, drone in pairs(drones) do
        if drone.rig then drone.rig:delete() end
    end

    table.wipe(drones)
end

return Remote

local config = require 'config.server'
local shared = require 'config.shared'
local Bridge = require 'bridge.server'

local Drones = {}

---@class Drone
---@field coords vector3
---@field home vector3
---@field stillSince number when it last moved
---@field rotation vector3 pitch, roll, yaw
---@field tilt number camera tilt
---@field throttle number 0-1, rotor speed
---@field type string key of Drones in config/shared.lua
---@field item string | false
---@field flags number bit 1 = light on, bit 2 = landed, bit 3 = beacons on
---@field health number
---@field battery number 0-1 when it took off
---@field launchedAt number
---@field movedAt number
---@field budget number metres it may still move
---@field messages number moves it may still send
---@field countedAt number
---@field sentAt integer the pilot's clock at the last move
---@field viewers table<number, true>
---@field batteryKey string
---@field bucket number

---@type table<number, Drone>
local drones = {}
local droneCount = 0

---@type table<string, { charge: number, at: number }>
local batteries = {}

---@type table<number, number> when a player may launch again
local cooldowns = {}

---@type table<number, number> when a shooter's next hit counts
local nextHit = {}

local STATE_KEY <const> = 'possible_drones:pilot'
local LAUNCH_REACH <const> = 4.0
local PACK_REACH <const> = 8.0
local RANGE_SLACK <const> = 60.0
local SPEED_SLACK <const> = 1.4
local MAX_BUDGET <const> = 60.0
local MOVE_GAP <const> = 50
local MOVE_BURST <const> = 10
local MAX_CLOCK <const> = 1 << 40
local ZONE_SLACK <const> = 15.0
local MIN_HIT_GAP <const> = 70
local BATTERY_GRACE <const> = 45000
local ITEM_CHECK <const> = 5000
local HIT_RANGE <const> = 500.0
local LANDED <const> = 2
local GRACE_SECONDS <const> = 20

local topSpeed = math.max(shared.Flight.BoostSpeed, shared.Flight.Speed) + shared.Flight.ClimbSpeed

---@param ... any
---@return boolean
local function areNumbers(...)
    for i = 1, select('#', ...) do
        local n = select(i, ...)

        if type(n) ~= 'number' or n ~= n or n < -20000 or n > 20000 then return false end
    end

    return true
end

---@param key string
---@return number charge 0-1
local function getCharge(key)
    local battery = batteries[key]

    if not battery then return 1.0 end

    local charged = (GetGameTimer() - battery.at) / 1000 / config.ChargeTime

    return math.min(1.0, battery.charge + charged)
end

---@param drone Drone
---@return number charge 0-1
local function getRemaining(drone)
    return math.max(0.0, drone.battery - (GetGameTimer() - drone.launchedAt) / 1000 / config.BatteryTime)
end

---@param drone Drone
---@return number[]
local function getViewers(drone)
    local list = {}

    for playerId in pairs(drone.viewers) do
        list[#list + 1] = playerId
    end

    return list
end

---@param coords vector3
---@return boolean
---@param slack? number metres inside the edge that still count as outside
local function isNoFly(coords, slack)
    for i = 1, #shared.NoFlyZones do
        local zone = shared.NoFlyZones[i]

        if #(coords.xy - zone.coords.xy) < zone.radius - (slack or 0.0) then return true end
    end

    return false
end

---@param pilotId number
---@param event 'remove' | 'destroy'
---@param cause? string
local function takeDown(pilotId, event, cause)
    local drone = drones[pilotId]

    if not drone then return end

    drones[pilotId] = nil
    droneCount -= 1
    batteries[drone.batteryKey] = { charge = getRemaining(drone), at = GetGameTimer() }
    cooldowns[pilotId] = GetGameTimer() + config.LaunchCooldown * 1000

    local viewers = getViewers(drone)

    if #viewers > 0 then
        lib.triggerClientEvent(('possible_drones:%s'):format(event), viewers, pilotId, cause)
    end

    if DoesPlayerExist(pilotId --[[@as string]]) then
        Player(pilotId).state:set(STATE_KEY, nil, true)
    end
end

---@param playerId number
---@return vector3 body, vector3? eye
local function getViewpoints(playerId)
    return GetEntityCoords(GetPlayerPed(playerId)), drones[playerId]?.coords
end

---@param pilotId number
---@param drone Drone
---@param players { id: number, body: vector3, eye?: vector3, bucket: number }[]
local function updateViewers(pilotId, drone, players)
    local entered, left = {}, {}
    local seen = {}

    for i = 1, #players do
        local player = players[i]

        if player.id ~= pilotId and player.bucket == drone.bucket then
            local reach = config.ViewDistance + (drone.viewers[player.id] and 20.0 or 0.0)
            local near = #(player.body - drone.coords) < reach or (player.eye and #(player.eye - drone.coords) < reach)

            if near then
                seen[player.id] = true

                if not drone.viewers[player.id] then entered[#entered + 1] = player.id end
            end
        end
    end

    for playerId in pairs(drone.viewers) do
        if not seen[playerId] then left[#left + 1] = playerId end
    end

    drone.viewers = seen

    if #entered > 0 then
        local c, r = drone.coords, drone.rotation

        lib.triggerClientEvent('possible_drones:add', entered, pilotId, drone.type, c.x, c.y, c.z, r.x, r.y, r.z,
            drone.tilt, drone.throttle, drone.flags)
    end

    if #left > 0 then
        lib.triggerClientEvent('possible_drones:remove', left, pilotId)
    end
end

---@param pilotId number
---@param event 'remove' | 'destroy'
---@param cause string
local function recall(pilotId, event, cause)
    takeDown(pilotId, event, cause)
    TriggerClientEvent('possible_drones:lost', pilotId, cause)
end

---@param pilotId number
---@param drone Drone
---@param now number
---@param checkItem boolean
local function checkPilot(pilotId, drone, now, checkItem)
    if GetPlayerRoutingBucket(pilotId --[[@as string]]) ~= drone.bucket then return recall(pilotId, 'remove', 'abandoned') end
    if checkItem and not Bridge.hasItem(pilotId, drone.item) then return recall(pilotId, 'destroy', 'gone') end

    if drone.flags & LANDED ~= 0 then
        if now - drone.stillSince > config.PickupTime * 1000 then recall(pilotId, 'remove', 'abandoned') end
    elseif now - drone.launchedAt > drone.battery * config.BatteryTime * 1000 + BATTERY_GRACE then
        recall(pilotId, 'destroy', 'battery')
    end
end

local watching = false

local function watch()
    if watching then return end

    watching = true

    CreateThread(function()
        local graceAt, itemAt = 0, 0

        while droneCount > 0 do
            local now = GetGameTimer()
            local players = {}

            for _, id in ipairs(GetPlayers()) do
                local playerId = tonumber(id) --[[@as number]]
                local body, eye = getViewpoints(playerId)

                players[#players + 1] = { id = playerId, body = body, eye = eye, bucket = GetPlayerRoutingBucket(id) }
            end

            local checkItem = now > itemAt

            if checkItem then itemAt = now + ITEM_CHECK end

            for pilotId, drone in pairs(drones) do
                updateViewers(pilotId, drone, players)
                checkPilot(pilotId, drone, now, checkItem)
            end

            if now > graceAt then
                graceAt = now + GRACE_SECONDS * 500

                for pilotId in pairs(drones) do
                    Bridge.allowDroneCamera(pilotId, GRACE_SECONDS)
                end
            end

            Wait(700)
        end

        watching = false
    end)
end

---@param playerId number
---@param wanted? string an item or a type, when a particular one was asked for
---@return { Type: string, Item: string | false, Jobs: string[] | false }? entry, string? reason
local function pickDrone(playerId, wanted)
    local reason = 'error_item'

    for i = 1, #config.Drones do
        local entry = config.Drones[i]

        if (not wanted or wanted == entry.Item or wanted == entry.Type) and Bridge.hasItem(playerId, entry.Item) then
            if Bridge.hasAllowedJob(playerId, entry.Jobs) then return entry end

            reason = 'error_job'
        end
    end

    return nil, reason
end

---@param playerId number
---@param wanted? string
---@return boolean ok, string | number reason or battery charge
function Drones.launch(playerId, x, y, z, heading, wanted)
    if not areNumbers(x, y, z, heading) then return false, 'error_place' end
    if drones[playerId] then return false, 'error_flying' end
    if config.MaxDrones and droneCount >= config.MaxDrones then return false, 'error_airspace' end
    if (cooldowns[playerId] or 0) > GetGameTimer() then return false, 'error_cooldown' end

    local ped = GetPlayerPed(playerId)
    local coords = vec3(x, y, z)

    if ped == 0 or GetEntityHealth(ped) <= 0 or GetVehiclePedIsIn(ped, false) ~= 0 then return false, 'error_place' end
    if Bridge.isIncapacitated(playerId) then return false, 'error_hands' end
    if #(GetEntityCoords(ped) - coords) > LAUNCH_REACH then return false, 'error_place' end
    if isNoFly(coords) then return false, 'error_zone' end

    local entry, reason = pickDrone(playerId, type(wanted) == 'string' and wanted or nil)

    if not entry then return false, reason end

    local batteryKey = ('%s:%s'):format(Bridge.getIdentifier(playerId), entry.Type)
    local charge = getCharge(batteryKey)

    if charge < 0.1 then return false, 'error_battery' end

    local now = GetGameTimer()

    drones[playerId] = {
        type = entry.Type,
        item = entry.Item,
        coords = coords,
        home = coords,
        stillSince = now,
        rotation = vec3(0.0, 0.0, heading),
        tilt = 0.0,
        throttle = 0.0,
        flags = 2,
        health = 100,
        battery = charge,
        launchedAt = now,
        movedAt = now,
        budget = MAX_BUDGET,
        messages = MOVE_BURST,
        countedAt = now,
        sentAt = 0,
        viewers = {},
        batteryKey = batteryKey,
        bucket = GetPlayerRoutingBucket(playerId --[[@as string]]),
    }
    droneCount += 1

    Bridge.allowDroneCamera(playerId, GRACE_SECONDS)
    Player(playerId).state:set(STATE_KEY, true, true)
    watch()

    return true, charge, config.BatteryTime, entry.Type
end

---@param playerId number
function Drones.move(playerId, sentAt, x, y, z, pitch, roll, yaw, tilt, throttle, flags)
    local drone = drones[playerId]

    if not drone or not areNumbers(x, y, z, pitch, roll, yaw, tilt, throttle, flags) then return end
    if math.type(sentAt) ~= 'integer' or math.type(flags) ~= 'integer' then return end
    if sentAt <= drone.sentAt or sentAt > MAX_CLOCK then return end

    local now = GetGameTimer()

    -- Rate limit: every move is relayed to all viewers
    drone.messages = math.min(MOVE_BURST, drone.messages + (now - drone.countedAt) / MOVE_GAP)
    drone.countedAt = now

    if drone.messages < 1 then return end

    drone.messages -= 1

    local gap = now - drone.movedAt

    drone.movedAt = now
    drone.budget = math.min(MAX_BUDGET, drone.budget + gap / 1000 * topSpeed * SPEED_SLACK)

    local coords = vec3(x, y, z)
    local moved = #(coords - drone.coords)

    if moved > drone.budget or isNoFly(coords, ZONE_SLACK) then return end

    local pilot = GetEntityCoords(GetPlayerPed(playerId))

    -- Out of range, only moves towards the pilot or home are accepted
    if #(coords - pilot) > shared.Range + RANGE_SLACK
        and #(coords.xy - pilot.xy) > #(drone.coords.xy - pilot.xy) + 1.0
        and #(coords.xy - drone.home.xy) > #(drone.coords.xy - drone.home.xy) + 1.0 then
        return
    end

    if moved > 0.3 then drone.stillSince = now end

    drone.budget -= moved
    drone.sentAt = sentAt
    drone.coords = coords
    drone.rotation = vec3(pitch, roll, yaw)
    drone.tilt = tilt
    drone.throttle = lib.math.clamp(throttle, 0.0, 1.0)
    drone.flags = flags & 7

    local viewers = getViewers(drone)

    if #viewers == 0 then return end

    lib.triggerClientEvent('possible_drones:move', viewers, playerId, sentAt, x, y, z, pitch, roll, yaw, tilt,
        drone.throttle, drone.flags)
end

---@param playerId number
function Drones.pack(playerId)
    local drone = drones[playerId]

    if not drone then return end

    local near = #(drone.coords - GetEntityCoords(GetPlayerPed(playerId))) < PACK_REACH

    takeDown(playerId, near and 'remove' or 'destroy', 'lost')
end

local REPORTED_CAUSES <const> = { crash = true, water = true }

---@param playerId number
---@param cause string
function Drones.reportDestroyed(playerId, cause)
    Drones.destroy(playerId, REPORTED_CAUSES[cause] and cause or 'crash')
end

---@param playerId number
---@param cause string
---@return boolean destroyed
function Drones.destroy(playerId, cause)
    local drone = drones[playerId]

    if not drone then return false end

    takeDown(playerId, 'destroy', cause)

    if config.LoseItemOnDestroy then
        Bridge.removeItem(playerId, drone.item)
        batteries[drone.batteryKey] = nil
    end

    TriggerClientEvent('possible_drones:lost', playerId, cause)
    TriggerEvent('possible_drones:destroyedDrone', playerId, cause)

    return true
end

---@param playerId number
---@param pilotId number
function Drones.hit(playerId, pilotId)
    local drone = type(pilotId) == 'number' and drones[pilotId]

    if not drone or not drone.viewers[playerId] then return end

    local now = GetGameTimer()

    if (nextHit[playerId] or 0) > now then return end

    local ped = GetPlayerPed(playerId)

    if ped == 0 or GetEntityHealth(ped) <= 0 or #(GetEntityCoords(ped) - drone.coords) > HIT_RANGE then return end
    if GetVehiclePedIsIn(ped, false) == 0 and GetSelectedPedWeapon(ped) == `WEAPON_UNARMED` then return end

    nextHit[playerId] = now + MIN_HIT_GAP
    drone.health -= config.BulletDamage

    if drone.health <= 0 then
        Drones.destroy(pilotId, 'shot')
    else
        TriggerClientEvent('possible_drones:damaged', pilotId, drone.health)
    end
end

---@param playerId number
---@return vector3?
function Drones.getCoords(playerId)
    return drones[playerId]?.coords
end

---@param playerId number
function Drones.forget(playerId)
    takeDown(playerId, 'destroy', 'lost')

    cooldowns[playerId] = nil
    nextHit[playerId] = nil

    for _, drone in pairs(drones) do
        drone.viewers[playerId] = nil
    end
end

function Drones.clear()
    for pilotId in pairs(drones) do
        Player(pilotId).state:set(STATE_KEY, nil, true)
    end
end

return Drones

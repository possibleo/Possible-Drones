local config = require 'config.shared'
local Bridge = require 'bridge.client'
local Camera = require 'client.camera'
local Controller = require 'client.controller'
local Flight = require 'client.flight'
local Keys = require 'client.keys'
local Rig = require 'client.rig'
local Screen = require 'client.screen'
local Steering = require 'client.steering'
local Wreck = require 'client.wreck'

local Pilot = {}

---@class Session
---@field rig Rig
---@field craft Craft
---@field home vector3
---@field homeYaw number
---@field tilt number
---@field light boolean
---@field beacons boolean
---@field charge number battery when it took off, 0-1
---@field batteryTime number seconds on a full battery
---@field startedAt number
---@field health number
---@field mode 'takeoff' | 'manual' | 'home'
---@field forced? 'signal' | 'battery' why it returned on its own
---@field released? boolean sticks released since the return started
---@field stowed boolean controller put away
---@field parked boolean landed, waiting to be picked up
---@field hurt boolean
---@field ped number
---@field stand vector3 where the pilot stands
---@field view DroneView
---@field raisedAt? number set until the view moves to the drone
---@field ending? 'pack' | 'lost' | 'abandoned'
---@field cause? string

---@type Session?
local session
local busy = false
local frozen = false

---@type string? set when the server ends the flight during launch
local endedEarly

---@type table<string, CKeybind>
local keybinds = {}

local SEND_EVERY <const> = 80
local SEND_IDLE <const> = 1000
local HUD_EVERY <const> = 50
local PACK_REACH <const> = 3.0
local STAND_REACH <const> = 3.0
local FREEZE_FROM <const> = 50.0
local RAISE_TIME <const> = 700
local LIGHT <const>, LANDED <const>, BEACONS <const> = 1, 2, 4
local POSE <const> = Controller.POSE
local PLACE <const> = { dict = 'pickup_object', clip = 'putdown_low' }
local ALLOWED <const> = { 199, 200, 245, 246, 249 } -- pause, chat, push to talk

---@return boolean
function Pilot.isFlying()
    return session ~= nil
end

---@return vector3?
function Pilot.getCoords()
    return session and session.craft.coords
end

---@return boolean
local function canStand()
    local ped = cache.ped

    return not cache.vehicle and not IsEntityDead(ped) and IsPedOnFoot(ped) and not IsPedSwimming(ped)
        and not IsPedFalling(ped) and not IsPedRagdoll(ped) and not IsPedClimbing(ped) and not IsPedCuffed(ped)
        and not IsEntityAttached(ped)
end

---@return boolean
local function isInReach()
    return #(session.craft.coords - GetEntityCoords(cache.ped)) < PACK_REACH
end

---@return vector3?
local function findSpot()
    local ped = cache.ped
    local chest = GetEntityCoords(ped) + vec3(0.0, 0.0, 0.2)
    local over = GetOffsetFromEntityInWorldCoords(ped, 0.0, 1.05, 0.2)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(chest.x, chest.y, chest.z, over.x, over.y, over.z, 511, ped, 4)
    local _, blocked = GetShapeTestResult(ray)

    if blocked == 1 or blocked == true then return end

    ray = StartExpensiveSynchronousShapeTestLosProbe(over.x, over.y, over.z, over.x, over.y, over.z - 2.2, 1 | 16, ped, 4)

    local _, hit, at, normal = GetShapeTestResult(ray)

    if not (hit == 1 or hit == true) or normal.z < 0.75 then return end

    return at + vec3(0.0, 0.0, Rig.STANDING)
end

---@param halfway fun()
local function playPlace(halfway)
    lib.requestAnimDict(PLACE.dict)
    TaskPlayAnim(cache.ped, PLACE.dict, PLACE.clip, 5.0, -5.0, 1100, 0, 0.0, false, false, false)
    RemoveAnimDict(PLACE.dict)
    Wait(520)
    halfway()
    Wait(560)
end

local function holdController()
    lib.requestAnimDict(POSE.dict)
    TaskPlayAnim(cache.ped, POSE.dict, POSE.clip, 4.0, -4.0, -1, 49, 0.0, false, false, false)
    RemoveAnimDict(POSE.dict)
end

---@param state boolean
local function setFrozen(state)
    if frozen == state then return end

    frozen = state

    if state then return FreezeEntityPosition(cache.ped, true) end

    CreateThread(function()
        local waitUntil = GetGameTimer() + 4000

        -- Collision around the ped may be unloaded while the focus is on the drone
        while not HasCollisionLoadedAroundEntity(cache.ped) and GetGameTimer() < waitUntil do
            Wait(50)
        end

        if not frozen then FreezeEntityPosition(cache.ped, false) end
    end)
end

local function leaveScreen()
    Camera.stop()
    ClearFocus()
    Screen.send('hide')
    Bridge.setHudHidden(false)
    Bridge.setHandsBusy(false)
    StopAnimTask(cache.ped, POSE.dict, POSE.clip, -4.0)
    setFrozen(false)
end

---@param sendHome boolean
local function putAway(sendHome)
    if session.stowed then return end

    if not session.raisedAt then session.view = Camera.view end

    session.raisedAt = nil
    session.stowed = true
    session.hurt = false
    leaveScreen()
    session.rig:setVisible(true)

    if sendHome and session.mode ~= 'home' and not session.parked then Steering.startHome(session) end
end

---@return boolean
local function takeOut()
    if not canStand() or Bridge.isIncapacitated() then return false end

    session.stowed = false
    session.hurt = false
    session.ped = cache.ped
    session.stand = GetEntityCoords(cache.ped)

    local spot = #(session.home - session.stand) > PACK_REACH and findSpot()

    if spot then session.home, session.homeYaw = spot, GetEntityHeading(cache.ped) end

    Bridge.holsterWeapon()
    Bridge.setHandsBusy(true)
    Bridge.setHudHidden(true)
    holdController()
    session.raisedAt = GetGameTimer()

    return true
end

local function enterScreen()
    local launching = session.mode == 'takeoff'

    if launching and config.Camera.WatchTakeoff or GetGameTimer() - session.raisedAt < RAISE_TIME then return end

    session.raisedAt = nil
    Screen.show(session.rig.kind, keybinds)
    Camera.endShot(session.view, session.rig)
    PlaySoundFrontend(-1, 'HUD_Startup', 'DLC_BTL_Drone_Sounds', true)
end

---@return boolean
local function isInterrupted()
    return session.hurt or cache.ped ~= session.ped or not canStand()
        or #(GetEntityCoords(cache.ped) - session.stand) > STAND_REACH
end

---@return number charge 0-1
local function getCharge()
    return math.max(0.0, session.charge - (GetGameTimer() - session.startedAt) / 1000 / session.batteryTime)
end

---@return number signal 1 near the pilot, falling to 0 over the last third of the range
local function getSignal()
    local distance = #(session.craft.coords - GetEntityCoords(cache.ped))

    return lib.math.clamp((1.0 - distance / config.Range) * 3.0, 0.0, 1.0)
end

local function takeImpact()
    local craft = session.craft

    if craft.underwater then
        session.ending, session.cause = 'lost', 'water'

        return
    end

    if craft.impact < config.Crash.Bump then return end

    session.health -= (craft.impact - config.Crash.Bump) * config.Crash.DamagePerMs

    if not session.stowed then
        ShakeCam(GetRenderingCam(), 'SMALL_EXPLOSION_SHAKE', math.min(craft.impact * 0.006, 0.1))
        Screen.send('impact', craft.impact)
    end

    if session.health <= 0 then session.ending, session.cause = 'lost', 'crash' end
end

local function updateFocus()
    local craft = session.craft

    if session.stowed or Camera.view == 'pilot' then
        if not session.stowed then ClearFocus() end

        RequestCollisionAtCoord(craft.coords.x, craft.coords.y, craft.coords.z)
        setFrozen(false)

        return
    end

    SetFocusPosAndVel(craft.coords.x, craft.coords.y, craft.coords.z, craft.velocity.x, craft.velocity.y, craft.velocity.z)

    -- The ground under the ped unloads when the focus is far away
    setFrozen(#(craft.coords - session.stand) > FREEZE_FROM)
end

---@param coords vector3
---@param rotation vector3
local function sendMove(coords, rotation)
    local craft = session.craft
    local flags = (session.light and LIGHT or 0) | (craft.landed and LANDED or 0) | (session.beacons and BEACONS or 0)

    TriggerServerEvent('possible_drones:move', GetGameTimer(), coords.x, coords.y, coords.z, rotation.x, rotation.y,
        rotation.z, session.tilt, craft.throttle, flags)
end

local function setControls()
    DisableAllControlActions(0)

    for i = 1, #ALLOWED do
        EnableControlAction(0, ALLOWED[i], true)
    end

    if Camera.view ~= 'pilot' then return end

    EnableControlAction(0, 1, true)
    EnableControlAction(0, 2, true)
end

local function readZoom()
    if Camera.view ~= 'fpv' or not Steering.isAllowed() then return end

    local step = (IsDisabledControlJustPressed(0, 241) and 1 or 0) - (IsDisabledControlJustPressed(0, 242) and 1 or 0)

    if step ~= 0 and Camera.stepZoom(step) then
        PlaySoundFrontend(-1, 'HUD_Zoom_Change', 'DLC_BTL_Drone_Sounds', true)
    end
end

local function park()
    if not session.stowed and isInReach() then
        session.ending = 'pack'

        return
    end

    session.parked = true
    putAway(false)
    Bridge.notify(locale('parked'), 'inform')
end

---@param dt number
---@param charge number
---@return string? zone, number signal
local function step(dt, charge)
    local craft, signal = session.craft, getSignal()

    if session.parked then
        craft.throttle = math.max(0.0, craft.throttle - dt * 0.3)
        craft.velocity = vec3(0.0, 0.0, 0.0)

        return nil, signal
    end

    if session.mode == 'takeoff' and GetGameTimer() - (session.raisedAt or 0) < RAISE_TIME then return nil, signal end

    local forced = session.forced
    local zone = Flight.step(craft, Steering.steer(session, dt, signal, charge), dt, session.rig.body)

    if session.stowed and session.forced and session.forced ~= forced then
        Bridge.notify(locale(('ui_warn_%s'):format(session.forced)), 'warning')
    end

    -- The ground may not be loaded if the pilot is far away
    if session.mode == 'home' and craft.coords.z < session.home.z and #(craft.coords.xy - session.home.xy) < 1.0 then
        craft.coords = vec3(craft.coords.x, craft.coords.y, session.home.z)
        craft.ground, craft.landed = Rig.STANDING, true
    end

    takeImpact()

    if craft.landed and not session.ending and (charge <= 0.0 or (session.mode == 'home' and craft.ground < 0.2)) then
        park()
    end

    return zone, signal
end

local function fly()
    local sentAt, hudAt, slowAt, poseAt = 0, 0, 0, 0
    local lastSent

    while session and not session.ending do
        local dt = math.min(GetFrameTime(), 0.05)
        local now = GetGameTimer()
        local craft, rig = session.craft, session.rig

        if not session.stowed then
            setControls()
            readZoom()

            if session.raisedAt then enterScreen() end
        end

        local charge = getCharge()
        local zone, signal = step(dt, charge)
        local coords, rotation = Flight.getPose(craft)

        rig:update(coords, rotation, session.tilt, craft.throttle, dt)
        rig:updateBeacons(session.beacons)
        Camera.update(coords, rotation, session.tilt, dt, rig)

        if session.light then rig:drawLight() end

        if not session.stowed and isInterrupted() then
            putAway(true)
            Bridge.notify(locale('hands_forced'), 'warning')
        end

        if now - slowAt > 250 then
            slowAt = now
            updateFocus()

            if not session.stowed and Bridge.isIncapacitated() then putAway(true) end
        end

        if not session.stowed then
            if now - poseAt > 1000 then
                poseAt = now

                if not IsEntityPlayingAnim(cache.ped, POSE.dict, POSE.clip, 3) then holdController() end
            end

            if not session.raisedAt and now - hudAt > HUD_EVERY then
                hudAt = now
                Screen.update(session, zone, signal, charge)
            end
        end

        local state = ('%.2f %.2f %.2f %.0f %.0f %.1f %s %s'):format(craft.coords.x, craft.coords.y, craft.coords.z,
            craft.yaw, session.tilt, craft.throttle, session.light, session.beacons)

        if now - sentAt > SEND_IDLE or (now - sentAt > SEND_EVERY and state ~= lastSent) then
            sentAt, lastSent = now, state
            sendMove(coords, rotation)
        end

        Wait(0)
    end
end

---@param ended Session
local function finish(ended)
    if ended.ending == 'pack' then
        if not ended.stowed then leaveScreen() end

        playPlace(function()
            TriggerServerEvent('possible_drones:pack')
            ended.rig:delete()
        end)

        return
    end

    if ended.ending == 'abandoned' then
        ended.rig:delete()
    else
        CreateThread(function()
            Wreck.run(ended.rig, ended.craft.velocity)
        end)
    end

    if ended.cause then TriggerServerEvent('possible_drones:destroyed', ended.cause) end

    if ended.stowed then return end

    if Camera.view ~= 'pilot' and ended.ending == 'lost' then
        Screen.send('dead')
        Wait(900)
    end

    leaveScreen()
end

---@param spot vector3
---@param charge number
---@param batteryTime number
---@param kind string
local function begin(spot, charge, batteryTime, kind)
    local yaw = GetEntityHeading(cache.ped)
    local rig

    if config.Camera.WatchTakeoff then Camera.startShot(spot) end

    playPlace(function()
        rig = Rig.new(spot, vec3(0.0, 0.0, yaw), kind)
    end)

    session = {
        rig = rig,
        craft = Flight.new(spot, yaw),
        home = spot,
        homeYaw = yaw,
        tilt = 0.0,
        light = false,
        beacons = false,
        charge = charge,
        batteryTime = batteryTime,
        startedAt = GetGameTimer(),
        health = 100,
        mode = 'takeoff',
        view = config.Camera.StartView,
        stowed = true,
        parked = false,
        hurt = false,
        ped = cache.ped,
        stand = GetEntityCoords(cache.ped),
        ending = endedEarly and 'abandoned',
    }

    if session.ending or not takeOut() then
        session.mode, session.parked = 'home', true
        Camera.stop()
    end

    fly()

    local ended = session

    session = nil

    if ended then finish(ended) end
end

---@param wanted? string an item or a type; the first drone the player may fly when left out
---@return boolean launched
function Pilot.launch(wanted)
    if session or busy then return false end

    local spot = canStand() and not Bridge.isIncapacitated() and findSpot()

    if not spot then
        Bridge.notify(locale('error_place'), 'error')

        return false
    end

    busy = true
    endedEarly = nil

    local ok, result, batteryTime, kind = lib.callback.await('possible_drones:launch', false, spot.x, spot.y, spot.z,
        GetEntityHeading(cache.ped), wanted)

    if not ok then
        busy = false
        Bridge.notify(locale(result or 'error_generic'), 'error')

        return false
    end

    Bridge.holsterWeapon()

    local fine, err = pcall(begin, spot, result, batteryTime, kind)

    if not fine then
        lib.print.error(err)

        if session then session.rig:delete() end

        session = nil
        leaveScreen()
        TriggerServerEvent('possible_drones:pack')
    end

    busy = false

    return fine
end

function Pilot.pack()
    if not session or session.ending then return end

    if isInReach() then
        if canStand() and not Bridge.isIncapacitated() then session.ending = 'pack' end
    elseif not session.stowed and session.mode ~= 'home' then
        Steering.startHome(session)
    end
end

function Pilot.switchHands()
    if not session or session.ending or session.mode == 'takeoff' then return end

    if not session.stowed then
        putAway(false)
        Bridge.notify(locale('hands_free', Keys.getName(keybinds.hands.hash) or config.Keys.hands.key), 'inform')

        return
    end

    if session.parked and getCharge() <= 0.0 then return Bridge.notify(locale('parked'), 'inform') end

    if not takeOut() then return Bridge.notify(locale('error_hands'), 'error') end

    if session.parked then session.parked, session.mode, session.forced = false, 'manual', nil end
end

---@param wanted? string
function Pilot.toggle(wanted)
    if not session then return Pilot.launch(wanted) end
    if session.stowed and not isInReach() then return Pilot.switchHands() end

    Pilot.pack()
end

---@param name string
---@param action fun()
---@param whileStowed? boolean
local function addKey(name, action, whileStowed)
    local key = config.Keys[name]

    keybinds[name] = lib.addKeybind({
        name = ('possible_drones_%s'):format(name),
        description = locale(('key_%s'):format(name)),
        defaultKey = key.key,
        secondaryMapper = 'PAD_DIGITALBUTTONANY',
        secondaryKey = key.pad,
        onPressed = function()
            if not session or session.ending or session.mode == 'takeoff' or not Steering.isAllowed() then return end
            if session.stowed and not whileStowed then return end

            action()
        end,
    })
end

addKey('view', function()
    Camera.nextView(session.rig)
end)

addKey('light', function()
    session.light = not session.light
    PlaySoundFrontend(-1, 'HUD_Zoom_Change', 'DLC_BTL_Drone_Sounds', true)
end)

addKey('vision', function()
    Camera.nextVision(session.rig.kind)
end)

addKey('beacons', function()
    if session.rig.kind.Beacons then session.beacons = not session.beacons end
end)

addKey('hands', Pilot.switchHands, true)

addKey('home', function()
    if session.mode == 'home' and not session.forced then
        session.mode = 'manual'
    else
        Steering.startHome(session, session.forced)
    end
end)

addKey('pack', Pilot.pack, true)

AddEventHandler('gameEventTriggered', function(name, args)
    if name ~= 'CEventNetworkEntityDamage' or not config.LetGoWhenHurt or not session or session.stowed then return end

    local victim, attacker = args[1], args[2]

    if victim == cache.ped and attacker ~= victim and attacker > 0 then session.hurt = true end
end)

RegisterNetEvent('possible_drones:damaged', function(health)
    if not session then return end

    session.health = math.min(session.health, health)

    if not session.stowed then Screen.send('impact', 10) end
end)

RegisterNetEvent('possible_drones:lost', function(cause)
    Bridge.notify(locale(('lost_%s'):format(cause)), 'error')

    if not session then
        endedEarly = cause
    elseif not session.ending then
        session.ending = cause == 'abandoned' and 'abandoned' or 'lost'
    end
end)

function Pilot.clear()
    if not session then return end

    session.rig:delete()

    if not session.stowed then leaveScreen() end

    if frozen then FreezeEntityPosition(cache.ped, false) end

    session = nil
end

return Pilot

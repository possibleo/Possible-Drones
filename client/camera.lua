local config = require 'config.shared'
local Rig = require 'client.rig'
local Rotation = require 'client.rotation'

local Camera = {}

---@alias DroneView 'fpv' | 'chase' | 'pilot'
---@alias DroneVision 'normal' | 'night' | 'thermal'

local VIEWS <const> = { 'fpv', 'chase', 'pilot' }
local CHASE_BACK <const> = 1.7
local CHASE_UP <const> = 0.45
local SHOT_FOV <const> = 52.0
local SHOT_EASE <const> = 500
local SHOT_BLEND <const> = 0.9 -- seconds

---@type number?
local handle
---@type DroneView
Camera.view = 'pilot'
---@type DroneVision
Camera.vision = 'normal'
Camera.zoom = 1

local fov = config.Camera.Fov

---@class Shot
---@field at vector3
---@field hands vector3
---@field look vector3
---@field blend? number 0-1 on the way to the drone's view

---@type Shot?
local shot

local function applyVision()
    local through = Camera.view == 'fpv' and Camera.vision or 'normal'

    SetNightvision(through == 'night')
    SetSeethrough(through == 'thermal')
end

---@param view DroneView
---@param rig Rig
function Camera.setView(view, rig)
    shot = nil
    Camera.view = view
    rig:setVisible(view ~= 'fpv')

    if view == 'pilot' then
        RenderScriptCams(false, false, 0, true, true)

        if handle then
            DestroyCam(handle, false)
            handle = nil
        end

        local out = rig.coords - GetEntityCoords(cache.ped)
        local heading = math.deg(math.atan(-out.x, out.y))
        local pitch = math.deg(math.atan(out.z, math.max(#out.xy, 0.1)))

        SetGameplayCamRelativeHeading(Rotation.delta(GetEntityHeading(cache.ped), heading))
        SetGameplayCamRelativePitch(lib.math.clamp(pitch, -30.0, 40.0), 1.0)
    elseif not handle then
        handle = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
        SetCamNearClip(handle, 0.06)
        RenderScriptCams(true, false, 0, true, true)
    end

    applyVision()
end

---@param rig Rig
function Camera.nextView(rig)
    for i = 1, #VIEWS do
        if VIEWS[i] == Camera.view then return Camera.setView(VIEWS[i % #VIEWS + 1], rig) end
    end
end

---@param kind table the drone's entry in config/shared.lua
function Camera.nextVision(kind)
    local order = { 'normal' }

    if kind.Night then order[#order + 1] = 'night' end
    if kind.Thermal then order[#order + 1] = 'thermal' end

    for i = 1, #order do
        if order[i] == Camera.vision then
            Camera.vision = order[i % #order + 1]

            return applyVision()
        end
    end
end

---@param step number 1 = closer, -1 = wider
---@return boolean changed
function Camera.stepZoom(step)
    local zoom = lib.math.clamp(Camera.zoom + step, 1, #config.Camera.Zoom)

    if zoom == Camera.zoom then return false end

    Camera.zoom = zoom

    return true
end

---@return number
function Camera.getMagnification()
    return math.tan(math.rad(config.Camera.Fov / 2)) / math.tan(math.rad(fov / 2))
end

---@param from vector3
---@param to vector3
---@return boolean
local function isClear(from, to)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 | 2 | 16, cache.ped, 4)
    local _, hit = GetShapeTestResult(ray)

    return hit ~= 1 and hit ~= true
end

---@param from vector3
---@param to vector3
---@return number pitch, number yaw
local function aim(from, to)
    local out = to - from

    return math.deg(math.atan(out.z, #out.xy)), math.deg(math.atan(-out.x, out.y))
end

---@param drone vector3
function Camera.startShot(drone)
    local ped = cache.ped
    local hands = GetOffsetFromEntityInWorldCoords(ped, 0.0, 0.25, 0.45)

    for side = 1, -1, -2 do
        local at = GetOffsetFromEntityInWorldCoords(ped, 1.85 * side, 2.3, 0.4)

        if isClear(hands, at) then
            shot = { at = at, hands = hands, look = (hands + drone) / 2 }
            handle = handle or CreateCam('DEFAULT_SCRIPTED_CAMERA', true)

            local pitch, yaw = aim(at, shot.look)

            SetCamNearClip(handle, 0.06)
            SetCamCoord(handle, at.x, at.y, at.z)
            SetCamRot(handle, pitch, 0.0, yaw, 2)
            SetCamFov(handle, SHOT_FOV)
            RenderScriptCams(true, true, SHOT_EASE, true, true)

            return
        end
    end
end

---@param view DroneView
---@param rig Rig
function Camera.endShot(view, rig)
    if not shot or view == 'pilot' then
        shot = nil

        return Camera.setView(view, rig)
    end

    Camera.view = view
    shot.blend = 0.0
end

---@param coords vector3
---@param rotation vector3
---@param tilt number
---@param dt number
---@return vector3 at, number pitch, number roll
local function getOnboard(coords, rotation, tilt, dt)
    local wide = math.tan(math.rad(config.Camera.Fov / 2)) / config.Camera.Zoom[Camera.zoom]
    local target = math.deg(math.atan(wide)) * 2

    fov += (target - fov) * (1.0 - math.exp(-dt / 0.09))

    return Rotation.toWorld(coords, rotation, Rig.CAMERA_OFFSET) + Rotation.direction(tilt, rotation.z) * 0.03, tilt,
        rotation.y * 0.12
end

---@param coords vector3
---@param yaw number
---@param tilt number
---@param body number
---@return vector3 at, number pitch, number roll
local function getChase(coords, yaw, tilt, body)
    fov = config.Camera.Fov

    local look = lib.math.clamp(tilt * 0.6 - 6.0, -80.0, 30.0)
    local from = coords + vec3(0.0, 0.0, 0.12)
    local at = from - Rotation.direction(look, yaw) * CHASE_BACK + vec3(0.0, 0.0, CHASE_UP * 0.5)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, at.x, at.y, at.z, 1 | 16, body, 4)
    local _, hit, wall = GetShapeTestResult(ray)

    if hit == 1 or hit == true then at = from + (wall - from) * 0.85 end

    return at, look, 0.0
end

---@param coords vector3
---@param rotation vector3
---@param tilt number
---@param dt number
---@param rig Rig
function Camera.update(coords, rotation, tilt, dt, rig)
    if not handle then return end

    local at, pitch, roll, yaw, wide

    if not shot or shot.blend then
        yaw = rotation.z

        if Camera.view == 'fpv' then
            at, pitch, roll = getOnboard(coords, rotation, tilt, dt)
        else
            at, pitch, roll = getChase(coords, yaw, tilt, rig.body)
        end

        wide = fov
    end

    if shot then
        shot.look += ((shot.hands + coords) / 2 - shot.look) * (1.0 - math.exp(-dt / 0.25))

        local shotPitch, shotYaw = aim(shot.at, shot.look)

        if shot.blend then
            shot.blend = math.min(1.0, shot.blend + dt / SHOT_BLEND)

            local t = shot.blend * shot.blend * (3.0 - 2.0 * shot.blend)

            at = shot.at + (at - shot.at) * t
            pitch = shotPitch + (pitch - shotPitch) * t
            roll *= t
            yaw = shotYaw + Rotation.delta(shotYaw, yaw) * t
            wide = SHOT_FOV + (wide - SHOT_FOV) * t

            if Camera.view == 'fpv' and t > 0.8 then rig:setVisible(false) end
            if shot.blend >= 1.0 then shot = nil end
        else
            at, pitch, roll, yaw, wide = shot.at, shotPitch, 0.0, shotYaw, SHOT_FOV
        end
    end

    SetCamCoord(handle, at.x, at.y, at.z)
    SetCamRot(handle, pitch, roll, yaw, 2)
    SetCamFov(handle, wide)
end

function Camera.stop()
    if handle then
        RenderScriptCams(false, false, 0, true, true)
        DestroyCam(handle, false)
        handle = nil
    end

    shot = nil
    Camera.view, Camera.vision, Camera.zoom = 'pilot', 'normal', 1
    fov = config.Camera.Fov
    SetNightvision(false)
    SetSeethrough(false)
end

return Camera

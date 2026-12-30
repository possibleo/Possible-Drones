local config = require 'config.shared'
local Rotation = require 'client.rotation'

---@class Rig
---@field kind table its entry under Drones in config/shared.lua
---@field beacons? { entity: number, at: vector3, colour: integer[], from: number, lit: boolean }[]
---@field body number
---@field camera number
---@field rotors { blades: number, disc: number, at: vector3, turn: number, angle: number }[]
---@field sound number
---@field visible boolean
---@field coords vector3
---@field rotation vector3
local Rig = {}
Rig.__index = Rig

local CAMERA <const> = `possible_drone_gimbal`
local DISC <const> = `possible_drone_blur`
local ROTORS <const> = {
    { model = `possible_drone_rotor_a`, at = vec3(-0.172, 0.142, 0.0440), turn = 1.0 },
    { model = `possible_drone_rotor_b`, at = vec3(0.172, 0.142, 0.0440), turn = -1.0 },
    { model = `possible_drone_rotor_a`, at = vec3(0.158, -0.142, 0.0320), turn = 1.0 },
    { model = `possible_drone_rotor_b`, at = vec3(-0.158, -0.142, 0.0320), turn = -1.0 },
}

local BEACONS <const> = {
    { model = `possible_drone_beacon_red`, at = vec3(-0.0185, 0.066, 0.0475), colour = { 255, 20, 16 }, from = 0 },
    { model = `possible_drone_beacon_blue`, at = vec3(0.0185, 0.066, 0.0475), colour = { 30, 80, 255 }, from = 380 },
}
local BEACON_CYCLE <const> = 760
local BEACON_DISTANCE <const> = 200.0

local SOUND_SET <const> = 'DLC_BTL_Drone_Sounds'
local DISC_FROM <const> = 0.3
local DETAIL_DISTANCE <const> = 45.0

Rig.CAMERA_OFFSET = vec3(0.0, 0.096, -0.050)

Rig.STANDING = 0.083

---@param model number
---@param coords vector3
---@return number
local function createPart(model, coords)
    lib.requestModel(model)

    local part = CreateObjectNoOffset(model, coords.x, coords.y, coords.z, false, false, false)

    SetModelAsNoLongerNeeded(model)
    SetEntityLodDist(part, 350)

    return part
end

---@param part number
---@param body number
---@param at vector3
---@param rotation vector3
local function attach(part, body, at, rotation)
    AttachEntityToEntity(part, body, -1, at.x, at.y, at.z, rotation.x, rotation.y, rotation.z, false, false, false, false,
        2, true)
end

---@param coords vector3
---@param rotation vector3
---@param kind string
---@return Rig
function Rig.new(coords, rotation, kind)
    local self = setmetatable({
        kind = config.Drones[kind] or config.Drones.standard,
        coords = coords,
        rotation = rotation,
        rotors = {},
        visible = true,
        sound = -1,
    }, Rig)

    self.body = createPart(joaat(self.kind.Model), coords)
    FreezeEntityPosition(self.body, true)
    SetEntityRotation(self.body, rotation.x, rotation.y, rotation.z, 2, true)

    self.camera = createPart(CAMERA, coords)
    SetEntityCollision(self.camera, false, false)
    attach(self.camera, self.body, Rig.CAMERA_OFFSET, vec3(0.0, 0.0, 0.0))

    for i = 1, #ROTORS do
        local info = ROTORS[i]
        local rotor = { at = info.at, turn = info.turn, angle = i * 40.0 }

        rotor.blades = createPart(info.model, coords)
        rotor.disc = createPart(DISC, coords)
        SetEntityCollision(rotor.blades, false, false)
        SetEntityCollision(rotor.disc, false, false)
        attach(rotor.blades, self.body, rotor.at, vec3(0.0, 0.0, rotor.angle))
        attach(rotor.disc, self.body, rotor.at, vec3(0.0, 0.0, 0.0))
        SetEntityVisible(rotor.disc, false, false)
        self.rotors[i] = rotor
    end

    if self.kind.Beacons then
        self.beacons = {}

        for i = 1, #BEACONS do
            local info = BEACONS[i]
            local entity = createPart(info.model, coords)

            SetEntityCollision(entity, false, false)
            SetEntityVisible(entity, false, false)
            attach(entity, self.body, info.at, vec3(0.0, 0.0, 0.0))
            self.beacons[i] = { entity = entity, at = info.at, colour = info.colour, from = info.from, lit = false }
        end
    end

    return self
end

---@param throttle number
function Rig:updateSound(throttle)
    if not config.Sound then return end

    if throttle < 0.02 then return self:stopSound() end

    if self.sound == -1 then
        self.sound = GetSoundId()
        PlaySoundFromEntity(self.sound, 'Flight_Loop', self.body, SOUND_SET, false, 0)
    end

    SetVariableOnSound(self.sound, 'DroneRotationalSpeed', throttle)
end

function Rig:stopSound()
    if self.sound == -1 then return end

    StopSound(self.sound)
    ReleaseSoundId(self.sound)
    self.sound = -1
end

---@param throttle number
---@param dt number
function Rig:spinRotors(throttle, dt)
    local blurred = throttle > DISC_FROM

    for i = 1, #self.rotors do
        local rotor = self.rotors[i]

        rotor.angle = (rotor.angle + rotor.turn * math.min(throttle * 2600.0, 1500.0) * dt) % 360.0
        attach(rotor.blades, self.body, rotor.at, vec3(0.0, 0.0, rotor.angle))

        if rotor.blurred ~= blurred then
            rotor.blurred = blurred
            SetEntityVisible(rotor.disc, blurred and self.visible, false)
        end
    end
end

---@param coords vector3
---@param rotation vector3
---@param tilt number where the camera points, up or down, whatever the body is doing
---@param throttle number 0-1
---@param dt number seconds
function Rig:update(coords, rotation, tilt, throttle, dt)
    self.coords, self.rotation, self.tilt = coords, rotation, tilt

    SetEntityCoordsNoOffset(self.body, coords.x, coords.y, coords.z, false, false, false)
    SetEntityRotation(self.body, rotation.x, rotation.y, rotation.z, 2, true)
    self:updateSound(throttle)

    if not self.visible or #(GetFinalRenderedCamCoord() - coords) > DETAIL_DISTANCE then return end

    attach(self.camera, self.body, Rig.CAMERA_OFFSET, vec3(tilt - rotation.x, -rotation.y, 0.0))
    self:spinRotors(throttle, dt)
end

function Rig:drawLight()
    local from = Rotation.toWorld(self.coords, self.rotation, vec3(0.0, 0.10, -0.06))
    local to = Rotation.direction(self.tilt or 0.0, self.rotation.z)

    DrawSpotLight(from.x, from.y, from.z, to.x, to.y, to.z, 255, 248, 232, self.kind.LightRange, 9.0, 0.0, 24.0, 18.0)
end

---@param on boolean
function Rig:updateBeacons(on)
    if not self.beacons then return end

    local now = GetGameTimer() % BEACON_CYCLE
    local near = on and #(GetFinalRenderedCamCoord() - self.coords) < BEACON_DISTANCE

    for i = 1, #self.beacons do
        local beacon = self.beacons[i]
        local since = now - beacon.from
        local flash = on and ((since >= 0 and since < 90) or (since >= 170 and since < 260))

        if beacon.lit ~= (flash and self.visible) then
            beacon.lit = flash and self.visible
            SetEntityVisible(beacon.entity, beacon.lit, false)
        end

        if flash and near then
            local at = Rotation.toWorld(self.coords, self.rotation, beacon.at + vec3(0.0, 0.0, 0.06))
            local colour = beacon.colour

            DrawLightWithRange(at.x, at.y, at.z, colour[1], colour[2], colour[3], 11.0, 1.1)
        end
    end
end

---@param visible boolean
function Rig:setVisible(visible)
    if self.visible == visible then return end

    self.visible = visible
    SetEntityVisible(self.body, visible, false)
    SetEntityVisible(self.camera, visible, false)

    for i = 1, #self.rotors do
        SetEntityVisible(self.rotors[i].blades, visible, false)
        SetEntityVisible(self.rotors[i].disc, visible and self.rotors[i].blurred == true, false)
    end
end

function Rig:delete()
    self:stopSound()

    for i = 1, #self.rotors do
        DeleteEntity(self.rotors[i].blades)
        DeleteEntity(self.rotors[i].disc)
    end

    for i = 1, self.beacons and #self.beacons or 0 do
        DeleteEntity(self.beacons[i].entity)
    end

    DeleteEntity(self.camera)
    DeleteEntity(self.body)
    self.rotors, self.beacons = {}, nil
end

return Rig

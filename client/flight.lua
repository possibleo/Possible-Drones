local config = require 'config.shared'
local Rig = require 'client.rig'
local Rotation = require 'client.rotation'

local Flight = {}

---@class Craft
---@field coords vector3
---@field velocity vector3
---@field yaw number
---@field pitch number
---@field roll number
---@field throttle number
---@field ground number distance to the ground below, up to GROUND_LOOK
---@field landed boolean
---@field impact number m/s of the hardest hit this frame, 0 for none
---@field underwater boolean

local RADIUS <const> = 0.30
local HALF_HEIGHT <const> = 0.075
local GROUND_LOOK <const> = 12.0
local SOLID <const> = 1 | 2 | 4 | 8 | 16 | 256 -- map, vehicles, peds, ragdolls, objects, foliage
local BOUNCE <const> = 0.3
local MAX_LEAN <const> = 26.0
local FEELERS <const> = {
    { vec3(1.0, 0.0, 0.0), vec3(-1.0, 0.0, 0.0) },
    { vec3(0.0, 1.0, 0.0), vec3(0.0, -1.0, 0.0) },
    { vec3(0.7, 0.7, 0.0), vec3(-0.7, -0.7, 0.0) },
    { vec3(0.7, -0.7, 0.0), vec3(-0.7, 0.7, 0.0) },
}

---@param a vector3
---@param b vector3
---@return number
local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

---@param from vector3
---@param to vector3
---@param ignore number
---@return boolean hit, vector3 at, vector3 normal, number entity
local function cast(from, to, ignore)
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, SOLID, ignore, 4)
    local _, hit, at, normal, entity = GetShapeTestResult(ray)

    return hit == 1 or hit == true, at, normal, entity
end

---@param entity number
---@return vector3
local function getVelocity(entity)
    return entity ~= 0 and GetEntityType(entity) == 2 and GetEntityVelocity(entity) or vec3(0.0, 0.0, 0.0)
end

---@param coords vector3
---@param yaw number
---@return Craft
function Flight.new(coords, yaw)
    return {
        coords = coords,
        velocity = vec3(0.0, 0.0, 0.0),
        yaw = yaw,
        pitch = 0.0,
        roll = 0.0,
        throttle = 0.0,
        ground = Rig.STANDING,
        landed = true,
        impact = 0.0,
        underwater = false,
        feeler = 1,
        time = 0.0,
    }
end

---@param craft Craft
---@param normal vector3
---@param entity number
local function bump(craft, normal, entity)
    local into = dot(craft.velocity - getVelocity(entity), normal)

    if into >= 0.0 then return end

    craft.impact = math.max(craft.impact, -into)
    craft.velocity -= normal * (into * (1.0 + BOUNCE))
end

---@param craft Craft
---@param step vector3
---@param ignore number
local function sweep(craft, step, ignore)
    local length = #step

    if length < 0.0005 then return end

    local direction = step / length
    local side = vec3(-direction.y, direction.x, 0.0) * 0.22
    local flat, up = #direction.xy * RADIUS, direction.z * HALF_HEIGHT
    local radius = math.sqrt(flat * flat + up * up)
    local reach = direction * (length + radius)
    local starts = { craft.coords, craft.coords + side, craft.coords - side, craft.coords + vec3(0.0, 0.0, 0.05) }
    local closest, hitNormal, hitEntity = length, nil, 0

    for i = 1, #starts do
        local hit, at, normal, entity = cast(starts[i], starts[i] + reach, ignore)

        if hit then
            local room = math.max(0.0, #(at - starts[i]) - radius)

            if room < closest then closest, hitNormal, hitEntity = room, normal, entity end
        end
    end

    craft.coords += direction * closest

    if hitNormal then bump(craft, hitNormal, hitEntity) end
end

---@param craft Craft
---@param ignore number
local function feel(craft, ignore)
    craft.feeler = craft.feeler % #FEELERS + 1

    for _, direction in ipairs(FEELERS[craft.feeler]) do
        local hit, at, normal, entity = cast(craft.coords, craft.coords + direction * RADIUS, ignore)

        if hit then
            craft.coords += normal * math.min(RADIUS - #(at - craft.coords), 0.12)
            bump(craft, normal, entity)
        end
    end
end

---@param craft Craft
---@param ignore number
local function findGround(craft, ignore)
    local below = craft.coords - vec3(0.0, 0.0, GROUND_LOOK)
    local hit, at, _, entity = cast(craft.coords + vec3(0.0, 0.0, 0.05), below, ignore)

    craft.ground = hit and craft.coords.z - at.z or GROUND_LOOK

    -- Moving vehicles don't count as ground
    craft.landed = hit and craft.ground <= Rig.STANDING + 0.015 and craft.velocity.z <= 0.05
        and #getVelocity(entity) < 0.5

    if hit and craft.ground < Rig.STANDING then
        craft.coords = vec3(craft.coords.x, craft.coords.y, at.z + Rig.STANDING)

        if craft.velocity.z < 0.0 then
            craft.impact = math.max(craft.impact, -craft.velocity.z)
            craft.velocity = vec3(craft.velocity.x, craft.velocity.y, 0.0)
        end
    end
end

---@param craft Craft
---@return string? label the zone it's in or against
local function keepOutOfZones(craft)
    for i = 1, #config.NoFlyZones do
        local zone = config.NoFlyZones[i]
        local out = craft.coords.xy - zone.coords.xy
        local distance = #out

        if distance < zone.radius then
            local push = out / math.max(distance, 0.1) * math.min((zone.radius - distance) * 2.0 + 2.0, 20.0)

            craft.velocity = vec3(push.x, push.y, craft.velocity.z)

            return zone.label
        end
    end
end

---@param craft Craft
---@param wish vector3 the velocity asked for, in the world
---@param dt number seconds
---@param ignore number the drone's own entity
---@return string? zone
function Flight.step(craft, wish, dt, ignore)
    craft.impact = 0.0
    craft.time += dt

    if wish.z < 0.0 and craft.ground < GROUND_LOOK then
        wish = vec3(wish.x, wish.y, math.max(wish.z, -math.max(0.45, (craft.ground - Rig.STANDING) * 1.7)))
    end

    if craft.landed and wish.z <= 0.05 then wish = vec3(0.0, 0.0, wish.z) end

    local before = craft.velocity

    local response = config.Flight.Response * (#wish < #craft.velocity * 0.5 and 0.65 or 1.0)

    craft.velocity += (wish - craft.velocity) * (1.0 - math.exp(-dt / response))

    local zone = keepOutOfZones(craft)

    sweep(craft, craft.velocity * dt, ignore)
    feel(craft, ignore)
    findGround(craft, ignore)

    local _, water = GetWaterHeight(craft.coords.x, craft.coords.y, craft.coords.z)

    craft.underwater = type(water) == 'number' and water ~= 0.0 and craft.coords.z < water + 0.02

    local yaw = math.rad(craft.yaw)
    local change = (craft.velocity - before) / math.max(dt, 0.001)
    local ahead = vec3(-math.sin(yaw), math.cos(yaw), 0.0)
    local right = vec3(math.cos(yaw), math.sin(yaw), 0.0)
    local top = config.Flight.BoostSpeed
    local leanForward = dot(craft.velocity, ahead) / top * 17.0 + lib.math.clamp(dot(change, ahead), -20.0, 20.0) * 0.7
    local leanRight = dot(craft.velocity, right) / top * 17.0 + lib.math.clamp(dot(change, right), -20.0, 20.0) * 0.7

    if craft.landed then leanForward, leanRight = 0.0, 0.0 end

    local ease = 1.0 - math.exp(-dt / 0.13)

    craft.pitch += (lib.math.clamp(-leanForward, -MAX_LEAN, MAX_LEAN) - craft.pitch) * ease
    craft.roll += (lib.math.clamp(leanRight, -MAX_LEAN, MAX_LEAN) - craft.roll) * ease

    local effort = craft.landed and 0.22 or lib.math.clamp(0.5 + #craft.velocity / top * 0.35 + craft.velocity.z * 0.03, 0.35, 1.0)

    craft.throttle += (effort - craft.throttle) * (1.0 - math.exp(-dt / 0.3))

    return zone
end

---@param craft Craft
---@return vector3 coords, vector3 rotation
function Flight.getPose(craft)
    if craft.landed then return craft.coords, vec3(craft.pitch, craft.roll, craft.yaw) end

    local t = craft.time

    return craft.coords + vec3(math.sin(t * 1.1) * 0.012, math.sin(t * 0.9 + 1.0) * 0.012, math.sin(t * 1.7) * 0.016),
        vec3(craft.pitch + math.sin(t * 2.3) * 0.5, craft.roll + math.sin(t * 1.9 + 2.0) * 0.5, craft.yaw)
end

---@param craft Craft
---@param target vector3
---@param speed number
---@return vector3 wish flat, z = 0
---@return number distance flat
function Flight.towards(craft, target, speed)
    local flat = vec3(target.x - craft.coords.x, target.y - craft.coords.y, 0.0)
    local distance = #flat

    if distance < 0.05 then return vec3(0.0, 0.0, 0.0), distance end

    return flat / distance * math.min(speed, distance * 1.1), distance
end

---@param craft Craft
---@param target vector3
---@param dt number
function Flight.turnTo(craft, target, dt)
    local heading = math.deg(math.atan(craft.coords.x - target.x, target.y - craft.coords.y))
    local most = config.Flight.TurnSpeed * dt

    craft.yaw = (craft.yaw + lib.math.clamp(Rotation.delta(craft.yaw, heading), -most, most)) % 360.0
end

return Flight

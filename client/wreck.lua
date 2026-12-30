local config = require 'config.shared'
local Rig = require 'client.rig'

local Wreck = {}

---@type table<Rig, true>
local wrecks = {}

local GRAVITY <const> = 9.8
local FALL_LIMIT <const> = 12000
local WORLD <const> = 1 | 16

---@param coords vector3
local function spark(coords)
    if not pcall(lib.requestNamedPtfxAsset, 'core', 2000) then return end

    UseParticleFxAsset('core')
    StartParticleFxNonLoopedAtCoord('ent_dst_elec_fire_sp', coords.x, coords.y, coords.z, 0.0, 0.0, 0.0, 0.7, false, false, false)
end

--- Yields until the wreck is gone, and deletes the rig.
---@param rig Rig
---@param velocity vector3
function Wreck.run(rig, velocity)
    wrecks[rig] = true
    rig:setVisible(true)
    rig:stopSound()
    rig:updateBeacons(false)

    if config.Sound then PlaySoundFromEntity(-1, 'Destroyed', rig.body, 'DLC_BTL_Drone_Sounds', false, 0) end

    spark(rig.coords)

    local coords, rotation = rig.coords, rig.rotation
    local spin = vec3(140.0, 210.0, 90.0)
    local stopAt = GetGameTimer() + FALL_LIMIT
    local bounced = false

    while wrecks[rig] and GetGameTimer() < stopAt do
        local dt = math.min(GetFrameTime(), 0.05)

        velocity = velocity * (1.0 - 0.6 * dt) - vec3(0.0, 0.0, GRAVITY * dt)

        local step = velocity * dt
        local reach = coords + step - vec3(0.0, 0.0, 0.08)
        local ray = StartExpensiveSynchronousShapeTestLosProbe(coords.x, coords.y, coords.z + 0.1, reach.x, reach.y, reach.z,
            WORLD, rig.body, 4)
        local _, hit, at, normal = GetShapeTestResult(ray)

        if hit == 1 or hit == true then
            if bounced or #velocity < 3.0 then
                coords = at + vec3(0.0, 0.0, 0.045)

                break
            end

            bounced = true
            velocity = (velocity - normal * (2.0 * (velocity.x * normal.x + velocity.y * normal.y + velocity.z * normal.z))) * 0.3
            spin = spin * 0.5
        else
            coords += step
        end

        rotation += spin * dt
        rig:update(coords, rotation, -30.0, 0.0, dt)
        Wait(0)
    end

    if not wrecks[rig] then return end

    rig:update(coords, vec3(8.0, 158.0, rotation.z), -30.0, 0.0, 0.0)
    spark(coords)
    Wait(config.WreckTime * 1000)

    if not wrecks[rig] then return end

    wrecks[rig] = nil
    rig:delete()
end

function Wreck.clear()
    for rig in pairs(wrecks) do
        rig:delete()
    end

    table.wipe(wrecks)
end

return Wreck

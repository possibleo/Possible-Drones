local Controller = {}

local MODEL <const> = `possible_drone_controller`
local STATE_KEY <const> = 'possible_drones:pilot'
local BONE <const> = 28422 -- PH_R_Hand

Controller.POSE = { dict = 'anim@arena@amb@seat_drone_tablet@male@var_a@', clip = 'tablet_idle_c' }

local OFFSET <const> = vec3(-0.0535, -0.0050, -0.0027)
local ROTATION <const> = vec3(0.97, 92.07, -73.99)

---@type table<number, { prop?: number, ped?: number }> by server id
local pilots = {}
local watching = false

---@param pilot { prop?: number, ped?: number }
local function drop(pilot)
    if pilot.prop then DeleteEntity(pilot.prop) end

    pilot.prop, pilot.ped = nil, nil
end

---@param pilot { prop?: number, ped?: number }
---@param ped number
local function hold(pilot, ped)
    local coords = GetEntityCoords(ped)
    local prop = CreateObjectNoOffset(MODEL, coords.x, coords.y, coords.z, false, false, false)

    SetEntityCollision(prop, false, false)
    AttachEntityToEntity(prop, ped, GetPedBoneIndex(ped, BONE), OFFSET.x, OFFSET.y, OFFSET.z, ROTATION.x, ROTATION.y,
        ROTATION.z, true, true, false, true, 2, true)
    pilot.prop, pilot.ped = prop, ped
end

local function watch()
    if watching then return end

    watching = true

    CreateThread(function()
        lib.requestModel(MODEL)

        while next(pilots) do
            for serverId, pilot in pairs(pilots) do
                local player = GetPlayerFromServerId(serverId)
                local ped = player ~= -1 and GetPlayerPed(player) or 0
                local posing = ped ~= 0 and IsEntityPlayingAnim(ped, Controller.POSE.dict, Controller.POSE.clip, 3)

                if pilot.prop and (not posing or pilot.ped ~= ped or not DoesEntityExist(pilot.prop)) then drop(pilot) end
                if posing and not pilot.prop then hold(pilot, ped) end
            end

            Wait(150)
        end

        SetModelAsNoLongerNeeded(MODEL)
        watching = false
    end)
end

---@param serverId number
---@param flying boolean
local function setPilot(serverId, flying)
    local pilot = pilots[serverId]

    if flying and not pilot then
        pilots[serverId] = {}
        watch()
    elseif not flying and pilot then
        pilots[serverId] = nil
        drop(pilot)
    end
end

AddStateBagChangeHandler(STATE_KEY, nil, function(bagName, _, value)
    local serverId = tonumber(bagName:match('^player:(%d+)$'))

    if serverId then setPilot(serverId, value == true) end
end)

function Controller.clear()
    for _, pilot in pairs(pilots) do
        drop(pilot)
    end

    table.wipe(pilots)
end

return Controller

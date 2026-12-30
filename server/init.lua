if not lib.checkDependency('ox_lib', '3.30.0', true) then return end

local config = require 'config.server'
local Bridge = require 'bridge.server'
local Drones = require 'server.drones'

lib.callback.register('possible_drones:launch', function(source, x, y, z, heading, wanted)
    return Drones.launch(source, x, y, z, heading, wanted)
end)

RegisterNetEvent('possible_drones:move', function(...)
    Drones.move(source, ...)
end)

RegisterNetEvent('possible_drones:pack', function()
    Drones.pack(source)
end)

RegisterNetEvent('possible_drones:destroyed', function(cause)
    Drones.reportDestroyed(source, cause)
end)

RegisterNetEvent('possible_drones:hit', function(droneId)
    Drones.hit(source, droneId)
end)

AddEventHandler('playerDropped', function()
    Drones.forget(source)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end

    Drones.clear()
end)

for _, entry in ipairs(config.Drones) do
    Bridge.registerItem(entry.Item, function(playerId)
        TriggerClientEvent('possible_drones:use', playerId, entry.Item)
    end)
end

---@param playerId number
---@return boolean
exports('IsFlying', function(playerId)
    return Drones.getCoords(playerId) ~= nil
end)

---@param playerId number
---@return vector3?
exports('GetDroneCoords', function(playerId)
    return Drones.getCoords(playerId)
end)

---@param playerId number
---@return boolean destroyed
exports('DestroyDrone', function(playerId)
    return Drones.destroy(playerId, 'jammed')
end)

if config.ViewDistance > 350.0 then
    lib.print.warn('ViewDistance is above 350 m: the drone model is not drawn that far away.')
end

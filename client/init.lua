if not lib.checkDependency('ox_lib', '3.30.0', true) then return end

local config = require 'config.shared'
local Controller = require 'client.controller'
local Pilot = require 'client.pilot'
local Remote = require 'client.remote'
local Wreck = require 'client.wreck'

if config.Command then
    RegisterCommand(config.Command, function(_, args)
        Pilot.toggle(args[1])
    end, false)
    TriggerEvent('chat:addSuggestion', '/' .. config.Command, locale('command_help'))
end

RegisterNetEvent('possible_drones:use', Pilot.toggle)

---@param item? string | { name: string } which drone; the first one the player may fly when left out
exports('useDrone', function(item)
    local wanted = type(item) == 'table' and item.name or item

    CreateThread(function()
        Pilot.toggle(wanted)
    end)
end)

exports('IsFlying', Pilot.isFlying)
exports('GetDroneCoords', Pilot.getCoords)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end

    Pilot.clear()
    Remote.clear()
    Wreck.clear()
    Controller.clear()

    if config.Command then TriggerEvent('chat:removeSuggestion', '/' .. config.Command) end
end)

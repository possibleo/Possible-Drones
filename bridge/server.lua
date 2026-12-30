local config = require 'config.server'

local Bridge = {}

local FRAMEWORKS <const> = {
    { id = 'qbx', resource = 'qbx_core' },
    { id = 'qb', resource = 'qb-core' },
    { id = 'esx', resource = 'es_extended' },
}

local GRACE_DETECTIONS <const> = { 'freecam', 'vision_mode' }

---@param resource string
---@return boolean
local function isStarted(resource)
    return GetResourceState(resource) == 'started'
end

local function detect()
    if config.Framework ~= 'auto' then return config.Framework end

    for i = 1, #FRAMEWORKS do
        if isStarted(FRAMEWORKS[i].resource) then return FRAMEWORKS[i].id end
    end

    return 'standalone'
end

local framework = detect()
local core

if framework == 'qb' then
    core = exports['qb-core']:GetCoreObject()
elseif framework == 'esx' then
    core = exports.es_extended:getSharedObject()
end

---@param playerId number
local function getPlayer(playerId)
    if framework == 'qbx' then return exports.qbx_core:GetPlayer(playerId) end
    if framework == 'qb' then return core.Functions.GetPlayer(playerId) end
    if framework == 'esx' then return core.GetPlayerFromId(playerId) end
end

---@return boolean
local function hasInventory()
    return isStarted('ox_inventory') or framework == 'qb' or framework == 'esx'
end

---@param playerId number
---@return string
function Bridge.getIdentifier(playerId)
    local player = getPlayer(playerId)

    if player then
        return framework == 'esx' and player.identifier or player.PlayerData.citizenid
    end

    return GetPlayerIdentifierByType(playerId --[[@as string]], 'license') or tostring(playerId)
end

---@param playerId number
---@param jobs string[] | false
---@return boolean
function Bridge.hasAllowedJob(playerId, jobs)
    if not jobs or framework == 'standalone' then return true end

    local player = getPlayer(playerId)

    if not player then return false end

    local job = framework == 'esx' and player.job or player.PlayerData.job

    return job ~= nil and (lib.table.contains(jobs, job.name) or (job.type ~= nil and lib.table.contains(jobs, job.type)))
end

---@param playerId number
---@return boolean
function Bridge.isIncapacitated(playerId)
    local state = Player(playerId).state

    if state.isDead or state.dead or state.isCuffed then return true end

    local player = framework ~= 'esx' and getPlayer(playerId)
    local metadata = player and player.PlayerData.metadata

    return metadata and (metadata.isdead or metadata.inlaststand or metadata.ishandcuffed) or false
end

---@param playerId number
---@param name string | false
---@return boolean
function Bridge.hasItem(playerId, name)
    if not name or not hasInventory() then return true end

    if isStarted('ox_inventory') then
        return (exports.ox_inventory:GetItemCount(playerId, name) or 0) > 0
    end

    local player = getPlayer(playerId)

    if not player then return false end

    if framework == 'esx' then
        local item = player.getInventoryItem(name)

        return item ~= nil and item.count > 0
    end

    return player.Functions.GetItemByName(name) ~= nil
end

---@param playerId number
---@param name string | false
function Bridge.removeItem(playerId, name)
    if not name or not hasInventory() then return end

    if isStarted('ox_inventory') then
        exports.ox_inventory:RemoveItem(playerId, name, 1)

        return
    end

    local player = getPlayer(playerId)

    if not player then return end

    if framework == 'esx' then
        player.removeInventoryItem(name, 1)
    else
        player.Functions.RemoveItem(name, 1)
    end
end

---@param name string | false
---@param onUse fun(playerId: number)
function Bridge.registerItem(name, onUse)
    if not name or isStarted('ox_inventory') then return end

    if framework == 'qb' then
        core.Functions.CreateUseableItem(name, onUse)
    elseif framework == 'esx' then
        core.RegisterUsableItem(name, onUse)
    end
end

--- Stops possible_anticheat from flagging the drone camera.
---@param playerId number
---@param seconds number
function Bridge.allowDroneCamera(playerId, seconds)
    if not isStarted('possible_anticheat') then return end

    for i = 1, #GRACE_DETECTIONS do
        pcall(function()
            exports.possible_anticheat:GrantGrace(playerId, GRACE_DETECTIONS[i], seconds)
        end)
    end
end

return Bridge

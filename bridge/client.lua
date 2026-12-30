local Bridge = {}

local qb = GetResourceState('qb-core') ~= 'missing' and GetResourceState('qbx_core') == 'missing'
local qbx = GetResourceState('qbx_core') ~= 'missing'
local wanted = false
local RECOVERY_TIME <const> = 1500

---@param description string
---@param type? 'inform' | 'success' | 'warning' | 'error'
function Bridge.notify(description, type)
    lib.notify({ title = locale('title'), description = description, type = type or 'inform', icon = 'helicopter' })
end

---@param hidden boolean
function Bridge.setHudHidden(hidden)
    if GetResourceState('possible_hud') == 'started' then
        exports.possible_hud:SetVisible(not hidden)
    end

    DisplayRadar(not hidden)
end

---@param busy boolean
function Bridge.setHandsBusy(busy)
    if GetResourceState('ox_inventory') ~= 'started' then return end

    wanted = busy

    -- Medical and police scripts use invBusy too, so leave it until the player has recovered
    if not busy and Bridge.isIncapacitated() then
        CreateThread(function()
            local fineSince = GetGameTimer()

            -- A player isn't marked as downed until a moment after dying
            while GetGameTimer() - fineSince < RECOVERY_TIME do
                if Bridge.isIncapacitated() then fineSince = GetGameTimer() end

                Wait(100)
            end

            if not wanted then Bridge.setHandsBusy(false) end
        end)

        return
    end

    LocalPlayer.state:set('invBusy', busy, false)
    LocalPlayer.state:set('invHotkeys', not busy, false)
end

function Bridge.holsterWeapon()
    if GetResourceState('ox_inventory') == 'started' then
        TriggerEvent('ox_inventory:disarm', true)
    end

    SetCurrentPedWeapon(cache.ped, `WEAPON_UNARMED`, true)
end

---@return boolean
function Bridge.isIncapacitated()
    local state = LocalPlayer.state

    if IsEntityDead(cache.ped) or IsPedCuffed(cache.ped) or state.isDead or state.dead or state.isCuffed then return true end

    local ok, player = pcall(function()
        return qbx and exports.qbx_core:GetPlayerData() or qb and exports['qb-core']:GetCoreObject().Functions.GetPlayerData()
    end)
    local metadata = ok and player and player.metadata

    return metadata and (metadata.isdead or metadata.inlaststand or metadata.ishandcuffed) or false
end

return Bridge

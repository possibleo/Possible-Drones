return {
    -- 'auto' | 'qbx' | 'qb' | 'esx' | 'standalone'
    Framework = 'auto',

    -- The command launches the first one the player may fly.
    -- Item: false = no item needed.
    -- Jobs: job names, or job types on QBox and QBCore. false = everyone.
    Drones = {
        { Type = 'police', Item = 'police_drone', Jobs = { 'police', 'sheriff', 'leo' } },
        { Type = 'standard', Item = 'drone', Jobs = false },
    },

    -- Take the item when the drone is destroyed.
    LoseItemOnDestroy = true,

    -- Seconds of flight on a full battery, and seconds to recharge while packed.
    BatteryTime = 420,
    ChargeTime = 300,

    -- Seconds before an unattended landed drone is removed. The pilot keeps the item.
    PickupTime = 300,

    -- Damage per bullet, out of 100.
    BulletDamage = 34,

    -- Seconds between flights.
    LaunchCooldown = 3,

    -- Metres from which others see the drone. 350 at most.
    ViewDistance = 320.0,

    -- Drones in the air at once. false = no limit.
    MaxDrones = false,
}

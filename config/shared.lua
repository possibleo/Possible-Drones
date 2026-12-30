return {
    -- Chat command to launch and pack up. false = item only.
    Command = 'drone',

    -- Night, Thermal: vision modes. Set both to false for the normal camera only. Thermal shows people through cover.
    -- Items and jobs are in config/server.lua.
    Drones = {
        standard = { Model = 'possible_drone', Night = true, Thermal = false, Beacons = false, LightRange = 60.0 },
        police = { Model = 'possible_drone_police', Night = true, Thermal = true, Beacons = true, LightRange = 95.0 },
    },

    -- Defaults. Players can change them in GTA Settings > Key Bindings > FiveM.
    Keys = {
        view = { key = 'V', pad = 'RUP_INDEX' },        -- drone camera / behind / own eyes
        light = { key = 'L', pad = 'LRIGHT_INDEX' },
        vision = { key = 'J', pad = 'LLEFT_INDEX' },    -- normal / night / thermal
        hands = { key = 'G', pad = 'R3_INDEX' },        -- put the controller away / take it back
        home = { key = 'H', pad = 'LUP_INDEX' },        -- return home
        beacons = { key = 'K', pad = 'LDOWN_INDEX' },   -- red and blue lights
        pack = { key = 'BACK', pad = 'RRIGHT_INDEX' },  -- pack up, or return home when far away
    },

    Flight = {
        Speed = 14.0,           -- m/s (14 = 50 km/h)
        BoostSpeed = 23.0,      -- m/s while boosting
        ClimbSpeed = 6.0,       -- m/s up and down
        Response = 0.45,        -- seconds, lower = snappier
        TurnSpeed = 95.0,       -- degrees per second with Q/E
        MouseSensitivity = 1.0,
        MaxAltitude = 150.0,    -- metres above the launch point
        ReturnHeight = 25.0,    -- metres it climbs before returning home
    },

    -- Metres from the pilot before the signal is lost and it returns home.
    Range = 400.0,

    Camera = {
        Fov = 62.0,
        Zoom = { 1.0, 2.0, 4.0, 8.0 },
        TiltUp = 25.0,
        TiltDown = 90.0,
        StartView = 'fpv',       -- 'fpv' | 'chase' | 'pilot'
        WatchTakeoff = true,     -- show the pilot and the lift-off first
    },

    -- The pilot drops the controller when hurt, and the drone returns home.
    LetGoWhenHurt = true,

    -- Impacts above Bump (m/s) do DamagePerMs for each extra m/s. The drone has 100 health.
    Crash = { Bump = 4.0, DamagePerMs = 9.0 },

    -- Places the drone can't launch in or enter.
    NoFlyZones = {
        -- { label = 'Bolingbroke Penitentiary', coords = vec3(1690.0, 2590.0, 45.0), radius = 220.0 },
    },

    -- Rotor sound.
    Sound = true,

    -- Seconds a wreck stays on the ground.
    WreckTime = 25,
}

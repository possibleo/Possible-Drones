# possible_drones

![possible_drones](docs/preview.jpg)

A camera drone for FiveM. Set it down, take the controller, and fly it while your character stands there with both hands
on the sticks. Works on QBox, QBCore, ESX and standalone.

Made and tested on QBox with ox_inventory. If something doesn't work on another framework, please open an issue.

- A standard and a police drone, plus a controller: custom models with three levels of detail
- The police drone has flashing red and blue lights, a stronger searchlight and thermal vision, and is limited to police jobs
- Three views: through the drone's camera, from behind it, and from your own eyes while you keep flying
- 8x zoom, a landing light, and night and thermal vision that you can turn off for each drone
- Everyone nearby sees and hears it, with smooth movement
- Put the controller away while it hovers, walk or drive off, and take it back out
- It can crash, drown, run out of battery or be shot down
- Return home by key, on a lost signal or on a low battery
- Speed, range, battery, jobs, item and no-fly zones in the config
- English, German, Spanish and French

## Install

Needs [ox_lib](https://github.com/overextended/ox_lib) and OneSync.

1. Download `possible_drones-<version>.zip` from the latest release (not "Source code", which has no built UI) and drop
   `possible_drones` into your resources.
2. Add `ensure possible_drones` to `server.cfg`, after ox_lib, your framework and your inventory.
3. Add the items below, and copy the two pictures in `install/` into your inventory's images.

Use the item to launch, or `/drone`. The command picks the first drone in `config/server.lua` the player may fly;
`/drone police` or `/drone standard` asks for one. Set `Item = false` there to fly without an item.

### The items

**ox_inventory**, in `data/items.lua`:

```lua
['drone'] = {
    label = 'Drone',
    weight = 900,
    stack = false,
    close = true,
    description = 'A camera drone and its controller',
    client = {
        image = 'drone.png',
        export = 'possible_drones.useDrone',
    },
},

['police_drone'] = {
    label = 'Police drone',
    weight = 1100,
    stack = false,
    close = true,
    description = 'A police camera drone and its controller',
    client = {
        image = 'police_drone.png',
        export = 'possible_drones.useDrone',
    },
},
```

**QBCore**, in `qb-core/shared/items.lua`:

```lua
drone = { name = 'drone', label = 'Drone', weight = 900, type = 'item', image = 'drone.png', unique = true, useable = true, shouldClose = true, description = 'A camera drone and its controller' },
police_drone = { name = 'police_drone', label = 'Police drone', weight = 1100, type = 'item', image = 'police_drone.png', unique = true, useable = true, shouldClose = true, description = 'A police camera drone and its controller' },
```

**ESX**:

```sql
INSERT INTO `items` (`name`, `label`, `weight`) VALUES ('drone', 'Drone', 1), ('police_drone', 'Police drone', 1);
```

## Flying

| | Keyboard | Gamepad |
| --- | --- | --- |
| Move | W A S D | Left stick |
| Turn and tilt the camera | Mouse, or Q / E to turn | Right stick |
| Up / down | Space / Left Ctrl | RT / LT |
| Boost | Shift | A |
| Zoom | Mouse wheel | |
| Change view | V | Y |
| Light | L | D-pad right |
| Night / thermal vision | J | D-pad left |
| Red and blue lights (police) | K | D-pad down |
| Put the controller away, or take it back | G | Right stick press |
| Return home | H | D-pad up |
| Pack up, or call it back from further away | Backspace | B |

Players can change everything from Change view down in GTA's settings, under Key Bindings > FiveM.

On launch you see your character take the controller and the drone lift off before the view moves to it. Set
`WatchTakeoff` to `false` to skip that.

In your own eyes' view, forward is away from you, whichever way the drone is pointing.

The drone flies itself back when the signal is lost, or while it still has enough battery to get home.

A pilot who is shot, knocked over, downed, cuffed or moved lets go of the controller, and the drone flies home and waits
on the ground. Pick it up with Backspace or the item. After `PickupTime` it's cleared away and they keep the item. A drone
that is destroyed takes its item with it, unless `LoseItemOnDestroy` is off.

## Config

`config/shared.lua` has the drones' features and the flight, camera, range, crash and no-fly zone settings.
`config/server.lua` has the items, jobs, battery and damage. Both explain each setting.

For the normal camera only, set a drone's `Night` and `Thermal` to `false` under `Drones`.

## Language

```cfg
setr ox:locale "de"
```

Strings live in `locales/*.json`.

## For developers

```lua
-- Client
exports.possible_drones:useDrone('police')  -- launch (leave out the type for any); while flying, the same as using the item
exports.possible_drones:IsFlying()          -- boolean
exports.possible_drones:GetDroneCoords()    -- vector3 or nil

-- Server
exports.possible_drones:IsFlying(playerId)
exports.possible_drones:GetDroneCoords(playerId)
exports.possible_drones:DestroyDrone(playerId)     -- for jammers and scripted events

AddEventHandler('possible_drones:destroyedDrone', function(playerId, cause)
    -- cause: 'shot' | 'crash' | 'water' | 'battery' | 'jammed'
end)
```

Framework, inventory and HUD calls are all in `bridge/`.

Restart the server, not just the resource, after replacing a file in `stream/`.

## Building from source

```sh
cd web && pnpm i && pnpm build
```

`pnpm start` shows the drone's screen in a browser with a made-up flight.

## License

MIT

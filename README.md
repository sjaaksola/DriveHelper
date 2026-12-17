> [!WARNING]
> **TEST BUILD — AUTODRIVE IS HIGHLY UNRELIABLE.**
> AutoDrive is far from working as intended. It can miss exits, turn the wrong way, stop on a clear road, hit traffic or fail to return to the GPS route. Stay ready to take over. Use a separate save in offline free roam. Avoid missions and online play.

> [!TIP]
> **Try settings live without restarting the game.**
> With VISE Luau file watching enabled, edit any setting in `scripts/lib/drive_helper_config.luau` and save with **Ctrl+S**. Changes should appear in game within a few seconds. Try moving the HUD with `main.meterPosition.y` or changing a shortcut in `keys`. Park first, since reloading interrupts AutoDrive and resets fuel estimates.

# DriveHelper

DriveHelper is an experimental Luau mod for GTA VI single-player. It adds waypoint travel, configurable driving profiles and a vehicle HUD with speed, estimated range and fuel consumption.

[Download v0.17.3](https://github.com/sjaaksola/DriveHelper/releases/tag/v0.17.3) · [Changelog](CHANGELOG.md) · [License](LICENSE) · [Report a problem](https://github.com/sjaaksola/DriveHelper/issues/new)

## Install

Development setup: Windows PC, GTA VI 1.0.2.1, VODKA 0.7.6 and [VISE 0.6.2](https://github.com/letilav0/VISE). Other combinations are unverified. You need VISE Core, the VISE Luau runtime (`vise-luau.asi`) and the VISE UI kit, including `scripts/lib/ui_kit.luau`, `scripts/lib/ui_kit_draw.luau` and its dependencies. The release includes only DriveHelper. VISE Menu is optional.

1. Close the game. Back up your save and any existing DriveHelper config.
2. Download `DriveHelper-v0.17.3.zip` from the release assets. Extract it into the active VODKA directory that contains `vise.ini`. Merge the `scripts` folder with the existing one. Keep your other scripts and libraries.
3. If upgrading from SkipDrive, move `scripts/skip_drive.luau` and `scripts/lib/skip_drive_config.luau` outside the scripts folder. Running both versions can cause duplicate controls.
4. Launch single-player. Look for `DriveHelper 0.17.3 loaded` in `vise.log`. Get into a car, set a waypoint several blocks away and check the lower-right prompts.

Expected layout under the active VODKA directory:

```text
vise.ini
scripts/
  drive_helper.luau
  lib/
    drive_helper_config.luau
    ui_kit_draw.luau          (provided by VISE)
```

For a source checkout, copy `drive_helper.luau` into `scripts/` and `lib/drive_helper_config.luau` into `scripts/lib/`. To uninstall, close the game and remove only those two DriveHelper files.

## Controls

| Action | Keyboard | Xbox | PlayStation |
| --- | --- | --- | --- |
| Toggle AutoDrive | U | LB + Up | L1 + Up |
| Skip Drive | Hold J | LB + hold Down | L1 + hold Down |
| Next driving profile | I | LB + Right | L1 + Right |
| Cycle camera | V | LB + Left | L1 + Left |

**Take over** with W, A, S, D, Space or F. U also cancels AutoDrive. Release driving inputs before starting. The camera cycles through Normal, Cockpit and Cinematic. A vehicle or camera state may prevent a change.

**Skip Drive** requires a waypoint at least 180 metres away. Hold the shortcut for 1.15 seconds. The mod searches for a road or water near the pin, waits for scenery and checks occupants. On a suitable final road segment it can drive the last stretch. The intended stop is near the road endpoint. If streaming stalls or the destination is unsuitable, travel may be cancelled.

**AutoDrive** requires a road vehicle, the driver's seat and a GPS route to a waypoint at least 45 metres away. U captures the route. The mod targets junction exits and attempts to return to the saved path if the game recalculates. Stop and start again to accept a new route. Be ready to take over when `REJOINING` appears. A failed recovery can return control without braking.

| Vehicle | Skip Drive | AutoDrive |
| --- | --- | --- |
| Cars, motorcycles, scooters and quads | Yes | Experimental |
| Bicycles | Yes | No |
| Boats and jet skis | Water destinations | No |
| Planes and helicopters | No | No |

Vehicle coverage includes simulated tests. Some models remain untested in game.

## Configuration

Edit `scripts/lib/drive_helper_config.luau` with a plain text editor. Use lowercase `true` and `false`, quoted strings and decimal points. Keep the commas and braces. Save while parked. VISE can reload the script on save when Luau watching is enabled. Reloading interrupts active tasks and resets the consumption estimate. If the change does not appear, reload the script or restart the game. Check `vise.log` for errors and the active keys.

### In-game settings

The lower-right footer shows navigation shortcuts. The HUD hides during detected character and radio selection inputs.

Park first. Press **F7** during gameplay to open the VISE UI Kit settings page. Opening it cancels DriveHelper AutoDrive. The menu cannot open during a teleport or its final approach. The game may keep running.

- **Q / E** change tabs. Use the arrow keys to select rows and change values. Enter confirms actions. Backspace or F7 closes the menu and applies the changes.
- **Driving** controls features and the starting profile. **HUD** adjusts the gauges and their positions. **Keys** remaps the four keyboard shortcuts. Each driving profile has its own tab.
- VISE stores overrides separately from the Luau file. Editing a corresponding default in the file takes precedence when its value changes. Choose **Driving → Restore file settings** to discard all menu overrides.
- Edit `menuKey = "F7"` in the config to change the shortcut, or set it to `false` to disable the window. Edit profile names, controller bindings and the master switch in the file. The menu requires the complete VISE UI Kit.

### Main switches

| Field in `main` | Effect |
| --- | --- |
| `enabled` | Master switch for the mod |
| `autodrive` | Road AutoDrive and its controls |
| `teleport` | Skip Drive, including its shortcut during AutoDrive |
| `arrivalDrive` | Automatic final approach after a suitable Skip Drive |
| `driveTypes` | Profile switching. When disabled, the default profile stays selected |
| `camera` | Camera switching during AutoDrive |
| `partnerTest` | Leave this off. The experimental passenger controls do not reliably change the partner’s driving style. If you installed the v0.16.0 ZIP, set `partnerTest = false` to hide them. Your own AutoDrive profiles still work |
| `controller` | Optional gamepad support. Off by default |
| `prompts` | Lower-right controls and status messages |
| `speedometer` | Speed in km/h |
| `range` | Fuel percentage, then estimated remaining distance |
| `showFuelPercent` | Keep the percentage beside the range estimate |
| `consumption` | Recent estimated fuel use in L/100 km |

### Move the vehicle HUD

Edit the existing `main.meterPosition` block. The anchor uses **screen percentages** from the top left. The speed line is centred at the anchor. A smaller `y` lifts the entire group above subtitles. Try `y = 68` for more clearance.

```lua
meterPosition = {
    x = 50, y = 76,
    speed = { x = 0, y = 0 },
    range = { x = 0, y = 0 },
    consumption = { x = 0, y = 0 },
},
```

Each line also has an offset relative to its usual position, in UI units on a 1080-unit-high canvas. For example, `range = { x = 0, y = -8 }` moves just the range line up eight units. Positive values move right or down. Leave room at the edges for long labels. These settings do not move the lower-right shortcuts.

`lowFuelPercent = 15` turns the fuel line orange at or below 15%. Range uses fuel consumed over at least 150 metres and 0.05% of the tank. Consumption uses roughly five seconds of driving and assumes the reported tank units are litres. Stopping hides the recent reading. Refuelling, changing vehicles or reloading resets the estimate. Battery readings are unavailable.

### Keyboard and gamepad

Edit `keys` to change keyboard bindings. Use four distinct letters A–Z. W, A, S, D and F are reserved. An invalid mapping restores all four defaults.

```lua
keys = { skip = "J", autodrive = "U", drivetype = "I", camera = "V" },
```

Set `main.controller = true` in the existing table to enable VISE gamepad input. Hold the modifier first to show controller prompts, then press a D-pad direction. Keep both buttons held for Skip Drive. Release the triggers and centre the left stick before starting AutoDrive. Steering with the left stick or pulling either trigger returns control.

```lua
pad = {
    modifier = "LB",
    autodrive = "DPAD_UP",
    skip = "DPAD_DOWN",
    drivetype = "DPAD_RIGHT",
    camera = "DPAD_LEFT",
},
```

Use distinct VISE button names. LB and L1 refer to the same position. Other examples include RB, R1, A, CROSS, X and SQUARE. Avoid trigger bindings because the triggers also cancel driving. The mod does not suppress the game's or TrueKeys' existing actions. Controller input has been simulated only. Physical Xbox and PlayStation controllers still need testing.

### Driving profiles

`defaultProfile = 2` selects the second entry on load. I cycles through `profiles` in list order. Copy a complete entry, including its trailing comma, to add a profile. Keep a valid `base` (`GRANNY`, `NORMAL`, `RECKLESS` or `PSYCHO`). Change `name` to set the HUD label.

```lua
{
    base = "NORMAL", name = "OWN",
    maxKmh = 85, turnKmh = 35, rejoinKmh = 25,
    followDistanceM = 15,
    laneChanges = true, indicators = true,
    stopAtLights = true, stopForCars = true, stopForPeds = true,
    shoulder = false, oncoming = false, shortcuts = false,
},
```

- `maxKmh` sets the requested cruising limit. Zero requests the estimated vehicle top speed. `turnKmh` and `rejoinKmh` cap requests near bends and during recovery. The game controls actual speed.
- `followDistanceM` sets an experimental occupied-space check 4–40 metres ahead. Zero leaves spacing to the game. Cross traffic can trigger it. It cannot guarantee a precise gap.
- `laneChanges` allows lane changes. `indicators` controls the mod's turn signals.
- `stopAtLights`, `stopForCars` and `stopForPeds` request stops for lights, vehicles and pedestrians.
- `shoulder`, `oncoming` and `shortcuts` allow off-road avoidance, use of opposing lanes and shortcut links. The game decides whether to pass. Collisions remain possible.

## Testing and support

Start on a quiet road in free roam. Check [the smoke test](TESTING.md) before trying longer trips. If you encounter a problem, include the build, selected profile, vehicle, approximate location and what happened. Share only relevant, redacted DriveHelper lines from `vise.log`.

## License and required credit

The [DriveHelper Attribution License 1.0](LICENSE) permits free use, forks, modifications and commercial distribution. It is a custom license with a mandatory credit requirement.

**If you publish or distribute a mod, fork or mod pack that uses DriveHelper code, you must credit djsanttu and include both links.** Put the credit in the README or accompanying credits and on every download or listing page you control. Keep the full license with the code.

Copy this Markdown credit into your project:

```markdown
[DriveHelper](https://github.com/sjaaksola/DriveHelper) by [djsanttu](https://github.com/sjaaksola)
```

Where clickable links are unavailable, include both full URLs as shown in the license.

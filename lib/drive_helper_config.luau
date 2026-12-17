-- Copyright (c) 2026 djsanttu | DriveHelper Attribution License 1.0 | See LICENSE
-- https://github.com/sjaaksola | https://github.com/sjaaksola/DriveHelper
-- DriveHelper | Settings
return {
    -- MAIN: true = on, false = off
    main = {
        enabled = true,
        autodrive = true,
        teleport = true,
        arrivalDrive = true,  -- drive the last stretch after teleport
        driveTypes = true,    -- false keeps the default profile
        camera = true,
        partnerTest = false,
        controller = false,
        prompts = true,
        speedometer = true,
        range = true,
        showFuelPercent = true,
        consumption = true,

        -- Group anchor in screen percent. Smaller y moves the meters up.
        meterPosition = {
            x = 50, y = 76,
            -- Optional offsets in UI units (screen height = 1080).
            speed = { x = 0, y = 0 },
            range = { x = 0, y = 0 },
            consumption = { x = 0, y = 0 },
        },
    },

    menuKey = "F7",  -- Open/close settings. Use another function key or false to disable.

    -- Keyboard: one unique letter per action. W A S D F are reserved.
    keys = { skip = "J", autodrive = "U", drivetype = "I", camera = "V" },

    -- Hold modifier first, then press a direction. Hold skip for 1.15 seconds.
    pad = {
        modifier = "LB",   -- L1 on PlayStation
        autodrive = "DPAD_UP",
        skip = "DPAD_DOWN",
        drivetype = "DPAD_RIGHT",
        camera = "DPAD_LEFT",
    },
    lowFuelPercent = 15,

    -- I cycles through this list. Copy an entry to add a profile.
    -- Keep base unchanged when renaming. Speeds in km/h, maxKmh = 0 uses vehicle top speed.
    -- followDistanceM = 0 uses game AI only. 4-40 adds experimental slowing for occupied space.
    defaultProfile = 2,
    profiles = {
        {
            base = "GRANNY", name = "GRANNY",
            maxKmh = 28.8, turnKmh = 28.8, rejoinKmh = 25.2,
            followDistanceM = 21,
            laneChanges = false, indicators = true,
            stopAtLights = true, stopForCars = true, stopForPeds = true,
            shoulder = false, oncoming = false, shortcuts = false,
        },
        {
            base = "NORMAL", name = "NORMAL",
            maxKmh = 61.2, turnKmh = 43.2, rejoinKmh = 25.2,
            followDistanceM = 12,
            laneChanges = true, indicators = true,
            stopAtLights = true, stopForCars = true, stopForPeds = true,
            shoulder = false, oncoming = false, shortcuts = false,
        },
        {
            base = "RECKLESS", name = "RECKLESS",
            maxKmh = 122.4, turnKmh = 68.4, rejoinKmh = 50.4,
            followDistanceM = 0,
            laneChanges = true, indicators = false,
            stopAtLights = false, stopForCars = true, stopForPeds = true,
            shoulder = true, oncoming = true, shortcuts = false,
        },
        {
            base = "PSYCHO", name = "PSYCHO",
            maxKmh = 0, turnKmh = 108, rejoinKmh = 64.8,
            followDistanceM = 0,
            laneChanges = true, indicators = false,
            stopAtLights = false, stopForCars = false, stopForPeds = false,
            shoulder = true, oncoming = true, shortcuts = true,
        },
    },
}

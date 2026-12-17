# DriveHelper smoke test

Use offline free roam and a separate save. Keep manual control available.

1. Check the version and key bindings in vise.log. Confirm one set of prompts.
2. Enter a car. Check the HUD with subtitles, the map and the pause menu.
3. Park and change main.meterPosition.y from 76 to 68. Save, check the change and restore it.
4. Set a waypoint over 180 m away. Start AutoDrive, cycle profiles and cameras, then take over with a driving input.
5. Check a left turn, a right turn and a missed exit. Record any wrong turns or unexpected stops.
6. Hold Skip Drive. Check passengers, scenery loading and takeover during the final approach.
7. If available, test the controller with main.controller enabled. Record duplicate actions or conflicts.

## Report

- Build, VISE version and input device
- Vehicle, route, profile and config changes
- Steps and expected behaviour
- Actual result and relevant redacted log lines

# DriveHelper changelog

## v0.16.1 — Passenger controls and live settings

**Test build. AutoDrive remains unreliable.** Expect missed turns, collisions and unexpected stops. Test offline in free roam and stay ready to take over.

### Changed

- Passenger controls are now hidden unless you explicitly enable `main.partnerTest`. This also applies when the setting is missing. Driver profiles and the I shortcut are unchanged.
- The README now highlights live configuration. With VISE Luau watching enabled, save the config while parked and allow a few seconds for the changes to appear.

### Upgrade from v0.16.0

Download **DriveHelper-v0.16.1.zip**. Back up your settings before extracting. To preserve custom keys, profiles and HUD positions, replace only `scripts/drive_helper.luau` and set `partnerTest = false` inside the existing config's `main` table. An existing explicit `true` keeps the experimental controls visible.

For a fresh installation, merge the ZIP's `scripts` folder into your active VODKA directory. VISE, Luau and the UI kit are required. See [installation and controls](https://github.com/sjaaksola/DriveHelper/blob/v0.16.1/README.md).

## v0.16.0 — First public test build

- Added waypoint travel, experimental AutoDrive and configurable driving profiles.
- Added an adjustable speed, range and consumption HUD.
- Added keyboard shortcuts and optional controller support.

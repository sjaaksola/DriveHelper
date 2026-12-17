# DriveHelper changelog

## v0.17.3 — License and required credit

**Licensing update.** No driving or HUD behavior changes. AutoDrive is still experimental and can miss turns or stop unexpectedly.

DriveHelper now includes the [DriveHelper Attribution License 1.0](https://github.com/sjaaksola/DriveHelper/blob/v0.17.3/LICENSE). Free use, forks and commercial redistribution are allowed subject to its terms.

**Required credit for published or distributed mods using DriveHelper code:** [DriveHelper](https://github.com/sjaaksola/DriveHelper) by [djsanttu](https://github.com/sjaaksola)

Include both links in your README or accompanying credits and on download or listing pages you control. Preserve the license text. Use full URLs if links are unavailable.

Download **DriveHelper-v0.17.3.zip** for the installable files, README and license. Existing users can keep their configuration.

## v0.17.2 — In-game settings and HUD fixes

**Test build for offline single-player. AutoDrive remains unreliable.** Expect missed turns, collisions and unexpected stops. Keep manual control available.

### New since v0.16.1

- Press **F7** while parked to open DriveHelper settings. Opening the menu cancels AutoDrive. Use **Q / E** to switch tabs, arrows to navigate and adjust, Enter to select, and Backspace or F7 to apply and close.
- Adjust driving features, HUD position, keyboard shortcuts and individual driving profiles in game. VISE saves overrides separately. Use **Driving → Restore file settings** to clear them.
- Change the shortcut with the top-level `menuKey` setting. It defaults to `"F7"` and accepts `false` to disable the menu.

### HUD and menu fixes

- Removed the idle waypoint reminder. Driving prompts and meters now hide during detected character and radio selection inputs. Timing may vary with custom bindings.
- Reworked the settings screen to fit the VISE sprite limit. The keyboard layout shows Q and E, navigation hints, the version and the full **by djsanttu** credit. Long lists scroll seven rows at a time.

### Install or upgrade

Download **DriveHelper-v0.17.2.zip**. The settings page requires the complete VISE UI Kit. For a fresh install, merge the ZIP's `scripts` folder into your active VODKA folder.

Upgrading from v0.16.1? Back up your settings and replace only `scripts/drive_helper.luau` to keep your current config. F7 works without editing the old file. See [installation and settings](https://github.com/sjaaksola/DriveHelper/blob/v0.17.2/README.md).

Physical controller input remains unverified.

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

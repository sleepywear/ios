<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/brand/dark/horizontal-480.png" />
    <img src="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/brand/light/horizontal-480.png" width="300" alt="sleepywear" />
  </picture>
</h1>

<p align="center">
  <a href="https://github.com/sleepywear/ios/actions/workflows/ci.yml"><img src="https://github.com/sleepywear/ios/actions/workflows/ci.yml/badge.svg?branch=dev" alt="iOS build and Rust tests" /></a>
  <a href="https://codecov.io/gh/sleepywear/ios"><img src="https://img.shields.io/codecov/c/github/sleepywear/ios/dev?label=Rust%20core" alt="Rust core coverage" /></a>
  <a href="https://github.com/sleepywear/ios/releases/latest"><img src="https://img.shields.io/github/v/release/sleepywear/ios?sort=semver" alt="Latest source release" /></a>
  <a href="https://github.com/sleepywear/ios/blob/dev/LICENSE"><img src="https://img.shields.io/badge/License-AGPL_v3-blue.svg" alt="AGPL v3 license" /></a>
  <a href="https://sleepywear.vercel.app"><img src="https://img.shields.io/badge/docs-sleepywear.vercel.app-blue" alt="sleepywear guides" /></a>
</p>

Read your Oura ring over Bluetooth on your iPhone. Explore sleep, heart rate and activity
with sample data, or pair your own ring. No account is required.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-sleep-dark.png" />
    <img src="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-sleep-light.png" width="29%" alt="sleepywear Sleep tab with sample data" />
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-heart-dark.png" />
    <img src="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-heart-light.png" width="29%" alt="sleepywear Heart tab with sample data" />
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-ring-dark.png" />
    <img src="https://raw.githubusercontent.com/sleepywear/sleepywear.github.io/da37b2ec1f32b7f97211bd70e35d68c329cf57bc/public/media/ios-ring-light.png" width="29%" alt="sleepywear Ring tab with sample data" />
  </picture>
</p>

<p align="center"><sub>Sleep, Heart and Ring with sample data.</sub></p>

The app uses [open-oura](https://github.com/sleepywear/open-oura) and
[open-health](https://github.com/sleepywear/open-health), sleepywear's forks of
Th0rgal's Rust libraries. It shares sleepypod's design language.

## Status

- Pair a factory-reset ring (mints the key on the phone, stored in the Keychain)
- Use an existing pairing key
- Sync the ring's history into a local SQLite database
- Factory-reset the ring, or forget it on this iPhone
- Sleep: a score out of 100 from four measured rows (time asleep, staying asleep, resting heart rate, HRV), crowns with their own screen (streaks, this week's steps, bests), night summary, stages when the ring reports them, vitals through the night, movement, a detail screen for each vital, week and month; pinch to zoom the time charts
- Heart: latest reading, hourly range over 24 hours, the last day's heart rate, HRV, blood oxygen and movement, the raw pulse waveform, nightly resting HR and HRV trends
- Activity: estimated steps, energy, intensity through the day
- Ring: battery history, a switch for each measurement the ring can run, and a raw data browser (every event type, decoded fields, SQLite and research CSV export)
- Rings that leave analysis to the phone: stages, efficiency and time asleep estimated, SpO2 read from direct percentage events, and breathing read from the heartbeat's rhythm
- Optional background sync (off by default; it costs battery on the iPhone and the ring)
- Optional files folder in iCloud Drive (database, nights, readings and activity as CSV), rewritten after every sync for other apps to import
- Sleep stage models: nights the ring didn't stage are estimated by built-in rules or a stage model (the bundled challenger, or your own sleepypod model imported in Settings), and every model is scored against the ring's own stages; see [docs/stage-models.md](docs/stage-models.md)
- Every figure the app works out is checked against published studies, with sources in the app (Settings › Methods & sources); see [docs/evidence.md](docs/evidence.md)

Not yet: Apple Health export, UI tests.

## Sample data and App Review

Welcome › **Explore with sample data** fills every screen with made-up nights and days, no
ring needed; a banner on each tab (and Settings) exits it. It ships in release builds so App
Review can see the app without an Oura ring. Suggested review note:

> sleepywear needs an Oura ring to read real data. To see every screen without one, tap
> "Explore with sample data" on the first screen. Tap "Exit" on the banner to leave it.

`-demo` on the command line starts in sample data, for screenshots.

## Build

Requires Xcode 26 and an iPhone on iOS 26 (the simulator works with sample data).

```sh
brew install xcodegen rustup
scripts/build-core.sh        # Rust ring core → Vendor/ (cargo fetches the pinned upstream crates)
xcodegen generate
open Sleepywear.xcodeproj    # or: xcodebuild -scheme Sleepywear -destination 'id=<device>' build
```

`Vendor/` and the generated `.xcodeproj` are not committed.

## Layout

- `core/` — `sleepywear-core`, our Rust crate: measurement control and the inputs for staging,
  breathing and SpO2 on nights the ring didn't analyse, plus a re-export of the ring core from
  the org's open-health and open-oura forks, so the app links one static library. `cargo test`
  runs its tests.
- `Sleepywear/Design` — theme colours and shared components
- `Sleepywear/Ring` — `RingLink` (CoreBluetooth transport), `RingStore` (pairing key and
  operations), `RingKeychain`, `CloudBackup`
- `Sleepywear/Data` — the summary models the screens draw
- `Sleepywear/Views` — onboarding, the four tabs, settings
- `scripts/build-core.sh` — builds the Rust core and its Swift bindings
- `scripts/make-icon.swift` — builds the app icon variants from the brand pack in `docs/brand/`

## Licence

[AGPL-3.0](LICENSE). The app is free; build it yourself from this source.

**App Store exception.** The copyright holder (Jonathan Ng) may also distribute compiled builds of sleepywear through Apple's App Store and TestFlight under Apple's terms, which the Free Software Foundation considers incompatible with the AGPL. This is permitted because the copyright holder grants it; it does not change the licence of the source, and it does not extend to anyone else's App Store builds. Contributors agree to the same grant for their changes — see [CONTRIBUTING.md](CONTRIBUTING.md).

The ring library the app links ([open-oura](https://github.com/sleepywear/open-oura) and [open-health](https://github.com/sleepywear/open-health), forks of Th0rgal's open_oura and open_health) is MIT licensed, the bundled IBM Plex Mono fonts are under the [SIL Open Font License 1.1](Sleepywear/Resources/Fonts/OFL.txt), and the bundled stage model's training data is ODC-By 1.0; see [NOTICE.md](NOTICE.md).

sleepywear is an independent project, not affiliated with, endorsed by, or sponsored by Oura Health Oy. Oura is a trademark of Oura Health Oy, named only to identify compatible hardware.

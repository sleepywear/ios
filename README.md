# sleepyring

An iOS app that pairs with an Oura ring and reads its data straight over Bluetooth.
No account, no cloud: the pairing key and the data stay on the iPhone.

Part of the sleepypod family; it shares sleepypod's design language (palette, IBM Plex
Mono eyebrows, grouped cards, Liquid Glass chrome).

## Status

- Pair a factory-reset ring (mints the key on the phone, stored in the Keychain)
- Use an existing pairing key
- Sync the ring's history into a local SQLite database
- Factory-reset the ring, or forget it on this iPhone

Not yet: charts and sleep/HR reports, background sync, tests, App Store icon polish.

## Build

```sh
brew install xcodegen
scripts/build-core.sh        # Rust ring core → Vendor/ (needs a sibling open_health checkout)
xcodegen generate
open Sleepyring.xcodeproj    # or: xcodebuild -scheme Sleepyring -destination 'id=<device>' build
```

`Vendor/` and the generated `.xcodeproj` are not committed.

## Layout

- `Sleepyring/Design` — theme colours and shared components
- `Sleepyring/Ring` — `RingLink` (CoreBluetooth transport), `RingStore` (pairing key and
  operations), `RingKeychain`
- `Sleepyring/Views` — onboarding, home, settings
- `scripts/build-core.sh` — builds the Rust core and its Swift bindings

## Licence

The app's source is AGPL-3.0 (see `LICENSE`). The ring core it links is third-party and
MIT licensed; see `NOTICE.md`. Not affiliated with Oura.

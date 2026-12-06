# Third-party notices

sleepywear's own source code (everything committed in this repository) is licensed
under the GNU Affero General Public License v3.0.

Our Rust crate in `core/` depends on these third-party crates, which cargo fetches at
build time; their source is not part of this repository:

- **open_oura** — https://github.com/Th0rgal/open_oura — MIT License.
  BLE protocol, sync, event decoders and analysis crates.
- **open_health** (`oura-core` crate) — https://github.com/Th0rgal/open_health — MIT License.
  The UniFFI surface over those crates, and the generated Swift bindings.

Fonts: **IBM Plex Mono**, © IBM Corp., SIL Open Font License 1.1
(`Sleepywear/Resources/Fonts/OFL.txt`).

Oura is a trademark of Oura Health Oy. This project is independent and not affiliated
with, endorsed by, or supported by Oura.

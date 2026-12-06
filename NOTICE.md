# Third-party notices

sleepywear's own source code (everything committed in this repository) is licensed
under the GNU Affero General Public License v3.0.

Our Rust crate in `core/` depends on these third-party crates, which cargo fetches at
build time from the sleepywear organisation's forks; their source is not part of this repository:

- **open_oura** by Th0rgal — https://github.com/Th0rgal/open_oura, forked at
  https://github.com/sleepywear/open-oura — MIT License.
  BLE protocol, sync, event decoders and analysis crates.
- **open_health** (`oura-core` crate) by Th0rgal — https://github.com/Th0rgal/open_health,
  forked at https://github.com/sleepywear/open-health — MIT License.
  The UniFFI surface over those crates, and the generated Swift bindings.

The bundled sleep stage model (`Sleepywear/Resources/StageModel/`) comes from sleepypod. It was
trained on "Motion and heart rate from a wrist-worn wearable and labeled sleep from
polysomnography" (Walch, 2019), PhysioNet, ODC-By 1.0, https://doi.org/10.13026/hmhs-py35,
after the method of ojwalch/sleep_classifiers (MIT License).

Fonts: **IBM Plex Mono**, © IBM Corp., SIL Open Font License 1.1
(`Sleepywear/Resources/Fonts/OFL.txt`).

Oura is a trademark of Oura Health Oy. This project is independent and not affiliated
with, endorsed by, or supported by Oura.

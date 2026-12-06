# Contributing

Thanks for helping with sleepywear. A few things to know before opening a pull request.

## Licensing of contributions

The source is [AGPL-3.0](LICENSE). Compiled builds may also be distributed by the copyright holder through the App Store under the exception described in the [Licence section of the README](README.md#licence). For that exception to keep working, the copyright holder must be able to grant Apple's distribution terms for every line in the binary.

So, by submitting a contribution you agree that:

1. You wrote it, or have the right to submit it, under the terms of the AGPL-3.0 (the [Developer Certificate of Origin](https://developercertificate.org)). Sign off each commit with `git commit -s`.
2. You grant Jonathan Ng a perpetual, worldwide, non-exclusive, royalty-free licence to distribute your contribution as part of sleepywear through the Apple App Store and TestFlight under Apple's terms, in addition to the AGPL-3.0.

Your contribution stays AGPL-3.0 for everyone else; this only lets an App Store build ship.

## Workflow

- Branch from `dev`; PRs target `dev`. `main` is release-only: merging `dev` into it tags a version and writes the GitHub release notes, through semantic-release, from conventional commit messages (`feat:`, `fix:`, `chore:` …).
- `scripts/build-core.sh` builds the Rust ring core, then `xcodegen generate` makes the project; the `.xcodeproj` is generated from `project.yml` and not committed.
- CI runs the Rust tests in `core/` (`cargo test`) and an unsigned iOS build; both must pass.
- Every PR needs a test plan, even if it is manual steps with a real ring.
- Every figure the app works out cites the study it follows (`Sleepywear/Data/Sources.swift`, `docs/evidence.md`); a new one needs its source too.
- Ring protocol and decoder fixes belong in [open-oura](https://github.com/sleepywear/open-oura) or [open-health](https://github.com/sleepywear/open-health); bump the pinned revision in `core/Cargo.toml` once they land.
- User-facing copy writes the brand as lowercase `sleepywear` and names Oura only to identify the ring it works with.

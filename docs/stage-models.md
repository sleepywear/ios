# Sleep stage models

The ring stages most nights itself, and those stages are shown as they are. For a night it
didn't stage (a flat battery is the usual cause) sleepywear can estimate stages two ways, and
never counts an estimate in the night's totals or score:

- **Rules**: open_health's signal staging (`oura_summary::stage_nights_from_signals`) over
  the ring's heart rate, HRV and movement, in 30-second epochs. Run by `core/src/staging.rs`
  so it matches the web dashboard.
- **A model**: the bundled challenger, or any model imported under Settings › Sleep stage models.

On nights the ring did stage, the Sleep tab shows how well the rules and each model agree with
it (share of epochs and Cohen's κ), and Settings totals that over every such night. That is how
a model earns trust on your own data before you rely on it.

## What a model sees

The same features sleepypod computes (`sleepypod-ios` `StageChallenger.swift`, `StageFeatures.swift`):
5-minute epochs from the start of the night, epochs without a heartbeat skipped, values z-scored
within the night. `core/src/staging.rs` reads each epoch's beats (the quality-gated green-LED
stream, else raw IBI), seconds of motion, the ring's 5-minute RMSSD values and its breathing
estimates; `Sleepywear/Data/Staging.swift` turns them into columns.

| Contract | Columns |
| --- | --- |
| challenger | `hrZ`, `hrStdZ`, `motionZ`, `nightFraction` |
| podNative | the four, plus `hrvRel`, `hrv15Rel`, `hr15StdRel`, `br15Std`, `motion15`, `minutesSinceBed` |

sleepypod's `podContext` contract leans on bed-sensor movement and is refused.

Classes are sleepypod's: 0 wake, 1 light, 2 deep, 3 REM.

## Importing

- **Portable model** (`.json`): sleepypod's `candidate.json` from `training/scripts/retrain-models.py`,
  a random forest as trees or a logistic regression as weights.
- **Core ML** (`.mlmodel`): choose it together with its `.card.json` (version, `featureContract`,
  `testVectors`). It is compiled on the phone.

Either is refused unless it uses one of the contracts above and reproduces every one of its
own test vectors. Imported models live in `Application Support/StageModels/`.

## The bundled challenger

`Sleepywear/Resources/StageModel/SleepStageChallenger.mlmodel` (from sleepypod): a 100-tree
forest trained on Apple Watch heart rate and wrist motion scored by polysomnography (Walch 2019,
PhysioNet, 31 people). Leave-one-subject-out κ 0.35 on that set. It is weak; treat its estimates
as a rough sketch and check its score against the ring in Settings.

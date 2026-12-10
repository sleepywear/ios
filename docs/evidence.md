# Evidence behind each figure

Every figure the app works out, or takes from the ring and shows, was checked against
published studies (December 2026). This file records what was checked, what changed in
the app, and what belongs in the shared Rust core (open_health / open_oura) instead.
The app shows the same methods and sources under Settings › Methods & sources and under
each vital's detail screen. Citations and DOIs are in `Sleepywear/Data/Sources.swift`.

## Changed in the app

| Figure | Before | Now | Evidence |
| --- | --- | --- | --- |
| Resting heart rate | Lowest single 5-min average (core) | Lowest mean of two back-to-back 5-min averages (10 min), as Oura samples its nightly low | Dial 2025; Kinnunen 2020 |
| Blood oxygen, night | Mean (core) | Median of readings, plus % of readings under 90% | Baumert 2020 (time below 90%) |
| Blood oxygen, day | Clamped to 85–100 | Ratios outside 0.40–1.45 dropped as artefacts; floor 70 | ISO 80601-2-61 test range; Nitzan 2014 |
| Breathing rate | "average" label | Labelled as the median it is; after 14 nights, a rise ≥ max(1, 2 SD) above the 30-night median is noted | Miller 2020; Natarajan 2021 |
| Skin temperature baseline | Median of up to 30 nights, from 3 | From 14 nights; deviations tiered 0.3 mild / 0.5 notable / 1.0 large | Maijala 2019; Smarr 2020 |
| Steps (estimated) | Flat 105/min at 2.5–7 MET, 150 above (core) | CADENCE-Adults regression, cadence = (MET + 6.6429) / 0.0954, capped at 150, none under 2.5 MET | Tudor-Locke 2020 |
| Active energy | (MET − 1) × kg / 60 (core) | (MET − 1) × resting kcal/day / 1440 | Byrne 2005 |
| Total energy | Full-day Schofield BMR + active (core) | Mifflin–St Jeor, only the elapsed part of today | Frankenfield 2005 |
| Distance | 0.762 m per step (core) | 0.43 × height | Schantz 2022 |
| Active minutes | 15-min buckets with mean MET ≥ 2.5 | Minutes at ≥ 3 MET | Piercy 2018 |
| Body figures | Core default (30 y, M, 178 cm, 75 kg), no way to change | Settings › You writes the core's `profile.json` | — |
| Restless stretches | Every 30-s window with ≥ 5 s motion | Two or more such windows in a row (our threshold, labelled as such) | Smith 2018 (no standard exists) |
| Sleep score | Ring's own score, shown when the ring staged the night | sleepywear's: time asleep 40 × min(asleep / 7 h, 1), staying asleep 20 × share of time in bed asleep, resting HR and HRV 10 ± 5 per SD from your usual (0–20); stages left out; provisional under 14 nights | Watson 2015; Ohayon 2017; Plews 2013; Buchheit 2014 |
| HRV and resting HR crowns | Beat the median of earlier nights | Clear median ± max(0.5 SD, 1) of up to 30 earlier nights (our threshold, labelled as such) | Plews 2013; Buchheit 2014 (fraction of individual variation; no evidence yet on which size matters) |
| Pulse waveform | Raw minus a 1-s moving average, upside down, 150 Hz assumed | Zero-phase Butterworth 0.5–15 Hz; turned so the steeper slope rises; rate timed per burst; noisy bursts flagged by skewness | Wolling 2021; Goda 2024; Jerve 2024; Elgendi 2016 |

Activity is recounted in Swift from `activity_information` (one MET a minute). Each event's
time marks the **end** of its run of minutes (events arrive n minutes apart with n values);
the core places them after the event instead.

The pulse-waveform skewness cut-off is 0.5, not Elgendi's 0: after turning the trace by slope,
pure noise scored up to about 0.3 in our tests and a clean synthetic beat about 1.8.

## Data display

- Sleep-stage colours failed the colour-blind check (REM and light sleep merged under
  deuteranopia, ΔE 2.4). The new `stage*` colours pass adjacent-pair checks in both modes
  (light worst ΔE 9.6, dark 8.3; normal-vision ≥ 15).
- Each row of a vitals timeline prints its range, and nightly trends label their highest and
  lowest nights, so values don't depend on scrubbing.
- Time-asleep bars carry a 7-hour reference line (Watson 2015).
- Estimated stage totals are spread over the whole stay in bed (each stage's share of staged
  epochs × time in bed), the same scaling as estimated time asleep, so REM + light + deep adds
  up to it. Epochs without heartbeats stay unstaged in the chart.
- The battery card shows days left by straight-line extrapolation of the drain since the last
  charge, once that run spans 3 hours and 2% or more; the header keeps the level.
- Bars are rounded only at the data end; lines are 2 pt.
- Notes give accuracy where it's known: stages (Svensson 2024; Robbins 2024), steps
  (Kristiansson 2023), heart rate and HRV (Dial 2025; Cao 2022).

## For the core (not changed here)

- SpO2 ignores the perfusion index. Studies discard PI < 0.5% and flag 0.5–1% (Gudelunas 2024),
  but the ring's PI scale is unconfirmed: check real nights before gating. Nightly values are
  clamped at 85, which hides the 70–85 range oximeters are tested over.
- Breathing windows are gated at 4–40/min; 6–30 is the evidence-based range (Natarajan 2021).
- Skin-temperature fallback is the mean of all samples; the median is more robust.
- Awakenings count every wake epoch; studies count ≥ 2 epochs (1 min), and Oura's wake
  specificity is only 48–75%.
- Sleep need learns from mean habitual sleep; the 75th percentile is closer to need
  (Klerman & Dijk 2005; Kitamura 2016).
- `activity_information` minutes are placed after the event time rather than before it.

## Not validated anywhere

- Oura SpO2 against arterial blood gas: no independent peer-reviewed study found.
- Oura heart rate while awake or moving: validations are in sleep or seated rest.
- Oura breathing rate against polysomnography: only a company blog post.

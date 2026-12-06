//! Inputs for staging a night without the ring's own hypnogram.
//!
//! Two stagers share them: open_health's rules over the ring's signals (the baseline, run
//! here so it stays identical to the web dashboard's), and any stage model the app loads,
//! which needs each 5-minute epoch's heart rate and movement to build its features.

use std::path::Path;

use oura_store::storage::Store;
use serde_json::{json, Value};

/// One night to stage, in the ring's own clock (deciseconds since boot).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct NightWindow {
    pub start_ds: i64,
    pub end_ds: i64,
    pub captured_unix: i64,
}

/// Stage models work on 5-minute epochs from bed entry (sleepypod's contract).
const EPOCH_DS: i64 = 3000;
const GREEN_IBI_QUALITY: u8 = 0x80;
const IBI_AND_AMPLITUDE: u8 = 0x60;
const MOTION: u8 = 0x47;
const HRV: u8 = 0x5d;
const SLEEP_PERIOD_INFO: u8 = 0x6a;
const SPO2: u8 = 0x6f;

/// For each night, `{start_ds, rules, epochs}`:
/// - `rules`: 30-second stage codes from open_health's signal stager (1 deep, 2 light,
///   3 REM, 4 wake), or null when the night is too short or has too little heart rate;
/// - `epochs`: every whole 5-minute epoch from `start_ds`, with the beats' mean and
///   population standard deviation, their count, the seconds of motion in it, the ring's
///   5-minute RMSSD values (`hrv`) and its breathing-rate estimates (`breath`) that fall in it,
///   the median blood oxygen of the ring's `spo2_event` percentages (`spo2`), and a breathing
///   rate read from the heartbeat (`rsa_breath`, see [`rsa_breath`]) for rings that don't
///   estimate breathing themselves.
///
/// Beats come from whichever stream covers more epochs: the quality-gated green-LED stream,
/// or the raw IBI stream with the same 30–240 bpm gate the core uses. Some rings send only
/// a scattering of green beats alongside a full raw stream.
#[uniffi::export]
pub fn night_staging_inputs_json(db_path: String, nights: Vec<NightWindow>) -> String {
    let ranges: Vec<[i64; 3]> = nights.iter().map(|n| [n.start_ds, n.end_ds, n.captured_unix]).collect();
    let rules = oura_summary::stage_nights_from_signals(Path::new(&db_path), &ranges)
        .and_then(|v| v.as_array().cloned())
        .unwrap_or_default();
    let events = Store::open_read_only(&db_path)
        .and_then(|store| store.decoded_events())
        .unwrap_or_default();
    let out: Vec<Value> = nights
        .iter()
        .enumerate()
        .map(|(index, night)| {
            json!({
                "start_ds": night.start_ds,
                "rules": rules.get(index).and_then(|r| r.get("stages")).cloned().unwrap_or(Value::Null),
                "epochs": epochs(night, &events),
            })
        })
        .collect();
    Value::Array(out).to_string()
}

fn epochs(night: &NightWindow, events: &[(i64, u8, String, i64)]) -> Vec<Value> {
    let count = ((night.end_ds - night.start_ds) / EPOCH_DS).max(0) as usize;
    if count == 0 {
        return Vec::new();
    }
    let mut green: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut raw: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut motion = vec![0.0; count];
    let mut hrv: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut breath: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut spo2: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut intervals: Vec<(i64, Vec<f64>)> = Vec::new();
    let end = night.start_ds + count as i64 * EPOCH_DS;
    let epoch_of = |ds: i64| (ds >= night.start_ds && ds < end).then(|| ((ds - night.start_ds) / EPOCH_DS) as usize);
    for (ds, tag, json, _) in events {
        // hrv_event packs several averages that walk back from its time, so it may reach into the night from after it.
        if *ds < night.start_ds || *ds >= end + if *tag == HRV { 6 * 3600 * 10 } else { 0 } {
            continue;
        }
        let Ok(v) = serde_json::from_str::<Value>(json) else { continue };
        if *tag == HRV {
            let step = (v["interval_min"].as_f64().unwrap_or(5.0) * 600.0) as i64;
            let values: Vec<f64> = v["rmssd_ms"].as_array().into_iter().flatten().filter_map(Value::as_f64).collect();
            for (i, rmssd) in values.iter().enumerate() {
                let at = ds - (values.len() - 1 - i) as i64 * step;
                if let (Some(epoch), true) = (epoch_of(at), *rmssd > 0.0) {
                    hrv[epoch].push(*rmssd);
                }
            }
            continue;
        }
        let Some(epoch) = epoch_of(*ds) else { continue };
        match *tag {
            GREEN_IBI_QUALITY | IBI_AND_AMPLITUDE => {
                let beats = v["hr_bpm"].as_array().into_iter().flatten().filter_map(Value::as_f64);
                let target = if *tag == GREEN_IBI_QUALITY { &mut green } else { &mut raw };
                target[epoch].extend(beats.filter(|bpm| (30.0..=240.0).contains(bpm)));
                if *tag == IBI_AND_AMPLITUDE {
                    intervals.push((*ds, v["ibi_ms"].as_array().into_iter().flatten().filter_map(Value::as_f64).collect()));
                }
            }
            // 70% is the floor oximeter accuracy is tested to (ISO 80601-2-61); lower is artefact.
            SPO2 => spo2[epoch].extend(
                v["spo2_percent"].as_array().into_iter().flatten().filter_map(Value::as_f64).filter(|p| (70.0..=100.0).contains(p)),
            ),
            MOTION => motion[epoch] += v["motion_seconds"].as_f64().unwrap_or(0.0),
            SLEEP_PERIOD_INFO => {
                // 6–30 breaths/min: outside it the ring's estimate is artefact (Natarajan 2021).
                if let Some(rate) = v["breath"].as_f64().filter(|r| (6.0..=30.0).contains(r)) {
                    breath[epoch].push(rate);
                }
            }
            _ => {}
        }
    }
    let covered = |stream: &[Vec<f64>]| stream.iter().filter(|b| !b.is_empty()).count();
    let beats = if covered(&green) >= covered(&raw) { green } else { raw };
    intervals.sort_by_key(|(ds, _)| *ds);
    let rsa = rsa_breath(night, count, &intervals);
    beats
        .iter()
        .zip(motion)
        .enumerate()
        .map(|(index, (bpm, motion))| {
            let (hrv, breath) = (&hrv[index], &breath[index]);
            let mean = if bpm.is_empty() { 0.0 } else { bpm.iter().sum::<f64>() / bpm.len() as f64 };
            let std = if bpm.len() < 2 {
                0.0
            } else {
                (bpm.iter().map(|b| (b - mean) * (b - mean)).sum::<f64>() / bpm.len() as f64).sqrt()
            };
            json!({
                "offset_s": index as i64 * EPOCH_DS / 10,
                "beats": bpm.len(),
                "hr_mean": mean,
                "hr_std": std,
                "motion": motion,
                "hrv": hrv,
                "breath": breath,
                "spo2": median(spo2[index].clone()),
                "rsa_breath": rsa[index],
            })
        })
        .collect()
}

fn median(mut values: Vec<f64>) -> Option<f64> {
    if values.is_empty() {
        return None;
    }
    values.sort_by(f64::total_cmp);
    let mid = values.len() / 2;
    Some(if values.len() % 2 == 0 { (values[mid - 1] + values[mid]) / 2.0 } else { values[mid] })
}

/// Breathing rate from the heartbeat, for each epoch. The heart quickens on each breath in and
/// slows on each breath out (respiratory sinus arrhythmia), so the strongest rhythm in the
/// beat-to-beat intervals between 6 and 30 a minute is the breathing rate (Schäfer & Kratky 2008).
///
/// Two-minute windows a minute apart, resampled at 4 Hz, detrended and Hann-windowed. A window
/// counts only when one rhythm clearly leads (12% or more of the band's power, not at its edge,
/// where slower blood-pressure waves leak in); an epoch takes the median of the windows centred in it.
fn rsa_breath(night: &NightWindow, count: usize, intervals: &[(i64, Vec<f64>)]) -> Vec<Option<f64>> {
    const WINDOW_S: f64 = 120.0;
    const STEP_S: f64 = 60.0;
    const RATE_HZ: f64 = 4.0;
    const SAMPLES: usize = (WINDOW_S * RATE_HZ) as usize;

    // Runs of back-to-back beats, timed by adding up their intervals: event stamps jitter by about a
    // second, which would smear a rhythm this slow. A run restarts where the stamps and the beats
    // disagree by more than 3 s, i.e. beats went missing.
    let mut runs: Vec<Vec<(f64, f64)>> = Vec::new();
    let mut previous: Option<i64> = None;
    let mut t = 0.0;
    for (ds, ibis) in intervals {
        let span = ibis.iter().sum::<f64>() / 1000.0;
        if previous.is_none_or(|p| ((ds - p) as f64 / 10.0 - span).abs() > 3.0) {
            runs.push(Vec::new());
            t = (ds - night.start_ds) as f64 / 10.0 - span;
        }
        let run = runs.last_mut().expect("a run was just pushed");
        for ibi in ibis {
            t += ibi / 1000.0;
            run.push((t, ibi / 1000.0));
        }
        previous = Some(*ds);
    }

    let frequencies: Vec<f64> = (0..=80).map(|i| 0.1 + i as f64 * 0.005).collect();
    let hann: Vec<f64> =
        (0..SAMPLES).map(|k| 0.5 - 0.5 * (2.0 * std::f64::consts::PI * k as f64 / (SAMPLES - 1) as f64).cos()).collect();
    let basis: Vec<Vec<(f64, f64)>> = frequencies
        .iter()
        .map(|f| {
            (0..SAMPLES)
                .map(|k| {
                    let angle = 2.0 * std::f64::consts::PI * f * k as f64 / RATE_HZ;
                    (angle.cos(), angle.sin())
                })
                .collect()
        })
        .collect();

    let mut rates: Vec<Vec<f64>> = vec![Vec::new(); count];
    let mut samples = vec![0.0; SAMPLES];
    for run in runs {
        // Intervals outside 30–200 bpm, or 20% off the one before (a missed or extra beat), are dropped.
        let clean: Vec<(f64, f64)> = run
            .iter()
            .enumerate()
            .filter(|(i, (_, ibi))| (0.3..=2.0).contains(ibi) && (*i == 0 || (ibi - run[i - 1].1).abs() < 0.2 * run[i - 1].1))
            .map(|(_, beat)| *beat)
            .collect();
        let (Some(first), Some(last)) = (clean.first(), clean.last()) else { continue };
        let mut start = first.0;
        while start + WINDOW_S <= last.0 {
            let from = clean.partition_point(|b| b.0 < start);
            let to = clean.partition_point(|b| b.0 < start + WINDOW_S);
            let window = &clean[from..to];
            let centre = start + WINDOW_S / 2.0;
            start += STEP_S;
            // At least 36 beats a minute, so a window with gaps in it doesn't count.
            if window.len() < (WINDOW_S * 0.6) as usize {
                continue;
            }
            let mut j = 0;
            for (k, sample) in samples.iter_mut().enumerate() {
                let at = window[0].0 + k as f64 / RATE_HZ;
                while j + 1 < window.len() && window[j + 1].0 < at {
                    j += 1;
                }
                let (a, b) = (window[j], window[(j + 1).min(window.len() - 1)]);
                *sample = if b.0 > a.0 { a.1 + (b.1 - a.1) * ((at - a.0) / (b.0 - a.0)).clamp(0.0, 1.0) } else { a.1 };
            }
            // Least-squares line through the window, removed so slow drift doesn't swamp the band.
            let mid = (SAMPLES - 1) as f64 / 2.0;
            let mean = samples.iter().sum::<f64>() / SAMPLES as f64;
            let slope = samples.iter().enumerate().map(|(k, s)| (k as f64 - mid) * (s - mean)).sum::<f64>()
                / (0..SAMPLES).map(|k| (k as f64 - mid).powi(2)).sum::<f64>();
            for (k, sample) in samples.iter_mut().enumerate() {
                *sample = (*sample - mean - slope * (k as f64 - mid)) * hann[k];
            }
            let power: Vec<f64> = basis
                .iter()
                .map(|row| {
                    let (re, im) = row.iter().zip(&samples).fold((0.0, 0.0), |(re, im), ((c, s), x)| (re + c * x, im + s * x));
                    re * re + im * im
                })
                .collect();
            let total: f64 = power.iter().sum();
            let (peak, strongest) = power.iter().enumerate().fold((0, 0.0), |best, (i, p)| if *p > best.1 { (i, *p) } else { best });
            if total <= 0.0 || strongest / total < 0.12 || peak == 0 || peak == power.len() - 1 {
                continue;
            }
            let epoch = (centre * 10.0) as i64 / EPOCH_DS;
            if let Some(slot) = rates.get_mut(epoch as usize) {
                slot.push(frequencies[peak] * 60.0);
            }
        }
    }
    rates.into_iter().map(median).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Beats whose intervals swing with a 15-a-minute rhythm, sent six to an event like the ring does.
    fn breathing_beats(breaths_per_minute: f64, seconds: f64) -> Vec<(i64, Vec<f64>)> {
        let mut events = Vec::new();
        let (mut t, mut pending) = (0.0, Vec::new());
        while t < seconds {
            let ibi = 1.0 + 0.05 * (2.0 * std::f64::consts::PI * breaths_per_minute / 60.0 * t).sin();
            t += ibi;
            pending.push(ibi * 1000.0);
            if pending.len() == 6 {
                events.push(((t * 10.0) as i64, std::mem::take(&mut pending)));
            }
        }
        events
    }

    #[test]
    fn rsa_breath_finds_the_breathing_rhythm() {
        let night = NightWindow { start_ds: 0, end_ds: 18_000, captured_unix: 0 };
        let rates = rsa_breath(&night, 6, &breathing_beats(15.0, 1_800.0));
        let found: Vec<f64> = rates.into_iter().flatten().collect();
        assert!(found.len() >= 4, "only {} epochs estimated", found.len());
        assert!(found.iter().all(|r| (r - 15.0).abs() <= 0.6), "{found:?}");
    }

    #[test]
    fn rsa_breath_skips_a_steady_heartbeat() {
        let night = NightWindow { start_ds: 0, end_ds: 18_000, captured_unix: 0 };
        let steady: Vec<(i64, Vec<f64>)> = (1..300).map(|i| (i * 60, vec![1000.0; 6])).collect();
        assert!(rsa_breath(&night, 6, &steady).iter().all(Option::is_none));
    }
}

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

/// For each night, `{start_ds, rules, epochs}`:
/// - `rules`: 30-second stage codes from open_health's signal stager (1 deep, 2 light,
///   3 REM, 4 wake), or null when the night is too short or has too little heart rate;
/// - `epochs`: every whole 5-minute epoch from `start_ds`, with the beats' mean and
///   population standard deviation, their count, the seconds of motion in it, the ring's
///   5-minute RMSSD values (`hrv`) and its breathing-rate estimates (`breath`) that fall in it.
///
/// Beats come from the quality-gated green-LED stream when the night has any, otherwise
/// from the raw IBI stream with the same 30–240 bpm gate the core uses.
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
            }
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
    let beats = if green.iter().any(|b| !b.is_empty()) { green } else { raw };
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
            })
        })
        .collect()
}

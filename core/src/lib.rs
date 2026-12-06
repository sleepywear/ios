//! sleepywear's own additions to the ring core.
//!
//! The upstream `oura-core` crate pairs, syncs and summarises, but has no way to switch
//! the ring's measurements on. A ring paired outside the vendor's app starts with most of
//! them off, so this crate adds that: read each measurement's mode, and set it.
//!
//! `oura-core`'s UniFFI surface is re-exported, so the app links one static library.

use std::sync::Arc;

use oura_link::transport::Transport;
use oura_link::OuraClient;
use oura_protocol::protocol::{feature, feature_mode};
use tokio::sync::broadcast;

mod staging;
pub use staging::{night_staging_inputs_json, NightWindow};

uniffi::setup_scaffolding!();
oura_core::uniffi_reexport_scaffolding!();

/// Swift implements this to send one request frame over CoreBluetooth.
#[uniffi::export(callback_interface)]
pub trait RingWriter: Send + Sync {
    fn write(&self, data: Vec<u8>);
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum MeasurementError {
    #[error("{0}")]
    Failed(String),
}

/// A measurement the ring can run in the background while worn. Prefixed because Swift's
/// Foundation already has a `Measurement`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum RingMeasurement {
    DaytimeHeartRate,
    BloodOxygen,
    RealSteps,
    ExerciseHeartRate,
    CardioPpg,
}

impl RingMeasurement {
    /// In the order the vendor's app enables them: exercise heart rate needs real steps.
    pub const ALL: [RingMeasurement; 5] = [
        RingMeasurement::DaytimeHeartRate,
        RingMeasurement::BloodOxygen,
        RingMeasurement::RealSteps,
        RingMeasurement::ExerciseHeartRate,
        RingMeasurement::CardioPpg,
    ];

    /// The ring's feature id (`SetFeatureMode` / `GetFeatureStatus`).
    fn id(self) -> u8 {
        match self {
            RingMeasurement::DaytimeHeartRate => feature::DAYTIME_HR,
            RingMeasurement::BloodOxygen => feature::SPO2,
            RingMeasurement::RealSteps => 0x0b,
            RingMeasurement::ExerciseHeartRate => feature::EXERCISE_HR,
            RingMeasurement::CardioPpg => 0x0d,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum MeasurementState {
    On,
    Off,
    /// The ring didn't answer for this measurement: its firmware doesn't offer it.
    Unavailable,
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct MeasurementStatus {
    pub measurement: RingMeasurement,
    pub state: MeasurementState,
}

/// Reads and sets measurements over a link Swift has already connected.
#[derive(uniffi::Object)]
pub struct MeasurementSession {
    tx: broadcast::Sender<Vec<u8>>,
    writer: Arc<dyn RingWriter>,
}

struct FfiTransport {
    tx: broadcast::Sender<Vec<u8>>,
    writer: Arc<dyn RingWriter>,
}

#[async_trait::async_trait]
impl Transport for FfiTransport {
    async fn write(&self, data: &[u8]) -> oura_link::Result<()> {
        self.writer.write(data.to_vec());
        Ok(())
    }
    fn subscribe(&self) -> broadcast::Receiver<Vec<u8>> {
        self.tx.subscribe()
    }
}

#[uniffi::export(async_runtime = "tokio")]
impl MeasurementSession {
    #[uniffi::constructor]
    pub fn new(writer: Box<dyn RingWriter>) -> Arc<Self> {
        let (tx, _) = broadcast::channel(1024);
        Arc::new(Self {
            tx,
            writer: Arc::from(writer),
        })
    }

    /// Swift pushes each inbound BLE notification frame here.
    pub fn push_frame(&self, data: Vec<u8>) {
        let _ = self.tx.send(data);
    }

    /// The mode of every measurement, as the ring itself reports it.
    pub async fn read(&self, key_hex: String) -> Result<Vec<MeasurementStatus>, MeasurementError> {
        let client = self.authenticated(&key_hex).await?;
        Ok(read_all(&client).await)
    }

    /// Switch one measurement on or off, then report where every measurement stands.
    ///
    /// Turning exercise heart rate on also turns real steps on: the ring needs the step
    /// detector running to recognise a workout.
    pub async fn set(
        &self,
        key_hex: String,
        measurement: RingMeasurement,
        on: bool,
    ) -> Result<Vec<MeasurementStatus>, MeasurementError> {
        let client = self.authenticated(&key_hex).await?;
        let mode = if on { feature_mode::AUTOMATIC } else { feature_mode::OFF };
        if on && measurement == RingMeasurement::ExerciseHeartRate {
            let _ = client.set_feature_mode(RingMeasurement::RealSteps.id(), mode).await;
        }
        client
            .set_feature_mode(measurement.id(), mode)
            .await
            .map_err(|e| MeasurementError::Failed(format!("the ring refused the change: {e}")))?;
        Ok(read_all(&client).await)
    }

    /// Switch every measurement on. A measurement the ring refuses is left as it was and
    /// shows up as such in the returned statuses, so one refusal doesn't stop the rest.
    pub async fn enable_all(&self, key_hex: String) -> Result<Vec<MeasurementStatus>, MeasurementError> {
        let client = self.authenticated(&key_hex).await?;
        for measurement in RingMeasurement::ALL {
            let _ = client.set_feature_mode(measurement.id(), feature_mode::AUTOMATIC).await;
        }
        Ok(read_all(&client).await)
    }
}

impl MeasurementSession {
    async fn authenticated(&self, key_hex: &str) -> Result<OuraClient<FfiTransport>, MeasurementError> {
        let key = parse_key(key_hex)
            .ok_or_else(|| MeasurementError::Failed("auth key must be 32 hex chars".into()))?;
        let client = OuraClient::new(FfiTransport {
            tx: self.tx.clone(),
            writer: self.writer.clone(),
        });
        client
            .authenticate(&key)
            .await
            .map_err(|e| MeasurementError::Failed(format!("the ring rejected the pairing key: {e}")))?;
        Ok(client)
    }
}

async fn read_all(client: &OuraClient<FfiTransport>) -> Vec<MeasurementStatus> {
    let mut statuses = Vec::with_capacity(RingMeasurement::ALL.len());
    for measurement in RingMeasurement::ALL {
        let state = match client.feature_status(measurement.id()).await {
            Ok(status) => state_of(status.mode),
            Err(_) => MeasurementState::Unavailable,
        };
        statuses.push(MeasurementStatus { measurement, state });
    }
    statuses
}

/// Any mode other than off means the ring is producing the data.
fn state_of(mode: u8) -> MeasurementState {
    if mode == feature_mode::OFF {
        MeasurementState::Off
    } else {
        MeasurementState::On
    }
}

fn parse_key(hex: &str) -> Option<[u8; 16]> {
    let hex = hex.trim();
    if hex.len() != 32 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let mut key = [0u8; 16];
    for (i, byte) in key.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&hex[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(key)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_must_be_32_hex_chars() {
        assert_eq!(parse_key("00112233445566778899aabbccddeeff").map(|k| k[15]), Some(0xff));
        assert!(parse_key("0011").is_none());
        assert!(parse_key("zz112233445566778899aabbccddeeff").is_none());
    }

    #[test]
    fn exercise_heart_rate_is_enabled_after_real_steps() {
        let order = RingMeasurement::ALL;
        let steps = order.iter().position(|m| *m == RingMeasurement::RealSteps).unwrap();
        let exercise = order.iter().position(|m| *m == RingMeasurement::ExerciseHeartRate).unwrap();
        assert!(steps < exercise);
    }

    #[test]
    fn only_mode_off_reads_as_off() {
        assert_eq!(state_of(feature_mode::OFF), MeasurementState::Off);
        assert_eq!(state_of(feature_mode::AUTOMATIC), MeasurementState::On);
        assert_eq!(state_of(feature_mode::CONNECTED_LIVE), MeasurementState::On);
    }
}

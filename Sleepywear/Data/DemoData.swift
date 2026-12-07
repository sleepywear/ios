import Foundation

/// Synthetic nights for the sample-data mode (Welcome › Explore with sample data), which
/// App Review uses without a ring. `-demo` on the command line turns it on, for screenshots.
enum DemoData {
    static let launchedForDemo = ProcessInfo.processInfo.arguments.contains("-demo")

    /// What the Ring tab and Settings show about the sample ring.
    static func snapshot(now: Date = .now) -> RingSnapshot {
        var snapshot = RingSnapshot()
        snapshot.serial = "SAMPLE"
        snapshot.hardware = "Gen 3"
        snapshot.firmware = "2.9.34"
        snapshot.lastSync = now.addingTimeInterval(-12 * 60)
        snapshot.totalEvents = 48213
        return snapshot
    }

    static func make(now: Date = .now) throws -> RingData {
        var generator = SystemRandomNumberGenerator()
        func noise(_ spread: Double) -> Double { Double.random(in: -spread...spread, using: &generator) }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let ymd = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)

        var nights: [[String: Any]] = []
        var daily: [String: Any] = [:]
        var profile: [String: Any] = [:]
        var staging: [Double: NightStagingInputs] = [:]
        // Night 3 is missing, and last night loses vitals for a stretch, so the hatching shows.
        for back in 0..<9 where back != 3 {
            let wakeDay = today.addingTimeInterval(Double(-back) * 86400)
            let start = wakeDay.addingTimeInterval(-3600 * 1.2 + noise(1800)).timeIntervalSince1970
            let end = wakeDay.addingTimeInterval(3600 * 6.8 + noise(1800)).timeIntervalSince1970
            func lane(every step: Double, _ value: (Double) -> Double) -> [[Double]] {
                stride(from: start + step, to: end, by: step)
                    .filter { back != 0 || !(0.42...0.52).contains(($0 - start) / (end - start)) }
                    .map { [$0, value(($0 - start) / (end - start))] }
            }
            // A plausible cycle: descend to deep early, more REM towards morning.
            let epochs = Int((end - start) / 30)
            let stages = (0..<epochs).map { index -> Int in
                let phase = Double(index % 180) / 180, late = Double(index) / Double(epochs)
                if index < 16 || (index % 180 == 0 && index > 0) { return 4 }
                if phase < 0.25 { return 2 }
                if phase < 0.25 + 0.35 * (1 - late) { return 1 }
                if phase > 0.78 - 0.2 * late { return 3 }
                return 2
            }
            let rhr = 47 + noise(3)
            // What the core would hand a stager: the rules mostly agree with the ring, and each 5-minute epoch's
            // beats run slow and steady in deep sleep, faster and more varied in REM and awake.
            staging[start] = NightStagingInputs(
                rules: stages.map { Double.random(in: 0...1, using: &generator) < 0.25 ? [2, 2, 3, 1][Int.random(in: 0...3, using: &generator)] : $0 },
                epochs: stride(from: 0, to: stages.count - 9, by: 10).map { first in
                    let stage = stages[first + 5]
                    let (lift, spread, moving): (Double, Double, Double) = switch stage {
                    case 1: (-4, 1.2, 0)
                    case 3: (5, 4.5, 0)
                    case 4: (12, 6, Double.random(in: 4...40, using: &generator))
                    default: (0, 2.2, Double.random(in: 0...1, using: &generator) < 0.15 ? Double.random(in: 1...8, using: &generator) : 0)
                    }
                    return NightStagingInputs.Epoch(offsetS: Double(first) * 30, beats: 60, hrMean: rhr + 6 + lift + noise(2),
                                                    hrStd: spread + abs(noise(1)), motion: moving)
                })
            nights.append([
                "wake_ymd": wakeDay.formatted(ymd), "start_unix": start, "end_unix": end,
                "in_bed_h": (end - start) / 3600, "hrv_ms": (58 + noise(9)).rounded(), "rhr": rhr.rounded(),
                "skin_temp": 34.6 + noise(0.4), "spo2_mean": 96, "breath_rate": 14.2 + noise(0.8),
                // Night 2 wasn't staged by the ring (a flat battery does this), so the estimates show.
                "stages_full": back == 2 ? [] : stages, "efficiency": 91,
                "metrics": ["asleep_min": (end - start) / 60 * 0.91, "sol_min": 8, "waso_min": 31, "awakenings": 3],
                "sleep_score": ["score": (82 + noise(8)).rounded()],
                "series_t": [
                    "hr": lane(every: 300) { rhr + 14 * pow(1 - $0, 2) + 3 * sin($0 * 28) + noise(1.5) },
                    "hrv": lane(every: 300) { 44 + 26 * $0 + 8 * sin($0 * 22) + noise(4) },
                    "spo2": lane(every: 240) { _ in 96 + noise(1.2) },
                    "breath": lane(every: 300) { 14.2 + 0.8 * sin($0 * 9) + noise(0.4) },
                    "temp": lane(every: 600) { 34.1 + 0.8 * sin($0 * 3.1) + noise(0.05) },
                    "motion": lane(every: 120) { _ in Double.random(in: 0...1, using: &generator) < 0.12 ? Double.random(in: 3...22, using: &generator) : 0 },
                ],
            ])
            let key = wakeDay.formatted(ymd)
            let steps = (7200 + noise(3200)).rounded()
            daily[key] = ["active_kcal": (steps * 0.045).rounded(), "total_kcal": (1720 + steps * 0.045).rounded(),
                          "steps": steps, "distance_m": steps * 0.762]
            profile[key] = (0..<96).map { bucket -> Double in
                guard (28...88).contains(bucket) else { return 0 }
                let walk = [34, 35, 50, 51, 72, 73, 74].contains(bucket) ? 2.6 : 0
                return max(0, 0.35 + walk + noise(0.3))
            }
        }
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        var hours: [[String: Any]] = []
        for back in (0..<24).reversed() where back != 9 && back != 10 {
            let date = hourStart.addingTimeInterval(Double(-back) * 3600)
            let asleep = (0..<7).contains(calendar.component(.hour, from: date))
            let mid: Double = (asleep ? 50 : 72) + noise(6)
            let low: Double = mid - (asleep ? 3 : 9)
            let high: Double = mid + (asleep ? 5 : 22)
            hours.append(["unix": date.timeIntervalSince1970, "low": low.rounded(), "high": high.rounded(), "median": mid.rounded()])
        }
        let nowUnix = now.timeIntervalSince1970
        var battery: [[Double]] = []
        for index in 0..<60 {
            battery.append([nowUnix - Double(60 - index) * 3600, 100 - Double(index % 34) * 1.6])
        }
        let summary: [String: Any] = [
            "nights": nights,
            "vitals": ["hr": ["latest": 61, "at_unix": nowUnix - 240]],
            "device": [
                "firmware": "1.5.1", "battery_pct": 74, "total_events": 48213,
                "battery_history": battery,
                "measuring": [["name": "Daytime HR", "on": true], ["name": "SpO2", "on": true], ["name": "Exercise HR", "on": false]],
            ],
            "activity_daily": daily, "activity_profile": profile,
        ]
        var data = try RingData.decode(summary: String(decoding: JSONSerialization.data(withJSONObject: summary), as: UTF8.self),
                                       hourly: String(decoding: JSONSerialization.data(withJSONObject: ["hours": hours]), as: UTF8.self))
        data.staging = staging
        // The last day outside of sleep: heart rate that rises with the day and dips at night,
        // the ring's HRV averages while still, movement in bursts, and an hour off for charging.
        let dayStart = nowUnix - 24 * 3600
        func asleep(_ unix: Double) -> Bool { (0..<7).contains(calendar.component(.hour, from: Date(timeIntervalSince1970: unix))) }
        let charging = (nowUnix - 10 * 3600)...(nowUnix - 9 * 3600)
        let times = stride(from: dayStart, to: nowUnix, by: 300).filter { !charging.contains($0) }
        data.day = DayVitals(
            heartRate: times.map { VitalPoint(date: Date(timeIntervalSince1970: $0), value: (asleep($0) ? 52 : 74) + noise(asleep($0) ? 3 : 10)) },
            hrv: times.filter(asleep).map { VitalPoint(date: Date(timeIntervalSince1970: $0), value: 58 + noise(12)) },
            spo2: times.filter(asleep).map { VitalPoint(date: Date(timeIntervalSince1970: $0), value: min(100, 96 + noise(1.5))) },
            // Still windows report zero, as the ring's do, so only the charging hour reads as no data.
            movement: times.map { unix in
                VitalPoint(date: Date(timeIntervalSince1970: unix), value: Double.random(in: 0...1, using: &generator) < (asleep(unix) ? 0.08 : 0.4)
                           ? Double.random(in: 2...30, using: &generator) : 0)
            },
            // Four ten-second bursts overnight: a beat at ~54 bpm with its reflected wave, over slow drift.
            pulseWaves: (0..<4).map { burst in
                let start = today.addingTimeInterval(3600 * (1.5 + Double(burst) * 1.4))
                let rate = 54 + noise(4)
                return PulseWave(start: start, samples: (0..<1500).map { index in
                    let t = Double(index) / PulseWave.nominalRate
                    let phase = (t * rate / 60).truncatingRemainder(dividingBy: 1)
                    // A steep systolic rise and a slower fall, as a real pulse has; the sensor reads it upside down.
                    let beat = exp(-pow((phase - 0.15) / (phase < 0.15 ? 0.04 : 0.1), 2)) + 0.35 * exp(-pow((phase - 0.45) / 0.08, 2))
                    return 52_000 + 900 * sin(t * 0.7) - 1400 * beat + noise(25)
                })
            })
        return data
    }
}

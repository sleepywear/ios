import Foundation
import OuraCore

/// One reading on a chart's time axis.
struct VitalPoint: Identifiable, Sendable, Equatable {
    let date: Date
    let value: Double
    var id: Date { date }

    /// Splits readings wherever the ring stopped reporting, so a line never bridges missing data.
    static func runs(_ points: [VitalPoint]) -> [[VitalPoint]] {
        guard points.count > 1 else { return points.isEmpty ? [] : [points] }
        let gaps = zip(points.dropFirst(), points).map { $0.date.timeIntervalSince($1.date) }.sorted()
        let limit = max(gaps[gaps.count / 2] * 3, 600)
        var runs: [[VitalPoint]] = [[points[0]]]
        for (previous, point) in zip(points, points.dropFirst()) {
            if point.date.timeIntervalSince(previous.date) > limit { runs.append([]) }
            runs[runs.count - 1].append(point)
        }
        return runs
    }

    /// Stretches of the domain with no readings: between runs, and at either end when the ring started late or stopped early.
    static func gaps(_ points: [VitalPoint], in domain: ClosedRange<Date>) -> [ClosedRange<Date>] {
        let runs = runs(points)
        guard let first = runs.first?.first, let last = runs.last?.last else { return [domain] }
        var gaps = zip(runs, runs.dropFirst()).compactMap { previous, next -> ClosedRange<Date>? in
            guard let end = previous.last?.date, let start = next.first?.date, end < start else { return nil }
            return end...start
        }
        let slack: TimeInterval = 20 * 60
        if first.date.timeIntervalSince(domain.lowerBound) > slack { gaps.insert(domain.lowerBound...first.date, at: 0) }
        if domain.upperBound.timeIntervalSince(last.date) > slack { gaps.append(last.date...domain.upperBound) }
        return gaps
    }

    static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        let sorted = values.sorted()
        guard let last = sorted.last else { return 0 }
        let position = fraction * Double(sorted.count - 1)
        let lower = sorted[Int(position)]
        let upper = Int(position) + 1 < sorted.count ? sorted[Int(position) + 1] : last
        return lower + (upper - lower) * (position - position.rounded(.down))
    }
}

enum SleepStage: Int, CaseIterable, Sendable {
    case deep = 1, light, rem, wake

    /// Top-to-bottom lane order, as in Apple Health and sleepypod.
    static let display: [SleepStage] = [.wake, .rem, .light, .deep]

    var label: String {
        switch self {
        case .wake: "Awake"
        case .rem: "REM"
        case .light: "Light"
        case .deep: "Deep"
        }
    }
}

struct StageSegment: Sendable, Equatable {
    let stage: SleepStage
    let start: Date
    let end: Date
}

/// The summary the ring core computes from the synced database. Every field the app doesn't
/// strictly need is optional, so a core that adds or drops a key can't blank the whole screen.
struct Summary: Decodable, Sendable {
    struct Night: Decodable, Sendable, Identifiable {
        struct Metrics: Decodable, Sendable {
            var asleepMin: Double?
            var solMin: Double?
            var wasoMin: Double?
            var awakenings: Double?
        }
        struct Score: Decodable, Sendable { var score: Double? }
        struct Series: Decodable, Sendable {
            var hr, hrv, temp, spo2, motion: [[Double]]?
            /// Filled in by the app, from the ring's breathing estimates or the heartbeat's rhythm.
            var breath: [[Double]]?
        }

        var wakeYmd: String
        var startUnix: Double
        var endUnix: Double
        var inBedH: Double?
        var hrvMs: Double?
        var rhr: Double?
        var skinTemp: Double?
        var spo2Mean: Double?
        var breathRate: Double?
        /// True when `breathRate` was read from the heartbeat because the ring sent none.
        var breathFromHeartbeat: Bool?
        var stagesFull: [Int]?
        var efficiency: Double?
        var metrics: Metrics?
        var sleepScore: Score?
        var seriesT: Series?
        /// The night on the ring's own clock, so the core can find its events again.
        var startDs: Int64?
        var endDs: Int64?
        var capturedUnix: Int64?

        var id: Double { startUnix }
        var start: Date { Date(timeIntervalSince1970: startUnix) }
        var end: Date { Date(timeIntervalSince1970: endUnix) }
        var inBedSeconds: Int { Int(endUnix - startUnix) }
        var asleepSeconds: Int? { metrics?.asleepMin.map { Int($0 * 60) } }

        func points(_ lane: KeyPath<Series, [[Double]]?>) -> [VitalPoint] {
            (seriesT?[keyPath: lane] ?? []).compactMap {
                $0.count == 2 ? VitalPoint(date: Date(timeIntervalSince1970: $0[0]), value: $0[1]) : nil
            }
        }

        /// The night's middle reading, which one stray sample can't drag the way it drags the core's mean.
        var spo2Typical: Double? {
            let readings = points(\.spo2).map(\.value)
            return readings.count >= 10 ? VitalPoint.percentile(readings, 0.5).rounded() : spo2Mean
        }

        /// The lowest heart rate held for ten minutes: the lowest mean of two back-to-back five-minute
        /// averages, as Oura samples its nightly low (Dial 2025). The core takes the single lowest
        /// five-minute average, which noise pulls down.
        var sustainedLowestHR: Double? {
            let hr = points(\.hr)
            return zip(hr, hr.dropFirst())
                .filter { $1.date.timeIntervalSince($0.date) <= 6 * 60 }
                .map { ($0.value + $1.value) / 2 }
                .min()
        }

        /// The ring's own staging, one code per 30-second epoch from the start of the night.
        var stageSegments: [StageSegment] {
            var segments: [StageSegment] = []
            for (index, code) in (stagesFull ?? []).enumerated() {
                guard let stage = SleepStage(rawValue: code) else { continue }
                let start = self.start.addingTimeInterval(Double(index) * 30)
                if let last = segments.last, last.stage == stage, last.end == start {
                    segments[segments.count - 1] = StageSegment(stage: stage, start: last.start, end: start.addingTimeInterval(30))
                } else {
                    segments.append(StageSegment(stage: stage, start: start, end: start.addingTimeInterval(30)))
                }
            }
            return segments
        }
    }

    struct Vitals: Decodable, Sendable {
        struct Latest: Decodable, Sendable {
            var latest: Double?
            var atUnix: Double?
        }
        var hr: Latest?
    }

    struct Device: Decodable, Sendable {
        struct Feature: Decodable, Sendable, Identifiable {
            var name: String
            var on: Bool
            var id: String { name }
        }
        var firmware: String?
        var hardwareId: String?
        var batteryPct: Double?
        var batteryHistory: [[Double]]?
        var measuring: [Feature]?
        var totalEvents: Double?
    }

    struct ActivityDay: Decodable, Sendable {
        var activeKcal: Double?
        var totalKcal: Double?
        var steps: Double?
        var distanceM: Double?
        /// Minutes at 3 METs or more. The app works this out itself; the core doesn't report it.
        var activeMinutes: Int?
    }

    var nights: [Night]
    var vitals: Vitals?
    var device: Device?
    var activityDaily: [String: ActivityDay]?
    var activityProfile: [String: [Double]]?

    /// One night per wake date, newest first. The longest stay in bed wins, so a nap never
    /// stands in for the night.
    var mainNights: [Night] {
        Dictionary(grouping: nights, by: \.wakeYmd)
            .compactMap { $0.value.max { $0.inBedSeconds < $1.inBedSeconds } }
            .sorted { $0.startUnix > $1.startUnix }
    }

    /// Local calendar days that have activity, oldest first.
    var activityDays: [(day: Date, key: String, totals: ActivityDay)] {
        (activityDaily ?? [:]).compactMap { key, totals in
            Self.day(key).map { ($0, key, totals) }
        }
        .sorted { $0.day < $1.day }
    }

    static func day(_ ymd: String) -> Date? {
        try? Date(ymd, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash))
    }
}

/// Heart rate by hour: the range most beats fell in, for a day-long view.
struct HourlyHeart: Decodable, Sendable {
    struct Hour: Decodable, Sendable, Identifiable {
        var unix: Double
        var low: Double
        var high: Double
        var median: Double
        var id: Double { unix }
        var date: Date { Date(timeIntervalSince1970: unix) }
    }
    var hours: [Hour]
}

/// The last day's vitals, awake or asleep, read straight from the ring's events: heart rate
/// (the same quality-gated estimates the hourly bars use), the ring's own HRV averages, blood
/// oxygen, and movement. Skin temperature is left out: the ring's daytime temperature stream
/// mixes in its own and the room's, and only the sleep stream is calibrated as skin.
struct DayVitals: Sendable {
    var heartRate: [VitalPoint] = []
    var hrv: [VitalPoint] = []
    var spo2: [VitalPoint] = []
    var movement: [VitalPoint] = []
    var pulseWaves: [PulseWave] = []

    var isEmpty: Bool { heartRate.isEmpty && hrv.isEmpty && spo2.isEmpty && movement.isEmpty }

    fileprivate struct Events: Decodable {
        struct Event: Decodable {
            var name: String
            var unixS: Double?
            var decoded: Decoded?
        }
        struct Decoded: Decodable {
            var hrBpm: [Double]?
            var rmssdMs: [Double]?
            var intervalMin: Double?
            var motionSeconds: Double?
            var r: [Double]?
            var spo2Percent: [Double]?
            var ppgSamples: [Double]?
            var absoluteMarkers: Int?
        }
        var events: [Event]
    }

    nonisolated static func load(dbPath: String, hours: Double = 24) -> DayVitals {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func events(_ name: String, limit: UInt32) -> [Events.Event] {
            (try? decoder.decode(Events.self, from: Data(eventsJson(dbPath: dbPath, nameFilter: name, limit: limit).utf8)))?.events ?? []
        }
        let beats = events("green_ibi_quality_event", limit: 8000)
        let averages = events("hrv_event", limit: 2000)
        let motion = events("motion_event", limit: 3000)
        let oxygen = events("spo2_r_pi_event", limit: 3000)
        // Newer rings send percentages directly, one a second, thirteen to an event.
        let percentages = events("spo2_event", limit: 7000)
        let newest = (beats + averages + motion + oxygen + percentages).compactMap(\.unixS).max() ?? Date.now.timeIntervalSince1970
        let cutoff = newest - hours * 3600

        var heart: [(Double, Double)] = [], hrv: [(Double, Double)] = []
        for event in beats {
            guard let at = event.unixS, at >= cutoff else { continue }
            for bpm in event.decoded?.hrBpm ?? [] where (30...240).contains(bpm) { heart.append((at, bpm)) }
        }
        for event in averages {
            guard let at = event.unixS, at >= cutoff, let decoded = event.decoded else { continue }
            // Each value is an `interval_min` average; the event's time marks the last one.
            let step = (decoded.intervalMin ?? 5) * 60
            func place(_ values: [Double]) -> [(Double, Double)] {
                values.enumerated().map { (at - Double(values.count - 1 - $0.offset) * step, $0.element) }.filter { $0.1 > 0 }
            }
            heart += place(decoded.hrBpm ?? []).filter { (30...240).contains($0.1) }
            hrv += place(decoded.rmssdMs ?? [])
        }
        let moved = motion.compactMap { event -> VitalPoint? in
            guard let at = event.unixS, at >= cutoff, let seconds = event.decoded?.motionSeconds else { return nil }
            return VitalPoint(date: Date(timeIntervalSince1970: at), value: seconds)
        }
        // The ring reports a red/infrared ratio; Oura's calibration turns it into a percentage. Ratios
        // outside 0.40–1.45 (above 100% or below about 70%) are artefacts, not readings, so they're
        // dropped rather than pinned to an edge. The floor is 70, where oximeter accuracy is tested
        // (ISO 80601-2-61), not the core's 85, which would hide real dips (Nitzan 2014).
        let saturation = oxygen.flatMap { event -> [(Double, Double)] in
            guard let at = event.unixS, at >= cutoff else { return [] }
            return (event.decoded?.r ?? []).filter { (0.40...1.45).contains($0) }
                .map { r in (at, min(max(105.2 - 5.1 * r - 13.4 * r * r, 70), 100)) }
        } + percentages.flatMap { event -> [(Double, Double)] in
            guard let at = event.unixS, at >= cutoff else { return [] }
            return (event.decoded?.spo2Percent ?? []).filter { (70...100).contains($0) }.map { (at, $0) }
        }
        return DayVitals(heartRate: buckets(heart, seconds: 300), hrv: buckets(hrv, seconds: 300),
                         spo2: buckets(saturation, seconds: 300), movement: moved.sorted { $0.date < $1.date },
                         pulseWaves: PulseWave.bursts(events("cva_raw_ppg_data", limit: 600)))
    }

    fileprivate typealias Event = Events.Event

    /// The median of each bucket, so a burst of beat estimates draws as one point, not a smear.
    static func buckets(_ samples: [(Double, Double)], seconds: Double) -> [VitalPoint] {
        Dictionary(grouping: samples) { ($0.0 / seconds).rounded(.down) }
            .map { bucket, values in
                VitalPoint(date: Date(timeIntervalSince1970: bucket * seconds + seconds / 2),
                           value: VitalPoint.percentile(values.map(\.1), 0.5))
            }
            .sorted { $0.date < $1.date }
    }
}

/// One burst of the ring's raw pulse waveform: about ten seconds of light readings from its
/// optical sensor, recorded when the pulse waveform measurement is on (mostly overnight).
struct PulseWave: Sendable, Identifiable {
    let start: Date
    let samples: [Double]
    /// Readings a second, timed from the burst's own records when they span long enough to tell.
    var samplesPerSecond = Self.nominalRate
    var id: Date { start }

    /// The fallback: Oura's own model takes 1,500 samples as one ten-second segment.
    static let nominalRate = 150.0
    var seconds: Double { Double(samples.count) / samplesPerSecond }

    /// Groups events less than two seconds apart into bursts, newest last, keeping the last eight.
    fileprivate static func bursts(_ events: [DayVitals.Event]) -> [PulseWave] {
        let ordered = events.compactMap { event in
            event.unixS.flatMap { at in event.decoded.map { (at, $0) } }
        }
        .sorted { $0.0 < $1.0 }
        var bursts: [(start: Double, last: Double, samples: [Double], firstCount: Int, lastCount: Int)] = []
        for (at, decoded) in ordered {
            var samples = decoded.ppgSamples ?? []
            guard !samples.isEmpty else { continue }
            if let current = bursts.last, at - current.last < 2 {
                // A record without an absolute marker continues from the previous one's last value.
                if (decoded.absoluteMarkers ?? 0) == 0, let carry = current.samples.last {
                    samples = samples.map { $0 + carry }
                }
                bursts[bursts.count - 1].samples += samples
                bursts[bursts.count - 1].last = at
                bursts[bursts.count - 1].lastCount = samples.count
            } else {
                bursts.append((at, at, samples, samples.count, samples.count))
            }
        }
        return bursts.suffix(8).filter { $0.samples.count >= 300 }
            .map { burst in
                // Between the first record's time and the last's lie all the readings but one record's
                // worth, whichever end the ring stamps; average the two readings of that.
                let span = burst.last - burst.start
                let between = Double(2 * burst.samples.count - burst.firstCount - burst.lastCount) / 2
                let rate = span >= 1 ? between / span : 0
                return PulseWave(start: Date(timeIntervalSince1970: burst.start), samples: burst.samples,
                                 samplesPerSecond: (50...400).contains(rate) ? rate : nominalRate)
            }
    }
}

/// Everything the data screens draw, read from the database in one pass off the main actor.
struct RingData: Sendable {
    var summary: Summary
    var hourly: HourlyHeart?
    var day = DayVitals()
    /// Rules and model inputs for each night, keyed by `startUnix`.
    var staging: [Double: NightStagingInputs] = [:]

    enum LoadError: LocalizedError {
        case core(String)
        var errorDescription: String? {
            if case .core(let message) = self { message } else { nil }
        }
    }

    nonisolated static func load(dbPath: String) throws -> RingData {
        let offset = Int64((Double(TimeZone.current.secondsFromGMT()) / 3600).rounded())
        var data = try decode(summary: summaryJson(dbPath: dbPath, tzOffset: offset),
                              hourly: hourlyHrJson(dbPath: dbPath, tzOffset: offset, days: 7))
        data.day = DayVitals.load(dbPath: dbPath)
        data.staging = NightStagingInputs.load(dbPath: dbPath, nights: data.summary.nights)
        for index in data.summary.nights.indices {
            if let inputs = data.staging[data.summary.nights[index].startUnix] { data.summary.nights[index].fillGaps(from: inputs) }
        }
        // The core's step and energy sums use a flat cadence, a fixed stride and a whole day of
        // resting energy; recount each day from the ring's minutes instead (see `ActivityMath`).
        let body = BodyProfile.load(dbPath: dbPath) ?? BodyProfile()
        if data.summary.activityDaily == nil { data.summary.activityDaily = [:] }
        for (key, totals) in ActivityMath.days(ActivityMath.minutes(dbPath: dbPath), body: body) {
            data.summary.activityDaily?[key] = Summary.ActivityDay(activeKcal: totals.activeKcal.rounded(), totalKcal: totals.totalKcal.rounded(),
                                                                   steps: totals.steps, distanceM: totals.distanceM.rounded(),
                                                                   activeMinutes: totals.activeMinutes)
        }
        return data
    }

    nonisolated static func decode(summary: String, hourly: String) throws -> RingData {
        struct Failure: Decodable { var error: String }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        if let failure = try? decoder.decode(Failure.self, from: Data(summary.utf8)) {
            throw LoadError.core(failure.error)
        }
        var decoded = try decoder.decode(Summary.self, from: Data(summary.utf8))
        for index in decoded.nights.indices {
            let night = decoded.nights[index]
            if let sustained = night.sustainedLowestHR { decoded.nights[index].rhr = sustained.rounded() }
        }
        return RingData(summary: decoded, hourly: try? decoder.decode(HourlyHeart.self, from: Data(hourly.utf8)))
    }
}

enum Format {
    /// "7h 05m"
    static func duration(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    /// "7.4h", for labels too narrow for a full duration.
    static func hours(_ seconds: Int) -> String {
        String(format: "%.1fh", Double(seconds) / 3600)
    }

    /// "8.2k" above a thousand, the number itself below.
    static func compact(_ value: Double) -> String {
        value >= 1000 ? String(format: "%.1fk", value / 1000) : String(format: "%.0f", value)
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func number(_ value: Double?, decimals: Int = 0) -> String {
        value.map { String(format: "%.\(decimals)f", $0) } ?? "—"
    }

    /// Skin temperature in the unit the person's region uses.
    static func temperature(celsius: Double?) -> (value: String, unit: String) {
        let fahrenheit = Locale.current.measurementSystem == .us
        guard let celsius else { return ("—", fahrenheit ? "°F" : "°C") }
        return (String(format: "%.1f", fahrenheit ? celsius * 9 / 5 + 32 : celsius), fahrenheit ? "°F" : "°C")
    }

    static func distance(meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}

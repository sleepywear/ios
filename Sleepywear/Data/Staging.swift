import Foundation
import SleepywearCore

/// What it takes to stage a night without the ring: the rules stager's verdict, and the 5-minute heart
/// rate and movement a stage model's features are built from. Read by the Rust core in one pass.
struct NightStagingInputs: Sendable {
    struct Epoch: Sendable, Decodable {
        /// Seconds from the start of the night.
        var offsetS: Double
        var beats: Int
        var hrMean: Double
        var hrStd: Double
        /// Seconds of movement in the epoch.
        var motion: Double
        /// The ring's 5-minute RMSSD averages and its breathing-rate estimates that fall in the epoch.
        var hrv: [Double] = []
        var breath: [Double] = []
    }

    /// 30-second stage codes from open_health's signal stager, nil when it couldn't run.
    var rules: [Int]?
    var epochs: [Epoch]

    private struct Row: Decodable {
        var startDs: Int64
        var rules: [Int]?
        var epochs: [Epoch]
    }

    /// Inputs for every night the core can place on the ring's clock, keyed by `startUnix`.
    nonisolated static func load(dbPath: String, nights: [Summary.Night]) -> [Double: NightStagingInputs] {
        let placed = nights.compactMap { night -> (Summary.Night, NightWindow)? in
            guard let start = night.startDs, let end = night.endDs, let captured = night.capturedUnix else { return nil }
            return (night, NightWindow(startDs: start, endDs: end, capturedUnix: captured))
        }
        guard !placed.isEmpty else { return [:] }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let json = nightStagingInputsJson(dbPath: dbPath, nights: placed.map(\.1))
        guard let rows = try? decoder.decode([Row].self, from: Data(json.utf8)), rows.count == placed.count else { return [:] }
        return Dictionary(zip(placed, rows).map { ($0.0.startUnix, NightStagingInputs(rules: $1.rules, epochs: $1.epochs)) },
                          uniquingKeysWith: { first, _ in first })
    }
}

/// A stage model's inputs, computed exactly as sleepypod does so its models run unchanged on ring data:
/// 5-minute epochs from bed entry, epochs without a beat skipped. The ring records everything both of
/// sleepypod's ring-compatible contracts need; its "pod context" contract leans on bed-sensor movement and isn't.
enum StageFeatures {
    static let epochSeconds: TimeInterval = 300

    enum Contract: String, CaseIterable, Sendable {
        /// The bundled challenger's four: per-night z-scores of mean heart rate, heart-rate spread and
        /// ln(1 + movement), and how far through the night the epoch starts.
        case challenger
        /// The challenger's four plus HRV against the night's median (this epoch and the 15 minutes around it),
        /// 15-minute heart-rate spread against the night's, 15-minute breathing spread, 15-minute movement,
        /// and minutes since bed.
        case podNative

        var columns: [String] {
            switch self {
            case .challenger: ["hrZ", "hrStdZ", "motionZ", "nightFraction"]
            case .podNative: Contract.challenger.columns + ["hrvRel", "hrv15Rel", "hr15StdRel", "br15Std", "motion15", "minutesSinceBed"]
            }
        }

        static func matching(_ columns: [String]) -> Contract? { allCases.first { $0.columns == columns } }
    }

    struct Row: Sendable {
        let offset: TimeInterval
        let values: [String: Double]
    }

    static func rows(_ inputs: NightStagingInputs, nightSeconds: TimeInterval, contract: Contract) -> [Row] {
        let epochs = inputs.epochs
        let keptIndices = epochs.indices.filter { epochs[$0].beats > 0 }
        guard nightSeconds >= epochSeconds, !keptIndices.isEmpty else { return [] }
        let kept = keptIndices.map { epochs[$0] }
        let hrZ = zScores(kept.map(\.hrMean))
        let hrStdZ = zScores(kept.map(\.hrStd))
        let motionZ = zScores(kept.map { log(1 + $0.motion) })

        // Night-wide denominators for the pod-native ratios, over every beat and every HRV average in bed.
        let beats = epochs.reduce(0) { $0 + $1.beats }
        let hrSum = epochs.reduce(0.0) { $0 + $1.hrMean * Double($1.beats) }
        let hrSquares = epochs.reduce(0.0) { $0 + Double($1.beats) * ($1.hrStd * $1.hrStd + $1.hrMean * $1.hrMean) }
        let nightHRStd = beats > 0 ? max(hrSquares / Double(beats) - pow(hrSum / Double(beats), 2), 0).squareRoot() : 0
        let nightHRVMedian = median(epochs.flatMap(\.hrv))
        func ratio(_ value: Double, _ denominator: Double) -> Double { denominator > 0 && denominator.isFinite ? value / denominator : 0 }

        return keptIndices.enumerated().map { position, index in
            let epoch = epochs[index]
            var values: [String: Double] = [
                "hrZ": hrZ[position], "hrStdZ": hrStdZ[position], "motionZ": motionZ[position],
                "nightFraction": epoch.offsetS / nightSeconds,
            ]
            if contract == .podNative {
                // ±450 s around the epoch's middle is exactly it and its two neighbours.
                let window = epochs[max(0, index - 1)...min(epochs.count - 1, index + 1)]
                let hrv15 = window.flatMap(\.hrv), breath15 = window.flatMap(\.breath)
                let n = window.reduce(0) { $0 + $1.beats }
                let sum = window.reduce(0.0) { $0 + $1.hrMean * Double($1.beats) }
                let squares = window.reduce(0.0) { $0 + Double($1.beats) * ($1.hrStd * $1.hrStd + $1.hrMean * $1.hrMean) }
                let hr15Std = n < 2 ? 0 : max(squares / Double(n) - pow(sum / Double(n), 2), 0).squareRoot()
                values["hrvRel"] = epoch.hrv.isEmpty ? 0 : ratio(mean(epoch.hrv), nightHRVMedian)
                values["hrv15Rel"] = hrv15.isEmpty ? 0 : ratio(mean(hrv15), nightHRVMedian)
                values["hr15StdRel"] = n < 2 ? 0 : ratio(hr15Std, nightHRStd)
                values["br15Std"] = breath15.count < 2 ? 0 : populationStd(breath15)
                values["motion15"] = log(1 + window.reduce(0.0) { $0 + $1.motion })
                values["minutesSinceBed"] = epoch.offsetS / 60
            }
            return Row(offset: epoch.offsetS, values: values)
        }
    }

    static func mean(_ values: [Double]) -> Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

    static func populationStd(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let average = mean(values)
        return (values.reduce(0) { $0 + ($1 - average) * ($1 - average) } / Double(values.count)).squareRoot()
    }

    static func median(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : VitalPoint.percentile(values, 0.5)
    }

    static func zScores(_ values: [Double]) -> [Double] {
        let average = mean(values), std = populationStd(values)
        return values.map { std == 0 ? 0 : ($0 - average) / std }
    }
}

/// How a night was staged when the ring didn't, and how either estimate compares with the ring when it did.
enum Staging {
    /// A model's classes: 0 wake, 1 light, 2 deep, 3 REM (sleepypod's order).
    static func stage(forClass label: Int64) -> SleepStage? {
        switch label {
        case 0: .wake
        case 1: .light
        case 2: .deep
        case 3: .rem
        default: nil
        }
    }

    /// The model's stage for each 5-minute epoch it could score, keyed by offset from the night's start.
    static func modelStages(_ inputs: NightStagingInputs, night: Summary.Night, classifier: any SleepStageClassifying,
                            contract: StageFeatures.Contract) -> [(offset: TimeInterval, stage: SleepStage)] {
        StageFeatures.rows(inputs, nightSeconds: night.endUnix - night.startUnix, contract: contract).compactMap { row in
            (try? classifier.predict(row.values)).flatMap { stage(forClass: $0.classLabel) }.map { (row.offset, $0) }
        }
    }

    static func segments(_ epochs: [(offset: TimeInterval, stage: SleepStage)], from start: Date, length: TimeInterval) -> [StageSegment] {
        var segments: [StageSegment] = []
        for epoch in epochs {
            let begin = start.addingTimeInterval(epoch.offset), end = begin.addingTimeInterval(length)
            if let last = segments.last, last.stage == epoch.stage, last.end == begin {
                segments[segments.count - 1] = StageSegment(stage: epoch.stage, start: last.start, end: end)
            } else {
                segments.append(StageSegment(stage: epoch.stage, start: begin, end: end))
            }
        }
        return segments
    }

    static func ruleSegments(_ codes: [Int], from start: Date) -> [StageSegment] {
        segments(codes.enumerated().compactMap { index, code in SleepStage(rawValue: code).map { (Double(index) * 30, $0) } },
                 from: start, length: 30)
    }

    /// Agreement with the ring's own stages: the share of epochs that match and Cohen's κ, which discounts
    /// the agreement chance alone would give.
    struct Agreement: Sendable, Equatable {
        var epochs = 0
        var matches = 0
        /// Counts by (ring, estimate) class.
        var table: [[Int]] = Array(repeating: Array(repeating: 0, count: 4), count: 4)

        mutating func add(ring: SleepStage, estimate: SleepStage) {
            epochs += 1
            if ring == estimate { matches += 1 }
            table[ring.rawValue - 1][estimate.rawValue - 1] += 1
        }

        static func + (lhs: Agreement, rhs: Agreement) -> Agreement {
            var sum = lhs
            sum.epochs += rhs.epochs
            sum.matches += rhs.matches
            for row in 0..<4 { for column in 0..<4 { sum.table[row][column] += rhs.table[row][column] } }
            return sum
        }

        var accuracy: Double? { epochs > 0 ? Double(matches) / Double(epochs) : nil }

        var kappa: Double? {
            guard epochs > 0 else { return nil }
            let n = Double(epochs)
            let expected = (0..<4).reduce(0.0) { sum, k in
                sum + Double(table[k].reduce(0, +)) * Double(table.reduce(0) { $0 + $1[k] }) / (n * n)
            }
            return expected < 1 ? (accuracy! - expected) / (1 - expected) : nil
        }
    }

    /// The rules' 30-second codes against the ring's, epoch for epoch.
    static func agreement(rules: [Int], ring: [Int]) -> Agreement {
        var result = Agreement()
        for (estimate, truth) in zip(rules, ring) {
            if let estimate = SleepStage(rawValue: estimate), let truth = SleepStage(rawValue: truth) { result.add(ring: truth, estimate: estimate) }
        }
        return result
    }

    /// A model's 5-minute epochs against the ring's most common stage over the same five minutes.
    static func agreement(model: [(offset: TimeInterval, stage: SleepStage)], ring: [Int]) -> Agreement {
        var result = Agreement()
        for epoch in model {
            let first = Int(epoch.offset / 30)
            guard first < ring.count else { continue }
            let block = ring[first..<min(first + 10, ring.count)].compactMap(SleepStage.init(rawValue:))
            let counts = Dictionary(grouping: block, by: { $0 }).mapValues(\.count)
            if let truth = counts.max(by: { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) })?.key { result.add(ring: truth, estimate: epoch.stage) }
        }
        return result
    }
}

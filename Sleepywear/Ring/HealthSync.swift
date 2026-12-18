import Foundation
import HealthKit

/// Writes the ring's nights and days to Apple Health after every sync: sleep and its stages, heart
/// rate, resting heart rate, blood oxygen, breathing, steps, active energy and walking distance.
/// It reads nothing back.
///
/// HRV is left out: the ring measures RMSSD, and Health only holds SDNN, a different measure.
///
/// Each write replaces sleepywear's own samples from a moment on rather than adding to them, so a
/// night the ring re-analyses, or today's steps as they grow, never count twice.
enum HealthSync {
    enum Failure: LocalizedError {
        case denied
        var errorDescription: String? {
            "Health access is off. Turn it on in Settings › Privacy & Security › Health › sleepywear."
        }
    }

    nonisolated static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private nonisolated static let store = HKHealthStore()
    private nonisolated static let sleep = HKCategoryType(.sleepAnalysis)
    private nonisolated static let types: Set<HKSampleType> = Set(
        [HKQuantityTypeIdentifier.heartRate, .restingHeartRate, .oxygenSaturation, .respiratoryRate,
         .stepCount, .activeEnergyBurned, .distanceWalkingRunning].map { HKQuantityType($0) } + [sleep]
    )

    /// Which stretch of history a sample came from. Each is replaced from its own moment on.
    private nonisolated static let fromKey = "SleepywearFrom"
    /// "ring", or "rules estimate" when the ring didn't stage the night (as in nights.csv).
    private nonisolated static let stagesKey = "SleepywearStagesFrom"

    /// Health's permission sheet the first time; at once afterwards, whatever was chosen.
    nonisolated static func requestAccess() async throws {
        try await store.requestAuthorization(toShare: types, read: [])
    }

    /// True once every type was refused. iOS shows its sheet only once, so the way back is the Settings app.
    nonisolated static var isDenied: Bool {
        types.allSatisfy { store.authorizationStatus(for: $0) == .sharingDenied }
    }

    /// Replaces sleepywear's samples starting at or after `since` with ones made from `data`.
    nonisolated static func write(_ data: RingData, since: Date) async throws {
        let allowed = types.filter { store.authorizationStatus(for: $0) == .sharingAuthorized }
        guard !allowed.isEmpty else { throw Failure.denied }
        for group in groups(data, since: since) {
            let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForObjects(from: .default()),
                HKQuery.predicateForSamples(withStart: group.from, end: nil, options: .strictStartDate),
                HKQuery.predicateForObjects(withMetadataKey: fromKey, allowedValues: [group.name]),
            ])
            for type in group.types where allowed.contains(type) {
                _ = try await store.deleteObjects(of: type, predicate: mine)
            }
            let samples = group.samples.filter { allowed.contains($0.sampleType) }
            for start in stride(from: 0, to: samples.count, by: 2000) {
                try await store.save(Array(samples[start..<min(start + 2000, samples.count)]))
            }
        }
    }

    private struct Group {
        let name: String
        let from: Date
        let types: Set<HKSampleType>
        var samples: [HKSample] = []
    }

    private nonisolated static func groups(_ data: RingData, since: Date) -> [Group] {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let device = HKDevice(name: "Oura ring", manufacturer: "Oura", model: data.summary.device?.hardwareId,
                              hardwareVersion: data.summary.device?.hardwareId, firmwareVersion: data.summary.device?.firmware,
                              softwareVersion: nil, localIdentifier: nil, udiDeviceIdentifier: nil)
        func quantity(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double, at start: Date, to end: Date? = nil,
                      into group: inout Group) {
            guard start >= group.from else { return }
            group.samples.append(HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: value),
                                                  start: start, end: end ?? start, device: device, metadata: [fromKey: group.name]))
        }

        let nights = data.summary.mainNights
        var night = Group(name: "night", from: since, types: [sleep, HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate),
                                                              HKQuantityType(.oxygenSaturation), HKQuantityType(.respiratoryRate)])
        for each in nights {
            let ring = each.stageSegments
            let segments = ring.isEmpty ? data.staging[each.startUnix].map { Staging.estimate($0, night: each, model: nil) } ?? [] : ring
            let metadata: [String: Any] = [fromKey: night.name, stagesKey: ring.isEmpty ? "rules estimate" : "ring"]
            if each.start >= since {
                night.samples.append(HKCategorySample(type: sleep, value: HKCategoryValueSleepAnalysis.inBed.rawValue,
                                                      start: each.start, end: each.end, device: device, metadata: metadata))
            }
            for segment in segments where segment.start >= since {
                night.samples.append(HKCategorySample(type: sleep, value: category(segment.stage).rawValue,
                                                      start: segment.start, end: segment.end, device: device, metadata: metadata))
            }
            for point in each.points(\.hr) { quantity(.heartRate, perMinute, point.value, at: point.date, into: &night) }
            for point in each.points(\.spo2) { quantity(.oxygenSaturation, .percent(), point.value / 100, at: point.date, into: &night) }
            for point in each.points(\.breath) { quantity(.respiratoryRate, perMinute, point.value, at: point.date, into: &night) }
            if let rhr = each.rhr { quantity(.restingHeartRate, perMinute, rhr, at: each.end, into: &night) }
        }

        // The day's heart rate covers only the last 24 hours, so it is replaced from its first reading,
        // not from `since`: older daytime readings already in Health stay. Readings in a night are the night's.
        let daytime = data.day.heartRate.filter { point in !nights.contains { $0.start...$0.end ~= point.date } }
        var day = Group(name: "day", from: max(since, daytime.first?.date ?? .distantFuture), types: [HKQuantityType(.heartRate)])
        for point in daytime { quantity(.heartRate, perMinute, point.value, at: point.date, into: &day) }

        var activity = Group(name: "activity", from: since, types: [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned),
                                                                    HKQuantityType(.distanceWalkingRunning)])
        for (start, _, totals) in data.summary.activityDays {
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: start) else { continue }
            let end = min(next, .now)
            guard end > start else { continue }
            if let steps = totals.steps, steps > 0 { quantity(.stepCount, .count(), steps.rounded(), at: start, to: end, into: &activity) }
            if let kcal = totals.activeKcal, kcal > 0 { quantity(.activeEnergyBurned, .kilocalorie(), kcal, at: start, to: end, into: &activity) }
            if let meters = totals.distanceM, meters > 0 { quantity(.distanceWalkingRunning, .meter(), meters, at: start, to: end, into: &activity) }
        }
        return [night, day, activity]
    }

    private nonisolated static func category(_ stage: SleepStage) -> HKCategoryValueSleepAnalysis {
        switch stage {
        case .deep: .asleepDeep
        case .light: .asleepCore
        case .rem: .asleepREM
        case .wake: .awake
        }
    }
}

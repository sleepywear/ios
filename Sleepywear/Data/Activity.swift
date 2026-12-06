import Foundation
import OuraCore

/// The body the energy and distance estimates scale to. Kept next to the database as the
/// core's `profile.json`, so the core's own estimates read the same figures.
struct BodyProfile: Codable, Sendable, Equatable {
    enum Sex: String, Codable, CaseIterable, Sendable { case female = "F", male = "M", other = "O" }

    var sex: Sex = .other
    var age: Double = 35
    var heightM: Double = 1.70
    var weightKg: Double = 70
    var ringSize: Double = 10

    /// The core's keys.
    enum CodingKeys: String, CodingKey {
        case sex, age, heightM = "height_m", weightKg = "weight_kg", ringSize = "ring_size"
    }

    static func url(dbPath: String) -> URL {
        URL(filePath: dbPath).deletingLastPathComponent().appending(path: "profile.json")
    }

    /// nil until the person has entered their own figures.
    nonisolated static func load(dbPath: String) -> BodyProfile? {
        (try? Data(contentsOf: url(dbPath: dbPath))).flatMap { try? JSONDecoder().decode(BodyProfile.self, from: $0) }
    }

    nonisolated func save(dbPath: String) throws {
        try JSONEncoder().encode(self).write(to: Self.url(dbPath: dbPath), options: .atomic)
    }

    /// Resting energy a day: Mifflin–St Jeor, the most accurate of the common equations in
    /// non-obese and obese adults (Frankenfield 2005). "Other" takes the midpoint of the two.
    var restingKcalPerDay: Double {
        let base = 10 * weightKg + 625 * heightM - 5 * age
        return switch sex {
        case .male: base + 5
        case .female: base - 161
        case .other: base - 78
        }
    }

    /// Walking step length, about 43% of height (Schantz 2022).
    var stepLengthM: Double { 0.43 * heightM }
}

/// A day's movement worked out minute by minute from the ring's activity readings (one MET a minute).
struct ActivityTotals: Sendable, Equatable {
    var minutes = 0
    var steps: Double = 0
    var activeKcal: Double = 0
    var totalKcal: Double = 0
    var distanceM: Double = 0
    /// Minutes at moderate or vigorous intensity, 3 METs or more (Piercy 2018).
    var activeMinutes = 0
}

enum ActivityMath {
    /// Walking cadence for an intensity, from the CADENCE-Adults regression MET = −6.6429 + 0.0954 × cadence
    /// (Tudor-Locke 2020), capped at 150 steps/min. Under 2.5 METs counts as not walking.
    static func stepsPerMinute(met: Double) -> Double {
        met < 2.5 ? 0 : min(150, ((met + 6.6429) / 0.0954).rounded())
    }

    /// Energy above rest in a minute: METs past 1, scaled to this person's own resting rate rather
    /// than the 1 kcal/kg/h standard, which overstates rest by about a fifth (Byrne 2005).
    static func activeKcal(met: Double, body: BodyProfile) -> Double {
        max(met - 1, 0) * body.restingKcalPerDay / 1440
    }

    /// Totals per local day (`yyyy-MM-dd`). Resting energy counts only the part of a day that has
    /// passed: up to now for today, the whole day before that.
    static func days(_ minutes: [(date: Date, met: Double)], body: BodyProfile, now: Date = .now) -> [String: ActivityTotals] {
        let calendar = Calendar.current
        var days: [String: ActivityTotals] = [:]
        for minute in minutes {
            let key = Self.key(minute.date)
            var day = days[key] ?? ActivityTotals()
            let steps = stepsPerMinute(met: minute.met)
            day.minutes += 1
            day.steps += steps
            day.distanceM += steps * body.stepLengthM
            day.activeKcal += activeKcal(met: minute.met, body: body)
            if minute.met >= 3 { day.activeMinutes += 1 }
            days[key] = day
        }
        for (key, day) in days {
            guard let start = Summary.day(key) else { continue }
            let elapsed = calendar.isDate(start, inSameDayAs: now) ? now.timeIntervalSince(start) / 86_400 : 1
            days[key]?.totalKcal = body.restingKcalPerDay * min(max(elapsed, 0), 1) + day.activeKcal
            days[key]?.steps = (day.steps / 100).rounded() * 100
        }
        return days
    }

    static func key(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash))
    }

    private struct Events: Decodable {
        struct Event: Decodable {
            struct Decoded: Decodable { var met: [Double]? }
            var unixS: Double?
            var decoded: Decoded?
        }
        var events: [Event]
    }

    /// Every minute the ring logged. An event's time marks the end of its run of minutes, so the
    /// readings walk back from it.
    nonisolated static func minutes(dbPath: String) -> [(date: Date, met: Double)] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let json = eventsJson(dbPath: dbPath, nameFilter: "activity_information", limit: 20_000)
        let events = (try? decoder.decode(Events.self, from: Data(json.utf8)))?.events ?? []
        var byMinute: [Double: Double] = [:]
        for event in events {
            guard let at = event.unixS, let mets = event.decoded?.met else { continue }
            for (index, met) in mets.enumerated() where met > 0 {
                let minute = ((at - Double(mets.count - index) * 60) / 60).rounded()
                byMinute[minute] = met
            }
        }
        return byMinute.sorted { $0.key < $1.key }.map { (Date(timeIntervalSince1970: $0.key * 60), $0.value) }
    }
}

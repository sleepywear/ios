import Foundation

/// A mark a night or day met. The ring gives no sleep score to crown here, so crowns are measured against
/// fixed goals (sleep, steps) or against your own recent nights (HRV, resting heart rate).
struct Crown: Identifiable {
    enum Kind: String { case sleep, hrv, restingHR, steps }
    let kind: Kind
    let title: String
    /// nil when there's nothing to judge yet: no reading, or too few nights for a baseline.
    let earned: Bool?
    let detail: String
    /// Back-to-back nights or days earned, ending with this one. A day still under way that hasn't
    /// earned it yet carries the run up to yesterday, so the streak shows while it can still be kept.
    let streak: Int
    let streakUnit: String

    var id: Kind { kind }
}

enum Crowns {
    /// Adults need 7 hours or more (Watson 2015, the AASM and Sleep Research Society consensus).
    static let sleepGoal = 7 * 3600
    /// Where the drop in mortality levels off for adults under 60 (Paluch 2022).
    static let stepGoal = 8000.0
    /// The nights before this one that set "your usual".
    static let baselineNights = 30
    static let minimumBaseline = 3

    // MARK: Nights

    /// `asleep` gives a night's seconds asleep, from the ring's stages or the chosen estimate.
    static func sleep(_ night: Summary.Night, in nights: [Summary.Night], asleep: @escaping (Summary.Night) -> Int?) -> Crown {
        let earned: (Summary.Night) -> Bool? = { asleep($0).map { $0 >= sleepGoal } }
        let seconds = asleep(night)
        let estimated = night.asleepSeconds == nil && seconds != nil
        return Crown(kind: .sleep, title: "7 hours asleep", earned: earned(night),
                     detail: seconds.map { "\(Format.duration($0)) asleep\(estimated ? " · estimate" : "")" } ?? "Needs sleep stages",
                     streak: nightStreak(from: night, in: nights, earned: earned), streakUnit: "night")
    }

    static func hrv(_ night: Summary.Night, in nights: [Summary.Night]) -> Crown {
        baselineCrown(.hrv, title: "HRV above usual", night: night, in: nights, value: \.hrvMs, unit: "ms", beats: >)
    }

    static func restingHR(_ night: Summary.Night, in nights: [Summary.Night]) -> Crown {
        baselineCrown(.restingHR, title: "Resting HR below usual", night: night, in: nights, value: \.rhr, unit: "bpm", beats: <)
    }

    /// Your usual is the median of up to 30 earlier nights, so one odd night doesn't move it.
    private static func baselineCrown(_ kind: Crown.Kind, title: String, night: Summary.Night, in nights: [Summary.Night],
                                      value: KeyPath<Summary.Night, Double?>, unit: String,
                                      beats: @escaping (Double, Double) -> Bool) -> Crown {
        func usual(before night: Summary.Night) -> Double? {
            let earlier = nights.filter { $0.startUnix < night.startUnix }.prefix(baselineNights).compactMap { $0[keyPath: value] }
            return earlier.count >= minimumBaseline ? VitalPoint.percentile(earlier, 0.5) : nil
        }
        let earned: (Summary.Night) -> Bool? = { night in
            guard let reading = night[keyPath: value], let usual = usual(before: night) else { return nil }
            return beats(reading, usual)
        }
        let detail: String
        if let reading = night[keyPath: value] {
            if let usual = usual(before: night) {
                detail = "\(Format.number(reading)) \(unit) · usual \(Format.number(usual))"
            } else {
                let earlier = nights.filter { $0.startUnix < night.startUnix && $0[keyPath: value] != nil }.count
                detail = "\(Format.number(reading)) \(unit) · usual after \(minimumBaseline) nights (\(earlier) so far)"
            }
        } else {
            detail = "Not recorded that night"
        }
        return Crown(kind: kind, title: title, earned: earned(night), detail: detail,
                     streak: nightStreak(from: night, in: nights, earned: earned), streakUnit: "night")
    }

    /// `nights` newest first; a night the ring missed ends the run.
    private static func nightStreak(from night: Summary.Night, in nights: [Summary.Night], earned: (Summary.Night) -> Bool?) -> Int {
        guard let start = nights.firstIndex(where: { $0.id == night.id }) else { return 0 }
        var streak = 0
        var previous: Date?
        for night in nights[start...] {
            guard let day = Summary.day(night.wakeYmd), earned(night) == true else { break }
            if let previous, Calendar.current.dateComponents([.day], from: day, to: previous).day != 1 { break }
            streak += 1
            previous = day
        }
        return streak
    }

    // MARK: Days

    /// `days` oldest first, as `Summary.activityDays` gives them.
    static func steps(on day: Date, days: [(day: Date, key: String, totals: Summary.ActivityDay)]) -> Crown {
        let calendar = Calendar.current
        func steps(_ date: Date) -> Double? { days.first { calendar.isDate($0.day, inSameDayAs: date) }?.totals.steps }
        let today = calendar.isDateInToday(day)
        let count = steps(day)
        let earned = count.map { $0 >= stepGoal }
        var streak = 0
        var date = earned != true && today ? calendar.date(byAdding: .day, value: -1, to: day) : day
        while let current = date, let count = steps(current), count >= stepGoal {
            streak += 1
            date = calendar.date(byAdding: .day, value: -1, to: current)
        }
        let goal = stepGoal.formatted(.number.precision(.fractionLength(0)))
        let detail = count.map { count in
            "\(count.formatted(.number.precision(.fractionLength(0)))) of \(goal)\(today && earned != true ? " so far" : "")"
        } ?? "No steps counted"
        return Crown(kind: .steps, title: "\(goal) steps", earned: today && earned != true ? nil : earned,
                     detail: detail, streak: streak, streakUnit: "day")
    }
}

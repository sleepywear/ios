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
    /// A tile's few words: the crown's name once earned, otherwise how far it got (`7H · 80%`, `HRV · USUAL`).
    var label: String
    /// Share of a fixed goal met, for the crowns that have one.
    var progress: Double?

    var id: Kind { kind }
}

/// Your usual for a vital: the median of up to 30 earlier nights, and how far they spread.
struct Usual {
    let median: Double
    /// Standard deviation of those nights.
    let spread: Double
    let nights: Int

    /// Half a standard deviation either side, at least 1: our own threshold, after the fraction of individual
    /// variation HRV monitoring uses (Plews 2013; Buchheit 2014), so ordinary night-to-night wobble stays inside it.
    var range: ClosedRange<Double> {
        let half = max(spread / 2, 1)
        return (median - half)...(median + half)
    }

    /// Standard deviations above the median.
    func deviations(_ value: Double) -> Double { (value - median) / max(spread, 1) }
}

enum Crowns {
    /// Adults need 7 hours or more (Watson 2015, the AASM and Sleep Research Society consensus).
    static let sleepGoal = 7 * 3600
    /// Where the drop in mortality levels off for adults under 60 (Paluch 2022).
    static let stepGoal = 8000.0
    /// The nights before this one that set "your usual".
    static let baselineNights = 30
    static let minimumBaseline = 3
    /// Two weeks of nights before your usual is settled; until then anything judged against it is provisional.
    static let settledNights = 14

    static func usual(before night: Summary.Night, in nights: [Summary.Night], value: KeyPath<Summary.Night, Double?>) -> Usual? {
        let earlier = nights.filter { $0.startUnix < night.startUnix }.prefix(baselineNights).compactMap { $0[keyPath: value] }
        guard earlier.count >= minimumBaseline else { return nil }
        let mean = earlier.reduce(0, +) / Double(earlier.count)
        let spread = (earlier.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(earlier.count - 1)).squareRoot()
        return Usual(median: VitalPoint.percentile(earlier, 0.5), spread: spread, nights: earlier.count)
    }

    /// Earlier nights your usual rests on: those in its 30-night window with both resting heart rate and HRV.
    static func nightsLearned(before night: Summary.Night, in nights: [Summary.Night]) -> Int {
        nights.filter { $0.startUnix < night.startUnix }.prefix(baselineNights).filter { $0.rhr != nil && $0.hrvMs != nil }.count
    }

    // MARK: Nights

    /// `asleep` gives a night's seconds asleep, from the ring's stages or the chosen estimate.
    static func sleep(_ night: Summary.Night, in nights: [Summary.Night], asleep: @escaping (Summary.Night) -> Int?) -> Crown {
        let earned: (Summary.Night) -> Bool? = { asleep($0).map { $0 >= sleepGoal } }
        let seconds = asleep(night)
        let estimate = night.asleepSeconds == nil && seconds != nil ? " · estimate" : ""
        let progress = seconds.map { min(Double($0) / Double(sleepGoal), 1) }
        let detail = seconds.map {
            $0 >= sleepGoal ? "\(Format.duration($0)) asleep\(estimate)"
                : "\(Format.duration($0)) · \(Format.duration(sleepGoal - $0)) short\(estimate)"
        } ?? "Needs sleep stages"
        return Crown(kind: .sleep, title: "7 hours asleep", earned: earned(night), detail: detail,
                     streak: nightStreak(from: night, in: nights, earned: earned), streakUnit: "night",
                     label: progress.map { $0 >= 1 ? "7H" : "7H · \(Int(($0 * 100).rounded(.down)))%" } ?? "7H · —",
                     progress: progress)
    }

    static func hrv(_ night: Summary.Night, in nights: [Summary.Night]) -> Crown {
        baselineCrown(.hrv, title: "HRV above usual", name: "HRV", night: night, in: nights, value: \.hrvMs, unit: "ms", higherIsBetter: true)
    }

    static func restingHR(_ night: Summary.Night, in nights: [Summary.Night]) -> Crown {
        baselineCrown(.restingHR, title: "Resting HR below usual", name: "RESTING HR", night: night, in: nights, value: \.rhr,
                      unit: "bpm", higherIsBetter: false)
    }

    /// Earned only past your usual range, not just past the median, so a night's ordinary wobble neither wins nor loses it.
    private static func baselineCrown(_ kind: Crown.Kind, title: String, name: String, night: Summary.Night, in nights: [Summary.Night],
                                      value: KeyPath<Summary.Night, Double?>, unit: String, higherIsBetter: Bool) -> Crown {
        let earned: (Summary.Night) -> Bool? = { night in
            guard let reading = night[keyPath: value], let usual = usual(before: night, in: nights, value: value) else { return nil }
            return higherIsBetter ? reading > usual.range.upperBound : reading < usual.range.lowerBound
        }
        let detail: String
        let label: String
        if let reading = night[keyPath: value] {
            if let usual = usual(before: night, in: nights, value: value) {
                let range = usual.range
                let gap = Format.number(abs(reading - usual.median))
                if range.contains(reading) {
                    detail = "\(Format.number(reading)) \(unit) · within your usual \(Format.number(range.lowerBound))–\(Format.number(range.upperBound))"
                    label = "\(name) · USUAL"
                } else {
                    let above = reading > range.upperBound
                    detail = "\(Format.number(reading)) \(unit) · \(gap) \(above ? "above" : "below") usual \(Format.number(usual.median))"
                    label = above == higherIsBetter ? name : "\(name) · \(above ? "HIGH" : "LOW")"
                }
            } else {
                let earlier = nights.filter { $0.startUnix < night.startUnix && $0[keyPath: value] != nil }.count
                detail = "\(Format.number(reading)) \(unit) · usual after \(minimumBaseline) nights (\(earlier) so far)"
                label = "\(name) · —"
            }
        } else {
            detail = "Not recorded that night"
            label = "\(name) · —"
        }
        return Crown(kind: kind, title: title, earned: earned(night), detail: detail,
                     streak: nightStreak(from: night, in: nights, earned: earned), streakUnit: "night", label: label)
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
                     detail: detail, streak: streak, streakUnit: "day", label: "STEPS",
                     progress: count.map { min($0 / stepGoal, 1) })
    }
}

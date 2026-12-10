import SwiftUI

/// A night out of 100: four measured rows added up, so every point traces back to a figure on screen.
/// Stages are left out because on most nights they're a model's guess.
struct SleepScore {
    struct Part: Identifiable {
        let title: String
        let color: Color
        /// nil when there's nothing to judge yet; the row is left out of the total.
        let points: Int?
        let max: Int
        let note: String
        var id: String { title }
    }

    let parts: [Part]
    let headline: String
    /// Earlier nights your usual rests on; under 14 the score is provisional.
    let nightsLearned: Int

    /// The rows that could be judged, scaled to 100.
    var total: Int {
        let judged = parts.filter { $0.points != nil }
        let most = judged.map(\.max).reduce(0, +)
        guard most > 0 else { return 0 }
        return Int((Double(judged.compactMap(\.points).reduce(0, +)) / Double(most) * 100).rounded())
    }

    var provisional: Bool { nightsLearned < Crowns.settledNights }

    static let asleepPoints = 40
    static let stayingPoints = 20
    static let heartPoints = 20

    /// `asleep` is the ring's time asleep or the chosen estimate's; nil leaves the night unscored.
    static func make(_ night: Summary.Night, in nights: [Summary.Night], asleep: Int?, estimated: Bool) -> SleepScore? {
        guard let asleep, night.inBedSeconds > 0 else { return nil }
        let estimate = estimated ? " · estimate" : ""
        let goal = Crowns.sleepGoal
        let share = min(Double(asleep) / Double(night.inBedSeconds), 1)
        let parts = [
            Part(title: "Time asleep", color: Theme.indigo,
                 points: Int((Double(asleepPoints) * min(Double(asleep) / Double(goal), 1)).rounded()), max: asleepPoints,
                 note: "\(Format.duration(asleep)) of a \(goal / 3600)h goal\(estimate)"),
            Part(title: "Staying asleep", color: Theme.indigo,
                 points: Int((Double(stayingPoints) * share).rounded()), max: stayingPoints,
                 note: "\(Int((share * 100).rounded()))% of time in bed · \((night.inBedSeconds - asleep) / 60)m awake\(estimate)"),
            heart("Resting heart rate", color: Theme.red, night: night, in: nights, value: \.rhr, unit: "bpm", higherIsBetter: false),
            heart("HRV", color: Theme.cool, night: night, in: nights, value: \.hrvMs, unit: "ms", higherIsBetter: true),
        ]
        return SleepScore(parts: parts, headline: headline(asleep: asleep, heart: Array(parts.suffix(2))),
                          nightsLearned: Crowns.nightsLearned(before: night, in: nights))
    }

    /// 10 points at your usual, 5 more or fewer for each standard deviation better or worse, from 0 to 20.
    private static func heart(_ title: String, color: Color, night: Summary.Night, in nights: [Summary.Night],
                              value: KeyPath<Summary.Night, Double?>, unit: String, higherIsBetter: Bool) -> Part {
        guard let reading = night[keyPath: value] else {
            return Part(title: title, color: color, points: nil, max: heartPoints, note: "Not recorded that night")
        }
        guard let usual = Crowns.usual(before: night, in: nights, value: value) else {
            let earlier = nights.filter { $0.startUnix < night.startUnix && $0[keyPath: value] != nil }.count
            return Part(title: title, color: color, points: nil, max: heartPoints,
                        note: "\(Format.number(reading)) \(unit) · usual after \(Crowns.minimumBaseline) nights (\(earlier) so far)")
        }
        let better = usual.deviations(reading) * (higherIsBetter ? 1 : -1)
        let points = Int(min(max(Double(heartPoints) / 2 + 5 * better, 0), Double(heartPoints)).rounded())
        let gap = Format.number(abs(reading - usual.median))
        let comparison = gap == "0" ? "same as your usual"
            : "\(gap) \(reading > usual.median ? "above" : "below") your usual \(Format.number(usual.median))"
        return Part(title: title, color: color, points: points, max: heartPoints, note: "\(Format.number(reading)) \(unit) · \(comparison)")
    }

    /// The night's length, then what the heart rows say about recovery.
    private static func headline(asleep: Int, heart: [Part]) -> String {
        let length = asleep >= Crowns.sleepGoal ? "Full night" : "Short night"
        let judged = heart.filter { $0.points != nil }
        guard !judged.isEmpty else { return length }
        let share = Double(judged.compactMap(\.points).reduce(0, +)) / Double(judged.map(\.max).reduce(0, +))
        return length + (share >= 0.7 ? ", good recovery" : share >= 0.4 ? ", usual recovery" : ", heart working harder than usual")
    }

    static let method = "Our own score, not a clinical one: four rows added up. Time asleep gives 40 points at 7 hours, the least adults should regularly sleep, and less in proportion below it. Staying asleep gives 20 points times the share of time in bed asleep; 85% or more is good sleep. Resting heart rate and HRV each give 10 points at your usual, the median of up to 30 earlier nights, and 5 more or fewer for each standard deviation better or worse, from 0 to 20. A row with nothing to go on yet is left out and the rest scaled to 100. Stages aren't in it, because on most nights they're a model's guess. The score is provisional until your usual rests on 14 nights."

    static let sources: [Source] = [.watson2015, .ohayon2017, .plews2013, .buchheit2014]
}

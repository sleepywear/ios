import SwiftUI

/// A crown as a tile: solid once earned, outlined until then.
struct CrownTile: View {
    let earned: Bool
    var size: CGFloat = 44
    var color = Theme.text1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: earned ? "crown.fill" : "crown").font(.system(size: size * 0.4))
            .foregroundStyle(earned ? Theme.background : color)
            .frame(width: size, height: size)
            .background(earned ? Theme.text1 : .clear, in: shape)
            .overlay { if !earned { shape.strokeBorder(Theme.border1, lineWidth: 1) } }
            .accessibilityHidden(true)
    }
}

/// The night's crowns on the Sleep tab, at a glance; the Crowns screen holds the rest.
struct CrownsSummaryCard: View {
    let crowns: [Crown]

    var body: some View {
        let earned = crowns.filter { $0.earned == true }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow("CROWNS · \(earned) OF \(crowns.count)")
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text3)
            }
            HStack(spacing: 10) {
                ForEach(crowns) { crown in
                    let won = crown.earned == true
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    VStack(spacing: 6) {
                        Image(systemName: won ? "crown.fill" : "crown").font(.system(size: 17))
                        Text(crown.label).font(.mono(11, relativeTo: .caption2)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(won ? Theme.background : Theme.text1)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.horizontal, 4)
                    .background(won ? Theme.text1 : .clear, in: shape)
                    .overlay { if !won { shape.strokeBorder(Theme.border1, lineWidth: 1) } }
                }
            }
        }
        .dataCard()
        .contentShape(Rectangle())
        .sensoryFeedback(.success, trigger: earned) { old, new in new > old }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crowns")
        .accessibilityValue("\(earned) of \(crowns.count) earned. " + crowns.map { "\($0.title), \($0.earned == true ? "earned" : "not earned")" }.joined(separator: ". "))
    }
}

/// Every crown in one place: the night's, how well your usual is known, this week's steps, and your bests.
struct CrownsScreen: View {
    let night: Summary.Night
    let crowns: [Crown]
    let nights: [Summary.Night]
    @Environment(RingStore.self) private var store

    var body: some View {
        let days = store.data?.summary.activityDays ?? []
        let learned = Crowns.nightsLearned(before: night, in: nights)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FigureNote(night.end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).padding(.leading, 4)
                nightCard
                if learned < Crowns.settledNights { learning(learned) }
                if !days.isEmpty { StepsWeekCard(days: days) }
                bests(days: days)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Crowns")
    }

    private var nightCard: some View {
        let earned = crowns.filter { $0.earned == true }.count
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow("\(night.id == nights.first?.id ? "LAST NIGHT" : "THAT NIGHT") · \(earned) OF \(crowns.count)")
                .accessibilityAddTraits(.isHeader)
            RowStack {
                ForEach(crowns) { row($0) }
            }
            .padding(.top, 4)
        }
        .dataCard()
    }

    private func row(_ crown: Crown) -> some View {
        let earned = crown.earned == true
        return HStack(alignment: .top, spacing: 14) {
            CrownTile(earned: earned)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(crown.title).font(.headline).foregroundStyle(Theme.text1)
                    Spacer(minLength: 8)
                    if !earned, let progress = crown.progress {
                        Text("\(Int((progress * 100).rounded(.down)))%").font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text1)
                    }
                }
                if !earned, let progress = crown.progress { MeterBar(value: progress, color: Theme.indigo) }
                FigureNote(crown.detail)
                if crown.streak > 1 {
                    Text("\(crown.streak) \(crown.streakUnit.uppercased())S RUNNING")
                        .font(.mono(11, relativeTo: .caption2)).tracking(0.7).foregroundStyle(Theme.text1)
                        .padding(.horizontal, 10).frame(minHeight: 22)
                        .background(Theme.active, in: Capsule())
                }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(crown.title)
        .accessibilityValue([crown.earned.map { $0 ? "Earned" : "Not earned" }, crown.detail,
                             crown.streak > 1 ? "\(crown.streak) \(crown.streakUnit)s running" : nil]
            .compactMap { $0 }.joined(separator: ". "))
    }

    private func learning(_ learned: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow("LEARNING YOUR USUAL").accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(learned) of \(Crowns.settledNights)").font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text1)
            }
            HStack(spacing: 4) {
                ForEach(0..<Crowns.settledNights, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2).fill(index < learned ? Theme.text1 : Theme.track).frame(height: 8)
                }
            }
            .accessibilityHidden(true)
            Text("Crowns that compare you to your usual are provisional until \(Crowns.settledNights) nights. A night counts once the ring has its resting heart rate and HRV.")
                .font(.subheadline).foregroundStyle(Theme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Theme.border2, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func bests(days: [(day: Date, key: String, totals: Summary.ActivityDay)]) -> some View {
        let lowest = nights.filter { $0.rhr != nil }.min { $0.rhr! < $1.rhr! }
        let most = days.filter { $0.totals.steps != nil }.max { $0.totals.steps! < $1.totals.steps! }
        if lowest != nil || most != nil {
            RowStack {
                if let lowest, let rhr = lowest.rhr {
                    best("Lowest resting HR", when: lowest.id == nights.first?.id ? "Last night" : Self.date(lowest.end),
                         since: nights.count > 1 ? nights.last?.end : nil, value: Format.number(rhr), unit: "bpm")
                }
                if let most, let steps = most.totals.steps {
                    best("Most steps in a day", when: Self.date(most.day), since: days.count > 1 ? days.first?.day : nil,
                         value: Format.compact(steps), unit: nil, estimate: true)
                }
            }
            .padding(.horizontal, 16)
            .cardSurface()
        }
    }

    private func best(_ title: String, when: String, since: Date?, value: String, unit: String?, estimate: Bool = false) -> some View {
        let note = [when, since.map { "best since \($0.formatted(.dateTime.month(.abbreviated).day()))" }, estimate ? "estimate" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body).foregroundStyle(Theme.text1)
                FigureNote(note)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Figure(value, size: 22)
                if let unit { FigureNote(unit) }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// This week's step crowns, a day to a tile: earned, missed, today's progress, and the days still to come.
struct StepsWeekCard: View {
    let days: [(day: Date, key: String, totals: Summary.ActivityDay)]

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let steps: (Date) -> Double? = { date in days.first { calendar.isDate($0.day, inSameDayAs: date) }?.totals.steps }
        let goal = Crowns.stepGoal
        let todaySteps = steps(today) ?? 0
        let past = week.filter { $0 < today }
        let earned = past.filter { (steps($0) ?? 0) >= goal }.count + (todaySteps >= goal ? 1 : 0)
        let judged = past.count + (todaySteps >= goal ? 1 : 0)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Eyebrow("\(goal.formatted(.number.precision(.fractionLength(0)))) STEPS · THIS WEEK").accessibilityAddTraits(.isHeader)
                Spacer()
                EstimateBadge()
            }
            HStack(spacing: 6) {
                ForEach(week, id: \.self) { day in
                    dayColumn(day, steps: steps(day), today: today)
                }
            }
            FigureNote([judged > 0 ? "\(earned) of \(judged) so far" : nil,
                        todaySteps >= goal ? "met today" : "\((goal - todaySteps).formatted(.number.precision(.fractionLength(0)))) to go today"]
                .compactMap { $0 }.joined(separator: " · "))
        }
        .dataCard()
    }

    private func dayColumn(_ day: Date, steps: Double?, today: Date) -> some View {
        let future = day > today
        let isToday = day == today
        let met = (steps ?? 0) >= Crowns.stepGoal
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 6) {
            Group {
                if met {
                    CrownTile(earned: true, size: 38)
                } else if isToday {
                    Text("\(Int(((steps ?? 0) / Crowns.stepGoal * 100).rounded(.down)))%")
                        .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text1)
                        .frame(width: 38, height: 38)
                        .overlay(shape.strokeBorder(Theme.green, lineWidth: 2))
                } else if future {
                    shape.strokeBorder(Theme.border2, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(width: 38, height: 38)
                } else {
                    CrownTile(earned: false, size: 38, color: Theme.text3)
                }
            }
            Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.mono(11, weight: isToday ? .medium : .regular, relativeTo: .caption2))
                .foregroundStyle(future ? Theme.text3 : Theme.text1)
            Text(future ? " " : steps.map(Format.compact) ?? "—").font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide)))
        .accessibilityValue(future ? "To come" : "\(steps.map { Int($0).formatted() } ?? "No") steps\(met ? ", crown earned" : isToday ? ", so far" : "")")
    }
}

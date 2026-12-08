import SwiftUI

/// A night's or day's crowns: each mark met, missed or not yet judged, and the run of them so far.
struct CrownsCard: View {
    let title: String
    let crowns: [Crown]

    var body: some View {
        let earned = crowns.filter { $0.earned == true }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Eyebrow(title).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if crowns.count > 1 { Eyebrow("\(earned) OF \(crowns.count)") }
            }
            RowStack {
                ForEach(crowns) { row($0) }
            }
            .padding(.top, 4)
        }
        .dataCard()
        .sensoryFeedback(.success, trigger: earned) { old, new in new > old }
    }

    private func row(_ crown: Crown) -> some View {
        HStack(spacing: 12) {
            Image(systemName: crown.earned == true ? "crown.fill" : "crown")
                .font(.system(size: 15))
                .foregroundStyle(crown.earned == true ? Theme.text1 : Theme.text3)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(crown.title).font(.body).foregroundStyle(crown.earned == nil ? Theme.text2 : Theme.text1)
                Text(crown.detail).font(.mono(12, relativeTo: .caption)).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if crown.streak > 1 {
                Text("\(crown.streak) \(crown.streakUnit.uppercased())S")
                    .font(.mono(11, relativeTo: .caption2)).tracking(0.9).foregroundStyle(Theme.text1)
                    .padding(.horizontal, 10).frame(minHeight: 24)
                    .overlay(Capsule().stroke(Theme.border2, lineWidth: 1))
            }
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(crown.title)
        .accessibilityValue(spoken(crown))
    }

    private func spoken(_ crown: Crown) -> String {
        var parts: [String] = []
        if let earned = crown.earned { parts.append(earned ? "Earned" : "Not earned") }
        parts.append(crown.detail)
        if crown.streak > 1 { parts.append("\(crown.streak) \(crown.streakUnit)s in a row") }
        return parts.joined(separator: ". ")
    }
}

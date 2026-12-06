import SwiftUI
import UIKit

/// Shared sleepypod palette; every colour is an asset with light and dark values.
enum Theme {
    static let background = Color("background")
    static let card = Color("card")
    static let active = Color("active")
    static let border1 = Color("border1")
    static let border2 = Color("border2")
    static let text1 = Color("text1")
    static let text2 = Color("text2")
    static let text3 = Color("text3")
    static let icon = Color("icon")
    static let cool = Color("cool")
    static let warm = Color("warm")
    static let neutral = Color("neutral")
    static let green = Color("green")
    static let amber = Color("amber")
    static let red = Color("red")
    static let violet = Color("violet")
    static let indigo = Color("indigo")
    static let track = Color("track")
    /// Chart gridlines and baselines, a step quieter than a card's border.
    static let grid = Color("grid")
    /// Destructive actions (forget, factory reset).
    static let danger = Color("danger")
    /// Sleep stages, in lane order. Checked as neighbours for colour-blind separation in both modes.
    static let stageWake = Color("stageWake")
    static let stageREM = Color("stageREM")
    static let stageLight = Color("stageLight")
    static let stageDeep = Color("stageDeep")
}

@MainActor
enum Haptics {
    static func tap() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

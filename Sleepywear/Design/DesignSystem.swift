import SwiftUI

extension Font {
    static func monoPostScriptName(weight: Font.Weight) -> String {
        weight == .light ? "IBMPlexMono-Light" : weight == .regular ? "IBMPlexMono" : "IBMPlexMono-Medm"
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(monoPostScriptName(weight: weight), size: size, relativeTo: style)
    }
}

/// Mono eyebrow label. Text is rendered verbatim so mixed-case values ("8h 30m", "iPHONE") survive;
/// callers pass the uppercase label.
struct Eyebrow: View {
    let text: String
    var size: CGFloat = 11
    var color = Theme.text2
    init(_ text: String, size: CGFloat = 11, color: Color = Theme.text2) {
        self.text = text; self.size = size; self.color = color
    }
    var body: some View {
        Text(text).font(.mono(size, relativeTo: .caption2)).tracking(size * 0.08).foregroundStyle(color)
    }
}

struct StatusDot: View {
    var color = Theme.green
    var size: CGFloat = 6
    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

// MARK: - Chrome (Liquid Glass, with an opaque fallback for Reduce Transparency)

struct ChromeSurface<S: Shape>: ViewModifier {
    let shape: S
    var interactive = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Theme.card, in: shape)
                .overlay(shape.stroke(Theme.border1, lineWidth: 1))
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        }
    }
}

/// Selected/raised fill used inside glass sheets (`--glassSel` in the source).
enum GlassFill {
    static func selected(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.06)
    }
    static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }
}

/// Primary-button label that swaps to a spinner and progress text while work runs.
struct BusyLabel: View {
    let title: String
    let busyTitle: String
    let isBusy: Bool

    var body: some View {
        if isBusy {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.background)
                Text(busyTitle)
            }
        } else {
            Text(title)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(Theme.background).background(Theme.text1, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(Capsule())
    }
}

struct GlassButtonStyle: ButtonStyle {
    var height: CGFloat = 54
    var font: Font = .body.weight(.medium)
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(font).frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(Theme.text1)
            .chromeSurface()
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// 44pt round glass toolbar-style button used outside a navigation bar (onboarding back).
struct GlassCircleButton: View {
    let title: String
    let systemImage: String
    var size: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.text1)
                .frame(width: size, height: size)
                .chromeSurface(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

extension View {
    func chromeSurface() -> some View { modifier(ChromeSurface(shape: Capsule())) }
    func chromeSurface<S: Shape>(_ shape: S, interactive: Bool = true) -> some View {
        modifier(ChromeSurface(shape: shape, interactive: interactive))
    }
}

// MARK: - Cards and grouped rows

/// A pulsing block standing in for content that is still loading, so its card keeps its shape.
struct LoadingBlock: View {
    var height: CGFloat
    var width: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The pulse animates opacity only; a repeating animation on the whole view would also replay its layout,
        // sliding the block in from its card's edge on every beat.
        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.active)
            .phaseAnimator(reduceMotion ? [0.7] : [1, 0.45]) { block, opacity in
                block.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.9) }
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .accessibilityHidden(true)
    }
}

struct CardStyle: ViewModifier {
    var radius: CGFloat = 22
    var vertical: CGFloat = 16
    var horizontal: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(.vertical, vertical)
            .padding(.horizontal, horizontal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(radius: radius)
    }
}

extension View {
    func cardStyle(radius: CGFloat = 22, vertical: CGFloat = 16, horizontal: CGFloat = 18) -> some View {
        modifier(CardStyle(radius: radius, vertical: vertical, horizontal: horizontal))
    }

    func cardSurface(radius: CGFloat = 22, fill: Color = Theme.card, border: Color = Theme.border1) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(border, lineWidth: 1))
    }
}

/// Inset-grouped card whose children are separated by full-width 1pt hairlines.
struct GroupedCard<Content: View>: View {
    var glass = false
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let divider = glass ? GlassFill.border(scheme) : Theme.border1
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(subviews.indices, id: \.self) { index in
                    if index > 0 { Rectangle().fill(divider).frame(height: 1) }
                    subviews[index]
                }
            }
        }
        .modifier(GroupedCardSurface(glass: glass))
    }
}

private struct GroupedCardSurface: ViewModifier {
    let glass: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    func body(content: Content) -> some View {
        if glass && !reduceTransparency {
            content.background(GlassFill.selected(scheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            content.cardSurface()
        }
    }
}

/// Section eyebrow above a grouped card (`BED`, `HEALTH`, `WRITE`).
struct GroupedSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(title).padding(.leading, 16).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// A grouped-list row. `tile` draws the 30pt neutral icon tile used in full Settings; otherwise the
/// glyph sits bare, as in the gear sheet and analysis card.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var iconColor: Color = Theme.icon
    var tile = false
    var chevron = false
    var height: CGFloat = 50
    var titleFont: Font = .callout
    /// Space above and below the text, for rows whose subtitle wraps past `height`.
    var verticalPadding: CGFloat = 0
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                if tile {
                    Image(systemName: icon).font(.system(size: 15)).foregroundStyle(iconColor)
                        .frame(width: 30, height: 30)
                        .background(Theme.active, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(systemName: icon).font(.system(size: 16)).foregroundStyle(iconColor).frame(width: 22)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(titleFont).foregroundStyle(Theme.text1)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Theme.text2) }
            }
            Spacer(minLength: 8)
            trailing
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, verticalPadding)
        .frame(minHeight: height)
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconColor: Color = Theme.icon,
         tile: Bool = false, chevron: Bool = false, height: CGFloat = 50, titleFont: Font = .callout,
         verticalPadding: CGFloat = 0) {
        self.init(title: title, subtitle: subtitle, icon: icon, iconColor: iconColor, tile: tile, chevron: chevron,
                  height: height, titleFont: titleFont, verticalPadding: verticalPadding) { EmptyView() }
    }
}

extension SettingsRow {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconColor: Color = Theme.icon,
         tile: Bool = false, chevron: Bool = false, height: CGFloat = 50, titleFont: Font = .callout,
         verticalPadding: CGFloat = 0, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, icon: icon, iconColor: iconColor, tile: tile, chevron: chevron,
                  height: height, titleFont: titleFont, verticalPadding: verticalPadding, trailing: trailing)
    }
}

/// Trailing value text: SF in `text2` for words ("On", "Jon · Heidi"), mono for figures.
struct RowValue: View {
    let text: String
    var mono = false
    var color = Theme.text2
    init(_ text: String, mono: Bool = false, color: Color = Theme.text2) {
        self.text = text; self.mono = mono; self.color = color
    }
    var body: some View {
        Text(text).font(mono ? .mono(12, relativeTo: .caption) : .subheadline).foregroundStyle(color).lineLimit(1)
    }
}


// MARK: - Swatches, tiles and figures

/// The small rounded square that keys a measurement to its colour everywhere it appears.
struct Swatch: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View {
        RoundedRectangle(cornerRadius: size / 4, style: .continuous).fill(color)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A card's eyebrow with its measurement's swatch in front.
struct SwatchEyebrow: View {
    let title: String
    let color: Color
    init(_ title: String, color: Color) {
        self.title = title; self.color = color
    }
    var body: some View {
        HStack(spacing: 7) {
            Swatch(color: color)
            Eyebrow(title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Outlined mono tag for figures that are inferred rather than measured.
struct EstimateBadge: View {
    var text = "ESTIMATE"
    var body: some View {
        Text(text).font(.mono(10, relativeTo: .caption2)).tracking(0.8).foregroundStyle(Theme.text1)
            .padding(.horizontal, 7).frame(minHeight: 16)
            .overlay(Capsule().stroke(Theme.text2, lineWidth: 1))
    }
}

/// Large light mono figure, the headline of a card.
struct Figure: View {
    let value: String
    var size: CGFloat = 34
    init(_ value: String, size: CGFloat = 34) {
        self.value = value; self.size = size
    }
    var body: some View {
        Text(value).font(.mono(size, weight: .light, relativeTo: size >= 30 ? .largeTitle : .title))
            .tracking(-size * 0.02).foregroundStyle(Theme.text1)
            .lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// The unit and context line under a figure (`bpm · lowest, 4:46 AM`).
struct FigureNote: View {
    let text: String
    var color = Theme.text2
    init(_ text: String, color: Color = Theme.text2) {
        self.text = text; self.color = color
    }
    var body: some View {
        Text(text).font(.mono(12, relativeTo: .caption)).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Footnote under a chart: what its marks mean.
struct ChartNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One measurement in a two-column grid: swatch and name, the figure, then its unit.
struct MetricTile: View {
    let title: String
    let color: Color
    let value: String
    let note: String
    var spokenTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow(title, color: color)
            Figure(value, size: 28).padding(.top, 10)
            FigureNote(note).padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 122, alignment: .topLeading)
        .cardSurface(radius: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle ?? title.capitalized)
        .accessibilityValue(value == "—" ? "No reading. \(note)" : "\(value), \(note)")
    }
}

/// Tiles two to a row, or one per row at accessibility text sizes.
struct MetricGrid<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2),
                  spacing: 12) { content }
    }
}

/// A label on the left and a mono value on the right, separated from its neighbours by hairlines.
struct ValueRow<Trailing: View>: View {
    let title: String
    var height: CGFloat = 48
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.body).foregroundStyle(Theme.text1)
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: height)
        .accessibilityElement(children: .combine)
    }
}

extension ValueRow where Trailing == Text {
    init(_ title: String, value: String, height: CGFloat = 48) {
        self.init(title: title, height: height) {
            Text(value).font(.mono(13, relativeTo: .footnote)).foregroundStyle(Theme.text2)
        }
    }
}

/// Rows inside a card, divided by full-width hairlines.
struct RowStack<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(subviews.indices, id: \.self) { index in
                    if index > 0 { Rectangle().fill(Theme.border1).frame(height: 1) }
                    subviews[index]
                }
            }
        }
    }
}

/// A small mono status with its glyph (`✓ UP TO DATE · 7:43 AM`).
struct StatusLabel: View {
    let text: String
    var systemImage = "checkmark.circle"
    var color = Theme.text2
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.system(size: 12)).foregroundStyle(color)
            Eyebrow(text, color: color)
        }
    }
}

extension View {
    /// The standard data card: 16pt padding, 22pt corners.
    func dataCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading).cardSurface()
    }
}

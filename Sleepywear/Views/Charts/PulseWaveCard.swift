import SwiftUI

/// The ring's raw pulse waveform, one burst at a time. Pinch to zoom into single beats.
struct PulseWaveCard: View {
    let waves: [PulseWave]
    /// Whether the ring has the measurement switched on, as last read; nil when unknown.
    let measuring: Bool?
    @State private var index: Int?
    @State private var zoom = ChartZoom()
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SwatchEyebrow("PULSE WAVEFORM", color: Theme.red)
                Spacer()
                ZoomResetButton(zoom: $zoom)
            }
            .frame(minHeight: 28)
            if let wave = current {
                header(wave)
                waveform(wave)
                ChartNote("Raw light readings from the ring's optical sensor, slow drift removed. Each bump is a heartbeat. About \(Int(PulseWave.samplesPerSecond)) readings a second, so times are approximate. Pinch to zoom.")
                    .padding(.top, 8)
            } else {
                Text(measuring == true
                     ? "Switched on. The ring records short bursts while you're still, mostly overnight; they show here after the next sync."
                     : "The ring can record its raw pulse signal in short bursts, mostly overnight. Switch on Pulse waveform under Ring › Measurements to see it here.")
                    .font(.subheadline).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .dataCard()
    }

    private var current: PulseWave? {
        guard !waves.isEmpty else { return nil }
        return waves[min(index ?? waves.count - 1, waves.count - 1)]
    }

    private func header(_ wave: PulseWave) -> some View {
        let position = min(index ?? waves.count - 1, waves.count - 1)
        return HStack(spacing: 4) {
            step("Earlier burst", systemImage: "chevron.left", enabled: position > 0) { index = position - 1 }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(wave.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                    .font(.mono(15, relativeTo: .subheadline)).foregroundStyle(Theme.text1)
                Text("\(String(format: "%.0f", wave.seconds)) s · \(wave.samples.count.formatted()) readings · \(position + 1) of \(waves.count)")
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            step("Later burst", systemImage: "chevron.right", enabled: position < waves.count - 1) { index = position + 1 }
        }
        .padding(.top, 6)
    }

    private func step(_ title: String, systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
            zoom = ChartZoom()
        } label: {
            Image(systemName: systemImage).font(.system(size: 15, weight: .medium))
                .foregroundStyle(enabled ? Theme.text1 : Theme.text3)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private func waveform(_ wave: PulseWave) -> some View {
        let signal = Self.detrended(wave.samples)
        let domain = wave.start...wave.start.addingTimeInterval(wave.seconds)
        let visible = zoom.visible(domain)
        return Canvas { context, size in
            let scale = TimeScale(domain: visible, x0: 0, x1: size.width)
            let first = max(0, Int(visible.lowerBound.timeIntervalSince(wave.start) * PulseWave.samplesPerSecond) - 1)
            let last = min(signal.count, Int(visible.upperBound.timeIntervalSince(wave.start) * PulseWave.samplesPerSecond) + 2)
            guard last - first > 1 else { return }
            let shown = signal[first..<last]
            let low = shown.min() ?? 0, high = shown.max() ?? 1
            let y = ValueScale(low: low, high: high, top: 6, bottom: size.height - 18)
            context.horizontalLine(at: y.y((low + high) / 2), from: 0, to: size.width, color: Theme.grid)
            // Tick every second (or every tenth zoomed far in), counted from the burst's start.
            let span = visible.upperBound.timeIntervalSince(visible.lowerBound)
            let every = span > 4 ? 1.0 : span > 1 ? 0.5 : 0.1
            var tick = (visible.lowerBound.timeIntervalSince(wave.start) / every).rounded(.up) * every
            while tick <= visible.upperBound.timeIntervalSince(wave.start) {
                let x = scale.x(wave.start.addingTimeInterval(tick))
                tick += every
                // A label hard against either edge would be cut in half.
                guard x > 14, x < size.width - 14 else { continue }
                context.verticalLine(at: x, from: 0, to: size.height - 18, color: Theme.grid)
                context.draw(ChartText.axis(every < 1 ? String(format: "%.1fs", tick - every) : "\(Int(tick - every))s"), at: CGPoint(x: x, y: size.height - 6), anchor: .center)
            }
            var path = Path()
            // Past a few points a pixel, draw one point per pixel column so long bursts stay cheap.
            let stride = max(1, Int(Double(last - first) / Double(size.width) / 2))
            for sample in Swift.stride(from: first, to: last, by: stride) {
                let point = CGPoint(x: scale.x(wave.start.addingTimeInterval(Double(sample) / PulseWave.samplesPerSecond)), y: y.y(signal[sample]))
                if sample == first { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(Theme.red), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 150)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .chartZooming($zoom, plotX: 0, plotWidth: width)
        .padding(.top, 8)
        .accessibilityElement()
        .accessibilityLabel("Pulse waveform, \(String(format: "%.0f", wave.seconds)) seconds from \(Format.clock(wave.start))")
        .accessibilityZoomAction { action in
            withAnimation(.smooth) {
                zoom.scale = min(max(zoom.scale * (action.direction == .zoomIn ? 2 : 0.5), 1), ChartZoom.maxScale)
                zoom.center = zoom.clampedCenter
            }
        }
    }

    /// The readings less their running one-second average, so beats stand out from the slow drift of light and pressure.
    static func detrended(_ samples: [Double]) -> [Double] {
        let window = Int(PulseWave.samplesPerSecond)
        guard samples.count > window else { return samples }
        var sums = [0.0]
        sums.reserveCapacity(samples.count + 1)
        for value in samples { sums.append(sums[sums.count - 1] + value) }
        return samples.indices.map { index in
            let lower = max(0, index - window / 2), upper = min(samples.count, index + window / 2)
            return samples[index] - (sums[upper] - sums[lower]) / Double(upper - lower)
        }
    }
}

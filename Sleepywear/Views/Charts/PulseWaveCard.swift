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
                let shown = PulseSignal(wave)
                header(wave, quality: shown.isClean)
                waveform(wave, signal: shown.values)
                ChartNote("Light readings from the ring's optical sensor, about \(Int(wave.samplesPerSecond.rounded())) a second. Filtered to 0.5–15 Hz without shifting beats in time (Goda 2024) and turned so each beat rises (Jerve 2024). Pinch to zoom.")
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

    private func header(_ wave: PulseWave, quality isClean: Bool) -> some View {
        let position = min(index ?? waves.count - 1, waves.count - 1)
        return HStack(spacing: 4) {
            step("Earlier burst", systemImage: "chevron.left", enabled: position > 0) { index = position - 1 }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(wave.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                    .font(.mono(15, relativeTo: .subheadline)).foregroundStyle(Theme.text1)
                Text("\(String(format: "%.0f", wave.seconds)) s · \(wave.samples.count.formatted()) readings · \(position + 1) of \(waves.count)")
                    .font(.mono(11, relativeTo: .caption2)).foregroundStyle(Theme.text2)
                if !isClean {
                    // Low skewness marks a noisy burst (Elgendi 2016).
                    Text("NOISY BURST").font(.mono(10, relativeTo: .caption2)).tracking(0.8).foregroundStyle(Theme.amber)
                }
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

    private func waveform(_ wave: PulseWave, signal: [Double]) -> some View {
        let domain = wave.start...wave.start.addingTimeInterval(wave.seconds)
        let visible = zoom.visible(domain)
        return Canvas { context, size in
            let scale = TimeScale(domain: visible, x0: 0, x1: size.width)
            let first = max(0, Int(visible.lowerBound.timeIntervalSince(wave.start) * wave.samplesPerSecond) - 1)
            let last = min(signal.count, Int(visible.upperBound.timeIntervalSince(wave.start) * wave.samplesPerSecond) + 2)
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
                let point = CGPoint(x: scale.x(wave.start.addingTimeInterval(Double(sample) / wave.samplesPerSecond)), y: y.y(signal[sample]))
                if sample == first { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(Theme.red), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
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
}

/// A burst made readable: band-passed, turned so each beat rises, and checked for noise.
struct PulseSignal {
    let values: [Double]
    /// Skewness, the best single marker of a clean pulse recording among those Elgendi (2016) compared.
    /// His cut-off was zero; turning the trace by slope tips pure noise slightly positive (up to about
    /// 0.3 in our tests, against about 1.8 for a clean beat), so this asks for more than 0.5.
    let isClean: Bool

    init(_ wave: PulseWave) {
        let filtered = Self.bandPass(wave.samples, rate: wave.samplesPerSecond)
        // The sensor's light falls as blood arrives, so raw readings dip with each beat. A beat rises
        // faster than it falls (Jerve 2024): turn the trace whichever way makes the steeper slope rise.
        let slopes = zip(filtered.dropFirst(), filtered).map { $0 - $1 }
        let rising = VitalPoint.percentile(slopes, 0.95), falling = -VitalPoint.percentile(slopes, 0.05)
        values = rising >= falling ? filtered : filtered.map { -$0 }
        let middle = Array(values.dropFirst(values.count / 20).dropLast(values.count / 20))
        isClean = Self.skewness(middle) > 0.5
    }

    /// Zero-phase Butterworth band-pass, 0.5–15 Hz: a second-order high-pass and low-pass run forward
    /// then backward over the burst, padded by a mirrored second at each end. It removes drift and
    /// sensor noise while keeping the harmonics that shape each beat (Wolling 2021; Goda 2024).
    static func bandPass(_ samples: [Double], rate: Double) -> [Double] {
        let pad = min(Int(rate), samples.count - 1)
        guard pad > 2 else { return samples }
        let padded = samples[1...pad].reversed() + samples + samples[(samples.count - 1 - pad)..<(samples.count - 1)].reversed()
        let sections = [Biquad.highPass(0.5, rate: rate), Biquad.lowPass(min(15, rate * 0.4), rate: rate)]
        var signal = Array(padded)
        for section in sections {
            signal = section.run(signal)
            signal = section.run(signal.reversed()).reversed()
        }
        return Array(signal[pad..<(pad + samples.count)])
    }

    static func skewness(_ values: [Double]) -> Double {
        guard values.count > 2 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let deviations = values.map { $0 - mean }
        let variance = deviations.map { $0 * $0 }.reduce(0, +) / Double(values.count)
        guard variance > 0 else { return 0 }
        return deviations.map { $0 * $0 * $0 }.reduce(0, +) / Double(values.count) / pow(variance, 1.5)
    }
}

/// One second-order section (the Audio EQ Cookbook's), Butterworth when Q is 1/√2.
private struct Biquad {
    let b0, b1, b2, a1, a2: Double

    static func lowPass(_ cutoff: Double, rate: Double) -> Biquad {
        let w = 2 * .pi * cutoff / rate, alpha = sin(w) / (2 * 0.5.squareRoot()), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: (1 - c) / 2 / a0, b1: (1 - c) / a0, b2: (1 - c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    static func highPass(_ cutoff: Double, rate: Double) -> Biquad {
        let w = 2 * .pi * cutoff / rate, alpha = sin(w) / (2 * 0.5.squareRoot()), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    /// Direct form II transposed, starting from rest at the first sample's level.
    func run<S: Sequence<Double>>(_ input: S) -> [Double] {
        var output: [Double] = []
        var z1 = 0.0, z2 = 0.0
        var first = true
        for x in input {
            if first {
                // Settle the state on the first value so a large DC offset doesn't ring through the burst.
                let gain = (b0 + b1 + b2) / (1 + a1 + a2)
                z1 = x * (gain - b0)
                z2 = x * (b2 - a2 * gain)
                first = false
            }
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            output.append(y)
        }
        return output
    }
}

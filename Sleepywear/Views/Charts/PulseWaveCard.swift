import SwiftUI

/// The ring's raw pulse signal, one burst at a time, read for what it shows: the shape of a single
/// pulse. Every beat in the burst is drawn lined up where it starts, in grey, with their average in
/// red; under it, the whole burst with each beat marked.
struct PulseWaveCard: View {
    let waves: [PulseWave]
    /// Whether the ring has the measurement switched on, as last read; nil when unknown.
    let measuring: Bool?
    @State private var index: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SwatchEyebrow("PULSE WAVEFORM", color: Theme.red).frame(minHeight: 28)
            if let wave = current {
                let signal = PulseSignal(wave)
                header(wave, signal: signal)
                if signal.isClean, let beats = signal.beats {
                    BeatOverlay(beats: beats).padding(.top, 10)
                } else {
                    Text("Too noisy to pick out single beats; the ring probably moved. Step to another burst.")
                        .font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                BurstStrip(wave: wave, signal: signal).padding(.top, 12)
                ChartNote("Grey: each beat in the burst, from where it starts, scaled to the same height. Red: their average, the shape of one pulse. Below: the whole \(String(format: "%.0f", wave.seconds))-second burst, dots on each beat. Light from the ring's optical sensor, filtered to 0.5–15 Hz (Goda 2024).")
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

    private func header(_ wave: PulseWave, signal: PulseSignal) -> some View {
        let position = min(index ?? waves.count - 1, waves.count - 1)
        return HStack(spacing: 4) {
            step("Earlier burst", systemImage: "chevron.left", enabled: position > 0) { index = position - 1 }
            VStack(spacing: 2) {
                if signal.isClean, let beats = signal.beats {
                    Text("\(Int(beats.bpm.rounded())) bpm").font(.mono(17, relativeTo: .body)).foregroundStyle(Theme.text1)
                } else {
                    // Low skewness marks a noisy burst (Elgendi 2016).
                    Text("NOISY BURST").font(.mono(11, relativeTo: .caption2)).tracking(0.8).foregroundStyle(Theme.amber)
                }
                Text("\(wave.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())) · \(signal.beats.map { "\($0.shapes.count) beats · " } ?? "")\(position + 1) of \(waves.count)")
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
        } label: {
            Image(systemName: systemImage).font(.system(size: 15, weight: .medium))
                .foregroundStyle(enabled ? Theme.text1 : Theme.text3)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}

/// Every beat over the same second, so their shared shape shows and an odd one stands out.
private struct BeatOverlay: View {
    let beats: PulseSignal.Beats

    var body: some View {
        Canvas { context, size in
            let span = beats.seconds
            let x = { (seconds: Double) in CGFloat(seconds / span) * size.width }
            let y = ValueScale(low: -0.05, high: 1.05, top: 4, bottom: size.height - 18)
            for tick in stride(from: 0.0, through: span, by: span > 1.2 ? 0.5 : 0.25) {
                let at = x(tick)
                if tick > 0 { context.verticalLine(at: at, from: 0, to: size.height - 18, color: Theme.grid) }
                guard at < size.width - 18 else { continue }
                context.draw(ChartText.axis(tick == 0 ? "0" : String(format: "%gs", tick)), at: CGPoint(x: max(at, 1), y: size.height - 6),
                             anchor: tick == 0 ? .leading : .center)
            }
            func trace(_ values: [Double]) -> Path {
                var path = Path()
                for (i, value) in values.enumerated() {
                    let point = CGPoint(x: x(Double(i) / beats.rate), y: y.y(value))
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                return path
            }
            context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: size.height - 18)))
            for shape in beats.shapes {
                context.stroke(trace(shape), with: .color(Theme.text3.opacity(0.55)), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
            context.stroke(trace(beats.average), with: .color(Theme.red), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 150)
        .accessibilityElement()
        .accessibilityLabel("\(beats.shapes.count) beats overlaid, averaging \(Int(beats.bpm.rounded())) beats a minute")
    }
}

/// The whole burst, small, with a dot on each beat the overlay used.
private struct BurstStrip: View {
    let wave: PulseWave
    let signal: PulseSignal

    var body: some View {
        Canvas { context, size in
            let values = signal.values
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let y = ValueScale(low: low, high: high, top: 5, bottom: size.height - 5)
            let x = { (i: Int) in CGFloat(i) / CGFloat(values.count - 1) * size.width }
            var path = Path()
            // Past a few points a pixel, draw one point per pixel column so long bursts stay cheap.
            let stride = max(1, Int(Double(values.count) / Double(size.width) / 2))
            for i in Swift.stride(from: 0, to: values.count, by: stride) {
                let point = CGPoint(x: x(i), y: y.y(values[i]))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(Theme.text2), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            for peak in signal.beats?.peaks ?? [] {
                context.ringDot(at: CGPoint(x: x(peak), y: y.y(values[peak])), color: Theme.red, radius: 3, width: 1.5)
            }
        }
        .frame(height: 52)
        .accessibilityHidden(true)
    }
}

/// A burst made readable: band-passed, turned so each beat rises, and checked for noise.
struct PulseSignal {
    let values: [Double]
    let beats: Beats?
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
        beats = Beats(values, rate: wave.samplesPerSecond)
    }

    /// The burst cut into beats: each runs from its foot (the low point before the upstroke) to the
    /// next foot, scaled to 0–1 so shapes compare whatever the signal's strength.
    struct Beats {
        let shapes: [[Double]]
        /// The mean of the shapes at each instant, over the time most beats cover.
        let average: [Double]
        let peaks: [Int]
        let rate: Double
        let bpm: Double
        /// The overlay's width: a quarter longer than the average beat, so one badly cut beat can't stretch it.
        var seconds: Double { Double(average.count) / rate * 1.25 }

        init?(_ values: [Double], rate: Double) {
            // Peaks: the highest point within a quarter second either side, in the top quarter of the burst.
            let reach = max(1, Int(rate * 0.25))
            guard values.count > 2 * reach + 1 else { return nil }
            let floor = VitalPoint.percentile(values, 0.75)
            var peaks: [Int] = []
            for i in reach..<(values.count - reach) where values[i] > floor && values[i] == values[(i - reach)...(i + reach)].max() {
                if peaks.last.map({ i - $0 > reach }) ?? true { peaks.append(i) }
            }
            // A foot is the lowest point in the 0.6 s before its peak, never before the previous peak.
            let feet = peaks.enumerated().map { k, peak in
                let from = max(k > 0 ? peaks[k - 1] : 0, peak - Int(rate * 0.6))
                return values[from..<peak].indices.min { values[$0] < values[$1] } ?? from
            }
            // 30–180 bpm between feet; anything else is a missed or extra beat.
            let shapes = zip(feet, feet.dropFirst()).compactMap { start, end -> [Double]? in
                let length = Double(end - start) / rate
                guard (0.33...2).contains(length) else { return nil }
                let beat = Array(values[start..<end])
                guard let low = beat.min(), let high = beat.max(), high > low else { return nil }
                return beat.map { ($0 - low) / (high - low) }
            }
            guard shapes.count >= 3 else { return nil }
            let lengths = shapes.map(\.count).sorted()
            let common = lengths[lengths.count / 4]
            self.shapes = shapes
            average = (0..<common).map { i in
                let covering = shapes.filter { $0.count > i }
                return covering.map { $0[i] }.reduce(0, +) / Double(covering.count)
            }
            self.peaks = peaks
            self.rate = rate
            bpm = 60 * rate / Double(lengths[lengths.count / 2])
        }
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

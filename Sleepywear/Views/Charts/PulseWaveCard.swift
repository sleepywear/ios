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
            if !waves.isEmpty {
                // Each burst shows its cleanest stretch; until one is picked by hand, the cleanest burst shows.
                let picks = waves.map(PulseSignal.cleanest(in:))
                let cleanest = PulseSignal.best(picks.map(\.signal))
                let position = min(index ?? cleanest ?? waves.count - 1, waves.count - 1)
                let wave = picks[position].wave, signal = picks[position].signal
                header(wave, signal: signal, position: position)
                if index == nil, cleanest == nil {
                    Text(waves.count == 1
                         ? "This burst isn't steady enough to pick out single beats; the ring probably moved. Step through to see its raw signal."
                         : "None of these \(waves.count) bursts is steady enough to pick out single beats; the ring probably moved. Step through them to see the raw signal.")
                        .font(.subheadline).foregroundStyle(Theme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                } else {
                    ChartNote(pickNote(wave, signal: signal, burst: waves[position], automatic: index == nil))
                        .padding(.top, 6)
                    if signal.isClean, let beats = signal.beats {
                        BeatOverlay(beats: beats).padding(.top, 10)
                    } else {
                        Text("Too noisy to pick out single beats; the ring probably moved. Step to another burst.")
                            .font(.subheadline).foregroundStyle(Theme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
                    }
                    BurstStrip(wave: wave, signal: signal).padding(.top, 12)
                    let span = wave.samples.count < waves[position].samples.count
                        ? "the cleanest \(String(format: "%.0f", wave.seconds)) seconds of the burst"
                        : "the whole \(String(format: "%.0f", wave.seconds))-second burst"
                    ChartNote("Grey: each beat in the burst, from where it starts, scaled to the same height. Red: their average, the shape of one pulse. Below: \(span), dots on each beat. Light from the ring's optical sensor, filtered to 0.5–15 Hz (Goda 2024). First shown: the burst whose beats best match their average and keep the steadiest time (Orphanidou 2015).")
                        .padding(.top, 8)
                }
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

    /// Which stretch is showing and how clean it read, so an automatic pick can be checked.
    private func pickNote(_ wave: PulseWave, signal: PulseSignal, burst: PulseWave, automatic: Bool) -> String {
        var parts = [Format.clock(wave.start)]
        if automatic, waves.count > 1 { parts.insert("Cleanest of \(waves.count) bursts", at: 0) }
        if wave.samples.count < burst.samples.count {
            parts.append(String(format: "best %.0f s of %.0f", wave.seconds, burst.seconds))
        }
        if let quality = signal.quality {
            parts += [quality.passes ? "clean" : "noisy", String(format: "r %.2f", quality.match),
                      String(format: "rhythm ±%.0f%%", quality.variation * 100)]
        } else {
            parts.append("no beats found")
        }
        return parts.joined(separator: " · ")
    }

    private func header(_ wave: PulseWave, signal: PulseSignal, position: Int) -> some View {
        HStack(spacing: 4) {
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
    /// How readable the burst is, for picking the cleanest to show; nil when no beats were found.
    let quality: Quality?

    init(_ wave: PulseWave) {
        let filtered = Self.bandPass(wave.samples, rate: wave.samplesPerSecond)
        // The sensor's light falls as blood arrives, so raw readings dip with each beat. A beat rises
        // faster than it falls (Jerve 2024): turn the trace whichever way makes the steeper slope rise.
        let slopes = zip(filtered.dropFirst(), filtered).map { $0 - $1 }
        let rising = VitalPoint.percentile(slopes, 0.95), falling = -VitalPoint.percentile(slopes, 0.05)
        values = rising >= falling ? filtered : filtered.map { -$0 }
        let middle = Array(values.dropFirst(values.count / 20).dropLast(values.count / 20))
        let clean = Self.skewness(middle) > 0.5
        isClean = clean
        beats = Beats(values, rate: wave.samplesPerSecond)
        // A saturated sensor sits at its limit, so many readings share the burst's extremes.
        let low = wave.samples.min() ?? 0, high = wave.samples.max() ?? 0
        let clipped = high > low ? Double(wave.samples.filter { $0 == low || $0 == high }.count) / Double(wave.samples.count) : 1
        // Wander: what the filter took out below 0.5 Hz, against the pulse it kept.
        let drift = zip(wave.samples, filtered).map { $0 - $1 }
        let pulse = VitalPoint.percentile(filtered, 0.95) - VitalPoint.percentile(filtered, 0.05)
        let wander = pulse > 0 ? (VitalPoint.percentile(drift, 0.95) - VitalPoint.percentile(drift, 0.05)) / pulse : .infinity
        quality = beats.map { Quality($0, isClean: clean, clipped: clipped, wander: wander) }
    }

    /// The signal-quality measures behind the automatic pick. Beats that match their average and keep
    /// time at a plausible rate are what Orphanidou (2015) found best separates clean pulse recordings
    /// from motion; drift and a saturated sensor count against a burst too.
    struct Quality {
        /// Mean Pearson correlation of each beat with the average beat.
        let match: Double
        /// Spread of the foot-to-foot intervals at 40–180 bpm, as a fraction of their mean.
        let variation: Double
        /// Share of foot-to-foot intervals at 40–180 bpm; the rest are missed or extra beats.
        let plausible: Double
        let beatCount: Int
        /// Share of raw readings at the burst's highest or lowest value.
        let clipped: Double
        /// Drift below 0.5 Hz against the pulse, each as its 5th–95th percentile range.
        let wander: Double
        let isClean: Bool

        init(_ beats: Beats, isClean: Bool, clipped: Double, wander: Double) {
            let average = beats.average
            let matches = beats.shapes.compactMap { shape -> Double? in
                // Only as far as both run: beats are cut to different lengths.
                let length = min(shape.count, average.count)
                return length > 2 ? PulseSignal.correlation(Array(shape.prefix(length)), Array(average.prefix(length))) : nil
            }
            match = matches.isEmpty ? 0 : matches.reduce(0, +) / Double(matches.count)
            let steady = beats.intervals.filter { (60.0 / 180...60.0 / 40).contains($0) }
            plausible = beats.intervals.isEmpty ? 0 : Double(steady.count) / Double(beats.intervals.count)
            if steady.count > 1 {
                let mean = steady.reduce(0, +) / Double(steady.count)
                let variance = steady.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(steady.count)
                variation = variance.squareRoot() / mean
            } else {
                variation = 1
            }
            beatCount = beats.shapes.count
            self.clipped = clipped
            self.wander = wander
            self.isClean = isClean
        }

        /// Orphanidou's template-match cut-off was 0.86; a resting rhythm varies by well under a fifth
        /// beat to beat, even with breathing.
        var passes: Bool {
            isClean && beatCount >= 5 && match >= 0.86 && plausible >= 0.8 && variation <= 0.2 && clipped <= 0.02
        }

        /// Higher is cleaner: how alike the beats are, less their spread in time, missed beats, drift and clipping.
        var score: Double {
            match - variation - 0.5 * (1 - plausible) - 0.05 * min(max(wander - 1, 0), 10) - 5 * clipped
        }
    }

    /// The cleanest stretch of a burst: the whole of it, or in a long burst the best ten seconds,
    /// since a ring that moves for a moment spoils only part of it.
    static func cleanest(in wave: PulseWave) -> (wave: PulseWave, signal: PulseSignal) {
        let whole = (wave: wave, signal: PulseSignal(wave))
        let length = Int(wave.samplesPerSecond * 10), step = max(1, Int(wave.samplesPerSecond * 2.5))
        guard wave.samples.count >= length + 2 * step else { return whole }
        let windows = stride(from: 0, through: wave.samples.count - length, by: step).map { offset in
            let part = PulseWave(start: wave.start.addingTimeInterval(Double(offset) / wave.samplesPerSecond),
                                 samples: Array(wave.samples[offset..<(offset + length)]), samplesPerSecond: wave.samplesPerSecond)
            return (wave: part, signal: PulseSignal(part))
        }
        // Last on a near-tie wins, so the whole burst, with more beats behind the same shape, goes last.
        let candidates = windows + [whole]
        return best(candidates.map(\.signal)).map { candidates[$0] } ?? whole
    }

    /// The index of the signal to show: the best score among those that pass, the later one on a
    /// near-tie (for bursts, the more recent); nil when none pass.
    static func best(_ signals: [PulseSignal]) -> Int? {
        let scores = signals.map { signal in signal.quality.flatMap { $0.passes ? $0.score : nil } }
        guard let top = scores.compactMap({ $0 }).max() else { return nil }
        return scores.lastIndex { $0.map { $0 >= top - 0.02 } ?? false }
    }

    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, a.count > 1 else { return 0 }
        let meanA = a.reduce(0, +) / Double(a.count), meanB = b.reduce(0, +) / Double(b.count)
        var products = 0.0, squaresA = 0.0, squaresB = 0.0
        for (x, y) in zip(a, b) {
            products += (x - meanA) * (y - meanB)
            squaresA += (x - meanA) * (x - meanA)
            squaresB += (y - meanB) * (y - meanB)
        }
        guard squaresA > 0, squaresB > 0 else { return 0 }
        return products / (squaresA * squaresB).squareRoot()
    }

    /// The burst cut into beats: each runs from its foot (where the upstroke starts) to the
    /// next foot, scaled to 0–1 so shapes compare whatever the signal's strength.
    struct Beats {
        let shapes: [[Double]]
        /// The mean of the shapes at each instant, over the time most beats cover.
        let average: [Double]
        let peaks: [Int]
        /// Seconds between consecutive feet, including those too short or long to count as a beat.
        let intervals: [Double]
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
            // In a slow beat the reflected wave can top its own half second; it stands well short of the beat.
            let middle = VitalPoint.percentile(values, 0.5)
            let tall = VitalPoint.percentile(peaks.map { values[$0] - middle }, 0.75)
            peaks = peaks.filter { values[$0] - middle >= tall / 2 }
            // A foot is where the upstroke starts: its steepest slope traced back to the level of the lowest
            // point in the 0.6 s before the peak, never before the previous peak (Chiu 1991's intersecting
            // tangents). The lowest point alone wanders along a flat trough with any noise. A lowest point
            // at the very start of that span is still falling (often the filter settling at the burst's
            // start): the real foot is out of reach, so that beat isn't cut.
            let feet = peaks.enumerated().map { k, peak -> Int? in
                let from = max(k > 0 ? peaks[k - 1] : 0, peak - Int(rate * 0.6))
                guard let low = values[from..<peak].indices.min(by: { values[$0] < values[$1] }), low > from else { return nil }
                func rise(_ i: Int) -> Double { values[i + 1] - values[i] }
                guard let steep = (low..<peak).max(by: { rise($0) < rise($1) }) else { return low }
                let slope: Double = rise(steep)
                guard slope > 0 else { return low }
                return max(low, steep - Int(((values[steep] - values[low]) / slope).rounded()))
            }
            // 30–180 bpm between feet; anything else is a missed or extra beat.
            let shapes = zip(feet, feet.dropFirst()).compactMap { start, end -> [Double]? in
                guard let start, let end else { return nil }
                let length = Double(end - start) / rate
                guard (0.33...2).contains(length) else { return nil }
                let beat = Array(values[start..<end])
                guard let low = beat.min(), let high = beat.max(), high > low else { return nil }
                return beat.map { ($0 - low) / (high - low) }
            }
            guard shapes.count >= 3 else { return nil }
            let lengths = shapes.map { (shape: [Double]) in shape.count }.sorted()
            let common = lengths[lengths.count / 4]
            self.shapes = shapes
            average = (0..<common).map { i in
                let covering = shapes.filter { $0.count > i }
                return covering.map { $0[i] }.reduce(0, +) / Double(covering.count)
            }
            self.peaks = peaks
            intervals = zip(feet, feet.dropFirst()).compactMap { start, end -> Double? in
                guard let start, let end else { return nil }
                return Double(end - start) / rate
            }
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
        // Mirrored through the end point, not across it, so a drifting trace runs straight on: a fold
        // there is a kink the high-pass rings on through the burst's first beat.
        let first = samples[0], last = samples[samples.count - 1]
        let padded = samples[1...pad].reversed().map { 2 * first - $0 } + samples
            + samples[(samples.count - 1 - pad)..<(samples.count - 1)].reversed().map { 2 * last - $0 }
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

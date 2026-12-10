import SwiftUI

/// Studies as tappable references, each opening its DOI.
struct SourceList: View {
    let sources: [Source]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow("SOURCES").accessibilityAddTraits(.isHeader)
            ForEach(sources) { source in
                Link(destination: source.url) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(source.citation).font(.footnote).foregroundStyle(Theme.text1)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.text3)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityHint("Opens the paper")
            }
        }
    }
}

/// Every figure sleepywear works out itself or takes from the ring, how, and on what evidence.
struct MethodsView: View {
    private struct Method: Identifiable {
        let title: String
        let text: String
        let sources: [Source]
        var id: String { title }
    }

    private static let methods: [Method] = [
        Method(title: "RESTING HEART RATE",
               text: "The lowest ten minutes in a row of the night: two back-to-back five-minute averages from the ring. Nightly heart rate from the ring is within about 1 bpm of an ECG.",
               sources: [.kinnunen2020, .dial2025]),
        Method(title: "HRV",
               text: "RMSSD over five minutes at a time while you sleep, averaged across the night. Nightly values usually agree with an ECG within 5–10%; single five-minute values are much noisier.",
               sources: [.cao2022, .dial2025, .miller2022]),
        Method(title: "DAYTIME HEART RATE",
               text: "The median of each five minutes of beats that passed the ring's own quality check, from 30 to 240 bpm. Ring heart rate has been validated mainly in sleep, not while moving.",
               sources: [.dial2025]),
        Method(title: "BREATHING RATE",
               text: "The ring's estimate from how breathing speeds and slows the heart, kept only while asleep; the night's figure is the median. After 14 nights, a rise against the median of the last 30 is noted.",
               sources: [.charlton2016, .natarajan2021, .miller2020]),
        Method(title: "BLOOD OXYGEN",
               text: "The ring's red-to-infrared ratio turned into a percentage with Oura's calibration curve. Ratios outside 0.40–1.45 are dropped as artefacts. The night's figure is the median, with the share of readings under 90%. Not independently validated against blood samples.",
               sources: [.nitzan2014, .baumert2020, .louie2018, .sjoding2020]),
        Method(title: "SKIN TEMPERATURE",
               text: "The ring's stable sleeping finger temperature, shown against the median of your last 30 nights once there are 14. Under 0.3 °C is ordinary; 0.3 is mild, 0.5 notable, 1 °C a large change.",
               sources: [.krauchi1999, .maijala2019, .smarr2020]),
        Method(title: "SLEEP STAGES",
               text: "The ring's own staging in 30-second steps. It matches a sleep lab on about 4 of every 5 steps, and on asleep vs awake about 9 of 10.",
               sources: [.svensson2024, .robbins2024]),
        Method(title: "ESTIMATED STAGES",
               text: "Only for nights the ring didn't stage, and never counted in a night's totals. The rules are open_health's signal staging over heart rate, HRV and movement. A model sees each 5-minute epoch's heart rate, its spread and movement (plus HRV and breathing for sleepypod's pod-native models), z-scored within the night as sleepypod computes them. Its stages are then smoothed across the night: the most likely sequence given how sleep moves between stages (deep and REM are entered from light), so lone 5-minute flips settle. The bundled challenger was trained on Apple Watch heart rate and motion scored by polysomnography, and is weak (κ about 0.35 there). Every model is scored against the ring's own stages on your nights in Settings.",
               sources: [.walch2019, .robbins2024]),
        Method(title: "SLEEP SCORE", text: SleepScore.method, sources: SleepScore.sources),
        Method(title: "CROWNS AGAINST YOUR USUAL",
               text: "HRV and resting heart rate crowns compare the night with the median of up to 30 earlier nights, from 3. A crown is earned only past half a standard deviation from it (at least 1), so ordinary night-to-night wobble neither wins nor loses one. That threshold is our own choice, after the fraction of individual variation HRV monitoring uses; studies haven't shown which size of change matters. Provisional until 14 nights.",
               sources: [.plews2013, .buchheit2014]),
        Method(title: "TIME ASLEEP",
               text: "Charts mark 7 hours, the least adults should regularly sleep.",
               sources: [.watson2015]),
        Method(title: "RESTLESSNESS",
               text: "A restless stretch is two or more 30-second windows in a row with at least 5 seconds of movement. Our own threshold: actigraphy has no standard one.",
               sources: [.smith2018]),
        Method(title: "STEPS",
               text: "When the ring isn't counting steps itself, each minute's intensity becomes a walking cadence by the CADENCE-Adults regression, capped at 150 steps a minute, none under 2.5 METs. Rings tend to count 1,000–4,000 more steps a day than a pedometer.",
               sources: [.tudorLocke2020, .kristiansson2023]),
        Method(title: "ENERGY",
               text: "Resting energy from the Mifflin–St Jeor equation, counted only for the part of today that has passed. Active energy is each minute's METs above 1, scaled to that resting rate rather than the standard 1 kcal per kg an hour, which overstates rest by about a fifth.",
               sources: [.frankenfield2005, .byrne2005]),
        Method(title: "DISTANCE",
               text: "Steps times a step length of 43% of your height.",
               sources: [.schantz2022]),
        Method(title: "ACTIVE MINUTES",
               text: "Minutes at moderate or vigorous effort: 3 METs or more.",
               sources: [.piercy2018]),
        Method(title: "PULSE WAVEFORM",
               text: "Raw light readings, band-passed at 0.5–15 Hz forward and backward so beats keep their timing, turned so the steeper slope rises, and marked noisy when their skewness is 0.5 or less. The sample rate is timed from each burst's own records where it can be.",
               sources: [.wolling2021, .goda2024, .jerve2024, .elgendi2016]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("How each figure is worked out, and the published studies behind it. Ring readings are estimates for your own tracking, not a medical device.")
                    .font(.subheadline).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                ForEach(Self.methods) { method in
                    VStack(alignment: .leading, spacing: 10) {
                        Eyebrow(method.title).accessibilityAddTraits(.isHeader)
                        Text(method.text).font(.subheadline).foregroundStyle(Theme.text1)
                            .fixedSize(horizontal: false, vertical: true)
                        SourceList(sources: method.sources)
                    }
                    .dataCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Methods & sources")
        .navigationBarTitleDisplayMode(.inline)
    }
}

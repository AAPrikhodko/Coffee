import SwiftUI

/// Hero artwork for Welcome v2 page 3 — "Discover your taste"
/// (Phase 8.5 / C99).
///
/// Composition
/// -----------
///
/// Donut chart with five brand-tinted arcs sweeping in
/// sequentially. Each arc is a `trim(from:to:)` over a `Circle`
/// stroke; the `.task`-driven phase animator advances the visible
/// `to` value so arcs look like they're "drawing themselves" in.
/// The hole at the centre houses a cup count that ticks up to
/// `Self.cupCount` over the same window — the same "total cups"
/// readout the Charts tab's donut shows in its centre.
///
/// Why arcs, not bars
/// ------------------
///
/// The Charts tab is the natural home for bar / line / area
/// visualisations; we want page 3 to *hint* at Charts without
/// looking like a Charts screenshot. A donut signals "categorical
/// breakdown" without dictating which axis or unit, so it sells
/// the "discover your taste" frame whatever the user's actual
/// data ends up being (drink type / size / time of day / …).
///
/// Reduce Motion
/// -------------
///
/// All five arcs render at full extent immediately, the count
/// snaps to its final value. No sweep, no ticking counter.
struct WelcomeDonutChartArtwork: View {

    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Drives the sweep + counter. Animates from 0 → 1 over
    /// `Self.entranceDuration` seconds.
    @State private var animationProgress: Double = 0

    /// Total entrance window — matches the page transition feel
    /// (~1.4s) so the donut finishes assembling around the same
    /// time the title text settles.
    private static let entranceDuration: Double = 1.4

    /// Five arcs with hand-tuned proportions that sum to 1.0. The
    /// distribution is intentionally a touch asymmetric — equal
    /// fifths look like a stock placeholder, while 0.32 / 0.24 /
    /// 0.18 / 0.14 / 0.12 reads as "real coffee drinker's
    /// breakdown". Colours pulled from the `DrinkAccent` palette
    /// the Charts tab actually uses, so the donut looks like a
    /// real Coffee chart, not a stock illustration.
    private let arcs: [(weight: Double, color: Color)] = [
        (0.32, Color.app.DrinkAccent.latte),
        (0.24, Color.app.DrinkAccent.espresso),
        (0.18, Color.app.DrinkAccent.cappuccino),
        (0.14, Color.app.DrinkAccent.americano),
        (0.12, Color.app.DrinkAccent.mocha)
    ]

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.10))
                .frame(width: 220, height: 220)
                .blur(radius: 24)

            donut
                .frame(width: 200, height: 200)

            centreLabel
        }
        .frame(width: 260, height: 260)
        .onAppear {
            if reduceMotion {
                animationProgress = 1.0
            } else {
                withAnimation(.easeInOut(duration: Self.entranceDuration)) {
                    animationProgress = 1.0
                }
            }
        }
    }

    // MARK: - Donut arcs

    /// Stack of five `Circle` strokes, each `trim`'d to its slice
    /// of the unit-circle and rotated to start where the previous
    /// arc ended. `animationProgress` (0 → 1) gates the visible
    /// extent so arcs draw in sequentially.
    private var donut: some View {
        ZStack {
            ForEach(0..<arcs.count, id: \.self) { i in
                arc(at: i)
            }
        }
        .accessibilityHidden(true)
    }

    /// One arc. The math:
    ///
    /// - `start` (cumulative weight before this arc) and `end`
    ///   (cumulative weight including this arc) are the natural
    ///   start/end of the arc on the unit circle.
    /// - `animationProgress * arcCount` is a "virtual cursor"
    ///   that advances through arcs sequentially. When the cursor
    ///   sits past `i`, this arc is fully drawn; mid-arc, the
    ///   visible end clamps between `start` and `end` proportional
    ///   to the cursor's progress within this arc's slot.
    private func arc(at i: Int) -> some View {
        let start = arcs.prefix(i).map(\.weight).reduce(0, +)
        let end = start + arcs[i].weight

        let arcCount = Double(arcs.count)
        let cursor = animationProgress * arcCount
        let localProgress = max(0, min(cursor - Double(i), 1))
        let visibleEnd = start + (end - start) * localProgress

        return Circle()
            .trim(from: start, to: visibleEnd)
            .stroke(arcs[i].color, style: StrokeStyle(lineWidth: 28, lineCap: .butt))
            // Rotate so 0° (the unit-circle's right edge) maps to
            // 12 o'clock — donut charts read top-down.
            .rotationEffect(.degrees(-90))
    }

    // MARK: - Centre label

    /// Final value of the centre counter. Ends in 8 so the Russian
    /// caption "чашек" stays grammatical without a plural lookup
    /// against a number that changes every frame.
    private static let cupCount: Double = 128

    /// Cup count that ticks up over the same window as the arcs.
    /// `monospacedDigit` keeps the width stable so the number
    /// doesn't reflow as it ticks (Apple Wallet / Health idiom for
    /// live counters).
    private var centreLabel: some View {
        let cups = Int((animationProgress * Self.cupCount).rounded())
        return VStack(spacing: 2) {
            Text(cups, format: .number)
                .font(.system(.title, design: .rounded, weight: .bold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(cups)))
                .foregroundStyle(Color.app.textPrimary)
            Text("welcome.artwork.donut.centre")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textSecondary)
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Donut chart") {
    WelcomeDonutChartArtwork(tint: Color.app.brandAccent)
        .padding()
        .background(Color.app.background)
}
#endif

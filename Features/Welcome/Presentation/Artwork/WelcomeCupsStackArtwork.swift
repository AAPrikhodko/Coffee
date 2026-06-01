import SwiftUI

/// Hero artwork for Welcome v2 page 1 — "Track your coffee journey"
/// (Phase 8.5 / C99).
///
/// Composition
/// -----------
///
/// Three coffee cup glyphs stacked diagonally, each entering with
/// its own staggered spring; gentle steam wisps drift upward over
/// the top cup forever (capped to a 6-second cycle so the GPU
/// doesn't churn while the screen is idle).
///
/// Visual language ties to the rest of the app:
///
/// - `cup.and.heat.waves.fill` — already the silhouette used by
///   `MilestoneCelebrationView` (C98) and `HomeInsightTile`'s
///   `firstSip` variant. The user has seen this glyph before.
/// - Brand-amber → brand-primary fill gradient on each cup, so the
///   stack reads as a warm coffee moment rather than three flat
///   icons.
///
/// Reduce Motion
/// -------------
///
/// When `\.accessibilityReduceMotion` is true, the steam particles
/// vanish and the cups are rendered in their final stacked
/// position with no entrance animation. The composition still
/// reads as "coffee-cups-stacked" — what's lost is the
/// choreography, not the meaning.
struct WelcomeCupsStackArtwork: View {

    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Drives the staggered cup entrance. Flips false → true once
    /// on appear; never flips back.
    @State private var hasAppeared: Bool = false

    /// Anchor used by `TimelineView(.animation)` to compute steam
    /// drift progress. Not used in Reduce Motion mode.
    @State private var startDate: Date = .now

    var body: some View {
        ZStack {
            // Soft ambient halo behind the stack so the cups have
            // somewhere to sit on a plain background. Same idiom as
            // `UnlockCelebrationView.medalArtwork`.
            Circle()
                .fill(tint.opacity(0.14))
                .frame(width: 220, height: 220)
                .blur(radius: 24)

            ZStack {
                cup(index: 0, offset: CGSize(width: -56, height: 36),  rotation: -8, size: 92,  delay: 0.10)
                cup(index: 1, offset: CGSize(width:  56, height: 18),  rotation:  9, size: 96,  delay: 0.22)
                cup(index: 2, offset: CGSize(width:  -8, height: -42), rotation: -2, size: 124, delay: 0.34)
            }

            if !reduceMotion {
                steamLayer
                    .frame(width: 80, height: 120)
                    .offset(x: -8, y: -120)
                    .opacity(hasAppeared ? 1 : 0)
                    .animation(.easeOut(duration: 0.6).delay(0.5), value: hasAppeared)
            }
        }
        .frame(width: 260, height: 260)
        .onAppear {
            startDate = .now
            // Reduce Motion: skip animation, jump directly to
            // final state. Animations are gated below by
            // `hasAppeared`, which becomes `true` instantly here.
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                    hasAppeared = true
                }
            }
        }
    }

    // MARK: - Cup glyph

    /// One cup with staggered scale entrance + lock-in shadow. The
    /// `delay` parameter staggers the three cups so they don't
    /// appear simultaneously — the eye reads "stack assembling".
    private func cup(
        index: Int,
        offset: CGSize,
        rotation: Double,
        size: CGFloat,
        delay: Double
    ) -> some View {
        Image(systemName: "cup.and.heat.waves.fill")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(
                LinearGradient(
                    colors: [tint, tint.opacity(0.75)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .shadow(color: tint.opacity(0.30), radius: 12, x: 0, y: 6)
            .rotationEffect(.degrees(rotation))
            .offset(offset)
            .scaleEffect(hasAppeared ? 1.0 : 0.4)
            .opacity(hasAppeared ? 1.0 : 0.0)
            .animation(
                reduceMotion
                    ? nil
                    : .spring(response: 0.5, dampingFraction: 0.65).delay(delay),
                value: hasAppeared
            )
            .accessibilityHidden(true)
    }

    // MARK: - Steam particles

    /// Three deterministic steam wisps drifting upward in a 6-second
    /// loop. Each wisp is a `circle.fill` that fades in, climbs
    /// 80pt, and fades out. Phase-shifted so the layer reads as
    /// continuous gentle steam rather than synchronised pulses.
    private var steamLayer: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    steamParticle(index: i, elapsed: elapsed)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func steamParticle(index: Int, elapsed: TimeInterval) -> some View {
        let cycleLength: Double = 3.6
        let phase = Double(index) * 1.2
        let progress = ((elapsed - phase).truncatingRemainder(dividingBy: cycleLength) / cycleLength)
        // Triangular fade-in/out: 0–0.25 ramps in, 0.25–0.75
        // plateau, 0.75–1.0 ramps out.
        let opacity: Double = {
            let p = max(0, min(progress, 1))
            if p < 0.25 { return p / 0.25 * 0.55 }
            if p > 0.75 { return (1 - p) / 0.25 * 0.55 }
            return 0.55
        }()
        // Slight horizontal sway via sin so the steam doesn't read
        // as a perfectly straight vertical line.
        let x = Foundation.sin(progress * .pi * 2 + phase) * 8 + Double(index - 1) * 16
        let y = -progress * 80
        return Image(systemName: "circle.fill")
            .font(.system(size: 12 + CGFloat(index) * 2))
            .foregroundStyle(Color.white.opacity(0.85))
            .blur(radius: 4)
            .opacity(opacity)
            .offset(x: x, y: y)
    }
}

#if DEBUG
#Preview("Cups stack") {
    WelcomeCupsStackArtwork(tint: Color.app.brandPrimary)
        .padding()
        .background(Color.app.background)
}
#endif

import SwiftUI

/// Hero artwork for Welcome v2 page 4 — "Unlock achievements"
/// (Phase 8.5 / C99).
///
/// Composition
/// -----------
///
/// Three medal discs (gold / silver / bronze) arranged podium-
/// style — gold tallest in the middle, silver left, bronze right
/// — with halos behind them. Sparkles drift through the layer
/// recycling the deterministic xorshift32 / particle-fade pattern
/// from `UnlockCelebrationView` (C85 / C86), so the visual
/// language is consistent with the actual achievement-unlocked
/// celebration the user will see later.
///
/// Why podium order
/// ----------------
///
/// The natural Olympic-style podium reads "earned the top spot,
/// then runners-up". Apple Fitness uses the same ordering for
/// medal grids in the Awards tab. Reads even when the user
/// hasn't yet matched the colour vocabulary to their meaning.
///
/// Reduce Motion
/// -------------
///
/// Sparkles vanish, medals snap directly to their final
/// positions. Halos remain (they're static gradients).
struct WelcomeMedalsArtwork: View {

    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasAppeared: Bool = false
    @State private var startDate: Date = .now

    var body: some View {
        ZStack {
            // Soft ambient halo — same idiom as the other artworks
            // for visual continuity.
            Circle()
                .fill(tint.opacity(0.14))
                .frame(width: 220, height: 220)
                .blur(radius: 24)

            if !reduceMotion {
                sparkleLayer
            }

            podium
        }
        .frame(width: 260, height: 260)
        .onAppear {
            startDate = .now
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.7)) {
                hasAppeared = true
            }
        }
    }

    // MARK: - Podium

    /// Three medals laid out as a podium — gold middle and tallest,
    /// silver left, bronze right. Each medal staggers in with its
    /// own delay so the eye reads "podium assembling" rather than
    /// "three icons appearing".
    private var podium: some View {
        ZStack {
            medal(
                color: bronze,
                icon: "3.circle.fill",
                offset: CGSize(width:  72, height: 22),
                size: 80,
                delay: 0.20
            )
            medal(
                color: silver,
                icon: "2.circle.fill",
                offset: CGSize(width: -72, height: 4),
                size: 92,
                delay: 0.10
            )
            medal(
                color: gold,
                icon: "star.fill",
                offset: CGSize(width: 0, height: -28),
                size: 112,
                delay: 0.0
            )
        }
    }

    /// One medal disc + halo + glyph. Uses the same gradient
    /// recipe as `AchievementDetailSheet.medalArtwork` (gold) but
    /// recoloured per podium position.
    private func medal(
        color: Color,
        icon: String,
        offset: CGSize,
        size: CGFloat,
        delay: Double
    ) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.4))
                .frame(width: size + 28, height: size + 28)
                .blur(radius: 18)
            Circle()
                .fill(color)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.5), lineWidth: 2)
                }
                .frame(width: size, height: size)
            Image(systemName: icon)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(Color.white)
                .symbolRenderingMode(.monochrome)
        }
        .offset(offset)
        .scaleEffect(hasAppeared ? 1.0 : 0.0)
        .opacity(hasAppeared ? 1.0 : 0.0)
        .animation(
            reduceMotion
                ? nil
                : .spring(response: 0.55, dampingFraction: 0.65).delay(delay),
            value: hasAppeared
        )
        .accessibilityHidden(true)
    }

    // MARK: - Palette

    private var gold: Color   { Color.app.brandAccent }
    private var silver: Color { Color(red: 0.78, green: 0.80, blue: 0.84) }
    private var bronze: Color { Color(red: 0.76, green: 0.51, blue: 0.32) }

    // MARK: - Sparkles

    /// Eight deterministic sparkle / dot particles drifting upward
    /// through the medal stack. Same xorshift32 seed pattern as
    /// `UnlockCelebrationView` so screenshots / previews are
    /// reproducible. Cycle length matches the page's "settled"
    /// window — sparkles loop forever (hence the modulo) but
    /// never cluster.
    private var sparkleLayer: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                ZStack {
                    ForEach(particles(), id: \.index) { particle in
                        sparkleParticle(particle, elapsed: elapsed, in: geo.size)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private struct Particle {
        let index: Int
        let xUnit: Double
        let startYUnit: Double
        let size: CGFloat
        let kind: Kind
        let phase: Double
        enum Kind { case sparkle, dot }
    }

    private func particles() -> [Particle] {
        // Constant seed — same artwork every time the page is
        // shown. Use a fixed number (`0xC0FFEE` — a fun nod to
        // the product) so the design is reproducible across
        // launches / snapshot tests.
        var seed: UInt32 = 0x00C0FFEE
        func next() -> Double {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Double(seed) / Double(UInt32.max)
        }
        return (0..<8).map { i in
            Particle(
                index: i,
                xUnit: 0.1 + next() * 0.8,
                startYUnit: 0.6 + next() * 0.4,
                size: 6 + CGFloat(next()) * 10,
                kind: i.isMultiple(of: 2) ? .sparkle : .dot,
                phase: next() * 1.6
            )
        }
    }

    private func sparkleParticle(_ p: Particle, elapsed: Double, in size: CGSize) -> some View {
        let cycleLength = 3.2
        let progress = ((elapsed - p.phase).truncatingRemainder(dividingBy: cycleLength)) / cycleLength
        let pp = max(0, min(progress, 1))
        let yOffset = -pp * 160
        let opacity: Double = {
            if pp < 0.2 { return (pp / 0.2) * 0.55 }
            if pp > 0.8 { return ((1 - pp) / 0.2) * 0.55 }
            return 0.55
        }()
        return Group {
            switch p.kind {
            case .sparkle:
                Image(systemName: "sparkle")
                    .font(.system(size: p.size, weight: .regular))
                    .foregroundStyle(Color.app.brandAccent)
            case .dot:
                Circle()
                    .fill(Color.white)
                    .frame(width: p.size * 0.5, height: p.size * 0.5)
            }
        }
        .opacity(opacity)
        .position(
            x: p.xUnit * size.width,
            y: p.startYUnit * size.height + yOffset
        )
    }
}

#if DEBUG
#Preview("Medals") {
    WelcomeMedalsArtwork(tint: Color.app.brandAccent)
        .padding()
        .background(Color.app.background)
}
#endif

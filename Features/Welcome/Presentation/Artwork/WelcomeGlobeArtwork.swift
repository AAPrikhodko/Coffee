import SwiftUI

/// Hero artwork for Welcome v2 page 2 — "See where coffee takes
/// you" (Phase 8.5 / C99).
///
/// Composition
/// -----------
///
/// `globe.europe.africa.fill` SF Symbol large + five pulsing pin
/// dots scattered deterministically over the disc. The pins use
/// `xorshift32` seeded by a constant (page id is fixed) so the
/// layout is stable across launches / snapshots / screenshot
/// tests. The globe rotates very slowly via a continuous
/// `TimelineView` clock — Apple Maps splash screen idiom: the
/// globe feels alive but doesn't compete with the title text.
///
/// Reduce Motion
/// -------------
///
/// Static globe + static pins (no rotation, no pulse). The image
/// still reads as "world coverage" without the choreography.
struct WelcomeGlobeArtwork: View {

    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasAppeared: Bool = false
    @State private var startDate: Date = .now

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.16))
                .frame(width: 220, height: 220)
                .blur(radius: 24)

            globe
                .scaleEffect(hasAppeared ? 1.0 : 0.85)
                .opacity(hasAppeared ? 1.0 : 0.0)

            pinLayer
                .opacity(hasAppeared ? 1.0 : 0.0)
        }
        .frame(width: 260, height: 260)
        .onAppear {
            startDate = .now
            withAnimation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.75)) {
                hasAppeared = true
            }
        }
    }

    private var globe: some View {
        Group {
            if reduceMotion {
                Image(systemName: "globe.europe.africa.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 180, height: 180)
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.30), radius: 18, x: 0, y: 10)
            } else {
                // Slow rotation tied to wall-clock so it doesn't
                // re-start every appearance — Apple Maps "Earth"
                // splash idiom.
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let elapsed = context.date.timeIntervalSince(startDate)
                    Image(systemName: "globe.europe.africa.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 180, height: 180)
                        .foregroundStyle(tint)
                        .shadow(color: tint.opacity(0.30), radius: 18, x: 0, y: 10)
                        .rotationEffect(.degrees(elapsed * 6))
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Five deterministic pulsing pin dots scattered across the
    /// globe's disc. Positions use unit coordinates against a
    /// 220pt frame so the layout is screen-size-independent.
    private var pinLayer: some View {
        let pins = pinPositions()
        return ZStack {
            ForEach(pins, id: \.index) { pin in
                pinDot(pin)
            }
        }
        .frame(width: 220, height: 220)
        .accessibilityHidden(true)
    }

    private struct PinPosition {
        let index: Int
        let xUnit: Double
        let yUnit: Double
        let phase: Double
    }

    private func pinPositions() -> [PinPosition] {
        // Hand-curated coordinates that look like cities on the
        // globe glyph — central Europe / North Africa / South
        // America / South-East Asia / North America. Curated, not
        // random, so the design is reproducible.
        [
            PinPosition(index: 0, xUnit: 0.50, yUnit: 0.32, phase: 0.00),
            PinPosition(index: 1, xUnit: 0.62, yUnit: 0.46, phase: 0.40),
            PinPosition(index: 2, xUnit: 0.36, yUnit: 0.60, phase: 0.80),
            PinPosition(index: 3, xUnit: 0.72, yUnit: 0.62, phase: 1.20),
            PinPosition(index: 4, xUnit: 0.30, yUnit: 0.40, phase: 1.60)
        ]
    }

    private func pinDot(_ pin: PinPosition) -> some View {
        Group {
            if reduceMotion {
                staticPin(at: pin)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let elapsed = context.date.timeIntervalSince(startDate)
                    let cycle: Double = 2.0
                    let progress = ((elapsed - pin.phase).truncatingRemainder(dividingBy: cycle) / cycle)
                    let p = max(0, min(progress, 1))
                    // Pulse: 0–0.3 grows + bright, 0.3–1.0 fades
                    // back to baseline. Halo grows wider than the
                    // dot to sell the pulse.
                    let pulseScale = 1.0 + (p < 0.3 ? p / 0.3 * 1.6 : (1.0 - (p - 0.3) / 0.7) * 1.6)
                    let pulseOpacity = p < 0.3 ? 0.6 : (1.0 - p) * 0.6
                    pulsingPin(at: pin, pulseScale: pulseScale, pulseOpacity: pulseOpacity)
                }
            }
        }
    }

    private func staticPin(at pin: PinPosition) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 10, height: 10)
            .overlay(
                Circle()
                    .stroke(tint, lineWidth: 2)
            )
            .position(x: pin.xUnit * 220, y: pin.yUnit * 220)
    }

    private func pulsingPin(at pin: PinPosition, pulseScale: Double, pulseOpacity: Double) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(pulseOpacity))
                .frame(width: 10, height: 10)
                .scaleEffect(pulseScale)
            Circle()
                .fill(Color.white)
                .frame(width: 10, height: 10)
                .overlay(
                    Circle()
                        .stroke(tint, lineWidth: 2)
                )
        }
        .position(x: pin.xUnit * 220, y: pin.yUnit * 220)
    }
}

#if DEBUG
#Preview("Globe") {
    WelcomeGlobeArtwork(tint: Color.app.brandSecondary)
        .padding()
        .background(Color.app.background)
}
#endif

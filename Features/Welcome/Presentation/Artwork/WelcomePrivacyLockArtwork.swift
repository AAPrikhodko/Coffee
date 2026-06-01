import SwiftUI

/// Hero artwork for Welcome v2 page 5 — "Your coffee, your data"
/// (Phase 8.5 / C99).
///
/// Composition
/// -----------
///
/// `lock.shield.fill` SF Symbol large + a soft brand halo + two
/// concentric shield outlines that pulse gently. The "lock
/// engages" entrance — `lock.open.fill` rotates briefly, then
/// flips to `lock.fill` with a satisfying spring-snap — sells the
/// "secured" promise without being heavy-handed about it.
///
/// Why no sparkles
/// ---------------
///
/// Pages 1-4 used motion to sell "discovery / fun / achievement".
/// Page 5 is the closing trust note; particles would feel out of
/// register with the calm copy. The pulsing halo carries enough
/// life on its own.
///
/// Reduce Motion
/// -------------
///
/// Lock starts in the closed state immediately, halo doesn't
/// pulse. Composition still reads as "secure".
struct WelcomePrivacyLockArtwork: View {

    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasAppeared: Bool = false
    /// Latches to `true` ~0.6s after appear so the lock animates
    /// from open → closed. Reduce Motion mode skips straight to
    /// the closed state.
    @State private var isLocked: Bool = false
    @State private var startDate: Date = .now

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.16))
                .frame(width: 220, height: 220)
                .blur(radius: 24)

            haloLayer

            Image(systemName: isLocked ? "lock.shield.fill" : "lock.open.fill")
                .font(.system(size: 110, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .shadow(color: tint.opacity(0.30), radius: 18, x: 0, y: 10)
                .symbolRenderingMode(.monochrome)
                .scaleEffect(hasAppeared ? 1.0 : 0.6)
                .opacity(hasAppeared ? 1.0 : 0.0)
                .accessibilityHidden(true)
        }
        .frame(width: 260, height: 260)
        .onAppear {
            startDate = .now
            if reduceMotion {
                hasAppeared = true
                isLocked = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) {
                    hasAppeared = true
                }
                // Delay the lock-engage ~0.6s so the user reads
                // "open" first, then "closed" — sells the action.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                        isLocked = true
                    }
                }
            }
        }
    }

    // MARK: - Halo

    /// Two concentric shield outlines that pulse gently outward.
    /// `TimelineView` ticks the radius / opacity so the halos
    /// breathe without re-triggering layout.
    @ViewBuilder
    private var haloLayer: some View {
        if reduceMotion {
            staticHalos
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                animatedHalos(elapsed: elapsed)
            }
            .accessibilityHidden(true)
        }
    }

    private var staticHalos: some View {
        ZStack {
            Circle()
                .strokeBorder(tint.opacity(0.30), lineWidth: 1)
                .frame(width: 200, height: 200)
            Circle()
                .strokeBorder(tint.opacity(0.18), lineWidth: 1)
                .frame(width: 240, height: 240)
        }
    }

    private func animatedHalos(elapsed: Double) -> some View {
        let cycle: Double = 2.4
        let p1 = (elapsed.truncatingRemainder(dividingBy: cycle)) / cycle
        let p2 = ((elapsed + cycle * 0.5).truncatingRemainder(dividingBy: cycle)) / cycle
        return ZStack {
            haloRing(progress: p1, baseSize: 180, growBy: 80)
            haloRing(progress: p2, baseSize: 180, growBy: 80)
        }
    }

    private func haloRing(progress: Double, baseSize: CGFloat, growBy: CGFloat) -> some View {
        let size = baseSize + growBy * progress
        // Fade in 0–0.2, plateau 0.2–0.7, fade out 0.7–1.0.
        let opacity: Double = {
            if progress < 0.2 { return progress / 0.2 * 0.35 }
            if progress > 0.7 { return (1 - progress) / 0.3 * 0.35 }
            return 0.35
        }()
        return Circle()
            .strokeBorder(tint.opacity(opacity), lineWidth: 1.5)
            .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview("Privacy lock") {
    WelcomePrivacyLockArtwork(tint: Color.app.brandPrimary)
        .padding()
        .background(Color.app.background)
}
#endif

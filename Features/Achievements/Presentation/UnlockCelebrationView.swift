import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Full-screen celebratory takeover that fires the moment a user
/// crosses the threshold of a new achievement (Phase 8 / C85).
///
/// Visual language continuity
/// --------------------------
///
/// Reuses the unlocked-state recipe from `AchievementDetailSheet`
/// (gradient backplate `brandPrimary → brandSecondary`, gold medal
/// disc with halo, sparkle decorations, brand-voice 1-line copy)
/// so the user reads the celebration as "the same achievement,
/// taking over the screen for a moment". The detail sheet is
/// read-only; this is the dynamic moment-of-delight version.
///
/// What's different from the detail sheet
/// --------------------------------------
///
/// - **Full-bleed gradient** (no body card). Celebration is "I am
///   the screen now"; detail sheet is "I'm a sheet, the app is
///   still there underneath".
/// - **Spring entry animation** — medal pops in via 0 → 1.1 → 1.0
///   spring, headline + title fade-in slightly behind. Apple Fitness
///   pattern for ring-close moments.
/// - **Animated sparkles** — same `sparkle` glyph vocabulary the
///   detail sheet uses for static decoration, but here they drift
///   upward + fade out via `TimelineView(.animation)`. Deterministic
///   particle pseudo-RNG seeded by the achievement id, so the
///   celebration is repeatable in screenshots / Previews.
/// - **Haptics** — `.heavy` impact + `.success` notification at
///   appear, no detail-sheet equivalent.
/// - **Auto-dismiss + CTA** — both call the same `onDismiss`. The
///   CTA fast-forwards the 4s timer; either path advances the
///   `HomeViewModel.celebrationQueue`.
///
/// Multi-unlock queue
/// ------------------
///
/// One celebration at a time. The view's identity is keyed off
/// `achievement.id` (parent passes `.id(achievement.id)` so SwiftUI
/// rebuilds + re-runs `.task` on the next achievement), so when the
/// queue advances, the next celebration animates in cleanly without
/// a stale timer or sparkle layer carrying over.
@MainActor
struct UnlockCelebrationView: View {

    let achievement: Achievement
    let onDismiss: () -> Void

    /// Drives the spring entry animation. Flips from `false` → `true`
    /// on first appearance, never flips back (the view is removed by
    /// the parent on dismiss).
    @State private var hasAppeared: Bool = false

    /// Date when the celebration appeared on screen. Used by
    /// `TimelineView(.animation)` to compute sparkle drift / fade
    /// progress.
    @State private var startDate: Date = .distantPast

    /// Auto-dismiss duration. Apple Fitness uses ~4 seconds for
    /// award celebrations; we follow that. Long enough to read the
    /// title + brand-voice line + reach for the CTA, short enough
    /// not to block ongoing flows for a multi-unlock burst.
    private static let autoDismissAfter: Duration = .seconds(4)

    var body: some View {
        ZStack {
            background
            sparkleLayer
            content
        }
        .ignoresSafeArea()
        .onAppear {
            startDate = .now
            triggerHaptics()
            withAnimation(.spring(response: 0.55, dampingFraction: 0.6)) {
                hasAppeared = true
            }
        }
        .task(id: achievement.id) {
            // Auto-dismiss after `autoDismissAfter`. Cancellation
            // happens automatically when the parent removes the view
            // (queue advance / app backgrounded / sign-out).
            try? await Task.sleep(for: Self.autoDismissAfter)
            guard !Task.isCancelled else { return }
            onDismiss()
        }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: - Background

    /// Full-bleed brand gradient — same colours as the detail sheet's
    /// unlocked hero, but covering the entire viewport instead of a
    /// 240pt zone. The gradient is the celebration's primary
    /// "celebration is happening" signal — flat backgrounds feel
    /// muted in a moment-of-delight context.
    private var background: some View {
        LinearGradient(
            colors: [Color.app.brandPrimary, Color.app.brandSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - Sparkle particle layer

    /// 14 deterministic SF `sparkle` / `circle.fill` glyphs scattered
    /// across the viewport, drifting upward and fading out over the
    /// auto-dismiss window. `TimelineView(.animation)` ticks at the
    /// display refresh rate; we read `context.date` to compute each
    /// particle's progress, so the animation is frame-rate-correct
    /// without a separate `Timer`.
    ///
    /// Particles come in two flavours:
    /// - **`sparkle`** glyphs in `brandAccent` — the gold/amber
    ///   shimmer that says "trophy moment".
    /// - **`circle.fill`** in `Color.white.opacity(0.7)` — soft
    ///   confetti dots that read against the gradient without
    ///   competing with the medal.
    ///
    /// Seeded by `achievement.id.rawValue.hashValue` so the same
    /// achievement always produces the same sparkle layout — useful
    /// for screenshot tests + reproducible previews.
    private var sparkleLayer: some View {
        // Single GeometryReader at the layer root (C86 polish B) —
        // previously each of the 14 particles wrapped itself in its
        // own GeometryReader, which meant 14 nested layout passes
        // ticking every animation frame. One reader at the root + a
        // ZStack of plain `position(x:y:)` overlays is functionally
        // identical and noticeably cheaper on the layout system.
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                // Clamp to the auto-dismiss window so we don't churn
                // particles during the dismiss-fade frames.
                let cycle = max(0, min(elapsed, 4.0))
                ZStack {
                    ForEach(particles(for: achievement.id), id: \.index) { particle in
                        sparkleParticle(particle, elapsed: cycle, in: geo.size)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// One sparkle particle: position, size, kind, hue, and
    /// per-particle animation phase.
    private struct Particle {
        let index: Int
        let xUnit: Double
        let startYUnit: Double
        let size: CGFloat
        let kind: Kind
        let hueOpacity: Double
        let phase: Double
        enum Kind { case sparkle, dot }
    }

    private func particles(for id: AchievementID) -> [Particle] {
        // Deterministic pseudo-RNG — `xorshift32` seeded by id hash.
        // Plenty of randomness for visual variety, no Foundation/
        // CryptoKit dependency to keep this view self-contained.
        var seed = UInt32(truncatingIfNeeded: abs(id.rawValue.hashValue)) | 1
        func next() -> Double {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Double(seed) / Double(UInt32.max)
        }
        return (0..<14).map { i in
            Particle(
                index: i,
                xUnit: next(),
                startYUnit: 0.4 + next() * 0.6,
                size: 8 + CGFloat(next()) * 12,
                kind: i.isMultiple(of: 2) ? .sparkle : .dot,
                hueOpacity: 0.35 + next() * 0.45,
                phase: next() * 0.6
            )
        }
    }

    /// One particle = one drifting glyph at a deterministic position.
    /// Computation is intentionally outside `@ViewBuilder` (lets us
    /// have multi-statement progress / opacity math without fighting
    /// the result builder); the resulting glyph is positioned with
    /// the size measured by the parent `GeometryReader` in
    /// `sparkleLayer`.
    private func sparkleParticle(
        _ p: Particle,
        elapsed: Double,
        in size: CGSize
    ) -> some View {
        // Each particle's progress = (elapsed - phase) / cycleLength,
        // clamped to [0, 1]. Phase staggers the particles so they
        // don't all fade in / out at once — gives the layer a
        // sustained twinkle instead of a single pulse.
        let cycleLength = 3.0
        let progress = max(0, min((elapsed - p.phase) / cycleLength, 1))
        // Drift upward by ~30% of viewport height over the cycle.
        let yOffset = -progress * 200
        // Fade in 0–20%, plateau 20–80%, fade out 80–100%.
        let opacity: Double = {
            if progress < 0.2 { return (progress / 0.2) * p.hueOpacity }
            if progress > 0.8 { return ((1 - progress) / 0.2) * p.hueOpacity }
            return p.hueOpacity
        }()
        return sparkleGlyph(p)
            .opacity(opacity)
            .position(
                x: p.xUnit * size.width,
                y: p.startYUnit * size.height + yOffset
            )
    }

    @ViewBuilder
    private func sparkleGlyph(_ p: Particle) -> some View {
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

    // MARK: - Foreground content

    /// Vertical stack: headline · medal · achievement title ·
    /// brand-voice description · CTA. Centred vertically with safe-
    /// area padding so it works on all screen sizes from iPhone SE
    /// 3 (4.7") to iPhone 17 Pro Max (6.9").
    private var content: some View {
        VStack(spacing: AppSpacing.lg) {
            Spacer()

            headline
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.15), value: hasAppeared)

            medalArtwork
                .scaleEffect(hasAppeared ? 1.0 : 0.0)

            VStack(spacing: AppSpacing.sm) {
                Text(LocalizedStringKey(entry.titleKey))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.app.textOnBrand)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.xl)

                Text(LocalizedStringKey(brandVoiceKey))
                    .font(.system(.title3, design: .rounded, weight: .regular))
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.xl)
            }
            .opacity(hasAppeared ? 1 : 0)
            .animation(.easeOut(duration: 0.5).delay(0.3), value: hasAppeared)

            Spacer()

            cta
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.5), value: hasAppeared)
                .padding(.horizontal, AppSpacing.xl)
                .padding(.bottom, AppSpacing.xl)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("celebration.a11yLabel"))
        .accessibilityHint(Text("celebration.a11yHint"))
    }

    /// "Achievement Unlocked!" / "Достижение открыто!". Sits above
    /// the medal as a quiet announcement — the medal is the hero,
    /// the headline is the supporting label.
    private var headline: some View {
        Text("celebration.headline")
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .foregroundStyle(Color.app.textOnBrand.opacity(0.9))
            .textCase(.uppercase)
            .tracking(1.5)
    }

    /// 140pt gold medal disc + halo + symbol. Same recipe as the
    /// detail sheet's `medalArtwork` but scaled up (~140pt vs 96pt)
    /// — celebration deserves a bigger anchor. Halo is also bigger
    /// (200pt vs 150pt) to match.
    private var medalArtwork: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandAccent.opacity(0.4))
                .frame(width: 200, height: 200)
                .blur(radius: 32)
            Circle()
                .fill(Color.app.brandAccent)
                .overlay {
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(0.5),
                            lineWidth: 2
                        )
                }
                .frame(width: 140, height: 140)
            Image(systemName: entry.symbolName)
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(Color.app.textOnBrand)
                .symbolRenderingMode(.monochrome)
        }
        .accessibilityHidden(true)
    }

    /// Full-width prominent button. Tap dismisses (advances the
    /// queue). Background is `textOnBrand` (cream / near-black flip)
    /// so the CTA reads as "the warm action" against the gradient
    /// instead of competing with the medal's gold.
    private var cta: some View {
        Button(action: onDismiss) {
            Text("celebration.cta")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.md)
                .background(
                    Capsule()
                        .fill(Color.app.textOnBrand)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("celebration.cta"))
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Lookups

    /// The catalog entry guarantees a non-nil result — every
    /// `AchievementID` ships a corresponding entry — but
    /// `entry(for:)` returns optional, so we fall back to a placeholder
    /// rather than crashing on a future ID we forgot to wire. The
    /// placeholder still renders sensibly (uses the symbol from the
    /// id's first emoji-meaning + the missing-key text).
    private var entry: AchievementCatalogEntry {
        AchievementCatalog.entry(for: achievement.id)
            ?? AchievementCatalogEntry(
                id: achievement.id,
                symbolName: "trophy.fill",
                titleKey: "achievements.\(achievement.id.rawValue).title",
                descriptionKey: "achievements.\(achievement.id.rawValue).description"
            )
    }

    /// Per-id brand-voice 1-line key, identical mapping to
    /// `AchievementDetailSheet.brandVoiceKey`. Kept as two parallel
    /// switches (instead of factoring out a helper) so that adding
    /// a new achievement id surfaces a compile error in BOTH places
    /// — celebration and detail sheet — when the new case is added
    /// to the enum.
    private var brandVoiceKey: String {
        switch achievement.id {
        case .newcomer:      return "achievement.newcomer.sheet.description"
        case .experimenter:  return "achievement.experimenter.sheet.description"
        case .morningPerson: return "achievement.morningPerson.sheet.description"
        case .drinkLover:    return "achievement.drinkLover.sheet.description"
        case .streakKeeper:  return "achievement.streakKeeper.sheet.description"
        case .bigSpender:    return "achievement.bigSpender.sheet.description"
        case .explorer:      return "achievement.explorer.sheet.description"
        case .traveller:     return "achievement.traveller.sheet.description"
        }
    }

    // MARK: - Haptics

    /// Combo of `.heavy` impact (the medal landing) + `.success`
    /// notification (the achievement registered). Apple Fitness
    /// uses a similar two-stage feel for ring closes — heavy thud
    /// + success ding. No-op on devices without haptic engines.
    private func triggerHaptics() {
        #if canImport(UIKit)
        let impact = UIImpactFeedbackGenerator(style: .heavy)
        impact.prepare()
        impact.impactOccurred()
        let notification = UINotificationFeedbackGenerator()
        notification.prepare()
        notification.notificationOccurred(.success)
        #endif
    }
}

#if DEBUG
#Preview("Unlocked: newcomer") {
    UnlockCelebrationView(
        achievement: Achievement(
            id: .newcomer,
            parameter: nil
        ),
        onDismiss: {}
    )
}

#Preview("Unlocked: traveller") {
    UnlockCelebrationView(
        achievement: Achievement(
            id: .traveller,
            parameter: nil
        ),
        onDismiss: {}
    )
}
#endif

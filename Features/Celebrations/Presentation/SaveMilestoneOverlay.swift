import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Top-anchored, ~340pt × ~200pt rounded card that fires on a save
/// when `SaveMilestoneEvaluator` produces a non-nil milestone
/// (Phase 8.5 / C98).
///
/// Why "light" instead of full-bleed
/// ---------------------------------
///
/// `UnlockCelebrationView` (C85) is the heaviest celebration in the
/// app — full-bleed gradient + 14 sparkle particles + medal hero +
/// CTA. It's reserved for achievement unlocks, which fire at most a
/// handful of times across a user's lifetime. Save-milestones fire
/// noticeably more often (~1-2× per week for an active user) so they
/// need a lighter recipe — same visual language ("celebration is
/// happening") but in a card-sized frame, not a screen-takeover.
///
/// Layout
/// ------
///
/// ```
/// ┌────────────────────────────────────────┐
/// │   sparkles drifting upward             │
/// │  ┌──────────────────────────────────┐  │
/// │  │  [60pt brand-gradient hero]      │  │
/// │  │  CENTURION                       │  │
/// │  │  100 cups and counting           │  │
/// │  └──────────────────────────────────┘  │
/// └────────────────────────────────────────┘
/// ```
///
/// The card sits ~80pt from the safe-area top so it doesn't collide
/// with the status bar / nav bar but is the first thing the user
/// sees when they look up after closing the AddRecord sheet. Tap
/// anywhere on the card to dismiss; auto-dismiss after 2.8s.
///
/// Reduce Motion
/// -------------
///
/// Sparkle drift layer is replaced with 6 static dots arranged
/// around the hero. Card entrance falls back to a plain opacity
/// fade. Counter "tracked uppercase" headline stays.
@MainActor
struct SaveMilestoneOverlay: View {

    let milestone: SaveMilestone
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hasAppeared: Bool = false
    @State private var startDate: Date = .distantPast

    private static let autoDismissAfter: Duration = .milliseconds(2800)

    var body: some View {
        ZStack {
            sparkleLayer
                .frame(maxWidth: .infinity, maxHeight: 220)
            card
        }
        .frame(maxWidth: 360)
        .padding(.horizontal, AppSpacing.lg)
        .scaleEffect(reduceMotion ? 1 : (hasAppeared ? 1 : 0.85))
        .opacity(hasAppeared ? 1 : 0)
        .onAppear {
            startDate = .now
            triggerHaptics()
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
                    hasAppeared = true
                }
            }
        }
        .onTapGesture { onDismiss() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(presentation.headlineKey))
        .accessibilityValue(Text(bodyText))
        .accessibilityAddTraits([.isButton, .updatesFrequently])
        .accessibilityHint(Text("save.milestone.a11yHint"))
        .task(id: milestone) {
            try? await Task.sleep(for: Self.autoDismissAfter)
            guard !Task.isCancelled else { return }
            onDismiss()
        }
    }

    // MARK: - Card

    private var card: some View {
        VStack(spacing: AppSpacing.md) {
            hero
            VStack(spacing: AppSpacing.xs) {
                Text(presentation.headlineKey)
                    .font(.app.caption2)
                    .fontWeight(.bold)
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.9))
                bodyTextView
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .foregroundStyle(Color.app.textOnBrand)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
            }
            .padding(.horizontal, AppSpacing.lg)
        }
        .padding(.vertical, AppSpacing.lg)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        }
        .appShadow(.medium)
    }

    // MARK: - Hero (per-milestone glyph)

    private var hero: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandAccent.opacity(0.35))
                .frame(width: 84, height: 84)
                .blur(radius: 12)
            Circle()
                .fill(Color.app.brandAccent)
                .frame(width: 60, height: 60)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.4), lineWidth: 1)
                }
            Image(systemName: presentation.symbolName)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.app.textOnBrand)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Body text

    /// The localised body string with milestone-specific argument
    /// substitution. We materialise the string here (not via
    /// `Text(_:)` interpolation) because the substitution shape
    /// differs per case and pulling it into one helper keeps the
    /// view body readable.
    private var bodyText: String {
        switch milestone {
        case .firstCup:
            return NSLocalizedString("save.milestone.firstCup.body", comment: "")
        case .cupTotal(let count):
            return String(
                format: NSLocalizedString("save.milestone.cupTotal.body", comment: ""),
                count
            )
        case .streak(let days):
            return String(
                format: NSLocalizedString("save.milestone.streak.body", comment: ""),
                days
            )
        case .countryNew(_, let total):
            return String(
                format: NSLocalizedString("save.milestone.country.body", comment: ""),
                total
            )
        case .placeNew(let name, _):
            return String(
                format: NSLocalizedString("save.milestone.place.body", comment: ""),
                name
            )
        case .currencyNew(_, let total):
            return String(
                format: NSLocalizedString("save.milestone.currency.body", comment: ""),
                total
            )
        case .expensive:
            return NSLocalizedString("save.milestone.expensive.body", comment: "")
        }
    }

    private var bodyTextView: some View {
        Text(bodyText)
            .monospacedDigit()
    }

    // MARK: - Per-milestone presentation

    /// Pairs each milestone case with its SF symbol + the
    /// `Localizable.xcstrings` key for the headline. Body strings
    /// live in `bodyText` (above) because most embed dynamic args.
    private var presentation: MilestonePresentation {
        switch milestone {
        case .firstCup:
            return MilestonePresentation(
                symbolName: "cup.and.heat.waves.fill",
                headlineKey: "save.milestone.firstCup.headline"
            )
        case .cupTotal:
            return MilestonePresentation(
                symbolName: "medal.fill",
                headlineKey: "save.milestone.cupTotal.headline"
            )
        case .streak:
            return MilestonePresentation(
                symbolName: "flame.fill",
                headlineKey: "save.milestone.streak.headline"
            )
        case .countryNew:
            return MilestonePresentation(
                symbolName: "globe.europe.africa.fill",
                headlineKey: "save.milestone.country.headline"
            )
        case .placeNew:
            return MilestonePresentation(
                symbolName: "mappin.and.ellipse",
                headlineKey: "save.milestone.place.headline"
            )
        case .currencyNew:
            return MilestonePresentation(
                symbolName: "dollarsign.circle.fill",
                headlineKey: "save.milestone.currency.headline"
            )
        case .expensive:
            return MilestonePresentation(
                symbolName: "crown.fill",
                headlineKey: "save.milestone.expensive.headline"
            )
        }
    }

    private struct MilestonePresentation {
        let symbolName: String
        let headlineKey: LocalizedStringKey
    }

    // MARK: - Sparkle drift layer

    /// 6 deterministic sparkle / dot particles drifting upward over
    /// the auto-dismiss window. Same `xorshift32`-seeded recipe as
    /// `UnlockCelebrationView.sparkleLayer` but scaled down (6 vs
    /// 14 particles, 200pt vertical drift vs 200pt + smaller card
    /// frame) so it reads as "celebration is happening" without
    /// hijacking the screen.
    @ViewBuilder
    private var sparkleLayer: some View {
        if reduceMotion {
            staticSparkleLayer
        } else {
            animatedSparkleLayer
        }
    }

    private var animatedSparkleLayer: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                let cycle = max(0, min(elapsed, 2.8))
                ZStack {
                    ForEach(particles(), id: \.index) { particle in
                        sparkleParticle(particle, elapsed: cycle, in: geo.size)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Reduce-Motion fallback — six static sparkle glyphs around the
    /// card perimeter. Same brand-accent colour, same vocabulary as
    /// the animated layer, but no drift / fade.
    private var staticSparkleLayer: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { i in
                Image(systemName: "sparkle")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.app.brandAccent.opacity(0.7))
                    .offset(staticOffset(for: i))
            }
        }
        .accessibilityHidden(true)
    }

    private func staticOffset(for index: Int) -> CGSize {
        // Six points roughly evenly around a 200pt-wide ellipse,
        // skipping the top/bottom centres so the headline isn't
        // crowded.
        let angle = (Double(index) / 6.0) * (.pi * 2) + (.pi / 6)
        let radiusX: CGFloat = 150
        let radiusY: CGFloat = 80
        return CGSize(
            width: CGFloat(Foundation.cos(angle)) * radiusX,
            height: CGFloat(Foundation.sin(angle)) * radiusY
        )
    }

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

    private func particles() -> [Particle] {
        // Seed off the milestone's stable ID for repeatable previews
        // / screenshots. Same xorshift32 generator as
        // UnlockCelebrationView (intentional — visual continuity).
        var seed = UInt32(truncatingIfNeeded: abs(milestone.stableID().hashValue)) | 1
        func next() -> Double {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Double(seed) / Double(UInt32.max)
        }
        return (0..<6).map { i in
            Particle(
                index: i,
                xUnit: next(),
                startYUnit: 0.4 + next() * 0.6,
                size: 8 + CGFloat(next()) * 10,
                kind: i.isMultiple(of: 2) ? .sparkle : .dot,
                hueOpacity: 0.4 + next() * 0.4,
                phase: next() * 0.5
            )
        }
    }

    private func sparkleParticle(
        _ p: Particle,
        elapsed: Double,
        in size: CGSize
    ) -> some View {
        let cycleLength = 2.4
        let progress = max(0, min((elapsed - p.phase) / cycleLength, 1))
        let yOffset = -progress * 80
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

    // MARK: - Haptics

    private func triggerHaptics() {
        #if canImport(UIKit)
        if !reduceMotion {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
}

#Preview("Milestone — first cup") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        SaveMilestoneOverlay(
            milestone: .firstCup,
            onDismiss: {}
        )
    }
}

#Preview("Milestone — centurion") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        SaveMilestoneOverlay(
            milestone: .cupTotal(count: 100),
            onDismiss: {}
        )
    }
}

#Preview("Milestone — streak 7") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        SaveMilestoneOverlay(
            milestone: .streak(days: 7),
            onDismiss: {}
        )
    }
}

#Preview("Milestone — new country") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        SaveMilestoneOverlay(
            milestone: .countryNew(code: "JP", total: 5),
            onDismiss: {}
        )
    }
}

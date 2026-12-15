import SwiftUI

/// Free → Premium upgrade prompt.
///
/// Shipped as a placeholder for Phase 3 / C35: presents the value
/// story (unlimited custom entities, extended history, photos +
/// notes, achievements) and a disabled "Coming soon" CTA. The real
/// purchase flow + StoreKit lands in C35.x.
///
/// Design rationale
/// ----------------
///
/// - **Bottom sheet, not a full screen**. A modal full-screen on
///   "I just hit a soft limit" feels punitive — users expect Apple's
///   own quotas to surface as a sheet (see Apple's iCloud upsells).
/// - **Context-first hint**. When the sheet is opened in response
///   to a block, the very first line states *what* hit the limit
///   ("3 of 3 custom drinks used"). Without that context, users
///   tend to read "Premium" as a generic ad and bounce.
/// - **Curated bullets, not a feature dump**. Three bullets is the
///   sweet spot: enough to communicate the value tier, not so many
///   that the sheet becomes a brochure. Order is "what you came
///   for first" → "what's coming" so the user sees the relevant
///   benefit before scrolling.
/// - **No price visible yet**. We don't have StoreKit products
///   wired, and listing a fake "$3.99/mo" risks setting expectations
///   the App Store sheet can't immediately confirm. The CTA reads
///   "Coming soon" so the gap is honest.
struct PaywallSheet: View {

    /// Optional context — when present, drives the contextual
    /// banner at the top. `nil` means the sheet was opened from a
    /// generic upgrade entry point (e.g. a future Settings row).
    let block: BlockReason?

    /// Called when the user taps "Maybe later" or dismisses the
    /// sheet via the drag indicator. The host view normally just
    /// nils out the binding driving `.sheet(isPresented:)`.
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.xl) {
            hero
            if let block { contextBanner(for: block) }
            features
            Spacer(minLength: 0)
            ctaStack
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.xl)
        .padding(.bottom, AppSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.app.sheetBackground.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("paywall.sheet")
    }

    // MARK: - Hero

    @ViewBuilder
    private var hero: some View {
        VStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.12))
                    .frame(width: 88, height: 88)
                Image(systemName: "crown.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
            .accessibilityHidden(true)

            VStack(spacing: AppSpacing.xxs) {
                Text("paywall.title")
                    .font(.app.title2.weight(.bold))
                    .foregroundStyle(Color.app.textPrimary)
                Text("paywall.subtitle")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - Context banner

    private func contextBanner(for block: BlockReason) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "lock.fill")
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
            Text(Self.contextCopy(for: block))
                .font(.app.footnote)
                .foregroundStyle(Color.app.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.app.brandPrimary.opacity(0.08))
        )
        .accessibilityElement(children: .combine)
    }

    /// Context-banner copy for each `BlockReason`. Centralised here
    /// so a future case lands in exactly one place rather than
    /// scattering through the body's `@ViewBuilder` switch.
    private static func contextCopy(for block: BlockReason) -> LocalizedStringKey {
        switch block {
        case .customLimitReached(let kind, let limit, let current):
            return kind.localizedLimitReached(current: current, limit: limit)
        case .photoLimitReached(let limit, let current):
            return "paywall.context.limit.photos \(current) \(limit)"
        case .pdfExportRequiresPremium:
            return "paywall.context.pdfExport"
        }
    }

    // MARK: - Features

    @ViewBuilder
    private var features: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            featureRow("paywall.feature.unlimitedCustom")
            featureRow("paywall.feature.extendedHistory")
            featureRow("paywall.feature.photosNotes")
            featureRow("paywall.feature.achievements")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func featureRow(_ key: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
                .padding(.top, 2)
            Text(key)
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - CTAs

    @ViewBuilder
    private var ctaStack: some View {
        VStack(spacing: AppSpacing.sm) {
            // Disabled until StoreKit lands. Rendered as a primary
            // button so the visual hierarchy already reads "this is
            // where you'll tap when it's live".
            AppButton.primary(
                "paywall.cta.comingSoon",
                size: .large,
                leadingIcon: nil,
                isLoading: false,
                action: {}
            )
            .disabled(true)
            .accessibilityIdentifier("paywall.cta.comingSoon")

            Button("paywall.cta.dismiss") { onDismiss() }
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .accessibilityIdentifier("paywall.cta.dismiss")
        }
    }
}

// MARK: - Localisation helpers

private extension CustomEntityKind {

    /// "X of N <kind> used." Picks a per-kind localisation key so
    /// the sentence reads naturally in every language ("3 of 3
    /// custom drinks" vs "3 of 3 custom places"). Centralised here
    /// so `PaywallSheet` is the only file that knows the `kind →
    /// copy` mapping.
    func localizedLimitReached(current: Int, limit: Int) -> LocalizedStringKey {
        switch self {
        case .drinkType:
            return "paywall.context.limit.drinkType \(current) \(limit)"
        case .drinkSize:
            return "paywall.context.limit.drinkSize \(current) \(limit)"
        case .placeType:
            return "paywall.context.limit.placeType \(current) \(limit)"
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Paywall — drink limit") {
    PaywallSheet(
        block: .customLimitReached(kind: .drinkType, limit: 3, current: 3),
        onDismiss: {}
    )
}

#Preview("Paywall — generic") {
    PaywallSheet(block: nil, onDismiss: {})
}
#endif

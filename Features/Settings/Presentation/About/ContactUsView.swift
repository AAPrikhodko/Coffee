import SwiftUI

/// Drill-down destination for Settings → About → Contact us (C80).
///
/// Variant E in the C80 spec session — friendly hero + three
/// pre-categorized mailto entries (bug / feature / hi) that pre-fill
/// the Mail.app subject line, plus a quiet "or write directly" tail
/// for the user who'd rather skip categorization.
///
/// ## Why pre-categorized subjects, not a free-form mailto
///
/// Inbox triage. A user who taps "Report a bug" sends mail with
/// subject `Coffee · v1.0 (12) · Bug report`; a feature request lands
/// as `Coffee · v1.0 (12) · Feature idea`. The recipient (Andrei +
/// future support team) can sort, filter, and prioritise without
/// reading every body. Same idea Apple's own "Report an Issue"
/// flows in TestFlight / App Store Connect use.
///
/// The version is interpolated into every subject so the support
/// reader knows which build the user was on without a back-and-forth.
///
/// ## Why the direct-email line at the bottom
///
/// Power users and external journalists / press will want to email
/// without going through a category. We surface `support@…` in a
/// muted footer line so it's reachable but doesn't compete with the
/// three primary cards visually.
///
/// ## Visual recipe
///
/// - Hero — large `cup.and.saucer.fill` SF Symbol in `brandPrimary`,
///   `hierarchical` rendering, ~72pt. Placeholder until a real
///   illustration ships.
/// - Headline — `title2.semibold`, brand-warm copy.
/// - Body — `subheadline`, secondary text, two-line max.
/// - Three category cards — `coffee-pill` chrome with emoji glyph
///   on the leading edge + chevron on the trailing edge (mirrors
///   Settings → About row anatomy).
/// - Direct email — `footnote`, tertiary, tappable mailto.
struct ContactUsView: View {

    /// Resolves the version string the same way `SettingsTabView`
    /// does — exposed as a parameter so previews can pin it for
    /// snapshot stability. Defaults to `Bundle.main`'s short
    /// version + build.
    let versionString: String

    @Environment(\.openURL) private var openURL

    init(versionString: String = ContactUsView.bundleVersionString) {
        self.versionString = versionString
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                hero
                categoryCards
                directEmailFooter
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.xl)
            .padding(.bottom, AppSpacing.xl)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.contact.title")
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: - Hero

    @ViewBuilder
    private var hero: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)

            Text("settings.contact.headline")
                .font(.app.title2.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("settings.contact.body")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppSpacing.md)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Category cards

    @ViewBuilder
    private var categoryCards: some View {
        VStack(spacing: 0) {
            categoryRow(
                emoji: "🐛",
                titleKey: "settings.contact.category.bug",
                subject: String(localized: "settings.contact.category.bug.subject \(versionString)")
            )
            rowDivider
            categoryRow(
                emoji: "💡",
                titleKey: "settings.contact.category.feature",
                subject: String(localized: "settings.contact.category.feature.subject \(versionString)")
            )
            rowDivider
            categoryRow(
                emoji: "👋",
                titleKey: "settings.contact.category.hi",
                subject: String(localized: "settings.contact.category.hi.subject \(versionString)")
            )
        }
        .frame(maxWidth: .infinity)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .compositingGroup()
        .appShadow(.soft)
    }

    /// One pre-categorized mailto row. `subject` is the fully-resolved,
    /// version-interpolated string the localiser produced (the call
    /// site keys off `settings.contact.category.<kind>.subject %@` in
    /// `Localizable.xcstrings`).
    @ViewBuilder
    private func categoryRow(
        emoji: String,
        titleKey: LocalizedStringKey,
        subject: String
    ) -> some View {
        Button {
            openURL(AppLinks.supportMailto(subject: subject))
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(verbatim: emoji)
                    .font(.system(size: 20))
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)

                Text(titleKey)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: AppSpacing.sm)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Inset hairline divider between two rows. Inset matches the
    /// leading edge of the title text — emoji column (24pt) +
    /// horizontal padding (12pt) + HStack inter-element spacing
    /// (12pt) = 48pt. Same pattern `SettingsTabView` uses.
    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 24 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    // MARK: - Direct email footer

    @ViewBuilder
    private var directEmailFooter: some View {
        VStack(spacing: AppSpacing.xs) {
            Text("settings.contact.directEmail.label")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
            Button {
                let subject = String(
                    localized: "settings.contact.category.hi.subject \(versionString)"
                )
                openURL(AppLinks.supportMailto(subject: subject))
            } label: {
                Text(verbatim: AppLinks.supportEmail)
                    .font(.app.callout.weight(.medium))
                    .foregroundStyle(Color.app.brandPrimary)
                    .underline()
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Version string helper

    /// "1.0.0 (42)" — short marketing version + build number from
    /// `Info.plist`. Matches `SettingsTabView.versionString` so the
    /// support reader sees the same identifier the user reads in
    /// Settings → footer.
    static let bundleVersionString: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(short) (\(build))"
    }()
}

#if DEBUG
#Preview {
    NavigationStack {
        ContactUsView(versionString: "1.0 (1)")
    }
}
#endif

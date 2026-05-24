import SwiftUI

/// Drill-down destination for Settings → About → Version → tap.
/// Renders the bundled `WhatsNewCatalog.entries` as a list of
/// release notes — newest-first, in the same coffee-pill card
/// language as the rest of Settings.
///
/// Each entry surfaces:
///
/// - **Version + release date** — eyebrow row at the top, e.g.
///   "Version 1.0 · Jun 2026". Date renders via the user's
///   gregorian calendar in their locale (so it reads natively
///   in any locale).
/// - **Headline title** — single-line "Welcome to Coffee" /
///   "What's new" / etc; optional.
/// - **Bullet list** — short user-facing changes. Each bullet is
///   a localised string keyed off the entry; renders as a
///   subtle "•" prefix + the line.
///
/// ## Empty-changelog future-proofing
///
/// `WhatsNewCatalog.entries` ships with one seed entry for v1.0,
/// so the view never renders empty in practice. The empty-state
/// branch below is a defensive fallback (e.g. an internal preview
/// or a TestFlight build that intentionally clears the catalog) —
/// it explains "release notes show up here after the first update"
/// rather than presenting a confusing blank screen.
///
/// ## Why a flat list, not a `List`
///
/// Same rationale as `SettingsTabView`: stay in the cards-on-
/// recessed-cream language. `List(.insetGrouped)` would impose
/// system inset-corner radii (~10pt) that don't match
/// `AppShape.lg` (16pt) and force System background, breaking
/// visual continuity with the parent Settings tab.
struct WhatsNewView: View {

    /// Injected for testing/preview overrides. Defaults to the
    /// bundled catalog. Static dependency, no `@Observable`
    /// wrapping needed.
    let entries: [WhatsNewEntry]

    init(entries: [WhatsNewEntry] = WhatsNewCatalog.entries) {
        self.entries = entries
    }

    var body: some View {
        ScrollView {
            if entries.isEmpty {
                emptyState
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.top, AppSpacing.xl)
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    ForEach(entries) { entry in
                        entryCard(entry)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xl)
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.about.version.detail.title")
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: - Entry card

    /// Renders one release entry as a coffee-pill card — same
    /// chrome recipe `SettingsTabView` uses, applied per-entry
    /// (one card per release).
    @ViewBuilder
    private func entryCard(_ entry: WhatsNewEntry) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            eyebrow(entry)
            if let titleKey = entry.titleKey {
                Text(LocalizedStringKey(titleKey))
                    .font(.app.title3.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !entry.bulletKeys.isEmpty {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    ForEach(entry.bulletKeys, id: \.self) { key in
                        bulletRow(key)
                    }
                }
                .padding(.top, entry.titleKey == nil ? 0 : AppSpacing.xs)
            }
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .compositingGroup()
        .appShadow(.soft)
    }

    /// "Version 1.0 · Jun 2026" — small uppercase brand-tinted
    /// eyebrow above the entry title. Date renders via the
    /// user's locale + gregorian calendar; we explicitly opt out
    /// of the day component (release notes only need month + year
    /// resolution — exact day clutters the read).
    @ViewBuilder
    private func eyebrow(_ entry: WhatsNewEntry) -> some View {
        let dateString = formattedReleaseDate(entry.releaseDate)
        HStack(spacing: AppSpacing.xs) {
            Text("settings.whatsNew.versionPrefix \(entry.version)")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .textCase(.uppercase)
            if let dateString {
                Text(verbatim: "·")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                Text(verbatim: dateString)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .textCase(.uppercase)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "• <bullet>" — one line, wraps cleanly on long copy.
    /// Bullet glyph is a non-breaking space-padded middle dot so
    /// the indent looks visually intentional even when the line
    /// wraps.
    @ViewBuilder
    private func bulletRow(_ key: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(verbatim: "•")
                .font(.app.body)
                .foregroundStyle(Color.app.textTertiary)
            Text(LocalizedStringKey(key))
                .font(.app.body)
                .foregroundStyle(Color.app.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Empty-state placeholder. Shouldn't be reached in shipping
    /// builds (`WhatsNewCatalog.entries` always has at least
    /// one entry), but renders the friendly "release notes will
    /// appear here" copy if a preview / debug build clears the
    /// catalog.
    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "sparkles")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
            Text("settings.whatsNew.empty.title")
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
            Text("settings.whatsNew.empty.message")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .compositingGroup()
        .appShadow(.soft)
    }

    // MARK: - Date formatting

    /// "Jun 2026" — month+year only, locale-aware. Returns `nil`
    /// if the components fail to resolve to a real date (e.g.
    /// `month: 13`); the eyebrow then falls back to version-only
    /// rendering instead of crashing.
    private func formattedReleaseDate(_ components: DateComponents) -> String? {
        var resolved = components
        if resolved.calendar == nil {
            resolved.calendar = Calendar(identifier: .gregorian)
        }
        guard let date = resolved.date else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMyyyy")
        return formatter.string(from: date)
    }
}

#if DEBUG
#Preview("Default") {
    NavigationStack {
        WhatsNewView()
    }
}

#Preview("Empty") {
    NavigationStack {
        WhatsNewView(entries: [])
    }
}
#endif

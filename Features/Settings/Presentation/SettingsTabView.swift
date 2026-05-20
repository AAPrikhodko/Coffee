import SwiftUI

/// Settings tab — Phase 7 root (C73 shell).
///
/// Shape (Apple Settings.app pattern: `Form` with grouped `Section`s,
/// drill-down for sections that need their own state, inline for
/// trivial toggle/picker rows):
///
/// ```
/// Account
///   ▸ Account                     → C74
/// Appearance
///   ▸ Theme                       → C75
/// Preferences
///   ▸ Units                       → C76
///   ▸ Base currency               → C76
///   ▸ My catalogs                 → C77
/// Data
///   ▸ Export CSV                  → C78
///   ▸ Clear cache                 → C78
/// About
///   ▸ Privacy policy              → C79
///   ▸ Terms of service            → C79
///   ▸ Contact us                  → C79
///   ▸ Share app                   → C79
///   ▸ Rate on App Store           → C79
///   ▸ Version  →  1.0.0           → C79  (drill-down "What's New")
/// Developer (#if DEBUG only)
///   ▸ Design System Showcase
///   ▸ App Router debug
/// ```
///
/// **C73 scope:** structure + nav-titles + DEBUG section. Every row
/// drills into `SettingsComingSoonView` — replaced wholesale by the
/// real destinations in C74–C79 as those checkpoints close. The
/// placeholder file is removed when the last section lands.
///
/// `profile`, `userProfileService`, `entitlementsService`, and
/// `onSignOut` are threaded in now so later checkpoints (C74 Account
/// / C77 Catalogs) don't widen the constructor mid-phase. The
/// `profile` is used in C73 to surface trailing values on rows whose
/// current value is already known (Account → name, Base currency →
/// ISO code), matching the iOS Settings.app pattern. Theme and Units
/// rows pick up their own trailing values in C75/C76 when their
/// `@AppStorage` lands.
struct SettingsTabView: View {

    let profile: UserProfile
    let userProfileService: any UserProfileService
    let entitlementsService: any EntitlementsService
    let onSignOut: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                appearanceSection
                preferencesSection
                dataSection
                aboutSection

                #if DEBUG
                developerSection
                #endif
            }
            // Match the rest of the app's coffee-cream palette — Form's
            // default `.systemGroupedBackground` is iOS-cool gray and
            // clashes with `Color.app.background`. Mirrors the pattern
            // already in `EditProfileSheet`.
            .scrollContentBackground(.hidden)
            .background(Color.app.background.ignoresSafeArea())
            // C73 polish v2: rows sit on `Color.app.background`, which
            // is the *lighter* cream — Form's default row material lands
            // a hair too close in tone and the rows lose contrast (visible
            // in the smoke vs Home tiles / Charts records). Painting each
            // row explicitly with `Color.app.surfaceRaised` matches the
            // `HomeInsightTile` recipe (`surfaceRaised` fill + `borderSubtle`
            // hairline) and gives the same warm "coffee pill" lift.
            // System separators are cool-gray; tint them with our
            // `borderSubtle` so hairlines between rows stay on-palette.
            .listRowSeparatorTint(Color.app.borderSubtle)
            .navigationTitle("settings.title")
        }
    }

    // MARK: - Sections

    private var accountSection: some View {
        Section {
            // Account row already has a real trailing value (the
            // user's display name) — surfaces "who is signed in"
            // without needing to drill in. Same pattern as iOS
            // Settings → Apple ID.
            valueRow(
                titleKey: "settings.account.row",
                systemImage: "person.crop.circle",
                value: profile.displayName,
                checkpoint: "C74"
            )
        } header: {
            Text("settings.section.account")
        }
    }

    private var appearanceSection: some View {
        Section {
            row(
                titleKey: "settings.appearance.theme.row",
                systemImage: "paintbrush.fill",
                checkpoint: "C75"
            )
        } header: {
            Text("settings.section.appearance")
        }
    }

    private var preferencesSection: some View {
        Section {
            // Units gets its trailing value (`ml` / `oz`) in C76 once
            // `@AppStorage("settings.units")` lands. Plain row for now.
            row(
                titleKey: "settings.preferences.units.row",
                systemImage: "ruler",
                checkpoint: "C76"
            )
            // Base currency already has a real value in `profile`
            // (set during onboarding, edited via `EditProfileSheet`).
            // Show the ISO code on the right — picker still drills
            // into the placeholder in C73; replaced by the real
            // currency picker in C76.
            valueRow(
                titleKey: "settings.preferences.baseCurrency.row",
                systemImage: "dollarsign.circle",
                value: profile.baseCurrencyCode,
                checkpoint: "C76"
            )
            row(
                titleKey: "settings.preferences.myCatalogs.row",
                systemImage: "list.bullet.rectangle",
                checkpoint: "C77"
            )
        } header: {
            Text("settings.section.preferences")
        }
    }

    private var dataSection: some View {
        Section {
            row(
                titleKey: "settings.data.exportCsv.row",
                systemImage: "square.and.arrow.up",
                checkpoint: "C78"
            )
            row(
                titleKey: "settings.data.clearCache.row",
                systemImage: "trash",
                checkpoint: "C78"
            )
        } header: {
            Text("settings.section.data")
        }
    }

    private var aboutSection: some View {
        Section {
            row(
                titleKey: "settings.about.privacy.row",
                systemImage: "lock.shield",
                checkpoint: "C79"
            )
            row(
                titleKey: "settings.about.terms.row",
                systemImage: "doc.text",
                checkpoint: "C79"
            )
            row(
                titleKey: "settings.about.contact.row",
                systemImage: "envelope",
                checkpoint: "C79"
            )
            row(
                titleKey: "settings.about.share.row",
                systemImage: "square.and.arrow.up",
                checkpoint: "C79"
            )
            row(
                titleKey: "settings.about.rate.row",
                systemImage: "star",
                checkpoint: "C79"
            )
            // Version — uses the same "label / trailing value /
            // chevron" affordance as Account & Base currency. Tap
            // drills into "What's New" changelog (built in C79).
            valueRow(
                titleKey: "settings.about.version.row",
                systemImage: "info.circle",
                value: Self.versionString,
                checkpoint: "C79",
                navigationTitleKey: "settings.about.version.detail.title"
            )
        } header: {
            Text("settings.section.about")
        }
    }

    #if DEBUG
    private var developerSection: some View {
        Section {
            NavigationLink {
                DesignSystemShowcase()
            } label: {
                Label {
                    Text(verbatim: "Design System Showcase")
                } icon: {
                    Image(systemName: "paintpalette")
                }
            }
            .listRowBackground(Color.app.surfaceRaised)

            NavigationLink {
                AppRouterDebugView()
            } label: {
                Label {
                    Text(verbatim: "App Router")
                } icon: {
                    Image(systemName: "arrow.triangle.branch")
                }
            }
            .listRowBackground(Color.app.surfaceRaised)
        } header: {
            Text(verbatim: "Developer")
        } footer: {
            Text(verbatim: "Visible in DEBUG builds only.")
                .foregroundStyle(Color.app.textTertiary)
        }
    }
    #endif

    // MARK: - Row helpers

    /// Standard placeholder row → drills into a `SettingsComingSoonView`
    /// labelled with the row's title and the destination C-checkpoint.
    /// Replaced one row at a time as C74–C79 land.
    private func row(
        titleKey: LocalizedStringKey,
        systemImage: String,
        checkpoint: String
    ) -> some View {
        NavigationLink {
            SettingsComingSoonView(
                navigationTitleKey: titleKey,
                checkpoint: checkpoint
            )
        } label: {
            Label {
                Text(titleKey)
            } icon: {
                Image(systemName: systemImage)
            }
        }
        .listRowBackground(Color.app.surfaceRaised)
    }

    /// Drill-down row that surfaces the **current value** as muted
    /// trailing text — iOS Settings.app pattern (Apple ID → name,
    /// General → Language, Display & Brightness → Theme). Used wherever
    /// a setting has a real, already-known value: Account, Base currency,
    /// Version. Theme & Units pick this up in C75/C76 once their
    /// `@AppStorage` lands.
    ///
    /// `navigationTitleKey` overrides the row title in the destination
    /// nav-bar (used by Version → "What's New", which has a different
    /// title than the row). Defaults to the row's own `titleKey`.
    private func valueRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        value: String,
        checkpoint: String,
        navigationTitleKey: LocalizedStringKey? = nil
    ) -> some View {
        NavigationLink {
            SettingsComingSoonView(
                navigationTitleKey: navigationTitleKey ?? titleKey,
                checkpoint: checkpoint
            )
        } label: {
            HStack {
                Label {
                    Text(titleKey)
                } icon: {
                    Image(systemName: systemImage)
                }
                Spacer()
                Text(verbatim: value)
                    .font(.app.subheadline.monospacedDigit())
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .listRowBackground(Color.app.surfaceRaised)
    }

    // MARK: - Version string

    /// "1.0.0 (42)" — short marketing version + build number, both
    /// straight from `Info.plist`. Falls back gracefully when keys
    /// are missing (shouldn't happen in production, but the view
    /// still renders sanely in previews / mock targets).
    private static let versionString: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }()
}

#if DEBUG
#Preview {
    SettingsTabView(
        profile: UserProfile(
            userID: "preview",
            firstName: "Andrei",
            lastName: "Prikhodko",
            countryCode: "RU",
            baseCurrencyCode: "USD",
            avatarURL: nil,
            privacyAcceptedAt: .now,
            createdAt: .now,
            updatedAt: .now
        ),
        userProfileService: UserProfileServiceMock(),
        entitlementsService: FreeEntitlementsService(),
        onSignOut: {}
    )
}
#endif

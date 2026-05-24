import SwiftUI

/// Settings tab — Phase 7 root (C73 shell + polish v3).
///
/// Shape (Apple-style sectioning, but rendered as **individual coffee
/// pill cards** rather than `Form` inset-grouped sections — see polish
/// v3 below):
///
/// ```
/// Account
///   ▸ Account                     → C74
/// Appearance
///   ▸ Theme                       → C75
/// Preferences
///   ▸ Base currency               → C76 (Units toggle deferred — see phase-status)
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
/// ## C73 polish v3 — drop `Form`, mirror `HomeInsightTile`
///
/// `Form` was the right Apple-style starting point but produced **flat
/// section islands** with no per-row shadow, no per-row hairline, and
/// system inset-grouped corners (~10pt) instead of our `AppShape.lg`
/// (16pt). Stacked next to Home (`HomeInsightTile`: `surfaceRaised` +
/// `borderSubtle` 0.5pt stroke + `appShadow(.soft)` + 16pt rounded), the
/// Settings rows looked **flat in comparison** even after polish v1/v2
/// painted them with `surfaceRaised`.
///
/// Polish v3 swaps `Form` for `ScrollView { VStack }` of independent
/// cards built on the **exact same recipe** as `HomeInsightTile`. Scroll
/// surface uses `Color.app.backgroundSecondary` (mirrors `HomeView`'s
/// insight zone), so cards lift over a recessed cream just like Home
/// tiles do. Section headers are plain `Text` above each card group, in
/// the same eyebrow style as the in-tile label (`subheadline`,
/// uppercase, `textSecondary`).
///
/// We lose Form's free affordances:
///
/// - **System chevron on `NavigationLink`** — replaced by an explicit
///   `chevron.right` in the row, sized like Apple's Settings.app
///   chevrons (`textTertiary`, semibold caption).
/// - **Inset-grouped section card** — replaced by per-row cards, which
///   actually matches what the user wanted ("каждый ряд — coffee pill").
/// - **Default `Toggle` / `Picker.menu` / `swipeActions` styling** —
///   future C75 (Theme picker), C76 (Units / Currency), C78 (Clear
///   cache / Export CSV) will embed those controls inside the same card
///   helpers (`SettingsCard` is a private nested helper). `Toggle` works
///   inside any container; `Picker.menu` works as a drill-down sheet
///   already, so this isn't a blocker.
///
/// ## C73 polish v1 + v2 (preserved)
///
/// - `valueCard` is the iOS Settings.app pattern (`label / value / chevron`)
///   — used for Account (`profile.displayName`), Base currency
///   (`profile.baseCurrencyCode`), Version (`Bundle.versionString`).
/// - `profile`, `userProfileService`, `entitlementsService`, `onSignOut`
///   are all threaded in now so C74–C79 don't widen the constructor.
struct SettingsTabView: View {

    let profile: UserProfile
    let userProfileService: any UserProfileService
    let entitlementsService: any EntitlementsService
    let onSignOut: () -> Void
    /// C74: delete-account closure threaded down to `AccountDetailView`.
    /// Throws so the destination can surface `AuthError.requiresRecentLogin`
    /// (Apple-required prompt: sign back in, then retry).
    let onDeleteAccount: () async throws -> Void
    /// C77: three user-catalog repos threaded into Settings → My Catalogs.
    /// We could lazily construct `MyCatalogsViewModel` only when the user
    /// taps the row, but doing it here keeps the constructor symmetric
    /// with `MainTabView` (every external dep is named) and the listeners
    /// are cheap (Firestore caches snapshots locally).
    let userDrinkTypeRepository: any UserDrinkTypeRepository
    let userDrinkSizeRepository: any UserDrinkSizeRepository
    let userPlaceTypeRepository: any UserPlaceTypeRepository
    /// C77 polish v1: bundled system catalog. Threaded so
    /// `MyCatalogsViewModel` can dedup add-size requests against
    /// the standard sizes (`100/150/.../500 ml`) without re-reading
    /// from the bundle. Only used by the size-add path; passing
    /// the whole struct keeps the constructor symmetric with
    /// `AddRecord` (and is dirt-cheap to copy).
    let appCatalogs: AppCatalogs

    /// C77: instantiated lazily on first read — the VM owns three live
    /// snapshot listeners so we don't want to build it at `init` time
    /// (that would start the listeners before the user even taps the
    /// Settings tab). `@State` is the cleanest "lazy + retains across
    /// view rebuilds" container for an `@Observable` VM.
    @State private var myCatalogsViewModel: MyCatalogsViewModel?

    /// C75 — read here only to render the trailing value on the Theme
    /// row (Apple Settings.app pattern: row label · current value ›).
    /// `RootView` is the writer-and-applier; `AppearanceDetailView`
    /// is the only other reader-and-writer. Storage key is canonical
    /// in `AppTheme.storageKey`.
    @AppStorage(AppTheme.storageKey) private var appThemeRaw: String = AppTheme.system.rawValue
    private var appTheme: AppTheme { AppTheme.resolve(rawValue: appThemeRaw) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    accountSection
                    appearanceSection
                    preferencesSection
                    dataSection
                    aboutSection

                    #if DEBUG
                    developerSection
                    #endif
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xl)
            }
            // Mirror `HomeView`'s insight-zone scroll surface so Settings
            // tiles read as the same "card on recessed cream" pattern.
            .background(Color.app.backgroundSecondary.ignoresSafeArea())
            .navigationTitle("settings.title")
        }
    }

    // MARK: - Sections

    private var accountSection: some View {
        section(headerKey: "settings.section.account") {
            // C74: real destination — drills into `AccountDetailView`
            // (Edit profile entry + Sign Out + Delete Account).
            NavigationLink {
                AccountDetailView(
                    profile: profile,
                    userProfileService: userProfileService,
                    onSignOut: onSignOut,
                    onDeleteAccount: onDeleteAccount
                )
            } label: {
                cardRow(
                    titleKey: "settings.account.row",
                    systemImage: "person.crop.circle",
                    value: profile.displayName
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var appearanceSection: some View {
        section(headerKey: "settings.section.appearance") {
            // C75: real destination — drills into `AppearanceDetailView`
            // (Theme picker). Trailing value shows the current theme
            // name (Apple Settings.app row pattern).
            NavigationLink {
                AppearanceDetailView()
            } label: {
                cardRow(
                    titleKey: "settings.appearance.theme.row",
                    systemImage: "paintbrush.fill",
                    value: appTheme.displayName
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var preferencesSection: some View {
        section(headerKey: "settings.section.preferences") {
            // C76: real destination — drills into `BaseCurrencyDetailView`
            // (currency picker). Trailing value shows the current code
            // (Apple Settings.app row pattern). Units toggle (ml/fl oz)
            // intentionally **not** shipped — see `docs/phase-status.md`
            // → "Открытые решения" → "Units toggle". `MeasurementFormatter`
            // already locale-resolves the symbol; honest YAGNI for v1.
            NavigationLink {
                BaseCurrencyDetailView(
                    profile: profile,
                    userProfileService: userProfileService
                )
            } label: {
                cardRow(
                    titleKey: "settings.preferences.baseCurrency.row",
                    systemImage: "dollarsign.circle",
                    value: profile.baseCurrencyCode
                )
            }
            .buttonStyle(.plain)

            rowDivider

            // C77: real destination — drills into `MyCatalogsHubView`
            // (3 sub-lists: Drinks · Sizes · Places). VM is constructed
            // lazily on first link render and cached in `@State` so the
            // Firestore listener subscriptions survive nav back-and-forth.
            NavigationLink {
                MyCatalogsHubView(viewModel: ensuredMyCatalogsViewModel())
            } label: {
                cardRow(
                    titleKey: "settings.preferences.myCatalogs.row",
                    systemImage: "list.bullet.rectangle",
                    value: nil
                )
            }
            .buttonStyle(.plain)
        }
    }

    /// Lazy + memoised `MyCatalogsViewModel` factory. Stored in `@State`
    /// so the same instance is returned across body re-evaluations.
    /// Listeners on the three repositories spin up only when the user
    /// taps the row (the destination's `.task { await vm.start() }`
    /// drives the actual `for await` loops).
    private func ensuredMyCatalogsViewModel() -> MyCatalogsViewModel {
        if let existing = myCatalogsViewModel { return existing }
        let vm = MyCatalogsViewModel(
            userID: profile.userID,
            drinkTypeRepository: userDrinkTypeRepository,
            drinkSizeRepository: userDrinkSizeRepository,
            placeTypeRepository: userPlaceTypeRepository,
            appCatalogs: appCatalogs,
            entitlementsService: entitlementsService
        )
        myCatalogsViewModel = vm
        return vm
    }

    private var dataSection: some View {
        section(headerKey: "settings.section.data") {
            plainCard(
                titleKey: "settings.data.exportCsv.row",
                systemImage: "square.and.arrow.up",
                checkpoint: "C78"
            )
            rowDivider
            plainCard(
                titleKey: "settings.data.clearCache.row",
                systemImage: "trash",
                checkpoint: "C78"
            )
        }
    }

    private var aboutSection: some View {
        section(headerKey: "settings.section.about") {
            plainCard(
                titleKey: "settings.about.privacy.row",
                systemImage: "lock.shield",
                checkpoint: "C79"
            )
            rowDivider
            plainCard(
                titleKey: "settings.about.terms.row",
                systemImage: "doc.text",
                checkpoint: "C79"
            )
            rowDivider
            plainCard(
                titleKey: "settings.about.contact.row",
                systemImage: "envelope",
                checkpoint: "C79"
            )
            rowDivider
            plainCard(
                titleKey: "settings.about.share.row",
                systemImage: "square.and.arrow.up",
                checkpoint: "C79"
            )
            rowDivider
            plainCard(
                titleKey: "settings.about.rate.row",
                systemImage: "star",
                checkpoint: "C79"
            )
            rowDivider
            // Version — same `valueCard` pattern as Account & Base
            // currency. Tap drills into "What's New" changelog (C79).
            valueCard(
                titleKey: "settings.about.version.row",
                systemImage: "info.circle",
                value: Self.versionString,
                checkpoint: "C79",
                navigationTitleKey: "settings.about.version.detail.title"
            )
        }
    }

    #if DEBUG
    /// C77 polish v2: Force-Premium toggle. `@AppStorage` writes to
    /// the same key `DebugOverrideEntitlementsService` reads at every
    /// gate call. Live re-render of already-presented Settings views
    /// is best-effort (SwiftUI re-evaluates this view tree because of
    /// the AppStorage write, but other tabs and pushed surfaces don't
    /// observe the flag) — the post-toggle alert tells the user to
    /// restart the app for guaranteed propagation.
    @AppStorage(DebugOverrideEntitlementsService.storageKey)
    private var devForcePremium: Bool = DebugOverrideEntitlementsService.defaultForcePremium

    @State private var devShowRestartAlert: Bool = false

    private var developerSection: some View {
        section(headerKey: "Developer") {
            destinationCard(
                titleKey: "Design System Showcase",
                systemImage: "paintpalette"
            ) {
                DesignSystemShowcase()
            }
            rowDivider
            destinationCard(
                titleKey: "App Router",
                systemImage: "arrow.triangle.branch"
            ) {
                AppRouterDebugView()
            }
            rowDivider
            forcePremiumToggleRow
        }
        .alert(
            "settings.developer.forcePremium.restart.title",
            isPresented: $devShowRestartAlert
        ) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text("settings.developer.forcePremium.restart.message")
        }
    }

    /// Toggle row mirroring the design-system `cardRow` recipe but
    /// with a trailing `Toggle` instead of a chevron. We don't reuse
    /// `cardRow` directly because that helper assumes a value+chevron
    /// trailing — a toggle has different semantics (control, not nav).
    @ViewBuilder
    private var forcePremiumToggleRow: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "key.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("settings.developer.forcePremium.row")
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                Text("settings.developer.forcePremium.subtitle")
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.textTertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: AppSpacing.sm)

            Toggle("", isOn: $devForcePremium)
                .labelsHidden()
                .onChange(of: devForcePremium) { _, _ in
                    devShowRestartAlert = true
                }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    #endif

    // MARK: - Section helper

    /// Renders a section: small uppercase eyebrow header + **one**
    /// grouped coffee-pill card containing the section's rows. Rows
    /// stack flush inside the card; call-sites place `rowDivider`
    /// between them where a hairline is wanted (Apple Settings.app
    /// inset-divider pattern). Header copy mirrors the in-tile eyebrow
    /// on Home (`HomeInsightTile.compactBody`) so the two surfaces
    /// feel like one design language.
    @ViewBuilder
    private func section<Content: View>(
        headerKey: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(headerKey)
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
                .padding(.leading, AppSpacing.md)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                content()
            }
            .modifier(SettingsCardChrome())
        }
    }

    /// Inset hairline divider between two rows in the same section.
    /// Inset matches the leading edge of the title text — icon column
    /// (24pt) + cardRow horizontal padding (12pt) + HStack inter-element
    /// spacing (12pt) = 48pt. Same pattern Apple Settings.app uses.
    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 24 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    // MARK: - Card helpers

    /// Drill-down card without a trailing value (e.g. "Theme", "Units",
    /// "My catalogs"). Destination defaults to `SettingsComingSoonView`
    /// labelled with the row's title and the destination C-checkpoint.
    private func plainCard(
        titleKey: LocalizedStringKey,
        systemImage: String,
        checkpoint: String
    ) -> some View {
        cardLink(
            navigationTitleKey: titleKey,
            checkpoint: checkpoint
        ) {
            cardRow(titleKey: titleKey, systemImage: systemImage, value: nil)
        }
    }

    /// Drill-down card with a trailing **current value** — Apple
    /// Settings.app pattern (Apple ID → name, Display & Brightness →
    /// Theme). Used wherever a setting has a real, already-known value:
    /// Account, Base currency, Version. Theme & Units pick this up in
    /// C75/C76 once their `@AppStorage` lands.
    ///
    /// `navigationTitleKey` overrides the row title in the destination
    /// nav-bar (used by Version → "What's New").
    private func valueCard(
        titleKey: LocalizedStringKey,
        systemImage: String,
        value: String,
        checkpoint: String,
        navigationTitleKey: LocalizedStringKey? = nil
    ) -> some View {
        cardLink(
            navigationTitleKey: navigationTitleKey ?? titleKey,
            checkpoint: checkpoint
        ) {
            cardRow(titleKey: titleKey, systemImage: systemImage, value: value)
        }
    }

    #if DEBUG
    /// Generic drill-down row for arbitrary destinations (used by the
    /// Developer section to push showcase / router screens). The chrome
    /// is owned by the enclosing `section(...)`; this helper just emits
    /// the tappable row.
    @ViewBuilder
    private func destinationCard<Destination: View>(
        titleKey: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            cardRow(titleKey: titleKey, systemImage: systemImage, value: nil)
        }
        .buttonStyle(.plain)
    }
    #endif

    /// Wraps a row content in a `NavigationLink` to a placeholder
    /// `SettingsComingSoonView`. Replaced one row at a time as C74-C79
    /// land — each call-site swaps in the real destination. The
    /// placeholder file is removed when the last section ships.
    /// Section chrome is owned by the enclosing `section(...)`.
    @ViewBuilder
    private func cardLink<Content: View>(
        navigationTitleKey: LocalizedStringKey,
        checkpoint: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationLink {
            SettingsComingSoonView(
                navigationTitleKey: navigationTitleKey,
                checkpoint: checkpoint
            )
        } label: {
            content()
        }
        .buttonStyle(.plain)
    }

    /// Card content row — `[icon] [title] [Spacer] [value?] [chevron]`.
    /// Matches Apple Settings.app row anatomy; icon column is fixed-
    /// width so titles align across rows of different icon widths.
    /// Padding lives **here** (not in `SettingsCardChrome`) because the
    /// chrome now wraps the whole section — the row owns its own
    /// breathing room so multiple rows stack flush inside one card.
    @ViewBuilder
    private func cardRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        value: String?
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            Text(titleKey)
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: AppSpacing.sm)

            if let value {
                Text(verbatim: value)
                    .font(.app.subheadline.monospacedDigit())
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.app.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44) // Apple-recommended minimum tap zone
        .contentShape(Rectangle())
    }

    // MARK: - Version string

    /// "1.0.0 (42)" — short marketing version + build number, both
    /// straight from `Info.plist`. Falls back gracefully when keys are
    /// missing (shouldn't happen in production, but the view still
    /// renders sanely in previews / mock targets).
    private static let versionString: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }()
}

// MARK: - Card chrome

/// The "coffee pill" recipe — applied **per section**, not per row, so
/// every section reads as a single grouped island (Apple Settings.app
/// inset-grouped semantics) while keeping the visual recipe identical
/// to `HomeInsightTile` (`surfaceRaised` fill + `borderSubtle` 0.5pt
/// stroke + `appShadow(.soft)` + `AppShape.lg` 16pt corners).
///
/// The padding lives inside `cardRow` (the row content), not here —
/// otherwise the chrome would double-pad the section. Tap zones are
/// rectangular per-row (`Rectangle` content shape inside `cardRow`),
/// the rounded outer corners are decoration that clips no hit zones.
private struct SettingsCardChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)
    }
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
        onSignOut: {},
        onDeleteAccount: {},
        userDrinkTypeRepository: InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: InMemoryUserPlaceTypeRepository(),
        appCatalogs: AppCatalogs.preview
    )
}
#endif

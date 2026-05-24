import StoreKit
import SwiftUI

/// Settings tab — Phase 7 root (C73 shell + polish v3, completed in C79).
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
/// About
///   ▸ Privacy policy              → opens external (placeholder URL)
///   ▸ Terms of service            → opens external (placeholder URL)
///   ▸ Contact us                  → mailto: (placeholder address)
///   ▸ Share app                   → ShareLink (App Store URL placeholder)
///   ▸ Rate on App Store           → requestReview (in-app prompt)
///   ▸ Export records as CSV       → SettingsCSVExportService → ShareSheet
///   ▸ Version  →  1.0.0           → drill-down "What's New"
/// Developer (#if DEBUG only)
///   ▸ Design System Showcase
///   ▸ App Router debug
///   ▸ Force Premium toggle
/// ```
///
/// ## C79 — close Phase 7 v1
///
/// - **Data section dropped.** Clear cache: no-op until Phase 9 image
///   previews land + Firestore self-LRU-evicts already, surfacing it
///   would confuse users without buying anything. Export CSV: kept,
///   but consolidated into About as a single row (the data-portability
///   trust signal lives one tap from Settings root, no orphan section
///   for one row).
/// - **About section made real.** Five external rows (privacy, terms,
///   contact, share, rate) wire to placeholder URLs — see
///   `AppLinks.swift` + `phase-status.md` → `phase10-legal-content-and-hosting`.
///   Version row drills into `WhatsNewView` (changelog).
/// - **Empty Export state.** When the user has zero records, the
///   Export row reads "No records yet" in the trailing slot and is
///   disabled (Apple Settings.app empty-state pattern, e.g. iCloud
///   Backup row before the first backup completes).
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
    /// C79: needed by Settings → About → Export records as CSV.
    /// We observe `observeAll()` for the live record count (drives
    /// the Export row's disabled state when empty) and read a
    /// one-shot snapshot inside `SettingsCSVExportService` when
    /// the user actually taps share. The repository is the same
    /// instance every other tab uses, so the listener piggybacks
    /// on the Firestore snapshot cache.
    let recordRepository: any RecordRepository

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

    // MARK: - C79 — About row state

    /// Live record count, driven by `recordRepository.observeAll()`.
    /// Starts at `nil` (= "haven't loaded yet"); first snapshot
    /// flips it to `Int`, and the Export row trailing-slot copy
    /// switches from blank to "No records yet" / "N records".
    @State private var recordCount: Int? = nil

    /// URL of the freshly-written CSV the share sheet should hand
    /// to the recipient. Set just before flipping
    /// `isExportSharePresented = true`. See `RecordsSheet` for
    /// the same "set URL → flip flag" pattern.
    @State private var exportShareURL: URL? = nil

    /// Drives the system share sheet over the Settings tab.
    @State private var isExportSharePresented: Bool = false

    /// User-visible export error (filesystem write failures, etc).
    /// `nil` = no error; non-nil presents an alert.
    @State private var exportErrorMessage: String? = nil

    /// `true` while the export task is running. Disables the
    /// Export row and swaps in a small `ProgressView` so a slow
    /// device doesn't read as a frozen tap.
    @State private var isExportRunning: Bool = false

    /// SwiftUI's URL-opening environment — used by the four
    /// external About rows (privacy / terms / contact / share-app
    /// fallback). Available since iOS 14.
    @Environment(\.openURL) private var openURL

    /// Apple's in-app review prompt environment value — used by
    /// the Rate row. iOS 16+. The system rate-limits this to ~3
    /// prompts per user per year and silently no-ops afterwards;
    /// the prompt is best-effort.
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    accountSection
                    appearanceSection
                    preferencesSection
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
            // Live record count — drives the Export row's
            // disabled state. `.task` auto-cancels on tab leave
            // and restarts on re-enter; Firestore snapshot cache
            // makes the second-and-subsequent-runs free.
            .task(id: profile.userID) {
                for await batch in recordRepository.observeAll() {
                    recordCount = batch.count
                }
            }
            // System share sheet for the exported CSV.
            .sheet(isPresented: $isExportSharePresented) {
                if let url = exportShareURL {
                    ShareSheet(items: [url])
                }
            }
            .alert(
                "settings.about.export.errorTitle",
                isPresented: exportErrorAlertBinding,
                presenting: exportErrorMessage
            ) { _ in
                Button("common.ok", role: .cancel) { exportErrorMessage = nil }
            } message: { message in
                Text(verbatim: message)
            }
        }
    }

    /// Two-way binding flipped from any branch that wants to
    /// dismiss the export error alert. Mirrors the pattern in
    /// `RecordsSheet` so the two surfaces stay parallel.
    private var exportErrorAlertBinding: Binding<Bool> {
        Binding(
            get: { exportErrorMessage != nil },
            set: { isPresented in
                if !isPresented { exportErrorMessage = nil }
            }
        )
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

    // C79: Data section dropped. See type-doc above.

    private var aboutSection: some View {
        section(headerKey: "settings.section.about") {
            externalLinkRow(
                titleKey: "settings.about.privacy.row",
                systemImage: "lock.shield",
                url: AppLinks.privacyPolicy
            )
            rowDivider
            externalLinkRow(
                titleKey: "settings.about.terms.row",
                systemImage: "doc.text",
                url: AppLinks.termsOfService
            )
            rowDivider
            actionRow(
                titleKey: "settings.about.contact.row",
                systemImage: "envelope",
                action: { openSupportMail() }
            )
            rowDivider
            shareAppRow
            rowDivider
            actionRow(
                titleKey: "settings.about.rate.row",
                systemImage: "star",
                action: { requestReview() }
            )
            rowDivider
            exportCSVRow
            rowDivider
            // Version — drills into `WhatsNewView` changelog. Same
            // `valueCard` pattern as Account & Base currency.
            NavigationLink {
                WhatsNewView()
            } label: {
                cardRow(
                    titleKey: "settings.about.version.row",
                    systemImage: "info.circle",
                    value: Self.versionString
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - About helper rows (C79)

    /// Tappable row that opens an external URL via SwiftUI
    /// `openURL`. Used for Privacy + Terms — both link to web
    /// pages on GitHub Pages / similar. We don't drop into
    /// `SFSafariViewController` because Apple-style Settings
    /// rows traditionally hand the user off to Safari proper
    /// (Settings → General → About → Legal Information opens
    /// in Safari).
    @ViewBuilder
    private func externalLinkRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        url: URL
    ) -> some View {
        Button {
            openURL(url)
        } label: {
            cardRow(
                titleKey: titleKey,
                systemImage: systemImage,
                value: nil,
                trailingGlyph: "arrow.up.right"
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("settings.about.externalLink.a11yHint"))
    }

    /// Tappable row that runs an arbitrary action (mailto, rate,
    /// requestReview). No chevron — these rows don't drill, they
    /// fire-and-forget.
    @ViewBuilder
    private func actionRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            cardRow(
                titleKey: titleKey,
                systemImage: systemImage,
                value: nil,
                trailingGlyph: nil
            )
        }
        .buttonStyle(.plain)
    }

    /// Share app row — uses native SwiftUI `ShareLink` directly
    /// in the row's leading button slot. Wrapped in our `cardRow`
    /// styling so the row reads identical to its neighbours.
    /// `ShareLink` here is **safe** (no `Transferable` body
    /// re-render hazard like the C50 issue) because we hand it
    /// a plain `URL`, not a custom value type.
    @ViewBuilder
    private var shareAppRow: some View {
        ShareLink(item: AppLinks.appStoreProductURL) {
            cardRow(
                titleKey: "settings.about.share.row",
                systemImage: "square.and.arrow.up",
                value: nil,
                trailingGlyph: nil
            )
        }
        .buttonStyle(.plain)
    }

    /// Export records as CSV row. Disabled when there are no
    /// records yet (trailing slot reads "No records yet" — Apple
    /// iCloud Backup empty-state pattern). When running, swaps
    /// the chevron for a small `ProgressView` so a slow tap
    /// doesn't read as a frozen UI.
    @ViewBuilder
    private var exportCSVRow: some View {
        let trailingValue: String? = {
            if isExportRunning { return nil }
            switch recordCount {
            case .none: return nil
            case .some(0): return String(localized: "settings.about.export.empty.value")
            default: return nil
            }
        }()
        let canExport = (recordCount ?? 0) > 0 && !isExportRunning
        Button {
            handleExportCSV()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: "arrow.up.doc.on.clipboard")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(canExport ? Color.app.brandPrimary : Color.app.textTertiary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)

                Text("settings.about.export.row")
                    .font(.app.body)
                    .foregroundStyle(canExport ? Color.app.textPrimary : Color.app.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: AppSpacing.sm)

                if let trailingValue {
                    Text(verbatim: trailingValue)
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textTertiary)
                        .lineLimit(1)
                }

                if isExportRunning {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text("common.loading"))
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(canExport ? Color.app.textTertiary : Color.app.textTertiary.opacity(0.5))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canExport)
    }

    // MARK: - About handlers (C79)

    /// Opens the user's mail composer pre-addressed to support.
    /// Falls back to a bare `mailto:` URL if the percent-encoded
    /// query string fails (shouldn't happen with constants, but
    /// the row still does something useful in that case).
    private func openSupportMail() {
        let subject = String(
            localized: "settings.about.contact.subject \(Self.versionString)"
        )
        openURL(AppLinks.supportMailto(subject: subject))
    }

    /// Tap-handler for Export records as CSV. Fires off the
    /// async export, flips the share sheet flag once we have a
    /// URL, surfaces any error as an alert. Synchronous on the
    /// main actor — the underlying `ChartsCSVExporter.format`
    /// is fast (a few KB even for hundreds of records) but we
    /// run it inside a `Task` so the UI responds immediately
    /// (button shows progress spinner, row disables).
    private func handleExportCSV() {
        guard !isExportRunning else { return }
        isExportRunning = true
        Task { @MainActor in
            defer { isExportRunning = false }
            do {
                let url = try await SettingsCSVExportService.exportAllRecords(
                    userID: profile.userID,
                    recordRepository: recordRepository,
                    drinkTypeRepository: userDrinkTypeRepository,
                    drinkSizeRepository: userDrinkSizeRepository,
                    placeTypeRepository: userPlaceTypeRepository,
                    catalogs: appCatalogs,
                    calendar: Calendar(identifier: .gregorian),
                    now: Date()
                )
                exportShareURL = url
                isExportSharePresented = true
            } catch {
                exportErrorMessage = error.localizedDescription
            }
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

    /// Card content row — `[icon] [title] [Spacer] [value?] [trailingGlyph?]`.
    /// Matches Apple Settings.app row anatomy; icon column is fixed-
    /// width so titles align across rows of different icon widths.
    /// Padding lives **here** (not in `SettingsCardChrome`) because the
    /// chrome now wraps the whole section — the row owns its own
    /// breathing room so multiple rows stack flush inside one card.
    ///
    /// `trailingGlyph` defaults to `chevron.right` (drill-down /
    /// value-card affordance). Pass an alternative SF Symbol
    /// (e.g. `arrow.up.right` for external-URL rows) or `nil` to
    /// suppress the trailing glyph entirely (action rows that
    /// fire-and-forget, e.g. Rate, mailto Contact).
    @ViewBuilder
    private func cardRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        value: String?,
        trailingGlyph: String? = "chevron.right"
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

            if let trailingGlyph {
                Image(systemName: trailingGlyph)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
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
        appCatalogs: AppCatalogs.preview,
        recordRepository: RecordRepositoryMock()
    )
}
#endif

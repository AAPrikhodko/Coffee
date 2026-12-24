import SwiftUI

/// Settings tab — Phase 7 root (C73 shell + polish v3, completed in C80).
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
///   ▸ Language                    → iOS Settings
///   ▸ My catalogs                 → C77
/// About
///   ▸ Contact us                  → drill-down (C80: ContactUsView)
///   ▸ Share app                   → ShareLink (App Store URL placeholder)
///   ▸ Version  →  1.0 (1)         → drill-down WhatsNewView
/// Developer (#if DEBUG only)
///   ▸ Design System Showcase
///   ▸ App Router debug
///   ▸ Force Premium toggle
/// ─────────────────────────────────  ← end of sections, scroll continues
///       [cup.and.saucer.fill]              ← footer (C80 polish v1)
///   Terms of Use · Privacy Policy
///   © 2026 GeoLoCoffee. All rights reserved.
/// ```
///
/// ## C80 — About slim-down + Settings footer
///
/// - **About shrinks to three rows** (Contact us + Share app + Version).
///   Privacy / Terms moved out of prominent rows into a **quiet inline
///   footer** below the developer section — Apple's Apple-ID-screen
///   pattern. Power users still find the legal links; casual users no
///   longer pause on legal jargon while scrolling.
/// - **Contact us is now a drill-down** (`ContactUsView`) with three
///   pre-categorized mailto entries (bug / feature / hi) instead of
///   an unceremonious mailto-on-tap. Better support inbox triage; a
///   warm coffee-themed welcome screen.
/// - **Rate on App Store** was removed here and came back 2026-12-24 as a
///   quiet row next to Share, for those who want to help. The request
///   itself comes after a celebration, see `ReviewRequestPolicy`.
/// - **Export records as CSV removed.** Charts → records sheet still
///   exports per-slice (the actionable scenario); a global "all
///   records" export was an unclear scope. Frees us from threading
///   `recordRepository` into Settings.
/// - **Version stays in About** (`Version → 1.0 (1) ›` row drilling
///   to `WhatsNewView`). C80 v1 tried to demote it into the footer
///   to free About of one row; reverted on user feedback — the
///   trailing-value handle is too useful where users intuitively
///   look. Footer keeps just the brand glyph + legal links + ©.
///
/// ## C79 (preserved) — share sheet plumbing
///
/// `Shared/UIKitBridges/ShareSheet` (the imperative
/// `UIActivityViewController` wrapper) still lives — Charts uses it.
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
///   — used for Account (`profile.displayName`) and Version
///   (`Bundle.versionString`).
/// - `profile`, `userProfileService`, `entitlementsService`, `onSignOut`
///   are all threaded in now so C74–C79 don't widen the constructor.
struct SettingsTabView: View {

    let profile: UserProfile
    /// C102a: threaded purely so `AccountView` can tell a guest from a
    /// signed-up user. Settings itself renders the same rows either way.
    let authUser: AuthUser
    /// C102a: collaborators for the guest upgrade, passed straight through
    /// to `AccountView`.
    let guestUpgradeServices: GuestUpgradeServices
    let userProfileService: any UserProfileService
    /// C105: avatar edit inside `AccountView`.
    let avatarUploadService: any AvatarUploadService
    let entitlementsService: any EntitlementsService
    let onSignOut: () -> Void
    /// C74 → C92: delete-account closure threaded down to the
    /// merged `AccountView` (formerly `AccountDetailView`).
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
    /// C103: the analytics answer, bound directly by the Preferences
    /// toggle. `@Bindable` rather than a plain `let` because flipping
    /// the switch writes through it.
    @Bindable var analyticsConsent: AnalyticsConsentCoordinator
    /// C138: "Share in the feed" — the standing switch behind the
    /// one-time question. On joins the community, off leaves it.
    let communitySharing: CommunitySharingCoordinator
    /// C146a: "Want to try" pushes, for members.
    let pushNotifications: PushNotificationsCoordinator
    let communityDetails: CommunityPublicDetails

    /// C138: both directions ask first. Turning on says that every new
    /// record will be shared from now on; turning off removes every post.
    @State private var confirmsStartSharing = false
    /// 2026-12-20: what the pushes are, in an alert rather than a
    /// standing subtitle — room for more kinds later.
    @State private var confirmsPush = false
    @State private var confirmsAnalytics = false
    @State private var confirmsStopSharing = false
    @State private var confirmsClearPosts = false
    @State private var showsPostsCleared = false

    /// C77: instantiated lazily on first read — the VM owns three live
    /// snapshot listeners so we don't want to build it at `init` time
    /// (that would start the listeners before the user even taps the
    /// Settings tab). `@State` is the cleanest "lazy + retains across
    /// view rebuilds" container for an `@Observable` VM.
    @State private var myCatalogsViewModel: MyCatalogsViewModel?

    /// C114: confirmation after "Show tips again".
    @State private var showsTipsResetDone: Bool = false

    /// C75 — read here only to render the trailing value on the Theme
    /// row (Apple Settings.app pattern: row label · current value ›).
    /// `RootView` is the writer-and-applier; `AppearanceDetailView`
    /// is the only other reader-and-writer. Storage key is canonical
    /// in `AppTheme.storageKey`.
    @AppStorage(AppTheme.storageKey) private var appThemeRaw: String = AppTheme.system.rawValue
    private var appTheme: AppTheme { AppTheme.resolve(rawValue: appThemeRaw) }

    // MARK: - C80 — About + footer

    /// SwiftUI's URL-opening environment — used by the footer's
    /// Privacy + Terms inline links. Available since iOS 14.
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    accountSection
                    appearanceSection
                    preferencesSection
                    feedSection
                    privacySection
                    aboutSection

                    #if DEBUG
                    developerSection
                    #endif

                    SettingsFooterView()
                        .padding(.top, AppSpacing.lg)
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
            // C74 → **C92**: drill into the merged `AccountView`
            // (identity edit + Sign Out + Delete Account in one
            // push view, Apple Settings → Apple ID pattern).
            // Same destination is reached from Home → avatar tap.
            NavigationLink {
            AccountView(
                profile: profile,
                authUser: authUser,
                guestUpgradeServices: guestUpgradeServices,
                userProfileService: userProfileService,
                avatarUploadService: avatarUploadService,
                onSignOut: onSignOut,
                onDeleteAccount: onDeleteAccount
            )
            } label: {
                cardRow(
                    titleKey: "settings.account.row",
                    systemImage: "person.crop.circle",
                    value: profile.displayName,
                    avatar: profile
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
            // Base currency lives only in Account: a second row here led
            // to the same screen and read as a separate setting.
            // C84 polish v2: Language row deeplinks into iOS Settings →
            // Coffee → Language. iOS auto-generates the per-app language
            // picker for any app with multiple `*.lproj` resources (we
            // ship `en` + `ru` via `Localizable.xcstrings`), so the
            // picker UX is already there for free — we just surface it
            // in-app. Apple HIG explicitly recommends this pattern over
            // shipping an in-app language picker (Telegram / Spotify /
            // Discord all use this exact deeplink). Trailing glyph
            // `arrow.up.right` (instead of the default `chevron.right`)
            // signals "leaves the app" so the user isn't surprised by
            // the iOS Settings hand-off.
            //
            // Trailing value shows the language autonym ("English",
            // "Русский") — same labelling iOS Settings uses, so the
            // user sees consistent terminology on both sides of the
            // hop.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                cardRow(
                    titleKey: "settings.preferences.language.row",
                    systemImage: "globe",
                    value: Self.currentLanguageAutonym,
                    trailingGlyph: "arrow.up.right"
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("settings.preferences.language.a11yHint"))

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

            rowDivider

            Button {
                TipsCenter.shared.showAgain()
                showsTipsResetDone = true
            } label: {
                cardRow(
                    titleKey: "settings.preferences.tips.row",
                    systemImage: "lightbulb",
                    value: nil,
                    trailingGlyph: nil
                )
            }
            .buttonStyle(.plain)
            .alert("settings.preferences.tips.done.title", isPresented: $showsTipsResetDone) {
                Button("common.ok", role: .cancel) {}
            } message: {
                Text("settings.preferences.tips.done.message")
            }
        }
    }

    /// The analytics switch sits next to the documents that explain it,
    /// so "what is collected" is one tap away from "turn it off".
    /// 2026-12-15: the feed has its own section. Guests cannot share
    /// (an account is required), so it appears once there is one.
    /// C144: "Hidden authors" is always there (guests can hide too),
    /// so where to undo a hide is never a mystery.
    private var feedSection: some View {
        section(headerKey: "settings.section.feed") {
            if authUser.isPersistent {
                sharingToggleRow

                // C139: removes the posts already out. 2026-12-16: on
                // its own, also while sharing is off (paused).
                if communitySharing.isMember {
                    rowDivider

                    pushToggleRow

                    rowDivider

                    clearPostsRow
                }

                rowDivider
            }

            hiddenAuthorsRow
        }
    }

    private var hiddenAuthorsRow: some View {
        NavigationLink {
            HiddenAuthorsView(moderation: communitySharing.moderation)
        } label: {
            cardRow(
                titleKey: "settings.feed.hidden.row",
                systemImage: "eye.slash",
                value: communitySharing.moderation.hiddenAuthorIDs.isEmpty
                    ? nil
                    : "\(communitySharing.moderation.hiddenAuthorIDs.count)"
            )
        }
        .buttonStyle(.plain)
    }

    private var privacySection: some View {
        section(headerKey: "settings.section.privacy") {
            analyticsToggleRow

            rowDivider

            Button {
                openURL(AppLinks.privacyPolicy)
            } label: {
                cardRow(
                    titleKey: "settings.about.privacy.row",
                    systemImage: "hand.raised.fill",
                    value: nil,
                    trailingGlyph: "arrow.up.right"
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("settings.about.externalLink.a11yHint"))

            rowDivider

            Button {
                openURL(AppLinks.termsOfService)
            } label: {
                cardRow(
                    titleKey: "settings.about.terms.row",
                    systemImage: "doc.text",
                    value: nil,
                    trailingGlyph: "arrow.up.right"
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("settings.about.externalLink.a11yHint"))
        }
    }

    /// C103: the standing opt-out. Shown to everyone, not just the
    /// users who saw the consent card during onboarding — outside the
    /// EEA and the UK collection runs on legitimate interest, and that
    /// basis obliges us to offer a way out. `web/privacy.html` promises
    /// this row exists; it is not decoration.
    ///
    /// Same recipe as `forcePremiumToggleRow`: `cardRow` assumes a
    /// value-and-chevron trailing, which is navigation semantics, and
    /// this is a control.
    @ViewBuilder
    private var analyticsToggleRow: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "chart.bar.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            // 2026-12-20: no subtitle; what is collected is said in the
            // dialog when it is switched on.
            Text("settings.preferences.analytics.row")
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)

            Spacer(minLength: AppSpacing.sm)

            Toggle("", isOn: analyticsBinding)
                .labelsHidden()
                .toggleStyle(.app)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .alert("settings.preferences.analytics.start.title", isPresented: $confirmsAnalytics) {
            Button("settings.preferences.analytics.start.confirm") {
                analyticsConsent.isCollectionEnabled = true
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.preferences.analytics.start.message")
        }
    }

    /// Off at once; on only after the dialog.
    private var analyticsBinding: Binding<Bool> {
        Binding(
            get: { analyticsConsent.isCollectionEnabled },
            set: { wantsOn in
                if wantsOn {
                    confirmsAnalytics = true
                } else {
                    analyticsConsent.isCollectionEnabled = false
                }
            }
        )
    }

    /// C138: same recipe as `analyticsToggleRow`. Turning it on is the
    /// user's own action, confirmed in an alert that says every new
    /// record will be shared; turning it off asks first because it
    /// removes every post.
    @ViewBuilder
    private var sharingToggleRow: some View {
        HStack(spacing: AppSpacing.md) {
            Image(app: .people)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            // 2026-12-16: no standing subtitle — the "Share in the
            // feed?" alert says it all; only an error shows here.
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.privacy.sharing.row")
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                if let sharingError {
                    Text(sharingError)
                        .font(.app.caption2)
                        .foregroundStyle(Color.app.error)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: AppSpacing.sm)

            if communitySharing.isWorking {
                ProgressView()
            } else {
                Toggle("", isOn: sharingBinding)
                    .labelsHidden()
                    .toggleStyle(.app)
                    .disabled(!communitySharing.hasLoadedMembership)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .alert("settings.privacy.sharing.start.title", isPresented: $confirmsStartSharing) {
            Button("settings.privacy.sharing.start.confirm") {
                Task { await communitySharing.share(communityDetails) }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.privacy.sharing.start.message")
        }
        .alert("settings.privacy.sharing.stop.title", isPresented: $confirmsStopSharing) {
            Button("settings.privacy.sharing.stop.confirm", role: .destructive) {
                Task { await communitySharing.stopSharing() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.privacy.sharing.stop.message")
        }
    }

    /// C146a: "Someone wants to try your cup". Blocked in iOS →
    /// the switch opens the app's page in Settings.
    private var pushToggleRow: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "bell.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("settings.feed.push.row")
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                if pushNotifications.isBlockedBySystem {
                    Text("settings.feed.push.blocked")
                        .font(.app.caption2)
                        .foregroundStyle(Color.app.textTertiary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: AppSpacing.sm)

            if pushNotifications.isWorking {
                ProgressView()
            } else {
                Toggle("", isOn: pushBinding)
                    .labelsHidden()
                    .toggleStyle(.app)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .alert("settings.feed.push.start.title", isPresented: $confirmsPush) {
            Button("settings.feed.push.start.confirm") {
                Task { await pushNotifications.enable() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.feed.push.start.message")
        }
        // Back from iOS Settings: the switch follows what was allowed there.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await pushNotifications.start() }
        }
    }

    private var pushBinding: Binding<Bool> {
        Binding(
            get: { pushNotifications.isEnabled },
            set: { wantsOn in
                if wantsOn, pushNotifications.isBlockedBySystem,
                   let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                    return
                }
                if wantsOn {
                    confirmsPush = true
                } else {
                    Task { await pushNotifications.disable() }
                }
            }
        )
    }

    /// C139: removes every current post; new records keep being shared.
    private var clearPostsRow: some View {
        Button {
            confirmsClearPosts = true
        } label: {
            cardRow(
                titleKey: "settings.privacy.sharing.clear.row",
                systemImage: "rectangle.stack.badge.minus",
                value: nil,
                trailingGlyph: nil
            )
        }
        .buttonStyle(.plain)
        .disabled(communitySharing.isWorking)
        .alert("settings.privacy.sharing.clear.title", isPresented: $confirmsClearPosts) {
            Button("settings.privacy.sharing.clear.confirm", role: .destructive) {
                Task {
                    if await communitySharing.clearPosts() { showsPostsCleared = true }
                }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.privacy.sharing.clear.message")
        }
        .alert("settings.privacy.sharing.clear.done", isPresented: $showsPostsCleared) {
            Button("common.ok", role: .cancel) {}
        }
    }

    private var sharingBinding: Binding<Bool> {
        Binding(
            get: { communitySharing.isSharing },
            set: { wantsSharing in
                if wantsSharing {
                    confirmsStartSharing = true
                } else {
                    confirmsStopSharing = true
                }
            }
        )
    }

    private var sharingError: LocalizedStringKey? {
        switch communitySharing.failure {
        case .nameMissing: "community.share.error.nameMissing"
        case .accountRequired: "community.share.error.accountRequired"
        case .network: "community.share.error.network"
        case .other: "community.share.error.other"
        case nil: nil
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

    // C79: Data section dropped. C80: About slim-down — Privacy /
    // Terms / Rate / Export / Version all moved out (see type-doc).

    private var aboutSection: some View {
        section(headerKey: "settings.section.about") {
            // C80: Contact us is now a drill-down to `ContactUsView`
            // (variant E — hero + 3 categorized mailto entries +
            // direct email tail). Better support inbox triage than
            // the C79 fire-and-forget mailto.
            NavigationLink {
                ContactUsView()
            } label: {
                cardRow(
                    titleKey: "settings.about.contact.row",
                    systemImage: "envelope",
                    value: nil
                )
            }
            .buttonStyle(.plain)

            rowDivider

            shareAppRow

            rowDivider

            if ReviewRequestPolicy.isAvailable(channel: .current) {
                rateAppRow
                rowDivider
            }

            // C80 polish v1: Version stays in About (user feedback —
            // version is too useful as a trailing-value row to demote
            // into a tertiary footer pill). Footer keeps the legal
            // links + copyright; the discoverable version handle
            // lives here, where users intuitively look.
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

    // MARK: - About helper rows

    /// Opens the App Store, not Apple's window: a tap must always lead
    /// somewhere, and the window may silently stay away.
    private var rateAppRow: some View {
        Button {
            openURL(AppLinks.appStoreWriteReviewURL)
        } label: {
            cardRow(
                titleKey: "settings.about.rate.row",
                systemImage: AppIcon.starOutline.rawValue,
                value: nil,
                trailingGlyph: "arrow.up.right"
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("settings.about.externalLink.a11yHint"))
        .accessibilityIdentifier("settings.about.rate")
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

    /// C99 — gates the "are you sure?" confirmation before clearing
    /// the welcome flag. Using a dedicated alert (vs combining into
    /// `devShowRestartAlert`) keeps the two debug actions
    /// independently auditable.
    @State private var devShowResetWelcomeAlert: Bool = false
    @State private var devShowResetWelcomeDoneAlert: Bool = false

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
            rowDivider
            resetWelcomeRow
        }
        .alert(
            "settings.developer.forcePremium.restart.title",
            isPresented: $devShowRestartAlert
        ) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text("settings.developer.forcePremium.restart.message")
        }
        .confirmationDialog(
            "settings.developer.resetWelcome.confirm.title",
            isPresented: $devShowResetWelcomeAlert,
            titleVisibility: .visible
        ) {
            Button("settings.developer.resetWelcome.confirm.action", role: .destructive) {
                // Production stores — DEBUG-only feature, but
                // operating on the real persisted flags is the
                // whole point. Constructed inline so we don't
                // widen `SettingsTabView`'s constructor for a
                // single dev affordance.
                UserDefaultsWelcomeCompletionStore().reset()
                // C103: the permissions wizard and the analytics
                // answer are part of onboarding too. Without these
                // the row only half kept its promise — the pager
                // came back, the permission cards and the consent
                // question did not.
                UserDefaultsPermissionsFlowCompletionStore().resetForDebug()
                analyticsConsent.resetForDebug()
                devShowResetWelcomeDoneAlert = true
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.developer.resetWelcome.confirm.message")
        }
        .alert(
            "settings.developer.resetWelcome.done.title",
            isPresented: $devShowResetWelcomeDoneAlert
        ) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text("settings.developer.resetWelcome.done.message")
        }
    }

    /// C99 — destructive row that clears the "user has seen the
    /// welcome pager" flag. The router reads `hasCompletedWelcome`
    /// only once at app start, so the user has to relaunch to
    /// actually see the welcome screen — same restart-required
    /// pattern as the Force Premium toggle above.
    @ViewBuilder
    private var resetWelcomeRow: some View {
        Button {
            devShowResetWelcomeAlert = true
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: "arrow.counterclockwise.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("settings.developer.resetWelcome.row")
                        .font(.app.body)
                        .foregroundStyle(Color.app.textPrimary)
                    Text("settings.developer.resetWelcome.subtitle")
                        .font(.app.caption2)
                        .foregroundStyle(Color.app.textTertiary)
                        .lineLimit(2)
                }

                Spacer(minLength: AppSpacing.sm)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                .toggleStyle(.app)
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
    /// on Home (`HomeInsightTile`) so the two surfaces feel like one
    /// design language.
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
    /// Account, Version.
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
        trailingGlyph: String? = "chevron.right",
        avatar: UserProfile? = nil
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            if let avatar {
                ProfileAvatarView(url: avatar.avatarURL, initials: avatar.initials, size: 28)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)
            }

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
    private static let versionString: String = AppVersion.display

    // MARK: - Language autonym (C84 polish v2)

    /// Trailing-value string for the Language row — the language's own
    /// name in itself ("English", "Русский"), matching how iOS Settings
    /// labels per-app language entries. We deliberately don't translate
    /// it into the *current* locale (e.g. "Russian" / «Русский» when
    /// running in EN) because the autonym is what the user actually
    /// sees once they land inside iOS Settings → Coffee → Language, and
    /// matching that terminology on both sides of the hop avoids the
    /// "wait, this said `Russian`, why does iOS now show `Русский`?"
    /// confusion.
    ///
    /// Falls back to the language code uppercase ("EN") when the
    /// autonym lookup fails — should only happen for codes we don't
    /// ship as resources, but the row still renders sanely.
    private static var currentLanguageAutonym: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let autoLocale = Locale(identifier: code)
        return autoLocale.localizedString(forLanguageCode: code)?.localizedCapitalized
            ?? code.uppercased()
    }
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

// MARK: - Settings footer (C80)

/// Quiet end-of-Settings footer: brand glyph + copyright. Terms and
/// Privacy live as rows in the Privacy section; Version lives in About.
///
/// **Image is an SF Symbol placeholder** (`cup.and.saucer.fill`). When
/// a real launcher icon ships (Phase 10), swap to `Image("AppIcon")` /
/// a duplicated 1024×1024 asset under `AppIconLarge` — same dimensions,
/// rounded mask via `AppShape.lg`.
private struct SettingsFooterView: View {

    var body: some View {
        VStack(spacing: AppSpacing.md) {
            heroGlyph

            Text("settings.footer.copyright")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.lg)
    }

    // MARK: - Hero glyph

    /// SF Symbol placeholder. Sized + tinted to read like a soft brand
    /// mark; Phase 10 will swap in the real `AppIcon` asset.
    @ViewBuilder
    private var heroGlyph: some View {
        Image(systemName: "cup.and.saucer.fill")
            .font(.system(size: 56, weight: .semibold))
            .foregroundStyle(Color.app.brandPrimary)
            .symbolRenderingMode(.hierarchical)
            .frame(width: 88, height: 88)
            .background(
                Circle()
                    .fill(Color.app.surfaceRaised)
                    .overlay(Circle().stroke(Color.app.borderSubtle, lineWidth: 0.5))
            )
            .accessibilityHidden(true)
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
        authUser: .previewStub,
        guestUpgradeServices: GuestUpgradeServices(
            authService: AuthServiceMock(initialUser: .previewStub),
            obtainAppleCredential: {
                .apple(idToken: "preview", rawNonce: "nonce", fullName: nil)
            },
            obtainGoogleCredential: {
                .google(idToken: "preview", accessToken: nil)
            }
        ),
        userProfileService: UserProfileServiceMock(),
        avatarUploadService: PhotoUploadServiceMock(),
        entitlementsService: FreeEntitlementsService(),
        onSignOut: {},
        onDeleteAccount: {},
        userDrinkTypeRepository: InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: InMemoryUserPlaceTypeRepository(),
        appCatalogs: AppCatalogs.preview,
        analyticsConsent: AnalyticsConsentCoordinator(
            store: InMemoryAnalyticsConsentStore(),
            service: AnalyticsServiceMock()
        ),
        communitySharing: CommunitySharingCoordinator(
            userID: "preview",
            isPermanentAccount: true,
            service: CommunityServiceMock(),
            store: InMemoryCommunitySharingDecisionStore()
        ),
        pushNotifications: PushNotificationsCoordinator(
            userID: "preview",
            permission: NotificationPermissionServiceMock(),
            devices: PushDeviceServiceMock(),
            store: InMemoryPushPreferenceStore()
        ),
        communityDetails: CommunityPublicDetails(
            displayName: "Andrei P.", avatarURL: nil, countryCode: "GE", achievementIDs: []
        )
    )
}
#endif

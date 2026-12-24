import StoreKit
import SwiftUI

/// Top-level view that switches UI based on the router's `RootDestination`.
///
/// Keeps each destination's view model creation local to the branch so
/// VMs are destroyed the instant we leave their destination. Long-lived
/// services are pulled from `ServiceContainer`.
public struct RootView: View {

    @State private var router: AppRouter
    private let container: ServiceContainer
    private let appleCoordinator: SignInWithAppleCoordinator?
    private let googleCoordinator: SignInWithGoogleCoordinator?

    /// C75 — single source of truth for the app's theme. Read here
    /// (so `.preferredColorScheme(_:)` applies to the whole tree —
    /// auth flow, onboarding, main tabs, sheets, alerts) and written
    /// only by `AppearanceDetailView`. Keep the storage key in sync
    /// with `AppTheme.storageKey`.
    @AppStorage(AppTheme.storageKey) private var appThemeRaw: String = AppTheme.system.rawValue
    private var appTheme: AppTheme { AppTheme.resolve(rawValue: appThemeRaw) }

    @State private var appUpdate: AppUpdateCoordinator
    @Environment(\.scenePhase) private var scenePhase

    public init(
        container: ServiceContainer,
        router: AppRouter,
        appleCoordinator: SignInWithAppleCoordinator? = nil,
        googleCoordinator: SignInWithGoogleCoordinator? = nil
    ) {
        self.container = container
        self._router = State(initialValue: router)
        self._appUpdate = State(initialValue: AppUpdateCoordinator(
            service: container.appUpdateService,
            store: container.appUpdateHistoryStore
        ))
        self.appleCoordinator = appleCoordinator
        self.googleCoordinator = googleCoordinator
    }

    public var body: some View {
        content
            .task { await router.start() }
            .animation(.easeInOut(duration: 0.25), value: router.destination)
            // Over any destination, under open sheets: a half-typed cup
            // can still be saved before the app asks to be updated.
            .overlay {
                if let offer = appUpdate.requiredOffer {
                    AppUpdateRequiredView(offer: offer, channel: appUpdate.channel)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: appUpdate.requiredOffer)
            .task(id: scenePhase) {
                if scenePhase == .active { await appUpdate.check() }
            }
            // C75 — apply the user's theme choice to every destination
            // (auth flow, onboarding, main tabs, sheets). `.system`
            // returns nil → SwiftUI falls back to the device-level
            // colour scheme, no override.
            .preferredColorScheme(appTheme.colorScheme)
    }

    // MARK: - Destinations

    @ViewBuilder
    private var content: some View {
        switch router.destination {
        case .launching:
            LaunchingView()
                .transition(.opacity)

        case .welcome:
            WelcomeView { _ in
                router.markWelcomeCompleted()
            }
            .transition(.opacity)

        case .authentication:
            AuthFlowView(
                viewModel: AuthFlowViewModel(authService: container.authService),
                appleCoordinator: appleCoordinator,
                googleCoordinator: googleCoordinator
            )
            .transition(.opacity)

        case .profileSetup(let user):
            ProfileSetupView(
                viewModel: ProfileSetupViewModel(
                    userID: user.id,
                    profileService: container.userProfileService,
                    avatarUploadService: container.avatarUploadService,
                    initialDraft: seededDraft(for: user),
                    onCompleted: { profile in
                        router.markProfileCompleted(profile)
                    }
                )
            )
            .transition(.opacity)

        case .permissionsFlow(_, _):
            PermissionsFlowView(
                viewModel: PermissionsFlowViewModel(
                    locationService: container.locationPermissionService,
                    notificationService: container.notificationPermissionService,
                    // C103: adds a third card only where consent is
                    // legally required and not yet given. The wizard
                    // decides on its own whether the step exists.
                    analyticsConsent: container.analyticsConsent,
                    onCompleted: {
                        router.markPermissionsCompleted()
                    }
                )
            )
            .transition(.opacity)

        case .main(let user, let profile):
            // C84 polish v2: VMs live inside `MainAuthenticatedShell`
            // (a private struct below) and are cached in `@State` so
            // they survive `RootView.body` re-evaluations. The
            // previous implementation built them inline on every
            // body refresh — any `@AppStorage` write (theme change,
            // debug entitlements toggle) or `profile` mutation
            // recreated the whole VM bundle, wiping `progresses`,
            // `stats`, `fxSnapshot`, etc. and breaking deep-pushed
            // destinations like the All Achievements grid (which
            // would re-render with an empty data source while the
            // navigation title and back button stayed pinned —
            // exactly the symptom the C84 polish v2 bug report
            // described). Closes both `theme-change-empty-page-bug`
            // and `reactive-base-currency-partial-fix-c68polishv1`.
            //
            // `.id(user.id)` invalidates the shell on sign-in /
            // sign-out, forcing fresh `@State` storage and brand-new
            // VMs per user — the only invalidation we actually want.
            // Profile edits (currency, country, name) flow into the
            // existing per-VM `.onChange(of:)` propagators
            // (`HomeViewModel.updateBaseCurrency(_:)` etc.) without
            // touching the cache.
            MainAuthenticatedShell(
                user: user,
                profile: profile,
                container: container,
                guestUpgradeServices: guestUpgradeServices,
                appUpdate: appUpdate,
                onSignOut: { Task { await router.signOut() } },
                onDeleteAccount: { [appleCoordinator] in
                    try await router.deleteAccount(obtainAppleRevocation: {
                        if let appleCoordinator {
                            return try await appleCoordinator.requestRevocation()
                        }
                        return AppleAccountRevocation(
                            credential: .apple(
                                idToken: "mock.apple.idToken",
                                rawNonce: "mock.apple.nonce",
                                fullName: nil
                            ),
                            authorizationCode: "mock.apple.code"
                        )
                    })
                }
            )
            .id(user.id)
            .transition(.opacity)
        }
    }

    // MARK: - Helpers

    /// C102a: collaborators for the guest upgrade, assembled here because
    /// this is the only place that holds both the auth service and the two
    /// provider coordinators.
    ///
    /// The `nil`-coordinator fallbacks mirror `AuthEntryView`: previews and
    /// UI tests run without the platform SDKs wired, and a canned credential
    /// lets those surfaces exercise the flow instead of dead-ending on a
    /// button that silently does nothing.
    private var guestUpgradeServices: GuestUpgradeServices {
        GuestUpgradeServices(
            authService: container.authService,
            obtainAppleCredential: { [appleCoordinator] in
                if let appleCoordinator {
                    return try await appleCoordinator.requestCredential()
                }
                return .apple(
                    idToken: "mock.apple.idToken",
                    rawNonce: "mock.apple.nonce",
                    fullName: nil
                )
            },
            obtainGoogleCredential: { [googleCoordinator] in
                if let googleCoordinator {
                    return try await googleCoordinator.requestCredential()
                }
                return .google(
                    idToken: "mock.google.idToken",
                    accessToken: "mock.google.accessToken"
                )
            }
        )
    }

    /// Pre-fills the profile wizard with any display name and photo
    /// the auth provider handed us. Google and Apple both populate
    /// `displayName` (Apple only on the very first sign-in, but
    /// Firebase persists it afterwards), so most users never have to
    /// type their first name manually. C92 (Phase 8.5 #4) extends
    /// this with `photoURL` passthrough — Google sign-ins always
    /// publish a profile photo URL, which we now thread into
    /// `UserProfileDraft.avatarURL` → persisted `UserProfile.avatarURL`
    /// on the first save. Apple/email sign-ins leave `photoURL` nil;
    /// the draft simply carries `nil` and the existing initials
    /// fallback renders as before.
    private func seededDraft(for user: AuthUser) -> UserProfileDraft {
        let avatar = user.photoURL
        guard let full = user.displayName?.trimmingCharacters(in: .whitespaces),
              !full.isEmpty else {
            return UserProfileDraft(avatarURL: avatar)
        }
        let parts = full.split(separator: " ", maxSplits: 1)
        let first = parts.first.map(String.init) ?? ""
        let last = parts.count > 1 ? String(parts[1]) : ""
        return UserProfileDraft(firstName: first, lastName: last, avatarURL: avatar)
    }
}

// MARK: - Main authenticated shell (C84 polish v2)

/// Wraps the post-auth tab container with `@State`-cached view models
/// so they survive `RootView` re-evaluations.
///
/// Why this exists
/// ---------------
///
/// `RootView.body` reads `@AppStorage(AppTheme.storageKey)` to apply
/// `.preferredColorScheme(_:)` globally. Any write to that storage
/// (e.g. user picks a theme in Settings → Appearance) re-runs
/// `RootView.body` → re-runs the `case .main` branch. Before this
/// shell existed, that branch called a plain `mainTab(...)` method
/// that built fresh `HomeViewModel` / `ChartsViewModel` /
/// `CalendarTabViewModel` / `GeoMapTabViewModel` instances on every
/// invocation and threaded them into `MainTabView`. The MainTabView
/// struct identity stayed stable (so `@State` like the tab selection
/// and any pushed `navigationDestination` survived), but the VM
/// references it received changed every time — so deep destinations
/// (e.g. `AllAchievementsView` reading `viewModel.progresses`) re-
/// rendered against a brand-new VM whose data source hadn't been
/// hydrated yet, painting an empty body under the still-pinned nav
/// title.
///
/// Same root cause as the long-standing
/// `reactive-base-currency-partial-fix-c68polishv1` debt: profile
/// edits also bounced through `RootView.body` and gave us new VMs
/// with `fxSnapshot = nil`. C84 polish v2 closes both at once.
///
/// How it fixes
/// ------------
///
/// - **`@State private var vms: MainTabViewModels`** — created once
///   per shell instance via `_vms = State(initialValue: …)` in
///   `init`. SwiftUI uses `initialValue` only for the very first
///   instantiation; subsequent re-inits (from parent re-evals)
///   construct throwaway VMs that are immediately discarded — the
///   pre-existing storage is preserved. View-model `init` is
///   listener-less (each VM uses a `hasStarted` guard inside an
///   async `start()` method called from the view's `.task`), so the
///   throwaway construction is just brief allocation noise.
/// - **`.id(user.id)` on the call site** — when `user` changes
///   (sign-out / sign-in flow, including silent token refresh that
///   produces a fresh `AuthUser`), the parent assigns a new view
///   identity, SwiftUI tears down the old `@State` storage and
///   rebuilds the shell with VMs scoped to the new user. Sign-out
///   side-effects (Firestore listener cancellation, etc.) flow
///   through normal SwiftUI deinit + the existing `RootView.task`
///   stream-driven router, no extra plumbing here.
///
/// Profile mutations on the **same** user (currency, country,
/// avatar) keep the same `user.id` → same shell identity → same
/// VMs. The existing per-VM `.onChange(of: profile.X)` hooks
/// (`HomeView.onChange(of: profile.baseCurrencyCode)` etc.)
/// propagate the change without forcing a VM swap.
@MainActor
private struct MainAuthenticatedShell: View {

    let user: AuthUser
    let profile: UserProfile
    let container: ServiceContainer
    let guestUpgradeServices: GuestUpgradeServices
    let appUpdate: AppUpdateCoordinator
    let onSignOut: () -> Void
    let onDeleteAccount: () async throws -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var vms: MainTabViewModels
    @Environment(\.requestReview) private var requestReview
    /// Counts the joyful moments that have ended: each may bring up the
    /// request to rate the app.
    @State private var joyfulMoments = 0
    @State private var sharingPromptHandled = false
    @State private var membershipWaitExpired = false

    init(
        user: AuthUser,
        profile: UserProfile,
        container: ServiceContainer,
        guestUpgradeServices: GuestUpgradeServices,
        appUpdate: AppUpdateCoordinator,
        onSignOut: @escaping () -> Void,
        onDeleteAccount: @escaping () async throws -> Void
    ) {
        self.user = user
        self.profile = profile
        self.container = container
        self.guestUpgradeServices = guestUpgradeServices
        self.appUpdate = appUpdate
        self.onSignOut = onSignOut
        self.onDeleteAccount = onDeleteAccount
        self._vms = State(initialValue: MainTabViewModels.make(
            user: user,
            profile: profile,
            container: container,
            guestUpgradeServices: guestUpgradeServices
        ))
    }

    /// 2026-12-20: the one-time "Share in the feed?" question is a
    /// step before Home, not a sheet over it: a sheet could not show
    /// while another screen was up (and was never retried), and Home's
    /// tips drew over it. Celebrations ("Newcomer") and tips wait until
    /// it is answered, since Home is not built until then.
    var body: some View {
        Group {
            switch entryPhase {
            case .tabs:
                tabs
                    .transition(.opacity)
            case .feedStep:
                CommunitySharingPromptSheet(
                    coordinator: vms.communitySharing,
                    details: communityDetails,
                    initials: profile.initials,
                    previewSummary: sharingPreviewSummary,
                    onFinished: { sharingPromptHandled = true }
                )
                .transition(.opacity)
            case .waiting:
                Color.app.background
                    .ignoresSafeArea()
                    .overlay { ProgressView().tint(Color.app.brandPrimary) }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: entryPhase)
        // C85: full-screen unlock celebration takeover. Driven by
        // `homeVM.celebrationQueue.first` so multi-unlocks queue
        // naturally (head element pops in, dismiss removes head,
        // next celebration pops on the same overlay slot). Rendered
        // at the shell level so it sits above MainTabView's tab bar
        // and any in-tab navigation; SwiftUI sheets presented from
        // inside MainTabView (AddRecord, etc.) cover the overlay
        // visually until they dismiss — at which point the queue is
        // still populated and the celebration appears. That ordering
        // matches the Apple Fitness pattern (an award celebration
        // earned during a workout shows up after the workout summary
        // sheet closes, not on top of it).
        //
        // `.id(achievement.id)` on the celebration view forces a
        // fresh `@State` storage between queued elements so the
        // entry spring + sparkle TimelineView reset cleanly between
        // back-to-back unlocks.
        // C98: silent toast / milestone overlay for every save. Sits
        // **below** the unlock-celebration overlay (added second
        // here, but `.overlay` z-orders later modifiers higher), so a
        // simultaneous achievement unlock fully covers a save-toast
        // visually until dismissed — exactly the layering Apple
        // Health uses for "ring closed" + "trophy earned" stacks.
        .overlay {
            if let event = vms.saveCelebrationCoordinator.visibleEvent {
                SaveCelebrationHost(
                    event: event,
                    onDismiss: {
                        vms.saveCelebrationCoordinator.dismissCurrent()
                        if event.isRoundCupNumber { joyfulMoments += 1 }
                    }
                )
                .id(event.id)
            }
        }
        .animation(
            .easeInOut(duration: 0.25),
            value: vms.saveCelebrationCoordinator.visibleEvent?.id
        )
        .overlay {
            if entryPhase == .tabs, let head = vms.homeVM.celebrationQueue.first {
                UnlockCelebrationView(
                    achievement: head,
                    onDismiss: {
                        vms.homeVM.dismissCurrentCelebration()
                        joyfulMoments += 1
                    }
                )
                .environment(\.bigSpenderDisplay, vms.homeVM.bigSpenderDisplay)
                .id(head.id)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: vms.homeVM.celebrationQueue.first?.id)
        // C102b: the guest-upgrade nudge. Presented from the shell for the
        // same reason as the two overlays above — it must outlive whichever
        // tab the save came from.
        .sheet(isPresented: isPresentingGuestPrompt) {
            if let trigger = vms.guestPromptCoordinator.pending {
                GuestUpgradePromptSheet(
                    trigger: trigger,
                    viewModel: vms.promptLinkVM,
                    onDismiss: { vms.guestPromptCoordinator.dismiss() }
                )
                // Counted on appearance, not on eligibility: a prompt that
                // waited out a celebration and then got cancelled by a
                // sign-out was never seen, and burning one of three on it
                // would be a silent loss.
                .onAppear { vms.guestPromptCoordinator.markShown() }
            }
        }
        .sheet(isPresented: isPresentingAppUpdate) {
            if let offer = appUpdate.offer {
                AppUpdateSheet(offer: offer, channel: appUpdate.channel, onDismiss: { appUpdate.dismiss() })
            }
        }
        .task(id: AppUpdateMoment(offer: appUpdate.offer, isActive: scenePhase == .active)) {
            await presentAppUpdateWhenFree()
        }
        .task(id: joyfulMoments) { await askForReviewWhenFree() }
        .task { await vms.communitySharing.start() }
        // Offline or slow: Home after 3 s rather than a spinner forever.
        .task {
            try? await Task.sleep(for: .seconds(3))
            membershipWaitExpired = true
        }
        .task { if user.isPersistent { await vms.pushNotifications.start() } }
        // C144: hidden authors, live, for the feed and Settings.
        .task { await vms.communitySharing.moderation.follow() }
        .onChange(of: user.isPersistent) { _, persistent in
            vms.communitySharing.isPermanentAccount = persistent
        }
        // Name, avatar, country or achievements changed: the public
        // profile follows (no-op for non-members).
        .task(id: communityDetails) {
            await vms.communitySharing.sync(communityDetails)
        }
        .onChange(of: vms.promptLinkVM.linkedUser) { _, linked in
            guard let linked else { return }
            Task {
                guard let updated = GuestUpgradeName.adopted(
                    profile: profile,
                    linkedUser: linked
                ) else { return }
                _ = try? await container.userProfileService.saveProfile(updated)
            }
        }
    }

    private var tabs: some View {
        MainTabView(
            homeViewModel: vms.homeVM,
            chartsViewModel: vms.chartsVM,
            calendarViewModel: vms.calendarVM,
            geoMapViewModel: vms.geoMapVM,
            user: user,
            profile: profile,
            addRecordServices: vms.addRecordServices,
            entitlementsService: container.entitlementsService,
            appCatalogs: container.appCatalogs,
            countryGeometryRepository: container.countryGeometryRepository,
            userProfileService: container.userProfileService,
            avatarUploadService: container.avatarUploadService,
            guestUpgradeServices: guestUpgradeServices,
            analyticsConsent: container.analyticsConsent,
            communitySharing: vms.communitySharing,
            pushNotifications: vms.pushNotifications,
            communityDetails: communityDetails,
            liveFeed: vms.liveFeed,
            feedService: container.feedService,
            makeCalendarAddRecord: vms.makeCalendarAddRecord,
            makeGeoMapAddRecord: vms.makeGeoMapAddRecord,
            makeEditRecord: vms.makeEditRecord,
            // C146a: the device stops getting this account's pushes.
            onSignOut: { [pushNotifications = vms.pushNotifications] in
                Task {
                    await pushNotifications.forgetDevice()
                    onSignOut()
                }
            },
            onDeleteAccount: onDeleteAccount,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository,
            saveCelebrationCoordinator: vms.saveCelebrationCoordinator,
            locationPermission: container.locationPermissionService
        )
        .environment(\.shareCardSource, ShareCardSource(
            records: vms.homeVM.records,
            cityIndex: vms.homeVM.cityIndex,
            personName: profile.firstName.isEmpty ? nil : profile.firstName,
            personPhotoURL: profile.avatarURL
        ))
        .environment(\.feedIdentity, FeedIdentity(
            details: communityDetails,
            initials: profile.initials,
            previewSummary: sharingPreviewSummary
        ))
    }

    private var sharingPreviewSummary: String {
        CommunitySharingPreview.summary(
            latest: vms.homeVM.records.max(by: { $0.date < $1.date }),
            catalogs: container.appCatalogs,
            customDrinkTypes: vms.homeVM.customDrinkTypes
        )
    }

    private enum EntryPhase: Equatable { case waiting, feedStep, tabs }

    /// A permanent account with no answer on this device waits briefly
    /// for the server (is it already a member?) before Home, so a member
    /// on a fresh install is never asked and a new one is asked first.
    private var entryPhase: EntryPhase {
        let sharing = vms.communitySharing
        if !sharingPromptHandled, sharing.needsPrompt { return .feedStep }
        if sharing.isPermanentAccount, !sharing.hasLoadedMembership,
           sharing.decision == nil, !membershipWaitExpired {
            return .waiting
        }
        return .tabs
    }

    private var communityDetails: CommunityPublicDetails {
        CommunityPublicDetails(profile: profile, achievements: vms.homeVM.achievements)
    }

    /// Gated on an empty screen rather than presented the moment the prompt
    /// becomes eligible.
    ///
    /// Every save raises either a toast, a milestone overlay or an unlock
    /// celebration, and all three are on screen for a second or two after
    /// the AddRecord sheet dismisses. Waiting them out therefore does two
    /// jobs at once: it keeps the nudge from landing on top of a
    /// celebration, and it keeps SwiftUI from being asked to present a
    /// sheet while another one is still going away.
    private var isPresentingGuestPrompt: Binding<Bool> {
        Binding(
            get: {
                entryPhase == .tabs
                    && !appUpdate.isPresenting
                    && vms.guestPromptCoordinator.pending != nil
                    && vms.saveCelebrationCoordinator.visibleEvent == nil
                    && vms.homeVM.celebrationQueue.isEmpty
            },
            set: { presented in
                if !presented { vms.guestPromptCoordinator.dismiss() }
            }
        )
    }

    private struct AppUpdateMoment: Equatable {
        let offer: AppUpdateOffer?
        let isActive: Bool
    }

    private var isPresentingAppUpdate: Binding<Bool> {
        Binding(
            get: { appUpdate.isPresenting },
            set: { if !$0 { appUpdate.dismiss() } }
        )
    }

    /// A second after the celebration, while the joy is fresh. Waits a few
    /// more for the next award or toast to go, then lets the moment pass.
    private func askForReviewWhenFree() async {
        guard joyfulMoments > 0, ReviewRequestPolicy.isAvailable(channel: appUpdate.channel) else { return }
        for _ in 0..<5 {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            guard isScreenFree, appUpdate.offer == nil, scenePhase == .active else { continue }

            let records = vms.homeVM.records
            let store = ReviewRequestStore()
            guard let version = AppVersion.current, ReviewRequestPolicy.shouldAsk(
                cups: records.count,
                firstSavedAt: records.map(\.createdAt).min(),
                version: version,
                last: store.load(),
                now: .now
            ) else { return }
            store.save(ReviewRequestHistory(version: version, askedAt: .now))
            requestReview()
            return
        }
    }

    /// No sheet, tip, celebration or question waiting for its turn.
    private var isScreenFree: Bool {
        entryPhase == .tabs
            && vms.guestPromptCoordinator.pending == nil
            && vms.saveCelebrationCoordinator.visibleEvent == nil
            && vms.homeVM.celebrationQueue.isEmpty
            && !ScreenOccupancy.isSomethingPresented
    }

    /// Waits half a minute for Home to be free of sheets, tips and
    /// celebrations; after that the next return to the app tries again,
    /// rather than interrupting someone well into using it.
    private func presentAppUpdateWhenFree() async {
        guard appUpdate.offer != nil, scenePhase == .active else { return }
        for _ in 0..<30 {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            if isScreenFree {
                appUpdate.present()
                return
            }
        }
    }
}

/// Bundle of all per-user view models + the AddRecord factory
/// closures (which capture `homeVM`/`services`). Constructed once
/// per `MainAuthenticatedShell` instance and stored in `@State` so
/// the references stay stable across parent re-evaluations.
///
/// All VM `init`s are listener-less (heavy work happens in `start()`
/// guarded by `hasStarted`), so the throwaway construction that
/// happens on every `MainAuthenticatedShell.init` re-eval is safe —
/// it's pure value/reference plumbing with no Firestore subscription
/// side-effects.
@MainActor
private struct MainTabViewModels {

    let homeVM: HomeViewModel
    let chartsVM: ChartsViewModel
    let calendarVM: CalendarTabViewModel
    let geoMapVM: GeoMapTabViewModel
    let addRecordServices: HomeAddRecordServices
    let makeCalendarAddRecord: @MainActor (Date) -> AddRecordViewModel
    let makeGeoMapAddRecord: @MainActor (AddRecordPrefill?) -> AddRecordViewModel
    /// C101b: opens the AddRecord form on an existing record. Shared by
    /// every tab whose rows can reach a record detail sheet.
    let makeEditRecord: @MainActor (Record) -> AddRecordViewModel
    /// C98: shared coordinator that decides whether each save earns
    /// a silent toast or a milestone overlay. Captured by every
    /// `makeAddRecord…` factory so the AddRecord submit callback
    /// flows into one source of truth regardless of which tab the
    /// user opened the form from.
    let saveCelebrationCoordinator: SaveCelebrationCoordinator
    /// C102b: decides whether the guest who just saved a record has earned
    /// one of their three lifetime nudges to keep it. Built alongside the
    /// celebration coordinator because it is fed from the same submit hook
    /// and needs the same live `homeVM` reads.
    let guestPromptCoordinator: GuestUpgradePromptCoordinator
    /// One link model per session, shared by the prompt sheet. `AccountView`
    /// keeps its own — the two surfaces are never on screen together, and a
    /// shared instance would leak a half-typed email between them.
    let promptLinkVM: LinkAccountViewModel
    /// C138: "Share in the feed" for this account — the one-time
    /// question and the Settings switch read the same instance.
    let communitySharing: CommunitySharingCoordinator
    /// C141: Home's three newest posts; listens only while on screen.
    let liveFeed: LiveFeedViewModel
    /// C146a: "Want to try" pushes for this account on this device.
    let pushNotifications: PushNotificationsCoordinator

    static func make(
        user: AuthUser,
        profile: UserProfile,
        container: ServiceContainer,
        guestUpgradeServices: GuestUpgradeServices
    ) -> MainTabViewModels {
        // C98.1 — circular wiring: every VM's `deleteRecord` needs to
        // call `coord.recordDeleted()`, but `coord` itself captures
        // `homeVM.records` via `historyProvider`. We break the loop
        // with a tiny class holder: VMs receive a closure that reads
        // `holder.fire` (lookup at fire time, not at capture time);
        // after `coord` is built we point `holder.fire` at it. No
        // retain cycle — the holder strongly references nothing.
        let deletionHookHolder = _DeletionHookHolder()
        let analytics = container.analytics
        let onRecordDeletedHook: @MainActor () -> Void = { [deletionHookHolder] in
            // C103c: every tab's delete funnels through this hook.
            analytics.log(.recordDeleted)
            deletionHookHolder.fire()
        }
        // C132: one directory so each city is geocoded once per
        // language for every tab.
        let cityNames = CityNameDirectory(
            localizer: GeocodedCityNameLocalizer(geocoding: container.geocodingService)
        )
        let homeVM = HomeViewModel(
            userID: user.id,
            profile: profile,
            recordRepository: container.recordRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository,
            unlockEventStore: container.unlockEventStore,
            cityNames: cityNames,
            onRecordDeleted: onRecordDeletedHook,
            analytics: analytics
        )
        let chartsVM = ChartsViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            preferences: container.chartsPreferences,
            baseCurrencyCode: profile.baseCurrencyCode,
            cityNames: cityNames,
            onRecordDeleted: onRecordDeletedHook
        )
        let calendarVM = CalendarTabViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            onRecordDeleted: onRecordDeletedHook
        )
        let geoMapVM = GeoMapTabViewModel(
            userID: user.id,
            registeredAt: profile.createdAt,
            recordRepository: container.recordRepository,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            profileCountryCode: profile.countryCode,
            cityNames: cityNames,
            onRecordDeleted: onRecordDeletedHook
        )
        let services = HomeAddRecordServices(
            geocodingService: container.geocodingService,
            countryGeometryRepository: container.countryGeometryRepository,
            currentLocationProvider: container.currentLocationProvider,
            placeSearchService: container.placeSearchService,
            nearbyPOIService: container.nearbyPOIService,
            recentPlacesRepository: container.recentPlacesRepository,
            fallbackCoordinates: HomeFallbackCoordinates.forCountry(profile.countryCode),
            entitlementsService: container.entitlementsService,
            photoUploadService: container.photoUploadService
        )
        // C98: shared coordinator. Built here (not in
        // `ServiceContainer`) because it captures `homeVM` for live
        // history reads + needs the per-user ID. Lifetime mirrors
        // `MainAuthenticatedShell` — fresh on every sign-in.
        let saveCelebrationCoordinator = SaveCelebrationCoordinator(
            userIDProvider: { user.id },
            historyProvider: { homeVM.records },
            store: container.saveMilestoneStore
        )
        let guestPromptCoordinator = GuestUpgradePromptCoordinator(
            userIDProvider: { user.id },
            store: container.guestUpgradePromptStore
        )
        // Late-bind the deletion hook now that the coord exists.
        // `weak coord` would normally guard the cycle, but since the
        // holder is the only thing that strongly retains the closure
        // and the closure is the only path from holder to coord, a
        // weak ref isn't strictly necessary. Kept for symmetry with
        // every other "callback into coord" site in this file.
        deletionHookHolder.fire = { [weak saveCelebrationCoordinator] in
            saveCelebrationCoordinator?.recordDeleted()
        }
        // C98: every AddRecord factory's `onSubmitted` flows the
        // saved record into the coordinator. `achievementUnlockPending`
        // checks `homeVM.celebrationQueue` for an in-flight unlock —
        // in practice it's almost always empty at callback time
        // (records stream emits asynchronously after Firestore write
        // resolves), so the achievement overlay stacks on top via
        // z-order most of the time. The flag is kept as a defensive
        // suppression for the rare case where the queue HAS already
        // populated — see coord docstring for the layering rationale.
        let onSubmittedHook: @MainActor (Record) -> Void = { saved in
            saveCelebrationCoordinator.recordSaved(
                saved,
                achievementUnlockPending: !homeVM.celebrationQueue.isEmpty
            )
            // C102b. Same staleness caveat as above: the records stream has
            // not necessarily emitted the new record yet, so count it in by
            // hand rather than nudging the guest one save late.
            let observed = homeVM.records
            let count = observed.contains(where: { $0.id == saved.id })
                ? observed.count
                : observed.count + 1
            guestPromptCoordinator.evaluate(
                isAnonymous: user.isAnonymous,
                recordCount: count,
                hasUnlockedAchievement: !homeVM.achievements.isEmpty
                    || !homeVM.celebrationQueue.isEmpty
            )
        }
        // C55: Calendar's "Add coffee" CTA. We hand `CalendarTabView`
        // a closure rather than the raw factory + services so the
        // call site (`AddRecordView` sheet) can stay one-arg short
        // and we don't widen the view's surface with three more
        // dependencies.
        let makeCalendarAddRecord: @MainActor (Date) -> AddRecordViewModel = { date in
            var draft = AddRecordDraft()
            draft.date = AddRecordDraft.prefillDate(day: date, now: Date())
            return homeVM.makeAddRecordViewModel(
                services: services,
                initialDraft: draft,
                source: .calendar,
                onSubmitted: onSubmittedHook
            )
        }
        // C62 / C65b / C65c: every "open AddRecord" entry point on
        // the GeoMap tab routes through this single factory. The
        // `AddRecordPrefill?` argument lets the caller hint a useful
        // initial camera anchor:
        //
        // - `nil`      → floating Add CTA in Pins mode (C65b) —
        //   profile-country fallback, same as Home/Calendar.
        // - non-`nil`  → either the country-detail sheet CTA (C62 /
        //   D-C62.7 — coordinates resolved from `CountryGeometry`
        //   bbox-centre in `GeoMapTabView`) or the E3 long-press →
        //   "Add coffee here" flow (C65c — exact press coordinate).
        //
        // The prefill maps onto the AddRecord VM's `fallbackCoordinates`
        // (override path), which becomes the detail-map's initial
        // camera and the place-search region bias. It does **not**
        // seed `draft.place` — the user still picks their actual
        // place via the existing map flow (matches spec L164
        // "страна по умолчанию будет отображаться выбранная" —
        // *displayed*, not *committed*).
        let makeGeoMapAddRecord: @MainActor (AddRecordPrefill?) -> AddRecordViewModel = { prefill in
            // C100a: the full prefill (not just `coordinates`) is now
            // forwarded so the AddRecord VM can also read
            // `currencyCode` (seeds the form's currency) and
            // `countryCode` (suppresses C96 auto-detect when the
            // user explicitly chose a country from the Country
            // detail sheet).
            //
            // C100a.1: prefill.place (capital city for the country-
            // CTA flow) is folded into initialDraft so the form
            // opens with a meaningful address card right away
            // instead of an empty map tile.
            var initialDraft = AddRecordDraft()
            if let place = prefill?.place {
                initialDraft.place = place
                initialDraft.placeTypeID = place.placeTypeID
            }
            return homeVM.makeAddRecordViewModel(
                services: services,
                initialDraft: initialDraft,
                fallbackCoordinatesOverride: prefill?.coordinates,
                prefill: prefill,
                source: .map,
                onSubmitted: onSubmittedHook
            )
        }
        // C101b: edit mode. Deliberately does *not* pass
        // `onSubmittedHook` — that hook fires the save celebration,
        // and a milestone toast ("your 50th coffee!") on an edit would
        // be a lie: no new coffee was logged.
        let makeEditRecord: @MainActor (Record) -> AddRecordViewModel = { record in
            // 2026-12-16: the newest copy, not the one a sheet captured
            // when it opened — "Remove from feed" may have changed it
            // since, and the form must show "Only me".
            homeVM.makeAddRecordViewModel(
                services: services,
                editingRecord: homeVM.records.first(where: { $0.id == record.id }) ?? record
            )
        }
        let communitySharing = CommunitySharingCoordinator(
            userID: user.id,
            isPermanentAccount: user.isPersistent,
            service: container.communityService,
            store: container.communitySharingStore,
            analytics: container.analytics
        )
        let pushNotifications = PushNotificationsCoordinator(
            userID: user.id,
            permission: container.notificationPermissionService,
            devices: container.pushDevices,
            store: container.pushPreferences
        )
        communitySharing.onJoined = { [weak pushNotifications] in
            await pushNotifications?.offerAfterJoining()
        }
        homeVM.sharing = communitySharing
        return MainTabViewModels(
            homeVM: homeVM,
            chartsVM: chartsVM,
            calendarVM: calendarVM,
            geoMapVM: geoMapVM,
            addRecordServices: services,
            makeCalendarAddRecord: makeCalendarAddRecord,
            makeGeoMapAddRecord: makeGeoMapAddRecord,
            makeEditRecord: makeEditRecord,
            saveCelebrationCoordinator: saveCelebrationCoordinator,
            guestPromptCoordinator: guestPromptCoordinator,
            promptLinkVM: LinkAccountViewModel(services: guestUpgradeServices),
            communitySharing: communitySharing,
            liveFeed: LiveFeedViewModel(service: container.feedService),
            pushNotifications: pushNotifications
        )
    }
}

// MARK: - Deletion hook holder (C98.1)

/// Tiny `@MainActor` reference type used to break the chicken-and-egg
/// problem in `MainTabViewModels.make`:
///
/// - Every tab's view-model needs an `onRecordDeleted` closure at
///   construction time, *before* `SaveCelebrationCoordinator` exists
///   (the coord captures `homeVM.records`, so homeVM must be built
///   first).
/// - That closure must call `coord.recordDeleted()`.
///
/// The holder lets us hand a stable closure to every VM up-front
/// (`{ holder.fire() }`) and rebind `holder.fire` once the coord is
/// live. The closure does its lookup at call time, so the late
/// rebind takes effect without re-touching the VMs.
///
/// Lifetime mirrors `MainTabViewModels` — fresh holder per sign-in,
/// dropped on sign-out together with the coordinator and the VMs
/// that own its closure capture.
@MainActor
private final class _DeletionHookHolder {
    var fire: () -> Void = {}
}

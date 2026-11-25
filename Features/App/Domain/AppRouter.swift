import Foundation
import Observation

/// Top-level screen coordinator.
///
/// `AppRouter` owns the single source of truth for "what does the user see
/// right now at the root?" It subscribes to `AuthService.stateStream`, loads
/// the user profile on sign-in, and combines every state change with the
/// persisted welcome / permissions flags to produce a `RootDestination`.
/// Views observe `destination` via `@Observable`; they never re-derive
/// routing from auth state.
///
/// Lifecycle:
///
///     let router = AppRouter(
///         authService: ...,
///         welcomeStore: ...,
///         profileService: ...,
///         permissionsStore: ...
///     )
///     await router.start()   // in App.task — runs until cancellation
///
/// `start()` returns only if the upstream stream finishes (normally never).
@Observable
@MainActor
public final class AppRouter {

    // MARK: - Dependencies

    private let authService: AuthService
    private let welcomeStore: WelcomeCompletionStore
    private let profileService: UserProfileService
    private let permissionsStore: PermissionsFlowCompletionStore

    // MARK: - Observable state

    /// Current top-level destination. Views bind to this.
    public private(set) var destination: RootDestination = .launching

    /// Most recent raw `AuthState`. Useful for features that care about
    /// "is the user anonymous" beyond the routing decision.
    public private(set) var authState: AuthState = .initializing

    /// Latest known profile for the signed-in user, if any.
    public private(set) var currentProfile: UserProfile?

    // MARK: - Private state

    private var streamTask: Task<Void, Never>?
    private var profileTask: Task<Void, Never>?
    private var observedUserID: String?
    private var firstResolutionContinuations: [CheckedContinuation<RootDestination, Never>] = []
    /// User IDs we already kicked an auto-default-profile save for. Prevents a
    /// retry loop on transient network failures (a `.profileSetup` route would
    /// not appear because we'd keep rescheduling the save instead). Cleared on
    /// sign-out via `cancelProfileObservation()`. C88 polish (#10).
    private var autoProfileSeedAttempts: Set<String> = []

    /// `true` between the moment we start observing a freshly signed-in
    /// user's profile and the **first** `handleProfileUpdate` callback for
    /// that user. While in flight, `RootDestination.resolve` keeps the
    /// router on `.launching` for non-anonymous users with no profile yet —
    /// otherwise `ProfileSetupView` flashes for ~300-500ms during the
    /// Firestore fetch on returning-user sign-in. Reset on sign-out so the
    /// next sign-in starts fresh. C87.7 polish.
    private var isInitialProfileLoadInFlight: Bool = false

    // MARK: - Init

    public init(
        authService: AuthService,
        welcomeStore: WelcomeCompletionStore,
        profileService: UserProfileService,
        permissionsStore: PermissionsFlowCompletionStore
    ) {
        self.authService = authService
        self.welcomeStore = welcomeStore
        self.profileService = profileService
        self.permissionsStore = permissionsStore
    }

    // No explicit deinit: Swift 6 treats deinit as nonisolated, so we cannot
    // touch `streamTask` from there. In practice the router lives for the
    // app's lifetime; child tasks hold only a `weak self` and exit naturally
    // when the stream producer finishes or the parent scope is cancelled.

    // MARK: - Lifecycle

    /// Starts observing `authService.stateStream`. Idempotent: the second
    /// call short-circuits so `.task` modifiers can re-run without harm.
    public func start() async {
        if streamTask != nil { return }

        let stream = authService.stateStream
        streamTask = Task { @MainActor [weak self] in
            for await state in stream {
                self?.ingest(state: state)
            }
        }
        await streamTask?.value
    }

    /// Returns the first non-`.launching` destination the router resolves.
    public func awaitFirstResolution() async -> RootDestination {
        if destination != .launching { return destination }
        return await withCheckedContinuation { continuation in
            firstResolutionContinuations.append(continuation)
        }
    }

    // MARK: - Intents

    /// Marks onboarding as completed and advances to the next destination.
    public func markWelcomeCompleted() {
        welcomeStore.markCompleted()
        refreshDestination()
    }

    /// Called by `ProfileSetupView.onCompleted`. Pushes the new profile into
    /// router state synchronously so the next `refreshDestination()` lands
    /// on `.permissionsFlow` without a round-trip through the store stream.
    public func markProfileCompleted(_ profile: UserProfile) {
        currentProfile = profile
        refreshDestination()
    }

    /// Called by `PermissionsFlowView.onCompleted`.
    public func markPermissionsCompleted() {
        permissionsStore.markPermissionsFlowCompleted()
        refreshDestination()
    }

    /// Forces a sign-out. The state stream will fire and the router will
    /// re-resolve to `.authentication`.
    public func signOut() async {
        do {
            try await authService.signOut()
        } catch {
            // Sign-out failures are rare (invalid token, etc.) and we keep
            // the user in their current destination rather than hiding the
            // error. The stream still emits the authoritative next state.
        }
    }

    /// Permanently deletes the current account (C74).
    ///
    /// Apple App Review (iOS 14+) requires an in-app account deletion flow.
    /// We satisfy the auth side of that here; on success the state stream
    /// emits `.signedOut` and the router re-resolves to `.authentication`.
    ///
    /// **Errors propagated to the caller** (so the UI can react):
    ///
    /// - `AuthError.requiresRecentLogin` — Firebase requires a fresh sign-in
    ///   for destructive operations. The caller should surface this as an
    ///   "Your session expired, please sign out and sign back in, then try
    ///   again" prompt; from there the user signs out, signs back in, and
    ///   retries delete — Apple-compliant since the flow stays inside the
    ///   app.
    /// - Other `AuthError` cases (network, unknown) — generic error alert.
    /// - `AuthError.userCancelled` — the user dismissed the Apple prompt;
    ///   nothing was deleted.
    ///
    /// Apple-linked accounts go through one more Sign in with Apple prompt
    /// (`obtainAppleRevocation`) so the Apple token can be revoked — an App
    /// Review requirement. Firestore and Storage data are erased server-side
    /// by the `userDeleted` Cloud Function once the Auth record is gone.
    public func deleteAccount(
        obtainAppleRevocation: () async throws -> AppleAccountRevocation
    ) async throws {
        let providers = await authService.currentUser?.providers ?? []
        let revocation = providers.contains(.apple) ? try await obtainAppleRevocation() : nil
        try await authService.deleteAccount(appleRevocation: revocation)
        // The auth state stream emits `.signedOut` automatically once the
        // Firebase user object is invalidated; the router re-resolves to
        // `.authentication`. Nothing else to do here.
    }

    #if DEBUG
    /// Test / preview hook — resets welcome + permissions flags and the
    /// in-memory profile, then re-resolves destination. Does not sign out.
    public func resetForDebug() {
        welcomeStore.reset()
        permissionsStore.resetForDebug()
        currentProfile = nil
        refreshDestination()
    }
    #endif

    // MARK: - Private

    private func ingest(state: AuthState) {
        authState = state
        switch state {
        case .signedIn(let user):
            observeProfile(for: user.id)
        case .signedOut:
            cancelProfileObservation()
            currentProfile = nil
        case .initializing:
            break
        }
        refreshDestination()
    }

    private func observeProfile(for userID: String) {
        guard observedUserID != userID else { return }
        cancelProfileObservation()
        observedUserID = userID
        // C87.7: arm the launch-splash gate. Cleared by the first
        // `handleProfileUpdate` (success path), the streaming load fall-
        // through (failure path with nil first emission), or
        // `cancelProfileObservation` (sign-out before resolution).
        isInitialProfileLoadInFlight = true

        let service = profileService
        profileTask = Task { @MainActor [weak self] in
            // Prime state with a direct load — the stream below will keep
            // it fresh afterwards.
            do {
                let initial = try await service.loadProfile(for: userID)
                self?.handleProfileUpdate(initial, for: userID)
            } catch {
                // Direct-load failure: clear the in-flight gate so the
                // router can fall through to `.profileSetup` for new
                // accounts (where loadProfile legitimately throws
                // "not found"). The stream below will still take over
                // and surface profile updates as they arrive.
                self?.markInitialProfileLoadResolved(for: userID)
            }
            for await profile in service.profileStream(for: userID) {
                self?.handleProfileUpdate(profile, for: userID)
            }
        }
    }

    private func cancelProfileObservation() {
        profileTask?.cancel()
        profileTask = nil
        observedUserID = nil
        autoProfileSeedAttempts.removeAll()
        isInitialProfileLoadInFlight = false
    }

    private func handleProfileUpdate(_ profile: UserProfile?, for userID: String) {
        // A delayed stream event may arrive after the user signed out or
        // switched accounts. Drop anything that does not match the user
        // the router currently observes.
        guard observedUserID == userID else { return }
        currentProfile = profile
        // First emission for this observation cycle resolves the gate
        // regardless of whether `profile` is nil (new account → wizard)
        // or set (returning user → main / permissions).
        isInitialProfileLoadInFlight = false
        refreshDestination()
        if profile == nil { autoSeedAnonymousProfileIfNeeded(userID: userID) }
    }

    /// Clears the initial-profile-load gate without touching
    /// `currentProfile`. Used when the direct `loadProfile` call throws —
    /// the streaming observation continues, but we must let the router
    /// fall through to `.profileSetup` immediately so users on flaky
    /// networks aren't stuck on the launch splash forever.
    private func markInitialProfileLoadResolved(for userID: String) {
        guard observedUserID == userID else { return }
        guard isInitialProfileLoadInFlight else { return }
        isInitialProfileLoadInFlight = false
        refreshDestination()
    }

    /// Anonymous (guest) users skip the 3-step setup wizard — the moment the
    /// auth stream emits a signed-in anonymous user with no Firestore profile,
    /// we save a locale-defaulted one so the router immediately resolves to
    /// `.main(...)` instead of bouncing through `.profileSetup`. The seed is
    /// idempotent: `autoProfileSeedAttempts` guards against re-firing on a
    /// transient saveProfile failure (we'd otherwise loop until success and
    /// the user would stare at a launching splash). C88 polish (#10).
    private func autoSeedAnonymousProfileIfNeeded(userID: String) {
        guard case .signedIn(let user) = authState,
              user.id == userID,
              user.isAnonymous else { return }
        guard !autoProfileSeedAttempts.contains(userID) else { return }
        autoProfileSeedAttempts.insert(userID)
        let service = profileService
        let seed = UserProfile.anonymousDefault(userID: userID)
        Task { @MainActor [weak self] in
            do {
                let saved = try await service.saveProfile(seed)
                self?.handleProfileUpdate(saved, for: userID)
            } catch {
                // Soft-fail: leave router on `.profileSetup`. The wizard's
                // first step will gracefully accept the user editing the
                // pre-seeded "Guest" name and complete the flow manually.
                // Cleared on next observation (sign-out → sign-back-in).
                self?.autoProfileSeedAttempts.remove(userID)
            }
        }
    }

    private func refreshDestination() {
        // If the user is signed in but the welcome flag is still false,
        // opportunistically flip it — they clearly bypassed the pager via
        // a deep link / push / universal link, and we never want to show
        // welcome between sign-out and sign-in for a returning user.
        if case .signedIn = authState, !welcomeStore.hasCompletedWelcome {
            welcomeStore.markCompleted()
        }

        let next = RootDestination.resolve(
            authState: authState,
            hasCompletedWelcome: welcomeStore.hasCompletedWelcome,
            profile: currentProfile,
            hasCompletedPermissions: permissionsStore.hasCompletedPermissionsFlow,
            isInitialProfileLoadInFlight: isInitialProfileLoadInFlight
        )
        guard next != destination else { return }

        let wasLaunching = (destination == .launching)
        destination = next

        if wasLaunching {
            resolveFirstResolutionWaiters(with: next)
        }
    }

    private func resolveFirstResolutionWaiters(with destination: RootDestination) {
        let pending = firstResolutionContinuations
        firstResolutionContinuations.removeAll()
        for continuation in pending {
            continuation.resume(returning: destination)
        }
    }
}

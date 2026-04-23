import Foundation
import Observation

/// Top-level screen coordinator.
///
/// `AppRouter` owns the single source of truth for "what does the user see
/// right now at the root?" It subscribes to `AuthService.stateStream` and
/// combines every state emission with the persisted "welcome seen" flag to
/// produce a `RootDestination`. Views observe `destination` directly via
/// `@Observable`; they never re-derive routing from auth state.
///
/// Lifecycle:
///
///     let router = AppRouter(authService: ..., welcomeStore: ...)
///     await router.start()   // in App.task — runs until cancellation
///
/// `start()` returns only if the upstream stream finishes (normally never).
/// Call sites that need a one-shot await can instead use `awaitFirstResolution()`
/// which returns as soon as the router leaves `.launching`.
///
/// Session restore: Firebase Auth restores the last session from Keychain
/// automatically; the first emission of `stateStream` tells us whether that
/// succeeded. We keep `destination = .launching` until that first event so
/// the app does not flash the welcome flow to a user who is already signed in.
@Observable
@MainActor
public final class AppRouter {

    // MARK: - Dependencies

    private let authService: AuthService
    private let welcomeStore: WelcomeCompletionStore

    // MARK: - Observable state

    /// Current top-level destination. Views bind to this.
    public private(set) var destination: RootDestination = .launching

    /// Most recent raw `AuthState`. Useful for features that care about
    /// "is the user anonymous" beyond the routing decision.
    public private(set) var authState: AuthState = .initializing

    // MARK: - Private state

    private var streamTask: Task<Void, Never>?
    private var firstResolutionContinuations: [CheckedContinuation<RootDestination, Never>] = []

    // MARK: - Init / deinit

    public init(
        authService: AuthService,
        welcomeStore: WelcomeCompletionStore
    ) {
        self.authService = authService
        self.welcomeStore = welcomeStore
    }

    // No explicit deinit: Swift 6 treats deinit as nonisolated, so we cannot
    // touch `streamTask` from there. In practice the router lives for the
    // app's lifetime, and the observation task holds only a `weak self`, so
    // it exits naturally when the stream producer (the auth service) finishes
    // or when the Task is cancelled by its parent scope.

    // MARK: - Lifecycle

    /// Starts observing `authService.stateStream`. Idempotent: calling it
    /// twice is a no-op (the second call returns immediately so `.task`
    /// modifiers can be naive about re-runs).
    ///
    /// The task keeps running until cancellation — usually forever, since
    /// this is wired up at the App level.
    public func start() async {
        if streamTask != nil { return }

        let stream = authService.stateStream
        streamTask = Task { [weak self] in
            for await state in stream {
                await self?.ingest(state: state)
            }
        }
        await streamTask?.value
    }

    /// Returns the first non-`.launching` destination the router resolves.
    /// Useful for launch-screen timing tests or for features that need to
    /// block on the initial resolution.
    public func awaitFirstResolution() async -> RootDestination {
        if destination != .launching { return destination }
        return await withCheckedContinuation { continuation in
            firstResolutionContinuations.append(continuation)
        }
    }

    // MARK: - Intents

    /// Marks onboarding as completed and advances to the next destination.
    /// Safe to call while still in `.launching` — the flag is persisted and
    /// honoured by the next auth state resolution.
    public func markWelcomeCompleted() {
        welcomeStore.markCompleted()
        refreshDestination()
    }

    /// Forces a sign-out. The state stream will fire and the router will
    /// re-resolve to either `.authentication` (if welcome was seen) or
    /// `.welcome`. In practice, after one sign-in the welcome flag will
    /// always be `true`, so sign-out lands on `.authentication`.
    public func signOut() async {
        do {
            try await authService.signOut()
        } catch {
            // Sign-out failures are rare (invalid token, etc.) and we keep
            // the user in their current destination rather than hiding the
            // error — surfacing it is the caller's responsibility.
            // The stream will still emit the authoritative next state.
        }
    }

    #if DEBUG
    /// Test / preview hook — resets the welcome flag and the destination.
    /// Do *not* wire this up in production UI.
    public func resetForDebug() {
        welcomeStore.reset()
        refreshDestination()
    }
    #endif

    // MARK: - Private

    private func ingest(state: AuthState) {
        authState = state
        refreshDestination()
    }

    private func refreshDestination() {
        // If the user is signed in but the welcome flag is still false,
        // opportunistically flip it — they clearly bypassed the pager via
        // a deep link / universal link / push, and we never want to show
        // welcome between sign-out and sign-in for a returning user.
        if case .signedIn = authState, !welcomeStore.hasCompletedWelcome {
            welcomeStore.markCompleted()
        }

        let next = RootDestination.resolve(
            authState: authState,
            hasCompletedWelcome: welcomeStore.hasCompletedWelcome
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

import Foundation
import Observation

/// Drives the Home screen.
///
/// Responsibilities
/// ----------------
///
/// 1. Observe `RecordRepository.observeAll()` so the screen reflects
///    the truth of the user's collection — including deletes from
///    other devices, edits in the calendar tab, and the very record
///    that was just added by the AddRecord flow.
/// 2. Load the latest FX snapshot once, lazily, so the lifetime
///    "spent" total displays in the user's base currency rather than
///    a confusing per-record mix. The snapshot is cached for the
///    session; failures to load are non-fatal — totals just degrade
///    to "same-currency sum + N unconverted".
/// 3. Translate repository / FX errors into a single user-visible
///    `HomeError` enum so the view renders one banner pattern.
///
/// Deliberately NOT here
/// ---------------------
///
/// - Anything period-aware (10-day cups, year spending). The Home
///   spec calls for that detailed UI, but it ships in a follow-up so
///   C28 can keep the data wiring tight. Period support is added by
///   layering filters on top of `records` without rewriting the load
///   flow.
@MainActor
@Observable
public final class HomeViewModel {

    // MARK: - Dependencies

    private let userID: String
    /// User's full profile snapshot used by:
    /// - `AchievementEvaluator` (Newcomer rule reads `createdAt`;
    ///   future rules may want country / currency).
    /// - The legacy `registeredAt` parameter, which we now derive
    ///   from `profile.createdAt` (no behaviour change for callers
    ///   that previously passed an explicit `registeredAt`).
    ///
    /// Stored as a stored property (not just used in init) so C69's
    /// achievement re-evaluation in `recompute()` has access without
    /// re-threading it through every call site. The VM outlives profile
    /// edits, so `updateBaseCurrency(_:)` patches the currency in here
    /// too (C109).
    private var profile: UserProfile

    var includesConvertedSpend: Bool {
        HomeStats.includesConvertedSpend(records: records, baseCurrencyCode: baseCurrencyCode)
    }

    var bigSpenderDisplay: BigSpenderDisplay {
        BigSpenderDisplay(baseCurrencyCode: baseCurrencyCode, fxSnapshot: fxSnapshot)
    }
    /// Forwarded to `AddRecordViewModel` as the lower bound on
    /// `draft.date` (`UserProfile.createdAt`). Records before this
    /// timestamp would silently disappear from Charts / Calendar
    /// queries (their period intervals are floored to `registeredAt`),
    /// so we reject them at the form layer. Defaults to `.distantPast`
    /// for legacy callsites/tests; production wiring (`RootView`)
    /// always supplies `profile.createdAt`.
    private let registeredAt: Date
    private let recordRepository: RecordRepository
    private let fxService: FXService
    private let appCatalogs: AppCatalogs
    private let userDrinkTypeRepository: UserDrinkTypeRepository
    private let userDrinkSizeRepository: UserDrinkSizeRepository
    private let userPlaceTypeRepository: UserPlaceTypeRepository
    /// Achievement-celebration memory (Phase 8 / C85). Drives the diff
    /// vs. bootstrap state machine in `recompute()` — see
    /// `celebratedIDs` and `didBootstrapCelebrations` below for the
    /// exact rules. `private` because no view should peek at the raw
    /// "what's been celebrated"; views read `celebrationQueue` instead.
    private let unlockEventStore: UnlockEventStore
    /// C103c event sink (achievement unlocks, user properties;
    /// `record_deleted` is logged by RootView's shared delete hook) — also handed to every `AddRecordViewModel` built here.
    private let analytics: AnalyticsService
    private var lastAnalyticsProperties: [AnalyticsUserProperty: String] = [:]
    /// ISO 4217 base currency the lifetime / rolling totals report
    /// in. Mutable so the view layer can push profile updates without
    /// rebuilding the whole view-model (C68 polish v1 — fixes the
    /// "Edit Profile → change currency → Home shows stale totals
    /// until full app restart" bug). Always normalized to a 3-letter
    /// uppercased code; invalid input is rejected by
    /// `updateBaseCurrency(_:)` rather than silently coerced to USD
    /// (that fallback exists only at init for legacy callers).
    public private(set) var baseCurrencyCode: String
    private let clock: @Sendable () -> Date
    private let calendar: Calendar
    /// C98.1 — fired immediately after a successful
    /// `recordRepository.delete(id:)` call. Wired by `RootView` to
    /// `SaveCelebrationCoordinator.recordDeleted()` so the user sees
    /// a "Removed." toast in symmetry with the post-save toast. Nil
    /// in tests / previews / legacy callers.
    private let onRecordDeleted: (@MainActor () -> Void)?

    // MARK: - Public observable state

    /// Most recent records, **already sorted newest-first**. The view
    /// reads this directly to render the activity list and slices it
    /// to the top N for the home preview.
    public private(set) var records: [Record] = []

    /// Aggregated lifetime metrics. Recomputed on every observation
    /// tick so the hero stays accurate after deletes/edits, not just
    /// inserts.
    public private(set) var stats: HomeStats

    /// The FX snapshot used by `stats`. Exposed so the view can show a
    /// "rates as of …" disclosure if it ever wants to.
    public private(set) var fxSnapshot: FXSnapshot?

    /// `true` from `start()` until the first records observation
    /// arrives. Used to render the skeleton state instead of an
    /// "empty" message on cold launch.
    public private(set) var isLoading: Bool = true

    /// Top-level error banner state. Mutually exclusive with
    /// `isLoading` — once we've heard from the repository at least
    /// once, errors only come from explicit user actions (refresh
    /// FX, etc.).
    public private(set) var topLevelError: HomeError?

    /// Unlocked achievements from `AchievementEvaluator.evaluate(...)`,
    /// already sorted by `AchievementCatalog.entries` declaration order
    /// (newcomer → … → traveller). Recomputed on every records
    /// observation tick + FX snapshot load + base-currency change —
    /// same triggers as `stats`.
    ///
    /// Used by callers that need the **unlocked subset** with
    /// `parameter` (e.g. `AchievementDetailStats.stat(...)` for
    /// drinkLover narrative copy). The strip itself reads
    /// `progresses` instead, so locked + unlocked render uniformly
    /// (C83).
    public private(set) var achievements: [Achievement] = []

    /// Per-id progress snapshot for **all** `AchievementID.allCases`
    /// (C83). Always `AchievementCatalog.orderedIDs.count` entries
    /// long, in the catalog declaration order. Recomputed on the
    /// same triggers as `achievements` and `stats` —
    /// `AchievementProgressEvaluator` is pure + deterministic, so
    /// the output is value-equal when inputs haven't changed and
    /// SwiftUI's diffing absorbs no-op emissions.
    ///
    /// The Home strip and (C84) the All Achievements full screen
    /// both consume this — every slot's circle/ring is driven by
    /// the per-id `AchievementProgress.fraction`.
    public private(set) var progresses: [AchievementProgress] = []

    /// FIFO queue of newly-unlocked achievements waiting to be
    /// celebrated by `UnlockCelebrationView` (Phase 8 / C85).
    ///
    /// State machine
    /// -------------
    ///
    /// On `start()`, `celebratedIDs` is hydrated from
    /// `unlockEventStore.loadCelebratedIDs(for: userID)` (memory of
    /// previous sessions on this device). The very first
    /// `recompute()` after `start()` is treated as **bootstrap** —
    /// any currently-unlocked IDs are silently merged into
    /// `celebratedIDs` (and persisted) WITHOUT producing
    /// celebration entries. This is what stops cross-device sign-in
    /// (or restore-from-backup) from spamming N back-to-back
    /// celebrations on first launch.
    ///
    /// On every subsequent `recompute()`, the diff
    /// `currentUnlocked.subtracting(celebratedIDs)` is appended to
    /// `celebrationQueue` in `AchievementCatalog.entries` declaration
    /// order (the catalog order is also our display priority — newcomer
    /// celebrates before traveller if both unlock on the same record).
    /// `celebratedIDs` is updated and persisted in the same step so a
    /// subsequent recompute doesn't re-queue the same ID.
    ///
    /// View contract
    /// -------------
    ///
    /// The view watches `celebrationQueue.first` — when non-nil, it
    /// presents `UnlockCelebrationView`. When the user taps the CTA
    /// (or the 4s auto-dismiss timer fires), the view calls
    /// `dismissCurrentCelebration()` which removes the head element
    /// and exposes the next, if any. SwiftUI's diffing animates
    /// in/out per element naturally because the queue is value-stable
    /// across rebuilds (`Achievement` is `Equatable`).
    ///
    /// Why `[Achievement]` (not `[AchievementID]`)
    /// -------------------------------------------
    ///
    /// The celebration view needs the full evaluated `Achievement`
    /// (icon symbol, title key, drink-lover `parameter`, etc.) — same
    /// data the strip and detail sheet show. Capturing the value at
    /// queue time means the view doesn't have to re-look-up the
    /// `Achievement` from `achievements` (which can race with a later
    /// records re-emission that recomputes the array).
    public private(set) var celebrationQueue: [Achievement] = []

    /// Narrative Home v2 insights from `HomeInsightEvaluator.evaluate(...)`,
    /// already ranked highest-priority-first (currentStreak → favourite
    /// drink → bestRated → favourite city → biggest spend → time-of-day →
    /// favourite place → lifetime). The view picks `insights.first` as
    /// the hero tile and lays the rest into a 2-column grid (C70).
    ///
    /// Recomputed on the same triggers as `stats` and `achievements`
    /// (records observation tick + FX snapshot load + base-currency
    /// change). Pure-core evaluator is deterministic, so re-running on
    /// every tick is cheap and re-emissions with value-equal payloads
    /// are absorbed by SwiftUI's diffing.
    ///
    /// Empty during loading state and when no rule fires the
    /// `minRecordsThreshold` gate (first record always unlocks
    /// `.lifetime`, so the empty case in practice means
    /// "records still loading"). The view renders the regular
    /// "no records yet" empty state on top of an absent hero.
    public private(set) var insights: [HomeInsight] = []

    /// Merged cities of the latest snapshot (C132).
    private(set) var cityIndex: CityIndex = .empty
    /// Device-language city names shared across tabs (C132).
    private let cityNames: CityNameDirectory?

    // MARK: - Init

    /// - Parameters:
    ///   - profile: User's full profile. Used by `AchievementEvaluator`
    ///     (needs `createdAt` for Newcomer rule, may use country in
    ///     future rules) and to derive `registeredAt` (the lower
    ///     bound on AddRecord's date picker). Stored on `self` so
    ///     achievements re-evaluate on every records tick without
    ///     re-threading.
    ///   - userID: Authenticated user. Used as the `userID` stamp
    ///     for new records the AddRecord flow creates from this
    ///     screen.
    ///   - recordRepository: Source of records.
    ///   - fxService: FX snapshot lookup. The view model loads the
    ///     latest snapshot once when `start()` is first called.
    ///   - appCatalogs: Catalog lookups for record-row rendering.
    ///   - baseCurrencyCode: ISO 4217 code that the lifetime "spent"
    ///     total is reported in. Defaults to `profile.baseCurrencyCode`
    ///     — passed explicitly so tests can pin a different base
    ///     than the profile snapshot they hand in. Production
    ///     wiring (`RootView`) passes them aligned.
    ///   - clock: Test seam. Defaults to wall clock.
    public init(
        userID: String,
        profile: UserProfile,
        recordRepository: RecordRepository,
        fxService: FXService,
        appCatalogs: AppCatalogs,
        baseCurrencyCode: String? = nil,
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: UserPlaceTypeRepository = InMemoryUserPlaceTypeRepository(),
        unlockEventStore: UnlockEventStore = InMemoryUnlockEventStore(),
        cityNames: CityNameDirectory? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current,
        onRecordDeleted: (@MainActor () -> Void)? = nil,
        analytics: AnalyticsService = NoopAnalyticsService()
    ) {
        self.analytics = analytics
        self.userID = userID
        self.cityNames = cityNames
        self.profile = profile
        self.registeredAt = profile.createdAt
        self.recordRepository = recordRepository
        self.fxService = fxService
        self.appCatalogs = appCatalogs
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userPlaceTypeRepository = userPlaceTypeRepository
        self.unlockEventStore = unlockEventStore
        let resolvedBase = baseCurrencyCode ?? profile.baseCurrencyCode
        let uppercased = resolvedBase.uppercased()
        let normalised = uppercased.count == 3 ? uppercased : "USD"
        self.baseCurrencyCode = normalised
        self.clock = clock
        self.calendar = calendar
        self.onRecordDeleted = onRecordDeleted
        defer {
            // Geocoded names only move the favourite-city insight, so the
            // achievements state machine isn't re-run for them.
            cityNames?.onChange { [weak self] in
                guard let self, self.rebuildCityIndex() else { return }
                self.insights = self.evaluateInsights(now: self.clock())
            }
        }
        self.stats = HomeStats(
            cupsCount: 0,
            totalSpent: Money.zero(in: normalised),
            unconvertedRecordsCount: 0,
            cupsLast10Days: 0,
            cupsLast10DaysChangePercent: nil,
            cupsLast10DaysSeries: Array(repeating: 0, count: 10),
            spentLast365Days: Money.zero(in: normalised)
        )
    }

    // MARK: - Lifecycle

    /// Idempotent entry point. The view calls it from `.task` —
    /// re-entries (e.g. when the screen is re-shown) are a no-op
    /// because the observation tasks live on `self` and SwiftUI
    /// cancels the parent task when the view is dropped. The view
    /// model survives the cancellation, so when the `.task` fires
    /// again on re-entry we resume from where we left off.
    /// Latches `true` after the first `start()` call has loaded
    /// celebration memory + the initial FX snapshot. Subsequent
    /// `start()` cycles (triggered by `.task` re-runs after tab
    /// switches, see C90.b) skip the bootstrap and only re-launch
    /// the observation streams.
    private var hasBootstrapped = false

    /// User-created drink types, refreshed live. Used by the recent
    /// activity row to resolve a record's drink-type id when it's
    /// not in the bundled catalog.
    public private(set) var customDrinkTypes: [UserDrinkType] = []

    /// User-created drink sizes, refreshed live. Same role as
    /// `customDrinkTypes` — drives row resolution for older records
    /// referencing custom sizes.
    public private(set) var customDrinkSizes: [UserDrinkSize] = []

    /// User-created place types, refreshed live. Same role as
    /// `customDrinkTypes` — drives place-type resolution for any
    /// surface that needs to render a record's place (calendar
    /// row, charts breakdown, future "by place" filters).
    public private(set) var customPlaceTypes: [UserPlaceType] = []

    /// Mirror of `unlockEventStore.loadCelebratedIDs(for: userID)` —
    /// loaded once in `start()` and kept in sync inside `recompute()`
    /// so we don't hit the store on the hot path. `Set<String>` of
    /// `AchievementID.rawValue`.
    ///
    /// Exposed read-only (C86 polish A1) so the detail sheet can flip
    /// `newcomer` to its earned-state hero after the 30-day window
    /// expires — without this set, `progress.isUnlocked` alone would
    /// regress the badge to "locked" UI, contradicting the celebration
    /// the user already saw. See `AchievementDetailSheet.wasCelebrated`
    /// for the call-site rationale.
    public private(set) var celebratedIDs: Set<String> = []

    /// Latches once the records observer has emitted at least once
    /// (real records snapshot — cached or live). Used by `recompute()`
    /// to decide whether the celebration state machine should run.
    /// `loadFXSnapshot()` triggers `recompute()` before records are
    /// observed; without this gate, the FX-load pass would evaluate
    /// achievements against an empty `records` array and prematurely
    /// latch `didBootstrapCelebrations`, masking real unlocks once
    /// records actually arrive.
    private var hasObservedRecords: Bool = false

    /// Latches once the celebration state machine has run its
    /// bootstrap arm (i.e. on the first `recompute()` AFTER
    /// `hasObservedRecords` flipped true). Subsequent runs go through
    /// the diff arm. See `celebrationQueue` doc-comment for the full
    /// rationale.
    private var didBootstrapCelebrations: Bool = false

    /// Threshold above (or at) which the bootstrap arm treats the
    /// first-emission unlock burst as cross-device replay rather than
    /// a real session-start unlock. 2 is chosen empirically: a brand-
    /// new user's first session realistically unlocks at most one
    /// achievement at a time (newcomer, possibly morningPerson if
    /// they onboard pre-11 AM with their first record), so 2+
    /// concurrent unlocks on first emission is overwhelmingly likely
    /// to be Firestore-synced history from a previous device.
    private static let bootstrapSilentThreshold: Int = 2

    private func shouldCelebrate(_ achievement: Achievement, now: Date) -> Bool {
        AchievementEvaluator.shouldCelebrate(achievement.id, profileCreatedAt: profile.createdAt, now: now)
    }

    /// Removes the head element of `celebrationQueue`. Called by the
    /// view from the CTA tap, the auto-dismiss timer, and
    /// VoiceOver's escape gesture handler. Idempotent on an empty
    /// queue (the view shouldn't call it then, but guarding here
    /// avoids a crash if a stray timer fires after dismissal).
    public func dismissCurrentCelebration() {
        guard !celebrationQueue.isEmpty else { return }
        celebrationQueue.removeFirst()
    }

    /// Entry point invoked from `HomeView.task`. Re-runs every time
    /// SwiftUI re-spawns the host's task — typically once on first
    /// appearance and again whenever the user switches tabs in
    /// `MainTabView` and comes back (iOS 18 cancels `.task` on the
    /// previously-visible tab and re-runs it on re-selection).
    ///
    /// Two responsibilities, deliberately split:
    ///
    /// 1. **One-time bootstrap** (gated by `hasBootstrapped`) — load
    ///    celebration memory and the initial FX snapshot. Cheap on
    ///    second-and-later cycles because the VM identity is stable
    ///    (kept alive by `MainAuthenticatedShell`'s `@State`), so
    ///    `fxSnapshot` and `celebratedIDs` are still populated from
    ///    the first cycle. We deliberately do not re-fetch FX on
    ///    every tab return — pull-to-refresh already covers that.
    /// 2. **Always (re)launch observation streams** — every `.task`
    ///    cycle starts fresh `observeRecords()` /
    ///    `observeCustomDrinkTypes/Sizes/PlaceTypes()` loops. Each
    ///    loop creates a fresh AsyncStream + Firestore listener;
    ///    when the host's task is cancelled (tab switch, sign-out),
    ///    the loop exits, `AsyncStream.onTermination` removes the
    ///    listener, and the next cycle binds fresh listeners. This
    ///    is the C90.b fix for Phase 8.5 issues #5/#18 — without
    ///    re-launching streams here, the second cycle returned
    ///    early via `hasStarted` guard and the VM was permanently
    ///    detached from Firestore until app restart.
    public func start() async {
        if !hasBootstrapped {
            hasBootstrapped = true
            // C85: hydrate the celebration memory before any recompute()
            // pass. Done synchronously and before the FX load so even
            // an immediate first records emission (test path / cached
            // listener) sees the right state machine wiring.
            celebratedIDs = unlockEventStore.loadCelebratedIDs(for: userID)
            // Snapshot first so the very first records emission
            // already has FX context. If the snapshot fails we don't
            // block the records flow — `stats` will recompute again
            // the moment the snapshot becomes available.
            await loadFXSnapshot(isInitial: true)
        }

        // Run records, drink-types, drink-sizes and place-types
        // listeners in parallel so none blocks the others. All
        // stream until the parent `.task` is cancelled — at which
        // point `AsyncStream.onTermination` removes the underlying
        // Firestore listener for each one. The next `.task` cycle
        // binds fresh listeners.
        async let recordsLoop: Void = observeRecords()
        async let drinkTypesLoop: Void = observeCustomDrinkTypes()
        async let drinkSizesLoop: Void = observeCustomDrinkSizes()
        async let placeTypesLoop: Void = observeCustomPlaceTypes()
        _ = await (recordsLoop, drinkTypesLoop, drinkSizesLoop, placeTypesLoop)
    }

    private func observeRecords() async {
        for await snapshot in recordRepository.observeAll() {
            apply(records: snapshot)
        }
    }

    private func observeCustomDrinkTypes() async {
        for await types in userDrinkTypeRepository.observe(userID: userID) {
            customDrinkTypes = types
        }
    }

    private func observeCustomDrinkSizes() async {
        for await sizes in userDrinkSizeRepository.observe(userID: userID) {
            customDrinkSizes = sizes
        }
    }

    private func observeCustomPlaceTypes() async {
        for await places in userPlaceTypeRepository.observe(userID: userID) {
            customPlaceTypes = places
        }
    }

    /// Re-fetches the latest FX snapshot. Wired to the user-facing
    /// "retry" button on the FX-error toast.
    public func refreshFXSnapshot() async {
        await loadFXSnapshot(isInitial: false)
    }

    /// Adopts a new base currency from the user's profile and
    /// recomputes lifetime / rolling totals against the cached
    /// `fxSnapshot` (no FX re-fetch needed — `FXSnapshot.convert`
    /// is currency-agnostic, the snapshot is published by ECB in
    /// EUR base regardless of the user's choice).
    ///
    /// Why this exists (C68 polish v1)
    /// -------------------------------
    ///
    /// Before this method, `baseCurrencyCode` was a `let` set at
    /// init. The view-model is built once per `RootView.mainTab(...)`
    /// invocation; when `EditProfileSheet` saved a new currency,
    /// `AppRouter`'s profile-stream fired → destination re-resolved
    /// → a *new* `HomeViewModel` instance was created. SwiftUI
    /// reuses `HomeView`'s structural identity, so `.task` did not
    /// re-fire and the fresh view-model never ran `start()`. Net
    /// effect: stats stayed frozen on the old base until the user
    /// tab-switched away and back (which forces `.task` to fire) —
    /// and even then the rolling totals showed only same-currency
    /// sums because the fresh VM had no FX snapshot yet.
    ///
    /// Fix shape: keep the VM identity stable; let the view push
    /// the new base via `.onChange(of: profile.baseCurrencyCode)`,
    /// recompute against existing records + cached snapshot. Same
    /// pattern mirrors `ChartsViewModel.updateBaseCurrency(_:)`.
    ///
    /// Inputs: any string (3 chars, A-Z). Codes that don't match
    /// the ISO 4217 shape, or that already equal the current base,
    /// are no-ops — keeps the method idempotent for SwiftUI's
    /// `.onChange` which fires on every body re-eval even when the
    /// value hasn't actually changed.
    public func updateBaseCurrency(_ code: String) {
        let normalised = code.uppercased()
        guard normalised.count == 3,
              normalised != baseCurrencyCode else { return }
        baseCurrencyCode = normalised
        // Achievements and insights read the currency off the profile,
        // not `baseCurrencyCode`; leaving it stale kept them in the old
        // currency until the next launch.
        profile = profile.withBaseCurrencyCode(normalised)
        recompute()
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - Mutations

    /// Deletes a record by id. Surfaces failures through
    /// `topLevelError`; the records observer will reflect the delete
    /// automatically once the backend acknowledges it.
    /// 2026-12-16: whether the person shares to the community feed;
    /// set by `RootView` from the sharing coordinator. The add / edit
    /// form shows "Who sees it" only then.
    public var isSharingToFeed: @MainActor () -> Bool = { false }

    /// 2026-12-16: a member with "Share in the feed" off. New records
    /// are saved as "Only me" — the same as picking it on Step 3.
    public var isFeedPaused: @MainActor () -> Bool = { false }

    /// "Remove from feed" on your own post: the record stays in the
    /// diary, marked not to share; `syncFeedPost` takes the post down.
    /// `postID` is `{uid}_{recordID}`.
    public func stopSharing(postID: String) async -> Bool {
        guard let record = ownRecord(postID: postID) else { return false }
        do {
            _ = try await recordRepository.update(record.sharingToFeed(false, now: clock()))
            return true
        } catch {
            return false
        }
    }

    /// The diary record behind a post, `nil` for someone else's.
    func ownRecord(postID: String) -> Record? {
        let prefix = "\(userID)_"
        guard postID.hasPrefix(prefix),
              let recordID = UUID(uuidString: String(postID.dropFirst(prefix.count))) else { return nil }
        return records.first { $0.id == recordID }
    }

    public func deleteRecord(id: UUID) async {
        do {
            try await recordRepository.delete(id: id)
            // C98.1 — toast fires only on success. The repository
            // contract treats a missing id as a no-op (idempotent),
            // and we still want the visual ack in that case (the
            // user did intend to delete), so no extra branching.
            onRecordDeleted?()
        } catch let error as RecordRepositoryError {
            topLevelError = HomeError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }

    // MARK: - Private

    private func loadFXSnapshot(isInitial: Bool) async {
        do {
            let snapshot = try await fxService.latestSnapshot()
            fxSnapshot = snapshot
            recompute()
        } catch let error as FXServiceError {
            // Record-level totals still render via same-currency sum.
            // We only surface the error if the user explicitly asked
            // for a refresh — silent failures on cold launch keep the
            // screen calm.
            if !isInitial, case .offline = error {
                topLevelError = .fxOffline
            } else {
                fxSnapshot = nil
                recompute()
            }
        } catch {
            fxSnapshot = nil
            recompute()
        }
    }

    private func apply(records snapshot: [Record]) {
        records = snapshot.sorted { lhs, rhs in
            // Stable secondary sort: tied dates fall back to id so
            // re-emissions don't reorder rows.
            if lhs.date == rhs.date { return lhs.id.uuidString > rhs.id.uuidString }
            return lhs.date > rhs.date
        }
        // C85 gate: celebration state machine only runs after the
        // records observer has produced at least one snapshot. See
        // `hasObservedRecords` doc-comment.
        hasObservedRecords = true
        isLoading = false
        rebuildCityIndex()
        recompute()
    }

    private func recompute() {
        let nowDate = clock()
        stats = HomeStats.compute(
            records: records,
            baseCurrencyCode: baseCurrencyCode,
            snapshot: fxSnapshot,
            now: nowDate,
            calendar: calendar
        )
        // C69: achievements re-evaluate on the same triggers as
        // stats (records snapshot, FX load, base-currency change).
        // Evaluator is pure + deterministic, so re-running on every
        // tick is cheap and the output set is value-equal when the
        // inputs haven't changed — SwiftUI's diffing absorbs no-op
        // emissions.
        achievements = AchievementEvaluator.evaluate(
            records: records,
            profile: profile,
            fxSnapshot: fxSnapshot,
            now: nowDate,
            calendar: calendar
        )
        // C85: detect newly-unlocked IDs and queue them for celebration.
        // The state machine has two arms:
        //
        //   1. **Bootstrap** (first recompute() after start()):
        //      - If `toBootstrap.count >= bootstrapSilentThreshold`,
        //        treat as cross-device sign-in / restore-from-backup
        //        and silently merge — no celebration. A brand-new
        //        user can't realistically cross multiple thresholds
        //        in a single recompute (drinkLover needs 20 records,
        //        traveller needs 3 distinct countries, etc.), so a
        //        burst is almost certainly synced history.
        //      - Else (0 or 1 unlocks), treat as a real session-start
        //        unlock and queue normally. This preserves the
        //        most-important first-impression: a brand-new user's
        //        very first opening of Home celebrates `newcomer`
        //        (which fires on profile age alone — see
        //        `AchievementEvaluator.newcomer(...)`).
        //
        //   2. **Diff** (every subsequent recompute()): newly-unlocked
        //      IDs go to celebrationQueue (in catalog declaration
        //      order — same order achievements is sorted in by the
        //      evaluator), and celebratedIDs+store are updated to
        //      match. Persisting in the same step is what makes the
        //      detection robust against re-emissions of the same
        //      records snapshot.
        //
        // Why a count-based heuristic and not "is the store empty?"
        // -----------------------------------------------------------
        //
        // A truly clean install (brand-new user) and a cross-device
        // sign-in both arrive with an empty store on first emission,
        // so the store alone can't distinguish them. The shape of the
        // unlock burst (1 vs N) is a much sharper signal: a real first
        // session unlocks at most newcomer (and maybe morningPerson if
        // they happen to onboard before 11 AM with their first record),
        // while a cross-device replay is N achievements at once.
        //
        // The `hasObservedRecords` gate skips the celebration logic
        // entirely on FX-load-driven recomputes that fire before
        // records are observed — those snapshots evaluate against
        // `records = []` and would otherwise prematurely latch the
        // bootstrap arm with the wrong unlocked set. The rest of
        // recompute() (progresses, insights) still runs unguarded
        // since their value-equal re-emissions are absorbed by SwiftUI
        // diffing.
        if hasObservedRecords {
            let currentUnlocked = Set(achievements.map { $0.id.rawValue })
            if !didBootstrapCelebrations {
                didBootstrapCelebrations = true
                let toBootstrap = currentUnlocked.subtracting(celebratedIDs)
                if toBootstrap.count >= Self.bootstrapSilentThreshold {
                    // Cross-device replay path: silently mark and skip.
                    celebratedIDs.formUnion(toBootstrap)
                    unlockEventStore.markCelebrated(toBootstrap, for: userID)
                } else if !toBootstrap.isEmpty {
                    logUnlocks(toBootstrap)
                    // Real session-start unlock: queue it.
                    let queueAdditions = achievements.filter {
                        toBootstrap.contains($0.id.rawValue) && shouldCelebrate($0, now: nowDate)
                    }
                    celebrationQueue.append(contentsOf: queueAdditions)
                    celebratedIDs.formUnion(toBootstrap)
                    unlockEventStore.markCelebrated(toBootstrap, for: userID)
                }
            } else {
                let newlyUnlocked = currentUnlocked.subtracting(celebratedIDs)
                if !newlyUnlocked.isEmpty {
                    logUnlocks(newlyUnlocked)
                    // Preserve catalog declaration order so a multi-
                    // unlock (e.g. submitting one record that crosses
                    // N thresholds at once) celebrates newcomer first,
                    // traveller last.
                    let queueAdditions = achievements.filter {
                        newlyUnlocked.contains($0.id.rawValue) && shouldCelebrate($0, now: nowDate)
                    }
                    celebrationQueue.append(contentsOf: queueAdditions)
                    celebratedIDs.formUnion(newlyUnlocked)
                    unlockEventStore.markCelebrated(newlyUnlocked, for: userID)
                }
            }
        }
        // C83: per-id progress snapshot for every catalog id, used
        // by the strip + (C84) full screen. Sibling evaluator shares
        // the unlock evaluator's tunables + FX helper, so
        // `progress.isUnlocked` for any id is guaranteed to match
        // `achievements.contains(where: { $0.id == id })`.
        progresses = AchievementCatalog.orderedIDs.map { id in
            AchievementProgressEvaluator.progress(
                for: id,
                records: records,
                profile: profile,
                fxSnapshot: fxSnapshot,
                now: nowDate,
                calendar: calendar
            )
        }
        // C70: insights run on the same triggers — same purity,
        // same cost profile. Evaluator returns the deck sorted
        // hero-first; the view picks `.first` for the hero tile
        // and lays out the tail into a 2-column grid.
        insights = evaluateInsights(now: nowDate)
        syncAnalyticsUserProperties()
    }

    /// C103c: `achievement_unlocked` for genuine unlocks only — the
    /// silent cross-device replay arm never calls this. Catalogue
    /// order keeps the event sequence deterministic.
    private func logUnlocks(_ ids: Set<String>) {
        for id in AchievementCatalog.orderedIDs where ids.contains(id.rawValue) {
            analytics.log(.achievementUnlocked(id: id.rawValue))
        }
    }

    /// C103c: coarse user properties, pushed only when they change so
    /// a records re-emission doesn't spam the SDK. Waits for the first
    /// records snapshot — before it, the bucket would read "0" for
    /// every returning user.
    private func syncAnalyticsUserProperties() {
        guard hasObservedRecords else { return }
        let current: [AnalyticsUserProperty: String] = [
            .recordsBucket: AnalyticsUserProperty.recordsBucket(for: records.count),
            .baseCurrency: baseCurrencyCode,
            .homeCountry: profile.countryCode.uppercased(),
        ]
        for (property, value) in current where lastAnalyticsProperties[property] != value {
            analytics.setUserProperty(value, for: property)
            lastAnalyticsProperties[property] = value
        }
    }

    private func evaluateInsights(now: Date) -> [HomeInsight] {
        HomeInsightEvaluator.evaluate(
            records: records,
            profile: profile,
            fxSnapshot: fxSnapshot,
            now: now,
            calendar: calendar,
            cityIndex: cityIndex
        )
    }

    /// Merged cities with the geocoded names known so far (C132).
    /// Returns whether the index changed.
    @discardableResult
    private func rebuildCityIndex() -> Bool {
        let index = CityIndex.build(records: records, now: clock(), localizedNames: cityNames?.names ?? [:])
        cityNames?.localize(index)
        guard cityIndex != index else { return false }
        cityIndex = index
        return true
    }

    /// Resolves a drink-type id (system or custom) to a human-readable
    /// name, going through the same `DrinkTypeChoice.resolve` pipeline
    /// every record row uses. Returns `nil` for orphan ids (id points
    /// at a deleted custom drink) — the insight UI then falls back to
    /// the localised "unknown drink" copy rather than render a stale id.
    ///
    /// Lives on the VM (not the content builder) because the builder
    /// is constructed inside SwiftUI render closures and we don't want
    /// to thread `customDrinkTypes` through every call site.
    public func drinkTypeName(forID id: String) -> String? {
        DrinkTypeChoice.resolve(
            id: id,
            systemCatalog: appCatalogs,
            customDrinkTypes: customDrinkTypes
        )?.displayName
    }

    /// Resolves a place-type id (system or custom) to a human-readable
    /// name. Same pattern as `drinkTypeName(forID:)`. Returns `nil` for
    /// orphan ids — the UI falls back to the localised "unknown spot"
    /// copy.
    public func placeTypeName(forID id: String) -> String? {
        PlaceTypeChoice.resolve(
            id: id,
            systemCatalog: appCatalogs,
            customPlaceTypes: customPlaceTypes
        )?.displayName
    }

    // MARK: - View helpers

    /// Top N records for the hero "Recent activity" section.
    public func recentRecords(limit: Int = 5) -> [Record] {
        Array(records.prefix(limit))
    }

    /// Resolves a record's drink type via the catalog snapshot.
    /// Kept on the public API for callers that don't yet care about
    /// custom drinks (legacy decode/migration paths). New rendering
    /// code should prefer `drinkTypeChoice(for:)`.
    public func drinkType(for record: Record) -> CatalogDrinkType? {
        record.drinkType(in: appCatalogs)
    }

    /// Resolves the unified `DrinkTypeChoice` (system or custom) for
    /// the given record. `nil` when the id points at a deleted
    /// custom drink — the row falls back to a neutral avatar.
    public func drinkTypeChoice(for record: Record) -> DrinkTypeChoice? {
        DrinkTypeChoice.resolve(
            id: record.drinkTypeID,
            systemCatalog: appCatalogs,
            customDrinkTypes: customDrinkTypes
        )
    }

    /// Resolves a record's drink size via the catalog snapshot.
    /// Kept on the public API for callers that don't yet care about
    /// custom sizes. New rendering code should prefer
    /// `drinkSizeChoice(for:)`.
    public func drinkSize(for record: Record) -> CatalogDrinkSize? {
        record.drinkSize(in: appCatalogs)
    }

    /// Resolves the unified `DrinkSizeChoice` (system or custom)
    /// for the given record. `nil` when the id points at a deleted
    /// custom size — the row falls back to no size badge.
    public func drinkSizeChoice(for record: Record) -> DrinkSizeChoice? {
        DrinkSizeChoice.resolve(
            id: record.drinkSizeID,
            systemCatalog: appCatalogs,
            customDrinkSizes: customDrinkSizes
        )
    }

    /// Resolves the unified `PlaceTypeChoice` (system or custom)
    /// for the given record. `nil` when the id points at a deleted
    /// custom place type. Surfaces the same way as the drink/size
    /// resolvers — the UI falls back to a neutral icon for orphan
    /// ids.
    public func placeTypeChoice(for record: Record) -> PlaceTypeChoice? {
        PlaceTypeChoice.resolve(
            id: record.place.placeTypeID,
            systemCatalog: appCatalogs,
            customPlaceTypes: customPlaceTypes
        )
    }

    // MARK: - AddRecord factory

    /// Builds a fresh `AddRecordViewModel` wired to the same services
    /// the home screen owns. Called by the view when the user taps
    /// "+ New record".
    ///
    /// - Parameter fallbackCoordinatesOverride: optional override for
    ///   the AddRecord VM's `fallbackCoordinates` — the anchor used by
    ///   the embedded detail-map's initial camera and the search
    ///   service's region bias. `nil` (default) ⇒ use
    ///   `services.fallbackCoordinates` (profile-country centre). Set
    ///   by GeoMap entry points (C65c) so AddRecord opens centred on
    ///   the long-pressed point or the tapped country, not on the
    ///   profile country.
    public func makeAddRecordViewModel(
        services: HomeAddRecordServices,
        initialDraft: AddRecordDraft = .init(),
        fallbackCoordinatesOverride: Location.Coordinates? = nil,
        prefill: AddRecordPrefill? = nil,
        editingRecord: Record? = nil,
        source: AnalyticsRecordSource = .home,
        onSubmitted: (@MainActor (Record) -> Void)? = nil
    ) -> AddRecordViewModel {
        // C95: seed the form with last-used drink / size / placeType so
        // returning users don't re-pick the same values every time.
        // `records` is sorted recency-desc by `apply(records:)`, so
        // `first` is the most-recent record. Caller-provided fields on
        // `initialDraft` win over the memory — Calendar's per-day flow
        // and GeoMap prefills set specific values that must stick.
        // Smart defaults are for a blank form. An edit already has
        // every field the memory would fill, so seeding it would only
        // risk overwriting the user's own choices with their habits.
        var seededDraft = editingRecord == nil
            ? AddRecordSmartDefaults.seeded(
                base: initialDraft,
                lastRecord: records.first,
                fallbackPlaceTypeID: AddRecordSmartDefaults.defaultPlaceTypeID
            )
            : initialDraft
        if editingRecord == nil, isFeedPaused() {
            seededDraft.sharesToFeed = false
        }
        return AddRecordViewModel(
            userID: userID,
            registeredAt: registeredAt,
            recordRepository: recordRepository,
            appCatalogs: appCatalogs,
            defaultCurrencyCode: baseCurrencyCode,
            userDrinkTypeRepository: userDrinkTypeRepository,
            userDrinkSizeRepository: userDrinkSizeRepository,
            userPlaceTypeRepository: userPlaceTypeRepository,
            entitlementsService: services.entitlementsService,
            photoUploadService: services.photoUploadService,
            geocodingService: services.geocodingService,
            countryGeometryRepository: services.countryGeometryRepository,
            currentLocationProvider: services.currentLocationProvider,
            placeSearchService: services.placeSearchService,
            nearbyPOIService: services.nearbyPOIService,
            recentPlacesRepository: services.recentPlacesRepository,
            fallbackCoordinates: fallbackCoordinatesOverride ?? services.fallbackCoordinates,
            initialDraft: seededDraft,
            editingRecord: editingRecord,
            prefill: prefill,
            onSubmitted: onSubmitted,
            clock: clock,
            analytics: analytics,
            analyticsSource: source,
            recordCountBeforeSave: hasObservedRecords ? records.count : nil,
            showsFeedChoice: isSharingToFeed()
        )
    }
}

// MARK: - HomeError

/// User-visible failures the Home screen may render.
public enum HomeError: Error, Equatable, Sendable {
    /// Repository can't be reached and offline cache is empty. Only
    /// happens on first launch with no network.
    case offline
    /// Backend rejected the read. In Home v2 this should never fire
    /// — security rules give the authenticated user full read access
    /// to their own collection — but we map it explicitly so future
    /// regressions don't fall through to `.underlying`.
    case permissionDenied
    /// FX snapshot couldn't be refreshed (typically on a manual
    /// retry while offline). Stats keep rendering with the cached
    /// snapshot or same-currency sum.
    case fxOffline
    /// Anything else (Firestore decode, transient errors). The
    /// associated string is preserved for logs.
    case underlying(String)

    init(repositoryError: RecordRepositoryError) {
        switch repositoryError {
        case .notFound:
            self = .underlying("notFound on observe")
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .underlying(let underlying):
            self = .underlying(String(describing: underlying))
        }
    }
}

// MARK: - HomeAddRecordServices

/// Bundles the location-related services that `AddRecordViewModel`
/// needs but `HomeViewModel` doesn't directly own. Splitting them
/// into a single struct keeps the `HomeViewModel` initialiser short
/// (the home screen itself doesn't need geocoding/search) while
/// still letting the view wire the AddRecord flow off a single
/// `ServiceContainer`.
public struct HomeAddRecordServices: Sendable {
    public let geocodingService: Location.GeocodingService
    /// Country shapes, for places Apple Maps gave no country (C153).
    public let countryGeometryRepository: CountryGeometryRepository
    public let currentLocationProvider: Location.CurrentLocationProvider
    public let placeSearchService: Location.PlaceSearchService
    /// Nearby POI lookup (Phase 3.5 / C38). Drives the
    /// places-first annotation layer on the detail map.
    public let nearbyPOIService: Location.NearbyPOIService
    /// Recent-places repository (Phase 3.5 / C38). Both observed
    /// (for the search sheet's "Recent" section) and written-to
    /// (best-effort upsert from `submit()`).
    public let recentPlacesRepository: Location.RecentPlacesRepository
    public let fallbackCoordinates: Location.Coordinates
    /// Free/Premium gate (Phase 3 / C35). Threaded through here so
    /// the AddRecord factory stays a one-liner — adding it to the
    /// `HomeViewModel` initialiser would force every preview /
    /// test that builds the home VM to know about entitlements,
    /// which they don't otherwise care about.
    public let entitlementsService: EntitlementsService
    /// Photo upload pipeline (Phase 3 / C36). Same threading
    /// rationale as `entitlementsService` — keeping it inside this
    /// bundle means previews / tests that don't touch photos never
    /// have to know it exists.
    public let photoUploadService: PhotoUploadService

    public init(
        geocodingService: Location.GeocodingService,
        countryGeometryRepository: CountryGeometryRepository = InMemoryCountryGeometryRepository(),
        currentLocationProvider: Location.CurrentLocationProvider,
        placeSearchService: Location.PlaceSearchService,
        nearbyPOIService: Location.NearbyPOIService,
        recentPlacesRepository: Location.RecentPlacesRepository,
        fallbackCoordinates: Location.Coordinates,
        entitlementsService: EntitlementsService,
        photoUploadService: PhotoUploadService
    ) {
        self.geocodingService = geocodingService
        self.countryGeometryRepository = countryGeometryRepository
        self.currentLocationProvider = currentLocationProvider
        self.placeSearchService = placeSearchService
        self.nearbyPOIService = nearbyPOIService
        self.recentPlacesRepository = recentPlacesRepository
        self.fallbackCoordinates = fallbackCoordinates
        self.entitlementsService = entitlementsService
        self.photoUploadService = photoUploadService
    }
}

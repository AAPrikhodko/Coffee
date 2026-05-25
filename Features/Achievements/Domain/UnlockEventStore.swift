import Foundation

/// Persistence boundary for "which achievement IDs has this user
/// already seen celebrated?".
///
/// Why exists
/// ----------
///
/// `AchievementEvaluator` is **stateless** — it tells you which IDs
/// are unlocked given the current records snapshot, but it has no
/// memory of which ones the user has already been notified about.
/// Without persistence, every cold launch (or every records re-emission
/// after sign-in / cross-device sync / restoring backup) would replay
/// the celebration animation for every already-earned badge — exactly
/// the kind of "the app is yelling at me again" feel we want to avoid.
///
/// `UnlockEventStore` plugs into `HomeViewModel.recompute()` to give
/// it the missing memory: each time recompute produces a fresh set
/// of unlocked IDs, the VM diffs them against the store and only
/// celebrates IDs that aren't there yet. After celebration (or after
/// the silent-bootstrap path on first emission, see below) the VM
/// calls `markCelebrated(_:for:)` so the next pass treats them as
/// already-seen.
///
/// Per-user keying
/// ---------------
///
/// We key on `userID` rather than a global key because a single
/// device can host multiple Coffee accounts (sign-out → sign-in
/// flow). Mixing celebration sets across users would either replay
/// celebrations on account switch (wrong) or suppress them silently
/// because a previous user already saw them (also wrong). Per-user
/// isolation is cheap (one extra dictionary lookup) and avoids both.
///
/// Storage choice
/// --------------
///
/// `UserDefaults` — see `phase-plan.md` § Phase 8 → "Persistence"
/// development fork. Cross-device replay (user logs in on a fresh
/// install, sees a celebration for newcomer they earned 6 months ago
/// on phone A) is **acceptable** as long as it happens at most once
/// per device — and the bootstrap rule below keeps it from happening
/// at all on first emission. If we ever wire achievements into a
/// "sync across devices" UX (Phase 10 +), the protocol stays —
/// only the impl swaps for a Firestore-backed one.
public protocol UnlockEventStore: Sendable {

    /// Returns the set of achievement IDs the given user has already
    /// seen celebrated on this device. Returns an empty set if the
    /// user has never had any unlock recorded — same return shape as
    /// "fresh install".
    func loadCelebratedIDs(for userID: String) -> Set<String>

    /// Marks the given IDs as celebrated for the given user. Idempotent
    /// — re-marking IDs that are already in the set is a no-op (set
    /// union semantics, not append).
    ///
    /// Called from two places in `HomeViewModel.recompute()`:
    /// 1. **Silent bootstrap** on the first records-emission after
    ///    `start()` — every currently-unlocked ID is marked WITHOUT
    ///    triggering a celebration, so cross-device sign-in or restore-
    ///    from-backup doesn't replay achievements.
    /// 2. **Real unlock** on subsequent emissions — when the diff
    ///    against `loadCelebratedIDs(for:)` produces non-empty new
    ///    IDs, those IDs are queued for `UnlockCelebrationView`
    ///    AND marked here so the next recompute sees them as already-
    ///    celebrated.
    func markCelebrated(_ ids: Set<String>, for userID: String)
}

// MARK: - UserDefaults-backed implementation

/// Production `UnlockEventStore` — persists each user's celebrated
/// set as a `[String]` (sorted for stability) under
/// `"achievements.unlocked.<userID>"` in the supplied `UserDefaults`.
///
/// Why `[String]` (not `Set<String>` directly)
/// -------------------------------------------
///
/// `UserDefaults` doesn't natively persist `Set` — only the property-
/// list-compatible types. We round-trip through `Array<String>`
/// (sorted on write so the on-disk plist is deterministic across
/// runs — useful when comparing UserDefaults snapshots in tests or
/// debugging). Reads decode back into `Set<String>` in O(n).
///
/// Why one key per user (not a single dict keyed by uid)
/// -----------------------------------------------------
///
/// Either shape works, but per-user keys mean a sign-out-and-clear
/// flow only has to drop one entry instead of mutating a shared dict
/// (which would race with concurrent reads if we ever go multi-actor).
/// `UnlockEventStore` is `Sendable` and we want write paths to be as
/// independent as possible.
public final class UserDefaultsUnlockEventStore: UnlockEventStore, @unchecked Sendable {

    private let defaults: UserDefaults

    /// `defaults` defaults to `.standard` — only test code passes a
    /// scoped suite (`UserDefaults(suiteName: ...)`) so cases don't
    /// leak into each other.
    ///
    /// `@unchecked Sendable` mirrors the codebase's other UserDefaults-
    /// backed services (`UserDefaultsChartsPreferences`,
    /// `UserDefaultsWelcomeCompletionStore`). `UserDefaults` is documented
    /// thread-safe by Apple but not formally `Sendable`-conforming yet,
    /// so we vouch for the safety here.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadCelebratedIDs(for userID: String) -> Set<String> {
        let key = Self.storageKey(for: userID)
        guard let array = defaults.array(forKey: key) as? [String] else {
            return []
        }
        return Set(array)
    }

    public func markCelebrated(_ ids: Set<String>, for userID: String) {
        guard !ids.isEmpty else { return }
        let key = Self.storageKey(for: userID)
        let merged = loadCelebratedIDs(for: userID).union(ids)
        defaults.set(Array(merged).sorted(), forKey: key)
    }

    /// `"achievements.unlocked.<userID>"`. Userless callers (shouldn't
    /// happen in production — `userID` is always Firebase uid) get
    /// `"achievements.unlocked._anonymous"` to avoid empty-string keys.
    static func storageKey(for userID: String) -> String {
        let suffix = userID.isEmpty ? "_anonymous" : userID
        return "achievements.unlocked.\(suffix)"
    }
}

// MARK: - In-memory implementation (tests + previews)

/// In-memory `UnlockEventStore` — keeps everything in a thread-safe
/// dictionary. Used by `HomeViewModelTests` (where we don't want to
/// pollute `UserDefaults.standard`) and by SwiftUI previews (where
/// we want a clean slate every render).
///
/// Marked `final class` (not `struct`) so tests can keep one
/// reference and observe writes through it.
public final class InMemoryUnlockEventStore: UnlockEventStore, @unchecked Sendable {

    private var storage: [String: Set<String>] = [:]
    private let queue = DispatchQueue(label: "InMemoryUnlockEventStore")

    public init(seed: [String: Set<String>] = [:]) {
        self.storage = seed
    }

    public func loadCelebratedIDs(for userID: String) -> Set<String> {
        queue.sync { storage[userID] ?? [] }
    }

    public func markCelebrated(_ ids: Set<String>, for userID: String) {
        guard !ids.isEmpty else { return }
        queue.sync {
            let existing = storage[userID] ?? []
            storage[userID] = existing.union(ids)
        }
    }

    /// Test-only convenience — drops everything for the user.
    public func reset(for userID: String) {
        queue.sync { storage[userID] = nil }
    }
}

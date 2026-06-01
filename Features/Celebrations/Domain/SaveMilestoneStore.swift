import Foundation

/// Persistence boundary for "which save-milestones has this user
/// already seen celebrated?" + the rotating index that drives toast
/// copy variety (Phase 8.5 / C98).
///
/// Why combined into one store
/// ---------------------------
///
/// Conceptually two things — fired milestone IDs (set) + a rotating
/// counter (int) — but they share lifecycle (per-user, persists across
/// launches, drops on sign-out) and the same UserDefaults backing.
/// Splitting into two protocols would mean two injection points in
/// `ServiceContainer` for one logical concern.
///
/// Modelled after `UnlockEventStore` (C85) — same per-user keying,
/// same Set-as-sorted-Array on-disk shape, same Sendable-with-vouch
/// pattern for the UD-backed variant.
public protocol SaveMilestoneStore: Sendable {

    /// Returns the set of `SaveMilestone.stableID` strings the user
    /// has already had celebrated on this device. Empty for fresh
    /// installs / new users.
    func loadFiredIDs(for userID: String) -> Set<String>

    /// Idempotently merges `ids` into the stored set. Empty `ids` is
    /// a no-op.
    func markFired(_ ids: Set<String>, for userID: String)

    /// Returns the next toast copy rotation index. Always `>= 0`.
    /// Implementations are expected to atomically increment-and-return
    /// so two concurrent saves get distinct indices (in practice we
    /// only call this from `@MainActor`, but the contract guards us
    /// from a future actor-hop).
    func nextToastRotationIndex(for userID: String) -> Int
}

// MARK: - UserDefaults-backed implementation

/// Production `SaveMilestoneStore`. Persists each user's fired-IDs
/// set as a sorted `[String]` and the rotation counter as a single
/// `Int`, both under `"celebrations.saveMilestones.<userID>.*"` keys.
///
/// `@unchecked Sendable` mirrors the codebase's other UD-backed
/// services (`UserDefaultsUnlockEventStore`,
/// `UserDefaultsChartsPreferences`) — `UserDefaults` is documented
/// thread-safe by Apple but not formally `Sendable`-conforming yet,
/// so we vouch for the safety here.
public final class UserDefaultsSaveMilestoneStore: SaveMilestoneStore, @unchecked Sendable {

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadFiredIDs(for userID: String) -> Set<String> {
        let key = Self.firedIDsKey(for: userID)
        guard let array = defaults.array(forKey: key) as? [String] else {
            return []
        }
        return Set(array)
    }

    public func markFired(_ ids: Set<String>, for userID: String) {
        guard !ids.isEmpty else { return }
        let key = Self.firedIDsKey(for: userID)
        let merged = loadFiredIDs(for: userID).union(ids)
        defaults.set(Array(merged).sorted(), forKey: key)
    }

    public func nextToastRotationIndex(for userID: String) -> Int {
        let key = Self.rotationKey(for: userID)
        let current = defaults.integer(forKey: key)
        let next = current &+ 1
        defaults.set(next, forKey: key)
        return current
    }

    /// `"celebrations.saveMilestones.<userID>.firedIDs"`. Userless
    /// callers map to `_anonymous` — same defensive pattern as
    /// `UnlockEventStore`.
    static func firedIDsKey(for userID: String) -> String {
        let suffix = userID.isEmpty ? "_anonymous" : userID
        return "celebrations.saveMilestones.\(suffix).firedIDs"
    }

    /// `"celebrations.saveMilestones.<userID>.rotation"`.
    static func rotationKey(for userID: String) -> String {
        let suffix = userID.isEmpty ? "_anonymous" : userID
        return "celebrations.saveMilestones.\(suffix).rotation"
    }
}

// MARK: - In-memory implementation (tests + previews)

/// In-memory `SaveMilestoneStore`. Matches `InMemoryUnlockEventStore`'s
/// shape — DispatchQueue-guarded dictionary, seedable for tests, with
/// a `reset(for:)` convenience that drops everything for a user.
public final class InMemorySaveMilestoneStore: SaveMilestoneStore, @unchecked Sendable {

    private struct UserState {
        var firedIDs: Set<String>
        var rotationIndex: Int
    }

    private var storage: [String: UserState] = [:]
    private let queue = DispatchQueue(label: "InMemorySaveMilestoneStore")

    public init(seed: [String: Set<String>] = [:]) {
        for (userID, ids) in seed {
            storage[userID] = UserState(firedIDs: ids, rotationIndex: 0)
        }
    }

    public func loadFiredIDs(for userID: String) -> Set<String> {
        queue.sync { storage[userID]?.firedIDs ?? [] }
    }

    public func markFired(_ ids: Set<String>, for userID: String) {
        guard !ids.isEmpty else { return }
        queue.sync {
            var state = storage[userID] ?? UserState(firedIDs: [], rotationIndex: 0)
            state.firedIDs.formUnion(ids)
            storage[userID] = state
        }
    }

    public func nextToastRotationIndex(for userID: String) -> Int {
        queue.sync {
            var state = storage[userID] ?? UserState(firedIDs: [], rotationIndex: 0)
            let value = state.rotationIndex
            state.rotationIndex = value &+ 1
            storage[userID] = state
            return value
        }
    }

    /// Test-only convenience. Drops everything for the user.
    public func reset(for userID: String) {
        queue.sync { storage[userID] = nil }
    }
}

import Foundation

extension Location {
    /// One row in the user's "Recent places" list.
    ///
    /// Wraps a `Place` with a `lastUsedAt` timestamp so the live
    /// snapshot can sort newest-first. The `id` is the wrapped
    /// place's `id` — same `Place` referenced in two records
    /// produces the same `RecentPlace.id` (so the upsert path can
    /// dedupe / refresh `lastUsedAt` instead of growing an
    /// unbounded log).
    public struct RecentPlace: Identifiable, Equatable, Hashable, Sendable, Codable {
        public var id: UUID { place.id }
        public let place: Place
        public let lastUsedAt: Date

        public init(place: Place, lastUsedAt: Date) {
            self.place = place
            self.lastUsedAt = lastUsedAt
        }
    }

    /// Errors thrown by `RecentPlacesRepository` implementations.
    /// Same shape as the other repos in the project (see
    /// `RecordRepositoryError` etc.) so call-sites can switch on a
    /// uniform vocabulary.
    public enum RecentPlacesRepositoryError: Error, Equatable, Sendable {
        case permissionDenied
        case offline
        case underlying(String)
    }

    /// Persistence backend for the user's last-N visited places.
    ///
    /// We cap at `Self.cap` newest-first; the live (Firestore)
    /// implementation handles the trim server-side after every
    /// `upsert` so the local snapshot never grows past the cap.
    /// Tests / previews can use the in-memory mock which mirrors
    /// the same trim policy.
    public protocol RecentPlacesRepository: Sendable {
        /// Streams recents (newest-first) for a user. Hot stream:
        /// emits the current snapshot immediately, then again on
        /// every change. Cancellation tears down the underlying
        /// listener.
        func observe(userID: String) -> AsyncStream<[RecentPlace]>

        /// Inserts the place (or refreshes its `lastUsedAt` if it's
        /// already there) and trims down to the newest `cap`.
        /// Best-effort by design: callers (`AddRecordViewModel.submit`)
        /// invoke this AFTER persisting the record, and a failure
        /// here doesn't bubble back to the user — the record is
        /// already saved. Any future successful submit recovers
        /// the recent list.
        func upsert(_ place: Place, userID: String, now: Date) async throws

        /// Removes a recent place by id. Surfaced for the eventual
        /// "Manage recents" UI; not used by the current AddRecord
        /// flow.
        func delete(id: UUID, userID: String) async throws
    }

    /// Maximum number of recent places we keep per user. Matches
    /// the spec: 5 newest. Picked because (a) most users have a
    /// short rotation of regular spots, (b) any longer list
    /// becomes a "history" feature that wants its own UI surface.
    public static let recentPlacesCap = 5
}

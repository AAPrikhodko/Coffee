import Foundation

/// When to bring up Apple's "Enjoying the app?" window (2026-12-24).
///
/// Asked right after a joyful moment, an award or a round number of cups,
/// and only of someone who has used the diary for a while. The window, its
/// text and the limit of three a year are Apple's: it may stay away, and
/// the app is never told. So a request counts as made when it is sent.
enum ReviewRequestPolicy {

    static let minimumCups = 10
    static let minimumAge: TimeInterval = 7 * 24 * 60 * 60
    static let pause: TimeInterval = 120 * 24 * 60 * 60

    /// - Parameter firstSavedAt: when the first cup was written down, not
    ///   when it was drunk: old cups can all be added on the first evening.
    static func shouldAsk(
        cups: Int,
        firstSavedAt: Date?,
        version: String?,
        last: ReviewRequestHistory?,
        now: Date
    ) -> Bool {
        guard let version, let firstSavedAt, cups >= minimumCups,
              now.timeIntervalSince(firstSavedAt) >= minimumAge else { return false }
        guard let last else { return true }
        return last.version != version && now.timeIntervalSince(last.askedAt) >= pause
    }

    /// The window never shows in TestFlight, and there is no App Store
    /// page for testers to rate on. Debug builds show both, for a look.
    static func isAvailable(channel: AppUpdateChannel) -> Bool {
        #if DEBUG
        true
        #else
        channel == .appStore
        #endif
    }
}

struct ReviewRequestHistory: Equatable, Codable {
    var version: String
    var askedAt: Date
}

/// Device-local, as Apple's own limit is.
struct ReviewRequestStore {
    static let key = "app.review.history"
    var defaults: UserDefaults = .standard

    func load() -> ReviewRequestHistory? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ReviewRequestHistory.self, from: $0) }
    }

    func save(_ history: ReviewRequestHistory) {
        defaults.set(try? JSONEncoder().encode(history), forKey: Self.key)
    }
}

import Foundation

/// What the developer announced in Remote Config about newer builds.
///
/// Builds are compared by build number alone ("1.0 (3)" is 3): it only
/// ever grows, across marketing versions too.
public struct AppUpdateAnnouncement: Equatable, Sendable {
    public var testFlightBuild: Int
    public var appStoreBuild: Int
    /// Older builds must update before going on. 0: nobody has to.
    public var requiredBuild: Int
    /// What is new, one line. Empty: the app's own general sentence.
    public var textEN: String
    public var textRU: String

    public init(
        testFlightBuild: Int = 0,
        appStoreBuild: Int = 0,
        requiredBuild: Int = 0,
        textEN: String = "",
        textRU: String = ""
    ) {
        self.testFlightBuild = testFlightBuild
        self.appStoreBuild = appStoreBuild
        self.requiredBuild = requiredBuild
        self.textEN = textEN
        self.textRU = textRU
    }
}

/// Where this copy of the app came from, so where its updates are.
public enum AppUpdateChannel: Equatable, Sendable {
    case testFlight
    case appStore
}

public struct AppUpdateOffer: Equatable, Sendable {
    public let build: Int
    public let isRequired: Bool
    /// `nil`: show the general sentence.
    public let text: String?
}

/// What this device has already been shown.
public struct AppUpdateHistory: Equatable, Sendable, Codable {
    public var build: Int
    public var timesShown: Int
    public var lastShownAt: Date

    public init(build: Int, timesShown: Int, lastShownAt: Date) {
        self.build = build
        self.timesShown = timesShown
        self.lastShownAt = lastShownAt
    }
}

public enum AppUpdatePolicy {

    /// Per build: once, and one reminder.
    public static let maxShown = 2
    public static let reminderDelay: TimeInterval = 3 * 24 * 60 * 60

    public static func offer(
        installedBuild: Int?,
        announcement: AppUpdateAnnouncement,
        channel: AppUpdateChannel,
        history: AppUpdateHistory?,
        languageCode: String?,
        now: Date
    ) -> AppUpdateOffer? {
        guard let installedBuild else { return nil }
        let available = switch channel {
        case .testFlight: announcement.testFlightBuild
        case .appStore: announcement.appStoreBuild
        }
        guard available > installedBuild else { return nil }

        // Only when the build on offer satisfies the requirement: a
        // mistyped number must not lock people out with nothing to install.
        let isRequired = installedBuild < announcement.requiredBuild
            && available >= announcement.requiredBuild

        if !isRequired, let history, history.build == available {
            guard history.timesShown < maxShown,
                  now.timeIntervalSince(history.lastShownAt) >= reminderDelay else { return nil }
        }

        let raw = languageCode == "ru" ? announcement.textRU : announcement.textEN
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateOffer(build: available, isRequired: isRequired, text: text.isEmpty ? nil : text)
    }
}

// MARK: - Boundaries

public protocol AppUpdateService: Sendable {
    /// The last announcement this device received. No network.
    func cached() -> AppUpdateAnnouncement
    /// Asks the server; falls back to `cached()` when that fails.
    func refresh() async -> AppUpdateAnnouncement
}

public protocol AppUpdateHistoryStore: Sendable {
    func load() -> AppUpdateHistory?
    func save(_ history: AppUpdateHistory)
}

/// Device-local, not per account: the app is updated once per device.
public final class UserDefaultsAppUpdateHistoryStore: AppUpdateHistoryStore, @unchecked Sendable {
    static let key = "app.update.history"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppUpdateHistory? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AppUpdateHistory.self, from: $0) }
    }

    public func save(_ history: AppUpdateHistory) {
        defaults.set(try? JSONEncoder().encode(history), forKey: Self.key)
    }
}

/// Announces a fixed value: previews and tests.
public struct AppUpdateServiceMock: AppUpdateService {
    private let announcement: AppUpdateAnnouncement

    public init(_ announcement: AppUpdateAnnouncement = .init()) {
        self.announcement = announcement
    }

    public func cached() -> AppUpdateAnnouncement { announcement }
    public func refresh() async -> AppUpdateAnnouncement { announcement }
}

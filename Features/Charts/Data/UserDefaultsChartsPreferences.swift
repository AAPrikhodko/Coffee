import Foundation
import os

/// Production-grade `ChartsPreferences` backed by `UserDefaults`.
///
/// One key, one JSON blob — the whole struct is encoded together so
/// settings can never desync (see `ChartsPreferenceState` for the
/// rationale). Encoding/decoding failures are non-fatal: the user
/// just falls back to defaults, which is annoying but not data-loss.
public final class UserDefaultsChartsPreferences: ChartsPreferences, @unchecked Sendable {

    private let userDefaults: UserDefaults
    private let key: String
    private let logger = Logger(subsystem: "com.geoloco.Coffee", category: "ChartsPreferences")

    /// - Parameters:
    ///   - userDefaults: The store to read/write from. Defaults to
    ///     `.standard` for the app, but the protocol is injectable
    ///     so previews / tests can hand in a private suite.
    ///   - key: The single key that holds the encoded blob. Centred
    ///     on a constant so we don't sprinkle string literals
    ///     across the codebase.
    public init(
        userDefaults: UserDefaults = .standard,
        key: String = "Coffee.charts.preferences.v1"
    ) {
        self.userDefaults = userDefaults
        self.key = key
    }

    public func loadAll() -> ChartsPreferenceState {
        guard let data = userDefaults.data(forKey: key) else { return .empty }
        do {
            return try JSONDecoder().decode(ChartsPreferenceState.self, from: data)
        } catch {
            logger.warning("Failed to decode ChartsPreferenceState: \(String(describing: error))")
            return .empty
        }
    }

    public func save(_ state: ChartsPreferenceState) {
        do {
            let data = try JSONEncoder().encode(state)
            userDefaults.set(data, forKey: key)
        } catch {
            logger.warning("Failed to encode ChartsPreferenceState: \(String(describing: error))")
        }
    }
}

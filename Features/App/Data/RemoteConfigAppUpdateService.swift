import FirebaseRemoteConfig
import Foundation

/// Reads the announcement from Firebase Remote Config. The parameters are
/// filled in by hand when a build reaches people, see
/// docs/app-update.md. A missing parameter reads as 0 or "": no update.
public struct RemoteConfigAppUpdateService: AppUpdateService {

    enum Key {
        static let testFlightBuild = "update_testflight_build"
        static let appStoreBuild = "update_appstore_build"
        static let requiredBuild = "update_required_build"
        static let textEN = "update_text_en"
        static let textRU = "update_text_ru"
    }

    /// Call after `FirebaseApp.configure()`.
    public init() {
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #else
        settings.minimumFetchInterval = 60 * 60
        #endif
        settings.fetchTimeout = 15
        RemoteConfig.remoteConfig().configSettings = settings
    }

    public func cached() -> AppUpdateAnnouncement {
        let config = RemoteConfig.remoteConfig()
        return AppUpdateAnnouncement(
            testFlightBuild: config[Key.testFlightBuild].numberValue.intValue,
            appStoreBuild: config[Key.appStoreBuild].numberValue.intValue,
            requiredBuild: config[Key.requiredBuild].numberValue.intValue,
            textEN: config[Key.textEN].stringValue,
            textRU: config[Key.textRU].stringValue
        )
    }

    public func refresh() async -> AppUpdateAnnouncement {
        // Offline or throttled: the last known values stand.
        _ = try? await RemoteConfig.remoteConfig().fetchAndActivate()
        return cached()
    }
}

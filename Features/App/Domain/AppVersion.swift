import Foundation

/// The installed version of the app, the way it is written everywhere:
/// "1.0 (3)", marketing version and build number.
public enum AppVersion {

    /// `nil` when the bundle has no version (some preview and test hosts).
    public static let current: String? = string(from: Bundle.main.infoDictionary)

    /// The build number alone: 3 in "1.0 (3)".
    public static let build: Int? = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String).flatMap(Int.init)

    /// For the screens that show the version.
    public static let display: String = current ?? "–"

    static func string(from info: [String: Any]?) -> String? {
        guard let short = info?["CFBundleShortVersionString"] as? String, !short.isEmpty,
              let build = info?["CFBundleVersion"] as? String, !build.isEmpty else { return nil }
        return "\(short) (\(build))"
    }
}

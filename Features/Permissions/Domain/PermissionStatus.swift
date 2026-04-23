import Foundation

/// Normalised permission status used across the app.
///
/// Both `CLAuthorizationStatus` and `UNAuthorizationStatus` map onto this
/// enum so feature code never has to reach for platform-specific values.
public enum PermissionStatus: Equatable, Sendable {
    /// The user has not been asked yet. Triggering the system dialog is safe.
    case notDetermined

    /// The user approved. For location this covers both `When in Use` and
    /// `Always`; for notifications this covers `.authorized` and
    /// `.provisional` (silent notifications).
    case granted

    /// The user denied. Once in this state iOS will not present the dialog
    /// again — we have to deep-link the user into the Settings app.
    case denied

    /// Platform-level restriction (e.g. parental controls). Behaves like
    /// `denied` for the flow: the CTA becomes "Open Settings".
    case restricted

    /// `true` when asking the system dialog would produce a response.
    public var canRequest: Bool {
        self == .notDetermined
    }

    /// `true` when the wizard should consider the step satisfied.
    public var isSatisfied: Bool {
        self == .granted
    }
}

import Foundation

extension Location {
    /// Errors thrown by `CurrentLocationProvider` implementations.
    ///
    /// We model permission and availability separately because the
    /// caller's UX branches differ:
    ///
    /// - `permissionDenied` → show a soft empty state and a "Settings"
    ///   button. The user has explicitly opted out and iOS will not
    ///   present the dialog again.
    /// - `locationUnavailable` → ask the user to retry; CoreLocation
    ///   couldn't get a fix (no GPS / Wi-Fi / cellular), but the
    ///   permission itself is intact.
    /// - `timedOut` → request did not resolve within the configured
    ///   deadline. Usually the same fix as `locationUnavailable`.
    public enum CurrentLocationError: Error, Equatable, Sendable {
        case permissionDenied
        case locationUnavailable
        case timedOut
        case underlying(message: String)
    }

    /// One-shot resolver for the user's current device coordinates.
    ///
    /// Phase 2 only needs a single fix per AddRecord session — we
    /// never run continuous location updates. The provider:
    /// 1. Checks (and if `notDetermined`, requests) `When in Use`
    ///    authorization.
    /// 2. Calls `CLLocationManager.requestLocation()`.
    /// 3. Returns the first acceptable fix or throws.
    ///
    /// Implementations must finish (or throw `.timedOut`) within a
    /// reasonable bound so the UI can show a deterministic loading
    /// state. The default deadline is up to the implementation —
    /// `LiveCurrentLocationProvider` uses 10s.
    public protocol CurrentLocationProvider: Sendable {
        /// Resolves the user's current coordinates. Triggers the
        /// authorization dialog only if `When in Use` has never been
        /// asked for; otherwise honours the existing decision.
        /// - Throws: `Location.CurrentLocationError`.
        func currentCoordinates() async throws -> Coordinates
    }
}

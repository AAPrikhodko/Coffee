import Foundation
import CoreLocation

/// Production `LocationPermissionService` backed by `CLLocationManager`.
///
/// CoreLocation uses a delegate to deliver authorization changes. We wrap
/// that callback-style API with `CheckedContinuation` so callers get a
/// clean async surface.
///
/// ### Why `@MainActor`
/// `CLLocationManager` documentation does not mandate the main thread,
/// but in practice the delegate callbacks are delivered on the queue the
/// manager was created on. Creating and using it on the main actor is
/// the simplest correctness guarantee and avoids "which thread did we
/// request on" ambiguity.
@MainActor
public final class LiveLocationPermissionService: NSObject, LocationPermissionService {

    private let manager: CLLocationManager
    private var pendingContinuation: CheckedContinuation<PermissionStatus, Never>?

    public override init() {
        self.manager = CLLocationManager()
        super.init()
        self.manager.delegate = self
    }

    // MARK: - LocationPermissionService

    public nonisolated func currentStatus() async -> PermissionStatus {
        await MainActor.run { Self.map(manager.authorizationStatus) }
    }

    public nonisolated func requestWhenInUse() async -> PermissionStatus {
        await withCheckedContinuation { [weak self] continuation in
            Task { @MainActor in
                guard let self else {
                    continuation.resume(returning: .denied)
                    return
                }
                self.requestWhenInUseOnMain(continuation: continuation)
            }
        }
    }

    private func requestWhenInUseOnMain(continuation: CheckedContinuation<PermissionStatus, Never>) {
        let status = Self.map(manager.authorizationStatus)
        // Already decided — return immediately. The system dialog will
        // not be shown again for denied/restricted, so asking again is
        // pointless here. Callers open Settings for those branches.
        guard status == .notDetermined else {
            continuation.resume(returning: status)
            return
        }
        // Only one in-flight request at a time. If a second call arrives
        // while we are still waiting, coalesce it onto the same result
        // by resolving the existing continuation with the current state.
        if let previous = pendingContinuation {
            previous.resume(returning: status)
        }
        pendingContinuation = continuation
        manager.requestWhenInUseAuthorization()
    }

    // MARK: - Mapping

    static func map(_ status: CLAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined:                     return .notDetermined
        case .authorizedWhenInUse, .authorizedAlways: return .granted
        case .denied:                            return .denied
        case .restricted:                        return .restricted
        @unknown default:                        return .denied
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension LiveLocationPermissionService: CLLocationManagerDelegate {

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Copy the raw value out before hopping — `CLLocationManager` is
        // not `Sendable` and we must not capture it across the actor hop.
        let rawStatus = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = Self.map(rawStatus)
            // `.notDetermined` is the dummy transition iOS delivers right
            // after the delegate is wired up. Ignore it.
            guard status != .notDetermined else { return }
            if let continuation = self.pendingContinuation {
                self.pendingContinuation = nil
                continuation.resume(returning: status)
            }
        }
    }
}

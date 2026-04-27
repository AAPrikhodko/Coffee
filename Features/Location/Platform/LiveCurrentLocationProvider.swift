import Foundation
import CoreLocation

extension Location {
    /// Production `CurrentLocationProvider` backed by `CLLocationManager`.
    ///
    /// Wraps two CoreLocation delegate callbacks (`didUpdateLocations`
    /// and `didFailWithError`) plus the authorization dialog into a
    /// single async call. One in-flight request at a time — concurrent
    /// callers are coalesced onto the same fix.
    ///
    /// ### Why `@MainActor`?
    /// `CLLocationManager` delivers callbacks on the queue it was
    /// created on. Pinning the manager to the main actor avoids any
    /// "which thread did the delegate fire on" ambiguity and matches
    /// the pattern used by `LiveLocationPermissionService`.
    ///
    /// ### Lifetime
    /// One instance lives in `ServiceContainer`. The `CLLocationManager`
    /// inside it is reused across calls — creating a new manager each
    /// time would defeat the iOS warm-up that gives us faster fixes
    /// on subsequent requests.
    @MainActor
    public final class LiveCurrentLocationProvider: NSObject, CurrentLocationProvider {

        // MARK: - Configuration

        /// Maximum staleness allowed for a cached fix before we treat
        /// `requestLocation` as "must produce a fresh value". 30s is
        /// the same window MapKit uses internally for `userLocation`.
        public let cacheMaxAge: TimeInterval

        /// Deadline for the whole request (request → first fix /
        /// failure). Stays small so the AddRecord UI can show a
        /// determinate spinner without users staring at it forever.
        public let requestTimeout: TimeInterval

        /// Permission service used to gate the request. We deliberately
        /// don't call `CLLocationManager.requestWhenInUseAuthorization`
        /// directly so the same permission-status state machine is
        /// shared with the onboarding wizard.
        private let permissionService: LocationPermissionService

        // MARK: - State

        private let manager: CLLocationManager
        /// Pending continuation for the in-flight request. We allow
        /// only one at a time; concurrent callers are coalesced via
        /// `pendingContinuations`.
        private var pendingContinuations: [CheckedContinuation<Coordinates, Error>] = []
        private var requestTimeoutTask: Task<Void, Never>?

        // MARK: - Init

        public init(
            permissionService: LocationPermissionService,
            cacheMaxAge: TimeInterval = 30,
            requestTimeout: TimeInterval = 10
        ) {
            self.permissionService = permissionService
            self.cacheMaxAge = cacheMaxAge
            self.requestTimeout = requestTimeout
            self.manager = CLLocationManager()
            super.init()
            self.manager.delegate = self
            self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        }

        // MARK: - CurrentLocationProvider

        public nonisolated func currentCoordinates() async throws -> Coordinates {
            // Authorization gate first — we want a deterministic
            // `permissionDenied` over CoreLocation's opaque
            // "kCLErrorDenied" path.
            let status = await permissionService.currentStatus()
            switch status {
            case .denied, .restricted:
                throw CurrentLocationError.permissionDenied
            case .notDetermined:
                let resolved = await permissionService.requestWhenInUse()
                guard resolved == .granted else {
                    throw CurrentLocationError.permissionDenied
                }
            case .granted:
                break
            }

            return try await withCheckedThrowingContinuation { continuation in
                Task { @MainActor [weak self] in
                    guard let self else {
                        continuation.resume(throwing: CurrentLocationError.locationUnavailable)
                        return
                    }
                    self.startRequestOnMain(continuation: continuation)
                }
            }
        }

        // MARK: - Main-actor request

        private func startRequestOnMain(continuation: CheckedContinuation<Coordinates, Error>) {
            // Reuse a recent fix if we already have one. `CLLocationManager.location`
            // surfaces the latest cached value; a fresh-enough fix
            // saves us a roundtrip and keeps "Locate me" snappy when
            // the user toggles back into the screen.
            if let cached = manager.location, isFreshEnough(cached) {
                continuation.resume(returning: Coordinates(cached))
                return
            }

            pendingContinuations.append(continuation)
            // Only one in-flight request — if a previous one is
            // already pending, reuse it.
            guard pendingContinuations.count == 1 else { return }

            manager.requestLocation()

            requestTimeoutTask?.cancel()
            requestTimeoutTask = Task { @MainActor [weak self, requestTimeout] in
                try? await Task.sleep(nanoseconds: UInt64(requestTimeout * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                self.failPending(with: .timedOut)
            }
        }

        private func isFreshEnough(_ location: CLLocation) -> Bool {
            -location.timestamp.timeIntervalSinceNow < cacheMaxAge && location.horizontalAccuracy >= 0
        }

        // MARK: - Continuation plumbing

        fileprivate func resolvePending(with coordinate: Coordinates) {
            requestTimeoutTask?.cancel()
            requestTimeoutTask = nil
            let pending = pendingContinuations
            pendingContinuations = []
            for continuation in pending {
                continuation.resume(returning: coordinate)
            }
        }

        fileprivate func failPending(with error: CurrentLocationError) {
            requestTimeoutTask?.cancel()
            requestTimeoutTask = nil
            let pending = pendingContinuations
            pendingContinuations = []
            for continuation in pending {
                continuation.resume(throwing: error)
            }
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension Location.LiveCurrentLocationProvider: CLLocationManagerDelegate {

    public nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        // Filter out the bogus first fix some devices deliver before
        // the real GPS lock — negative `horizontalAccuracy` signals
        // an invalid sample.
        let valid = locations
            .filter { $0.horizontalAccuracy >= 0 }
            .last
        guard let location = valid else { return }
        let coordinate = Location.Coordinates(location)
        Task { @MainActor [weak self] in
            self?.resolvePending(with: coordinate)
        }
    }

    public nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        let mapped = Self.mapError(error)
        Task { @MainActor [weak self] in
            self?.failPending(with: mapped)
        }
    }

    nonisolated static func mapError(_ error: Error) -> Location.CurrentLocationError {
        let nsError = error as NSError
        if nsError.domain == kCLErrorDomain {
            switch CLError.Code(rawValue: nsError.code) {
            case .denied:                  return .permissionDenied
            case .locationUnknown:         return .locationUnavailable
            case .network:                 return .locationUnavailable
            default:                       break
            }
        }
        return .underlying(message: nsError.localizedDescription)
    }
}

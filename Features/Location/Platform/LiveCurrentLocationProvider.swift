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

        /// Maximum staleness allowed for a cached fix before we ask
        /// CoreLocation for a fresh one. A minute is still the same
        /// café, and skipping the radio makes the AddRecord place
        /// appear instantly on a quick reopen.
        public let cacheMaxAge: TimeInterval

        /// First fix at or below this accuracy wins. `requestLocation()`
        /// instead waits for the best fix it can get, which took several
        /// seconds on device and left AddRecord step 2 looking unfilled.
        /// 100 m is plenty for reverse geocoding plus a 30 m POI snap
        /// that only applies when the fix is that good anyway.
        public let acceptableAccuracy: CLLocationAccuracy = 100

        /// Best fix seen during the current request — used instead of a
        /// timeout error when nothing reaches `acceptableAccuracy`.
        private var bestFixSoFar: CLLocation?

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

        /// One slot per in-flight `currentCoordinates()` call. Each
        /// caller gets a unique `id` so cancellation (`onCancel` of
        /// `withTaskCancellationHandler`) can target *exactly that*
        /// continuation without affecting other callers that have
        /// since coalesced onto the same CL request.
        ///
        /// Why we needed this (post-C96 fix):
        ///
        /// Before, this was `[CheckedContinuation]`. If the user
        /// dismissed AddRecord while a fix was still pending, the
        /// continuation leaked into the queue. A subsequent open
        /// within `requestTimeout` would coalesce onto the same
        /// in-flight request, and when the original timeout fired
        /// it called `failPending(.timedOut)` — failing **both** the
        /// dead caller and the brand-new one. Symptom: AddRecord
        /// step 2 showing no address, save button disabled, and the
        /// user unable to spot the pattern (depended on dismiss-
        /// reopen timing).
        ///
        /// With per-id tracking + cancellation propagation we drop
        /// the dead caller out of the queue (and cancel the timeout
        /// if it was alone) before the new request even runs, so
        /// each open gets a clean 10-second window.
        private struct Pending {
            let id: UUID
            let continuation: CheckedContinuation<Coordinates, Error>
        }
        private var pendingContinuations: [Pending] = []

        /// IDs of callers whose Task was cancelled *before* their
        /// continuation reached `startRequestOnMain` (the MainActor
        /// hop is asynchronous, so an instantly-cancelled call can
        /// run `onCancel` first). `startRequestOnMain` short-circuits
        /// any id present here and resumes with `CancellationError`.
        private var cancelledIDs: Set<UUID> = []

        private var requestTimeoutTask: Task<Void, Never>?

        // MARK: - Init

        public init(
            permissionService: LocationPermissionService,
            cacheMaxAge: TimeInterval = 60,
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

            // Per-call id propagated to `startRequestOnMain` and
            // `cancelPending` so this exact caller can be evicted
            // from the queue when its parent Task is cancelled —
            // without poisoning unrelated coalesced callers.
            let callID = UUID()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    Task { @MainActor [weak self] in
                        guard let self else {
                            continuation.resume(throwing: CurrentLocationError.locationUnavailable)
                            return
                        }
                        self.startRequestOnMain(id: callID, continuation: continuation)
                    }
                }
            } onCancel: {
                // The cancel handler is `nonisolated`; hop to the
                // main actor to mutate `pendingContinuations` /
                // `cancelledIDs` safely. `onCancel` may race with
                // `startRequestOnMain`; both paths use `cancelledIDs`
                // as a rendez-vous to ensure exactly-one resumption.
                Task { @MainActor [weak self] in
                    self?.cancelPending(id: callID)
                }
            }
        }

        // MARK: - Main-actor request

        private func startRequestOnMain(
            id: UUID,
            continuation: CheckedContinuation<Coordinates, Error>
        ) {
            // Race: if `onCancel` ran first (cancellation arrived
            // before the MainActor hop completed), abort immediately.
            if cancelledIDs.remove(id) != nil {
                continuation.resume(throwing: CancellationError())
                return
            }

            // Reuse a recent fix if we already have one. `CLLocationManager.location`
            // surfaces the latest cached value; a fresh-enough fix
            // saves us a roundtrip and keeps "Locate me" snappy when
            // the user toggles back into the screen.
            if let cached = manager.location, isFreshEnough(cached) {
                continuation.resume(returning: Coordinates(cached))
                return
            }

            pendingContinuations.append(Pending(id: id, continuation: continuation))
            // Only one in-flight request — if a previous one is
            // already pending, reuse it.
            guard pendingContinuations.count == 1 else { return }

            bestFixSoFar = nil
            manager.startUpdatingLocation()

            requestTimeoutTask?.cancel()
            requestTimeoutTask = Task { @MainActor [weak self, requestTimeout] in
                try? await Task.sleep(nanoseconds: UInt64(requestTimeout * 1_000_000_000))
                guard let self, !Task.isCancelled else { return }
                if let best = self.bestFixSoFar {
                    self.resolvePending(with: Coordinates(best))
                } else {
                    self.failPending(with: .timedOut)
                }
            }
        }

        /// Removes `id`'s pending continuation (if registered) and
        /// resumes it with `CancellationError`. Cleans up the
        /// timeout task when the queue empties — without this the
        /// abandoned timeout would fire later and `failPending` any
        /// freshly-arrived caller with a stale `.timedOut`.
        ///
        /// If the cancellation arrived before the registration race,
        /// remember the id; `startRequestOnMain` consults this set
        /// and short-circuits.
        private func cancelPending(id: UUID) {
            if let idx = pendingContinuations.firstIndex(where: { $0.id == id }) {
                let pending = pendingContinuations.remove(at: idx)
                pending.continuation.resume(throwing: CancellationError())
            } else {
                cancelledIDs.insert(id)
            }
            if pendingContinuations.isEmpty {
                requestTimeoutTask?.cancel()
                requestTimeoutTask = nil
                stopUpdating()
            }
        }

        private func isFreshEnough(_ location: CLLocation) -> Bool {
            -location.timestamp.timeIntervalSinceNow < cacheMaxAge && location.horizontalAccuracy >= 0
        }

        // MARK: - Continuation plumbing

        /// Called for every fix while a request is open.
        fileprivate func consider(_ location: CLLocation) {
            guard !pendingContinuations.isEmpty, isFreshEnough(location) else { return }
            if location.horizontalAccuracy <= acceptableAccuracy {
                resolvePending(with: Coordinates(location))
                return
            }
            if bestFixSoFar.map({ location.horizontalAccuracy < $0.horizontalAccuracy }) ?? true {
                bestFixSoFar = location
            }
        }

        private func stopUpdating() {
            manager.stopUpdatingLocation()
            bestFixSoFar = nil
        }

        fileprivate func resolvePending(with coordinate: Coordinates) {
            requestTimeoutTask?.cancel()
            requestTimeoutTask = nil
            stopUpdating()
            let pending = pendingContinuations
            pendingContinuations = []
            for entry in pending {
                entry.continuation.resume(returning: coordinate)
            }
        }

        fileprivate func failPending(with error: CurrentLocationError) {
            requestTimeoutTask?.cancel()
            requestTimeoutTask = nil
            stopUpdating()
            let pending = pendingContinuations
            pendingContinuations = []
            for entry in pending {
                entry.continuation.resume(throwing: error)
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
        let valid = locations.filter { $0.horizontalAccuracy >= 0 }
        guard !valid.isEmpty else { return }
        Task { @MainActor [weak self] in
            for location in valid { self?.consider(location) }
        }
    }

    public nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        // While updating, `locationUnknown` only means "no fix yet,
        // still trying" — the timeout decides when to give up.
        let nsError = error as NSError
        if nsError.domain == kCLErrorDomain, nsError.code == CLError.Code.locationUnknown.rawValue {
            return
        }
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

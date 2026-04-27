import Foundation

extension Location {
    /// Scriptable `CurrentLocationProvider` for previews and tests.
    ///
    /// Configuration knobs mirror `GeocodingServiceMock`:
    /// - `result` — closure returning the canned `Coordinates`.
    ///   Default fixture is the London cafe scene we use elsewhere.
    /// - `failure` — when non-nil, every call throws this error
    ///   instead of resolving. Lets tests exercise permission-denied,
    ///   timeout, and unavailable branches.
    /// - `delay` — synthetic latency so views can be screenshotted in
    ///   the loading state. Defaults to zero.
    public struct CurrentLocationProviderMock: CurrentLocationProvider {

        public typealias Resolver = @Sendable () -> Coordinates

        public var result: Resolver
        public var failure: CurrentLocationError?
        public var delay: TimeInterval
        public let recorder: CallRecorder

        public init(
            result: @escaping Resolver = { Coordinates(latitude: 51.5125, longitude: -0.1240) },
            failure: CurrentLocationError? = nil,
            delay: TimeInterval = 0
        ) {
            self.result = result
            self.failure = failure
            self.delay = delay
            self.recorder = CallRecorder()
        }

        public func currentCoordinates() async throws -> Coordinates {
            recorder.record()
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if let failure { throw failure }
            return result()
        }

        /// Records the number of `currentCoordinates` invocations so
        /// tests can assert that View Model state transitions (e.g.
        /// "tap Locate Me twice produces two requests") are honoured.
        public final class CallRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _count: Int = 0

            public var count: Int {
                lock.lock(); defer { lock.unlock() }
                return _count
            }

            func record() {
                lock.lock(); defer { lock.unlock() }
                _count += 1
            }
        }
    }
}

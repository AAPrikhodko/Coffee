import Foundation
import CoreLocation
import Contacts // for `CNPostalAddressFormatter` used in fallback address rendering

extension Location {
    /// Production `GeocodingService` backed by Apple's `CLGeocoder`.
    ///
    /// `CLGeocoder` is throttled by Apple — frequent or rapid requests
    /// trigger `kCLErrorNetwork` followed by quiet rejection. We rely
    /// on call-site debouncing (the AddRecord drag-to-pin flow waits
    /// until the user lifts their finger before geocoding) rather than
    /// implementing a queue here.
    ///
    /// We also race every request against a hard timeout (default 6s).
    /// In the simulator and on flaky networks `CLGeocoder` can hang
    /// indefinitely without throwing; the timeout converts a silent
    /// hang into an explicit `.networkUnavailable`, so the UI can
    /// show a retry instead of an eternal "Loading address…".
    public struct LiveGeocodingService: GeocodingService {

        /// How long we wait for `CLGeocoder` to reply before giving
        /// up. 6s matches typical app-level "felt unresponsive"
        /// thresholds and is comfortably above the ~1–2s a healthy
        /// Apple geocode usually takes.
        public static let defaultTimeout: Duration = .seconds(6)

        private let timeout: Duration

        public init(timeout: Duration = LiveGeocodingService.defaultTimeout) {
            self.timeout = timeout
        }

        public func reverseGeocode(
            coordinates: Coordinates,
            locale: Locale
        ) async throws -> GeocodedAddress {
            let geocoder = CLGeocoder()
            let timeout = self.timeout
            let placemarks: [CLPlacemark]
            do {
                placemarks = try await withThrowingTaskGroup(
                    of: [CLPlacemark].self
                ) { group in
                    group.addTask {
                        try await geocoder.reverseGeocodeLocation(
                            coordinates.clLocation,
                            preferredLocale: locale
                        )
                    }
                    group.addTask {
                        try await Task.sleep(for: timeout)
                        // Best-effort cancel of the in-flight CLGeocoder
                        // request — it's a fire-and-forget hint, the
                        // network call may still finish a few moments
                        // later. Doesn't matter: we've already
                        // committed to the timeout outcome.
                        geocoder.cancelGeocode()
                        throw GeocodingError.networkUnavailable
                    }
                    guard let first = try await group.next() else {
                        throw GeocodingError.networkUnavailable
                    }
                    group.cancelAll()
                    return first
                }
            } catch let error as GeocodingError {
                throw error
            } catch {
                throw Self.mapError(error)
            }

            guard let placemark = placemarks.first else {
                throw GeocodingError.noResults
            }
            return Self.mapPlacemark(placemark)
        }

        // MARK: - Mapping

        static func mapPlacemark(_ placemark: CLPlacemark) -> GeocodedAddress {
            // CLPlacemark has many fields with overlapping semantics;
            // we pick a deterministic subset and let the formatter
            // build the display string. Falling back through
            // `name` → assembled "thoroughfare, locality, country"
            // ensures we never return an empty `formattedAddress`.
            let formatted = formattedAddress(for: placemark)
            return GeocodedAddress(
                formattedAddress: formatted,
                cityName: placemark.locality,
                district: placemark.subLocality,
                countryCode: placemark.isoCountryCode,
                countryName: placemark.country,
                pointOfInterestName: placemark.areasOfInterest?.first
            )
        }

        private static func formattedAddress(for placemark: CLPlacemark) -> String {
            // Prefer the OS-built postal address line — it handles
            // locale-specific ordering (street-first vs city-first).
            if let postal = placemark.postalAddress {
                let formatter = CNPostalAddressFormatter()
                formatter.style = .mailingAddress
                let formatted = formatter.string(from: postal)
                let single = formatted.replacingOccurrences(of: "\n", with: ", ")
                if !single.isEmpty { return single }
            }
            // Fallback: hand-assemble from individual fields.
            let parts = [placemark.name, placemark.locality, placemark.country]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            if !parts.isEmpty {
                return parts.joined(separator: ", ")
            }
            // Last resort: use coordinates so the result is at least
            // identifying.
            let coord = placemark.location?.coordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0)
            return String(format: "%.4f, %.4f", coord.latitude, coord.longitude)
        }

        static func mapError(_ error: Error) -> GeocodingError {
            let nsError = error as NSError
            if nsError.domain == kCLErrorDomain {
                switch CLError.Code(rawValue: nsError.code) {
                case .network: return .networkUnavailable
                case .geocodeFoundNoResult, .geocodeFoundPartialResult: return .noResults
                case .geocodeCanceled: return .unknown(message: "cancelled")
                default: break
                }
            }
            // CLGeocoder doesn't expose a dedicated rate-limit code;
            // it surfaces as a generic kCLErrorNetwork repeatedly.
            // Without a clean signal we map everything else to
            // `.unknown` and keep the message for diagnostics.
            return .unknown(message: nsError.localizedDescription)
        }
    }
}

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
    public struct LiveGeocodingService: GeocodingService {

        public init() {}

        public func reverseGeocode(
            coordinates: Coordinates,
            locale: Locale
        ) async throws -> GeocodedAddress {
            let geocoder = CLGeocoder()
            let placemarks: [CLPlacemark]
            do {
                placemarks = try await geocoder.reverseGeocodeLocation(
                    coordinates.clLocation,
                    preferredLocale: locale
                )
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

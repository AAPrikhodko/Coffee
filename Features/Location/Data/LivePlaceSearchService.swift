import Foundation
import MapKit
import Contacts // for CNPostalAddressFormatter — same as LiveGeocodingService

extension Location {
    /// Production `PlaceSearchService` backed by `MKLocalSearch`.
    ///
    /// `MKLocalSearch` is a one-shot natural-language POI / address
    /// search. Each call hits Apple's geocoding service so we
    /// pre-trim and gate on a minimum query length to avoid burning
    /// requests on partial input.
    public struct LivePlaceSearchService: PlaceSearchService {

        /// Minimum trimmed query length before we send to MapKit.
        /// Two characters covers the common abbreviation patterns
        /// (`"NY"`, `"SF"`) without spamming on a single keystroke.
        public let minQueryLength: Int

        public init(minQueryLength: Int = 2) {
            self.minQueryLength = minQueryLength
        }

        public func search(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchResult] {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= minQueryLength else {
                throw PlaceSearchError.queryTooShort
            }

            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = trimmed
            // Cap the results at `limit`. MapKit ignores anything
            // outside the documented `1...30` range.
            request.resultTypes = [.pointOfInterest, .address]
            if let region {
                // ~ 50km half-side so the bias is wide enough to
                // include nearby cities but tight enough to actually
                // bias the ordering. Apple's docs explicitly recommend
                // setting a region on every request.
                request.region = MKCoordinateRegion(
                    center: region.clCoordinate,
                    latitudinalMeters: 50_000,
                    longitudinalMeters: 50_000
                )
            }

            let search = MKLocalSearch(request: request)
            let response: MKLocalSearch.Response
            do {
                response = try await search.start()
            } catch {
                throw Self.mapError(error)
            }

            return Array(response.mapItems.prefix(limit))
                .map { Self.mapItem($0) }
        }

        // MARK: - Mapping

        static func mapItem(_ item: MKMapItem) -> PlaceSearchResult {
            let placemark = item.placemark
            let formatted = formattedAddress(for: placemark) ?? item.name ?? ""
            // POI search gives us `item.name` ("Starbucks Reserve");
            // pure-address results have nil `name` and we fall back
            // to the first line of the formatted address so the
            // primary row text is never empty.
            let title: String = {
                if let name = item.name, !name.isEmpty { return name }
                return formatted.split(separator: ",", maxSplits: 1).first.map(String.init) ?? formatted
            }()
            return PlaceSearchResult(
                title: title,
                subtitle: formatted,
                coordinates: Coordinates(placemark.coordinate),
                cityName: placemark.locality,
                countryCode: placemark.isoCountryCode,
                countryName: placemark.country
            )
        }

        private static func formattedAddress(for placemark: CLPlacemark) -> String? {
            if let postal = placemark.postalAddress {
                let formatter = CNPostalAddressFormatter()
                formatter.style = .mailingAddress
                let formatted = formatter.string(from: postal)
                let single = formatted.replacingOccurrences(of: "\n", with: ", ")
                if !single.isEmpty { return single }
            }
            let parts = [placemark.thoroughfare, placemark.locality, placemark.country]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }

        static func mapError(_ error: Error) -> PlaceSearchError {
            let nsError = error as NSError
            if nsError.domain == MKError.errorDomain {
                switch MKError.Code(rawValue: UInt(nsError.code)) {
                case .serverFailure, .loadingThrottled:
                    return .rateLimited
                case .placemarkNotFound:
                    // Empty result set is not an error in our model —
                    // callers see `[]`. We only land in this branch
                    // for fatal lookup failures.
                    return .unknown(message: "placemarkNotFound")
                default:
                    break
                }
            }
            if nsError.domain == NSURLErrorDomain {
                return .networkUnavailable
            }
            return .unknown(message: nsError.localizedDescription)
        }
    }
}

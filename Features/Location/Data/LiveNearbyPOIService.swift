import Foundation
import MapKit
import Contacts

extension Location {
    /// Production `NearbyPOIService` backed by
    /// `MKLocalPointsOfInterestRequest` — Apple's first-class API
    /// for "show me cafes around this region".
    ///
    /// Why not `MKLocalSearch.Request(naturalLanguageQuery: "coffee")`?
    /// The natural-language path is heavily user-input-driven —
    /// returns mixed POI + address results, behaves unpredictably
    /// across locales, and ignores the region bias for global
    /// keywords. The points-of-interest request is purpose-built:
    /// region is mandatory, the filter is structured, and results
    /// are guaranteed to be POIs (no street-name noise).
    public struct LiveNearbyPOIService: NearbyPOIService {

        public init() {}

        public func search(
            in region: BoundingBox,
            locale: Locale,
            limit: Int
        ) async throws -> [NearbyPOI] {
            let mkRegion = MKCoordinateRegion(
                center: region.center.clCoordinate,
                latitudinalMeters: region.spanMeters * 2,
                longitudinalMeters: region.spanMeters * 2
            )

            let filter = MKPointOfInterestFilter(including: [.cafe, .bakery])
            let request = MKLocalPointsOfInterestRequest(coordinateRegion: mkRegion)
            request.pointOfInterestFilter = filter

            let search = MKLocalSearch(request: request)
            let response: MKLocalSearch.Response
            do {
                response = try await search.start()
            } catch {
                throw Self.mapError(error)
            }

            return response.mapItems
                .prefix(limit)
                .compactMap { item in
                    guard let name = item.name, !name.isEmpty else { return nil }
                    let placemark = item.placemark
                    let address = Self.formattedAddress(for: placemark) ?? name
                    return NearbyPOI(
                        name: name,
                        category: Self.category(for: item),
                        coordinates: Coordinates(placemark.coordinate),
                        address: address,
                        cityName: placemark.locality,
                        countryCode: placemark.isoCountryCode,
                        mapItemID: item.identifier?.rawValue
                    )
                }
        }

        // MARK: - Mapping

        private static func category(for item: MKMapItem) -> NearbyPOI.Category {
            // `pointOfInterestCategory` is iOS 13+. Bakery and cafe
            // are the only filters we set; anything else lands as
            // `.other` (defensive — the request shouldn't return
            // unrelated categories, but if Apple expands the filter
            // semantics we don't want to crash).
            switch item.pointOfInterestCategory {
            case .some(.cafe): return .cafe
            case .some(.bakery): return .bakery
            default: return .other
            }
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

        static func mapError(_ error: Error) -> NearbyPOIError {
            let nsError = error as NSError
            if nsError.domain == MKError.errorDomain {
                switch MKError.Code(rawValue: UInt(nsError.code)) {
                case .serverFailure, .loadingThrottled:
                    return .rateLimited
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

import Foundation
import MapKit
import Contacts // for CNPostalAddressFormatter — same as LiveGeocodingService

extension Location {
    /// Production `PlaceSearchService` backed by MapKit's two-step
    /// search pattern.
    ///
    /// Step 1 — `searchSuggestions` uses `MKLocalSearchCompleter`:
    /// dirt-cheap incremental autosuggest, region-biased, returns
    /// just titles/subtitles. Apple's recommended call shape for
    /// search-as-you-type UI (Maps, Yelp, Foursquare all use this).
    ///
    /// Step 2 — `resolve` runs a single `MKLocalSearch.start()`
    /// against the picked completion, paying the geocoding hop only
    /// for the row the user actually tapped. Saves API quota by an
    /// order of magnitude versus resolving every suggestion eagerly.
    ///
    /// The completer is stateful (long-lived delegate-based), so the
    /// service holds one per instance behind a main-actor coordinator.
    /// Per-call tasks set the query fragment, await the next
    /// `completerDidUpdateResults` callback, and read `results`.
    /// Concurrent callers serialize on the coordinator's actor.
    @MainActor
    public final class LiveSearchCompleterService: PlaceSearchService {

        /// Minimum trimmed query length before we hit the completer.
        public let minQueryLength: Int

        private let coordinator = SearchCompleterCoordinator()

        public init(minQueryLength: Int = 2) {
            self.minQueryLength = minQueryLength
        }

        public func searchSuggestions(
            query: String,
            region: Coordinates?,
            locale: Locale,
            limit: Int
        ) async throws -> [PlaceSearchSuggestion] {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= minQueryLength else {
                throw PlaceSearchError.queryTooShort
            }

            let completions = try await coordinator.fetchCompletions(
                queryFragment: trimmed,
                region: region.map { Self.bias(around: $0) }
            )

            // Prefix the completer's results to the caller's
            // requested limit. The completer itself doesn't take a
            // limit parameter — it returns whatever it has.
            return completions.prefix(limit).map { completion in
                let id = UUID()
                coordinator.cache(completion: completion, for: id)
                return PlaceSearchSuggestion(
                    id: id,
                    title: completion.title,
                    subtitle: completion.subtitle,
                    resolveToken: id.uuidString
                )
            }
        }

        public func resolve(
            suggestion: PlaceSearchSuggestion,
            locale: Locale
        ) async throws -> PlaceSearchResult {
            // Look the original `MKLocalSearchCompletion` up in the
            // coordinator's cache. If it's gone (e.g. the service
            // was torn down between suggestion and tap), fall back
            // to a natural-language query built from title +
            // subtitle so the user still gets a result.
            let cached = await coordinator.consumeCompletion(forToken: suggestion.resolveToken)
            let request: MKLocalSearch.Request
            if let cached {
                request = MKLocalSearch.Request(completion: cached)
            } else {
                let query = [suggestion.title, suggestion.subtitle]
                    .filter { !$0.isEmpty }
                    .joined(separator: ", ")
                guard !query.isEmpty else { throw PlaceSearchError.resolveFailed }
                request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
            }

            let search = MKLocalSearch(request: request)
            let response: MKLocalSearch.Response
            do {
                response = try await search.start()
            } catch {
                throw Self.mapError(error)
            }
            guard let item = response.mapItems.first else {
                throw PlaceSearchError.resolveFailed
            }
            return Self.mapItem(item, fallbackTitle: suggestion.title)
        }

        // MARK: - Mapping helpers (shared with C28 search shape)

        private static func bias(around region: Coordinates) -> MKCoordinateRegion {
            // ~50km half-side — wide enough to cover a metropolitan
            // area, tight enough that the completer actually
            // ranks-bias by it (Apple ignores wider hints).
            MKCoordinateRegion(
                center: region.clCoordinate,
                latitudinalMeters: 50_000,
                longitudinalMeters: 50_000
            )
        }

        static func mapItem(_ item: MKMapItem, fallbackTitle: String) -> PlaceSearchResult {
            let placemark = item.placemark
            let formatted = formattedAddress(for: placemark) ?? item.name ?? fallbackTitle
            let title: String = {
                if let name = item.name, !name.isEmpty { return name }
                if !fallbackTitle.isEmpty { return fallbackTitle }
                return formatted.split(separator: ",", maxSplits: 1).first.map(String.init) ?? formatted
            }()
            return PlaceSearchResult(
                title: title,
                subtitle: formatted,
                coordinates: Coordinates(placemark.coordinate),
                cityName: placemark.locality,
                countryCode: placemark.isoCountryCode,
                countryName: placemark.country,
                mapItemID: item.identifier?.rawValue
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
                    return .resolveFailed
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

// MARK: - Coordinator

/// Main-actor wrapper around `MKLocalSearchCompleter` that turns its
/// delegate-driven callback shape into an async one-shot.
///
/// Why an actor isn't a perfect fit here: `MKLocalSearchCompleter`
/// must be touched on the main thread (its delegate callbacks fire
/// there), and Swift actors don't pin their isolation to the main
/// queue. Wrapping in `@MainActor` instead gets us the same
/// "one-call-at-a-time" guarantee with the right thread.
@MainActor
private final class SearchCompleterCoordinator: NSObject, MKLocalSearchCompleterDelegate {

    private let completer = MKLocalSearchCompleter()
    /// Continuation for the in-flight `fetchCompletions` call. Only
    /// one is active at a time — `LiveSearchCompleterService`
    /// callers are expected to be debounced upstream so concurrent
    /// requests are rare.
    private var inflight: CheckedContinuation<[MKLocalSearchCompletion], Error>?
    /// Token-keyed cache so `resolve(suggestion:)` can look the
    /// original `MKLocalSearchCompletion` back up. Not bounded by
    /// design — entries are removed when consumed (`consumeCompletion`).
    /// The picker dismisses on tap, so a single suggestion list
    /// produces at most a few hundred ephemeral entries; the host
    /// throws the service away on deinit.
    private var completionCache: [String: MKLocalSearchCompletion] = [:]

    override init() {
        super.init()
        completer.resultTypes = [.pointOfInterest, .address]
        completer.delegate = self
    }

    func fetchCompletions(
        queryFragment: String,
        region: MKCoordinateRegion?
    ) async throws -> [MKLocalSearchCompletion] {
        // Cancel any prior in-flight request — the upstream caller
        // (the search VM) is supposed to debounce, but defense-in-
        // depth: if a stale call arrives, it doesn't hang forever.
        if let prior = inflight {
            inflight = nil
            prior.resume(returning: [])
        }
        if let region {
            completer.region = region
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.inflight = continuation
            self.completer.queryFragment = queryFragment
        }
    }

    func cache(completion: MKLocalSearchCompletion, for token: UUID) {
        completionCache[token.uuidString] = completion
    }

    func consumeCompletion(forToken token: String) -> MKLocalSearchCompletion? {
        completionCache.removeValue(forKey: token)
    }

    // MARK: - MKLocalSearchCompleterDelegate

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // Hop back to the main actor so we can resume the
        // continuation safely. Capture the results synchronously
        // here so we don't race a subsequent update.
        let snapshot = completer.results
        Task { @MainActor in
            self.complete(with: .success(snapshot))
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            let mapped = Location.LiveSearchCompleterService.mapError(error)
            self.complete(with: .failure(mapped))
        }
    }

    private func complete(with result: Result<[MKLocalSearchCompletion], Error>) {
        guard let continuation = inflight else { return }
        inflight = nil
        continuation.resume(with: result)
    }
}

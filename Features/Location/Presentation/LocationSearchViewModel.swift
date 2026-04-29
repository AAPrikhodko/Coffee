import Foundation
import Observation

/// Drives the place-search screen pushed from the detailed map.
///
/// Two-step state machine, one for each leg of the production search
/// shape:
///
/// 1. **Suggestions** — `query` changes (debounced 250ms) trigger
///    `runSuggestions()` which calls
///    `PlaceSearchService.searchSuggestions(...)`. While in flight,
///    `isSearching` is `true`. Empty state below `minQueryLength` is
///    silent — no error surfaced.
/// 2. **Resolve** — when the user taps a row, `select(_:)` triggers
///    `runResolve(_:)` which calls
///    `PlaceSearchService.resolve(suggestion:)` and stores the result
///    in `pickedResult`. `isResolving` drives a per-row spinner so
///    the rest of the list stays interactive (the user can change
///    their mind mid-resolve and tap a different row).
///
/// Recent places are passed in once via `init` and rendered when
/// `query` is empty so the user has zero-keystroke quick-pick of
/// their last 5 logged places. Tapping a recent surfaces the same
/// `pickedResult` path the search flow uses.
@MainActor
@Observable
public final class LocationSearchViewModel {

    // MARK: - Dependencies

    private let searchService: Location.PlaceSearchService
    private let regionProvider: @MainActor () -> Location.Coordinates?
    private let locale: Locale
    private let resultLimit: Int
    private let debounce: Duration

    // MARK: - Public observable state

    public var query: String = "" {
        didSet {
            // Reset error on every keystroke — keeps the UI quiet
            // while the user is actively editing.
            error = nil
            scheduleSuggestions()
        }
    }

    /// Suggestion rows surfaced by the completer. Cleared while
    /// `query` is below `minQueryLength`, so the View renders the
    /// recents section instead.
    public private(set) var suggestions: [Location.PlaceSearchSuggestion] = []

    /// Recent places, set at init time and updated only via
    /// `applyRecentPlaces(_:)`. The View renders this section when
    /// `query` is empty.
    public private(set) var recentPlaces: [Location.RecentPlace] = []

    public private(set) var isSearching: Bool = false

    /// `id` of the suggestion currently being resolved. Drives a
    /// per-row spinner; stays `nil` until the user taps a row.
    public private(set) var resolvingSuggestionID: UUID?

    public private(set) var error: Location.PlaceSearchError?

    /// Set by the resolve path — the View observes this and
    /// triggers dismiss + apply on the parent screen.
    public private(set) var pickedResult: Location.PlaceSearchResult?

    // MARK: - Tasks

    private var suggestionsTask: Task<Void, Never>?
    private var resolveTask: Task<Void, Never>?

    // MARK: - Init

    /// - Parameters:
    ///   - searchService: Two-step search backend.
    ///   - regionProvider: Closure pulled at every search call —
    ///     returns the current map viewport so the completer
    ///     biases by what the user is actually looking at, not a
    ///     stale value captured at init time.
    ///   - locale: Locale for suggestion / formatted address copy.
    ///   - recentPlaces: Initial list of recents (max 5). The View
    ///     can reload these via `applyRecentPlaces(_:)` when the
    ///     repository emits.
    ///   - resultLimit: Cap on the suggestions returned (default
    ///     12 — fits comfortably above the keyboard).
    ///   - debounce: Wait period between keystrokes before hitting
    ///     the completer (default 250ms — Apple's recommended
    ///     value).
    public init(
        searchService: Location.PlaceSearchService,
        regionProvider: @escaping @MainActor () -> Location.Coordinates? = { nil },
        locale: Locale = .current,
        recentPlaces: [Location.RecentPlace] = [],
        resultLimit: Int = 12,
        debounce: Duration = .milliseconds(250)
    ) {
        self.searchService = searchService
        self.regionProvider = regionProvider
        self.locale = locale
        self.recentPlaces = recentPlaces
        self.resultLimit = resultLimit
        self.debounce = debounce
    }

    // MARK: - Intents

    public func select(_ suggestion: Location.PlaceSearchSuggestion) {
        runResolve(suggestion)
    }

    /// Quick-pick helper for tapping a recent place — bypasses the
    /// resolve hop because we already have a fully formed
    /// `Location.Place`. Builds a `PlaceSearchResult` from the
    /// stored data and surfaces it as `pickedResult`.
    public func selectRecent(_ recent: Location.RecentPlace) {
        let place = recent.place
        pickedResult = Location.PlaceSearchResult(
            title: place.name ?? place.address,
            subtitle: place.address,
            coordinates: place.coordinates,
            cityName: place.cityName,
            countryCode: place.countryCode,
            countryName: nil
        )
    }

    public func dismissError() {
        error = nil
    }

    /// Re-runs the current query. Used by the "retry" CTA on the
    /// error banner.
    public func retry() {
        scheduleSuggestions(immediate: true)
    }

    /// Pushes a new recent-places list. Called by the host when
    /// the underlying repository emits a fresh snapshot.
    public func applyRecentPlaces(_ places: [Location.RecentPlace]) {
        recentPlaces = places
    }

    // MARK: - Suggestions pipeline

    private func scheduleSuggestions(immediate: Bool = false) {
        suggestionsTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            // Below the minimum query length: clear suggestions
            // so the recents section shows. We don't expose
            // `.queryTooShort` as a user-facing error.
            suggestions = []
            isSearching = false
            return
        }

        isSearching = true
        let region = regionProvider()
        let locale = self.locale
        let limit = self.resultLimit
        let debounce = immediate ? .zero : self.debounce
        suggestionsTask = Task { [weak self] in
            if debounce > .zero {
                try? await Task.sleep(for: debounce)
            }
            guard !Task.isCancelled, let self else { return }
            let q = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard q.count >= 2 else {
                self.suggestions = []
                self.isSearching = false
                return
            }
            do {
                let fresh = try await self.searchService.searchSuggestions(
                    query: q,
                    region: region,
                    locale: locale,
                    limit: limit
                )
                guard !Task.isCancelled else { return }
                guard self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
                self.suggestions = fresh
                self.isSearching = false
                self.error = nil
            } catch let searchError as Location.PlaceSearchError {
                guard !Task.isCancelled else { return }
                self.isSearching = false
                if case .queryTooShort = searchError {
                    self.suggestions = []
                } else {
                    self.error = searchError
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isSearching = false
                self.error = .unknown(message: String(describing: error))
            }
        }
    }

    // MARK: - Resolve pipeline

    private func runResolve(_ suggestion: Location.PlaceSearchSuggestion) {
        // Coalesce — concurrent resolves of different rows would
        // confuse the UI. The user re-tapping the same row while
        // it's already resolving is a no-op.
        if resolvingSuggestionID == suggestion.id { return }
        resolveTask?.cancel()
        resolvingSuggestionID = suggestion.id
        let locale = self.locale
        resolveTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.searchService.resolve(
                    suggestion: suggestion,
                    locale: locale
                )
                guard !Task.isCancelled else { return }
                self.resolvingSuggestionID = nil
                self.pickedResult = result
            } catch let searchError as Location.PlaceSearchError {
                guard !Task.isCancelled else { return }
                self.resolvingSuggestionID = nil
                self.error = searchError
            } catch {
                guard !Task.isCancelled else { return }
                self.resolvingSuggestionID = nil
                self.error = .unknown(message: String(describing: error))
            }
        }
    }
}

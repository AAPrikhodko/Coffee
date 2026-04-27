import Foundation
import Observation

/// Drives the place-search screen pushed from the detailed map.
///
/// State machine (single async source-of-truth keyed off `query`):
///
/// 1. User types → `query` changes → `runSearch()` is debounced and
///    re-fired.
/// 2. While waiting, the View shows a spinner overlay.
/// 3. Success → `results` populates the list.
/// 4. `queryTooShort` → empty state (we don't surface this as an error
///    because it's the normal pre-input condition).
/// 5. Other errors → `error` is set, list is left as the previous
///    successful results so the user can keep tapping a row even if
///    a new request hiccupped.
///
/// The actual selection is handled by the View calling `select(_:)`
/// on a row tap, which sets `pickedResult`. The host (Detail map)
/// observes that and routes the result back via `apply(searchResult:)`.
@MainActor
@Observable
public final class LocationSearchViewModel {

    // MARK: - Dependencies

    private let searchService: Location.PlaceSearchService
    private let region: Location.Coordinates?
    private let locale: Locale
    private let resultLimit: Int
    private let debounce: Duration

    // MARK: - Public observable state

    public var query: String = "" {
        didSet {
            // Reset error on every keystroke — keeps the UI quiet
            // while the user is actively editing.
            error = nil
            scheduleSearch()
        }
    }

    public private(set) var results: [Location.PlaceSearchResult] = []
    public private(set) var isSearching: Bool = false
    public private(set) var error: Location.PlaceSearchError?

    /// Set by `select(_:)` — the View observes this and triggers
    /// dismiss + apply on the parent screen.
    public private(set) var pickedResult: Location.PlaceSearchResult?

    // MARK: - Tasks

    private var searchTask: Task<Void, Never>?

    // MARK: - Init

    public init(
        searchService: Location.PlaceSearchService,
        region: Location.Coordinates? = nil,
        locale: Locale = .current,
        resultLimit: Int = 12,
        debounce: Duration = .milliseconds(250)
    ) {
        self.searchService = searchService
        self.region = region
        self.locale = locale
        self.resultLimit = resultLimit
        self.debounce = debounce
    }

    // MARK: - Intents

    public func select(_ result: Location.PlaceSearchResult) {
        pickedResult = result
    }

    public func dismissError() {
        error = nil
    }

    /// Re-runs the current query. Used by a "retry" CTA on the
    /// error banner.
    public func retry() {
        scheduleSearch(immediate: true)
    }

    // MARK: - Search pipeline

    private func scheduleSearch(immediate: Bool = false) {
        searchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            // Below the minimum query length: clear results so the
            // empty state shows. We don't expose `.queryTooShort` as
            // a user-facing error.
            results = []
            isSearching = false
            return
        }

        isSearching = true
        let region = self.region
        let locale = self.locale
        let limit = self.resultLimit
        let debounce = immediate ? .zero : self.debounce
        searchTask = Task { [weak self] in
            if debounce > .zero {
                try? await Task.sleep(for: debounce)
            }
            guard !Task.isCancelled, let self else { return }
            // Recompute trimmed inside the task — query may have
            // changed during the debounce window. The cancel above
            // catches most cases, but actor-hop ordering means we
            // sometimes still land here with stale state.
            let q = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard q.count >= 2 else {
                self.results = []
                self.isSearching = false
                return
            }
            do {
                let fresh = try await self.searchService.search(
                    query: q,
                    region: region,
                    locale: locale,
                    limit: limit
                )
                guard !Task.isCancelled else { return }
                guard self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
                self.results = fresh
                self.isSearching = false
                self.error = nil
            } catch let searchError as Location.PlaceSearchError {
                guard !Task.isCancelled else { return }
                self.isSearching = false
                if case .queryTooShort = searchError {
                    // Normal pre-input state — silently empty.
                    self.results = []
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
}

import Foundation
import Observation

/// Drives the "New record" form.
///
/// Owns:
/// - The mutable `AddRecordDraft` bound to every form field.
/// - The submission state (`isSubmitting`, `topLevelError`, `savedRecord`)
///   shown by the bottom CTA / banner / dismissal hook.
/// - The catalogs needed to populate pickers (`drinkTypes`,
///   `drinkSizes`, `placeTypes`).
///
/// What it deliberately does NOT own:
/// - **Navigation**: pickers push themselves via NavigationLink so
///   the model never sees the SwiftUI navigation path. Tests and
///   previews stay simple.
/// - **The map flow** (C27): `setPlace(_:)` is the only seam — the
///   map view will call it with the geocoded place, then dismiss.
@MainActor
@Observable
public final class AddRecordViewModel {

    // MARK: - Dependencies

    private let userID: String
    private let recordRepository: RecordRepository
    private let appCatalogs: AppCatalogs
    private let geocodingService: Location.GeocodingService
    private let currentLocationProvider: Location.CurrentLocationProvider
    private let placeSearchService: Location.PlaceSearchService
    /// Coordinates used when the form has no place yet — typically
    /// the user's profile country centre. Used by the detail map's
    /// initial camera and as the search-region bias.
    private let fallbackCoordinates: Location.Coordinates
    private let onSubmitted: (@MainActor (Record) -> Void)?
    private let clock: @Sendable () -> Date

    // MARK: - Public observable state

    public var draft: AddRecordDraft

    public private(set) var isSubmitting: Bool = false
    public private(set) var topLevelError: AddRecordError?
    public private(set) var savedRecord: Record?

    // MARK: - Init

    /// - Parameters:
    ///   - userID: Authenticated user the new record is created for.
    ///   - recordRepository: Persistence target for `submit()`.
    ///   - appCatalogs: Source of truth for picker contents.
    ///   - defaultCurrencyCode: ISO 4217 code seeded into the form
    ///     when no `initialDraft.currencyCode` is supplied. The View
    ///     Model leaves the rest of the draft untouched.
    ///   - initialDraft: Pre-filled state — used by Calendar's "Add
    ///     for this date" entry point in C28+, and by previews.
    ///   - onSubmitted: Invoked once `recordRepository.create(_:)`
    ///     succeeds. The host (NavigationStack root) usually reacts
    ///     by popping the form.
    ///   - clock: Seam for the "no future records" rule and
    ///     `createdAt`/`updatedAt` stamps in tests.
    public init(
        userID: String,
        recordRepository: RecordRepository,
        appCatalogs: AppCatalogs,
        defaultCurrencyCode: String,
        geocodingService: Location.GeocodingService = Location.GeocodingServiceMock(),
        currentLocationProvider: Location.CurrentLocationProvider = Location.CurrentLocationProviderMock(),
        placeSearchService: Location.PlaceSearchService = Location.PlaceSearchServiceMock(),
        fallbackCoordinates: Location.Coordinates = Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
        initialDraft: AddRecordDraft = .init(),
        onSubmitted: (@MainActor (Record) -> Void)? = nil,
        clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.userID = userID
        self.recordRepository = recordRepository
        self.appCatalogs = appCatalogs
        self.geocodingService = geocodingService
        self.currentLocationProvider = currentLocationProvider
        self.placeSearchService = placeSearchService
        self.fallbackCoordinates = fallbackCoordinates
        self.onSubmitted = onSubmitted
        self.clock = clock
        self.draft = Self.seeded(
            initialDraft,
            defaultCurrencyCode: defaultCurrencyCode,
            now: clock()
        )
    }

    /// Fills empty defaults so the form opens in a usable state:
    /// today's date, the user's profile currency. Anything the
    /// caller pre-set wins.
    private static func seeded(
        _ base: AddRecordDraft,
        defaultCurrencyCode: String,
        now: Date
    ) -> AddRecordDraft {
        var draft = base
        if draft.currencyCode.isEmpty {
            let trimmed = defaultCurrencyCode.uppercased()
            draft.currencyCode = trimmed.count == 3 ? trimmed : "USD"
        }
        // `Date()` default is fine — but if the caller passed `.distantPast`
        // (e.g. an uninitialised struct) we still want a usable seed.
        if draft.date == .distantPast {
            draft.date = now
        }
        return draft
    }

    // MARK: - Catalog accessors

    /// Drink types in catalog order. Phase 2 doesn't tier by
    /// `isPremium` — the field is reserved for the freemium split
    /// (Phase 0.1.5).
    public var drinkTypes: [CatalogDrinkType] { appCatalogs.drinkTypes }

    public var drinkSizes: [CatalogDrinkSize] { appCatalogs.drinkSizes }

    public var placeTypes: [CatalogPlaceType] { appCatalogs.placeTypes }

    public var selectedDrinkType: CatalogDrinkType? {
        draft.drinkTypeID.flatMap { appCatalogs.drinkType(id: $0) }
    }

    public var selectedDrinkSize: CatalogDrinkSize? {
        draft.drinkSizeID.flatMap { appCatalogs.drinkSize(id: $0) }
    }

    public var selectedPlaceType: CatalogPlaceType? {
        draft.placeTypeID.flatMap { appCatalogs.placeType(id: $0) }
    }

    public var selectedCurrency: CatalogCurrency? {
        CurrencyCatalog.find(draft.currencyCode)
    }

    // MARK: - Derived state

    public var invalidFields: Set<AddRecordDraft.Field> {
        draft.invalidFields(now: clock())
    }

    public var canSubmit: Bool {
        !isSubmitting && draft.isValid(now: clock())
    }

    /// Wall-clock upper bound for the date picker — today, expressed
    /// in the test-controlled clock so tests can pin "today" without
    /// touching `Date.now`.
    public var maxAllowedDate: Date { clock() }

    // MARK: - Intents — field setters

    public func setDrinkType(id: String) {
        draft.drinkTypeID = id
    }

    public func setDrinkSize(id: String) {
        draft.drinkSizeID = id
    }

    public func setPlaceType(id: String) {
        draft.placeTypeID = id
    }

    public func setCurrency(code: String) {
        draft.currencyCode = code.uppercased()
    }

    /// Single seam used by the map flow. Tests can call it
    /// directly to drive `submit()` end-to-end.
    public func setPlace(_ place: Location.Place) {
        draft.place = place
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - Child view-model factories

    /// Builds the detail-map view model used when the user taps the
    /// map preview. Reuses the form's current place (so the map
    /// opens on the existing pin) or falls back to the configured
    /// fallback coordinates.
    public func makeDetailMapViewModel() -> LocationDetailMapViewModel {
        let initial = draft.place?.coordinates ?? fallbackCoordinates
        // If the user has already picked a place type on the form,
        // forward it so the produced `Place` carries it. The form
        // re-stamps `placeTypeID` on `build(...)` regardless, so any
        // value here is safe — `cafe` is the catalog default.
        let typeID = draft.placeTypeID ?? "cafe"
        return LocationDetailMapViewModel(
            initialCoordinates: initial,
            placeTypeID: typeID,
            geocodingService: geocodingService,
            currentLocationProvider: currentLocationProvider
        )
    }

    /// Builds the search view model used by the magnifier button on
    /// the detail map. Biases results around the form's current pin
    /// when one exists.
    public func makeSearchViewModel() -> LocationSearchViewModel {
        let region = draft.place?.coordinates ?? fallbackCoordinates
        return LocationSearchViewModel(
            searchService: placeSearchService,
            region: region
        )
    }

    /// Coordinates the AddRecord form falls back to when no place is
    /// selected — used by the embedded map preview.
    public var defaultPlaceCoordinates: Location.Coordinates {
        draft.place?.coordinates ?? fallbackCoordinates
    }

    // MARK: - Intents — submission

    /// Validates the draft, persists it via `RecordRepository`, then
    /// invokes `onSubmitted`. Errors are translated through
    /// `AddRecordError` so the View can surface them to the user.
    public func submit() async {
        let now = clock()
        guard draft.isValid(now: now) else {
            topLevelError = .invalidDraft
            return
        }
        guard let record = draft.build(userID: userID, now: now) else {
            topLevelError = .invalidDraft
            return
        }

        isSubmitting = true
        topLevelError = nil
        defer { isSubmitting = false }

        do {
            let saved = try await recordRepository.create(record)
            savedRecord = saved
            onSubmitted?(saved)
        } catch let error as RecordRepositoryError {
            topLevelError = AddRecordError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }
}

// MARK: - AddRecordError

/// User-visible failure states the AddRecord screen can land in.
///
/// Mirrors the shape of `UserProfileError` so View code can render
/// it through a single banner pattern. Translation lives in the
/// String Catalog under `addRecord.error.*`.
public enum AddRecordError: Error, Equatable, Sendable {
    /// The draft has missing or invalid fields. Surfaced when
    /// `submit()` is called with a non-canSubmit draft (e.g.
    /// programmatically); under normal UI flow the button is
    /// disabled so this should never fire.
    case invalidDraft
    /// Firestore rules rejected the write. Almost always a bug —
    /// we always submit under the authenticated user's id.
    case permissionDenied
    /// First-launch + offline: cache has no chance of acknowledging
    /// the write yet. The repository layer keeps the local mutation
    /// queued, so a retry once the network returns will succeed.
    case offline
    /// Anything else (decode failure, transient backend issue).
    case underlying(String)

    init(repositoryError: RecordRepositoryError) {
        switch repositoryError {
        case .notFound:
            // Create can't return notFound, but if a backend ever
            // does we don't want to crash the form.
            self = .underlying("notFound on create")
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .underlying(let underlying):
            self = .underlying(String(describing: underlying))
        }
    }
}

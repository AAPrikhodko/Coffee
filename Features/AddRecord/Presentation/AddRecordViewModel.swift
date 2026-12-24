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
    /// User's registration date (`UserProfile.createdAt`). Acts as the
    /// lower bound on `draft.date`: records earlier than this would
    /// silently disappear from Charts / Calendar (their period queries
    /// floor every interval to `registeredAt`), so we reject them at
    /// the form layer. Defaults to `.distantPast` for callsites that
    /// don't yet have profile context (tests, previews); production
    /// wiring always passes `profile.createdAt`.
    private let registeredAt: Date
    private let recordRepository: RecordRepository
    private let appCatalogs: AppCatalogs
    private let userDrinkTypeRepository: UserDrinkTypeRepository
    private let userDrinkSizeRepository: UserDrinkSizeRepository
    private let userPlaceTypeRepository: UserPlaceTypeRepository
    /// Free/Premium gate (Phase 3 / C35). Consulted before any
    /// `addCustomXxx` call and read by the picker for the section
    /// header counter / lock-icon. Stateless today — see
    /// `EntitlementsService` for the StoreKit transition plan.
    private let entitlementsService: EntitlementsService
    /// Photo upload pipeline (Phase 3 / C36). Used by `submit()` to
    /// turn `draftPhotos` into Storage URLs before the record hits
    /// Firestore.
    private let photoUploadService: PhotoUploadService
    private let geocodingService: Location.GeocodingService
    /// Country shapes for places Apple Maps gave no country (C153).
    private let countryGeometryRepository: CountryGeometryRepository
    private let currentLocationProvider: Location.CurrentLocationProvider
    private let placeSearchService: Location.PlaceSearchService
    /// Nearby points-of-interest service (Phase 3.5 / C38). Wired
    /// through to `LocationDetailMapViewModel` so the map can
    /// render coffee/bakery annotations around the current
    /// viewport.
    private let nearbyPOIService: Location.NearbyPOIService
    /// Recent-places repository (Phase 3.5 / C38). Consulted on
    /// successful `submit()` to upsert the chosen place into the
    /// user's last-N list (best-effort — failures here don't
    /// invalidate the saved record).
    private let recentPlacesRepository: Location.RecentPlacesRepository
    /// Coordinates used when the form has no place yet — typically
    /// the user's profile country centre. Used by the detail map's
    /// initial camera and as the search-region bias.
    private let fallbackCoordinates: Location.Coordinates
    /// Profile-default currency captured at init. Used by the
    /// auto-detect pipeline (C100a.1) to decide whether the
    /// reverse-geocoded country's currency should override the
    /// form's currency: only when the user hasn't manually
    /// changed `draft.currencyCode` away from the profile default.
    /// This is intentionally NOT what `seeded(...)` consumes —
    /// `seeded` already merges in `prefill.currencyCode` if any,
    /// while this field is the unconditional profile fallback.
    private let profileBaseCurrencyCode: String
    private let onSubmitted: (@MainActor (Record) -> Void)?
    private let clock: @Sendable () -> Date
    /// C103c: `record_added` / `record_edited` sink, plus where the
    /// wizard was opened from and how many records existed before.
    private let analytics: AnalyticsService
    private let analyticsSource: AnalyticsRecordSource
    private let recordCountBeforeSave: Int?

    // MARK: - Public observable state

    public var draft: AddRecordDraft

    public private(set) var isSubmitting: Bool = false
    public private(set) var topLevelError: AddRecordError?
    public private(set) var savedRecord: Record?

    /// User-created drink types, refreshed live from the repository.
    /// Newest-first — see `FirestoreUserDrinkTypeRepository.observe`
    /// for the ordering rationale.
    public private(set) var customDrinkTypes: [UserDrinkType] = []

    /// `true` when an `addCustomDrinkType` / `deleteCustomDrinkType`
    /// call is in flight. Drives the spinner in the Add-sheet's
    /// toolbar.
    public private(set) var isMutatingCustomDrinkTypes: Bool = false

    /// Last validation/persistence error from a custom-drink-type
    /// mutation. The Add-sheet binds an alert to this field;
    /// dismissing the alert clears it.
    public var customDrinkTypeError: AddCustomDrinkTypeError?

    /// User-created drink sizes, refreshed live. Newest-first by
    /// `createdAt` — same ordering rationale as `customDrinkTypes`.
    public private(set) var customDrinkSizes: [UserDrinkSize] = []

    /// `true` while an `addCustomDrinkSize` / `deleteCustomDrinkSize`
    /// call is in flight. Drives the spinner in the size sheet's
    /// toolbar.
    public private(set) var isMutatingCustomDrinkSizes: Bool = false

    /// Last validation/persistence/dedup error from a custom-drink-
    /// size mutation. The size sheet binds an inline hint and the
    /// picker binds an alert to this field.
    public var customDrinkSizeError: AddCustomDrinkSizeError?

    /// User-created place types, refreshed live. Newest-first by
    /// `createdAt` — same ordering rationale as `customDrinkTypes`.
    public private(set) var customPlaceTypes: [UserPlaceType] = []

    /// `true` while an `addCustomPlaceType` / `deleteCustomPlaceType`
    /// call is in flight. Drives the spinner in the place-type
    /// sheet's toolbar.
    public private(set) var isMutatingCustomPlaceTypes: Bool = false

    /// Last validation/persistence error from a custom-place-type
    /// mutation. The place-type sheet binds an alert to this field;
    /// dismissing the alert clears it.
    public var customPlaceTypeError: AddCustomPlaceTypeError?

    /// Live snapshot of the user's last `Location.recentPlacesCap`
    /// places. Streamed in via `recentPlacesRepository.observe`;
    /// seeded into `LocationSearchViewModel` when the user opens
    /// the search sheet so the recents row stays in sync with
    /// what the rest of the app sees.
    public private(set) var recentPlaces: [Location.RecentPlace] = []

    /// Set when a Free user tries to add a 4th custom entity. Drives
    /// the `PaywallSheet` presentation in the picker. Cleared when
    /// the user dismisses the sheet (and reset implicitly the next
    /// time `requestPresentAddCustomSheet(_:)` succeeds).
    ///
    /// We model this as a single field shared by all three pickers
    /// instead of one-per-kind because only one paywall can be on
    /// screen at a time — the picker the user is currently in is
    /// the one that owns the sheet binding.
    public var paywallBlock: BlockReason?

    /// Photos attached to the record being composed, in display
    /// order. Newly picked ones carry already-resized JPEG bytes (the
    /// view layer runs `PhotoProcessor` before calling
    /// `addDraftPhoto(jpegData:)`); when editing, the record's
    /// existing photos are seeded here as remote URLs.
    public private(set) var draftPhotos: [DraftPhoto] = []

    /// `0`-based index of the photo currently being uploaded inside
    /// `submit()`. `nil` when not uploading. Drives a "Uploading
    /// 2 of 3…" indicator on the submit CTA so the user has a clear
    /// signal during the multi-step save.
    public private(set) var uploadingPhotoIndex: Int?

    /// `true` while the C96 auto-detect pipeline is fetching the
    /// device's coordinates, reverse-geocoding them and looking up
    /// nearby POIs. Drives the "Locating you…" chip on
    /// `AddRecordMapPreview`. Resets to `false` on success **and**
    /// on any silent failure (permission denied, offline, geocoder
    /// noResults, POI rate-limit). The form never surfaces an error
    /// banner for auto-detect — failure just means the user picks
    /// the place manually like they did pre-C96.
    public private(set) var isAutoDetectingPlace: Bool = false

    // MARK: - Init

    /// - Parameters:
    ///   - userID: Authenticated user the new record is created for.
    ///   - registeredAt: User's account-creation date. Used as the
    ///     `DatePicker` lower bound and the draft-validation floor so
    ///     records can never be backdated before sign-up. Defaults to
    ///     `.distantPast` for tests and previews that don't care.
    ///   - recordRepository: Persistence target for `submit()`.
    ///   - appCatalogs: Source of truth for picker contents.
    ///   - defaultCurrencyCode: ISO 4217 code seeded into the form
    ///     when no `initialDraft.currencyCode` is supplied. The View
    ///     Model leaves the rest of the draft untouched.
    ///   - initialDraft: Pre-filled state — used by Calendar's "Add
    ///     for this date" entry point in C28+, and by previews.
    ///     Ignored when `editingRecord` is supplied: an edit opens on
    ///     the record's own values, and a half-applied mix of the two
    ///     would be indistinguishable from data loss.
    ///   - editingRecord: When non-nil the form edits this record in
    ///     place instead of creating a new one (C101b).
    ///   - onSubmitted: Invoked once `recordRepository.create(_:)`
    ///     succeeds. The host (NavigationStack root) usually reacts
    ///     by popping the form.
    ///   - clock: Seam for the "no future records" rule and
    ///     `createdAt`/`updatedAt` stamps in tests.
    public init(
        userID: String,
        registeredAt: Date = .distantPast,
        recordRepository: RecordRepository,
        appCatalogs: AppCatalogs,
        defaultCurrencyCode: String,
        userDrinkTypeRepository: UserDrinkTypeRepository = InMemoryUserDrinkTypeRepository(),
        userDrinkSizeRepository: UserDrinkSizeRepository = InMemoryUserDrinkSizeRepository(),
        userPlaceTypeRepository: UserPlaceTypeRepository = InMemoryUserPlaceTypeRepository(),
        entitlementsService: EntitlementsService = FreeEntitlementsService(),
        photoUploadService: PhotoUploadService = PhotoUploadServiceMock(),
        geocodingService: Location.GeocodingService = Location.GeocodingServiceMock(),
        countryGeometryRepository: CountryGeometryRepository = InMemoryCountryGeometryRepository(),
        currentLocationProvider: Location.CurrentLocationProvider = Location.CurrentLocationProviderMock(),
        placeSearchService: Location.PlaceSearchService = Location.PlaceSearchServiceMock(),
        nearbyPOIService: Location.NearbyPOIService = Location.NearbyPOIServiceMock(),
        recentPlacesRepository: Location.RecentPlacesRepository = Location.InMemoryRecentPlacesRepository(),
        fallbackCoordinates: Location.Coordinates = Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
        initialDraft: AddRecordDraft = .init(),
        editingRecord: Record? = nil,
        prefill: AddRecordPrefill? = nil,
        onSubmitted: (@MainActor (Record) -> Void)? = nil,
        clock: @escaping @Sendable () -> Date = Date.init,
        analytics: AnalyticsService = NoopAnalyticsService(),
        analyticsSource: AnalyticsRecordSource = .home,
        recordCountBeforeSave: Int? = nil,
        sharing: CommunitySharingCoordinator? = nil
    ) {
        self.sharing = sharing
        self.analytics = analytics
        self.analyticsSource = analyticsSource
        self.recordCountBeforeSave = recordCountBeforeSave
        self.userID = userID
        self.registeredAt = registeredAt
        self.recordRepository = recordRepository
        self.appCatalogs = appCatalogs
        self.userDrinkTypeRepository = userDrinkTypeRepository
        self.userDrinkSizeRepository = userDrinkSizeRepository
        self.userPlaceTypeRepository = userPlaceTypeRepository
        self.entitlementsService = entitlementsService
        self.photoUploadService = photoUploadService
        self.geocodingService = geocodingService
        self.countryGeometryRepository = countryGeometryRepository
        self.currentLocationProvider = currentLocationProvider
        self.placeSearchService = placeSearchService
        self.nearbyPOIService = nearbyPOIService
        self.recentPlacesRepository = recentPlacesRepository
        self.fallbackCoordinates = fallbackCoordinates
        self.prefill = prefill
        // Capture the *profile* default before merging the prefill
        // override so the auto-detect currency-swap logic can tell
        // "user hasn't touched the field" apart from "user explicitly
        // set EUR via the prefill country flow".
        let normalisedProfileCurrency: String = {
            let trimmed = defaultCurrencyCode.uppercased()
            return trimmed.count == 3 ? trimmed : "USD"
        }()
        self.profileBaseCurrencyCode = normalisedProfileCurrency
        self.onSubmitted = onSubmitted
        self.clock = clock
        self.editingRecord = editingRecord
        self.draft = Self.seeded(
            editingRecord.map(AddRecordDraft.init(editing:)) ?? initialDraft,
            defaultCurrencyCode: prefill?.currencyCode ?? defaultCurrencyCode,
            now: clock()
        )
        // Existing photos come in as remote slots so the carousel, the
        // per-tier photo cap and the final ordering all see one list.
        self.draftPhotos = (editingRecord?.photoURLs ?? [])
            .compactMap(URL.init(string:))
            .map { DraftPhoto(source: .remote(url: $0)) }
        self.hasUserChosenPrice = editingRecord != nil || !self.draft.priceAmountText.isEmpty
        draft.applyFreeDefault(userChosePrice: hasUserChosenPrice)
        // A saved record keeps its answer.
        if editingRecord == nil { draft.applyShareDefault() }
    }

    // MARK: - Who sees it

    /// 2026-12-24: Step 3 shows "Who sees it" to everyone, also when the
    /// feed is off. `nil` (previews, tests) leaves the row out.
    public let sharing: CommunitySharingCoordinator?

    /// What has to be asked before "Everyone" may take effect.
    public enum SharingQuestion: Equatable, Sendable {
        /// Everyone will see the home address.
        case homeAddress
        /// Sharing is paused: turn it on, or only this cup.
        case feedOff
        /// A guest: sharing needs an account.
        case account
    }

    public var sharingQuestion: SharingQuestion?
    public var isJoiningFeed = false
    public var feedTurnOnFailed = false
    /// "Only this cup", with the feed itself still off.
    private var sharesOnlyThisCup = false

    public var isAtHome: Bool { draft.placeTypeID == AddRecordDraft.homePlaceTypeID }

    /// What the row shows and what is saved: the answer on the form, as
    /// far as the person's feed lets it through.
    public var sharesCup: Bool {
        switch sharing?.feedMembership {
        case nil, .sharing: draft.sharesToFeed
        case .paused: draft.sharesToFeed && (isEditing || sharesOnlyThisCup)
        case .notMember, .guest: false
        }
    }

    /// A tap on "Everyone" or "Only me".
    public func chooseSharing(_ shares: Bool) {
        guard shares else {
            setSharesToFeed(false)
            return
        }
        switch sharing?.feedMembership {
        case .paused where !sharesOnlyThisCup: sharingQuestion = .feedOff
        case .notMember: isJoiningFeed = true
        case .guest: sharingQuestion = .account
        case nil, .sharing, .paused: shareAskingAboutHome()
        }
    }

    public func shareOnlyThisCup() {
        sharesOnlyThisCup = true
        setSharesToFeed(true)
    }

    public func turnFeedOn() async {
        guard await sharing?.resume() == true else {
            feedTurnOnFailed = true
            return
        }
        setSharesToFeed(true)
    }

    /// The invitation has closed, with or without joining.
    public func joiningEnded() {
        guard sharing?.isSharing == true else { return }
        shareAskingAboutHome()
    }

    private func shareAskingAboutHome() {
        if isAtHome {
            sharingQuestion = .homeAddress
        } else {
            setSharesToFeed(true)
        }
    }

    /// 2026-12-20: coffee drunk more than a day before it is saved stays
    /// out of the feed (the server's `isBackdated`), so the form shows
    /// "Only me" with no choice. The stored choice is kept: moving the
    /// date back to today brings it back.
    public static let backdatedFeedLimit: TimeInterval = 24 * 60 * 60

    public var isBackdatedForFeed: Bool {
        let savedAt = editingRecord?.createdAt ?? clock()
        return savedAt.timeIntervalSince(draft.date) > Self.backdatedFeedLimit
    }

    public func setSharesToFeed(_ shares: Bool) {
        draft.sharesToFeed = shares
        draft.sharesToFeedSetAutomatically = false
    }

    /// Captured prefill (C100a). The VM uses two signals from it:
    ///
    /// 1. `currencyCode` is folded into `seeded(...)` above so the
    ///    form's numpad / picker open with the country-explicit
    ///    currency (e.g. EUR for "Add coffee in Italy") rather than
    ///    the user's profile default.
    /// 2. `countryCode` (and `coordinates`) gate the C96 auto-detect
    ///    pipeline in `autoDetectInitialPlaceIfNeeded()` — when the
    ///    user explicitly chose a country, we must NOT quietly
    ///    reverse-geocode their physical GPS location and replace
    ///    the country-centroid camera with whatever cafe they're
    ///    currently sitting in.
    private let prefill: AddRecordPrefill?

    /// The record being edited, or `nil` when composing a new one
    /// (C101b).
    ///
    /// Held rather than folded into the draft on init because submit
    /// needs three things the draft cannot carry: the identity to
    /// update instead of create, the original `createdAt`, and the
    /// original `photoURLs` — the last one so removing a photo can
    /// delete the blob it left behind.
    private let editingRecord: Record?

    public var isEditing: Bool { editingRecord != nil }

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

    // MARK: - Lifecycle

    /// Idempotent — see HomeViewModel for the same pattern. The
    /// view calls it from `.task` so SwiftUI cancels the
    /// observation when the form is dropped.
    private var hasStarted = false

    /// One-shot guard for `autoDetectInitialPlaceIfNeeded()`. Auto-
    /// detect is a "fill the form once on first appearance" feature —
    /// re-running it on a tab-restore would clobber whatever the user
    /// just picked.
    private var hasAutoDetectAttempted = false

    /// Subscribes to the user's custom drink-types, drink-sizes
    /// and place-types streams. Holds the caller's task open for
    /// the lifetime of the form. All loops run in parallel —
    /// neither blocks the others on slow Firestore emulators.
    public func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        async let typesLoop: Void = observeCustomDrinkTypes()
        async let sizesLoop: Void = observeCustomDrinkSizes()
        async let placesLoop: Void = observeCustomPlaceTypes()
        async let recentsLoop: Void = observeRecentPlaces()
        _ = await (typesLoop, sizesLoop, placesLoop, recentsLoop)
    }

    // MARK: - Auto-detect place (C96)

    /// Best-effort one-shot fill of the form's place + place-type
    /// from the device's current coordinates. Skipped when:
    ///
    /// - The caller pre-set `draft.place` (Calendar's per-day flow,
    ///   GeoMap's pin prefill — they carry an authoritative place
    ///   already and must not be overridden).
    /// - Auto-detect already ran in this VM session (`hasAutoDetectAttempted`).
    ///
    /// Three-step pipeline, each step silently tolerates failure
    /// because the manual map picker is always available as the
    /// fallback path:
    /// 1. **Pin coordinates source.** Two cases:
    ///    - `prefill.coordinates` is set (long-press on Pins-mode
    ///      empty map → "Add coffee here" — C100a.2): the user
    ///      explicitly tapped a point on the map, that point is
    ///      authoritative. We skip the GPS poll entirely and feed
    ///      those coordinates to step 2/3 directly.
    ///    - Otherwise (Home / Calendar / floating Add CTA): the
    ///      device GPS is the best signal — call
    ///      `currentLocationProvider.currentCoordinates()`
    ///      (one-shot `CLLocationManager.requestLocation()`).
    ///    Permission-denied / timeout / unavailable on the GPS
    ///    branch → bail silently.
    /// 2. `geocodingService.reverseGeocode(...)` — turns the
    ///    coordinates into a human-readable address. `noResults`
    ///    (middle of an ocean, etc.) → bail silently.
    /// 3. `nearbyPOIService.search(...)` over a 30m bounding box —
    ///    if a POI sits within `AddRecordPOIPlaceTypeMapper.snapRadiusMeters`
    ///    of the pin, its name + category override the geocoded
    ///    title and we set `placeTypeID` from the category. No POI
    ///    nearby → keep the geocoded address, fall back to
    ///    the default, `"cafe"`.
    ///
    /// Runs in parallel with `start()` from the View's `.task` so
    /// the user can already start filling drink/size/price while
    /// the radio fires up its first GPS fix.
    public func autoDetectInitialPlaceIfNeeded() async {
        guard draft.place == nil, !hasAutoDetectAttempted else { return }
        // C100a: when the user explicitly chose a country (Country
        // detail sheet → "Add coffee in {Country}" CTA), the prefill
        // carries `countryCode`. Auto-detect would silently reverse-
        // geocode the device's physical GPS location and clobber
        // the country anchor — turning "Add coffee in Italy" into
        // "Add coffee at the user's actual cafe in Berlin" without
        // any visible signal. Skip the pipeline; the user picks a
        // place via the embedded map/search like before.
        if prefill?.countryCode != nil {
            hasAutoDetectAttempted = true
            return
        }
        hasAutoDetectAttempted = true
        isAutoDetectingPlace = true
        defer { isAutoDetectingPlace = false }

        let coords: Location.Coordinates
        // C100a.2: long-press flow (`prefill.coordinates` set, no
        // `countryCode`) hands us an authoritative point — the
        // user literally tapped the map there. Polling GPS would
        // produce a place at the user's *physical* location
        // instead, breaking the "Add coffee here" promise. Use
        // the prefill coordinates and skip the radio entirely.
        if let prefilled = prefill?.coordinates {
            coords = prefilled
        } else {
            do {
                coords = try await currentLocationProvider.currentCoordinates()
            } catch {
                // Permission denied / timed out / unavailable — silent
                // fall-through. The user will tap the map preview to
                // pick manually, exactly like pre-C96.
                return
            }
        }

        let address: Location.GeocodedAddress
        do {
            address = try await geocodingService.reverseGeocode(
                coordinates: coords,
                locale: .current
            )
        } catch {
            return
        }

        // POI snap is best-effort — failure here just means we keep
        // the reverse-geocoded address and default the category to
        // the catch-all. No reason to retry, no reason to surface.
        let snappedPOI: Location.NearbyPOI? = await {
            do {
                let pois = try await nearbyPOIService.search(
                    in: Location.BoundingBox(
                        center: coords,
                        spanMeters: AddRecordPOIPlaceTypeMapper.snapRadiusMeters
                    ),
                    locale: .current,
                    limit: 5
                )
                return AddRecordPOIPlaceTypeMapper.snappedPOI(from: pois, pin: coords)
            } catch {
                return nil
            }
        }()

        let derivedPlaceTypeID: String = snappedPOI
            .map { AddRecordPOIPlaceTypeMapper.placeTypeID(for: $0.category) }
            ?? AddRecordPOIPlaceTypeMapper.fallbackPlaceTypeID

        let resolvedName = snappedPOI?.name ?? address.pointOfInterestName
        let resolvedAddress = snappedPOI?.address ?? address.formattedAddress

        let detectedPlace = await Location.Place(
            name: resolvedName,
            coordinates: coords,
            address: resolvedAddress,
            cityName: snappedPOI?.cityName ?? address.cityName,
            countryCode: snappedPOI?.countryCode ?? address.countryCode,
            placeTypeID: derivedPlaceTypeID,
            mapItemID: snappedPOI?.mapItemID
        ).fillingCountry(from: countryGeometryRepository)

        // Defensive: the user may have picked a place manually while
        // we were waiting on the radio — don't clobber their choice.
        guard draft.place == nil else { return }

        let resolvedCountryCode = detectedPlace.countryCode
        draft.place = detectedPlace
        draft.placeTypeID = derivedPlaceTypeID
        // The form opened on "home" remembered from the last cup, and the
        // person is elsewhere: a new cup starts on "Everyone" again.
        if draft.sharesToFeedSetAutomatically, !isAtHome { setSharesToFeed(true) }
        // C100a.1: when auto-detect lands the user in a different
        // country than their profile (typical: traveller; common in
        // simulators where the default GPS sits in Cupertino / Paris),
        // update the form's currency to the detected country's
        // currency. The profile baseCurrency is just a starting
        // hint, and "RUB profile + Paris cafe" is a UX inconsistency
        // — `300 ₽` next to `Café Lorraine, Paris` reads as a bug.
        //
        // Gated on `draft.currencyCode == profileBaseCurrencyCode` so
        // we never clobber a manual change. The user typed JPY?
        // Auto-detect won't undo that. Also gated on a successful
        // catalog lookup — exotic / disputed codes that aren't in
        // `CurrencyCatalog` keep the existing fallback.
        if
            let resolvedCountryCode,
            draft.currencyCode == profileBaseCurrencyCode,
            let detectedCurrency = CurrencyCatalog.currency(forCountry: resolvedCountryCode)?.code,
            detectedCurrency != draft.currencyCode
        {
            // C100a.2: presentation layer attaches
            // `.animation(.smooth, value: draft.currencyCode)` to
            // the affected currency labels so this swap reads as a
            // cross-fade rather than a hard cut. The VM stays free
            // of SwiftUI imports — animation timing is a UI concern.
            draft.currencyCode = detectedCurrency
        }
    }

    private func observeRecentPlaces() async {
        for await places in recentPlacesRepository.observe(userID: userID) {
            recentPlaces = places
        }
    }

    private func observeCustomDrinkTypes() async {
        for await types in userDrinkTypeRepository.observe(userID: userID) {
            customDrinkTypes = Self.sortedRecencyDescendingTypes(types)
        }
    }

    private func observeCustomDrinkSizes() async {
        for await sizes in userDrinkSizeRepository.observe(userID: userID) {
            customDrinkSizes = Self.sortedRecencyDescendingSizes(sizes)
        }
    }

    private func observeCustomPlaceTypes() async {
        for await places in userPlaceTypeRepository.observe(userID: userID) {
            customPlaceTypes = Self.sortedRecencyDescendingPlaceTypes(places)
        }
    }

    /// Recency-first ordering: "My drinks" feels alive when the
    /// freshly-added entry sits at the top.
    private static func sortedRecencyDescendingTypes(_ types: [UserDrinkType]) -> [UserDrinkType] {
        types.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                // Stable secondary sort to avoid jitter when two
                // drinks are added in the same Firestore batch
                // (rare, but possible during data-restore flows).
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    /// Same recency-first rationale as `sortedRecencyDescendingTypes`.
    private static func sortedRecencyDescendingSizes(_ sizes: [UserDrinkSize]) -> [UserDrinkSize] {
        sizes.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    /// Same recency-first rationale as `sortedRecencyDescendingTypes`.
    private static func sortedRecencyDescendingPlaceTypes(_ types: [UserPlaceType]) -> [UserPlaceType] {
        types.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    // MARK: - Entitlements

    /// `true` when the user has an active Premium subscription —
    /// drives counter visibility in the picker section headers.
    /// Surfaced through the VM so the picker doesn't need to
    /// handle the entitlements service directly.
    public var isPremium: Bool { entitlementsService.isPremium }

    /// See `EntitlementsService.offersUpgrade`.
    public var offersUpgrade: Bool { entitlementsService.offersUpgrade }

    /// Cap for the given custom-entity kind. `nil` means unlimited
    /// (Premium). The picker reads this to render the `n/3` counter.
    public func customEntityLimit(_ kind: CustomEntityKind) -> Int? {
        entitlementsService.customEntityLimit(kind)
    }

    /// Current count of user-authored entities of `kind`. Drives
    /// the numerator in the picker counter and the entitlement
    /// gate's `currentCount` argument.
    /// `false` at the cap. Read-only: lets views disable `+` when
    /// `offersUpgrade` is `false` instead of tapping into a paywall.
    public func canAddCustomEntity(_ kind: CustomEntityKind) -> Bool {
        entitlementsService.canAddCustomEntity(kind, currentCount: customEntityCount(kind)) == .allowed
    }

    public func customEntityCount(_ kind: CustomEntityKind) -> Int {
        switch kind {
        case .drinkType: return customDrinkTypes.count
        case .drinkSize: return customDrinkSizes.count
        case .placeType: return customPlaceTypes.count
        }
    }

    /// Picker `+` button hook. Consults the entitlements gate
    /// before opening the "Add custom" sheet — at the limit, sets
    /// `paywallBlock` so the picker presents the paywall instead
    /// of the add sheet.
    ///
    /// - Returns: `true` when the picker should open its own
    ///   `AddCustomXxxSheet`, `false` when it should let the
    ///   paywall sheet take over.
    @discardableResult
    public func requestPresentAddCustomSheet(_ kind: CustomEntityKind) -> Bool {
        let count = customEntityCount(kind)
        switch entitlementsService.canAddCustomEntity(kind, currentCount: count) {
        case .allowed:
            return true
        case .blocked(let reason):
            surfaceBlock(reason)
            return false
        }
    }

    public func dismissPaywall() {
        paywallBlock = nil
    }

    // MARK: - Photos

    /// Per-record photo cap from the entitlements service. Free is
    /// `1`, Premium is `Record.maxPhotoCount` (10). The view reads
    /// this to render the "n/N" counter in the photos section.
    public var photoLimit: Int { entitlementsService.photoLimit() }

    /// Read-only twin of `requestAddPhoto()` for choosing which control
    /// to render; doesn't touch `paywallBlock`.
    public var canAddPhoto: Bool {
        if case .allowed = entitlementsService.canAddPhoto(currentCount: draftPhotos.count) {
            return true
        }
        return false
    }

    /// Picker `+` hook for the photos section. Symmetric with
    /// `requestPresentAddCustomSheet(_:)` — at the cap, populates
    /// `paywallBlock` and returns `false` so the picker can route
    /// the tap to the paywall sheet instead of the camera/library
    /// flow.
    @discardableResult
    public func requestAddPhoto() -> Bool {
        switch entitlementsService.canAddPhoto(currentCount: draftPhotos.count) {
        case .allowed:
            return true
        case .blocked(let reason):
            surfaceBlock(reason)
            return false
        }
    }

    /// Raises the paywall only when there is something to buy; otherwise
    /// the view has already hidden or disabled the at-limit control.
    private func surfaceBlock(_ reason: BlockReason) {
        guard entitlementsService.offersUpgrade else { return }
        paywallBlock = reason
    }

    /// Adds a resized JPEG to the draft. The view runs
    /// `PhotoProcessor.encodeJPEG` on the picked `UIImage` before
    /// calling this — keeping the VM `Data`-only means tests can
    /// exercise the flow without `UIImage`.
    ///
    /// Returns `true` on a successful append. Returns `false` when
    /// the gate blocks (and surfaces the `paywallBlock`); the view
    /// can display the paywall without re-checking. Defense-in-
    /// depth — the picker already calls `requestAddPhoto()` before
    /// invoking the source flow, but this path stays correct even
    /// if a future Siri / drag-and-drop seam bypasses the picker.
    @discardableResult
    public func addDraftPhoto(jpegData: Data) -> Bool {
        switch entitlementsService.canAddPhoto(currentCount: draftPhotos.count) {
        case .allowed:
            draftPhotos.append(DraftPhoto(jpegData: jpegData))
            return true
        case .blocked(let reason):
            surfaceBlock(reason)
            return false
        }
    }

    public func removeDraftPhoto(id: UUID) {
        draftPhotos.removeAll { $0.id == id }
    }

    // MARK: - Catalog accessors

    /// Unified drink-type list shown in the picker. "My drinks"
    /// first (recency desc), system catalogue last (catalog order).
    public var drinkTypeChoices: [DrinkTypeChoice] {
        customDrinkTypes.map(DrinkTypeChoice.custom)
            + appCatalogs.drinkTypes.map(DrinkTypeChoice.system)
    }

    /// Bundled drink types in catalog order. Exposed as a separate
    /// accessor so the picker can render the "Standard" section
    /// directly without filtering `drinkTypeChoices`.
    public var systemDrinkTypes: [CatalogDrinkType] { appCatalogs.drinkTypes }

    public var drinkSizes: [CatalogDrinkSize] { appCatalogs.drinkSizes }

    /// Bundled drink sizes in catalog order. Symmetric with
    /// `systemDrinkTypes` so the picker can render the "Standard"
    /// section without filtering `drinkSizeChoices`.
    public var systemDrinkSizes: [CatalogDrinkSize] { appCatalogs.drinkSizes }

    /// Unified drink-size list shown in the picker. "My sizes"
    /// first (recency desc), system catalogue last (catalog order).
    public var drinkSizeChoices: [DrinkSizeChoice] {
        customDrinkSizes.map(DrinkSizeChoice.custom)
            + appCatalogs.drinkSizes.map(DrinkSizeChoice.system)
    }

    public var placeTypes: [CatalogPlaceType] { appCatalogs.placeTypes }

    /// Bundled place types in catalog order. Symmetric with
    /// `systemDrinkTypes` so the picker can render the "Standard"
    /// section directly without filtering `placeTypeChoices`.
    public var systemPlaceTypes: [CatalogPlaceType] { appCatalogs.placeTypes }

    /// Unified place-type list shown in the picker. "My places"
    /// first (recency desc), system catalogue last (catalog order).
    public var placeTypeChoices: [PlaceTypeChoice] {
        customPlaceTypes.map(PlaceTypeChoice.custom)
            + appCatalogs.placeTypes.map(PlaceTypeChoice.system)
    }

    /// Resolved choice for the currently-selected drink-type id.
    /// `nil` when nothing is selected, or when the selected id
    /// points at a deleted custom drink (orphan); the picker
    /// handles both states the same way.
    public var selectedDrinkTypeChoice: DrinkTypeChoice? {
        guard let id = draft.drinkTypeID else { return nil }
        return DrinkTypeChoice.resolve(
            id: id,
            systemCatalog: appCatalogs,
            customDrinkTypes: customDrinkTypes
        )
    }

    public var selectedDrinkSize: CatalogDrinkSize? {
        draft.drinkSizeID.flatMap { appCatalogs.drinkSize(id: $0) }
    }

    /// Resolved choice for the currently-selected drink-size id.
    /// `nil` when nothing is selected, or when the selected id
    /// points at a deleted custom size (orphan); the picker handles
    /// both states the same way.
    public var selectedDrinkSizeChoice: DrinkSizeChoice? {
        guard let id = draft.drinkSizeID else { return nil }
        return DrinkSizeChoice.resolve(
            id: id,
            systemCatalog: appCatalogs,
            customDrinkSizes: customDrinkSizes
        )
    }

    public var selectedPlaceType: CatalogPlaceType? {
        draft.placeTypeID.flatMap { appCatalogs.placeType(id: $0) }
    }

    /// Resolved choice for the currently-selected place-type id.
    /// `nil` when nothing is selected, or when the selected id
    /// points at a deleted custom place type (orphan); the form
    /// renders both states as the placeholder picker label.
    public var selectedPlaceTypeChoice: PlaceTypeChoice? {
        guard let id = draft.placeTypeID else { return nil }
        return PlaceTypeChoice.resolve(
            id: id,
            systemCatalog: appCatalogs,
            customPlaceTypes: customPlaceTypes
        )
    }

    public var selectedCurrency: CatalogCurrency? {
        CurrencyCatalog.find(draft.currencyCode)
    }

    // MARK: - Derived state

    public var invalidFields: Set<AddRecordDraft.Field> {
        draft.invalidFields(now: clock(), registeredAt: registeredAt)
    }

    public var canSubmit: Bool {
        !isSubmitting && draft.isValid(now: clock(), registeredAt: registeredAt)
    }

    /// Wall-clock upper bound for the date picker — today, expressed
    /// in the test-controlled clock so tests can pin "today" without
    /// touching `Date.now`.
    public var maxAllowedDate: Date { clock() }

    /// Lower bound for the date picker — the start of the registration
    /// day, matching `AddRecordDraft`'s day-level validation. With the
    /// time component visible, the exact sign-up moment would otherwise
    /// forbid "this morning" on the day the user joined.
    public var minAllowedDate: Date { Calendar.current.startOfDay(for: registeredAt) }

    // MARK: - Intents — field setters

    /// Set once the user types a price or flips "Free" themselves; from
    /// then on the "home" default leaves the price alone. Editing a
    /// saved record starts out `true` — its price is already a choice.
    private var hasUserChosenPrice: Bool = false

    /// Numpad output. Goes through here rather than straight into the
    /// draft so typing counts as choosing a price.
    public func setPriceText(_ text: String) {
        draft.priceAmountText = text
        hasUserChosenPrice = true
    }

    public func setFree(_ isFree: Bool) {
        draft.isFree = isFree
        draft.isFreeSetAutomatically = false
        hasUserChosenPrice = true
    }

    /// Re-applies the "home is free" default. The place type has
    /// half a dozen writers (wheel, pickers, auto-detect, map), so
    /// the view calls this on every change instead of each writer.
    public func placeTypeDidChange() {
        draft.applyFreeDefault(userChosePrice: hasUserChosenPrice)
    }

    public func setDrinkType(id: String) {
        draft.drinkTypeID = id
    }

    /// Convenience over `setDrinkType(id:)` for the picker's
    /// sectioned list — keeps call-sites symmetric whether the
    /// user picked a system or custom entry.
    public func selectDrinkType(_ choice: DrinkTypeChoice) {
        draft.drinkTypeID = choice.stableID
    }

    /// Validates `name` / `emoji`, persists the drink type via the
    /// repository, then auto-selects it on the form. Surfaces
    /// validation and Firestore failures through
    /// `customDrinkTypeError` so the Add-sheet can show an inline
    /// alert without blocking subsequent attempts.
    ///
    /// - Returns: `true` on success — the caller can dismiss the
    ///   sheet. `false` means the value object never made it past
    ///   validation or persistence; check `customDrinkTypeError`
    ///   for the reason.
    @discardableResult
    public func addCustomDrinkType(name: String, emoji: String) async -> Bool {
        // Defense-in-depth: the picker also gates the `+` button via
        // `requestPresentAddCustomSheet(_:)`, but a future surface
        // (Siri Shortcut, deep link, …) might call straight into
        // the VM. Validation runs first so a Free user with bad
        // input still sees the inline validation hint, not a paywall.
        switch UserDrinkType.validate(name: name, emoji: emoji) {
        case .failure(let error):
            customDrinkTypeError = AddCustomDrinkTypeError(validationError: error)
            return false
        case .success(let cleaned):
            let gate = entitlementsService.canAddCustomEntity(
                .drinkType, currentCount: customDrinkTypes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }
            let type = UserDrinkType(
                id: UUID(),
                name: cleaned.name,
                emoji: cleaned.emoji,
                createdAt: clock()
            )
            isMutatingCustomDrinkTypes = true
            defer { isMutatingCustomDrinkTypes = false }
            do {
                try await userDrinkTypeRepository.add(type, userID: userID)
                // Optimistic insert: the live Firestore listener
                // can take a beat to deliver the new doc, and the
                // picker dismisses the moment this method returns.
                // Without this, the form renders with an unresolved
                // `selectedDrinkTypeChoice` until the next listener
                // tick — which the user reads as "nothing happened".
                // A later observation pass replaces the array with
                // the same content, so this never produces a duplicate.
                if !customDrinkTypes.contains(where: { $0.id == type.id }) {
                    customDrinkTypes = Self.sortedRecencyDescendingTypes(customDrinkTypes + [type])
                }
                // Auto-select so the user sees their new drink
                // chosen the moment the sheet dismisses.
                draft.drinkTypeID = type.id.uuidString
                return true
            } catch let error as UserDrinkTypeRepositoryError {
                customDrinkTypeError = AddCustomDrinkTypeError(repositoryError: error)
                return false
            } catch {
                customDrinkTypeError = .underlying(String(describing: error))
                return false
            }
        }
    }

    /// Removes a custom drink type. If the form's current selection
    /// references the removed id, we clear it so the user is forced
    /// to pick again before submit. Existing records keep their id
    /// — the resolver layer renders an "Unknown drink" fallback.
    public func deleteCustomDrinkType(id: UUID) async {
        isMutatingCustomDrinkTypes = true
        defer { isMutatingCustomDrinkTypes = false }
        do {
            try await userDrinkTypeRepository.delete(id: id, userID: userID)
            // Optimistic remove — symmetric with the optimistic
            // insert in `addCustomDrinkType`. The next observation
            // tick replaces the array with the same content.
            customDrinkTypes.removeAll { $0.id == id }
            if draft.drinkTypeID == id.uuidString {
                draft.drinkTypeID = nil
            }
        } catch let error as UserDrinkTypeRepositoryError {
            customDrinkTypeError = AddCustomDrinkTypeError(repositoryError: error)
        } catch {
            customDrinkTypeError = .underlying(String(describing: error))
        }
    }

    public func dismissCustomDrinkTypeError() {
        customDrinkTypeError = nil
    }

    public func setDrinkSize(id: String) {
        draft.drinkSizeID = id
    }

    /// Convenience over `setDrinkSize(id:)` for the picker's
    /// sectioned list — symmetric with `selectDrinkType(_:)`.
    public func selectDrinkSize(_ choice: DrinkSizeChoice) {
        draft.drinkSizeID = choice.stableID
    }

    /// Validates `volumeML`, runs dedup against system + existing
    /// custom sizes, persists via the repository, then auto-selects
    /// the resulting size on the form. Surfaces all failures
    /// (validation, dedup, network) through `customDrinkSizeError`.
    ///
    /// Dedup behaviour
    /// ---------------
    ///
    /// - If `volumeML` matches a **system** size, we don't create a
    ///   custom record — we auto-select the existing system size and
    ///   surface `.duplicateSystem` so the UI can show a friendly
    ///   "you already have this size as standard" hint.
    /// - If `volumeML` matches an **existing custom** size, we
    ///   auto-select the existing one and surface `.duplicateCustom`.
    /// - In both dedup cases the function returns `true` (the form
    ///   ended up with a valid selection), but the sheet should still
    ///   close to confirm the choice.
    ///
    /// - Returns: `true` when the form has a valid selection
    ///   afterwards (whether a new size was created or an existing
    ///   one was reused). `false` only on validation or persistence
    ///   failure — check `customDrinkSizeError` for the reason.
    @discardableResult
    public func addCustomDrinkSize(volumeML: Int) async -> Bool {
        switch UserDrinkSize.validate(volumeML: volumeML) {
        case .failure(let error):
            customDrinkSizeError = AddCustomDrinkSizeError(validationError: error)
            return false
        case .success(let cleaned):
            // Smart dedup: never create a duplicate volume. The user
            // experience is "you already have this" — both for the
            // standard catalog and for their own custom sizes.
            if let existingSystem = appCatalogs.drinkSizes.first(where: { $0.volumeML == cleaned }) {
                draft.drinkSizeID = existingSystem.id
                customDrinkSizeError = .duplicateSystem(volumeML: cleaned)
                return true
            }
            if let existingCustom = customDrinkSizes.first(where: { $0.volumeML == cleaned }) {
                draft.drinkSizeID = existingCustom.id.uuidString
                customDrinkSizeError = .duplicateCustom(volumeML: cleaned)
                return true
            }

            // Gate runs after dedup so Free users at the cap still
            // get the silent dedup outcome (auto-select existing
            // size) for "I tried to recreate something I already
            // have" — only a brand-new volume hits the paywall.
            let gate = entitlementsService.canAddCustomEntity(
                .drinkSize, currentCount: customDrinkSizes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }

            let size = UserDrinkSize(
                id: UUID(),
                volumeML: cleaned,
                createdAt: clock()
            )
            isMutatingCustomDrinkSizes = true
            defer { isMutatingCustomDrinkSizes = false }
            do {
                try await userDrinkSizeRepository.add(size, userID: userID)
                // Optimistic insert — see `addCustomDrinkType` for
                // the full rationale. Without this, the size sheet
                // dismisses faster than the Firestore listener can
                // deliver the new doc and the form falls back to
                // the placeholder picker label.
                if !customDrinkSizes.contains(where: { $0.id == size.id }) {
                    customDrinkSizes = Self.sortedRecencyDescendingSizes(customDrinkSizes + [size])
                }
                draft.drinkSizeID = size.id.uuidString
                return true
            } catch let error as UserDrinkSizeRepositoryError {
                customDrinkSizeError = AddCustomDrinkSizeError(repositoryError: error)
                return false
            } catch {
                customDrinkSizeError = .underlying(String(describing: error))
                return false
            }
        }
    }

    /// Removes a custom drink size. If the form's current selection
    /// references the removed id, we clear it — the resolver layer
    /// renders an "Unknown size" fallback for older records.
    public func deleteCustomDrinkSize(id: UUID) async {
        isMutatingCustomDrinkSizes = true
        defer { isMutatingCustomDrinkSizes = false }
        do {
            try await userDrinkSizeRepository.delete(id: id, userID: userID)
            customDrinkSizes.removeAll { $0.id == id }
            if draft.drinkSizeID == id.uuidString {
                draft.drinkSizeID = nil
            }
        } catch let error as UserDrinkSizeRepositoryError {
            customDrinkSizeError = AddCustomDrinkSizeError(repositoryError: error)
        } catch {
            customDrinkSizeError = .underlying(String(describing: error))
        }
    }

    public func dismissCustomDrinkSizeError() {
        customDrinkSizeError = nil
    }

    public func setPlaceType(id: String) {
        draft.placeTypeID = id
    }

    /// Convenience over `setPlaceType(id:)` for the picker's
    /// sectioned list — symmetric with `selectDrinkType(_:)`.
    public func selectPlaceType(_ choice: PlaceTypeChoice) {
        draft.placeTypeID = choice.stableID
    }

    /// Validates `name` / `emoji`, persists the place type via the
    /// repository, then auto-selects it on the form. Surfaces
    /// validation and Firestore failures through
    /// `customPlaceTypeError`.
    ///
    /// Unlike `addCustomDrinkSize` we don't dedup here — place
    /// labels are subjective ("Office" / "Coffee shop" / "My
    /// favourite") and a name match isn't enough signal to silently
    /// merge two entries.
    ///
    /// - Returns: `true` on success — the caller can dismiss the
    ///   sheet. `false` means the value object never made it past
    ///   validation or persistence.
    @discardableResult
    public func addCustomPlaceType(name: String, emoji: String) async -> Bool {
        // Defense-in-depth — see `addCustomDrinkType` for the
        // rationale on why the gate fires after validation.
        switch UserPlaceType.validate(name: name, emoji: emoji) {
        case .failure(let error):
            customPlaceTypeError = AddCustomPlaceTypeError(validationError: error)
            return false
        case .success(let cleaned):
            let gate = entitlementsService.canAddCustomEntity(
                .placeType, currentCount: customPlaceTypes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }
            let type = UserPlaceType(
                id: UUID(),
                name: cleaned.name,
                emoji: cleaned.emoji,
                createdAt: clock()
            )
            isMutatingCustomPlaceTypes = true
            defer { isMutatingCustomPlaceTypes = false }
            do {
                try await userPlaceTypeRepository.add(type, userID: userID)
                // Optimistic insert — see `addCustomDrinkType` for
                // the full rationale. The place-type sheet shares
                // the same dismiss-then-render race.
                if !customPlaceTypes.contains(where: { $0.id == type.id }) {
                    customPlaceTypes = Self.sortedRecencyDescendingPlaceTypes(customPlaceTypes + [type])
                }
                draft.placeTypeID = type.id.uuidString
                return true
            } catch let error as UserPlaceTypeRepositoryError {
                customPlaceTypeError = AddCustomPlaceTypeError(repositoryError: error)
                return false
            } catch {
                customPlaceTypeError = .underlying(String(describing: error))
                return false
            }
        }
    }

    /// Removes a custom place type. If the form's current selection
    /// references the removed id, we clear it so the user is forced
    /// to pick again before submit. Existing records keep their id
    /// — the resolver layer renders a neutral fallback.
    public func deleteCustomPlaceType(id: UUID) async {
        isMutatingCustomPlaceTypes = true
        defer { isMutatingCustomPlaceTypes = false }
        do {
            try await userPlaceTypeRepository.delete(id: id, userID: userID)
            customPlaceTypes.removeAll { $0.id == id }
            if draft.placeTypeID == id.uuidString {
                draft.placeTypeID = nil
            }
        } catch let error as UserPlaceTypeRepositoryError {
            customPlaceTypeError = AddCustomPlaceTypeError(repositoryError: error)
        } catch {
            customPlaceTypeError = .underlying(String(describing: error))
        }
    }

    public func dismissCustomPlaceTypeError() {
        customPlaceTypeError = nil
    }

    public func setCurrency(code: String) {
        draft.currencyCode = code.uppercased()
    }

    /// Single seam used by the map flow. Tests can call it
    /// directly to drive `submit()` end-to-end.
    ///
    /// Also mirrors `place.placeTypeID` into `draft.placeTypeID` so
    /// the form's source-of-truth field stays in sync with the
    /// place produced by the detail map (which can derive a fresh
    /// category from a snapped POI in C96).
    public func setPlace(_ place: Location.Place) {
        draft.place = place
        draft.placeTypeID = place.placeTypeID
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
            currentLocationProvider: currentLocationProvider,
            nearbyPOIService: nearbyPOIService,
            // Same recents that back the search sheet (C100c). Passed
            // by value: the map filters them by viewport itself, and
            // the list can't change while the picker is on screen.
            knownPlaces: recentPlaces.map(\.place)
        )
    }

    /// Builds the search view model used by the magnifier button on
    /// the detail map. The caller passes the **current** map
    /// coordinates so the completer biases by what the user is
    /// actually looking at right now, not the form's draft state
    /// from when AddRecord opened.
    public func makeSearchViewModel(currentRegion: Location.Coordinates) -> LocationSearchViewModel {
        // Snapshot region into the closure — the search sheet sits
        // over the map, so the underlying camera doesn't move
        // while the sheet is up; capturing once is enough.
        let region: Location.Coordinates = currentRegion
        return LocationSearchViewModel(
            searchService: placeSearchService,
            regionProvider: { region },
            recentPlaces: recentPlaces
        )
    }

    /// Coordinates the AddRecord form falls back to when no place is
    /// selected — used by the embedded map preview.
    public var defaultPlaceCoordinates: Location.Coordinates {
        draft.place?.coordinates ?? fallbackCoordinates
    }

    // MARK: - Intents — submission

    /// Validates the draft, uploads any draft photos to Storage,
    /// persists the resulting record via `RecordRepository`, then
    /// invokes `onSubmitted`. Errors are translated through
    /// `AddRecordError` so the View can surface them to the user.
    ///
    /// Upload phase
    /// ------------
    ///
    /// We chose lazy uploads (D4 of the Phase 3 kickoff): photos
    /// live as in-memory JPEG bytes until submit, then upload
    /// serially before the Firestore write. Sequential — not
    /// parallel — keeps the progress UX simple ("Uploading 2 of 3…")
    /// and trades a few seconds of wall clock against significantly
    /// fewer race conditions to reason about. On any single upload
    /// failure we roll back the previously-uploaded blobs so a
    /// retry produces a clean state; the few seconds of cost we pay
    /// here are dwarfed by the daily savings of not having an
    /// orphan-cleanup job racing the user's next submit.
    public func submit() async {
        let now = clock()
        guard draft.isValid(now: now, registeredAt: registeredAt) else {
            topLevelError = .invalidDraft
            return
        }
        draft.sharesToFeed = sharesCup
        let built = editingRecord.map {
            draft.build(updating: $0, now: now, registeredAt: registeredAt)
        } ?? draft.build(userID: userID, now: now, registeredAt: registeredAt)
        guard let baseRecord = built else {
            topLevelError = .invalidDraft
            return
        }

        isSubmitting = true
        topLevelError = nil
        defer {
            isSubmitting = false
            uploadingPhotoIndex = nil
        }

        // Upload photos before the Firestore write. We need the
        // record id (already settled inside `baseRecord`) to be the
        // same one the storage paths key off — Storage rules expect
        // `/users/{uid}/records/{recordID}/photo_{n}.jpg`, and the
        // record's `photoURLs` array must reference exactly those
        // paths.
        let uploadedURLs: [String]
        do {
            uploadedURLs = try await uploadDraftPhotos(forRecordID: baseRecord.id)
        } catch let error as PhotoUploadError {
            topLevelError = AddRecordError(photoUploadError: error)
            return
        } catch {
            topLevelError = .underlying(String(describing: error))
            return
        }

        // Always replace, never "replace if non-empty": on an edit the
        // user may have removed every photo, and the shortcut would
        // read that as "nothing to say about photos" and keep them.
        let place = await baseRecord.place.fillingCountry(from: countryGeometryRepository)
        let finalRecord = baseRecord.replacingPhotos(uploadedURLs).replacingPlace(place)

        do {
            let saved = editingRecord == nil
                ? try await recordRepository.create(finalRecord)
                : try await recordRepository.update(finalRecord)
            savedRecord = saved
            if editingRecord == nil {
                analytics.log(.recordAdded(
                    AnalyticsEvent.RecordInfo(record: saved, catalogs: appCatalogs),
                    source: analyticsSource,
                    totalRecords: recordCountBeforeSave.map { $0 + 1 }
                ))
                // C146: goes to the feed (the server may still hold it
                // back: a suspension, a photo SafeSearch drops).
                if sharing?.isMember == true, saved.sharesToFeed, !isBackdatedForFeed {
                    analytics.log(.postShared(photoCount: saved.photoURLs.count, countryCode: saved.place.countryCode))
                }
            } else {
                analytics.log(.recordEdited)
            }
            // Only once the write is durable. Deleting first would
            // leave a record pointing at blobs that no longer exist if
            // Firestore then failed.
            await deleteDetachedPhotos(keeping: uploadedURLs)
            // Best-effort upsert into recent places. Runs after the
            // record write succeeds so a transient Firestore hiccup
            // here can never lose the user's coffee log; the worst
            // case is an out-of-date recents list that catches up
            // on the next successful submit.
            try? await recentPlacesRepository.upsert(
                saved.place,
                userID: userID,
                now: clock()
            )
            onSubmitted?(saved)
        } catch let error as RecordRepositoryError {
            topLevelError = AddRecordError(repositoryError: error)
        } catch {
            topLevelError = .underlying(String(describing: error))
        }
    }

    /// Resolves every slot in `draftPhotos` to a Storage URL, in
    /// display order. Photos that are already uploaded pass straight
    /// through; the rest are uploaded now.
    ///
    /// On any single failure the blobs uploaded during *this* call are
    /// rolled back and the error re-thrown so `submit()` aborts
    /// cleanly. Photos that were already in Storage before the edit
    /// are deliberately left alone — the record still points at them,
    /// and deleting them here would destroy data on a failed save.
    private func uploadDraftPhotos(forRecordID recordID: UUID) async throws -> [String] {
        guard !draftPhotos.isEmpty else { return [] }

        var resolved: [URL] = []
        var uploadedNow: [URL] = []
        for (index, photo) in draftPhotos.enumerated() {
            if let existing = photo.uploadedURL {
                resolved.append(existing)
                continue
            }
            guard let jpegData = photo.pendingJPEGData else { continue }
            uploadingPhotoIndex = index
            do {
                let url = try await photoUploadService.upload(
                    jpegData: jpegData,
                    userID: userID,
                    recordID: recordID,
                    photoID: photo.id
                )
                resolved.append(url)
                uploadedNow.append(url)
            } catch {
                // Best-effort rollback — failures here are silent
                // because the user is already seeing an upload
                // error and the leftovers (if any) become orphans
                // that the C37 cleanup function reaps.
                for url in uploadedNow {
                    try? await photoUploadService.delete(url: url)
                }
                throw error
            }
        }
        return resolved.map(\.absoluteString)
    }

    /// Removes the blobs of photos the user detached while editing.
    ///
    /// Nothing else would ever collect them. `recordDeleted` only
    /// fires when the whole record goes, and the nightly orphan reaper
    /// deliberately spares any blob whose parent record still exists —
    /// which this one's does. Left undone, every removed photo would
    /// stay in the bucket forever, invisible and billable.
    ///
    /// Best-effort by design: the save has already succeeded, and a
    /// failed cleanup is a storage cost, not a correctness problem
    /// worth showing the user an error over.
    private func deleteDetachedPhotos(keeping keptURLs: [String]) async {
        guard let editingRecord else { return }
        let kept = Set(keptURLs)
        for urlString in editingRecord.photoURLs where !kept.contains(urlString) {
            guard let url = URL(string: urlString) else { continue }
            try? await photoUploadService.delete(url: url)
        }
    }
}

// MARK: - Identifiable

extension AddRecordViewModel: Identifiable {
    /// Stable per-instance identity used by SwiftUI's `.sheet(item:)`
    /// presentation. Pointer identity is sufficient because we never
    /// reuse view models across presentations — each `presentAddRecord`
    /// builds a fresh one. Marked `nonisolated` so the conformance
    /// doesn't cross actor boundaries (`ObjectIdentifier` only reads
    /// the pointer, no isolated state). Same trick we use for
    /// `LocationSearchViewModel: Identifiable`.
    public nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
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
    /// Photo upload failed mid-submit. The record was NOT persisted —
    /// any photos that did upload before the failure were rolled
    /// back. The user can retry submit safely.
    case photoUploadFailed(reason: PhotoUploadFailureReason)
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

    init(photoUploadError: PhotoUploadError) {
        switch photoUploadError {
        case .permissionDenied:
            self = .photoUploadFailed(reason: .permissionDenied)
        case .offline:
            self = .photoUploadFailed(reason: .offline)
        case .sizeExceeded:
            self = .photoUploadFailed(reason: .sizeExceeded)
        case .storageNotProvisioned:
            self = .photoUploadFailed(reason: .storageNotProvisioned)
        case .underlying(let detail):
            self = .photoUploadFailed(reason: .other(detail))
        }
    }
}

/// Sub-reason carried by `AddRecordError.photoUploadFailed`. Splitting
/// this off keeps the top-level enum compact and lets the View
/// translate each reason to a tailored message (offline vs permission
/// vs unknown).
public enum PhotoUploadFailureReason: Equatable, Sendable {
    case permissionDenied
    case offline
    case sizeExceeded
    /// Default Firebase Storage bucket missing — enable Storage in console.
    case storageNotProvisioned
    case other(String)
}

// MARK: - AddCustomDrinkTypeError

/// User-visible failure states for the "Add custom drink type"
/// sheet. Translation lives under `addRecord.customDrink.error.*`.
public enum AddCustomDrinkTypeError: Error, Equatable, Sendable {
    case nameEmpty
    case nameTooLong(maxCharacters: Int)
    case emojiInvalid
    case permissionDenied
    case offline
    case underlying(String)

    init(validationError: UserDrinkType.ValidationError) {
        switch validationError {
        case .nameEmpty:
            self = .nameEmpty
        case .nameTooLong(let limit):
            self = .nameTooLong(maxCharacters: limit)
        case .emojiEmpty, .emojiTooManyCharacters, .emojiNotAnEmoji:
            self = .emojiInvalid
        }
    }

    init(repositoryError: UserDrinkTypeRepositoryError) {
        switch repositoryError {
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .invalid:
            self = .underlying("invalid")
        case .underlying(let message):
            self = .underlying(message)
        }
    }
}

// MARK: - AddCustomDrinkSizeError

/// User-visible failure (and dedup) states for the "Add custom drink
/// size" sheet. Translation lives under `addRecord.customSize.error.*`.
///
/// Note that `.duplicateSystem` / `.duplicateCustom` aren't strictly
/// errors — they're informational outcomes of the smart-dedup pass.
/// Lumping them in with the rest of the failure surface keeps the
/// View's alert/inline-hint binding shape uniform, and the sheet can
/// branch on the case to choose between "show inline hint, then
/// dismiss" and "show alert, stay open".
public enum AddCustomDrinkSizeError: Error, Equatable, Sendable {
    case volumeOutOfRange(min: Int, max: Int)
    /// The entered volume already exists in the bundled catalog.
    /// The form has been auto-pointed at the existing system size.
    case duplicateSystem(volumeML: Int)
    /// The entered volume already exists as a user-created size.
    /// The form has been auto-pointed at the existing custom size.
    case duplicateCustom(volumeML: Int)
    case permissionDenied
    case offline
    case underlying(String)

    init(validationError: UserDrinkSize.ValidationError) {
        switch validationError {
        case .volumeOutOfRange(let min, let max):
            self = .volumeOutOfRange(min: min, max: max)
        }
    }

    init(repositoryError: UserDrinkSizeRepositoryError) {
        switch repositoryError {
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .invalid:
            self = .underlying("invalid")
        case .underlying(let message):
            self = .underlying(message)
        }
    }

    /// `true` for the dedup branches. The sheet uses this to decide
    /// whether to show an inline hint (and still close on save) or
    /// an alert (and stay open).
    public var isDuplicate: Bool {
        switch self {
        case .duplicateSystem, .duplicateCustom: return true
        default: return false
        }
    }
}

// MARK: - AddCustomPlaceTypeError

/// User-visible failure states for the "Add custom place type"
/// sheet. Translation lives under `addRecord.customPlace.error.*`.
///
/// Mirrors `AddCustomDrinkTypeError` byte-for-byte, minus the
/// dedup cases — place labels are too subjective to merge silently.
public enum AddCustomPlaceTypeError: Error, Equatable, Sendable {
    case nameEmpty
    case nameTooLong(maxCharacters: Int)
    case emojiInvalid
    case permissionDenied
    case offline
    case underlying(String)

    init(validationError: UserPlaceType.ValidationError) {
        switch validationError {
        case .nameEmpty:
            self = .nameEmpty
        case .nameTooLong(let limit):
            self = .nameTooLong(maxCharacters: limit)
        case .emojiEmpty, .emojiTooManyCharacters, .emojiNotAnEmoji:
            self = .emojiInvalid
        }
    }

    init(repositoryError: UserPlaceTypeRepositoryError) {
        switch repositoryError {
        case .permissionDenied:
            self = .permissionDenied
        case .offline:
            self = .offline
        case .invalid:
            self = .underlying("invalid")
        case .underlying(let message):
            self = .underlying(message)
        }
    }
}

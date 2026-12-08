import Foundation
import Observation

/// Drives the "Detailed map" screen — drag-to-pin pick-a-place.
///
/// The screen contract from the spec:
/// - The pin sits in the screen centre and never moves; the **map**
///   moves under it.
/// - When the camera comes to rest, the pin's coordinates change and
///   the displayed address updates via reverse geocoding.
/// - "Select" returns the current pin/address as a `Location.Place`
///   to whoever opened the screen (AddRecord or, in Phase 3, the Map
///   tab).
/// - "Locate me" hard-recenters on the user's current coordinates
///   (with permission gating).
/// - "Search" pushes a separate screen; selected results round-trip
///   back into `apply(searchResult:)`.
///
/// ### Why not `Location.GeocodingService` directly in the View?
/// The screen has three intertwined async concerns (camera idle →
/// reverse geocode, locate-me, search-result apply) plus debouncing.
/// Pulling them into a `@MainActor @Observable` model gives the View
/// a single source of truth, makes tests trivial, and isolates the
/// MapKit coupling to the View layer.
@MainActor
@Observable
public final class LocationDetailMapViewModel {

    // MARK: - Dependencies

    private let geocodingService: Location.GeocodingService
    private let currentLocationProvider: Location.CurrentLocationProvider
    private let nearbyPOIService: Location.NearbyPOIService
    private let fallbackPlaceTypeID: String
    private let geocodeDebounce: Duration
    private let poiDebounce: Duration
    private let locale: Locale

    /// Set whenever the pin snaps to a POI (`attemptSnapToPOI` /
    /// `selectPOI`). Used by `select()` to derive the produced
    /// `Place.placeTypeID` from the snapped POI's category — so a
    /// user who pans onto a Starbucks gets `"cafe"` even when the
    /// form previously defaulted to `"other"`. Reset to `nil`
    /// whenever the pin moves away from any snapped POI (no false
    /// stickiness when panning to a different street).
    private var snappedPOICategory: Location.NearbyPOI.Category?

    /// Apple Maps identifier of whatever the address card currently
    /// shows — the snapped / picked POI, the search result, or the
    /// known place (C134). Lives and dies with the address source:
    /// cleared whenever the pin moves off a POI and the card falls
    /// back to reverse geocoding, so a street address never inherits
    /// the café the user panned away from.
    private var pickedMapItemID: String?

    /// Distance from the pin within which we treat a POI as "the
    /// thing the user meant". The picked POI's name + address
    /// override the reverse-geocoded result and `Select` produces
    /// a `Place` with the POI's title attached. Picked
    /// conservatively — 30m matches Apple Maps' own snap radius
    /// for venue annotations.
    static let poiSnapRadiusMeters: Double = 30

    // MARK: - Public observable state

    /// Current pin coordinates — driven by the View's
    /// `onMapCameraChange(frequency: .onEnd)` callback.
    public private(set) var coordinates: Location.Coordinates

    /// Last successfully reverse-geocoded address. `nil` until the
    /// first geocoder response arrives.
    public private(set) var address: Location.GeocodedAddress?

    /// `true` while a reverse-geocoding request (or a pending debounce
    /// window) is in flight. The View shows a small inline progress
    /// indicator next to the address line.
    public private(set) var isGeocoding: Bool = false

    /// Last reverse-geocoding error. Reset every time geocoding
    /// succeeds or coordinates change.
    public private(set) var geocodingError: Location.GeocodingError?

    /// `true` while waiting on a `currentCoordinates()` fix.
    public private(set) var isLocatingUser: Bool = false

    /// Last error from `centerOnUser()`. The View surfaces the
    /// permission-denied case as a Settings prompt.
    public private(set) var locationError: Location.CurrentLocationError?

    /// Set by `select()` once the user confirms the pin. The View
    /// observes this and invokes the host's completion handler /
    /// dismiss.
    public private(set) var selectedPlace: Location.Place?

    /// Monotonically incremented every time `centerOnUser` or
    /// `apply(searchResult:)` change `coordinates` programmatically.
    /// The View observes this value (not `coordinates` itself) to
    /// know when to push the SwiftUI Map's camera — coordinate
    /// updates that originate from `setCoordinates` (the camera
    /// idle callback) leave the nonce unchanged so we don't fight
    /// the camera with itself.
    public private(set) var cameraNudge: UInt64 = 0

    /// POIs discovered around the current viewport — drives the
    /// annotation layer in the View. Kept fresh by debounced
    /// `loadNearbyPOIs()` calls scheduled from `setViewport`.
    public private(set) var nearbyPOIs: [Location.NearbyPOI] = []

    /// `true` while a POI lookup is in flight. The View can render
    /// a small "looking around…" indicator so the empty annotation
    /// state doesn't read as "no coffee here" prematurely.
    public private(set) var isLoadingPOIs: Bool = false

    /// `id` of the POI the user has explicitly tapped, OR the one
    /// that snapped to the pin via `attemptSnapToPOI`. Drives
    /// visual highlighting on the annotation. Reset whenever the
    /// pin moves away from the snapped POI by more than the snap
    /// radius.
    public private(set) var selectedPOIID: UUID?

    /// Half-side of the current map viewport, in metres. Pushed by
    /// the View on every `onMapCameraChange`. POI lookups use this
    /// to size their bounding box; if the user is zoomed way out,
    /// we still ask for POIs in a reasonable area (clamped below).
    public private(set) var viewportHalfSpanMeters: Double = 800

    // MARK: - Tasks

    private var geocodeTask: Task<Void, Never>?
    private var locateTask: Task<Void, Never>?
    private var poiTask: Task<Void, Never>?

    /// Last viewport used for a successful POI fetch (C100b smart
    /// refetch). `nil` until the first batch lands.
    private var lastFetchedCenter: Location.Coordinates?
    private var lastFetchedHalfSpanMeters: Double?

    /// The user's own coffee spots, supplied once at init.
    private let knownPlaces: [Location.Place]

    // MARK: - Init

    /// - Parameters:
    ///   - initialCoordinates: Where the camera (and the pin) start.
    ///     Callers pass the existing `place.coordinates` if the form
    ///     already has one, otherwise a sensible fallback.
    ///   - placeTypeID: The currently-selected `CatalogPlaceType.id`
    ///     — re-stamped onto the produced `Place` so the form-level
    ///     picker is the single source of truth. Tests can pass any
    ///     value; the AddRecord pipeline overwrites it again on build.
    ///   - geocodingService: Reverse-geocoder for camera idles.
    ///   - currentLocationProvider: Used by the "Locate me" button.
    ///   - geocodeDebounce: Wait period after the camera stops before
    ///     hitting the geocoder. Matches Apple's recommended
    ///     throttling — 500ms keeps the UI responsive while staying
    ///     polite. Tests pass `.zero` to bypass.
    ///   - locale: Language for the geocoded address / country name.
    ///   - knownPlaces: Places the user has logged before. Only the
    ///     ones inside the current viewport surface, as the "your
    ///     places" section of the nearby sheet.
    public init(
        initialCoordinates: Location.Coordinates,
        placeTypeID: String,
        geocodingService: Location.GeocodingService,
        currentLocationProvider: Location.CurrentLocationProvider,
        nearbyPOIService: Location.NearbyPOIService,
        knownPlaces: [Location.Place] = [],
        geocodeDebounce: Duration = .milliseconds(500),
        poiDebounce: Duration = .milliseconds(600),
        locale: Locale = .current
    ) {
        self.coordinates = initialCoordinates
        self.fallbackPlaceTypeID = placeTypeID
        self.geocodingService = geocodingService
        self.currentLocationProvider = currentLocationProvider
        self.nearbyPOIService = nearbyPOIService
        self.knownPlaces = knownPlaces
        self.geocodeDebounce = geocodeDebounce
        self.poiDebounce = poiDebounce
        self.locale = locale
    }

    // MARK: - Lifecycle

    /// Kicks off the first reverse-geocoding pass. Call once from the
    /// View's `.task` modifier so the address renders without
    /// waiting for a camera move.
    public func start() {
        scheduleGeocode(for: coordinates, immediate: true)
        // Fire the first POI fetch right away too — ensures the
        // user sees brand annotations before they touch the map.
        scheduleNearbyPOIs(immediate: true)
    }

    // MARK: - Intents — coordinates

    /// Called by the View when the map camera idles.
    ///
    /// Cheap to call repeatedly: the previous geocode task is
    /// cancelled, and a new debounce window is scheduled.
    /// POI fetch is rescheduled on the same beat — pan and zoom
    /// both contribute to "the user is looking somewhere new",
    /// and we want fresh markers for both.
    public func setCoordinates(_ new: Location.Coordinates) {
        guard new != coordinates else { return }
        coordinates = new
        // Optimistically clear the error — the user is panning past it.
        geocodingError = nil
        // Snap-to-POI happens twice: once now (against the cached
        // POI list — covers tight pans inside an already-loaded
        // viewport), and once later when fresh POIs land. The
        // first attempt is what lets the address card flick to a
        // brand instantly when you pan from one cafe to another.
        if attemptSnapToPOI() {
            // Snapped successfully — geocode is unnecessary, the
            // POI carries its own address. POI list is still
            // refreshed for the new viewport.
            geocodeTask?.cancel()
            isGeocoding = false
        } else {
            // Pin moved away from any cached POI; clear any
            // stale highlight before the new geocode arrives.
            if selectedPOIID != nil { selectedPOIID = nil }
            // Clear the snapped category too — without this, panning
            // away from a Starbucks would keep `"cafe"` on the
            // produced Place even though the address now reads as
            // a residential street.
            snappedPOICategory = nil
            pickedMapItemID = nil
            scheduleGeocode(for: new, immediate: false)
        }
        scheduleNearbyPOIs(immediate: false)
    }

    /// Pushes a fresh viewport span from the View's
    /// `onMapCameraChange`. Triggers a POI reload on a separate
    /// debounce window so zoom-without-pan still refreshes
    /// markers.
    public func setViewport(halfSpanMeters: Double) {
        // Clamp the span so a zoomed-out request doesn't ask MKLocal
        // for the entire continent (the POI request quietly throws
        // for absurd regions, but we'd rather just render fewer
        // markers).
        let clamped = min(max(halfSpanMeters, 100), 50_000)
        guard clamped != viewportHalfSpanMeters else { return }
        viewportHalfSpanMeters = clamped
        scheduleNearbyPOIs(immediate: false)
    }

    /// Drops in a search-result picked from `LocationSearchView`.
    /// Skips reverse geocoding because the search result already
    /// carries an authoritative address — re-geocoding would only
    /// risk drifting the title back to the street level.
    public func apply(searchResult: Location.PlaceSearchResult) {
        geocodeTask?.cancel()
        coordinates = searchResult.coordinates
        address = Location.GeocodedAddress(
            formattedAddress: searchResult.subtitle,
            cityName: searchResult.cityName,
            countryCode: searchResult.countryCode,
            countryName: searchResult.countryName,
            pointOfInterestName: searchResult.title
        )
        geocodingError = nil
        isGeocoding = false
        selectedPOIID = nil
        // Search results don't carry a structured POI category, so
        // we can't derive a placeTypeID here. Fall back to whatever
        // the form already had.
        snappedPOICategory = nil
        pickedMapItemID = searchResult.mapItemID
        cameraNudge &+= 1
        scheduleNearbyPOIs(immediate: true)
    }

    /// User picked a POI from the nearby-places sheet.
    ///
    /// This is an *explicit* pick, so the camera follows (C100c). The
    /// first cut kept the map still, which broke the screen's core
    /// promise: the centre pin marks the chosen coordinate. Picking
    /// "Café X" two blocks away left the pin sitting over an
    /// unrelated street while the card claimed Café X, and the user
    /// had no way to see what they were about to save. Passive snaps
    /// from `attemptSnapToPOI` still leave the camera alone — there
    /// the pin is already where the user put it.
    public func selectPOI(_ poi: Location.NearbyPOI) {
        coordinates = poi.coordinates
        address = Location.GeocodedAddress(
            formattedAddress: poi.address,
            cityName: poi.cityName,
            countryCode: poi.countryCode,
            countryName: nil,
            pointOfInterestName: poi.name
        )
        geocodingError = nil
        isGeocoding = false
        geocodeTask?.cancel()
        selectedPOIID = poi.id
        snappedPOICategory = poi.category
        pickedMapItemID = poi.mapItemID
        cameraNudge &+= 1
    }

    /// The user's previously-logged places that fall inside the
    /// current viewport, nearest first (C100c). Empty — and so the
    /// section is hidden — whenever they're looking somewhere new.
    public var nearbyKnownPlaces: [Location.Place] {
        LocationDetailPOIPolicy.nearbyRecentPlaces(
            from: knownPlaces,
            viewportCenter: coordinates,
            halfSpanMeters: viewportHalfSpanMeters,
            excluding: nearbyPOIs
        )
    }

    /// User picked one of their own places from the nearby sheet.
    /// Same contract as `selectPOI` — pin, address and camera all
    /// move — but the address comes from what we stored rather than
    /// from a fresh lookup, so it works offline.
    public func selectKnownPlace(_ place: Location.Place) {
        coordinates = place.coordinates
        address = Location.GeocodedAddress(
            formattedAddress: place.address,
            cityName: place.cityName,
            countryCode: place.countryCode,
            countryName: nil,
            pointOfInterestName: place.name
        )
        geocodingError = nil
        isGeocoding = false
        geocodeTask?.cancel()
        selectedPOIID = nil
        snappedPOICategory = nil
        pickedMapItemID = place.mapItemID
        cameraNudge &+= 1
    }

    // MARK: - Intents — locate me

    public func centerOnUser() {
        // Coalesce — if a request is in flight we let it finish.
        if isLocatingUser { return }
        locateTask?.cancel()
        isLocatingUser = true
        locationError = nil
        locateTask = Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.currentLocationProvider.currentCoordinates()
                guard !Task.isCancelled else { return }
                self.isLocatingUser = false
                self.setCoordinates(resolved)
                self.cameraNudge &+= 1
            } catch let error as Location.CurrentLocationError {
                guard !Task.isCancelled else { return }
                self.isLocatingUser = false
                self.locationError = error
            } catch {
                guard !Task.isCancelled else { return }
                self.isLocatingUser = false
                self.locationError = .underlying(message: String(describing: error))
            }
        }
    }

    public func dismissLocationError() {
        locationError = nil
    }

    // MARK: - Intents — select

    /// Builds a `Place` from the current state and exposes it via
    /// `selectedPlace`. The View observes the change and calls the
    /// host's completion handler.
    ///
    /// Two valid commit paths (C100a):
    ///
    /// 1. **Address resolved** — happy path. The produced `Place`
    ///    carries the formatted address, optional POI name, city,
    ///    and country code from the geocoded result.
    /// 2. **Geocoding failed** — offline / API error / "no results
    ///    for these coordinates". We must NOT block the user from
    ///    saving a record (this is the core flow). Falls back to a
    ///    `Place` whose `address` is a deterministic
    ///    `"%.5f, %.5f"` rendering of the pin coordinates and whose
    ///    `cityName` / `countryCode` are `nil`. The user can edit
    ///    the address later in the record-detail view (Phase 4+)
    ///    or just leave it as coordinates.
    ///
    /// Returns `false` only while geocoding is *actively in flight*
    /// (the View's `canSelect` already disables the button so this
    /// is mostly a programmatic-misuse guard).
    @discardableResult
    public func select() -> Bool {
        // Mirrors `canSelect`: the View disables the button
        // outside of these states, so this is a programmatic-misuse
        // guard. We deliberately keep the test of `canSelect` here
        // (rather than re-deriving from the public computed) so the
        // contract is obvious from the function body.
        guard !isGeocoding, address != nil || geocodingError != nil else { return false }
        // Derive the placeTypeID from the snapped POI's category
        // when one is set (C96). Without a snap, fall back to the
        // form's incoming value — the AddRecord wizard's Step 3
        // (C97) lets the user override anyway.
        let resolvedPlaceTypeID = snappedPOICategory.map(
            AddRecordPOIPlaceTypeMapper.placeTypeID(for:)
        ) ?? fallbackPlaceTypeID
        let resolvedAddress: String
        let resolvedName: String?
        let resolvedCity: String?
        let resolvedCountry: String?
        let resolvedMapItemID: String?
        if let address {
            resolvedAddress = address.formattedAddress
            resolvedName = address.pointOfInterestName
            resolvedCity = address.cityName
            resolvedCountry = address.countryCode
            resolvedMapItemID = pickedMapItemID
        } else {
            // Geocoding produced nothing useful — render the pin
            // coordinates so the saved record still has a
            // human-readable label. 5 decimal places ≈ 1.1m
            // precision, plenty for an address fallback.
            resolvedAddress = String(
                format: "%.5f, %.5f",
                coordinates.latitude,
                coordinates.longitude
            )
            resolvedName = nil
            resolvedCity = nil
            resolvedCountry = nil
            resolvedMapItemID = nil
        }
        let place = Location.Place(
            name: resolvedName,
            coordinates: coordinates,
            address: resolvedAddress,
            cityName: resolvedCity,
            countryCode: resolvedCountry,
            placeTypeID: resolvedPlaceTypeID,
            mapItemID: resolvedMapItemID
        )
        selectedPlace = place
        return true
    }

    /// View binding helper. Enabled once geocoding has settled
    /// for the *current* pin coordinates — either with a real
    /// address or with an error (the error path produces a
    /// coordinates-fallback `Place`, see `select()`). Stays
    /// disabled before the first `start()` call (no result yet
    /// on either side) and while a geocode request is in flight.
    public var canSelect: Bool {
        !isGeocoding && (address != nil || geocodingError != nil)
    }

    /// User tapped the inline "Retry" link inside the address
    /// card after a geocoding failure (typically caused by an
    /// offline transient). Re-runs the same pipeline that
    /// `setCoordinates` would have run, against the *current* pin
    /// without changing it. Idempotent — calling while already
    /// in flight cancels the previous attempt.
    public func retryGeocode() {
        // Reset the visible error so the spinner can take over
        // immediately; the pipeline will re-set it on failure.
        geocodingError = nil
        scheduleGeocode(for: coordinates, immediate: true)
    }

    // MARK: - Geocoding pipeline

    private func scheduleGeocode(for coords: Location.Coordinates, immediate: Bool) {
        geocodeTask?.cancel()
        isGeocoding = true
        let debounce = immediate ? .zero : geocodeDebounce
        let locale = self.locale
        geocodeTask = Task { [weak self] in
            if debounce > .zero {
                try? await Task.sleep(for: debounce)
            }
            guard let self else { return }
            // Cancellation during the sleep: the outer caller is
            // responsible for setting up new state — we do nothing.
            // (When the cancel comes from `setCoordinates`, the next
            // `scheduleGeocode` call has already flipped `isGeocoding`
            // to `true` again.)
            guard !Task.isCancelled else { return }
            do {
                let resolved = try await self.geocodingService.reverseGeocode(
                    coordinates: coords,
                    locale: locale
                )
                // Stale-result guard: if the user kept panning, our
                // `coordinates` will already differ; a newer request
                // is on its way and will overwrite us. Drop this one
                // — the new request owns the `isGeocoding` flag.
                guard !Task.isCancelled, self.coordinates == coords else { return }
                self.address = resolved
                self.geocodingError = nil
                self.isGeocoding = false
            } catch let error as Location.GeocodingError {
                guard !Task.isCancelled, self.coordinates == coords else { return }
                self.geocodingError = error
                self.isGeocoding = false
            } catch {
                guard !Task.isCancelled, self.coordinates == coords else { return }
                self.geocodingError = .unknown(message: String(describing: error))
                self.isGeocoding = false
            }
        }
    }

    // MARK: - Nearby POIs pipeline

    private func scheduleNearbyPOIs(immediate: Bool) {
        let center = coordinates
        let halfSpan = viewportHalfSpanMeters

        // C100b: keep the cached list on micro-pans / minor zoom
        // tweaks so POIs don't flicker out of existence while the
        // user is trying to tap "Choose nearby". Still re-run snap
        // against the cache — the pin may have moved onto a venue.
        if !immediate,
           !LocationDetailPOIPolicy.shouldRefetchPOIs(
               lastCenter: lastFetchedCenter,
               lastHalfSpanMeters: lastFetchedHalfSpanMeters,
               newCenter: center,
               newHalfSpanMeters: halfSpan
           ) {
            _ = attemptSnapToPOI()
            return
        }

        poiTask?.cancel()
        isLoadingPOIs = true
        let locale = self.locale
        let debounce = immediate ? .zero : poiDebounce
        poiTask = Task { [weak self] in
            if debounce > .zero {
                try? await Task.sleep(for: debounce)
            }
            guard let self else { return }
            guard !Task.isCancelled else { return }
            do {
                let pois = try await self.nearbyPOIService.search(
                    in: Location.BoundingBox(center: center, spanMeters: halfSpan),
                    locale: locale,
                    limit: 20
                )
                guard !Task.isCancelled else { return }
                // Stale-result guard — the user may have panned far
                // enough during the debounce that this batch is
                // for a completely different region. Compare what
                // we asked for against what's current; tolerate a
                // small drift (1km) so a mid-fetch micro-pan
                // doesn't throw a perfectly good batch away.
                if self.coordinates.distance(to: center) > 1_000 {
                    return
                }
                self.nearbyPOIs = LocationDetailPOIPolicy.mergePOIs(
                    existing: self.nearbyPOIs,
                    incoming: pois,
                    viewportCenter: center,
                    halfSpanMeters: halfSpan
                )
                self.lastFetchedCenter = center
                self.lastFetchedHalfSpanMeters = halfSpan
                self.isLoadingPOIs = false
                _ = self.attemptSnapToPOI()
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingPOIs = false
                // POI errors are silent — the map still works fine
                // without them, and we don't want a flaky network
                // banner stealing focus from the pin-drop UX.
            }
        }
    }

    /// If the current pin is within `poiSnapRadiusMeters` of any
    /// loaded POI, treats that POI as the picked location: address
    /// card swaps to its name + address and `selectedPOIID` is
    /// updated. Returns `true` when a snap fired.
    @discardableResult
    private func attemptSnapToPOI() -> Bool {
        guard !nearbyPOIs.isEmpty else { return false }
        let pin = coordinates
        let candidate = nearbyPOIs
            .map { (poi: $0, distance: pin.distance(to: $0.coordinates)) }
            .filter { $0.distance <= Self.poiSnapRadiusMeters }
            .min(by: { $0.distance < $1.distance })
        guard let candidate else { return false }
        let poi = candidate.poi
        // Already snapped to this POI? Nothing to do.
        if selectedPOIID == poi.id, address?.pointOfInterestName == poi.name {
            return true
        }
        address = Location.GeocodedAddress(
            formattedAddress: poi.address,
            cityName: poi.cityName,
            countryCode: poi.countryCode,
            countryName: nil,
            pointOfInterestName: poi.name
        )
        selectedPOIID = poi.id
        snappedPOICategory = poi.category
        pickedMapItemID = poi.mapItemID
        geocodingError = nil
        return true
    }
}

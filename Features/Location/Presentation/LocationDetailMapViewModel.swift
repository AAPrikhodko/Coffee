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
    private let placeTypeID: String
    private let geocodeDebounce: Duration
    private let locale: Locale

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

    // MARK: - Tasks

    private var geocodeTask: Task<Void, Never>?
    private var locateTask: Task<Void, Never>?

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
    public init(
        initialCoordinates: Location.Coordinates,
        placeTypeID: String,
        geocodingService: Location.GeocodingService,
        currentLocationProvider: Location.CurrentLocationProvider,
        geocodeDebounce: Duration = .milliseconds(500),
        locale: Locale = .current
    ) {
        self.coordinates = initialCoordinates
        self.placeTypeID = placeTypeID
        self.geocodingService = geocodingService
        self.currentLocationProvider = currentLocationProvider
        self.geocodeDebounce = geocodeDebounce
        self.locale = locale
    }

    // MARK: - Lifecycle

    /// Kicks off the first reverse-geocoding pass. Call once from the
    /// View's `.task` modifier so the address renders without
    /// waiting for a camera move.
    public func start() {
        scheduleGeocode(for: coordinates, immediate: true)
    }

    // MARK: - Intents — coordinates

    /// Called by the View when the map camera idles.
    ///
    /// Cheap to call repeatedly: the previous geocode task is
    /// cancelled, and a new debounce window is scheduled.
    public func setCoordinates(_ new: Location.Coordinates) {
        guard new != coordinates else { return }
        coordinates = new
        // Optimistically clear the error — the user is panning past it.
        geocodingError = nil
        scheduleGeocode(for: new, immediate: false)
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
    /// Returns `false` if the address is still loading — the View
    /// disables the "Select" button on `canSelect`, so this guard
    /// is only hit for programmatic mis-use.
    @discardableResult
    public func select() -> Bool {
        guard let address else { return false }
        let place = Location.Place(
            name: address.pointOfInterestName,
            coordinates: coordinates,
            address: address.formattedAddress,
            cityName: address.cityName,
            countryCode: address.countryCode,
            placeTypeID: placeTypeID
        )
        selectedPlace = place
        return true
    }

    /// View binding helper: enabled once we have an address to
    /// associate with the pin.
    public var canSelect: Bool {
        address != nil && !isGeocoding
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
            guard !Task.isCancelled, let self else { return }
            do {
                let resolved = try await self.geocodingService.reverseGeocode(
                    coordinates: coords,
                    locale: locale
                )
                guard !Task.isCancelled else { return }
                // Stale-result guard: if the user kept panning, our
                // `coordinates` will already differ; a newer request
                // is on its way and will overwrite us. Drop this one.
                guard self.coordinates == coords else { return }
                self.address = resolved
                self.geocodingError = nil
                self.isGeocoding = false
            } catch let error as Location.GeocodingError {
                guard !Task.isCancelled else { return }
                guard self.coordinates == coords else { return }
                self.geocodingError = error
                self.isGeocoding = false
            } catch {
                guard !Task.isCancelled else { return }
                guard self.coordinates == coords else { return }
                self.geocodingError = .unknown(message: String(describing: error))
                self.isGeocoding = false
            }
        }
    }
}

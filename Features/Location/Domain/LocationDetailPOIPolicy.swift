import Foundation

/// Pure-core POI cache + refetch rules for the detail-map picker
/// (C100b — Yandex Go-style centre-pin paradigm).
///
/// The map no longer renders custom POI dots; these POIs feed
/// auto-snap and the "Choose nearby" sheet only. Keeping the policy
/// in a testable enum avoids growing `LocationDetailMapViewModel`.
enum LocationDetailPOIPolicy {

    /// Pan threshold as a fraction of the last viewport half-span.
    /// Refetch when the pin centre moves farther than this.
    static let panRefetchFraction: Double = 0.30

    /// Relative zoom change that triggers a refetch (|Δspan| / span).
    static let zoomRefetchFraction: Double = 0.40

    /// Maximum POIs retained after merge (memory + sheet UX cap).
    static let mergedPOICap: Int = 50

    /// Drop merged POIs farther than `2 × halfSpan` from the pin.
    static let retentionHalfSpanMultiplier: Double = 2.0

    /// Whether a debounced POI lookup should hit the network again.
    ///
    /// - `lastCenter` / `lastHalfSpanMeters` are `nil` on the first
    ///   fetch (always refetch).
    /// - Small pans inside the same neighbourhood keep the cached
    ///   list so a POI the user is about to tap doesn't vanish when
    ///   they nudge the map for a better view.
    static func shouldRefetchPOIs(
        lastCenter: Location.Coordinates?,
        lastHalfSpanMeters: Double?,
        newCenter: Location.Coordinates,
        newHalfSpanMeters: Double
    ) -> Bool {
        guard let lastCenter, let lastSpan = lastHalfSpanMeters, lastSpan > 0 else {
            return true
        }
        let panDistance = newCenter.distance(to: lastCenter)
        let zoomDelta = abs(newHalfSpanMeters - lastSpan) / lastSpan
        return panDistance > lastSpan * panRefetchFraction
            || zoomDelta > zoomRefetchFraction
    }

    /// Stable dedupe key — MapKit may mint fresh `UUID`s for the
    /// same venue across fetches, so identity is name + rounded coords.
    static func stableKey(for poi: Location.NearbyPOI) -> String {
        stableKey(name: poi.name, coordinates: poi.coordinates)
    }

    /// Same key for a saved place, so a café the user has logged
    /// before can be matched against a freshly fetched MapKit POI.
    /// Falls back to the address when the place carries no name —
    /// two distinct pins on the same pavement then stay distinct.
    static func stableKey(for place: Location.Place) -> String {
        stableKey(name: place.name ?? place.address, coordinates: place.coordinates)
    }

    /// ~110 m of latitude per 0.001°, which is the resolution at
    /// which "the same venue" and "two doors down" stop being
    /// distinguishable for our purposes.
    private static func stableKey(name: String, coordinates: Location.Coordinates) -> String {
        let lat = (coordinates.latitude * 1_000).rounded() / 1_000
        let lon = (coordinates.longitude * 1_000).rounded() / 1_000
        return "\(name.lowercased())|\(lat)|\(lon)"
    }

    /// Union `existing` with `incoming`, preferring newer entries on
    /// collision, then prune to the viewport retention disc and cap.
    static func mergePOIs(
        existing: [Location.NearbyPOI],
        incoming: [Location.NearbyPOI],
        viewportCenter: Location.Coordinates,
        halfSpanMeters: Double,
        maxCount: Int = mergedPOICap
    ) -> [Location.NearbyPOI] {
        var table: [String: Location.NearbyPOI] = [:]
        table.reserveCapacity(existing.count + incoming.count)
        for poi in existing {
            table[stableKey(for: poi)] = poi
        }
        for poi in incoming {
            table[stableKey(for: poi)] = poi
        }
        let maxDistance = halfSpanMeters * retentionHalfSpanMultiplier
        return table.values
            .filter { viewportCenter.distance(to: $0.coordinates) <= maxDistance }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(maxCount)
            .map { $0 }
    }

    /// Maximum "your places" rows offered above the MapKit results.
    static let recentPlacesCap: Int = 5

    /// Places the user has logged before that fall inside what they
    /// are currently looking at (C100c).
    ///
    /// Scoped to the viewport on purpose. A global "recents" list
    /// would be a teleport control disguised as a picker: tapping
    /// "Home café" while looking at Lisbon would silently move the
    /// pin to Berlin. In-viewport only means the section answers one
    /// question — "is this somewhere I've had coffee before?" — and
    /// stays empty (hidden) the rest of the time.
    ///
    /// Anything MapKit already returned is dropped, so a venue never
    /// shows up twice under two headers.
    static func nearbyRecentPlaces(
        from places: [Location.Place],
        viewportCenter: Location.Coordinates,
        halfSpanMeters: Double,
        excluding pois: [Location.NearbyPOI],
        maxCount: Int = recentPlacesCap
    ) -> [Location.Place] {
        guard halfSpanMeters > 0 else { return [] }
        let poiKeys = Set(pois.map(stableKey(for:)))
        var seen: Set<String> = []
        var candidates: [(place: Location.Place, distance: Double)] = []

        for place in places {
            let key = stableKey(for: place)
            guard !poiKeys.contains(key), seen.insert(key).inserted else { continue }
            let distance = viewportCenter.distance(to: place.coordinates)
            guard distance <= halfSpanMeters else { continue }
            candidates.append((place, distance))
        }

        return candidates
            .sorted { $0.distance < $1.distance }
            .prefix(maxCount)
            .map(\.place)
    }
}

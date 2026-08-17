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
        let lat = (poi.coordinates.latitude * 1_000).rounded() / 1_000
        let lon = (poi.coordinates.longitude * 1_000).rounded() / 1_000
        return "\(poi.name.lowercased())|\(lat)|\(lon)"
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
}

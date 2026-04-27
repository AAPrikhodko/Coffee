import Foundation

/// A drink size from the bundled catalog. Sizes are pure volume buckets
/// in millilitres — no localised free-form names, the displayName is
/// formatted on demand via `MeasurementFormatter` so iOS handles plurals
/// and unit symbols (`100 ml` / `100 мл` / `100 ml`) per locale.
///
/// Named `CatalogDrinkSize` to coexist with the legacy `Model/DrinkSize`
/// enum during Phase 2 transition.
public struct CatalogDrinkSize: Equatable, Hashable, Identifiable, Codable, Sendable {
    /// Stable id (`"ml100"`, `"ml150"`, ...) used as a foreign key in
    /// records. Storing both the id and the volume is intentional: ids
    /// stay stable across catalog versions even if we adjust which
    /// volumes are exposed.
    public let id: String

    /// Volume in millilitres (`Int` per Phase 0.3 — no fractional ml).
    public let volumeML: Int

    /// Reserved for the freemium split. Phase 2 always stores `false`.
    public let isPremium: Bool

    public init(id: String, volumeML: Int, isPremium: Bool) {
        self.id = id
        self.volumeML = volumeML
        self.isPremium = isPremium
    }
}

extension CatalogDrinkSize {
    /// Locale-aware display name like `100 ml` (en) or `100 мл` (ru).
    /// Uses iOS' built-in `MeasurementFormatter` so we never need to
    /// translate "ml" by hand.
    public var displayName: String {
        let measurement = Measurement<UnitVolume>(value: Double(volumeML), unit: .milliliters)
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}

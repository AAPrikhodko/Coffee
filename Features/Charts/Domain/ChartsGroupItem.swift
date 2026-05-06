import Foundation

/// One row in the donut / bar / list under the Charts chart.
///
/// Produced by `ChartsStats.compute(...)`. Carries enough data for
/// the UI to render the row, the donut sector, and the bar mark
/// without doing any aggregation of its own.
///
/// Identity
/// --------
///
/// `id` is the stable Dictionary-grouping key (`drinkTypeID` /
/// `countryCode` / `cityName`) for filterable groups, or
/// `ChartsGroupItem.unknownID` for the "no value" bucket of records
/// that don't carry the requested grouping field. Using the key as
/// `id` keeps SwiftUI's `ForEach` happy without an extra UUID round-
/// trip and matches the value the UI needs for its `onTap` handler.
public struct ChartsGroupItem: Identifiable, Equatable, Hashable, Sendable {

    /// Sentinel used as `id` when the group represents records
    /// without the grouping field (e.g. records with no
    /// `place.countryCode`). Picked so it can never collide with a
    /// real `drinkTypeID` / country code / city name.
    public static let unknownID: String = "<unknown>"

    /// Stable identifier — see `unknownID` for the "missing value"
    /// case.
    public let id: String

    /// Stable filter key for tap-to-drill-down. `nil` for the
    /// "Unknown" group: those records are countable but not
    /// filterable (we don't want a `"?"` chip leaking into the chip
    /// row).
    public let filterValue: String?

    /// Aggregated metric value for this group, in the units of
    /// `measure`:
    ///
    /// - `.spent` — Decimal amount in the base currency (sum of
    ///   converted prices).
    /// - `.cups` — record count, expressed as Decimal so all three
    ///   measures share the same numeric type.
    /// - `.liters` — sum of `volumeML / 1000`, as Decimal.
    public let value: Decimal

    /// Records assigned to this group, regardless of whether their
    /// individual measure could be computed. Always `>= 1` (empty
    /// groups are filtered out before items are returned).
    public let recordCount: Int

    /// Group share of the chart total, in `0...100`. `0` for any
    /// item when the chart total is zero (avoids `NaN` propagating
    /// into Swift Charts).
    public let percent: Double

    public init(
        id: String,
        filterValue: String?,
        value: Decimal,
        recordCount: Int,
        percent: Double
    ) {
        self.id = id
        self.filterValue = filterValue
        self.value = value
        self.recordCount = recordCount
        self.percent = percent
    }
}

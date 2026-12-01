import Foundation

/// One-shot snapshot of everything the Charts tab renders for the
/// current period × filters × measure × groupBy.
///
/// Computed once per observation tick by `ChartsViewModel` (C42) via
/// `ChartsStats.compute(...)`. Value type, `Equatable` so SwiftUI
/// only re-renders when the numbers genuinely change.
///
/// Three counters that aren't redundant
/// ------------------------------------
///
/// - `totalValue` — the chart's hero number. Sum of `items[*].value`.
/// - `recordsInPeriod` — every record matching `period × filters`,
///   regardless of whether it could be measured. Drives "X records"
///   labels and the empty-state predicate ("no records in period").
/// - `unconvertedRecordsCount` — records counted toward
///   `recordsInPeriod` whose individual measure couldn't be computed:
///   FX-conversion failures for `.spent`, missing `volumeML` for
///   `.liters`, never anything for `.cups`. Drives the "+N not
///   measured" disclosure under the chart so totals don't appear to
///   silently lie.
public struct ChartsStats: Equatable, Sendable {

    /// Aggregate of `measure` across `items`. Always non-negative.
    /// For `.spent` it's the converted amount in `baseCurrencyCode`;
    /// for `.cups` it's the integer count cast to Decimal; for
    /// `.liters` it's the volume in litres.
    public let totalValue: Decimal

    /// Currency code the `.spent` total is expressed in. For `.cups`
    /// and `.liters` this carries through the caller's choice
    /// unchanged but isn't user-meaningful — UI inspects `measure`
    /// to decide the format.
    public let baseCurrencyCode: String

    /// Measure used to compute `totalValue` and `items[*].value`.
    /// Echoed here so downstream UI doesn't have to thread it
    /// alongside the stats struct.
    public let measure: ChartsMeasure

    /// Group-by axis used to bucket `items`. Like `measure`, echoed
    /// for downstream convenience.
    public let groupBy: ChartsGroupBy

    /// One row per non-empty group, sorted by `value` descending and
    /// then by `recordCount` descending — the donut and the list
    /// share the same ordering.
    public let items: [ChartsGroupItem]

    /// Records that fell inside `period × filters`, counted exactly
    /// (no FX dependence). Equals `items.reduce(0) { $0 + $1.recordCount }`
    /// invariantly.
    public let recordsInPeriod: Int

    /// Records counted in `recordsInPeriod` whose individual measure
    /// couldn't be computed — see the type-level "+N not measured"
    /// note. Always `0` for `.cups`.
    public let unconvertedRecordsCount: Int

    /// `true` when part of a `.spent` total came from another currency
    /// through today's FX rate (C109) — the hero then says so. Zero
    /// amounts don't count: a free cup needs no rate.
    public let hasConvertedAmounts: Bool

    public init(
        totalValue: Decimal,
        baseCurrencyCode: String,
        measure: ChartsMeasure,
        groupBy: ChartsGroupBy,
        items: [ChartsGroupItem],
        recordsInPeriod: Int,
        unconvertedRecordsCount: Int,
        hasConvertedAmounts: Bool = false
    ) {
        self.totalValue = totalValue
        self.baseCurrencyCode = baseCurrencyCode
        self.measure = measure
        self.groupBy = groupBy
        self.items = items
        self.recordsInPeriod = recordsInPeriod
        self.unconvertedRecordsCount = unconvertedRecordsCount
        self.hasConvertedAmounts = hasConvertedAmounts
    }

    /// Empty-state seed used by `ChartsViewModel` before its first
    /// observation tick lands. Picking sensible defaults here (rather
    /// than nil-typing the whole struct) keeps the view's body free of
    /// `if let`-ladders.
    public static func empty(
        baseCurrencyCode: String,
        measure: ChartsMeasure,
        groupBy: ChartsGroupBy
    ) -> ChartsStats {
        ChartsStats(
            totalValue: 0,
            baseCurrencyCode: baseCurrencyCode,
            measure: measure,
            groupBy: groupBy,
            items: [],
            recordsInPeriod: 0,
            unconvertedRecordsCount: 0
        )
    }

    // MARK: - Total as Money (for .spent)

    /// Convenience that wraps `totalValue` into `Money` when the
    /// measure is `.spent`. For `.cups` / `.liters` returns `nil` —
    /// those measures aren't currency-shaped.
    public var totalAsMoney: Money? {
        guard measure == .spent else { return nil }
        return Money(amount: totalValue, currencyCode: baseCurrencyCode)
    }
}

// MARK: - compute(...)

extension ChartsStats {

    /// Pure aggregator. Lives here (not on the view-model) so unit
    /// tests can pin every input — period, filters, measure,
    /// group-by, FX, currency, calendar, registration date, resolver
    /// — without touching SwiftUI or async machinery.
    ///
    /// Pipeline
    /// --------
    ///
    /// 1. Resolve `period` to a concrete `DateInterval` (capping on
    ///    `now`, flooring on `registeredAt`).
    /// 2. Filter records to those whose `date` falls inside the
    ///    interval **and** that pass every active filter.
    /// 3. Bucket the remaining records by `groupBy`. Records missing
    ///    the grouping field land in a non-tappable "Unknown" group.
    /// 4. Compute each record's contribution to `measure`. FX
    ///    failure (for `.spent`) or missing `volumeML` (for `.liters`)
    ///    leaves the contribution at zero and bumps
    ///    `unconvertedRecordsCount`.
    /// 5. Materialise each non-empty group into a `ChartsGroupItem`
    ///    with its share of the chart total. Sort descending by
    ///    value, then by record count, then by id — three keys for
    ///    determinism so test snapshots stay stable across runs.
    ///
    /// All counters are computed in a single pass over `records`;
    /// later sort + percent passes are over the (much smaller) set
    /// of groups.
    public static func compute(
        records: [Record],
        period: ChartsPeriod,
        registeredAt: Date,
        now: Date,
        calendar: Calendar = .current,
        activeFilters: [ChartsFilter] = [],
        measure: ChartsMeasure,
        groupBy: ChartsGroupBy,
        baseCurrencyCode: String,
        fxSnapshot: FXSnapshot?,
        resolver: ChartsResolver,
        cityIndex: CityIndex? = nil
    ) -> ChartsStats {

        let base = baseCurrencyCode.uppercased()
        // City grouping and the city filter work on merged city ids
        // (C132), so "Paris" and "Париж" are one bucket.
        let cities = cityIndex ?? CityIndex.build(records: records, now: now)
        let interval = period.interval(now: now, registeredAt: registeredAt, calendar: calendar)

        // Pre-bucket the active filters into single-kind sets so
        // the per-record check is two hash lookups rather than O(F)
        // iteration. Same-kind filters are folded by replacement
        // upstream (`ChartsFilterEngine.applyingFilter`), so the
        // sets carry at most one element today — but treating them
        // as sets keeps the door open for "OR" multi-select later
        // without rewriting compute().
        let drinkTypeFilters = Set(activeFilters.filter { $0.kind == .drinkType }.map(\.value))
        let countryFilters = Set(activeFilters.filter { $0.kind == .country }.map { $0.value.uppercased() })
        let cityFilters = Set(activeFilters.filter { $0.kind == .city }.map {
            cities.resolveCityFilterValue($0.value) ?? $0.value
        })

        // Mutable accumulators. Each entry maps a group key to its
        // running (recordCount, value, hasUnmeasured) tuple. We
        // separate `value` from `recordCount` so an unmeasured
        // record still bumps the count but not the value.
        var groups: [String: GroupAccumulator] = [:]
        var recordsInPeriod = 0
        var unconverted = 0
        var hasConverted = false

        for record in records {
            // Period membership.
            guard interval.contains(record.date) else { continue }

            // Filter membership. Country filter compares uppercased
            // because storage normalises codes to uppercase but
            // hand-built filter values may not.
            if !drinkTypeFilters.isEmpty && !drinkTypeFilters.contains(record.drinkTypeID) {
                continue
            }
            if !countryFilters.isEmpty {
                let code = (record.place.countryCode ?? "").uppercased()
                guard !code.isEmpty, countryFilters.contains(code) else { continue }
            }
            if !cityFilters.isEmpty {
                guard let city = cities.cityID(forRecordID: record.id),
                      cityFilters.contains(city) else { continue }
            }

            recordsInPeriod += 1

            // Group key + tappable filter value for this record's
            // bucket on the chosen axis.
            let bucket = bucketKey(for: record, groupBy: groupBy, cities: cities)

            // Measure contribution. Failure paths bump
            // `unconverted` and leave value-contribution nil.
            let contribution: Decimal? = {
                switch measure {
                case .cups:
                    return 1
                case .spent:
                    if record.price.currencyCode == base {
                        return record.price.amount
                    }
                    if let fxSnapshot,
                       let converted = fxSnapshot.convert(record.price, to: base) {
                        if record.price.amount != 0 { hasConverted = true }
                        return converted.amount
                    }
                    return nil
                case .liters:
                    guard let ml = resolver.volumeML(record.drinkSizeID) else {
                        return nil
                    }
                    // Decimal arithmetic only — `Decimal(ml) / 1000`
                    // keeps three significant digits without Double
                    // rounding (`350 / 1000 = 0.35` exactly).
                    return Decimal(ml) / Decimal(1000)
                }
            }()

            var accumulator = groups[bucket.key, default: GroupAccumulator(filterValue: bucket.filterValue)]
            accumulator.recordCount += 1
            if let contribution {
                accumulator.value += contribution
            } else {
                unconverted += 1
            }
            groups[bucket.key] = accumulator
        }

        // Total = sum of values across groups (ignores groups that
        // contributed only via record count — those add zero anyway).
        let totalValue = groups.values.reduce(Decimal(0)) { $0 + $1.value }

        // Build items with percent share. `percent` falls back to 0
        // when the total is zero so Swift Charts doesn't ingest NaN.
        let items: [ChartsGroupItem] = groups.map { key, acc in
            let percent: Double
            if totalValue == 0 {
                percent = 0
            } else {
                let ratio = NSDecimalNumber(decimal: acc.value).doubleValue
                    / NSDecimalNumber(decimal: totalValue).doubleValue
                percent = ratio * 100
            }
            return ChartsGroupItem(
                id: key,
                filterValue: acc.filterValue,
                value: acc.value,
                recordCount: acc.recordCount,
                percent: percent
            )
        }

        // Stable sort: value desc, then recordCount desc, then id
        // asc. The third key is a determinism anchor for tests —
        // two groups with identical value/count would otherwise
        // appear in `Dictionary`-iteration order.
        let sorted = items.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            if lhs.recordCount != rhs.recordCount { return lhs.recordCount > rhs.recordCount }
            return lhs.id < rhs.id
        }

        return ChartsStats(
            totalValue: totalValue,
            baseCurrencyCode: base,
            measure: measure,
            groupBy: groupBy,
            items: sorted,
            recordsInPeriod: recordsInPeriod,
            unconvertedRecordsCount: unconverted,
            hasConvertedAmounts: hasConverted
        )
    }

    // MARK: - Internals

    fileprivate struct GroupAccumulator {
        var recordCount: Int = 0
        var value: Decimal = 0
        let filterValue: String?
    }

    /// Resolves the dictionary key + filter value for a record on the
    /// given axis. Records missing the grouping field land in the
    /// shared `unknownID` bucket with a `nil` filter value (non-
    /// tappable in the UI).
    fileprivate static func bucketKey(
        for record: Record,
        groupBy: ChartsGroupBy,
        cities: CityIndex
    ) -> (key: String, filterValue: String?) {
        switch groupBy {
        case .drinkType:
            // drinkTypeID is required on Record, never empty — but
            // we defensively treat empty as Unknown rather than
            // letting it become a zero-width chip.
            let id = record.drinkTypeID
            if id.isEmpty {
                return (ChartsGroupItem.unknownID, nil)
            }
            return (id, id)
        case .country:
            guard let code = record.place.countryCode?.uppercased(), !code.isEmpty else {
                return (ChartsGroupItem.unknownID, nil)
            }
            return (code, code)
        case .city:
            guard let city = cities.cityID(forRecordID: record.id) else {
                return (ChartsGroupItem.unknownID, nil)
            }
            return (city, city)
        }
    }
}

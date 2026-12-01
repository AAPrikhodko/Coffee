import Foundation

/// Pure record-filtering helper that powers the C49 records sheet.
///
/// The sheet opens from the hero card's "N записей" badge tap. The
/// number on that badge is `selectedItem?.recordCount ?? stats.recordsInPeriod`,
/// which means the sheet's row count must match **exactly** — anything
/// else and the user sees "6 записей" on the badge, opens the sheet,
/// and counts seven rows. To guarantee that we replay the same
/// filtering pipeline `ChartsStats.compute(...)` uses, plus an extra
/// "selected sector" filter when the donut/list has a sector
/// highlighted.
///
/// The function is `static` and value-in/value-out — same shape as
/// `ChartsFilterEngine`. The view-model wraps it in a thin
/// `recordsForSheet(selectedItemID:)` adapter that threads its
/// current state.
///
/// ## Sort order
///
/// Newest first by `record.date`, ties broken by record `id` so the
/// list is deterministic even when two records share the exact same
/// date string (e.g. two espressos at 14:32 imported from a CSV).
/// Apple Health Steps + Wallet Transactions both use newest-first
/// without sub-sectioning, which matches our spec.
public enum ChartsRecordsQuery {

    /// Identifies which sector / list-row is currently highlighted on
    /// the chart. When set, the sheet narrows the records to that
    /// bucket on top of the period × `activeFilters` slice.
    ///
    /// `filterValue == nil` means the **Unknown** bucket — records
    /// that lack the grouping field for `groupBy` (e.g. a record
    /// with `place.countryCode == nil` when `groupBy == .country`).
    /// In that case we filter for records whose axis value is
    /// nil/empty rather than equal to a literal string.
    public struct Selection: Equatable, Sendable {
        public let groupBy: ChartsGroupBy
        public let filterValue: String?

        public init(groupBy: ChartsGroupBy, filterValue: String?) {
            self.groupBy = groupBy
            self.filterValue = filterValue
        }
    }

    /// Returns the records the sheet should display.
    ///
    /// - Parameters:
    ///   - all: Full record set, unfiltered. The VM's
    ///     `records` is the production source.
    ///   - period: The active period — same value the chart's
    ///     `recordsInPeriod` was computed against.
    ///   - registeredAt: Account creation date, threaded into
    ///     `period.interval(...)` for the registration floor.
    ///   - now: Wall-clock seam.
    ///   - calendar: Calendar seam.
    ///   - activeFilters: Chip-strip filters in their normalised
    ///     form (the VM stores them already normalised).
    ///   - selection: Sector / list-row selection, if any.
    /// - Returns: Records matching every constraint, sorted newest
    ///   first.
    public static func recordsForSheet(
        all records: [Record],
        period: ChartsPeriod,
        registeredAt: Date,
        now: Date,
        calendar: Calendar,
        activeFilters: [ChartsFilter],
        selection: Selection?,
        cityIndex: CityIndex? = nil
    ) -> [Record] {
        let cities = cityIndex ?? CityIndex.build(records: records, now: now)
        let interval = period.interval(
            now: now,
            registeredAt: registeredAt,
            calendar: calendar
        )

        // Bucket the active filters into per-kind sets so the
        // per-record check is a small number of hash lookups
        // rather than O(F) iteration. Mirrors the layout in
        // `ChartsStats.compute` so the two stay in lockstep.
        let drinkTypeFilters = Set(activeFilters
            .filter { $0.kind == .drinkType }
            .map(\.value))
        let countryFilters = Set(activeFilters
            .filter { $0.kind == .country }
            .map { $0.value.uppercased() })
        let cityFilters = Set(activeFilters
            .filter { $0.kind == .city }
            .map { cities.resolveCityFilterValue($0.value) ?? $0.value })

        let filtered = records.filter { record in
            // 1. Period membership.
            guard interval.contains(record.date) else { return false }

            // 2. Chip-strip filters.
            if !drinkTypeFilters.isEmpty,
               !drinkTypeFilters.contains(record.drinkTypeID) {
                return false
            }
            if !countryFilters.isEmpty {
                let code = (record.place.countryCode ?? "").uppercased()
                guard !code.isEmpty, countryFilters.contains(code) else {
                    return false
                }
            }
            if !cityFilters.isEmpty {
                guard let city = cities.cityID(forRecordID: record.id),
                      cityFilters.contains(city) else {
                    return false
                }
            }

            // 3. Sector selection (if any).
            if let selection {
                guard matches(record: record, selection: selection, cities: cities) else {
                    return false
                }
            }
            return true
        }

        // Sort newest first; tie-break by id so callers get a
        // stable order across runs (matters for snapshot tests
        // and for SwiftUI's `ForEach(_, id: \.id)` diffing).
        return filtered.sorted { lhs, rhs in
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Returns `true` iff `record`'s value on `selection.groupBy`
    /// matches `selection.filterValue` (or — when `filterValue` is
    /// `nil` — the record sits in the Unknown bucket on that axis).
    private static func matches(
        record: Record,
        selection: Selection,
        cities: CityIndex
    ) -> Bool {
        switch selection.groupBy {
        case .drinkType:
            // drinkTypeID is required on Record; treat empty as
            // Unknown defensively (same defence ChartsStats does).
            let id = record.drinkTypeID
            if let want = selection.filterValue {
                return !id.isEmpty && id == want
            }
            return id.isEmpty
        case .country:
            let code = record.place.countryCode?.uppercased() ?? ""
            if let want = selection.filterValue?.uppercased() {
                return !code.isEmpty && code == want
            }
            return code.isEmpty
        case .city:
            let city = cities.cityID(forRecordID: record.id)
            if let want = selection.filterValue {
                return city == want
            }
            return city == nil
        }
    }
}

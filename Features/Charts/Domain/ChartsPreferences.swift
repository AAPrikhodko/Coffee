import Foundation

/// Snapshot of every Charts UI setting that survives across app
/// launches.
///
/// Why a struct instead of individual `String` keys
/// ------------------------------------------------
///
/// We persist atomically: every change rewrites the whole struct as
/// one JSON blob. Splitting into per-property `UserDefaults` keys
/// would let two settings drift out of sync if the app is killed
/// between writes (period changed but groupBy save crashed); a
/// single blob round-trips as a unit. The blob is tiny (a few hundred
/// bytes) so write amplification doesn't matter.
///
/// `nil` values mean "user hasn't picked yet — VM applies its own
/// default and may re-derive smart defaults from records". An empty
/// `activeFilters` list means "no filters applied" (which is the
/// regular state, not a missing one).
public struct ChartsPreferenceState: Equatable, Sendable, Codable {

    public var period: ChartsPeriod?
    public var measure: ChartsMeasure?
    public var groupBy: ChartsGroupBy?
    public var chartType: ChartsChartType?
    public var activeFilters: [ChartsFilter]

    public init(
        period: ChartsPeriod? = nil,
        measure: ChartsMeasure? = nil,
        groupBy: ChartsGroupBy? = nil,
        chartType: ChartsChartType? = nil,
        activeFilters: [ChartsFilter] = []
    ) {
        self.period = period
        self.measure = measure
        self.groupBy = groupBy
        self.chartType = chartType
        self.activeFilters = activeFilters
    }

    /// Default starting state — all flags `nil` so the VM can apply
    /// its own defaults and the smart-default-period logic.
    public static let empty = ChartsPreferenceState()
}

/// Read/write side of the Charts preference blob.
///
/// Behind the protocol so the view-model is testable without
/// touching `UserDefaults`. Two implementations ship today:
/// `UserDefaultsChartsPreferences` (production) and
/// `InMemoryChartsPreferences` (tests / previews).
///
/// All operations are synchronous because the production path is
/// just a `UserDefaults.data(forKey:)` round-trip — fast on every
/// device, no need to colour the call sites with `async`. The
/// protocol is `Sendable` so the view-model can pass it across
/// actor hops without warnings.
public protocol ChartsPreferences: AnyObject, Sendable {
    func loadAll() -> ChartsPreferenceState
    func save(_ state: ChartsPreferenceState)
}

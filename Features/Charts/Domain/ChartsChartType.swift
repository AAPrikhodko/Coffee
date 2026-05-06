import Foundation

/// Visual representation the user picked under the chart hero.
///
/// Two values today, both materialised in C45 / C46. Persisted by
/// `ChartsPreferences` so the user's choice survives across launches
/// — the chart type is genuinely a personal preference (some users
/// read donuts faster, others read bars), not a transient UI mode.
public enum ChartsChartType: String, CaseIterable, Hashable, Sendable, Codable {
    /// Pie / donut. Default; matches the hero rendering described in
    /// `coffee.md` section 1.
    case donut
    /// Time-series bars driven by `period.step`. Implemented in C46.
    case bar
}

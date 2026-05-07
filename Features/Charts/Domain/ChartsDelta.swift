import Foundation

/// Pure-core "current vs previous period" comparison for the Charts
/// hero (C45).
///
/// `ChartsDelta.compute(current:previous:)` is the single decision
/// point for "is this comparison worth showing?" The UI just renders
/// whatever non-nil value comes back: a positive `direction` with an
/// `abs`-of-percentage magnitude. Cases that aren't useful (no
/// previous period, zero-baseline, sub-1% noise) collapse to `nil`
/// so the hero stays calm rather than producing "↑0% vs last month"
/// strings nobody benefits from.
///
/// Why magnitude only, direction separate
/// --------------------------------------
///
/// The localised strings `charts.delta.up %lld%%` /
/// `charts.delta.down %lld%%` already encode the sign in their
/// arrow glyph, so storing the percentage as an unsigned Double
/// and the sign in `Direction` lets the formatter do its job
/// without an extra `abs()` at the call site.
public struct ChartsDelta: Equatable, Sendable {

    public enum Direction: Sendable, Equatable {
        case up
        case down
    }

    /// Always non-negative — the *magnitude* of the change in
    /// percent. Caller is expected to round (`Int(percent.rounded())`)
    /// before display.
    public let percent: Double

    public let direction: Direction

    public init(percent: Double, direction: Direction) {
        self.percent = percent
        self.direction = direction
    }

    /// Hide changes smaller than this percent (rounded to int → 0).
    /// 0.5 picks the natural threshold of "would round to 0".
    private static let hideThreshold: Double = 0.5

    /// Compute the comparative delta from a previous-period value.
    ///
    /// Returns `nil` when the comparison isn't useful:
    /// - `previous == nil` (e.g. period has no semantic predecessor —
    ///   `.allTime`, or a custom range that already starts at the
    ///   user's registration date).
    /// - `previous <= 0` (no baseline to divide by; defensive against
    ///   negative or zero totals).
    /// - The computation produces a non-finite value (NaN / inf —
    ///   shouldn't happen with `Decimal` but defended).
    /// - `|percent| < hideThreshold` (rounds to 0; nothing to say).
    public static func compute(current: Decimal, previous: Decimal?) -> ChartsDelta? {
        guard let previous else { return nil }
        guard previous > 0 else { return nil }

        let cur = NSDecimalNumber(decimal: current).doubleValue
        let prev = NSDecimalNumber(decimal: previous).doubleValue

        let raw = (cur - prev) / prev * 100
        guard raw.isFinite else { return nil }
        guard abs(raw) >= hideThreshold else { return nil }

        return ChartsDelta(
            percent: abs(raw),
            direction: raw > 0 ? .up : .down
        )
    }
}

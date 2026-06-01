import Foundation

/// One celebratory beat that can fire on a successful save (Phase 8.5
/// / C98). Six categories, each with its own threshold ladder.
///
/// Why an enum, not a struct
/// -------------------------
///
/// Each category has wildly different visual + l10n semantics — a
/// `cupTotal(100)` is "Centurion!", a `streak(7)` is "On a roll!",
/// `expensive` carries the dollar amount as the headline number. An
/// enum keeps the per-case payload exact and lets the rendering layer
/// `switch` exhaustively (compile-error if a future contributor adds
/// a 7th category and forgets to localise it).
///
/// Why "stable IDs" instead of just hashing the case
/// -------------------------------------------------
///
/// `SaveMilestoneStore` persists the set of fired milestones across
/// launches. It needs a string-shaped key (UserDefaults can't carry
/// `SaveMilestone` directly without bespoke Codable), and the key
/// must be **deterministic across app updates** — otherwise an enum
/// reorder or a Codable shape change would silently re-fire every
/// milestone the user already saw. `stableID` pins the on-disk
/// representation to a hand-chosen string ("cupTotal:100", not
/// "case_1_payload_100").
///
/// Priority
/// --------
///
/// Multiple milestones may legitimately fire on a single save —
/// e.g. a 7-day streak that also happens to be the user's 50th cup
/// + 1st save in a new country. Showing all three back-to-back is
/// the antithesis of "не надоесть"; the evaluator picks the
/// highest-priority candidate (lowest `priority` value) and we live
/// with deferring the others. `firstCup` is the strongest pull —
/// the first save is once-in-a-lifetime; `expensive` is the
/// weakest — it's a flavour beat, not a milestone of progress.
public enum SaveMilestone: Equatable, Sendable {
    /// User's very first save ever. `history.count == 1` after
    /// inserting `newRecord`. Distinct from `cupTotal(1)` so the
    /// first-cup celebration can have its own brand-voice copy
    /// without polluting the cup-total ladder.
    case firstCup

    /// Cup-count milestone. Fires on the exact thresholds in
    /// `cupTotalThresholds`; never on intermediate values.
    case cupTotal(count: Int)

    /// Consecutive-days streak (in user's locale). Fires on the
    /// exact thresholds in `streakDayThresholds`.
    case streak(days: Int)

    /// First-ever save in a new country. `total` is the ordinal
    /// number of distinct ISO country codes the user has logged in
    /// at this point (1 = first, 5 = fifth, ...). Only fires on
    /// `countryOrdinalThresholds`.
    case countryNew(code: String, total: Int)

    /// First-ever save at a new place (by `Location.Place.id`).
    /// `name` is the place's display title (used in the celebration
    /// body copy). `total` is the ordinal number of distinct places.
    case placeNew(name: String, total: Int)

    /// First-ever save in a new currency (by raw ISO code on
    /// `record.price.currencyCode`). `total` is the ordinal number
    /// of distinct currencies. Only fires on
    /// `currencyOrdinalThresholds`.
    case currencyNew(code: String, total: Int)

    /// "Pricey one!" — `record.price.amount` is at least
    /// `factor`× the median of same-currency historical records,
    /// with a minimum sample size of `expensiveMinSampleSize`. Stable
    /// ID is calendar-month-keyed (`expensive:2026-06`) so we fire at
    /// most once per month even if the user keeps splurging — same
    /// "не надоест" argument as the rest of the ladder.
    case expensive(record: Record, factor: Double)
}

// MARK: - Thresholds

extension SaveMilestone {

    /// `[10, 50, 100, 250, 500, 1000, 2000, 5000]` — the cup-count
    /// ladder. Note `1` is intentionally absent: the very first cup
    /// is `.firstCup` (different copy / hero).
    public static let cupTotalThresholds: [Int] = [
        10, 50, 100, 250, 500, 1000, 2000, 5000,
    ]

    /// `[7, 14, 30, 60, 100, 365]` — consecutive-day streak ladder.
    /// Day 1 is implicit in `.firstCup`; we don't celebrate single-day
    /// streaks separately.
    public static let streakDayThresholds: [Int] = [7, 14, 30, 60, 100, 365]

    /// `[1, 5, 10, 25]` — distinct country ordinal ladder. `1` =
    /// "first new country" (anything past the user's home country).
    public static let countryOrdinalThresholds: [Int] = [1, 5, 10, 25]

    /// `[1, 10, 50]` — distinct place ordinal ladder. Place 1 is
    /// always celebrated (alongside `firstCup` priority — first cup
    /// wins).
    public static let placeOrdinalThresholds: [Int] = [1, 10, 50]

    /// `[1, 3, 5, 10]` — distinct currency ordinal ladder.
    public static let currencyOrdinalThresholds: [Int] = [1, 3, 5, 10]

    /// Minimum prior same-currency sample size before `.expensive`
    /// can fire. Below this the "median" is statistically meaningless
    /// — we'd be calling every other coffee "expensive".
    public static let expensiveMinSampleSize: Int = 10

    /// Default factor for the `.expensive` threshold (price ≥ 2×
    /// same-currency median).
    public static let expensiveFactor: Double = 2.0
}

// MARK: - Priority

extension SaveMilestone {

    /// Lower number = higher priority. Used by `SaveMilestoneEvaluator`
    /// to pick a single milestone when multiple fire on the same save.
    /// Order rationale:
    ///
    /// 0. `firstCup` — once-in-a-lifetime, strongest emotional beat.
    /// 1. `cupTotal` — round-number progress, the spine of the ladder.
    /// 2. `streak` — habit reinforcement, more behavioural than
    ///    progress-y.
    /// 3. `countryNew` — exploration / travel theme.
    /// 4. `placeNew` — finer-grained exploration.
    /// 5. `currencyNew` — niche; usually a side-effect of country.
    /// 6. `expensive` — flavour, not progress.
    public var priority: Int {
        switch self {
        case .firstCup:    return 0
        case .cupTotal:    return 1
        case .streak:      return 2
        case .countryNew:  return 3
        case .placeNew:    return 4
        case .currencyNew: return 5
        case .expensive:   return 6
        }
    }
}

// MARK: - Stable IDs (persistence keys)

extension SaveMilestone {

    /// Deterministic on-disk key for `SaveMilestoneStore`. Hand-chosen
    /// so an enum reorder / Codable rewrite can never silently re-fire
    /// already-celebrated milestones.
    ///
    /// `expensive` is keyed by calendar month (`expensive:2026-06`)
    /// rather than record id — see the case docstring for rationale.
    public func stableID(calendar: Calendar = .current) -> String {
        switch self {
        case .firstCup:
            return "firstCup"
        case .cupTotal(let count):
            return "cupTotal:\(count)"
        case .streak(let days):
            return "streak:\(days)"
        case .countryNew(_, let total):
            return "country:\(total)"
        case .placeNew(_, let total):
            return "place:\(total)"
        case .currencyNew(_, let total):
            return "currency:\(total)"
        case .expensive(let record, _):
            let comps = calendar.dateComponents([.year, .month], from: record.date)
            let year = comps.year ?? 0
            let month = comps.month ?? 0
            return String(format: "expensive:%04d-%02d", year, month)
        }
    }
}

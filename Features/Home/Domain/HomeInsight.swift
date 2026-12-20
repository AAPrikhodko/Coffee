import Foundation

/// Canonical id for every Home v2 insight the app produces in v1
/// (C67 — see [plan](../../../../docs/phase-status.md) "Home v2
/// redesign" + coffee.md L155-L168). Like `AchievementID`, these
/// rawValues are part of the app's stable surface — UI rendering
/// switches on them, future Phase 8 persistence may key on them —
/// so renaming/reordering is a breaking change.
///
/// Why an enum + associated-values pair (and not one big struct)
/// --------------------------------------------------------------
///
/// Each insight carries a **different** payload — favouriteDrink
/// needs drinkTypeID + counts + a runner-up; biggestSpend needs a
/// `Money` + the original purchase context; currentStreak needs day
/// counts. A single struct with optional everything would be both
/// a runtime footgun (which fields apply to which kind?) and a
/// documentation black hole. Splitting the **identity** (kind) from
/// the **payload** (HomeInsight case) lets the catalog speak in
/// kinds (icon / l10n key / threshold) while the evaluator and UI
/// speak in fully-typed payloads — exhaustive `switch` in the
/// per-insight body builder will fail compilation if a new case is
/// added without UI support.
public enum HomeInsightKind: String, Hashable, Sendable, Codable, CaseIterable {
    /// Total cups ("Cups", 2026-12-20: split from the spend). Always on
    /// (minRecordsThreshold = 1).
    case lifetime

    /// Total spent in the base currency ("Spent", 2026-12-20).
    case lifetimeSpend

    /// Dominant drink type by record count, with runner-up for
    /// comparison ("Cappuccino — 14 cups, beats Americano by 8").
    case favouriteDrink

    /// Dominant city by record count (case-insensitive cityName
    /// matching). Captures "your home base" even for users who
    /// rarely travel.
    case favouriteCity

    /// The one café or map point with the most cups ("My place",
    /// 2026-12-20; it used to be the place *type*). Places are keyed
    /// like the Explorer award (`AchievementEvaluator.placeKey`), and
    /// only places with a name or an address count.
    case favouritePlace

    /// Current active streak of consecutive logging days, ending
    /// today or yesterday. Produces nothing if the last record is
    /// older than yesterday (broken streak). Also carries the
    /// user's longest-ever streak for contrast.
    case currentStreak

    /// Single most-expensive record (FX-converted to baseCurrency
    /// for cross-currency comparison). Carries both the original
    /// price (for display fidelity) and the converted amount (for
    /// "≈ $7.20").
    case biggestSpend

    /// Highest-average-rating drink type among drinks the user has
    /// rated ≥ 10 times. Avoids the "I rated a one-off espresso 5
    /// stars" inflation.
    case bestRatedDrink

    /// Dominant time-of-day bucket (morning < 11:00 / afternoon
    /// 11–17 / evening ≥ 17:00). Produced only when one bucket
    /// exceeds 50 % share — otherwise the insight is uninteresting.
    case timeOfDayPattern

    /// The single most-recent record (C71). Always present once the
    /// user has at least one record. Unlike the other kinds, this is
    /// not an aggregate / pattern — it's a punctual "here's what you
    /// just did" snapshot. Rendered separately from the priority-
    /// ranked grid (see `HomeView.insightZone` — full-width footer
    /// tile below the grid) so the Home v2 layout has three clear
    /// roles: hero (narrative), grid (patterns), latest (action).
    case latestSip
}

/// One narrative fact about the user, ready to render in the Home v2
/// hero or grid (C67 baseline — UI integration is C70). Returned by
/// `HomeInsightEvaluator.evaluate(...)` as a typed snapshot.
///
/// Cases are mutually-exclusive — at most one of each `kind` ever
/// appears in the evaluator output (mirrors `Achievement`'s
/// "at most one per id" invariant). This lets `Identifiable.id`
/// safely be the kind itself, which in turn makes SwiftUI's
/// `ForEach($homeInsights) { insight in … }` stable across
/// re-evaluations: a `.favouriteDrink` insight whose drink id
/// changes from cappuccino to latte updates in place rather than
/// jump-cutting via remove + insert.
///
/// Why payload includes runner-up / longest-ever / unconverted-count
/// -----------------------------------------------------------------
///
/// The detail sheet (C70 — `HomeInsightDetailSheet`) renders multi-row
/// content per insight: headline ("Favourite drink: Cappuccino"),
/// context ("14 of 47 cups — 30 %"), comparison ("8 more than
/// Americano"). Pre-computing these in the evaluator keeps the UI
/// allocation-free and makes the entire deck unit-testable from
/// pure-core (no SwiftUI environment, no AppCatalogs lookup).
public enum HomeInsight: Identifiable, Equatable, Sendable {

    case lifetime(
        totalCups: Int,
        /// Cups per week or month for the sheet's bar chart.
        bars: HomeInsightBars
    )

    case lifetimeSpend(
        totalSpent: Money,
        /// Records in a currency with no rate; left out of the total.
        unconvertedCount: Int,
        /// Spend per week or month, in the base currency.
        bars: HomeInsightBars
    )

    case favouriteDrink(
        drinkTypeID: String,
        count: Int,
        totalCups: Int,
        runnerUpID: String?,
        runnerUpCount: Int?,
        /// How many drink types sit in the donut "Other" tail (rank 3+).
        otherDistinctDrinkCount: Int,
        /// Spent on this drink, in the base currency (nil when nothing
        /// could be converted).
        spent: Money?
    )

    case favouriteCity(
        cityName: String,
        countryCode: String?,
        count: Int,
        totalCups: Int,
        /// Second-place city for the detail-sheet donut (C72 polish v3).
        runnerUpCityName: String?,
        runnerUpCount: Int?,
        /// How many cities sit in the donut "Other" tail (rank 3+).
        otherDistinctCityCount: Int,
        /// Distinct places (by `placeKey`) in this city.
        distinctPlaces: Int
    )

    case favouritePlace(
        /// The place's name, or its address when it has no name.
        name: String,
        /// The address under the name; nil when the name is the address.
        address: String?,
        cityName: String?,
        count: Int,
        totalCups: Int,
        firstVisit: Date,
        runnerUpName: String?,
        runnerUpCount: Int?,
        /// How many places sit in the donut "Other" tail (rank 3+).
        otherDistinctPlaceCount: Int
    )

    case currentStreak(
        activeDays: Int,
        longestEverDays: Int,
        /// Cup counts per day for the last 14 calendar days
        /// (today − 13 ... today), oldest first → newest last.
        /// Always exactly 14 elements (0 for days with no records).
        /// Drives the heatmap visualisation in the detail sheet
        /// (C72) — pre-computed so the view doesn't repeat the
        /// `calendar.startOfDay(for:)` bucketing the rule already did.
        cupsByDayLast14: [Int]
    )

    case biggestSpend(
        originalPrice: Money,
        convertedPrice: Money,
        drinkTypeID: String,
        cityName: String?,
        date: Date,
        /// Top-N priciest cups in base currency, highest first (C72 polish v3).
        topSpends: [HomeInsightTopSpendEntry]
    )

    case bestRatedDrink(
        drinkTypeID: String,
        averageRating: Double,
        ratedCount: Int,
        /// Star histogram for the winning drink: index 0 = 1-star count …
        /// index 4 = 5-star count. Always exactly five elements.
        ratingCounts: [Int],
        /// Average of every other drink's ratings, for comparison.
        othersAverage: Double?
    )

    case timeOfDayPattern(
        bucket: TimeOfDayBucket,
        share: Double,
        /// Full distribution across the three buckets. Always
        /// contains all three keys (morning / afternoon / evening) —
        /// buckets with zero records still have an entry, so the
        /// histogram view can iterate `TimeOfDayBucket.allCases`
        /// without nil-handling per bar. The dominant bucket's
        /// share-count equals `bucketCounts[bucket]`.
        bucketCounts: [TimeOfDayBucket: Int],
        totalCount: Int,
        /// The hour (0–23) with the most cups inside `bucket`.
        favouriteHour: Int
    )

    /// The user's single most-recent record. Carries the whole
    /// `Record` rather than extracted fields because the latestSip
    /// surface needs to show drink + size + place + city + date +
    /// price + rating + photo in one tile, and threading every
    /// field separately would just be `Record` minus convenience.
    case latestSip(record: Record)

    // MARK: - Identity

    public var kind: HomeInsightKind {
        switch self {
        case .lifetime: .lifetime
        case .lifetimeSpend: .lifetimeSpend
        case .favouriteDrink: .favouriteDrink
        case .favouriteCity: .favouriteCity
        case .favouritePlace: .favouritePlace
        case .currentStreak: .currentStreak
        case .biggestSpend: .biggestSpend
        case .bestRatedDrink: .bestRatedDrink
        case .timeOfDayPattern: .timeOfDayPattern
        case .latestSip: .latestSip
        }
    }

    public var id: HomeInsightKind { kind }

    // MARK: - Ranking

    /// Hero / grid ordering weight, deterministic per-kind. Higher =
    /// closer to the top of the deck (hero pick + grid order). See
    /// `HomeInsightEvaluator.priority(for:)` for the table.
    ///
    /// Kept as an instance property (not a static on `HomeInsightKind`)
    /// so a future iteration can boost priority based on payload
    /// (e.g. "currentStreak with 30+ active days" jumps to hero
    /// regardless of kind table). For C67 the weight is kind-only.
    public var priority: Int {
        HomeInsightEvaluator.priority(for: kind)
    }
}

/// What the donut "Other" slice counts besides cups (C72 polish v3.1).
public enum HomeInsightDonutOtherKind: String, Sendable {
    case cities
    case drinkTypes
    case places
}

/// One row in the priciest-cups list (`HomeInsight.biggestSpend`, C72 polish v3).
public struct HomeInsightTopSpendEntry: Equatable, Sendable {
    public let originalPrice: Money
    public let convertedPrice: Money
    public let drinkTypeID: String
    public let cityName: String?
    public let date: Date

    public init(
        originalPrice: Money,
        convertedPrice: Money,
        drinkTypeID: String,
        cityName: String?,
        date: Date
    ) {
        self.originalPrice = originalPrice
        self.convertedPrice = convertedPrice
        self.drinkTypeID = drinkTypeID
        self.cityName = cityName
        self.date = date
    }
}

/// Per-week or per-month totals for the "Cups" and "Spent" sheets
/// (2026-12-20; replaced the daily heatmap / monthly sparkline pair).
/// Oldest first; the last bar is the current week or month.
public struct HomeInsightBars: Equatable, Sendable {
    public enum Period: String, Equatable, Sendable {
        case week
        case month
    }

    public let period: Period
    /// Start of each bar's week or month.
    public let starts: [Date]
    public let values: [Double]
    /// The highest bar (ties go to the latest); nil when every bar is 0.
    public let bestIndex: Int?
    /// Mean per period, from the first record's period to now.
    public let average: Double

    public init(period: Period, starts: [Date], values: [Double], bestIndex: Int?, average: Double) {
        self.period = period
        self.starts = starts
        self.values = values
        self.bestIndex = bestIndex
        self.average = average
    }

    public var current: Double { values.last ?? 0 }
}

/// Time-of-day buckets used by `HomeInsight.timeOfDayPattern`.
/// Three buckets cover the day with no overlap (2026-12-20: aligned
/// with the time-of-day awards — morning starts at 05:00, evening at
/// 18:00).
public enum TimeOfDayBucket: String, Hashable, Sendable, Codable, CaseIterable {
    case morning    // 05:00–10:59
    case afternoon  // 11:00–17:59
    case evening    // 18:00–04:59

    /// Returns the bucket for the wall-clock hour component of
    /// `date` under `calendar`.
    public static func bucket(for date: Date, calendar: Calendar) -> TimeOfDayBucket {
        bucket(forHour: calendar.component(.hour, from: date))
    }

    public static func bucket(forHour hour: Int) -> TimeOfDayBucket {
        switch hour {
        case 5..<11:  return .morning
        case 11..<18: return .afternoon
        default:      return .evening
        }
    }
}

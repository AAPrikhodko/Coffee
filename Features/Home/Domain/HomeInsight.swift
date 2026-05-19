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
    /// Total cups + total spent (in baseCurrency) + unconverted count.
    /// Always-on insight (minRecordsThreshold = 1) so a user with
    /// even a single record sees their "shelf life so far".
    case lifetime

    /// Dominant drink type by record count, with runner-up for
    /// comparison ("Cappuccino — 14 cups, beats Americano by 8").
    case favouriteDrink

    /// Dominant city by record count (case-insensitive cityName
    /// matching). Captures "your home base" even for users who
    /// rarely travel.
    case favouriteCity

    /// Dominant placeTypeID (cafe / home / office / park / …) —
    /// reveals context ("you mostly drink at home" / "you're a
    /// café person"). Light insight that anchors identity.
    case favouritePlaceType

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
        totalSpent: Money,
        unconvertedCount: Int,
        /// Cup counts per month for the last 12 calendar months,
        /// oldest first → newest last. Always exactly 12 elements
        /// (months before the user's first record are 0). Pre-computed
        /// here so the detail-sheet sparkline (C72) reads a typed
        /// array instead of forcing the view to re-bucket records.
        cupsByMonthLast12: [Int]
    )

    case favouriteDrink(
        drinkTypeID: String,
        count: Int,
        totalCups: Int,
        runnerUpID: String?,
        runnerUpCount: Int?
    )

    case favouriteCity(
        cityName: String,
        countryCode: String?,
        count: Int,
        totalCups: Int
    )

    case favouritePlaceType(
        placeTypeID: String,
        count: Int,
        totalCups: Int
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
        date: Date
    )

    case bestRatedDrink(
        drinkTypeID: String,
        averageRating: Double,
        ratedCount: Int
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
        totalCount: Int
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
        case .favouriteDrink: .favouriteDrink
        case .favouriteCity: .favouriteCity
        case .favouritePlaceType: .favouritePlaceType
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

/// Time-of-day buckets used by `HomeInsight.timeOfDayPattern`.
/// Three buckets cover the day with no overlap; boundaries match
/// `AchievementEvaluator.morningHourCutoff` (11) so the morning
/// segment reads identically across both surfaces.
public enum TimeOfDayBucket: String, Hashable, Sendable, Codable, CaseIterable {
    case morning    // hour < 11
    case afternoon  // 11 <= hour < 17
    case evening    // hour >= 17

    /// Returns the bucket for the wall-clock hour component of
    /// `date` under `calendar`.
    public static func bucket(for date: Date, calendar: Calendar) -> TimeOfDayBucket {
        let hour = calendar.component(.hour, from: date)
        if hour < 11 { return .morning }
        if hour < 17 { return .afternoon }
        return .evening
    }
}

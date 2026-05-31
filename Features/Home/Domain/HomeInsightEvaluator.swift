import Foundation

/// Pure-core, deterministic evaluator that turns the user's data
/// into the ordered list of `HomeInsight`s for the Home v2 deck
/// (C67 — see `HomeInsight` + `HomeInsightCatalog` for the value
/// types it returns).
///
/// Calling `evaluate(...)` twice with the same arguments always
/// yields the same array (same order, same payloads). C70 (UI)
/// will recompute on every record-snapshot tick — there's no need
/// for diff-tracking yet; SwiftUI's value-based rendering reuses
/// per-kind tiles via `HomeInsight.id`.
///
/// `now` and `calendar` are injected so tests pin time
/// deterministically (matches `AchievementEvaluator`'s pattern).
///
/// Why a separate evaluator (not just a property on `HomeViewModel`)
/// -----------------------------------------------------------------
///
/// Insights compute pure facts from `(records, profile, fxSnapshot,
/// now, calendar)` — no SwiftUI environment, no AppCatalogs lookup,
/// no async I/O. Hoisting that out of the view model means every
/// rule is unit-testable in isolation, the view model stays a thin
/// observable wrapper, and future surfaces (widgets, watch app, a
/// share-card builder) can reuse the same engine without dragging
/// SwiftUI along.
public enum HomeInsightEvaluator {

    // MARK: - Tunables

    /// Dominance threshold for `timeOfDayPattern`. Below this, no
    /// single bucket "dominates" the day → insight skipped.
    public static let timeOfDayDominanceShare: Double = 0.50

    /// Rated-records threshold for `bestRatedDrink` per drink type
    /// (in addition to the catalog's global `minRecordsThreshold`
    /// of 10 total records). Without this, a single 5-star rating
    /// on an obscure drink would crown it best — which feels wrong.
    public static let bestRatedDrinkMinRatedPerDrink: Int = 3

    /// Priciest-cups list length in the `biggestSpend` detail sheet
    /// (C72 polish v3).
    public static let topSpendListLimit: Int = 3

    /// Time-of-day cutoff for morning bucket. Matches
    /// `AchievementEvaluator.morningHourCutoff` (11). Re-declared
    /// here as a documented public constant so cross-module users
    /// reading the insight catalog don't need to spelunk into
    /// Achievements.
    public static let morningHourCutoff: Int = 11

    /// Cutoff between afternoon and evening buckets (17:00 / 5 PM).
    /// Standard "after-work coffee" boundary; below this is still
    /// daytime drinking.
    public static let eveningHourCutoff: Int = 17

    /// Detail-sheet heatmap window length, in calendar days.
    /// Pinned at 14 days — matches the "fortnight glance" sweet spot
    /// from Apple Health (Activity → last 14 days summary). Keeping
    /// it a typed constant means tests and the view share one source
    /// of truth and any future tweak ripples through automatically.
    public static let heatmapWindowDays: Int = 14

    /// Detail-sheet sparkline window length, in calendar months.
    /// 12 = a year of context, which is what Apple Health uses for
    /// long-form trend lines. With fewer than 12 months of data the
    /// leading entries are zero-padded so the chart width stays
    /// constant (no jumpiness as records accumulate).
    public static let sparklineWindowMonths: Int = 12

    /// Daily sparkline window length, in days. Used when the user's
    /// earliest record is younger than `lifetimeDailySparklineCutoffDays`
    /// — the monthly view would just show one tall bar and 11 empty
    /// ones, which reads as "broken chart". 30 days = the same
    /// "rolling month" that powers other surfaces (Charts month tab,
    /// HomeStats.rolling30).
    public static let sparklineWindowDays: Int = 30

    /// History-length cutover between the daily and monthly sparkline
    /// modes (see `LifetimeSparklineWindow`). 90 days = one quarter,
    /// which is enough multi-month spread for the monthly bars to
    /// have visible variation. Below the cutover the chart switches
    /// to the daily mode.
    public static let lifetimeDailySparklineCutoffDays: Int = 90

    // MARK: - Public API

    /// Returns every insight the data currently supports, sorted by
    /// priority desc → kind.rawValue asc (stable tiebreak). UI
    /// (`HomeView.insightZone` since C93 — VStack of unified
    /// `HomeInsightTile`s + `HomeLatestSipFooter`) renders them in
    /// this order.
    ///
    /// Returns `[]` when `records` is empty AND no insight has a
    /// `minRecordsThreshold` of 0 (currently true for every kind).
    public static func evaluate(
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [HomeInsight] {

        _ = profile  // reserved for future profile-conditioned insights

        var insights: [HomeInsight] = []

        if let achievement = lifetime(
            records: records,
            baseCurrency: profile.baseCurrencyCode,
            fxSnapshot: fxSnapshot,
            now: now,
            calendar: calendar
        ) {
            insights.append(achievement)
        }
        if let insight = favouriteDrink(records: records) {
            insights.append(insight)
        }
        if let insight = favouriteCity(records: records) {
            insights.append(insight)
        }
        if let insight = favouritePlaceType(records: records) {
            insights.append(insight)
        }
        if let insight = currentStreak(records: records, now: now, calendar: calendar) {
            insights.append(insight)
        }
        if let insight = biggestSpend(
            records: records,
            baseCurrency: profile.baseCurrencyCode,
            fxSnapshot: fxSnapshot
        ) {
            insights.append(insight)
        }
        if let insight = bestRatedDrink(records: records) {
            insights.append(insight)
        }
        if let insight = timeOfDayPattern(records: records, calendar: calendar) {
            insights.append(insight)
        }
        if let insight = latestSip(records: records) {
            insights.append(insight)
        }

        return insights.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
    }

    /// Priority weight per kind. Higher = closer to the hero slot.
    /// The numbers are documented as a single table here so a
    /// designer adjusting "which insight feels most exciting?" only
    /// touches one place. Kept as `Int` (not enum) so future ad-hoc
    /// boosts (payload-dependent) don't need a giant enum extension.
    public static func priority(for kind: HomeInsightKind) -> Int {
        switch kind {
        // Streaks are the most "alive" — motion + identity in one.
        case .currentStreak: return 100
        // Drink is identity-defining. Every coffee drinker has a "go-to".
        case .favouriteDrink: return 90
        // Best-rated needs 10+ rated records, so when it appears it's
        // genuinely informed.
        case .bestRatedDrink: return 85
        // City roots the user's coffee habit in place. Strong narrative.
        case .favouriteCity: return 80
        // Money insights are concrete and shareable but slightly
        // gauche as the hero.
        case .biggestSpend: return 75
        // Time pattern is fun but more colour-commentary than headline.
        case .timeOfDayPattern: return 65
        // Place type is a context check — light, gridworthy.
        case .favouritePlaceType: return 60
        // Lifetime is the reliable fallback — always shown, never hero
        // (unless nothing else qualifies).
        case .lifetime: return 30
        // latestSip is rendered in its own slot (HomeView footer) and
        // never competes with the hero / grid. Lowest priority is
        // belt-and-suspenders: if a caller skips the per-kind routing
        // it still sorts to the bottom of the deck.
        case .latestSip: return 0
        }
    }

    // MARK: - Rules

    static func lifetime(
        records: [Record],
        baseCurrency: String,
        fxSnapshot: FXSnapshot?,
        now: Date,
        calendar: Calendar
    ) -> HomeInsight? {
        let minThreshold = threshold(for: .lifetime)
        guard records.count >= minThreshold else { return nil }

        var convertedSum: Decimal = 0
        var unconvertedCount = 0
        for record in records {
            if let converted = convert(record.price, to: baseCurrency, fxSnapshot: fxSnapshot) {
                convertedSum += converted.amount
            } else {
                unconvertedCount += 1
            }
        }

        return .lifetime(
            totalCups: records.count,
            totalSpent: Money(amount: convertedSum, currencyCode: baseCurrency),
            unconvertedCount: unconvertedCount,
            sparklineWindow: lifetimeSparklineWindow(
                records: records,
                now: now,
                calendar: calendar
            )
        )
    }

    /// Picks the daily or monthly `LifetimeSparklineWindow` based on
    /// the user's history span. < 90 days → daily (rolling 30-day
    /// view); ≥ 90 days → monthly (rolling 12-month view with peak
    /// month marked and active-month average pre-computed).
    ///
    /// Pure-core so the chart-view dispatcher (C72 polish v1) speaks
    /// in a typed enum and doesn't need to re-decide the window.
    static func lifetimeSparklineWindow(
        records: [Record],
        now: Date,
        calendar: Calendar
    ) -> LifetimeSparklineWindow {
        let today = calendar.startOfDay(for: now)
        // Use the earliest record's day-start (not its raw timestamp)
        // so a midnight-edge record doesn't flip the span across the
        // cutover by one day depending on locale.
        let earliestDay = records
            .map { calendar.startOfDay(for: $0.date) }
            .min() ?? today
        let span = calendar.dateComponents([.day], from: earliestDay, to: today).day ?? 0

        if span < lifetimeDailySparklineCutoffDays {
            return .daily(
                cupsPerDay: cupsByDay(
                    records: records,
                    window: sparklineWindowDays,
                    now: now,
                    calendar: calendar
                )
            )
        }

        let monthly = cupsByMonth(
            records: records,
            window: sparklineWindowMonths,
            now: now,
            calendar: calendar
        )
        // Peak: highest count; tie-break to the LATEST month (so a
        // recent peak isn't shadowed by an older equal one — feels
        // more honest as "your peak").
        let peakIndex = monthly.enumerated().reduce(into: 0) { acc, pair in
            if pair.element >= monthly[acc] { acc = pair.offset }
        }

        // peakDate = month-start anchor for the peak's index.
        // Reconstruct via the same offset logic `cupsByMonth` uses
        // so the date matches the bucket the count came from.
        let currentMonth = calendar.dateInterval(of: .month, for: now)?.start ?? today
        let offsetFromNewest = (monthly.count - 1) - peakIndex
        let peakDate = calendar.date(
            byAdding: .month,
            value: -offsetFromNewest,
            to: currentMonth
        ) ?? currentMonth

        // Active-month average: mean over months with ≥ 1 record.
        // Avoids the "0.4 cups/mo" effect for users with sparse
        // long-tail histories — the headline number reads as
        // "what you do when you're drinking coffee", not "how much
        // empty space your year had".
        let activeMonths = monthly.filter { $0 > 0 }
        let avgPerActiveMonth = activeMonths.isEmpty
            ? 0.0
            : Double(activeMonths.reduce(0, +)) / Double(activeMonths.count)

        return .monthly(
            cupsPerMonth: monthly,
            peakIndex: peakIndex,
            peakDate: peakDate,
            avgPerActiveMonth: avgPerActiveMonth
        )
    }

    static func favouriteDrink(records: [Record]) -> HomeInsight? {
        let minThreshold = threshold(for: .favouriteDrink)
        guard records.count >= minThreshold else { return nil }

        // Group by drinkTypeID; for tiebreaks track each drink's
        // most-recent date and lexicographic id.
        var counts: [String: Int] = [:]
        var lastDate: [String: Date] = [:]
        for record in records {
            counts[record.drinkTypeID, default: 0] += 1
            if let existing = lastDate[record.drinkTypeID] {
                if record.date > existing { lastDate[record.drinkTypeID] = record.date }
            } else {
                lastDate[record.drinkTypeID] = record.date
            }
        }
        let ranking = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            let lhsDate = lastDate[lhs.key] ?? .distantPast
            let rhsDate = lastDate[rhs.key] ?? .distantPast
            if lhsDate != rhsDate { return lhsDate > rhsDate }
            return lhs.key < rhs.key
        }
        guard let top = ranking.first else { return nil }
        let runnerUp = ranking.dropFirst().first
        let tail = Array(ranking.dropFirst(2))
        return .favouriteDrink(
            drinkTypeID: top.key,
            count: top.value,
            totalCups: records.count,
            runnerUpID: runnerUp?.key,
            runnerUpCount: runnerUp?.value,
            otherDistinctDrinkCount: tail.count
        )
    }

    static func favouriteCity(records: [Record]) -> HomeInsight? {
        let minThreshold = threshold(for: .favouriteCity)
        guard records.count >= minThreshold else { return nil }

        // Bucket by normalised city name; remember the original-case
        // version for display (UI shouldn't show "moscow" if the
        // user types "Moscow").
        var counts: [String: Int] = [:]
        var displayName: [String: String] = [:]
        var displayCountry: [String: String?] = [:]
        for record in records {
            guard let raw = record.place.cityName,
                  !raw.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let key = raw.lowercased()
            counts[key, default: 0] += 1
            // First occurrence wins display capitalisation — keeps
            // output deterministic without a separate sort pass.
            if displayName[key] == nil {
                displayName[key] = raw
                displayCountry[key] = record.place.countryCode
            }
        }
        // Sort instead of `.max(by:)` so ties resolve deterministically
        // by lower-cased city key (alphabetical) rather than dictionary
        // iteration order.
        let ranking = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        guard let top = ranking.first else { return nil }
        let runnerUp = ranking.dropFirst().first
        let tail = Array(ranking.dropFirst(2))
        return .favouriteCity(
            cityName: displayName[top.key] ?? top.key,
            countryCode: displayCountry[top.key] ?? nil,
            count: top.value,
            totalCups: records.count,
            runnerUpCityName: runnerUp.map { displayName[$0.key] ?? $0.key },
            runnerUpCount: runnerUp?.value,
            otherDistinctCityCount: tail.count
        )
    }

    static func favouritePlaceType(records: [Record]) -> HomeInsight? {
        let minThreshold = threshold(for: .favouritePlaceType)
        guard records.count >= minThreshold else { return nil }

        var counts: [String: Int] = [:]
        for record in records {
            let key = record.place.placeTypeID
            guard !key.isEmpty else { continue }
            counts[key, default: 0] += 1
        }
        let ranking = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        guard let top = ranking.first else { return nil }
        let runnerUp = ranking.dropFirst().first
        let tail = Array(ranking.dropFirst(2))
        return .favouritePlaceType(
            placeTypeID: top.key,
            count: top.value,
            totalCups: records.count,
            runnerUpPlaceTypeID: runnerUp?.key,
            runnerUpCount: runnerUp?.value,
            otherDistinctPlaceCount: tail.count
        )
    }

    static func currentStreak(
        records: [Record],
        now: Date,
        calendar: Calendar
    ) -> HomeInsight? {
        let minThreshold = threshold(for: .currentStreak)
        guard records.count >= minThreshold else { return nil }

        let dayStarts = Set(records.map { calendar.startOfDay(for: $0.date) }).sorted()
        guard let lastDay = dayStarts.last else { return nil }

        // Active streak: last logged day must be today or yesterday.
        // Walk backwards from last day, counting consecutive days.
        let today = calendar.startOfDay(for: now)
        let daysSinceLast = calendar.dateComponents([.day], from: lastDay, to: today).day ?? Int.max
        guard daysSinceLast <= 1 else { return nil }

        var activeRun = 1
        var index = dayStarts.count - 2
        while index >= 0 {
            let prev = dayStarts[index]
            let next = dayStarts[index + 1]
            let gap = calendar.dateComponents([.day], from: prev, to: next).day ?? 0
            if gap == 1 {
                activeRun += 1
                index -= 1
            } else {
                break
            }
        }
        guard activeRun >= 2 else { return nil }

        // Longest-ever streak — sweep all distinct days, tracking
        // the longest run.
        var longest = 1
        var currentRun = 1
        for offset in 1..<dayStarts.count {
            let prev = dayStarts[offset - 1]
            let curr = dayStarts[offset]
            let gap = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
            if gap == 1 {
                currentRun += 1
                longest = max(longest, currentRun)
            } else {
                currentRun = 1
            }
        }

        return .currentStreak(
            activeDays: activeRun,
            longestEverDays: max(longest, activeRun),
            cupsByDayLast14: cupsByDay(
                records: records,
                window: heatmapWindowDays,
                now: now,
                calendar: calendar
            )
        )
    }

    static func biggestSpend(
        records: [Record],
        baseCurrency: String,
        fxSnapshot: FXSnapshot?
    ) -> HomeInsight? {
        let minThreshold = threshold(for: .biggestSpend)
        guard records.count >= minThreshold else { return nil }

        // Pair each record with its converted-to-base amount;
        // records without FX conversion (foreign currency, no
        // snapshot) drop out of the comparison so we don't compare
        // apples to oranges.
        let candidates: [(record: Record, converted: Money)] = records.compactMap { record in
            guard let converted = convert(record.price, to: baseCurrency, fxSnapshot: fxSnapshot)
            else { return nil }
            return (record, converted)
        }
        let sorted = candidates.sorted { lhs, rhs in
            if lhs.converted.amount != rhs.converted.amount {
                return lhs.converted.amount > rhs.converted.amount
            }
            if lhs.record.date != rhs.record.date {
                return lhs.record.date > rhs.record.date
            }
            return lhs.record.id.uuidString > rhs.record.id.uuidString
        }
        guard let winner = sorted.first else { return nil }

        let topSpends = sorted.prefix(topSpendListLimit).map { candidate in
            HomeInsightTopSpendEntry(
                originalPrice: candidate.record.price,
                convertedPrice: candidate.converted,
                drinkTypeID: candidate.record.drinkTypeID,
                cityName: candidate.record.place.cityName,
                date: candidate.record.date
            )
        }

        return .biggestSpend(
            originalPrice: winner.record.price,
            convertedPrice: winner.converted,
            drinkTypeID: winner.record.drinkTypeID,
            cityName: winner.record.place.cityName,
            date: winner.record.date,
            topSpends: topSpends
        )
    }

    static func bestRatedDrink(records: [Record]) -> HomeInsight? {
        let minThreshold = threshold(for: .bestRatedDrink)
        guard records.count >= minThreshold else { return nil }

        // Group rated records by drink type. Skip drinks that haven't
        // hit `bestRatedDrinkMinRatedPerDrink` — a single 5-star
        // rating shouldn't crown an obscure drink.
        var sums: [String: Int] = [:]
        var counts: [String: Int] = [:]
        for record in records {
            guard let rating = record.rating else { continue }
            sums[record.drinkTypeID, default: 0] += rating
            counts[record.drinkTypeID, default: 0] += 1
        }
        let candidates: [(id: String, average: Double, count: Int)] = counts.compactMap { id, count in
            guard count >= bestRatedDrinkMinRatedPerDrink,
                  let sum = sums[id] else { return nil }
            return (id, Double(sum) / Double(count), count)
        }
        guard let winner = candidates.max(by: { lhs, rhs in
            if lhs.average != rhs.average { return lhs.average < rhs.average }
            if lhs.count != rhs.count { return lhs.count < rhs.count }
            return lhs.id > rhs.id  // reversed because `max` picks the greater
        }) else { return nil }

        var ratingCounts = [0, 0, 0, 0, 0]
        for record in records where record.drinkTypeID == winner.id {
            guard let rating = record.rating, (1...5).contains(rating) else { continue }
            ratingCounts[rating - 1] += 1
        }

        return .bestRatedDrink(
            drinkTypeID: winner.id,
            averageRating: winner.average,
            ratedCount: winner.count,
            ratingCounts: ratingCounts
        )
    }

    static func timeOfDayPattern(
        records: [Record],
        calendar: Calendar
    ) -> HomeInsight? {
        let minThreshold = threshold(for: .timeOfDayPattern)
        guard records.count >= minThreshold else { return nil }

        // Seed all three buckets at zero so the payload always carries
        // the full distribution — the detail-sheet histogram (C72)
        // iterates `TimeOfDayBucket.allCases` and trusts every key
        // is present without nil-handling per bar.
        var bucketCounts: [TimeOfDayBucket: Int] = Dictionary(
            uniqueKeysWithValues: TimeOfDayBucket.allCases.map { ($0, 0) }
        )
        for record in records {
            let bucket = TimeOfDayBucket.bucket(for: record.date, calendar: calendar)
            bucketCounts[bucket, default: 0] += 1
        }
        let total = records.count
        // Tiebreak by bucket enum order (morning > afternoon > evening
        // alphabetically) — matches the previous `.max(by:)` behaviour
        // on dictionary iteration (which was non-deterministic but
        // happened to pick the highest count regardless of order; here
        // we make that intent explicit).
        let dominant = bucketCounts.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key.rawValue > rhs.key.rawValue
        }
        guard let dominant else { return nil }
        let share = Double(dominant.value) / Double(total)
        guard share > timeOfDayDominanceShare else { return nil }

        return .timeOfDayPattern(
            bucket: dominant.key,
            share: share,
            bucketCounts: bucketCounts,
            totalCount: total
        )
    }

    /// Picks the user's single most-recent record (C71). Uses
    /// `max(by:)` on `record.date` so the rule is correct regardless
    /// of input ordering — callers (`HomeViewModel`) sort newest-first
    /// for UI reasons, but the evaluator shouldn't rely on that
    /// invariant. Ties on `date` resolve by greater `id.uuidString`
    /// to stay deterministic (matches the view-model's secondary
    /// sort key in `apply(records:)`).
    static func latestSip(records: [Record]) -> HomeInsight? {
        let minThreshold = threshold(for: .latestSip)
        guard records.count >= minThreshold else { return nil }
        let newest = records.max { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        guard let newest else { return nil }
        return .latestSip(record: newest)
    }

    // MARK: - Viz windowing helpers

    /// Cups-per-day for the last `window` days (today − window+1 ...
    /// today), oldest first → newest last. Always returns exactly
    /// `window` elements, padding leading days with 0 if there are
    /// no records (or any records older than the window are simply
    /// ignored — they live on the long-form streak rule, not the
    /// glanceable heatmap).
    ///
    /// Pure-core so the C72 heatmap view can render off a typed
    /// array without re-bucketing records itself.
    static func cupsByDay(
        records: [Record],
        window: Int,
        now: Date,
        calendar: Calendar
    ) -> [Int] {
        guard window > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        // Pre-compute the [window] day-start anchors (oldest → newest)
        // so cell-lookup is O(1) per record via a dict keyed by day-start.
        var counts: [Date: Int] = [:]
        for record in records {
            let day = calendar.startOfDay(for: record.date)
            let delta = calendar.dateComponents([.day], from: day, to: today).day ?? Int.max
            guard delta >= 0, delta < window else { continue }
            counts[day, default: 0] += 1
        }
        var out: [Int] = []
        out.reserveCapacity(window)
        for offset in (0..<window).reversed() {
            // offset 0 = today, window-1 = oldest. Iterate reversed
            // so the output array reads oldest-first (view scans LTR).
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today)
            else {
                out.append(0)
                continue
            }
            out.append(counts[day, default: 0])
        }
        return out
    }

    /// Cups-per-month for the last `window` calendar months (current
    /// month − window+1 ... current month), oldest first → newest last.
    /// Always returns exactly `window` elements; months before the
    /// user's first record are zero-padded so the sparkline width
    /// stays constant.
    ///
    /// "Month" is anchored to the calendar's month-start
    /// (`dateInterval(of: .month, for:)`) so DST and time-zone shifts
    /// don't slip records into the wrong bucket.
    static func cupsByMonth(
        records: [Record],
        window: Int,
        now: Date,
        calendar: Calendar
    ) -> [Int] {
        guard window > 0 else { return [] }
        guard let currentMonth = calendar.dateInterval(of: .month, for: now)?.start
        else { return Array(repeating: 0, count: window) }

        // Generate anchors oldest → newest.
        var anchors: [Date] = []
        anchors.reserveCapacity(window)
        for offset in (0..<window).reversed() {
            if let anchor = calendar.date(byAdding: .month, value: -offset, to: currentMonth) {
                anchors.append(anchor)
            }
        }
        guard anchors.count == window else { return Array(repeating: 0, count: window) }

        // Bucket records by their month's start date.
        var counts: [Date: Int] = [:]
        for record in records {
            guard let monthStart = calendar.dateInterval(of: .month, for: record.date)?.start
            else { continue }
            counts[monthStart, default: 0] += 1
        }
        return anchors.map { counts[$0, default: 0] }
    }

    // MARK: - Helpers

    /// Resolves the minRecordsThreshold for a kind via the catalog,
    /// falling back to `Int.max` (i.e. never produce) if the catalog
    /// is missing an entry. Catalog-driven so designers can tune
    /// thresholds without touching the evaluator.
    static func threshold(for kind: HomeInsightKind) -> Int {
        HomeInsightCatalog.entry(for: kind)?.minRecordsThreshold ?? Int.max
    }

    /// Same-currency identity / FX conversion shim. Returns the
    /// money unchanged when source matches target (avoids forcing
    /// callers to pass an FX snapshot for single-currency users);
    /// otherwise delegates to `FXSnapshot.convert`.
    private static func convert(
        _ money: Money,
        to targetCurrency: String,
        fxSnapshot: FXSnapshot?
    ) -> Money? {
        if money.currencyCode.uppercased() == targetCurrency.uppercased() {
            return money
        }
        return fxSnapshot?.convert(money, to: targetCurrency)
    }
}

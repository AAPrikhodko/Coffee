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

    /// Detail-sheet heatmap window length, in calendar days.
    /// Pinned at 14 days — matches the "fortnight glance" sweet spot
    /// from Apple Health (Activity → last 14 days summary). Keeping
    /// it a typed constant means tests and the view share one source
    /// of truth and any future tweak ripples through automatically.
    public static let heatmapWindowDays: Int = 14

    /// "Cups" / "Spent" bar chart (2026-12-20): 12 months of bars, or
    /// 8 weeks while the history is younger than
    /// `barsWeeklyCutoffDays` (a single month bar reads as broken).
    public static let barsMonthCount: Int = 12
    public static let barsWeekCount: Int = 8
    public static let barsWeeklyCutoffDays: Int = 60

    /// "My place" needs its top place visited at least this often.
    public static let favouritePlaceMinCups: Int = 2

    // MARK: - Public API

    /// Returns every insight the data currently supports, sorted by
    /// priority desc → kind.rawValue asc (stable tiebreak). UI
    /// (`HomeView.insightGrid`) renders them in this order.
    ///
    /// Returns `[]` when `records` is empty AND no insight has a
    /// `minRecordsThreshold` of 0 (currently true for every kind).
    public static func evaluate(
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot? = nil,
        now: Date = Date(),
        calendar: Calendar = .current,
        cityIndex: CityIndex? = nil
    ) -> [HomeInsight] {

        _ = profile  // reserved for future profile-conditioned insights

        var insights: [HomeInsight] = []

        let index = cityIndex ?? CityIndex.build(records: records, now: now)
        insights += lifetime(
            records: records,
            baseCurrency: profile.baseCurrencyCode,
            fxSnapshot: fxSnapshot,
            now: now,
            calendar: calendar
        )
        if let insight = favouriteDrink(
            records: records,
            baseCurrency: profile.baseCurrencyCode,
            fxSnapshot: fxSnapshot
        ) {
            insights.append(insight)
        }
        if let insight = favouriteCity(records: records, now: now, cityIndex: index) {
            insights.append(insight)
        }
        if let insight = favouritePlace(records: records) {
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
        // Lifetime is the headline number and is always present, so it
        // opens the grid (C113 polish).
        case .lifetime: return 110
        case .lifetimeSpend: return 105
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
        // The favourite café — light, gridworthy.
        case .favouritePlace: return 60
        // latestSip always closes the grid.
        case .latestSip: return 0
        }
    }

    // MARK: - Rules

    /// "Cups" and "Spent" (2026-12-20: one insight split in two).
    static func lifetime(
        records: [Record],
        baseCurrency: String,
        fxSnapshot: FXSnapshot?,
        now: Date,
        calendar: Calendar
    ) -> [HomeInsight] {
        guard records.count >= threshold(for: .lifetime) else { return [] }

        var converted: [(Record, Double)] = []
        var convertedSum: Decimal = 0
        var unconvertedCount = 0
        for record in records {
            if let money = convert(record.price, to: baseCurrency, fxSnapshot: fxSnapshot) {
                convertedSum += money.amount
                converted.append((record, NSDecimalNumber(decimal: money.amount).doubleValue))
            } else {
                unconvertedCount += 1
            }
        }

        var out: [HomeInsight] = [
            .lifetime(
                totalCups: records.count,
                bars: bars(dated: records.map { ($0.date, 1) }, now: now, calendar: calendar)
            )
        ]
        if records.count >= threshold(for: .lifetimeSpend), convertedSum > 0 {
            out.append(.lifetimeSpend(
                totalSpent: Money(amount: convertedSum, currencyCode: baseCurrency),
                unconvertedCount: unconvertedCount,
                bars: bars(
                    dated: converted.map { ($0.0.date, $0.1) },
                    // The window follows the whole history, so both
                    // sheets show the same weeks or months.
                    firstDate: records.map(\.date).min(),
                    now: now,
                    calendar: calendar
                )
            ))
        }
        return out
    }

    /// Weekly bars while the history is younger than
    /// `barsWeeklyCutoffDays`, monthly after.
    static func bars(
        dated: [(Date, Double)],
        firstDate: Date? = nil,
        now: Date,
        calendar: Calendar
    ) -> HomeInsightBars {
        let today = calendar.startOfDay(for: now)
        let first = calendar.startOfDay(for: firstDate ?? dated.map(\.0).min() ?? now)
        let span = calendar.dateComponents([.day], from: first, to: today).day ?? 0
        let period: HomeInsightBars.Period = span < barsWeeklyCutoffDays ? .week : .month
        let component: Calendar.Component = period == .week ? .weekOfYear : .month
        let count = period == .week ? barsWeekCount : barsMonthCount

        func periodStart(_ date: Date) -> Date {
            calendar.dateInterval(of: component, for: date)?.start ?? calendar.startOfDay(for: date)
        }
        let current = periodStart(now)
        let starts: [Date] = (0..<count).reversed().compactMap {
            calendar.date(byAdding: component, value: -$0, to: current)
        }
        var sums: [Date: Double] = [:]
        for (date, value) in dated {
            sums[periodStart(date), default: 0] += value
        }
        let values = starts.map { sums[$0, default: 0] }

        var bestIndex: Int?
        for (index, value) in values.enumerated() where value > 0 {
            if bestIndex == nil || value >= values[bestIndex!] { bestIndex = index }
        }
        // Average over every period since the first record, the
        // current one included (older periods may sit off the chart).
        let firstPeriod = periodStart(first)
        let periods = max(1, (calendar.dateComponents([component], from: firstPeriod, to: current)
            .value(for: component) ?? 0) + 1)
        let total = dated.reduce(0) { $0 + $1.1 }
        return HomeInsightBars(
            period: period,
            starts: starts,
            values: values,
            bestIndex: bestIndex,
            average: total / Double(periods)
        )
    }

    static func favouriteDrink(
        records: [Record],
        baseCurrency: String = "EUR",
        fxSnapshot: FXSnapshot? = nil
    ) -> HomeInsight? {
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
        var spent: Decimal = 0
        for record in records where record.drinkTypeID == top.key {
            if let money = convert(record.price, to: baseCurrency, fxSnapshot: fxSnapshot) {
                spent += money.amount
            }
        }
        return .favouriteDrink(
            drinkTypeID: top.key,
            count: top.value,
            totalCups: records.count,
            runnerUpID: runnerUp?.key,
            runnerUpCount: runnerUp?.value,
            otherDistinctDrinkCount: tail.count,
            spent: spent > 0 ? Money(amount: spent, currencyCode: baseCurrency) : nil
        )
    }

    /// Ranks `CityIndex` cities (C132), so "Paris" and "Париж" are one
    /// city once the geocoder has named both.
    static func favouriteCity(
        records: [Record],
        now: Date = Date(),
        cityIndex: CityIndex? = nil
    ) -> HomeInsight? {
        let minThreshold = threshold(for: .favouriteCity)
        guard records.count >= minThreshold else { return nil }

        // Index order: most cups first, ties by name.
        let index = cityIndex ?? CityIndex.build(records: records, now: now)
        let ranking = index.cities
        guard let top = ranking.first else { return nil }
        let runnerUp = ranking.dropFirst().first
        let places = PlaceIndex(records: records.filter { index.cityID(forRecordID: $0.id) == top.id })
        return .favouriteCity(
            cityName: top.name,
            countryCode: top.countryCode.isEmpty ? nil : top.countryCode,
            count: top.cupsCount,
            totalCups: records.count,
            runnerUpCityName: runnerUp?.name,
            runnerUpCount: runnerUp?.cupsCount,
            otherDistinctCityCount: max(0, ranking.count - 2),
            distinctPlaces: places.placeCount
        )
    }

    /// The café or map point with the most cups. Places without a name
    /// or an address are skipped: there is nothing to call them.
    static func favouritePlace(records: [Record]) -> HomeInsight? {
        guard records.count >= threshold(for: .favouritePlace) else { return nil }

        func trimmed(_ value: String?) -> String? {
            let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        }
        let places = PlaceIndex(records: records)
        var groups: [String: [Record]] = [:]
        for record in records where trimmed(record.place.name) != nil || trimmed(record.place.address) != nil {
            guard let placeID = places.placeID(forRecordID: record.id) else { continue }
            groups[placeID, default: []].append(record)
        }
        let ranking = groups.values.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            let lhsLast = lhs.map(\.date).max() ?? .distantPast
            let rhsLast = rhs.map(\.date).max() ?? .distantPast
            return lhsLast > rhsLast
        }
        guard let top = ranking.first, top.count >= favouritePlaceMinCups else { return nil }

        /// Name and address of the place's newest record that has them.
        func label(_ group: [Record]) -> (name: String, address: String?, city: String?) {
            let newestFirst = group.sorted { $0.date > $1.date }
            let name = newestFirst.lazy.compactMap { trimmed($0.place.name) }.first
            let address = newestFirst.lazy.compactMap { trimmed($0.place.address) }.first
            let city = newestFirst.lazy.compactMap { trimmed($0.place.cityName) }.first
            if let name {
                return (name, address == name ? nil : address, city)
            }
            // No name: the street part is the name, the rest goes under
            // it ("Avenue Victoria" over "75004 Paris, France").
            let full = address ?? ""
            guard let comma = full.range(of: ", ") else { return (full, nil, city) }
            let rest = String(full[comma.upperBound...])
            return (String(full[..<comma.lowerBound]), rest.isEmpty ? nil : rest, city)
        }
        let topLabel = label(top)
        let runnerUp = ranking.dropFirst().first
        // Two places on one street would read the same in the legend.
        let runnerUpName: String? = runnerUp.map { group in
            let short = label(group)
            guard short.name == topLabel.name, let rest = short.address else { return short.name }
            return "\(short.name), \(rest)"
        }
        return .favouritePlace(
            name: topLabel.name,
            address: topLabel.address,
            cityName: topLabel.city,
            count: top.count,
            totalCups: records.count,
            firstVisit: top.map(\.date).min() ?? Date(),
            runnerUpName: runnerUpName,
            runnerUpCount: runnerUp?.count,
            otherDistinctPlaceCount: max(0, ranking.count - 2)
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

        let otherRatings = records
            .filter { $0.drinkTypeID != winner.id }
            .compactMap(\.rating)
        let othersAverage = otherRatings.isEmpty
            ? nil
            : Double(otherRatings.reduce(0, +)) / Double(otherRatings.count)

        return .bestRatedDrink(
            drinkTypeID: winner.id,
            averageRating: winner.average,
            ratedCount: winner.count,
            ratingCounts: ratingCounts,
            othersAverage: othersAverage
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
            // Ties go to the earlier part of the day.
            let order = TimeOfDayBucket.allCases
            return order.firstIndex(of: lhs.key)! > order.firstIndex(of: rhs.key)!
        }
        guard let dominant else { return nil }
        // 2026-12-20: shown even without a majority; the split of three
        // parts of the day is interesting on its own.
        let share = Double(dominant.value) / Double(total)

        var hours: [Int: Int] = [:]
        for record in records {
            let hour = calendar.component(.hour, from: record.date)
            if TimeOfDayBucket.bucket(forHour: hour) == dominant.key {
                hours[hour, default: 0] += 1
            }
        }
        // Most cups; ties go to the earlier hour.
        let favouriteHour = hours.max { lhs, rhs in
            lhs.value != rhs.value ? lhs.value < rhs.value : lhs.key > rhs.key
        }?.key ?? 0

        return .timeOfDayPattern(
            bucket: dominant.key,
            share: share,
            bucketCounts: bucketCounts,
            totalCount: total,
            favouriteHour: favouriteHour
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

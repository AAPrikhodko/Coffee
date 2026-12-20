import Foundation

/// Pure-core, deterministic evaluator that turns the user's data into
/// the list of currently-unlocked badges (C66 — see `Achievement` and
/// `AchievementCatalog` for the value types it returns).
///
/// Calling `evaluate(...)` twice with the same arguments always yields
/// the same array (same order, same `unlockedAt` dates). Phase 8 will
/// layer first-unlock detection + persistence on top by diffing the
/// output of two successive evaluations.
///
/// `profile` and `now` are not read by any current rule; they stay in
/// the signature for rules that need them. `calendar` controls day-bucketing (Streak
/// Keeper) and hour-bucketing (Morning Person); defaulting to
/// `.current` matches the rest of `HomeStats`.
///
/// Why ordering lives here (not in the View Model)
/// -----------------------------------------------
///
/// Every caller (Home strip, All Achievements full screen, future
/// widget) renders the same left-to-right sequence — the catalog's
/// declaration order in `AchievementCatalog.entries` (newcomer →
/// experimenter → morningPerson → drinkLover → streakKeeper →
/// bigSpender → explorer → traveller). C81 (Phase 8 v1 spec)
/// dropped the previous tier-desc → recency-desc ordering: with
/// `tier` removed and the strip becoming a horizontal-scroll-of-N
/// (C83), a stable catalog-order sequence reads more like Apple
/// Fitness "rings" than a leaderboard.
public enum AchievementEvaluator {

    // MARK: - Tunables (documented numbers, not magic literals)

    /// True to taste (2026-12-20): one drink type logged this many
    /// times. It used to be "14 of the first 20 cups", which could
    /// never be earned once the first 20 were past.
    public static let drinkLoverMinCups: Int = 50

    /// Experimenter unlocks at this many distinct drink types ever —
    /// all eight built-in drinks (2026-12-20; was 5).
    public static let experimenterMinDistinctDrinks: Int = 8

    /// Time-of-day awards (2026-12-20): a plain count of cups in each
    /// part of the day, so an award is never lost again (the old
    /// morning rule was a share of all records).
    public static let timeOfDayMinCups: Int = 30
    /// Morning: 05:00 to 10:59.
    public static let morningHours: Range<Int> = 5..<11
    /// After lunch: 13:00 to 17:59.
    public static let afternoonHours: Range<Int> = 13..<18
    /// Evening: from 18:00, late night included (before 05:00).
    public static func isEveningHour(_ hour: Int) -> Bool {
        hour >= 18 || hour < morningHours.lowerBound
    }

    /// The part of the day a time-of-day award counts.
    public static func matchesTimeOfDay(_ id: AchievementID, hour: Int) -> Bool {
        switch id {
        case .morningPerson:   return morningHours.contains(hour)
        case .afternoonPerson: return afternoonHours.contains(hour)
        case .eveningPerson:   return isEveningHour(hour)
        default:               return false
        }
    }

    static func timeOfDayCount(
        _ id: AchievementID,
        records: [Record],
        calendar: Calendar
    ) -> Int {
        records.filter {
            matchesTimeOfDay(id, hour: calendar.component(.hour, from: $0.date))
        }.count
    }

    /// Streak Keeper: any 10-day run of consecutive calendar days
    /// with ≥ 1 record. Doesn't need to be currently active.
    public static let streakKeeperDays: Int = 10

    /// Big Spender lifetime threshold, in `bigSpenderAnchorCurrency`.
    /// A lifetime total, not a single purchase. Users in other
    /// currencies see the converted amount (`BigSpenderDisplay`).
    public static let bigSpenderThreshold: Decimal = 1000
    public static let bigSpenderAnchorCurrency: String = "EUR"

    /// Explorer: ≥ 25 distinct places (by `placeKey`; 2026-12-20, was 10).
    public static let explorerMinDistinctPlaces: Int = 25

    /// Traveller: ≥ 5 distinct countries (by `place.countryCode`;
    /// 2026-12-20, was 3).
    public static let travellerMinDistinctCountries: Int = 5

    // MARK: - Public API

    /// Returns every achievement the user has currently unlocked,
    /// sorted by tier desc → unlockedAt desc (the canonical Home v2
    /// strip order, N1).
    ///
    /// - Parameters:
    ///   - records: All user records (any order; evaluator sorts internally
    ///     where needed).
    ///   - profile: Not read by current rules; taken so future
    ///     achievements (region-specific, etc.) can extend without
    ///     changing the signature.
    ///   - fxSnapshot: Optional FX data for Big-Spender USD-conversion.
    ///     When `nil`, Big Spender is computed in a degraded mode
    ///     (records already in USD count; foreign-currency records are
    ///     skipped). Passing a valid snapshot is the happy path.
    ///   - now: Current wall-clock. Not read by current rules.
    ///   - calendar: Calendar for day / hour bucketing. Defaults to
    ///     `.current` to match `HomeStats`.
    public static func evaluate(
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Achievement] {

        var unlocked: [Achievement] = []

        // Evaluators are independent: each builds its own iteration if
        // it needs one, rather than fanning out one shared pass. The
        // overhead is negligible at the ≤ low-thousands record counts
        // we expect (Home v2 evaluates once per record-snapshot), and
        // it keeps each rule self-contained and easy to delete/replace.
        unlocked.append(newcomer)
        let sortedByDate = records.sorted { $0.date < $1.date }

        if let achievement = drinkLover(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }
        if let achievement = experimenter(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }
        for id in [AchievementID.morningPerson, .afternoonPerson, .eveningPerson]
        where timeOfDayCount(id, records: sortedByDate, calendar: calendar) >= timeOfDayMinCups {
            unlocked.append(Achievement(id: id))
        }
        if let achievement = streakKeeper(sortedRecords: sortedByDate, calendar: calendar) {
            unlocked.append(achievement)
        }
        if let achievement = bigSpender(sortedRecords: sortedByDate, fxSnapshot: fxSnapshot) {
            unlocked.append(achievement)
        }
        if let achievement = explorer(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }
        if let achievement = traveller(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }

        // Canonical render order: catalog declaration order
        // (`AchievementCatalog.orderedIDs`). Stable left-to-right
        // sequence so the strip and full-screen grid always look the
        // same regardless of which subset is unlocked. Unknown ids
        // (defensive) sink to the end via `Int.max` fallback.
        return unlocked.sorted { lhs, rhs in
            AchievementCatalog.renderIndex(lhs.id) <
                AchievementCatalog.renderIndex(rhs.id)
        }
    }

    // MARK: - Place identity

    /// Canonical key for "the same place". Trimmed-lowercase address
    /// when non-empty, otherwise 4-decimal lat/lon (~11 m precision).
    ///
    /// Address is preferred because it's what humans naturally
    /// identify as "the same café" — two records with slightly drifted
    /// GPS coordinates but identical typed/geocoded addresses should
    /// count as one place. Coordinates are the fallback for sparse
    /// data (user picked a point on the map without geocoding).
    static func placeKey(_ place: Location.Place) -> String {
        let trimmed = place.address
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if !trimmed.isEmpty { return trimmed }
        let lat = String(format: "%.4f", place.coordinates.latitude)
        let lon = String(format: "%.4f", place.coordinates.longitude)
        return "\(lat),\(lon)"
    }

    // MARK: - Individual rules

    /// Earned by having a profile at all, and kept for good (C112).
    /// It used to lapse after a 30-day window, which left long-time
    /// users staring at a locked "your welcome window has passed" badge
    /// — a penalty for staying.
    static let newcomer = Achievement(id: .newcomer)

    /// Newcomer is a welcome, not a milestone: it is celebrated only
    /// right after sign-up. Without this, users whose badge had lapsed
    /// under the old 30-day rule would get a "Welcome!" overlay months in.
    public static let newcomerCelebrationWindow: TimeInterval = 24 * 60 * 60

    public static func shouldCelebrate(
        _ id: AchievementID,
        profileCreatedAt: Date,
        now: Date
    ) -> Bool {
        guard id == .newcomer else { return true }
        return now.timeIntervalSince(profileCreatedAt) < newcomerCelebrationWindow
    }

    static func drinkLover(sortedRecords: [Record]) -> Achievement? {
        guard let (drinkTypeID, count) = favouriteDrink(records: sortedRecords),
              count >= drinkLoverMinCups else { return nil }
        return Achievement(id: .drinkLover, parameter: drinkTypeID)
    }

    /// The most-logged drink type and its count. Ties go to the drink
    /// that reached the count first, so the answer is stable.
    static func favouriteDrink(records: [Record]) -> (String, Int)? {
        var counts: [String: Int] = [:]
        var best: (String, Int)?
        for record in records {
            let count = counts[record.drinkTypeID, default: 0] + 1
            counts[record.drinkTypeID] = count
            if count > (best?.1 ?? 0) { best = (record.drinkTypeID, count) }
        }
        return best
    }

    static func experimenter(sortedRecords: [Record]) -> Achievement? {
        var seen: Set<String> = []
        for record in sortedRecords {
            seen.insert(record.drinkTypeID)
            if seen.count >= experimenterMinDistinctDrinks {
                return Achievement(id: .experimenter)
            }
        }
        return nil
    }

    static func streakKeeper(
        sortedRecords: [Record],
        calendar: Calendar
    ) -> Achievement? {
        guard !sortedRecords.isEmpty else { return nil }

        // Build a sorted array of distinct day-starts; multiple records
        // per day collapse to one.
        let dayStarts: [Date] = Array(
            Set(sortedRecords.map { calendar.startOfDay(for: $0.date) })
        ).sorted()

        guard dayStarts.count >= streakKeeperDays else { return nil }

        var run = 1
        var hitThreshold = false
        for index in 1..<dayStarts.count {
            let prev = dayStarts[index - 1]
            let curr = dayStarts[index]
            let days = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
            if days == 1 {
                run += 1
            } else {
                run = 1
            }
            if run >= streakKeeperDays {
                hitThreshold = true
                break
            }
        }
        guard hitThreshold else { return nil }
        return Achievement(id: .streakKeeper)
    }

    static func bigSpender(
        sortedRecords: [Record],
        fxSnapshot: FXSnapshot?
    ) -> Achievement? {
        var cumulative: Decimal = 0
        for record in sortedRecords {
            guard let anchored = convertToAnchor(record.price, fxSnapshot: fxSnapshot) else { continue }
            cumulative += anchored.amount
            if cumulative >= bigSpenderThreshold {
                return Achievement(id: .bigSpender)
            }
        }
        return nil
    }

    static func explorer(sortedRecords: [Record]) -> Achievement? {
        var seen: Set<String> = []
        for record in sortedRecords {
            seen.insert(placeKey(record.place))
            if seen.count >= explorerMinDistinctPlaces {
                return Achievement(id: .explorer)
            }
        }
        return nil
    }

    static func traveller(sortedRecords: [Record]) -> Achievement? {
        var seen: Set<String> = []
        for record in sortedRecords {
            guard let code = record.place.countryCode, !code.isEmpty else { continue }
            seen.insert(code.uppercased())
            if seen.count >= travellerMinDistinctCountries {
                return Achievement(id: .traveller)
            }
        }
        return nil
    }

    // MARK: - Helpers

    /// Converts to the Big-Spender anchor currency. When fxSnapshot is
    /// nil, only records already in the anchor count — graceful
    /// degrade rather than silently summing zero across foreign
    /// currencies. Records in unsupported currencies return nil and
    /// are skipped by the caller.
    ///
    /// Internal (not private) so `AchievementProgressEvaluator` can
    /// reuse the exact same FX-conversion semantics — Big Spender's
    /// progress bar must converge to the unlocked state on the same
    /// records as `evaluate(...)`, otherwise the bar would say
    /// "60/60" while the badge is still locked (or vice-versa).
    static func convertToAnchor(
        _ money: Money,
        fxSnapshot: FXSnapshot?
    ) -> Money? {
        if money.currencyCode.uppercased() == bigSpenderAnchorCurrency {
            return money
        }
        guard let snapshot = fxSnapshot else { return nil }
        return snapshot.convert(money, to: bigSpenderAnchorCurrency)
    }
}

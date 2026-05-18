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
/// `now` is injected so tests can pin time deterministically — the
/// only non-`records`/`profile` input that touches the result is the
/// Newcomer 30-day window. `calendar` controls day-bucketing (Streak
/// Keeper) and hour-bucketing (Morning Person); defaulting to
/// `.current` matches the rest of `HomeStats`.
///
/// Why ordering lives here (not in the View Model)
/// -----------------------------------------------
///
/// The Home v2 strip and the AchievementDetailSheet sort/scroll
/// achievements identically (N1: tier desc → recency desc). Centralising
/// the comparator in the evaluator means every caller — strip, sheet,
/// Phase 8 profile screen, future widget — sees the same canonical
/// order, and we get one place to test it (`evaluate_ordersByTierThenRecency`).
public enum AchievementEvaluator {

    // MARK: - Tunables (documented numbers, not magic literals)

    /// Newcomer drops off the strip after this many days from
    /// `profile.createdAt`. 30 matches typical "getting-started"
    /// windows in apps like Apple Fitness — long enough to make the
    /// badge meaningful, short enough to make graduation an event.
    public static let newcomerWindowDays: Int = 30

    /// Drink-lover needs at least this many records to qualify, of
    /// which one drinkType must own ≥ `drinkLoverDominanceRatio`.
    /// 20 / 70% picks one drink with high confidence — at 10 records
    /// a single café week would lock the badge to a one-off choice;
    /// at 50 the test becomes too restrictive for casual users.
    public static let drinkLoverMinRecords: Int = 20
    public static let drinkLoverDominanceRatio: Double = 0.70

    /// Experimenter unlocks at this many distinct drink types ever.
    public static let experimenterMinDistinctDrinks: Int = 5

    /// Morning-person threshold. The user has ≥ `morningMinRecords`
    /// records total AND ≥ `morningRatio` of them logged before
    /// `morningHourCutoff:00` wall-clock.
    public static let morningMinRecords: Int = 20
    public static let morningRatio: Double = 0.60
    public static let morningHourCutoff: Int = 11

    /// Streak Keeper: any 10-day run of consecutive calendar days
    /// with ≥ 1 record. Doesn't need to be currently active.
    public static let streakKeeperDays: Int = 10

    /// Big Spender lifetime threshold, in USD. USD chosen as a stable
    /// cross-currency anchor: ~₽5000 / ~€55 / ~$60 at typical rates
    /// (coffee.md L17 cites "₽5000+ или эквивалент"; USD 60 is the
    /// closest round number that survives normal FX swings).
    public static let bigSpenderUSDThreshold: Decimal = 60
    public static let bigSpenderAnchorCurrency: String = "USD"

    /// Explorer: ≥ 10 distinct places (by `placeKey`).
    public static let explorerMinDistinctPlaces: Int = 10

    /// Traveller: ≥ 3 distinct countries (by `place.countryCode`).
    public static let travellerMinDistinctCountries: Int = 3

    // MARK: - Public API

    /// Returns every achievement the user has currently unlocked,
    /// sorted by tier desc → unlockedAt desc (the canonical Home v2
    /// strip order, N1).
    ///
    /// - Parameters:
    ///   - records: All user records (any order; evaluator sorts internally
    ///     where needed).
    ///   - profile: The user profile. Only `createdAt` is read in C66
    ///     (Newcomer window); profile is taken in full so future
    ///     achievements (region-specific, etc.) can extend without
    ///     changing the signature.
    ///   - fxSnapshot: Optional FX data for Big-Spender USD-conversion.
    ///     When `nil`, Big Spender is computed in a degraded mode
    ///     (records already in USD count; foreign-currency records are
    ///     skipped). Passing a valid snapshot is the happy path.
    ///   - now: Current wall-clock. Used only by Newcomer.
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
        if let achievement = newcomer(profile: profile, now: now) {
            unlocked.append(achievement)
        }
        let sortedByDate = records.sorted { $0.date < $1.date }

        if let achievement = drinkLover(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }
        if let achievement = experimenter(sortedRecords: sortedByDate) {
            unlocked.append(achievement)
        }
        if let achievement = morningPerson(sortedRecords: sortedByDate, calendar: calendar) {
            unlocked.append(achievement)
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

        // Canonical N1 order: tier desc → unlockedAt desc → id (final
        // tiebreaker for stable output in pathological ties).
        return unlocked.sorted { lhs, rhs in
            if lhs.tier != rhs.tier { return lhs.tier > rhs.tier }
            if lhs.unlockedAt != rhs.unlockedAt { return lhs.unlockedAt > rhs.unlockedAt }
            return lhs.id.rawValue < rhs.id.rawValue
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

    static func newcomer(profile: UserProfile, now: Date) -> Achievement? {
        let secondsInWindow = TimeInterval(newcomerWindowDays * 24 * 60 * 60)
        let elapsed = now.timeIntervalSince(profile.createdAt)
        guard elapsed >= 0, elapsed <= secondsInWindow else { return nil }
        return Achievement(
            id: .newcomer,
            tier: .common,
            unlockedAt: profile.createdAt
        )
    }

    static func drinkLover(sortedRecords: [Record]) -> Achievement? {
        guard sortedRecords.count >= drinkLoverMinRecords else { return nil }
        let firstWindow = sortedRecords.prefix(drinkLoverMinRecords)
        var counts: [String: Int] = [:]
        for record in firstWindow {
            counts[record.drinkTypeID, default: 0] += 1
        }
        let threshold = Int(ceil(Double(drinkLoverMinRecords) * drinkLoverDominanceRatio))
        guard let (dominantID, dominantCount) = counts.max(by: { $0.value < $1.value }),
              dominantCount >= threshold else {
            return nil
        }
        // Unlock event happens at the moment we have enough first-20
        // history to make the call — i.e. the 20th record's date.
        let unlockDate = Array(firstWindow)[drinkLoverMinRecords - 1].date
        return Achievement(
            id: .drinkLover,
            tier: .rare,
            unlockedAt: unlockDate,
            parameter: dominantID
        )
    }

    static func experimenter(sortedRecords: [Record]) -> Achievement? {
        var seen: Set<String> = []
        for record in sortedRecords {
            seen.insert(record.drinkTypeID)
            if seen.count >= experimenterMinDistinctDrinks {
                return Achievement(
                    id: .experimenter,
                    tier: .common,
                    unlockedAt: record.date
                )
            }
        }
        return nil
    }

    static func morningPerson(
        sortedRecords: [Record],
        calendar: Calendar
    ) -> Achievement? {
        guard sortedRecords.count >= morningMinRecords else { return nil }
        var total = 0
        var morningCount = 0
        var unlockDate: Date?
        for record in sortedRecords {
            total += 1
            let hour = calendar.component(.hour, from: record.date)
            if hour < morningHourCutoff {
                morningCount += 1
            }
            if total >= morningMinRecords,
               Double(morningCount) / Double(total) >= morningRatio,
               unlockDate == nil {
                unlockDate = record.date
            }
        }
        // After the whole pass, check the FINAL ratio — the unlock
        // event may have toggled off if later non-morning records
        // dragged the ratio down. The badge is "currently" earned, so
        // only return it if the condition still holds at end-of-stream.
        guard
            Double(morningCount) / Double(total) >= morningRatio,
            let date = unlockDate
        else {
            return nil
        }
        return Achievement(id: .morningPerson, tier: .common, unlockedAt: date)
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
        var firstTenthDay: Date?
        for index in 1..<dayStarts.count {
            let prev = dayStarts[index - 1]
            let curr = dayStarts[index]
            let days = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
            if days == 1 {
                run += 1
            } else {
                run = 1
            }
            if run >= streakKeeperDays, firstTenthDay == nil {
                firstTenthDay = curr
            }
        }
        guard let date = firstTenthDay else { return nil }
        return Achievement(id: .streakKeeper, tier: .rare, unlockedAt: date)
    }

    static func bigSpender(
        sortedRecords: [Record],
        fxSnapshot: FXSnapshot?
    ) -> Achievement? {
        var cumulativeUSD: Decimal = 0
        var unlockDate: Date?
        for record in sortedRecords {
            let usd = convertToAnchor(record.price, fxSnapshot: fxSnapshot)
            guard let usd else { continue }
            cumulativeUSD += usd.amount
            if cumulativeUSD >= bigSpenderUSDThreshold, unlockDate == nil {
                unlockDate = record.date
            }
        }
        guard let date = unlockDate else { return nil }
        return Achievement(id: .bigSpender, tier: .rare, unlockedAt: date)
    }

    static func explorer(sortedRecords: [Record]) -> Achievement? {
        var seen: Set<String> = []
        for record in sortedRecords {
            seen.insert(placeKey(record.place))
            if seen.count >= explorerMinDistinctPlaces {
                return Achievement(
                    id: .explorer,
                    tier: .epic,
                    unlockedAt: record.date
                )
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
                return Achievement(
                    id: .traveller,
                    tier: .epic,
                    unlockedAt: record.date
                )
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
    private static func convertToAnchor(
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

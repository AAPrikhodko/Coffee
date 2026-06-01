import Foundation

/// Pure-core decision engine for "did this save earn a celebration?".
///
/// Stateless — every input the answer depends on (history, fired-IDs
/// memory, calendar/clock) is passed as a parameter. View-layer
/// (`SaveCelebrationCoordinator`) is responsible for marshalling
/// these inputs and persisting the resulting milestone in
/// `SaveMilestoneStore`.
///
/// Why one milestone per save (and not "all that fired")
/// -----------------------------------------------------
///
/// Multiple milestones can legitimately fire on a single save (50th
/// cup that also extends a 7-day streak in a new country). Stacking
/// three back-to-back overlays is exactly the "the app is yelling
/// at me" pattern we wanted to avoid. The evaluator picks the
/// single highest-priority candidate (lowest `priority` value) and
/// drops the rest. The dropped ones aren't lost forever — their
/// `stableID` isn't marked, so they remain eligible the next time
/// the user crosses the same threshold from a fresh angle (e.g.
/// dropped `streak:7` re-fires when the user reaches it again later
/// — though see `SaveMilestoneStore` for why we currently choose
/// once-ever semantics for streak/country/etc.).
public enum SaveMilestoneEvaluator {

    /// Returns the single milestone (if any) that should fire for
    /// `newRecord`. The caller must:
    ///
    /// 1. Persist `newRecord` in the repository **before** evaluating
    ///    — `history` must already contain it. The evaluator computes
    ///    "is this novel?" by comparing `newRecord` against
    ///    `history.filter { $0.id != newRecord.id }`.
    /// 2. Pass the user-locale `calendar` for streak day-counting.
    ///    Defaulting to `.current` is fine in production; tests pass
    ///    a fixed-timezone calendar so day boundaries are reproducible.
    /// 3. Pass the current set of already-fired stable IDs from
    ///    `SaveMilestoneStore`. The evaluator excludes any candidate
    ///    whose `stableID` is in this set.
    ///
    /// - Parameters:
    ///   - newRecord: The record the user just logged.
    ///   - history: Every record this user has ever logged, **including
    ///     `newRecord`**. Order doesn't matter for the maths but the
    ///     coordinator should pass the freshly-loaded snapshot
    ///     post-save.
    ///   - firedMilestoneIDs: Set of stable IDs already celebrated
    ///     (loaded from `SaveMilestoneStore.loadFiredIDs(for:)`).
    ///   - clock: Wall-clock instant. Used by the streak calculator
    ///     (counts back from "today" in the user's locale) and by
    ///     `expensive`'s month-stable-ID derivation.
    ///   - calendar: User-locale calendar for day-boundary maths.
    /// - Returns: The single milestone to celebrate, or `nil` for
    ///   the silent-toast path.
    public static func evaluate(
        newRecord: Record,
        history: [Record],
        firedMilestoneIDs: Set<String>,
        clock: Date,
        calendar: Calendar = .current
    ) -> SaveMilestone? {
        let candidates = candidates(
            newRecord: newRecord,
            history: history,
            clock: clock,
            calendar: calendar
        )
        let unfired = candidates.filter {
            !firedMilestoneIDs.contains($0.stableID(calendar: calendar))
        }
        return unfired.min { $0.priority < $1.priority }
    }

    // MARK: - Candidate gathering

    /// Builds every milestone that could fire for this save, before
    /// the fired-IDs filter. Pure helper — exposed `internal` so the
    /// test suite can assert per-category logic without going through
    /// the priority filter.
    static func candidates(
        newRecord: Record,
        history: [Record],
        clock: Date,
        calendar: Calendar
    ) -> [SaveMilestone] {
        var out: [SaveMilestone] = []

        // First cup ever.
        if history.count == 1 {
            out.append(.firstCup)
        }

        // Cup-total ladder.
        if SaveMilestone.cupTotalThresholds.contains(history.count) {
            out.append(.cupTotal(count: history.count))
        }

        // Streak ladder.
        let streak = currentStreakDays(
            history: history,
            clock: clock,
            calendar: calendar
        )
        if SaveMilestone.streakDayThresholds.contains(streak) {
            out.append(.streak(days: streak))
        }

        // New country.
        if let countryMilestone = newCountryMilestone(
            newRecord: newRecord,
            history: history
        ) {
            out.append(countryMilestone)
        }

        // New place.
        if let placeMilestone = newPlaceMilestone(
            newRecord: newRecord,
            history: history
        ) {
            out.append(placeMilestone)
        }

        // New currency.
        if let currencyMilestone = newCurrencyMilestone(
            newRecord: newRecord,
            history: history
        ) {
            out.append(currencyMilestone)
        }

        // Expensive (≥ 2× same-currency median, sample ≥ 10).
        if let expensiveMilestone = expensiveMilestone(
            newRecord: newRecord,
            history: history
        ) {
            out.append(expensiveMilestone)
        }

        return out
    }

    // MARK: - Streak

    /// Number of consecutive calendar days (in `calendar`'s locale)
    /// ending at `clock`'s start-of-day, working backward, where each
    /// day has at least one record. Returns 0 if today has no records
    /// in `history` (the coordinator ensures `newRecord` is in
    /// `history`, so this is rarely 0 in practice — but a backdated
    /// save can leave `today` empty).
    static func currentStreakDays(
        history: [Record],
        clock: Date,
        calendar: Calendar
    ) -> Int {
        let recordedDays: Set<Date> = Set(history.map {
            calendar.startOfDay(for: $0.date)
        })
        var streak = 0
        var cursor = calendar.startOfDay(for: clock)
        while recordedDays.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                break
            }
            cursor = prev
        }
        return streak
    }

    // MARK: - Novelty helpers

    private static func newCountryMilestone(
        newRecord: Record,
        history: [Record]
    ) -> SaveMilestone? {
        guard let code = newRecord.place.countryCode, !code.isEmpty else {
            return nil
        }
        let prior = history
            .lazy
            .filter { $0.id != newRecord.id }
            .compactMap { $0.place.countryCode }
        let priorSet = Set(prior)
        guard !priorSet.contains(code) else { return nil }
        let total = priorSet.count + 1
        guard SaveMilestone.countryOrdinalThresholds.contains(total) else {
            return nil
        }
        return .countryNew(code: code, total: total)
    }

    private static func newPlaceMilestone(
        newRecord: Record,
        history: [Record]
    ) -> SaveMilestone? {
        let prior = history
            .lazy
            .filter { $0.id != newRecord.id }
            .map { $0.place.id }
        let priorSet = Set(prior)
        guard !priorSet.contains(newRecord.place.id) else { return nil }
        let total = priorSet.count + 1
        guard SaveMilestone.placeOrdinalThresholds.contains(total) else {
            return nil
        }
        return .placeNew(name: newRecord.place.displayTitle, total: total)
    }

    private static func newCurrencyMilestone(
        newRecord: Record,
        history: [Record]
    ) -> SaveMilestone? {
        let code = newRecord.price.currencyCode
        guard !code.isEmpty else { return nil }
        let prior = history
            .lazy
            .filter { $0.id != newRecord.id }
            .map { $0.price.currencyCode }
        let priorSet = Set(prior)
        guard !priorSet.contains(code) else { return nil }
        let total = priorSet.count + 1
        guard SaveMilestone.currencyOrdinalThresholds.contains(total) else {
            return nil
        }
        return .currencyNew(code: code, total: total)
    }

    // MARK: - Expensive

    /// Compares `newRecord.price.amount` against the median of all
    /// same-currency prior records. Returns `nil` unless:
    ///
    /// 1. The same-currency prior history is at least
    ///    `expensiveMinSampleSize` records (otherwise "median" is
    ///    not statistically meaningful — would call every other
    ///    coffee "expensive").
    /// 2. `newRecord.price.amount >= median × expensiveFactor`.
    ///
    /// We stay strictly within the `newRecord`'s currency on purpose:
    /// no FX dependency, and what counts as "expensive" is naturally
    /// scoped to the currency the user is paying in. A 6 EUR coffee
    /// in a JPY-only history can't fire `.expensive` — the user
    /// needs ≥ 10 EUR-priced records first.
    private static func expensiveMilestone(
        newRecord: Record,
        history: [Record]
    ) -> SaveMilestone? {
        let sameCurrency = history.filter {
            $0.id != newRecord.id
                && $0.price.currencyCode == newRecord.price.currencyCode
        }
        guard sameCurrency.count >= SaveMilestone.expensiveMinSampleSize else {
            return nil
        }
        let amounts = sameCurrency.map(\.price.amount).sorted(by: <)
        let median = amounts[amounts.count / 2]
        let factor = Decimal(SaveMilestone.expensiveFactor)
        let threshold = median * factor
        guard newRecord.price.amount >= threshold else { return nil }
        return .expensive(
            record: newRecord,
            factor: SaveMilestone.expensiveFactor
        )
    }
}

import Foundation

/// Pure-core, deterministic evaluator that turns the user's data into
/// a per-id `AchievementProgress` snapshot (C82 — Phase 8 v1).
///
/// `AchievementEvaluator` answers "which badges are unlocked?".
/// This sibling answers "for any catalog id (locked or not), how far
/// has the user come?". Used by:
///
/// - `AchievementDetailSheet` (this checkpoint) — locked-branch
///   progress bar + hint copy.
/// - Home strip horizontal scroll (C83) — circular progress ring.
/// - All Achievements full-screen grid (C84) — inline progress bar
///   under each tile.
///
/// Why split from `AchievementEvaluator`
/// -------------------------------------
///
/// Same inputs (`records`, `profile`, `fxSnapshot`, `now`, `calendar`),
/// different output shape. Keeping them separate keeps each
/// evaluator small and single-purpose; they share underlying tunables
/// (`AchievementEvaluator.experimenterMinDistinctDrinks`, …) and the
/// same FX-conversion helper (`AchievementEvaluator.convertToAnchor`),
/// so they cannot drift on the unlock criterion.
///
/// Determinism: calling `progress(for:…)` twice with the same
/// arguments always yields the same value. No randomness, no
/// I/O, no caching.
public enum AchievementProgressEvaluator {

    /// Returns the progress snapshot for `id` against the supplied
    /// data. Always returns a value (never `nil`); locked
    /// achievements return progress with `current < target`.
    ///
    /// - Parameters:
    ///   - id: Catalog id to evaluate. All `AchievementID.allCases`
    ///     are handled — exhaustively, by Swift's switch.
    ///   - records: All user records (any order; sorted internally
    ///     where the per-id helper needs it).
    ///   - profile: User profile. Only `createdAt` matters today
    ///     (Newcomer window).
    ///   - fxSnapshot: Optional FX data for Big-Spender USD
    ///     conversion. Same degraded-mode semantics as
    ///     `AchievementEvaluator` — `nil` means foreign-currency
    ///     records skip.
    ///   - now: Current wall-clock; used by Newcomer.
    ///   - calendar: Calendar for day / hour bucketing.
    public static func progress(
        for id: AchievementID,
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AchievementProgress {
        let sorted = records.sorted { $0.date < $1.date }
        switch id {
        case .newcomer:
            return newcomer(profile: profile, now: now)
        case .experimenter:
            return experimenter(records: sorted)
        case .morningPerson:
            return morningPerson(records: sorted, calendar: calendar)
        case .drinkLover:
            return drinkLover(records: sorted)
        case .streakKeeper:
            return streakKeeper(records: sorted, calendar: calendar)
        case .bigSpender:
            return bigSpender(records: sorted, fxSnapshot: fxSnapshot)
        case .explorer:
            return explorer(records: sorted)
        case .traveller:
            return traveller(records: sorted)
        }
    }

    // MARK: - Per-id helpers
    //
    // Each helper picks the *most natural* progress representation
    // for its rule. Where the unlock rule has multiple gates
    // (Morning Person: ≥ 20 records AND ≥ 60% morning), the helper
    // picks the gate that's currently **further from completion** so
    // the progress bar tracks the active blocker, not the easy one.

    /// 30-day welcome window. `current = 1` while window is open,
    /// `0` once it has elapsed (or before profile creation, which
    /// shouldn't happen in practice but is treated as "not yet
    /// in window").
    static func newcomer(profile: UserProfile, now: Date) -> AchievementProgress {
        let secondsInWindow = TimeInterval(AchievementEvaluator.newcomerWindowDays * 24 * 60 * 60)
        let elapsed = now.timeIntervalSince(profile.createdAt)
        let inWindow = elapsed >= 0 && elapsed <= secondsInWindow
        return AchievementProgress(
            id: .newcomer,
            current: inWindow ? 1 : 0,
            target: 1
        )
    }

    /// Distinct drink-types ever logged. Caps at the unlock threshold
    /// so the `current` field doesn't grow unboundedly past the
    /// target (would still display correctly, but the bar would look
    /// like a stuck 100% — easier to reason about with a clean cap).
    static func experimenter(records: [Record]) -> AchievementProgress {
        var seen: Set<String> = []
        for record in records { seen.insert(record.drinkTypeID) }
        let target = AchievementEvaluator.experimenterMinDistinctDrinks
        return AchievementProgress(
            id: .experimenter,
            current: min(seen.count, target),
            target: target
        )
    }

    /// Two-gate rule. The progress bar picks the *currently dominant*
    /// gate — whichever fraction is smaller — so the bar always
    /// tracks the user's actual blocker. Records-gate dominates
    /// while `total < 20`, ratio-gate after.
    ///
    /// We don't expose the gate as data — the hint copy in the UI
    /// happens to render the same single sentence ("60% before 11
    /// am, with 20+ records") regardless of which gate is active,
    /// so the user sees consistent copy and the visual bar adjusts.
    static func morningPerson(
        records: [Record],
        calendar: Calendar
    ) -> AchievementProgress {
        let total = records.count
        let recordsGateTarget = AchievementEvaluator.morningMinRecords
        if total < recordsGateTarget {
            return AchievementProgress(
                id: .morningPerson,
                current: total,
                target: recordsGateTarget
            )
        }
        var morningCount = 0
        for record in records {
            let hour = calendar.component(.hour, from: record.date)
            if hour < AchievementEvaluator.morningHourCutoff {
                morningCount += 1
            }
        }
        let ratioTarget = Int(ceil(AchievementEvaluator.morningRatio * Double(total)))
        return AchievementProgress(
            id: .morningPerson,
            current: morningCount,
            target: max(ratioTarget, 1)
        )
    }

    /// First-20-records rule. Two phases:
    /// - Phase A (records < 20): bar tracks "records logged toward
    ///   the 20-record evaluation window". target = 20, current =
    ///   total. The hint copy is generic ("your favourite reveals
    ///   itself in your first 20 records") so it reads correctly in
    ///   either phase.
    /// - Phase B (records ≥ 20): bar tracks "max-count drink in your
    ///   first 20 records vs the 14-of-20 dominance threshold".
    ///   target = 14, current = maxCountInFirst20.
    ///
    /// Note: in Phase B the unlock state is determinate — first-20
    /// is fixed once the user has 20+ records. The progress bar
    /// becomes a mostly-static "you got 12 of 14" or
    /// "you got the unlock". That's intentional: it's an honest
    /// visualisation of why the badge is or isn't unlocked.
    static func drinkLover(records: [Record]) -> AchievementProgress {
        let minRecords = AchievementEvaluator.drinkLoverMinRecords
        if records.count < minRecords {
            return AchievementProgress(
                id: .drinkLover,
                current: records.count,
                target: minRecords
            )
        }
        let firstWindow = records.prefix(minRecords)
        var counts: [String: Int] = [:]
        for record in firstWindow {
            counts[record.drinkTypeID, default: 0] += 1
        }
        let maxCount = counts.values.max() ?? 0
        let target = Int(ceil(
            Double(minRecords) * AchievementEvaluator.drinkLoverDominanceRatio
        ))
        return AchievementProgress(
            id: .drinkLover,
            current: maxCount,
            target: target
        )
    }

    /// Longest run of consecutive day-starts seen in the records.
    /// Doesn't have to be currently active — once a 10-run happened,
    /// the badge stays unlocked. The progress bar shows the longest
    /// run so far against the 10-day target.
    static func streakKeeper(
        records: [Record],
        calendar: Calendar
    ) -> AchievementProgress {
        let target = AchievementEvaluator.streakKeeperDays
        if records.isEmpty {
            return AchievementProgress(id: .streakKeeper, current: 0, target: target)
        }
        let dayStarts = Array(
            Set(records.map { calendar.startOfDay(for: $0.date) })
        ).sorted()
        if dayStarts.count == 1 {
            return AchievementProgress(id: .streakKeeper, current: 1, target: target)
        }
        var run = 1
        var longest = 1
        for index in 1..<dayStarts.count {
            let prev = dayStarts[index - 1]
            let curr = dayStarts[index]
            let days = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
            if days == 1 { run += 1 } else { run = 1 }
            longest = max(longest, run)
        }
        return AchievementProgress(
            id: .streakKeeper,
            current: min(longest, target),
            target: target
        )
    }

    /// Cumulative spend, FX-converted to USD via the same helper the
    /// unlock evaluator uses. Truncated to integer dollars for the
    /// progress bar / hint slot ("$48 of $60") — sub-dollar precision
    /// would clutter the UI without adding signal.
    static func bigSpender(
        records: [Record],
        fxSnapshot: FXSnapshot?
    ) -> AchievementProgress {
        var cumulative: Decimal = 0
        for record in records {
            guard let usd = AchievementEvaluator.convertToAnchor(
                record.price,
                fxSnapshot: fxSnapshot
            ) else { continue }
            cumulative += usd.amount
        }
        let targetDecimal = AchievementEvaluator.bigSpenderUSDThreshold
        let truncated = (cumulative as NSDecimalNumber).intValue
        let target = (targetDecimal as NSDecimalNumber).intValue
        return AchievementProgress(
            id: .bigSpender,
            current: min(max(truncated, 0), target),
            target: target
        )
    }

    /// Distinct places by `placeKey`. Same key as the unlock rule.
    static func explorer(records: [Record]) -> AchievementProgress {
        var seen: Set<String> = []
        for record in records { seen.insert(AchievementEvaluator.placeKey(record.place)) }
        let target = AchievementEvaluator.explorerMinDistinctPlaces
        return AchievementProgress(
            id: .explorer,
            current: min(seen.count, target),
            target: target
        )
    }

    /// Distinct ISO countries (uppercased), `nil`/empty codes ignored.
    /// Same dedup logic as the unlock rule.
    static func traveller(records: [Record]) -> AchievementProgress {
        var seen: Set<String> = []
        for record in records {
            guard let code = record.place.countryCode, !code.isEmpty else { continue }
            seen.insert(code.uppercased())
        }
        let target = AchievementEvaluator.travellerMinDistinctCountries
        return AchievementProgress(
            id: .traveller,
            current: min(seen.count, target),
            target: target
        )
    }
}

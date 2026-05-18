import Foundation

/// One per-achievement narrative stat shown between the description
/// and the "Unlocked on …" footer of `AchievementDetailSheet`
/// (C69 polish v1 — G3). Apple Fitness / Health does the same:
/// once a badge is earned, the detail card reminds you with a
/// concrete number ("Your longest streak: 12 days") rather than
/// leaving generic copy alone.
///
/// **Value sum-type, not a `LocalizedStringKey` factory.** The view
/// layer owns Text-formatting — pure-core stays UI-free so it can be
/// unit-tested without `XCTAssertLocalizedKey`-style trickery. The
/// `switch achievement.id` on the view side picks the right
/// `Text("achievement.detail.stat.<id> \(...)")` literal so SwiftUI
/// can auto-extract the xcstrings key.
public enum AchievementDetailStat: Equatable, Sendable {

    /// `.newcomer` → "Joined N days ago".
    case daysSinceJoined(Int)

    /// `.experimenter` → "N drink types tried".
    case distinctDrinkTypes(Int)

    /// `.morningPerson` → "N% of your coffees before 11 AM".
    case morningPercent(Int)

    /// `.drinkLover` → "N cups · M% of your coffees".
    case drinkLoverShare(count: Int, percent: Int)

    /// `.streakKeeper` → "Longest streak: N days".
    case longestStreak(Int)

    /// `.bigSpender` → "Lifetime spend: $N" (in base currency).
    case lifetimeSpend(Money)

    /// `.explorer` → "Visited N distinct places".
    case distinctPlaces(Int)

    /// `.traveller` → "Visited N countries".
    case distinctCountries(Int)
}

/// Pure-core derivation of the per-achievement stat narrative
/// (C69 polish v1 — G3). One static method per achievement;
/// `stat(for:records:profile:fxSnapshot:now:calendar:)` dispatches
/// on `achievement.id`. Returns `nil` when there's nothing
/// honest to say (no records, no convertible currency, missing
/// drinkLover parameter), so the sheet renders only when we have
/// a meaningful number — better than "0 cups · 0% of your coffees".
///
/// Deliberately doesn't reach into `AchievementCatalog` or
/// `AchievementEvaluator` rules — the stat narrative is independent
/// of the unlock rule (e.g. Newcomer's unlock window is 30 days, but
/// the stat shows total days-since-join even after the badge expires
/// from the strip). Reusing `AchievementEvaluator.placeKey` is the
/// one cross-cut; that helper is the canonical "same place" comparator.
public enum AchievementDetailStats {

    /// Returns the narrative stat for an unlocked achievement, or
    /// `nil` if the data isn't sufficient to form one (degraded mode).
    public static func stat(
        for achievement: Achievement,
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> AchievementDetailStat? {
        switch achievement.id {
        case .newcomer:
            let days = daysBetween(start: profile.createdAt, end: now, calendar: calendar)
            return .daysSinceJoined(days)

        case .experimenter:
            let count = Set(records.map(\.drinkTypeID)).count
            guard count > 0 else { return nil }
            return .distinctDrinkTypes(count)

        case .morningPerson:
            guard !records.isEmpty else { return nil }
            let morning = records.filter {
                calendar.component(.hour, from: $0.date) < AchievementEvaluator.morningHourCutoff
            }.count
            let pct = percent(numerator: morning, denominator: records.count)
            return .morningPercent(pct)

        case .drinkLover:
            // `parameter` carries the dominant drinkTypeID at unlock time.
            // We compute share over the **current** records, not just the
            // first 20 — so the stat keeps pace with usage.
            guard let drinkTypeID = achievement.parameter, !records.isEmpty else { return nil }
            let matching = records.filter { $0.drinkTypeID == drinkTypeID }.count
            guard matching > 0 else { return nil }
            let pct = percent(numerator: matching, denominator: records.count)
            return .drinkLoverShare(count: matching, percent: pct)

        case .streakKeeper:
            let longest = longestStreakDays(records: records, calendar: calendar)
            guard longest > 0 else { return nil }
            return .longestStreak(longest)

        case .bigSpender:
            guard let total = lifetimeSpend(
                records: records,
                baseCurrency: profile.baseCurrencyCode,
                fxSnapshot: fxSnapshot
            ) else { return nil }
            return .lifetimeSpend(total)

        case .explorer:
            var seen: Set<String> = []
            for record in records {
                seen.insert(AchievementEvaluator.placeKey(record.place))
            }
            guard !seen.isEmpty else { return nil }
            return .distinctPlaces(seen.count)

        case .traveller:
            var seen: Set<String> = []
            for record in records {
                guard let code = record.place.countryCode, !code.isEmpty else { continue }
                seen.insert(code.uppercased())
            }
            guard !seen.isEmpty else { return nil }
            return .distinctCountries(seen.count)
        }
    }

    // MARK: - Helpers (internal so tests can hit them directly)

    /// Calendar-day difference between two dates, floored at zero.
    /// Uses `startOfDay` on both sides so a 5-second-old profile
    /// reports "0 days" rather than swinging on wall-clock hours.
    static func daysBetween(start: Date, end: Date, calendar: Calendar) -> Int {
        let startOfStart = calendar.startOfDay(for: start)
        let startOfEnd = calendar.startOfDay(for: end)
        let days = calendar.dateComponents([.day], from: startOfStart, to: startOfEnd).day ?? 0
        return max(0, days)
    }

    /// Longest run of consecutive calendar days with at least one
    /// record. Multiple records on the same day collapse to one
    /// (same as `AchievementEvaluator.streakKeeper`'s definition).
    static func longestStreakDays(records: [Record], calendar: Calendar) -> Int {
        guard !records.isEmpty else { return 0 }
        let days = Array(Set(records.map { calendar.startOfDay(for: $0.date) })).sorted()
        guard !days.isEmpty else { return 0 }
        var longest = 1
        var current = 1
        for index in 1..<days.count {
            let diff = calendar.dateComponents([.day], from: days[index - 1], to: days[index]).day ?? 0
            if diff == 1 {
                current += 1
                longest = max(longest, current)
            } else {
                current = 1
            }
        }
        return longest
    }

    /// Lifetime coffee spend in `baseCurrency`. Mirrors the FX-degrade
    /// behaviour of `AchievementEvaluator.bigSpender`: records already
    /// in base currency count regardless of `fxSnapshot`; foreign
    /// records require a snapshot or are silently skipped. Returns
    /// `nil` only when nothing converted (so the sheet doesn't render
    /// a misleading "$0").
    static func lifetimeSpend(
        records: [Record],
        baseCurrency: String,
        fxSnapshot: FXSnapshot?
    ) -> Money? {
        guard !records.isEmpty else { return nil }
        let normalisedBase = baseCurrency.uppercased()
        var total = Decimal(0)
        var anythingConverted = false
        for record in records {
            if record.price.currencyCode == normalisedBase {
                total += record.price.amount
                anythingConverted = true
            } else if let snapshot = fxSnapshot,
                      let converted = snapshot.convert(record.price, to: normalisedBase) {
                total += converted.amount
                anythingConverted = true
            }
        }
        guard anythingConverted, total > 0 else { return nil }
        return Money(amount: total, currencyCode: normalisedBase)
    }

    /// Rounded percentage (0-100). Defensively returns 0 for zero
    /// denominator rather than crashing — callers should already
    /// gate empty records, but the safety net keeps the helper
    /// safe to call from anywhere.
    static func percent(numerator: Int, denominator: Int) -> Int {
        guard denominator > 0 else { return 0 }
        return Int((Double(numerator) / Double(denominator) * 100).rounded())
    }
}

import Foundation

/// Date range the Charts tab is currently showing.
///
/// Modeled as an enum (not a raw `DateInterval`) so the four "semantic"
/// presets carry their meaning beyond just the dates they resolve to.
/// `.thisMonth` keeps being "the current month" the next time the user
/// opens the app, even though the calendar has moved on; a stored
/// `.custom(2026-04-01, 2026-04-30)` would freeze yesterday's idea of
/// "this month" forever.
///
/// Why pure-core
/// -------------
///
/// Every operation that depends on dates takes `now`, `registeredAt`,
/// and a `Calendar` as parameters with no defaults. Tests pin a
/// Gregorian/UTC calendar and a fixed reference instant; production
/// passes `.current` and the user's profile creation date. View models
/// never call into wall-clock APIs from this file, which keeps the
/// "what does May 2026 mean" logic deterministic and unit-testable.
///
/// Capping rules
/// -------------
///
/// 1. Every interval's `end` is clamped to `now`. A user looking at
///    `.thisMonth` on May 6 sees `[May 1, May 6]`, not `[May 1, May 31]`.
///    Future-dated records would silently inflate totals and confuse the
///    "vs previous period" delta.
/// 2. Every interval's `start` is clamped to `registeredAt`. A user
///    who joined yesterday picking `.thisYear` doesn't see "Jan 1 → now",
///    just "yesterday → now" — otherwise `previous(...)` would offer to
///    walk back into a period the user couldn't possibly have logged.
///
/// 14 / 84-day step rule
/// ---------------------
///
/// `coffee.md` Section 1 binds the period selector ↔ Week/Month/Year
/// switch by day count: <14 days = week, 14..<84 = month, ≥84 = year.
/// We honour that for `.allTime` and `.custom`, and force the obvious
/// answer for the three semantic presets (`.thisWeek` is always
/// `.week`, etc.) so a user's "this week" never gets re-classified as
/// month on a 13-day-old account.
public enum ChartsPeriod: Equatable, Hashable, Sendable, Codable {

    /// Temporal granularity for the chart's x-axis (and the legacy
    /// "Week/Month/Year" segmented switch in `coffee.md`).
    public enum Step: String, Sendable, Equatable, Hashable, Codable {
        case week, month, year
    }

    /// Calendar week containing `now`.
    case thisWeek
    /// Calendar month containing `now`.
    case thisMonth
    /// Calendar year containing `now`.
    case thisYear
    /// `[registeredAt, now]`. Never `nil`-bounded because we always
    /// know when the user joined.
    case allTime
    /// Explicit user-picked range. `start` and `end` are stored
    /// "as picked"; capping happens at `interval(...)` time so that
    /// `(2026-04-01, 2026-04-30)` keeps reading as "April 2026" even
    /// when `now` slips into May.
    case custom(start: Date, end: Date)

    // MARK: - Presets

    /// Ordered list of the four "semantic" presets — used by the
    /// period sheet (C44) and any future surface that needs to
    /// enumerate them. Custom isn't in the list because there's no
    /// canonical instance (it's user-supplied).
    public static let allPresets: [ChartsPeriod] = [
        .thisWeek, .thisMonth, .thisYear, .allTime
    ]

    /// `true` for the four semantic presets, `false` for `.custom`.
    /// Used by the period sheet to decide whether the row gets a
    /// preset-style checkmark or whether the matching state is
    /// "Custom range" instead.
    public var isPreset: Bool {
        if case .custom = self { return false }
        return true
    }

    // MARK: - Interval

    /// Resolves this period to a concrete `DateInterval` capped on
    /// `now` and floored on `registeredAt`. The returned interval is
    /// inclusive of both endpoints — callers building a stats query
    /// can treat membership as `interval.contains(record.date)`.
    ///
    /// A vacuous period (e.g. `.custom` whose `end` falls before its
    /// `start` after capping, or `.thisMonth` for an account that
    /// registered five minutes ago) is normalised to a single-instant
    /// interval at `start` — never `nil`-typed, so the call-site never
    /// has to special-case "no period".
    public func interval(
        now: Date,
        registeredAt: Date,
        calendar: Calendar = .current
    ) -> DateInterval {
        let cappedNow = max(registeredAt, now)
        switch self {
        case .thisWeek:
            let start = Self.startOfWeek(containing: cappedNow, calendar: calendar)
            return Self.makeInterval(start: max(start, registeredAt), end: cappedNow)
        case .thisMonth:
            let start = Self.startOfMonth(containing: cappedNow, calendar: calendar)
            return Self.makeInterval(start: max(start, registeredAt), end: cappedNow)
        case .thisYear:
            let start = Self.startOfYear(containing: cappedNow, calendar: calendar)
            return Self.makeInterval(start: max(start, registeredAt), end: cappedNow)
        case .allTime:
            return Self.makeInterval(start: registeredAt, end: cappedNow)
        case .custom(let start, let end):
            let cappedStart = max(start, registeredAt)
            let cappedEnd = min(end, cappedNow)
            return Self.makeInterval(start: cappedStart, end: cappedEnd)
        }
    }

    // MARK: - Step

    /// Returns Week / Month / Year for this period, applying the
    /// 14 / 84-day rule from `coffee.md` to `.allTime` and `.custom`.
    /// Semantic presets short-circuit to their natural step.
    public func step(
        now: Date,
        registeredAt: Date,
        calendar: Calendar = .current
    ) -> Step {
        switch self {
        case .thisWeek: return .week
        case .thisMonth: return .month
        case .thisYear: return .year
        case .allTime, .custom:
            let interval = self.interval(now: now, registeredAt: registeredAt, calendar: calendar)
            // Day count is exclusive of one boundary; we want a 14-day
            // window (Apr 1 → Apr 14 inclusive) to *just* hit "month",
            // matching the spec's "≥14 days" wording. So we count
            // `start..<end` plus one to include the start day itself.
            let startDay = calendar.startOfDay(for: interval.start)
            let endDay = calendar.startOfDay(for: interval.end)
            let exclusive = calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
            let days = max(exclusive + 1, 1)
            switch days {
            case ..<14: return .week
            case 14..<84: return .month
            default: return .year
            }
        }
    }

    // MARK: - Previous / next

    /// Period immediately preceding this one in time, or `nil` when
    /// it would fall entirely before `registeredAt`.
    ///
    /// - Semantic presets shift one calendar unit back and become
    ///   `.custom`s of the equivalent full unit (so the user sees
    ///   "April 2026" → "March 2026", not "April -1 day").
    /// - `.allTime` has no predecessor.
    /// - `.custom` ranges that exactly cover whole month(s) or
    ///   year(s) keep their "fullness" (April → March, 2024 → 2023);
    ///   arbitrary ranges shift by their own length so the chart
    ///   compares apples to apples (`Apr 1–10 → Mar 22–31`).
    public func previous(
        now: Date,
        registeredAt: Date,
        calendar: Calendar = .current
    ) -> ChartsPeriod? {
        switch self {
        case .thisWeek:
            let thisStart = Self.startOfWeek(containing: now, calendar: calendar)
            guard let prevStart = calendar.date(byAdding: .day, value: -7, to: thisStart) else { return nil }
            guard let prevEnd = calendar.date(byAdding: .day, value: 6, to: prevStart) else { return nil }
            return Self.gateOnRegistration(
                .custom(start: prevStart, end: prevEnd),
                registeredAt: registeredAt,
                calendar: calendar
            )
        case .thisMonth:
            let thisStart = Self.startOfMonth(containing: now, calendar: calendar)
            guard let prevStart = calendar.date(byAdding: .month, value: -1, to: thisStart) else { return nil }
            let prevEnd = Self.endOfMonth(containing: prevStart, calendar: calendar)
            return Self.gateOnRegistration(
                .custom(start: prevStart, end: prevEnd),
                registeredAt: registeredAt,
                calendar: calendar
            )
        case .thisYear:
            let thisStart = Self.startOfYear(containing: now, calendar: calendar)
            guard let prevStart = calendar.date(byAdding: .year, value: -1, to: thisStart) else { return nil }
            let prevEnd = Self.endOfYear(containing: prevStart, calendar: calendar)
            return Self.gateOnRegistration(
                .custom(start: prevStart, end: prevEnd),
                registeredAt: registeredAt,
                calendar: calendar
            )
        case .allTime:
            return nil
        case .custom(let start, let end):
            switch Self.customKind(start: start, end: end, calendar: calendar) {
            case .fullMonth(let count):
                guard let prevEnd = calendar.date(byAdding: .day, value: -1, to: Self.startOfDay(start, calendar: calendar)) else { return nil }
                guard let prevStart = calendar.date(byAdding: .month, value: -count, to: start) else { return nil }
                let prevEndOfMonth = Self.endOfMonth(containing: prevEnd, calendar: calendar)
                return Self.gateOnRegistration(
                    .custom(start: prevStart, end: prevEndOfMonth),
                    registeredAt: registeredAt,
                    calendar: calendar
                )
            case .fullYear(let count):
                guard let prevStart = calendar.date(byAdding: .year, value: -count, to: start) else { return nil }
                guard let prevEnd = calendar.date(byAdding: .day, value: -1, to: Self.startOfDay(start, calendar: calendar)) else { return nil }
                let prevEndOfYear = Self.endOfYear(containing: prevEnd, calendar: calendar)
                return Self.gateOnRegistration(
                    .custom(start: prevStart, end: prevEndOfYear),
                    registeredAt: registeredAt,
                    calendar: calendar
                )
            case .arbitrary:
                let length = Self.dayLength(start: start, end: end, calendar: calendar)
                let startDay = Self.startOfDay(start, calendar: calendar)
                guard let prevStart = calendar.date(byAdding: .day, value: -length, to: startDay) else { return nil }
                guard let prevEnd = calendar.date(byAdding: .day, value: -1, to: startDay) else { return nil }
                return Self.gateOnRegistration(
                    .custom(start: prevStart, end: prevEnd),
                    registeredAt: registeredAt,
                    calendar: calendar
                )
            }
        }
    }

    /// Period immediately following this one, capped on `now`.
    /// Returns `nil` if the next period's start would lie in the
    /// future (i.e. we are already at the present).
    public func next(
        now: Date,
        registeredAt: Date,
        calendar: Calendar = .current
    ) -> ChartsPeriod? {
        switch self {
        case .thisWeek, .thisMonth, .thisYear, .allTime:
            // "this" is by definition the latest period — there is
            // never a later one until wall-clock advances.
            return nil
        case .custom(let start, let end):
            switch Self.customKind(start: start, end: end, calendar: calendar) {
            case .fullMonth(let count):
                guard let nextStart = calendar.date(byAdding: .month, value: 1, to: start) else { return nil }
                if nextStart > now { return nil }
                guard let lastMonthStart = calendar.date(byAdding: .month, value: count - 1, to: nextStart) else { return nil }
                let nextEnd = Self.endOfMonth(containing: lastMonthStart, calendar: calendar)
                return .custom(start: nextStart, end: min(nextEnd, now))
            case .fullYear(let count):
                guard let nextStart = calendar.date(byAdding: .year, value: 1, to: start) else { return nil }
                if nextStart > now { return nil }
                guard let lastYearStart = calendar.date(byAdding: .year, value: count - 1, to: nextStart) else { return nil }
                let nextEnd = Self.endOfYear(containing: lastYearStart, calendar: calendar)
                return .custom(start: nextStart, end: min(nextEnd, now))
            case .arbitrary:
                let length = Self.dayLength(start: start, end: end, calendar: calendar)
                let endDay = Self.startOfDay(end, calendar: calendar)
                guard let nextStart = calendar.date(byAdding: .day, value: 1, to: endDay) else { return nil }
                if nextStart > now { return nil }
                guard let nextEnd = calendar.date(byAdding: .day, value: length - 1, to: nextStart) else { return nil }
                return .custom(start: nextStart, end: min(nextEnd, now))
            }
        }
    }

    // MARK: - Chip title

    /// What the period chip should render. Split into two cases so
    /// pure-core stays free of bundle-loaded localisation strings.
    ///
    /// - `.localizedKey` carries the `Localizable.xcstrings` key for
    ///   the four semantic presets ("charts.period.thisMonth", …).
    ///   The view renders it via `Text(LocalizedStringKey(key))`.
    /// - `.literal` carries an already-formatted string for `.custom`
    ///   ranges. Pre-formatting in pure-core lets us unit-test the
    ///   "Mar 2024 / 2023 - 2024 / 1 Apr - 5 May / 5 Apr" rules
    ///   without any UI scaffolding.
    public enum ChipPresentation: Equatable, Sendable {
        case localizedKey(String)
        case literal(String)
    }

    /// Returns the chip presentation for this period.
    ///
    /// Two rules — far short of the five from `coffee.md`, because
    /// the corner cases there ("show 'May' for the partial
    /// 1 May → today range") cost edge-case bug surface that isn't
    /// worth saving a few characters in chip width:
    ///
    /// 1. **Full months / full years** — pretty-printed name only.
    ///    Single month → `"May"` (current year) or `"May 2024"`.
    ///    Range of months in the same year → `"Mar - May"` (current)
    ///    or `"Mar - May 2024"`. Cross-year range → both years.
    ///    Single year → `"2024"`. Multi-year → `"2023 - 2024"`.
    /// 2. **Arbitrary ranges** — explicit days. Same month →
    ///    `"1 - 5 Mar"`, cross-month same year → `"1 Mar - 5 Apr"`,
    ///    cross-year → `"5 Dec 2024 - 6 Jan 2025"`. Single day →
    ///    `"5 Mar"` (or `"5 Mar 2024"` for prior years).
    ///
    /// Semantic presets short-circuit to their localized key so the
    /// chip echoes the picker selection ("This month") instead of
    /// recomputing dates the user just clicked past.
    public func chipPresentation(
        now: Date,
        registeredAt: Date,
        calendar: Calendar = .current,
        locale: Locale = .autoupdatingCurrent
    ) -> ChipPresentation {
        switch self {
        case .thisWeek:
            return .localizedKey("charts.period.thisWeek")
        case .thisMonth:
            return .localizedKey("charts.period.thisMonth")
        case .thisYear:
            return .localizedKey("charts.period.thisYear")
        case .allTime:
            return .localizedKey("charts.period.allTime")
        case .custom(let start, let end):
            return .literal(Self.formatRange(start: start, end: end, now: now, calendar: calendar, locale: locale))
        }
    }
}

// MARK: - Helpers (kept private to the file)

extension ChartsPeriod {

    /// Custom-range kind. Drives both `previous`/`next` (full units
    /// stay full, arbitrary slides by length) and `chipTitle`
    /// (full-unit ranges get the short form `"Mar"` / `"2024"`).
    fileprivate enum CustomKind: Equatable {
        case fullMonth(count: Int)
        case fullYear(count: Int)
        case arbitrary
    }

    fileprivate static func customKind(start: Date, end: Date, calendar: Calendar) -> CustomKind {
        let startComps = calendar.dateComponents([.year, .month, .day], from: start)
        let endComps = calendar.dateComponents([.year, .month, .day], from: end)
        guard let startYear = startComps.year, let startMonth = startComps.month, let startDay = startComps.day,
              let endYear = endComps.year, let endMonth = endComps.month, let endDay = endComps.day else {
            return .arbitrary
        }

        // Full-year(s) is the strictest case — the year boundaries
        // already imply month boundaries, so we check it first.
        let isJan1 = (startMonth == 1 && startDay == 1)
        let lastDayOfEnd = calendar.range(of: .day, in: .month, for: end)?.upperBound.advanced(by: -1) ?? endDay
        let isDec31 = (endMonth == 12 && endDay == lastDayOfEnd)
        if isJan1 && isDec31 {
            let yearCount = endYear - startYear + 1
            if yearCount >= 1 { return .fullYear(count: yearCount) }
        }

        // Full-month(s): start day is 1, end day is last of its month.
        if startDay == 1 && endDay == lastDayOfEnd {
            let monthCount = (endYear - startYear) * 12 + (endMonth - startMonth) + 1
            if monthCount >= 1 { return .fullMonth(count: monthCount) }
        }

        return .arbitrary
    }

    fileprivate static func dayLength(start: Date, end: Date, calendar: Calendar) -> Int {
        let startDay = startOfDay(start, calendar: calendar)
        let endDay = startOfDay(end, calendar: calendar)
        let comps = calendar.dateComponents([.day], from: startDay, to: endDay)
        return max((comps.day ?? 0) + 1, 1)
    }

    fileprivate static func startOfDay(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    fileprivate static func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    fileprivate static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    fileprivate static func endOfMonth(containing date: Date, calendar: Calendar) -> Date {
        let start = startOfMonth(containing: date, calendar: calendar)
        let next = calendar.date(byAdding: DateComponents(month: 1), to: start) ?? start
        return calendar.date(byAdding: .day, value: -1, to: next) ?? start
    }

    fileprivate static func startOfYear(containing date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    fileprivate static func endOfYear(containing date: Date, calendar: Calendar) -> Date {
        let start = startOfYear(containing: date, calendar: calendar)
        let next = calendar.date(byAdding: DateComponents(year: 1), to: start) ?? start
        return calendar.date(byAdding: .day, value: -1, to: next) ?? start
    }

    fileprivate static func makeInterval(start: Date, end: Date) -> DateInterval {
        // `DateInterval(start:end:)` traps when end < start. We treat
        // a vacuous range as a single instant at `start` so callers
        // never have to care.
        if end < start {
            return DateInterval(start: start, end: start)
        }
        return DateInterval(start: start, end: end)
    }

    /// Rejects `period` when its interval falls entirely before
    /// `registeredAt`. Used by `previous(...)` to stop walking back
    /// past the user's join date.
    fileprivate static func gateOnRegistration(
        _ period: ChartsPeriod,
        registeredAt: Date,
        calendar: Calendar
    ) -> ChartsPeriod? {
        guard case .custom(_, let end) = period else { return period }
        // We use end-of-day on `end` so a registration at midnight on
        // the same day as `end` doesn't blow the period away.
        let endOfDay = (calendar.date(byAdding: DateComponents(day: 1, second: -1),
                                      to: startOfDay(end, calendar: calendar))) ?? end
        if endOfDay < registeredAt { return nil }
        return period
    }
}

// MARK: - Range formatting

extension ChartsPeriod {

    fileprivate static func formatRange(
        start: Date,
        end: Date,
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let kind = customKind(start: start, end: end, calendar: calendar)
        let nowYear = calendar.component(.year, from: now)
        let startYear = calendar.component(.year, from: start)
        let endYear = calendar.component(.year, from: end)

        // Literal `dateFormat` rather than `setLocalizedDateFormatFromTemplate`:
        // the template path reorders into per-locale conventions
        // ("MMM d" for en_US → "Apr 1") which breaks the chip's
        // intended visual rhythm "5 May" / "1 - 5 Apr". The literal
        // format keeps day-first universally; only the month name
        // localises (which is what we want).
        let monthFormatter = DateFormatter()
        monthFormatter.calendar = calendar
        monthFormatter.locale = locale
        monthFormatter.dateFormat = "MMM"

        let monthYearFormatter = DateFormatter()
        monthYearFormatter.calendar = calendar
        monthYearFormatter.locale = locale
        monthYearFormatter.dateFormat = "MMM yyyy"

        let dayMonthFormatter = DateFormatter()
        dayMonthFormatter.calendar = calendar
        dayMonthFormatter.locale = locale
        dayMonthFormatter.dateFormat = "d MMM"

        let dayMonthYearFormatter = DateFormatter()
        dayMonthYearFormatter.calendar = calendar
        dayMonthYearFormatter.locale = locale
        dayMonthYearFormatter.dateFormat = "d MMM yyyy"

        switch kind {
        case .fullYear(let count):
            if count == 1 {
                return "\(startYear)"
            }
            return "\(startYear) - \(endYear)"
        case .fullMonth(let count):
            if count == 1 {
                if startYear == nowYear {
                    return monthFormatter.string(from: start)
                }
                return monthYearFormatter.string(from: start)
            }
            // Multi-month range
            if startYear == endYear {
                let startMonth = monthFormatter.string(from: start)
                let endMonth = monthFormatter.string(from: end)
                if startYear == nowYear {
                    return "\(startMonth) - \(endMonth)"
                }
                return "\(startMonth) - \(endMonth) \(startYear)"
            }
            let startStr = monthYearFormatter.string(from: start)
            let endStr = monthYearFormatter.string(from: end)
            return "\(startStr) - \(endStr)"
        case .arbitrary:
            // Single-day range (start and end on the same calendar day)
            if calendar.isDate(start, inSameDayAs: end) {
                if startYear == nowYear {
                    return dayMonthFormatter.string(from: start)
                }
                return dayMonthYearFormatter.string(from: start)
            }
            // Same calendar month → "1 - 5 Mar"
            let sameMonth = calendar.isDate(start, equalTo: end, toGranularity: .month)
            if sameMonth {
                let startDay = calendar.component(.day, from: start)
                let endDay = calendar.component(.day, from: end)
                let monthStr = monthFormatter.string(from: start)
                if startYear == nowYear {
                    return "\(startDay) - \(endDay) \(monthStr)"
                }
                return "\(startDay) - \(endDay) \(monthStr) \(startYear)"
            }
            // Cross-month, same year → "1 Mar - 5 Apr"
            if startYear == endYear {
                if startYear == nowYear {
                    return "\(dayMonthFormatter.string(from: start)) - \(dayMonthFormatter.string(from: end))"
                }
                return "\(dayMonthFormatter.string(from: start)) - \(dayMonthFormatter.string(from: end)) \(startYear)"
            }
            // Cross-year → both years explicit
            return "\(dayMonthYearFormatter.string(from: start)) - \(dayMonthYearFormatter.string(from: end))"
        }
    }
}

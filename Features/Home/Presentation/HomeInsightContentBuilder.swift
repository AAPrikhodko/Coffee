import SwiftUI

/// Bridges `HomeInsight` payloads (C67 pure-core) into ready-to-render
/// `SwiftUI.Text` values for the three Home v2 surfaces: compact tile
/// (N6), full-width hero (N7), and `.medium` detail sheet (E2) — C70.
///
/// Why a separate builder
/// ----------------------
///
/// The same insight is rendered in three different scopes with three
/// different shapes — tile says "Cappuccino · 14 cups", hero says
/// "Cappuccino is your go-to" / "14 of 47 cups · 30%", detail
/// elaborates with the runner-up comparison. Putting that branching
/// inside the view (a `switch` per scope per insight kind) would mean
/// 24 view-level cases; pulling it into a builder makes those 24
/// cases live in one file, all next to each other, and lets the view
/// just consume `TileContent` / `HeroContent` / `DetailContent`
/// structs.
///
/// `Text(verbatim:)` is used for resolved names that originate as raw
/// strings (drink type / place type display name, city name) — those
/// were already localised upstream (drink catalogs go through
/// `NSLocalizedString` inside `CatalogDrinkType.displayName`), so
/// re-wrapping them in `LocalizedStringKey` would attempt a second
/// lookup against the verbatim name and fail.
///
/// Multi-arg `LocalizedStringKey` interpolations (`"key \(value)"`)
/// expand at render time using String Catalog placeholders. All
/// templates live in [Localizable.xcstrings](../../../Shared/Resources/Localizable.xcstrings)
/// under the `home.insights.{kind}.*` namespace.
///
/// Name resolution is injected as closures (rather than handing the
/// builder an `AppCatalogs` instance) so the builder stays UI-pure
/// and the VM remains the single owner of the catalog + custom-types
/// stream. Closures return `nil` for orphan ids (id points at a
/// deleted custom type) — the builder then falls back to localised
/// "unknown" copy rather than render a stale rawValue.
public enum HomeInsightContentBuilder {

    // MARK: - Shapes

    /// Content of one `HomeInsightTile`. Every kind maps onto the same
    /// three text lines (C113 polish): eyebrow `title`, the bold
    /// `primary` answer, and one short `secondary` fact.
    ///
    /// - `primaryIsNumeric` enables `.monospacedDigit()` so cup counts
    ///   and prices stop jumping when records flow in.
    /// - `secondary` is nullable — only a broken streak has nothing to
    ///   add.
    public struct TileContent {
        public let symbolName: String
        public let title: LocalizedStringKey
        public let primary: Text
        public let secondary: Text?
        public let primaryIsNumeric: Bool

        public init(
            symbolName: String,
            title: LocalizedStringKey,
            primary: Text,
            secondary: Text? = nil,
            primaryIsNumeric: Bool = false
        ) {
            self.symbolName = symbolName
            self.title = title
            self.primary = primary
            self.secondary = secondary
            self.primaryIsNumeric = primaryIsNumeric
        }
    }

    /// One big-number stat card in a detail sheet (C72 polish v2).
    ///
    /// Apple Health Activity detail pattern: a prominent value on
    /// top, a short label underneath. The hero row above already
    /// carries the headline metric — cards surface supporting
    /// numbers (share %, runner-up lead, longest streak, etc.).
    public struct DetailStatItem: Sendable {
        public let value: Text
        public let label: LocalizedStringKey
        public let valueIsNumeric: Bool

        public init(
            value: Text,
            label: LocalizedStringKey,
            valueIsNumeric: Bool = false
        ) {
            self.value = value
            self.label = label
            self.valueIsNumeric = valueIsNumeric
        }
    }

    /// Detail sheet content (E2 — used inside `HomeInsightDetailSheet`).
    /// C72 polish v1 reshaped the layout from centred-stack to R1
    /// (Apple Health "metric header"): icon on the left, prominent
    /// value top-right, title + description stacked under the value.
    /// C72 polish v2 replaces bullet `stats: [Text]` with
    /// `stats: [DetailStatItem]` big-number cards.
    ///
    /// ```
    /// ┌─────────────────────────────────────┐
    /// │ [icon  56pt]   MOSCOW               │ ← heroValue: title bold rounded
    /// │                Home base            │ ← title: subheadline secondary
    /// │                Where you have most..│ ← description: footnote secondary
    /// └─────────────────────────────────────┘
    /// [chart?]                              ← optional 140pt viz
    /// ┌ stat cards ┐                        ← big-number supporting stats
    /// [Close button via safeAreaInset.bottom — anchored, not in scroll]
    /// ```
    ///
    /// Every insight carries a `heroValue` — the one piece of
    /// information that the user came to this sheet to see (the
    /// drink name, the city, the price, the bucket). Defaults are
    /// kept for `chart` (nil) and `heroValueIsNumeric` (false) so
    /// the struct stays back-compat with any future callers that
    /// only want title + description + stats.
    public struct DetailContent {
        public let symbolName: String
        public let title: LocalizedStringKey
        public let description: LocalizedStringKey
        public let stats: [DetailStatItem]
        public let chart: HomeInsightChart?
        /// A line under the hero value (2026-12-20: the address of
        /// "My place").
        public let heroSubtitle: Text?
        /// Top-N priciest cups list (`biggestSpend`, C72 polish v3).
        public let topSpendEntries: [HomeInsightTopSpendEntry]?
        /// What the ⓘ next to the title explains (2026-12-20: the
        /// description is a short catchy line, the facts live here).
        public let descriptionInfoKey: LocalizedStringKey?
        /// Big, prominent value shown top-right in the R1 header
        /// (C72 polish v1). The "what" of the insight at a glance —
        /// drink name, city, formatted price, bucket name, day count.
        public let heroValue: Text
        /// Numeric values get `.monospacedDigit()` + bold weight so
        /// the digits don't dance on re-render and the number reads
        /// as data. Names stay regular semibold (text-like).
        public let heroValueIsNumeric: Bool

        public init(
            symbolName: String,
            title: LocalizedStringKey,
            description: LocalizedStringKey,
            stats: [DetailStatItem],
            heroValue: Text,
            heroValueIsNumeric: Bool = false,
            heroSubtitle: Text? = nil,
            chart: HomeInsightChart? = nil,
            topSpendEntries: [HomeInsightTopSpendEntry]? = nil,
            descriptionInfoKey: LocalizedStringKey? = nil
        ) {
            self.symbolName = symbolName
            self.title = title
            self.description = description
            self.stats = stats
            self.chart = chart
            self.heroSubtitle = heroSubtitle
            self.topSpendEntries = topSpendEntries
            self.descriptionInfoKey = descriptionInfoKey
            self.heroValue = heroValue
            self.heroValueIsNumeric = heroValueIsNumeric
        }
    }

    // MARK: - Public API

    public static func tile(
        for insight: HomeInsight,
        drinkTypeName: (String) -> String?,
        placeTypeName: (String) -> String? = { _ in nil },
        now: Date = Date()
    ) -> TileContent {
        let entry = HomeInsightCatalog.entry(for: insight.kind)
        let symbol = entry?.symbolName ?? "sparkles"
        let title = LocalizedStringKey(entry?.titleKey ?? "")

        func tile(_ primary: Text, numeric: Bool = false) -> TileContent {
            TileContent(symbolName: symbol, title: title, primary: primary, primaryIsNumeric: numeric)
        }

        switch insight {
        case .currentStreak(let activeDays, _, _):
            return tile(Text("home.insights.currentStreak.daysInARow \(activeDays)"), numeric: true)
        case .favouriteDrink(let drinkID, _, _, _, _, _, _):
            return tile(Text(verbatim: drinkTypeName(drinkID) ?? unknownDrinkString))
        case .favouriteCity(let cityName, _, _, _, _, _, _, _):
            return tile(Text(verbatim: cityName))
        case .favouritePlace(let name, _, _, _, _, _, _, _, _):
            return tile(Text(verbatim: name))
        case .biggestSpend(_, let convertedPrice, _, _, _, _):
            return tile(Text(verbatim: convertedPrice.formatted()), numeric: true)
        case .bestRatedDrink(let drinkID, _, _, _, _):
            return tile(Text(verbatim: drinkTypeName(drinkID) ?? unknownDrinkString))
        case .timeOfDayPattern(let bucket, _, _, _, _):
            return tile(Text(bucket.localizedNameKey))
        case .lifetime(let totalCups, _):
            return tile(Text("home.insights.cups \(totalCups)"), numeric: true)
        case .lifetimeSpend(let totalSpent, _, _):
            return tile(Text(verbatim: totalSpent.formatted()), numeric: true)
        case .latestSip(let record):
            return tile(Text(verbatim: relativeDayString(from: record.date, now: now)))
        }
    }

    /// - Parameter spentAtCurrentRate: some spend was converted from
    ///   other currencies at today's rate; the "Spent" ⓘ says so.
    public static func detail(
        for insight: HomeInsight,
        drinkTypeName: (String) -> String?,
        placeTypeName: (String) -> String? = { _ in nil },
        spentAtCurrentRate: Bool = false
    ) -> DetailContent {
        let entry = HomeInsightCatalog.entry(for: insight.kind)
        let symbol = entry?.symbolName ?? "sparkles"
        let title = LocalizedStringKey(entry?.titleKey ?? "")
        let description = LocalizedStringKey(entry?.detailDescriptionKey ?? "")

        switch insight {

        case .currentStreak(let activeDays, let longestEverDays, let cupsByDay):
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: streakDetailStats(
                    activeDays: activeDays,
                    longestEverDays: longestEverDays,
                    cupsByDay: cupsByDay
                ),
                heroValue: Text("home.insights.heroValue.days \(activeDays)"),
                heroValueIsNumeric: true,
                chart: .heatmap(cupsPerDay: cupsByDay),
                descriptionInfoKey: "home.insights.currentStreak.info"
            )

        case .favouriteDrink(
            let drinkID, let count, let totalCups,
            let runnerUpID, let runnerUpCount, let otherDistinctDrinkCount, let spent
        ):
            let topLabel = drinkTypeName(drinkID) ?? unknownDrinkString
            let runnerUpLabel = runnerUpID.flatMap { drinkTypeName($0) ?? unknownDrinkString }
            var stats = [shareCard(count: count, totalCups: totalCups)]
            if let spent {
                stats.append(DetailStatItem(
                    value: Text(verbatim: spent.formatted()),
                    label: "home.insights.stat.card.label.spentOnIt",
                    valueIsNumeric: true
                ))
            }
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: stats,
                heroValue: Text(verbatim: topLabel),
                chart: donutChart(
                    topCount: count,
                    topLabel: topLabel,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpLabel,
                    otherCount: max(totalCups - count - (runnerUpCount ?? 0), 0),
                    otherDistinctCount: otherDistinctDrinkCount,
                    otherKind: .drinkTypes
                )
            )

        case .favouriteCity(
            let cityName, _, let count, let totalCups,
            let runnerUpCityName, let runnerUpCount, let otherDistinctCityCount, let distinctPlaces
        ):
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: [
                    shareCard(count: count, totalCups: totalCups),
                    DetailStatItem(
                        value: Text("home.insights.stat.card.value.places \(distinctPlaces)"),
                        label: "home.insights.stat.card.label.placesInCity",
                        valueIsNumeric: true
                    )
                ],
                heroValue: Text(verbatim: cityName),
                chart: donutChart(
                    topCount: count,
                    topLabel: cityName,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpCityName,
                    otherCount: max(totalCups - count - (runnerUpCount ?? 0), 0),
                    otherDistinctCount: otherDistinctCityCount,
                    otherKind: .cities
                )
            )

        case .favouritePlace(
            let name, let address, let cityName, let count, let totalCups,
            let firstVisit, let runnerUpName, let runnerUpCount, let otherDistinctPlaceCount
        ):
            // The city only when the address doesn't already name it.
            let showsCity = cityName.map { city in
                !(address ?? "").localizedCaseInsensitiveContains(city) && !name.localizedCaseInsensitiveContains(city)
            } ?? false
            let subtitle = [address, showsCity ? cityName : nil]
                .compactMap { $0 }
                .joined(separator: ", ")
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: [
                    shareCard(count: count, totalCups: totalCups),
                    DetailStatItem(
                        value: Text(verbatim: firstVisitFormatter.string(from: firstVisit)),
                        label: "home.insights.stat.card.label.firstVisit"
                    )
                ],
                heroValue: Text(verbatim: name),
                heroSubtitle: subtitle.isEmpty ? nil : Text(verbatim: subtitle),
                chart: donutChart(
                    topCount: count,
                    topLabel: name,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpName,
                    otherCount: max(totalCups - count - (runnerUpCount ?? 0), 0),
                    otherDistinctCount: otherDistinctPlaceCount,
                    otherKind: .places
                )
            )

        case .biggestSpend(
            let originalPrice, let convertedPrice, _,
            _, _, let topSpends
        ):
            let converted = topSpends.contains {
                $0.originalPrice.currencyCode.uppercased() != $0.convertedPrice.currencyCode.uppercased()
            }
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: [],
                heroValue: Text(verbatim: biggestSpendHeroString(
                    original: originalPrice,
                    converted: convertedPrice
                )),
                heroValueIsNumeric: true,
                topSpendEntries: topSpends,
                descriptionInfoKey: converted ? "home.insights.biggestSpend.info" : nil
            )

        case .bestRatedDrink(let drinkID, let average, _, let ratingCounts, let othersAverage):
            let drinkName = drinkTypeName(drinkID) ?? unknownDrinkString
            let counts = ratingCounts.count == 5 ? ratingCounts : [0, 0, 0, 0, 0]
            var stats = [
                DetailStatItem(
                    value: Text("home.insights.stat.card.value.stars \(ratingString(average))"),
                    label: "home.insights.stat.card.label.yourAverage",
                    valueIsNumeric: true
                )
            ]
            if let othersAverage {
                stats.append(DetailStatItem(
                    value: Text("home.insights.stat.card.value.stars \(ratingString(othersAverage))"),
                    label: "home.insights.stat.card.label.avgOthers",
                    valueIsNumeric: true
                ))
            }
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: stats,
                heroValue: Text(verbatim: drinkName),
                chart: .ratingHistogram(
                    oneStar: counts[0],
                    twoStar: counts[1],
                    threeStar: counts[2],
                    fourStar: counts[3],
                    fiveStar: counts[4]
                ),
                descriptionInfoKey: "home.insights.bestRatedDrink.info"
            )

        case .timeOfDayPattern(let bucket, _, let bucketCounts, let totalCount, let favouriteHour):
            let bucketCount = bucketCounts[bucket] ?? 0
            let shareLabel: LocalizedStringKey = {
                switch bucket {
                case .morning:   return "home.insights.stat.card.label.shareMorning"
                case .afternoon: return "home.insights.stat.card.label.shareAfternoon"
                case .evening:   return "home.insights.stat.card.label.shareEvening"
                }
            }()
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: [
                    percentStatCard(
                        sharePercent(Double(bucketCount) / Double(max(totalCount, 1))),
                        label: shareLabel
                    ),
                    DetailStatItem(
                        value: Text(verbatim: hourRangeString(favouriteHour)),
                        label: "home.insights.stat.card.label.favouriteHour",
                        valueIsNumeric: true
                    )
                ],
                heroValue: Text(bucket.localizedNameKey),
                chart: .histogram(
                    morningCount: bucketCounts[.morning] ?? 0,
                    afternoonCount: bucketCounts[.afternoon] ?? 0,
                    eveningCount: bucketCounts[.evening] ?? 0
                ),
                descriptionInfoKey: "home.insights.timeOfDayPattern.info"
            )

        case .lifetime(let totalCups, let bars):
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: barStats(bars, format: { Text("home.insights.cups \(Int($0.rounded()))") }),
                heroValue: Text("home.insights.cups \(totalCups)"),
                heroValueIsNumeric: true,
                chart: .bars(bars, unit: .cups)
            )

        case .lifetimeSpend(let totalSpent, let unconvertedCount, let bars):
            let currency = totalSpent.currencyCode
            let money: (Double) -> Text = {
                Text(verbatim: Money(amount: Decimal($0.rounded()), currencyCode: currency).formatted(fractionDigits: 0))
            }
            let info: LocalizedStringKey? = {
                if unconvertedCount > 0 { return "home.insights.lifetimeSpend.info.unconverted \(unconvertedCount)" }
                if spentAtCurrentRate { return "home.insights.lifetimeSpend.info" }
                return nil
            }()
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: barStats(bars, format: money),
                heroValue: Text(verbatim: totalSpent.formatted()),
                heroValueIsNumeric: true,
                chart: .bars(bars, unit: .money(currencyCode: currency)),
                descriptionInfoKey: info
            )

        case .latestSip(let record):
            let drink = drinkTypeName(record.drinkTypeID) ?? unknownDrinkString
            var stats: [DetailStatItem] = [
                DetailStatItem(
                    value: Text(verbatim: latestSipDateFormatter.string(from: record.date)),
                    label: "home.insights.stat.card.label.loggedOn"
                ),
                DetailStatItem(
                    value: Text(verbatim: record.price.formattedPrice()),
                    label: "home.insights.stat.card.label.pricePaid",
                    valueIsNumeric: true
                )
            ]
            if let placeLine = latestSipPlaceLine(for: record.place) {
                stats.append(DetailStatItem(
                    value: Text(verbatim: placeLine),
                    label: "home.insights.stat.card.label.where"
                ))
            }
            if let rating = record.rating {
                stats.append(DetailStatItem(
                    value: Text("home.insights.stat.card.value.rating \(rating)"),
                    label: "home.insights.stat.card.label.yourRating",
                    valueIsNumeric: true
                ))
            }
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: stats,
                heroValue: Text(verbatim: drink)
            )
        }
    }

    /// "18 of 47 cups" over "38% of all your cups".
    private static func shareCard(count: Int, totalCups: Int) -> DetailStatItem {
        let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
        return DetailStatItem(
            value: Text("home.insights.stat.card.value.cupsOfTotal \(count) \(totalCups)"),
            label: "home.insights.stat.card.label.shareOfAll \(pct)",
            valueIsNumeric: true
        )
    }

    /// Best week or month, and the average per week or month.
    private static func barStats(
        _ bars: HomeInsightBars,
        format: (Double) -> Text
    ) -> [DetailStatItem] {
        var stats: [DetailStatItem] = []
        if let best = bars.bestIndex {
            let start = bars.starts[best]
            let label: LocalizedStringKey = bars.period == .month
                ? "home.insights.stat.card.label.bestMonth \(monthFormatter.string(from: start))"
                : "home.insights.stat.card.label.bestWeek \(shortDateFormatter.string(from: start))"
            stats.append(DetailStatItem(value: format(bars.values[best]), label: label, valueIsNumeric: true))
        }
        stats.append(DetailStatItem(
            value: format(bars.average),
            label: bars.period == .month
                ? "home.insights.stat.card.label.avgPerMonth"
                : "home.insights.stat.card.label.avgPerWeek",
            valueIsNumeric: true
        ))
        return stats
    }

    /// "8:00–9:00" in the user's clock style.
    static func hourRangeString(_ hour: Int, calendar: Calendar = .current) -> String {
        let base = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        guard let start = calendar.date(byAdding: .hour, value: hour, to: base),
              let end = calendar.date(byAdding: .hour, value: 1, to: start) else { return "\(hour)" }
        let f = DateFormatter()
        f.calendar = calendar
        f.setLocalizedDateFormatFromTemplate("jmm")
        return "\(f.string(from: start))–\(f.string(from: end))"
    }

    /// "21 Sep 2026" — the first-visit card (a long date wraps).
    static let firstVisitFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMMy")
        return f
    }()

    /// "April" — the best month card.
    static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("LLLL")
        return f
    }()

    /// "650,00 ₽ · 6,90 €" — converted price, then the price as paid
    /// when it was in another currency.
    static func biggestSpendHeroString(original: Money, converted: Money) -> String {
        let convertedText = converted.formatted()
        guard original.currencyCode.uppercased() != converted.currencyCode.uppercased() else {
            return convertedText
        }
        return "\(convertedText) · \(original.formatted())"
    }

    // MARK: - Formatting helpers

    /// Single-decimal rendering for average ratings ("4.8"). Uses the
    /// current locale's decimal separator so EU users see "4,8".
    /// Static formatter — single allocation per process.
    private static let ratingFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f
    }()

    private static func ratingString(_ value: Double) -> String {
        ratingFormatter.string(from: value as NSNumber) ?? String(format: "%.1f", value)
    }

    /// Whole-percent rendering for share-of-total stats. Rounds half-
    /// away-from-zero to avoid showing 0% when share is 0.005 — that
    /// reads as "didn't happen" when it actually did.
    private static func sharePercent(_ ratio: Double) -> Int {
        let clamped = max(0.0, min(1.0, ratio))
        return Int((clamped * 100).rounded())
    }

    private static func percentValueText(_ percent: Int) -> Text {
        Text("home.insights.stat.card.value.percent \(percent)")
    }

    private static func percentStatCard(
        _ percent: Int,
        label: LocalizedStringKey
    ) -> DetailStatItem {
        DetailStatItem(
            value: percentValueText(percent),
            label: label,
            valueIsNumeric: true
        )
    }

    private static func donutChart(
        topCount: Int,
        topLabel: String,
        runnerUpCount: Int,
        runnerUpLabel: String?,
        otherCount: Int,
        otherDistinctCount: Int,
        otherKind: HomeInsightDonutOtherKind
    ) -> HomeInsightChart {
        .donut(
            topCount: topCount,
            topLabel: topLabel,
            runnerUpCount: runnerUpCount,
            runnerUpLabel: runnerUpLabel,
            otherCount: otherCount,
            otherDistinctCount: otherDistinctCount,
            otherKind: otherKind
        )
    }

    /// The record always shows (2026-12-20); when the current streak
    /// is the record, the card says so.
    private static func streakDetailStats(
        activeDays: Int,
        longestEverDays: Int,
        cupsByDay: [Int]
    ) -> [DetailStatItem] {
        let isRecord = longestEverDays <= activeDays
        return [
            DetailStatItem(
                value: Text("home.insights.heroValue.days \(max(longestEverDays, activeDays))"),
                label: isRecord
                    ? "home.insights.stat.card.label.thisIsRecord"
                    : "home.insights.stat.card.label.yourRecord",
                valueIsNumeric: true
            ),
            DetailStatItem(
                value: Text("home.insights.cups \(cupsByDay.reduce(0, +))"),
                label: "home.insights.stat.card.label.inTwoWeeks",
                valueIsNumeric: true
            )
        ]
    }

    /// "12 Apr" — used in the hero subStat for `biggestSpend`, where
    /// we want enough context to anchor the memory ("yes, that latte
    /// in April") without taking a full line.
    static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(
            fromTemplate: "dMMM",
            options: 0,
            locale: .current
        )
        return f
    }()

    /// "12 April 2026" — full date for the detail sheet, where there
    /// is room for it and the user is in "tell me more" mode.
    static let longDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .none
        return f
    }()

    /// "May 2026" — locale-aware month + year for the lifetime
    /// sparkline peak label (C72 polish v1). Built via `dateFormat
    /// (fromTemplate:options:locale:)` so RU users see "май 2026"
    /// rather than "May 2026", and Asian locales reorder year-first
    /// where appropriate.
    static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = DateFormatter.dateFormat(
            fromTemplate: "MMMMy",
            options: 0,
            locale: .current
        )
        return f
    }()

    private static let unknownDrinkString: String =
        NSLocalizedString("home.insights.unknownDrink", comment: "Fallback name when a record's drink id no longer resolves")

    /// "25 November, 14:30" — when the latest cup was logged.
    static let latestSipDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMMMHHmm")
        return f
    }()

    /// Calendar-day distance for the latestSip tile: "Today",
    /// "Yesterday", "3 days ago", "2 months ago", "2 years ago".
    /// Counted between local midnights, so a cup logged at 23:50 reads
    /// "Yesterday" ten minutes later, not "10 minutes ago". Future dates
    /// (clock skew) clamp to "Today".
    static func relativeDayString(
        from date: Date,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let start = calendar.startOfDay(for: date)
        let end = calendar.startOfDay(for: now)
        let parts = calendar.dateComponents([.year, .month, .day], from: start, to: end)
        let offset: DateComponents
        if let years = parts.year, years > 0 {
            offset = DateComponents(year: -years)
        } else if let months = parts.month, months > 0 {
            offset = DateComponents(month: -months)
        } else {
            offset = DateComponents(day: -max(parts.day ?? 0, 0))
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(from: offset)
    }

    /// Single-line place-and-city string for the latestSip detail
    /// sheet. Returns `nil` only when **both** the place name and
    /// the city are empty — at that point there's nothing useful to
    /// show and the row is dropped (the date and price still anchor
    /// the record). Returns the raw concatenation verbatim because
    /// neither place name nor city goes through `NSLocalizedString`
    /// — they originate from user-typed / geocoded data.
    static func latestSipPlaceLine(for place: Location.Place) -> String? {
        let name = place.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let city = place.cityName?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (name?.isEmpty == false ? name : nil, city?.isEmpty == false ? city : nil) {
        case (let .some(name), let .some(city)) where name != city:
            return "\(name), \(city)"
        case (let .some(name), _):
            return name
        case (nil, let .some(city)):
            return city
        default:
            return nil
        }
    }
}

// MARK: - TimeOfDayBucket display

extension TimeOfDayBucket {
    /// LocalizedStringKey for the bucket's display name.
    ///
    /// Why a `switch` (and not string interpolation)
    /// ----------------------------------------------
    ///
    /// `LocalizedStringKey("...\(rawValue)")` — the C72 baseline — is
    /// a SwiftUI footgun: interpolation makes `rawValue` a runtime
    /// placeholder rather than a literal segment of the key, so the
    /// resolver looks up `home.insights.timeOfDayPattern.bucket.%@`
    /// (with the literal `%@`) and falls back to the raw key path on
    /// the tile, hero, and detail surfaces (one of the regressions
    /// surfaced after C72 ship-and-smoke). Spelling out each case
    /// with `LocalizedStringKey(stringLiteral:)` keeps the key
    /// literal at compile time — exactly what the Catalog expects.
    public var localizedNameKey: LocalizedStringKey {
        switch self {
        case .morning:
            return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.bucket.morning")
        case .afternoon:
            return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.bucket.afternoon")
        case .evening:
            return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.bucket.evening")
        }
    }
}

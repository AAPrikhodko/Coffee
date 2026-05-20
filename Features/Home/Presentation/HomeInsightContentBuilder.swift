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

    /// Compact tile content (N6 — used inside `HomeInsightTile`).
    ///
    /// Layout the tile renders:
    ///
    /// ```
    /// [icon 24pt]  <title>          <- eyebrow, subheadline.semibold
    ///              <primary>         <- title3, .semibold (or .bold if number)
    ///              <secondary?>      <- footnote, textSecondary
    /// ```
    ///
    /// `primaryIsNumeric` lets the tile choose `.monospacedDigit()`
    /// for number/price values so cell-aligned digits don't jump
    /// when a record is added (matches `OdometerNumber` semantics
    /// without the animation cost).
    public struct TileContent {
        public let symbolName: String
        public let title: LocalizedStringKey
        public let primary: Text
        public let secondary: Text?
        public let primaryIsNumeric: Bool
    }

    /// Hero content (N7 — used inside `HomeInsightHero`).
    ///
    /// ```
    /// [icon 40pt]  <title>           <- eyebrow, footnote uppercase textSecondary
    ///              <headline>         <- title3 semibold, up to 2 lines
    ///              <subStat?>         <- footnote textSecondary, 1 line
    /// ```
    public struct HeroContent {
        public let symbolName: String
        public let title: LocalizedStringKey
        public let headline: Text
        public let subStat: Text?
    }

    /// One big-number stat card in a detail sheet (C72 polish v2).
    ///
    /// Apple Health Activity detail pattern: a prominent value on
    /// top, a short label underneath. The hero row above already
    /// carries the headline metric — cards surface supporting
    /// numbers (share %, runner-up lead, longest streak, etc.).
    /// Record-shaped detail body for `latestSip` (C72 polish v3).
    public struct DetailRecordPreview: Sendable, Equatable {
        public let record: Record
        public let drinkChoice: DrinkTypeChoice?

        public init(record: Record, drinkChoice: DrinkTypeChoice?) {
            self.record = record
            self.drinkChoice = drinkChoice
        }
    }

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
        /// When set, the sheet renders a record card instead of stat
        /// cards (`latestSip`, C72 polish v3).
        public let recordPreview: DetailRecordPreview?
        /// Top-N priciest cups list (`biggestSpend`, C72 polish v3).
        public let topSpendEntries: [HomeInsightTopSpendEntry]?
        /// Optional long copy for the ℹ️ popover when the short
        /// `description` is trimmed (bestRatedDrink, C72 polish v3.1).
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
            chart: HomeInsightChart? = nil,
            recordPreview: DetailRecordPreview? = nil,
            topSpendEntries: [HomeInsightTopSpendEntry]? = nil,
            descriptionInfoKey: LocalizedStringKey? = nil
        ) {
            self.symbolName = symbolName
            self.title = title
            self.description = description
            self.stats = stats
            self.chart = chart
            self.recordPreview = recordPreview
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
        placeTypeName: (String) -> String?
    ) -> TileContent {
        let entry = HomeInsightCatalog.entry(for: insight.kind)
        let symbol = entry?.symbolName ?? "sparkles"
        let title = LocalizedStringKey(entry?.titleKey ?? "")

        switch insight {

        case .currentStreak(let activeDays, _, _):
            // Single plural-aware line ("12 days in a row" / RU
            // "12 дней подряд") so the count and the unit stay
            // grammatically agreed. `primaryIsNumeric: true` still
            // turns on monospaced-digit treatment so the number
            // glyphs don't jiggle when the streak ticks up.
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text("home.insights.currentStreak.daysInARow \(activeDays)"),
                secondary: nil,
                primaryIsNumeric: true
            )

        case .favouriteDrink(let drinkID, let count, _, _, _, _):
            // Name as the primary (verbatim — already localised by
            // catalog), cup count in the secondary.
            let name = drinkTypeName(drinkID) ?? unknownDrinkString
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: name),
                secondary: Text("home.insights.cups \(count)"),
                primaryIsNumeric: false
            )

        case .favouriteCity(let cityName, _, let count, _, _, _, _):
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: cityName),
                secondary: Text("home.insights.cups \(count)"),
                primaryIsNumeric: false
            )

        case .favouritePlaceType(let placeID, let count, _, _, _, _):
            let name = placeTypeName(placeID) ?? unknownPlaceString
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: name),
                secondary: Text("home.insights.cups \(count)"),
                primaryIsNumeric: false
            )

        case .biggestSpend(_, let convertedPrice, let drinkID, _, _, _):
            // Price as primary (numeric, monospaced); drink name
            // qualifies it ("$7.20 / Latte").
            let drink = drinkTypeName(drinkID) ?? unknownDrinkString
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: convertedPrice.formatted()),
                secondary: Text(verbatim: drink),
                primaryIsNumeric: true
            )

        case .bestRatedDrink(let drinkID, let average, _, _):
            let name = drinkTypeName(drinkID) ?? unknownDrinkString
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: name),
                secondary: Text("home.insights.bestRatedDrink.tile.avg \(ratingString(average))"),
                primaryIsNumeric: false
            )

        case .timeOfDayPattern(let bucket, let share, _, _):
            let pct = sharePercent(share)
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(bucket.localizedNameKey),
                secondary: Text("home.insights.percent \(pct)"),
                primaryIsNumeric: false
            )

        case .lifetime(let totalCups, let totalSpent, _, _):
            // Same plural-aware "%lld cups" shape as other tiles, with
            // the formatted spend on the second line. Two numbers tile-
            // wide is the most useful glance for lifetime — the total
            // cup count for "how much have I been doing this" and the
            // money for "what did it cost me". Sparkline window is
            // unused at tile scope — it's only consumed in the detail
            // sheet's chart slot.
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text("home.insights.cups \(totalCups)"),
                secondary: Text(
                    "home.insights.lifetime.tile.spent \(totalSpent.formatted())"
                ),
                primaryIsNumeric: true
            )

        case .latestSip(let record):
            // Defensive: `latestSip` is rendered in `HomeLatestSipFooter`
            // (full-width footer), NOT in the grid — but the switch is
            // exhaustive, so a sensible fallback keeps the surface safe
            // if a future caller pipes it through the grid by mistake.
            let drink = drinkTypeName(record.drinkTypeID) ?? unknownDrinkString
            return TileContent(
                symbolName: symbol,
                title: title,
                primary: Text(verbatim: drink),
                secondary: Text(verbatim: relativeDateString(from: record.date)),
                primaryIsNumeric: false
            )
        }
    }

    public static func hero(
        for insight: HomeInsight,
        drinkTypeName: (String) -> String?,
        placeTypeName: (String) -> String?
    ) -> HeroContent {
        let entry = HomeInsightCatalog.entry(for: insight.kind)
        let symbol = entry?.symbolName ?? "sparkles"
        let title = LocalizedStringKey(entry?.titleKey ?? "")

        switch insight {

        case .currentStreak(let activeDays, let longestEverDays, _):
            // Reuse the tile's plural-aware "%lld days in a row" key
            // for the headline — same wording in both surfaces is
            // intentional ("the fact" doesn't need rewriting just
            // because the box is bigger). subStat carries the
            // narrative motivator: either "longest ever" when the
            // user can still grow, or "personal best" when the
            // current run already matches their record.
            let subStat: Text? = longestEverDays > activeDays
                ? Text("home.insights.currentStreak.hero.sub.longest \(longestEverDays)")
                : Text("home.insights.currentStreak.hero.sub.personalBest")
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.currentStreak.daysInARow \(activeDays)"),
                subStat: subStat
            )

        case .favouriteDrink(let drinkID, let count, let totalCups, _, _, _):
            let name = drinkTypeName(drinkID) ?? unknownDrinkString
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.favouriteDrink.hero.headline \(name)"),
                subStat: Text("home.insights.favouriteDrink.hero.sub \(count) \(totalCups) \(pct)")
            )

        case .favouriteCity(let cityName, _, let count, let totalCups, _, _, _):
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.favouriteCity.hero.headline \(cityName)"),
                subStat: Text("home.insights.favouriteCity.hero.sub \(count) \(totalCups) \(pct)")
            )

        case .favouritePlaceType(let placeID, let count, let totalCups, _, _, _):
            let name = placeTypeName(placeID) ?? unknownPlaceString
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.favouritePlaceType.hero.headline \(name)"),
                subStat: Text("home.insights.favouritePlaceType.hero.sub \(count) \(totalCups) \(pct)")
            )

        case .biggestSpend(_, let convertedPrice, let drinkID, let cityName, let date, _):
            let drink = drinkTypeName(drinkID) ?? unknownDrinkString
            let cityOrDash = cityName?.isEmpty == false ? cityName! : "—"
            let formattedDate = shortDateFormatter.string(from: date)
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.biggestSpend.hero.headline \(convertedPrice.formatted())"),
                subStat: Text(
                    "home.insights.biggestSpend.hero.sub \(drink) \(cityOrDash) \(formattedDate)"
                )
            )

        case .bestRatedDrink(let drinkID, let average, let ratedCount, _):
            let name = drinkTypeName(drinkID) ?? unknownDrinkString
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.bestRatedDrink.hero.headline \(name)"),
                subStat: Text("home.insights.bestRatedDrink.hero.sub \(ratingString(average)) \(ratedCount)")
            )

        case .timeOfDayPattern(let bucket, let share, let bucketCounts, let totalCount):
            let pct = sharePercent(share)
            let bucketCount = bucketCounts[bucket] ?? 0
            // L10n: same trap as `localizedNameKey` — interpolating
            // `bucket.rawValue` into a `LocalizedStringKey` produces
            // a `%@` placeholder lookup that misses every Catalog
            // entry. Switch out the literal key per bucket so the
            // resolver sees a compile-time-stable string.
            let headlineKey: LocalizedStringKey = {
                switch bucket {
                case .morning:
                    return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.hero.headline.morning")
                case .afternoon:
                    return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.hero.headline.afternoon")
                case .evening:
                    return LocalizedStringKey(stringLiteral: "home.insights.timeOfDayPattern.hero.headline.evening")
                }
            }()
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text(headlineKey),
                subStat: Text(
                    "home.insights.timeOfDayPattern.hero.sub \(bucketCount) \(totalCount) \(pct)"
                )
            )

        case .lifetime(let totalCups, let totalSpent, _, _):
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.lifetime.hero.headline \(totalCups)"),
                subStat: Text("home.insights.lifetime.hero.sub \(totalSpent.formatted())")
            )

        case .latestSip(let record):
            // Defensive — see note on the tile case. Same fallback shape.
            let drink = drinkTypeName(record.drinkTypeID) ?? unknownDrinkString
            return HeroContent(
                symbolName: symbol,
                title: title,
                headline: Text("home.insights.latestSip.hero.headline \(drink)"),
                subStat: Text(verbatim: relativeDateString(from: record.date))
            )
        }
    }

    public static func detail(
        for insight: HomeInsight,
        drinkTypeName: (String) -> String?,
        placeTypeName: (String) -> String?,
        drinkChoice: (Record) -> DrinkTypeChoice? = { _ in nil }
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
                description: "home.insights.currentStreak.description.short",
                stats: detailStats(
                    streakDetailStats(
                        activeDays: activeDays,
                        longestEverDays: longestEverDays,
                        cupsByDay: cupsByDay
                    )
                ),
                heroValue: Text("home.insights.heroValue.days \(activeDays)"),
                heroValueIsNumeric: true,
                chart: .heatmap(cupsPerDay: cupsByDay),
                descriptionInfoKey: "home.insights.currentStreak.description.info"
            )

        case .favouriteDrink(
            let drinkID, let count, let totalCups,
            let runnerUpID, let runnerUpCount, let otherDistinctDrinkCount
        ):
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            let topLabel = drinkTypeName(drinkID) ?? unknownDrinkString
            let runnerUpLabel = runnerUpID.flatMap { drinkTypeName($0) ?? unknownDrinkString }
            let otherCount = max(totalCups - count - (runnerUpCount ?? 0), 0)
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats([
                    percentStatCard(pct, label: "home.insights.stat.card.label.shareOfCoffees"),
                    DetailStatItem(
                        value: Text("home.insights.stat.card.value.cupsOfTotal \(count) \(totalCups)"),
                        label: "home.insights.stat.card.label.cupsInPeriod",
                        valueIsNumeric: true
                    )
                ]),
                heroValue: Text(verbatim: topLabel),
                chart: donutChart(
                    topCount: count,
                    topLabel: topLabel,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpLabel,
                    otherCount: otherCount,
                    otherDistinctCount: otherDistinctDrinkCount,
                    otherKind: .drinkTypes
                )
            )

        case .favouriteCity(
            let cityName, _, let count, let totalCups,
            let runnerUpCityName, let runnerUpCount, let otherDistinctCityCount
        ):
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            let otherCount = max(totalCups - count - (runnerUpCount ?? 0), 0)
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats([
                    percentStatCard(pct, label: "home.insights.stat.card.label.shareOfCups"),
                    DetailStatItem(
                        value: Text("home.insights.stat.card.value.cupsOfTotal \(count) \(totalCups)"),
                        label: "home.insights.stat.card.label.cupsInPeriod",
                        valueIsNumeric: true
                    )
                ]),
                heroValue: Text(verbatim: cityName),
                chart: donutChart(
                    topCount: count,
                    topLabel: cityName,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpCityName,
                    otherCount: otherCount,
                    otherDistinctCount: otherDistinctCityCount,
                    otherKind: .cities
                )
            )

        case .favouritePlaceType(
            let placeID, let count, let totalCups,
            let runnerUpPlaceID, let runnerUpCount, let otherDistinctPlaceCount
        ):
            let pct = sharePercent(Double(count) / Double(max(totalCups, 1)))
            let placeName = placeTypeName(placeID) ?? unknownPlaceString
            let runnerUpLabel = runnerUpPlaceID.flatMap { placeTypeName($0) ?? unknownPlaceString }
            let otherCount = max(totalCups - count - (runnerUpCount ?? 0), 0)
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats([
                    percentStatCard(pct, label: "home.insights.stat.card.label.shareOfVisits"),
                    DetailStatItem(
                        value: Text("home.insights.stat.card.value.cupsOfTotal \(count) \(totalCups)"),
                        label: "home.insights.stat.card.label.cupsInPeriod",
                        valueIsNumeric: true
                    )
                ]),
                heroValue: Text(verbatim: placeName),
                chart: donutChart(
                    topCount: count,
                    topLabel: placeName,
                    runnerUpCount: runnerUpCount ?? 0,
                    runnerUpLabel: runnerUpLabel,
                    otherCount: otherCount,
                    otherDistinctCount: otherDistinctPlaceCount,
                    otherKind: .placeTypes
                )
            )

        case .biggestSpend(
            let originalPrice, let convertedPrice, _,
            _, _, let topSpends
        ):
            var stats: [DetailStatItem] = []
            if originalPrice.currencyCode.uppercased()
                != convertedPrice.currencyCode.uppercased() {
                stats.append(
                    DetailStatItem(
                        value: Text(verbatim: originalPrice.formatted()),
                        label: "home.insights.stat.card.label.originalPrice",
                        valueIsNumeric: true
                    )
                )
            }
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: "home.insights.biggestSpend.description.short",
                stats: detailStats(stats),
                heroValue: Text(verbatim: convertedPrice.formatted()),
                heroValueIsNumeric: true,
                topSpendEntries: topSpends
            )

        case .bestRatedDrink(let drinkID, let average, let ratedCount, let ratingCounts):
            let drinkName = drinkTypeName(drinkID) ?? unknownDrinkString
            let counts = ratingCounts.count == 5
                ? ratingCounts
                : [0, 0, 0, 0, 0]
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: "home.insights.bestRatedDrink.description.short",
                stats: detailStats([
                    DetailStatItem(
                        value: Text(verbatim: ratingString(average)),
                        label: "home.insights.stat.card.label.avgRating",
                        valueIsNumeric: true
                    ),
                    DetailStatItem(
                        value: Text("\(ratedCount)"),
                        label: "home.insights.stat.card.label.ratedCups",
                        valueIsNumeric: true
                    )
                ]),
                heroValue: Text(verbatim: drinkName),
                chart: .ratingHistogram(
                    oneStar: counts[0],
                    twoStar: counts[1],
                    threeStar: counts[2],
                    fourStar: counts[3],
                    fiveStar: counts[4]
                ),
                descriptionInfoKey: "home.insights.bestRatedDrink.description.info"
            )

        case .timeOfDayPattern(let bucket, _, let bucketCounts, let totalCount):
            let bucketCount = bucketCounts[bucket] ?? 0
            let bucketLabel: LocalizedStringKey = {
                switch bucket {
                case .morning:
                    return "home.insights.stat.card.label.morningCups"
                case .afternoon:
                    return "home.insights.stat.card.label.afternoonCups"
                case .evening:
                    return "home.insights.stat.card.label.eveningCups"
                }
            }()
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats([
                    DetailStatItem(
                        value: Text("home.insights.stat.card.value.cupsOfTotal \(bucketCount) \(totalCount)"),
                        label: bucketLabel,
                        valueIsNumeric: true
                    ),
                    DetailStatItem(
                        value: percentValueText(
                            sharePercent(Double(bucketCount) / Double(max(totalCount, 1)))
                        ),
                        label: "home.insights.stat.card.label.shareOfWindow",
                        valueIsNumeric: true
                    )
                ]),
                heroValue: Text(bucket.localizedNameKey),
                chart: .histogram(
                    morningCount: bucketCounts[.morning] ?? 0,
                    afternoonCount: bucketCounts[.afternoon] ?? 0,
                    eveningCount: bucketCounts[.evening] ?? 0
                )
            )

        case .lifetime(let totalCups, let totalSpent, let unconvertedCount, let sparklineWindow):
            var stats: [DetailStatItem] = [
                DetailStatItem(
                    value: Text(verbatim: totalSpent.formatted()),
                    label: "home.insights.stat.card.label.totalSpent",
                    valueIsNumeric: true
                )
            ]
            if unconvertedCount > 0 {
                stats.append(
                    DetailStatItem(
                        value: Text("\(unconvertedCount)"),
                        label: "home.insights.stat.card.label.unconverted",
                        valueIsNumeric: true
                    )
                )
            }
            // Map the domain-level sparkline window onto the chart-
            // view's typed payload. C72 polish v1.1: daily mode
            // re-uses the same heatmap that powers `currentStreak`
            // — the previous BarMark sparkline rendered as an empty
            // chart for new users (6pt-wide bars on a 30-day span)
            // and the calendar-grid pattern carries the same data
            // legibly at any cup-count. Monthly mode keeps the
            // sparkline + peak point and ships a pre-formatted month
            // label so the chart-view stays locale-agnostic.
            let chart: HomeInsightChart = {
                switch sparklineWindow {
                case .daily(let cupsPerDay):
                    return .heatmap(cupsPerDay: cupsPerDay)
                case let .monthly(monthlyCounts, peakIndex, peakDate, avg):
                    return .sparklineMonthly(
                        monthlyCounts: monthlyCounts,
                        peakIndex: peakIndex,
                        peakLabel: monthYearFormatter.string(from: peakDate),
                        avgPerActiveMonth: avg
                    )
                }
            }()
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats(stats),
                heroValue: Text("home.insights.cups \(totalCups)"),
                heroValueIsNumeric: true,
                chart: chart
            )

        case .latestSip(let record):
            let drink = drinkTypeName(record.drinkTypeID) ?? unknownDrinkString
            return DetailContent(
                symbolName: symbol,
                title: title,
                description: description,
                stats: detailStats([
                    DetailStatItem(
                        value: Text(verbatim: record.price.formatted()),
                        label: "home.insights.stat.card.label.pricePaid",
                        valueIsNumeric: true
                    ),
                    DetailStatItem(
                        value: Text(
                            verbatim: relativeDateString(from: record.date)
                        ),
                        label: "home.insights.stat.card.label.loggedOn",
                        valueIsNumeric: false
                    )
                ]),
                heroValue: Text(verbatim: drink),
                recordPreview: DetailRecordPreview(
                    record: record,
                    drinkChoice: drinkChoice(record)
                )
            )
        }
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

    /// Every detail sheet shows at most two stat cards (C72 polish v3.1).
    private static func detailStats(_ items: [DetailStatItem]) -> [DetailStatItem] {
        Array(items.prefix(2))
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

    /// Streak stats that never repeat the hero active-day count.
    private static func streakDetailStats(
        activeDays: Int,
        longestEverDays: Int,
        cupsByDay: [Int]
    ) -> [DetailStatItem] {
        let cupsInWindow = cupsByDay.reduce(0, +)
        let activeDaysInWindow = cupsByDay.filter { $0 > 0 }.count

        if longestEverDays > activeDays {
            return [
                DetailStatItem(
                    value: Text("home.insights.heroValue.days \(longestEverDays)"),
                    label: "home.insights.stat.card.label.longestStreak",
                    valueIsNumeric: true
                ),
                DetailStatItem(
                    value: Text("\(cupsInWindow)"),
                    label: "home.insights.stat.card.label.cupsIn14Days",
                    valueIsNumeric: true
                )
            ]
        }

        return [
            DetailStatItem(
                value: Text("\(cupsInWindow)"),
                label: "home.insights.stat.card.label.cupsIn14Days",
                valueIsNumeric: true
            ),
            DetailStatItem(
                value: Text("home.insights.stat.card.value.daysActive \(activeDaysInWindow)"),
                label: "home.insights.stat.card.label.activeDaysIn14",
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

    private static let unknownPlaceString: String =
        NSLocalizedString("home.insights.unknownPlace", comment: "Fallback name when a record's place type id no longer resolves")

    /// Locale-aware relative date string ("2 ч назад" / "2h ago" /
    /// "yesterday" / "3 days ago"). System formatter handles the
    /// locale + abbreviation rules — we just choose `.named` style
    /// (uses "yesterday" / "tomorrow" when available, otherwise
    /// quantity-based phrasing). Used by both the latestSip footer
    /// view and the builder's defensive tile/hero fallbacks.
    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        f.dateTimeStyle = .named
        return f
    }()

    static func relativeDateString(from date: Date, now: Date = Date()) -> String {
        relativeDateFormatter.localizedString(for: date, relativeTo: now)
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

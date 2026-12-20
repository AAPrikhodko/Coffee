import Foundation

/// Pre-formatted, render-ready data model for the Premium PDF export
/// (C51, phase-plan D11).
///
/// The renderer (C51c, `ChartsPDFRenderer`) is a thin paint-the-page
/// layer that knows about typography, colours, page breaks. **All
/// localisation, currency / measure formatting, and string assembly
/// lives here**, in pure code, so the entire visual surface of the
/// PDF can be unit-tested without booting `UIGraphicsPDFRenderer`.
///
/// Why a render-ready model (and not pass `ChartsStats` directly)
/// ---------------------------------------------------------------
///
/// `ChartsStats` exposes `Decimal` values and enum measures — the
/// renderer would need a NumberFormatter, a MeasurementFormatter, a
/// FX-snapshot lookup, a custom-drink resolver, calendar/locale
/// awareness, and the active filter chip recap logic just to print
/// one cell. That couples the rendering layer to the entire Charts
/// dependency graph and makes it impossible to test "does the bar
/// chart break across a page boundary cleanly?" without spinning up
/// the whole VM.
///
/// By front-loading the formatting into `build(...)` we keep the
/// renderer's surface area tiny:
///
/// ```
/// for row in report.records {
///     drawText(row.dateText, at: ...)
///     drawText(row.drinkText, at: ...)
///     drawText(row.priceText, at: ..., alignment: .right)
/// }
/// ```
///
/// And tests can exercise `build(...)` with a fixture VM-state in
/// 5 lines instead of 50.
///
/// Sections (mirrors phase-plan D11 → "(B) Средний" PDF scope)
/// ------------------------------------------------------------
///
/// 1. **Cover** — document title + period range + filter recap +
///    generated-at stamp. Renderer paints these on page 1 above
///    the summary card.
/// 2. **Summary** — total value (with unit suffix), measure label,
///    record count, optional "+N not measured" disclosure, optional
///    delta vs previous period.
/// 3. **Breakdown** — one row per `ChartsGroupItem`, with a stable
///    palette colour index so the renderer's swatches match what
///    the user saw in the donut.
/// 4. **Records** — the same flat newest-first list `RecordsSheet`
///    shows, but pre-formatted into 5 display cells per row so the
///    renderer can paginate without touching `Record`.
public struct ChartsPDFReport: Equatable, Sendable {

    // MARK: - Cover

    /// Document title — the brand line at the top of page 1. Today
    /// it's a fixed `"Coffee Report"`; once we add a per-build
    /// localised title it'll come from the call-site.
    public let documentTitle: String

    /// Period in human form ("April 2026", "1 Apr — 30 Apr 2026",
    /// "All time"). Matches the chip presentation in the Charts
    /// hero so the user recognises what slice they exported.
    public let periodTitle: String

    /// Active filter chips, pre-resolved to their display strings
    /// (e.g. `["Espresso", "🇷🇺 Russia"]`). Empty when no filters
    /// are active. Renderer joins with " · " for the subtitle line
    /// or omits the row entirely.
    public let activeFilterTexts: [String]

    /// "Generated 9 May 2026 · 14:32" stamp for the cover footer.
    /// Pre-formatted in the user's locale + calendar.
    public let generatedAtText: String

    // MARK: - Summary

    public struct Summary: Equatable, Sendable {

        /// Big number ("4,520.00 ₽" / "12" / "3.4"). Already locale-
        /// formatted via `ChartsTotalDisplay.format(...)`.
        public let totalValue: String

        /// Optional unit token rendered next to `totalValue` ("L" /
        /// "л" for litres). `nil` for currency totals (the symbol is
        /// already in `totalValue`) and for cups (the unit text comes
        /// from `measureLabel` instead, since "12 Cups" reads cleaner
        /// than "12 c").
        public let totalUnitSuffix: String?

        /// Localised measure name ("Spent" / "Cups" / "Litres").
        /// Drives the summary card's caption row beneath the big
        /// number.
        public let measureLabel: String

        /// "32 records." Pre-pluralised via the existing
        /// `charts.records.badge %lld` String Catalog entry — same
        /// key the records sheet's nav title uses.
        public let recordsCountText: String

        /// "+2 not converted" disclosure when some records couldn't
        /// be measured (FX snapshot miss for `.spent`, missing
        /// `volumeML` for `.liters`). `nil` otherwise — the
        /// renderer skips the row.
        public let unconvertedText: String?

        /// Comparison vs previous period. `nil` when the comparison
        /// isn't useful (no predecessor, zero baseline, sub-1%
        /// change). Same `ChartsDelta.compute(...)` semantics as the
        /// hero tag.
        public let delta: ChartsDelta?

        public init(
            totalValue: String,
            totalUnitSuffix: String?,
            measureLabel: String,
            recordsCountText: String,
            unconvertedText: String?,
            delta: ChartsDelta?
        ) {
            self.totalValue = totalValue
            self.totalUnitSuffix = totalUnitSuffix
            self.measureLabel = measureLabel
            self.recordsCountText = recordsCountText
            self.unconvertedText = unconvertedText
            self.delta = delta
        }
    }

    public let summary: Summary

    // MARK: - Breakdown

    public struct BreakdownItem: Equatable, Sendable, Identifiable {

        /// Stable id mirrors the `ChartsGroupItem.id` — handy for
        /// renderer table layouts that need keyed iteration.
        public let id: String

        /// Display name ("Espresso", "🇷🇺 Russia", "Moscow").
        /// Pre-resolved by the call-site using the same display
        /// resolver `ChartsFilterChipsRow` uses, so the PDF row
        /// reads identically to the chip / list row in-app.
        public let name: String

        /// Localised, formatted value cell ("4,520.00 ₽" / "12" /
        /// "3.4 L"). Already includes the unit for measures that
        /// need it.
        public let valueText: String

        /// "37%" — pre-formatted percent share of the chart total,
        /// rounded to int (matches the donut callout style).
        public let percentText: String

        /// Plural-aware "12 records." cell.
        public let recordsText: String

        /// Index into the donut palette (`ChartsItemPalette`) so
        /// the renderer can paint the correct colour swatch beside
        /// the name. Same index the in-app donut sector used.
        public let colorIndex: Int

        public init(
            id: String,
            name: String,
            valueText: String,
            percentText: String,
            recordsText: String,
            colorIndex: Int
        ) {
            self.id = id
            self.name = name
            self.valueText = valueText
            self.percentText = percentText
            self.recordsText = recordsText
            self.colorIndex = colorIndex
        }
    }

    /// Localised section header for the breakdown table ("By Drink"
    /// / "By Country" / "By City"). Driven by the active groupBy.
    public let breakdownTitle: String

    public let breakdown: [BreakdownItem]

    // MARK: - Records

    public struct RecordRow: Equatable, Sendable, Identifiable {

        /// Stable id mirrors `Record.id` for keyed iteration.
        public let id: UUID

        /// "28 Apr" — short date, locale-formatted.
        public let dateText: String

        /// "14:32" — `HH:mm` in user calendar TZ.
        public let timeText: String

        /// "Espresso · 250 ml" — drink + size, two-piece title.
        /// Mirrors `ChartsRecordRow` formatting in the records sheet.
        public let drinkText: String

        /// "Pushkin Café · Moscow" — place + city, joined by middle
        /// dot. Empty city collapses to just the place name.
        public let placeText: String

        /// "350 ₽" — locale + currency formatted via
        /// `Money.formatted(locale:)`.
        public let priceText: String

        public init(
            id: UUID,
            dateText: String,
            timeText: String,
            drinkText: String,
            placeText: String,
            priceText: String
        ) {
            self.id = id
            self.dateText = dateText
            self.timeText = timeText
            self.drinkText = drinkText
            self.placeText = placeText
            self.priceText = priceText
        }
    }

    public let records: [RecordRow]

    public init(
        documentTitle: String,
        periodTitle: String,
        activeFilterTexts: [String],
        generatedAtText: String,
        summary: Summary,
        breakdownTitle: String,
        breakdown: [BreakdownItem],
        records: [RecordRow]
    ) {
        self.documentTitle = documentTitle
        self.periodTitle = periodTitle
        self.activeFilterTexts = activeFilterTexts
        self.generatedAtText = generatedAtText
        self.summary = summary
        self.breakdownTitle = breakdownTitle
        self.breakdown = breakdown
        self.records = records
    }
}

// MARK: - Build

public extension ChartsPDFReport {

    /// Front-load all formatting into a render-ready value.
    ///
    /// `groupItemDisplayName` is injected (rather than pulled from a
    /// new resolver constructed here) because the live resolver is
    /// `@MainActor`-confined — wiring it through the call-site keeps
    /// `build(...)` itself nonisolated and unit-testable from any
    /// thread. The records sheet's view-model already knows how to
    /// resolve a `ChartsGroupItem` to its display name (it does the
    /// same job in `recapParts`) — it threads that closure here.
    ///
    /// `activeFilterTexts` are similarly pre-resolved by the caller —
    /// the resolver lives in presentation, the report stays domain.
    static func build(
        records: [Record],
        stats: ChartsStats,
        previousStats: ChartsStats?,
        activeFilterTexts: [String],
        period: ChartsPeriod,
        registeredAt: Date,
        now: Date,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize],
        calendar: Calendar,
        locale: Locale,
        documentTitle: String,
        groupItemDisplayName: (ChartsGroupItem) -> String
    ) -> ChartsPDFReport {

        let interval = period.interval(now: now, registeredAt: registeredAt, calendar: calendar)

        let coverPeriodTitle = formatPeriodTitle(
            period: period,
            interval: interval,
            calendar: calendar,
            locale: locale
        )

        let generatedAtText = formatGeneratedAt(
            now: now,
            calendar: calendar,
            locale: locale
        )

        let summary = makeSummary(
            stats: stats,
            previousStats: previousStats,
            locale: locale
        )

        let breakdownTitle = breakdownSectionTitle(
            groupBy: stats.groupBy,
            locale: locale
        )

        let breakdownRows = stats.items.enumerated().map { index, item in
            BreakdownItem(
                id: item.id,
                name: groupItemDisplayName(item),
                valueText: formatItemValue(
                    item: item,
                    measure: stats.measure,
                    currencyCode: stats.baseCurrencyCode,
                    locale: locale
                ),
                percentText: formatPercent(item.percent, locale: locale),
                recordsText: formatRecordsCount(item.recordCount, locale: locale),
                colorIndex: index
            )
        }

        let recordRows = records.map { record in
            makeRecordRow(
                record: record,
                catalogs: catalogs,
                customDrinkTypes: customDrinkTypes,
                customDrinkSizes: customDrinkSizes,
                calendar: calendar,
                locale: locale
            )
        }

        return ChartsPDFReport(
            documentTitle: documentTitle,
            periodTitle: coverPeriodTitle,
            activeFilterTexts: activeFilterTexts,
            generatedAtText: generatedAtText,
            summary: summary,
            breakdownTitle: breakdownTitle,
            breakdown: breakdownRows,
            records: recordRows
        )
    }

    // MARK: Period title

    /// Mirrors the localised period chip semantics (`thisMonth →
    /// "April 2026"`, `thisYear → "2026"`, `custom → "1 Apr — 30 Apr
    /// 2026"`, `allTime → "All time"`). We don't reach into the
    /// `ChartsViewModel.periodChipPresentation` API directly because
    /// it's `@MainActor`-bound; we replicate the cases here so the
    /// PDF cover can be assembled from a background actor too.
    private static func formatPeriodTitle(
        period: ChartsPeriod,
        interval: DateInterval,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        switch period {
        case .thisWeek:
            return formatDateRange(start: interval.start, end: interval.end, calendar: calendar, locale: locale)
        case .thisMonth:
            return formatMonthYear(date: interval.start, calendar: calendar, locale: locale)
        case .thisYear:
            return formatYear(date: interval.start, calendar: calendar, locale: locale)
        case .allTime:
            return String(localized: "charts.period.allTime", locale: locale)
        case .custom:
            return formatDateRange(start: interval.start, end: interval.end, calendar: calendar, locale: locale)
        }
    }

    private static func formatDateRange(
        start: Date,
        end: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        let startString = formatter.string(from: start)
        let endString = formatter.string(from: end)
        if startString == endString { return startString }
        return "\(startString) – \(endString)"
    }

    private static func formatMonthYear(
        date: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        // `setLocalizedDateFormatFromTemplate` resolves the right
        // ordering ("April 2026" en-US, "апрель 2026 г." ru-RU).
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: date)
    }

    private static func formatYear(
        date: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateFormat = "yyyy"
        return formatter.string(from: date)
    }

    // MARK: Generated-at

    private static func formatGeneratedAt(
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.locale = locale
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let stamp = dateFormatter.string(from: now)
        // Use the existing l10n key to keep the verb localised.
        let template = String(localized: "charts.pdf.generatedAt %@", locale: locale)
        return String(format: template, stamp)
    }

    // MARK: Summary

    private static func makeSummary(
        stats: ChartsStats,
        previousStats: ChartsStats?,
        locale: Locale
    ) -> Summary {
        let total = ChartsTotalDisplay.format(stats: stats, locale: locale)
        let measureLabel = String(localized: measureLabelKey(for: stats.measure), locale: locale)
        let recordsText = formatRecordsCount(stats.recordsInPeriod, locale: locale)
        let unconvertedText: String? = stats.unconvertedRecordsCount > 0
            ? formatUnconverted(stats.unconvertedRecordsCount, locale: locale)
            : nil
        let delta = ChartsDelta.compute(
            current: stats.totalValue,
            previous: previousStats?.totalValue
        )
        return Summary(
            totalValue: total.value,
            totalUnitSuffix: total.unitSuffix,
            measureLabel: measureLabel,
            recordsCountText: recordsText,
            unconvertedText: unconvertedText,
            delta: delta
        )
    }

    private static func measureLabelKey(for measure: ChartsMeasure) -> String.LocalizationValue {
        switch measure {
        case .spent:  return "charts.measure.spent"
        case .cups:   return "charts.measure.cups"
        case .liters: return "charts.measure.liters"
        }
    }

    private static func formatRecordsCount(_ count: Int, locale: Locale) -> String {
        let template = String(localized: "charts.records.badge \(count)", locale: locale)
        return template
    }

    private static func formatUnconverted(_ count: Int, locale: Locale) -> String {
        let template = String(localized: "charts.records.unconverted \(count)", locale: locale)
        return template
    }

    // MARK: Breakdown

    private static func breakdownSectionTitle(
        groupBy: ChartsGroupBy,
        locale: Locale
    ) -> String {
        let key: String.LocalizationValue
        switch groupBy {
        case .drinkType: key = "charts.pdf.breakdown.byDrink"
        case .country:   key = "charts.pdf.breakdown.byCountry"
        case .city:      key = "charts.pdf.breakdown.byCity"
        }
        return String(localized: key, locale: locale)
    }

    private static func formatItemValue(
        item: ChartsGroupItem,
        measure: ChartsMeasure,
        currencyCode: String,
        locale: Locale
    ) -> String {
        let display = ChartsTotalDisplay.formatValue(
            item.value,
            measure: measure,
            currencyCode: currencyCode,
            locale: locale
        )
        if let suffix = display.unitSuffix {
            return "\(display.value) \(suffix)"
        }
        return display.value
    }

    private static func formatPercent(_ percent: Double, locale: Locale) -> String {
        let rounded = Int(percent.rounded())
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .percent
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: Double(rounded) / 100)) ?? "\(rounded)%"
    }

    // MARK: Record row

    private static func makeRecordRow(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize],
        calendar: Calendar,
        locale: Locale
    ) -> RecordRow {
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.locale = locale
        dateFormatter.setLocalizedDateFormatFromTemplate("d MMM")
        let dateText = dateFormatter.string(from: record.date)

        let timeFormatter = DateFormatter()
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = calendar.timeZone
        timeFormatter.locale = locale
        timeFormatter.dateFormat = "HH:mm"
        let timeText = timeFormatter.string(from: record.date)

        let drinkText = formatDrink(
            record: record,
            catalogs: catalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            locale: locale
        )

        let placeText = formatPlace(record.place)

        let priceText = record.price.formatted(locale: locale, fractionDigits: 2)

        return RecordRow(
            id: record.id,
            dateText: dateText,
            timeText: timeText,
            drinkText: drinkText,
            placeText: placeText,
            priceText: priceText
        )
    }

    private static func formatDrink(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize],
        locale: Locale
    ) -> String {
        let typeName: String = {
            if let custom = customDrinkTypes.first(where: { $0.id.uuidString == record.drinkTypeID }) {
                return custom.name
            }
            if let system = catalogs.drinkType(id: record.drinkTypeID) {
                return system.displayName
            }
            return record.drinkTypeID
        }()

        let sizeText: String? = {
            if let custom = customDrinkSizes.first(where: { $0.id.uuidString == record.drinkSizeID }) {
                return formatVolume(ml: custom.volumeML, locale: locale)
            }
            if let system = catalogs.drinkSize(id: record.drinkSizeID) {
                return formatVolume(ml: system.volumeML, locale: locale)
            }
            return nil
        }()

        if let sizeText {
            return "\(typeName) · \(sizeText)"
        }
        return typeName
    }

    private static func formatVolume(ml: Int, locale: Locale) -> String {
        // Bare "ml" suffix — volume is an unambiguous unit and using
        // `MeasurementFormatter` here would inflate the row with
        // "millilitres" in some locales (e.g. en-GB long form),
        // pushing the row off the page width. PDF rows are tight.
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let volumeString = formatter.string(from: NSNumber(value: ml)) ?? "\(ml)"
        return "\(volumeString) ml"
    }

    private static func formatPlace(_ place: Location.Place) -> String {
        let placeName: String = {
            if let name = place.name, !name.isEmpty { return name }
            let firstChunk = place.address
                .split(separator: ",", maxSplits: 1)
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespaces)
            if let firstChunk, !firstChunk.isEmpty { return firstChunk }
            return place.address
        }()
        if let city = place.cityName, !city.isEmpty {
            return "\(placeName) · \(city)"
        }
        return placeName
    }
}

import Foundation

/// Pure formatter that turns a `ChartsStats` total into the headline
/// strings the hero block displays.
///
/// Why a separate enum / struct
/// ----------------------------
///
/// `ChartsHeroCard` only renders. The "what does this number look like
/// in en_US vs ru_RU" decision lives here so it can be unit-tested
/// without booting SwiftUI. The formatter returns three strings:
///
/// - `value` — the big number ("€42.50", "12", "3.4")
/// - `valueAccessibility` — full sentence used as VoiceOver label so
///   screen readers don't read "1.2L" as "one point two l"
/// - `unitSuffix` — for `.liters` / `.cups`, the unit token
///   ("L"/"л", "cups") rendered next to the big number; `nil` when
///   the unit is already in the value (currency).
///
/// Decimal arithmetic is preserved end-to-end — we only convert to
/// `Double` when handing over to `Measurement`, which ships with
/// SwiftUI/Foundation and only accepts `Double`. Cup counts and
/// currency stay in `Decimal` (precision-preserving).
public enum ChartsTotalDisplay {

    public struct Output: Equatable, Sendable {
        public let value: String
        public let unitSuffix: String?
        public let valueAccessibility: String
        /// Volume below a litre is shown in millilitres, so the unit
        /// differs from the measure's own ("Litres") and must stay
        /// next to the number wherever the unit is otherwise implied.
        public let isMillilitres: Bool

        public init(
            value: String,
            unitSuffix: String?,
            valueAccessibility: String,
            isMillilitres: Bool = false
        ) {
            self.value = value
            self.unitSuffix = unitSuffix
            self.valueAccessibility = valueAccessibility
            self.isMillilitres = isMillilitres
        }
    }

    /// Formats `stats.totalValue` for the active measure and locale.
    public static func format(
        stats: ChartsStats,
        locale: Locale = .current
    ) -> Output {
        formatValue(
            stats.totalValue,
            measure: stats.measure,
            currencyCode: stats.baseCurrencyCode,
            locale: locale
        )
    }

    /// Formats an arbitrary measure value (e.g. a single sector's
    /// `ChartsGroupItem.value`) without requiring a synthetic
    /// `ChartsStats`. Used by the donut centre on selection.
    public static func formatValue(
        _ value: Decimal,
        measure: ChartsMeasure,
        currencyCode: String,
        locale: Locale = .current
    ) -> Output {
        switch measure {
        case .spent:
            return formatSpent(amount: value, currencyCode: currencyCode, locale: locale)
        case .cups:
            return formatCups(count: value, locale: locale)
        case .liters:
            return formatLiters(value: value, locale: locale)
        }
    }

    // MARK: - Per-measure formatting

    private static func formatSpent(
        amount: Decimal,
        currencyCode: String,
        locale: Locale
    ) -> Output {
        // Money's currency formatter knows about en_US/ru_RU symbol
        // placement. We always show 2 fraction digits — a confused
        // donor sees "€42" and assumes the .50 was dropped, which
        // breaks trust in the totals.
        let money = Money(amount: amount, currencyCode: currencyCode)
        let value = money.formatted(locale: locale, fractionDigits: 2)
        return Output(
            value: value,
            unitSuffix: nil,
            valueAccessibility: value
        )
    }

    private static func formatCups(
        count: Decimal,
        locale: Locale
    ) -> Output {
        // Cups is always integer at the domain layer (each record
        // contributes exactly 1) but `totalValue` is `Decimal` for
        // shape uniformity with the other measures. We coerce to
        // `Int` for display — `Decimal.intValue` is exact for
        // sums of integers.
        let intValue = Int(truncating: NSDecimalNumber(decimal: count))
        let value = intValue.formatted(.number.locale(locale))
        // Suffix is localised by the caller via String Catalog —
        // the formatter just signals "needs a 'cups' label".
        return Output(
            value: value,
            unitSuffix: nil,
            valueAccessibility: value
        )
    }

    private static func formatLiters(
        value: Decimal,
        locale: Locale
    ) -> Output {
        // One fraction digit of a litre turns a 50 ml cup into "0.0 L";
        // below a litre, whole millilitres say what was actually drunk.
        if value > 0 && value < 1 {
            return formatMillilitres(litres: value, locale: locale)
        }
        // `MeasurementFormatter` is the locale-correct path for
        // unit rendering. It also handles plurals where relevant
        // ("1 litre" vs "1.5 litres" in en_GB) and switches to
        // "л" in ru_RU. We keep one fraction digit — three is
        // overkill for a chart hero, zero loses meaningful detail
        // for sub-litre totals.
        let measurement = Measurement(
            value: NSDecimalNumber(decimal: value).doubleValue,
            unit: UnitVolume.liters
        )
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.locale = locale
        formatter.numberFormatter.minimumFractionDigits = 1
        formatter.numberFormatter.maximumFractionDigits = 1

        let full = formatter.string(from: measurement)
        // Split numeric value vs unit so the hero card can render
        // them at different sizes. We do that by formatting the
        // number alone and letting the formatter render the full
        // string for accessibility.
        let numericFormatter = NumberFormatter()
        numericFormatter.locale = locale
        numericFormatter.minimumFractionDigits = 1
        numericFormatter.maximumFractionDigits = 1
        let numericPart = numericFormatter.string(from: NSDecimalNumber(decimal: value)) ?? "0"

        // Unit suffix = full minus numeric prefix. We don't hard-code
        // " L" because some locales swap order or use different
        // separators ("3,4 L" vs "L 3.4").
        let unitSuffix = full
            .replacingOccurrences(of: numericPart, with: "")
            .trimmingCharacters(in: .whitespaces)

        return Output(
            value: numericPart,
            unitSuffix: unitSuffix.isEmpty ? nil : unitSuffix,
            valueAccessibility: full
        )
    }

    private static func formatMillilitres(
        litres: Decimal,
        locale: Locale
    ) -> Output {
        let millilitres = (NSDecimalNumber(decimal: litres).doubleValue * 1000).rounded()
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.locale = locale
        formatter.numberFormatter.maximumFractionDigits = 0
        let full = formatter.string(from: Measurement(value: millilitres, unit: UnitVolume.milliliters))

        let numericFormatter = NumberFormatter()
        numericFormatter.locale = locale
        numericFormatter.maximumFractionDigits = 0
        let numericPart = numericFormatter.string(from: NSNumber(value: millilitres)) ?? "0"
        let unitSuffix = full
            .replacingOccurrences(of: numericPart, with: "")
            .trimmingCharacters(in: .whitespaces)

        return Output(
            value: numericPart,
            unitSuffix: unitSuffix.isEmpty ? nil : unitSuffix,
            valueAccessibility: full,
            isMillilitres: true
        )
    }
}

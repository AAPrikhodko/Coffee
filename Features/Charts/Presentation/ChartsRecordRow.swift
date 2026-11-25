import SwiftUI

/// Single record row inside the C49 records sheet.
///
/// Layout follows Apple Wallet's transaction list (B-format from the
/// C49 spec):
///
/// ```
/// [icon]  Espresso · 250 ml                           250,00 ₽
///         Pushkin Café · Moscow · 28 Apr · 14:32
/// ```
///
/// - Leading: SF Symbol from the drink-type catalog (or the user's
///   custom emoji for `.userDefined` drinks). Stays neutral
///   `textSecondary` — record rows aren't bucketed into the donut
///   palette, so a coloured dot would mis-suggest a chart-axis
///   meaning.
/// - Title: drink type name + size (`MeasurementFormatter` handles
///   the locale-aware unit, "ml" / "мл").
/// - Subtitle: place name (or first address line as fallback) ·
///   city · day-month short · time short. Long names get clipped
///   gracefully by `lineLimit(1)` + `truncationMode(.tail)`.
/// - Trailing: locale-formatted price (`Money.formatted(locale:)`)
///   in `monospacedDigit()` so columns of currencies align by digit
///   width.
///
/// The tap action and swipe-to-delete are wired by the parent
/// (`List` is the only context where `.swipeActions` works); every
/// host wraps the row in a button that opens `RecordDetailSheet`.
struct ChartsRecordRow: View {

    let record: Record
    let catalogs: AppCatalogs
    let customDrinkTypes: [UserDrinkType]
    /// C101c: without these a record logged with a user-created size
    /// rendered with no size at all, while the detail sheet — which
    /// has always resolved against both catalogs — showed it. Same
    /// record, two answers.
    let customDrinkSizes: [UserDrinkSize]
    let locale: Locale

    init(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize] = [],
        locale: Locale = .current
    ) {
        self.record = record
        self.catalogs = catalogs
        self.customDrinkTypes = customDrinkTypes
        self.customDrinkSizes = customDrinkSizes
        self.locale = locale
    }

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            leadingIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitleText {
                    Text(subtitleText)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(record.price.formattedPrice(locale: locale))
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.vertical, AppSpacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(accessibilityLabel))
    }

    // MARK: - Leading

    /// Picks the right glyph for the drink type:
    /// - System catalog hit → SF Symbol from `sfSymbolName`.
    /// - Custom drink hit → user's emoji (`Text` instead of `Image`).
    /// - Neither → fallback SF Symbol.
    @ViewBuilder
    private var leadingIcon: some View {
        if case .custom(let custom) = drinkChoice {
            Text(custom.emoji)
                .font(.system(size: 22))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.app.backgroundSecondary))
        } else {
            let symbolName = catalogs.drinkType(id: record.drinkTypeID)?.sfSymbolName
                ?? "cup.and.saucer.fill"
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.app.backgroundSecondary))
        }
    }

    // MARK: - Strings

    private var drinkChoice: DrinkTypeChoice? {
        DrinkTypeChoice.resolve(
            id: record.drinkTypeID,
            systemCatalog: catalogs,
            customDrinkTypes: customDrinkTypes
        )
    }

    private var sizeChoice: DrinkSizeChoice? {
        DrinkSizeChoice.resolve(
            id: record.drinkSizeID,
            systemCatalog: catalogs,
            customDrinkSizes: customDrinkSizes
        )
    }

    /// `Espresso · 250 ml` — drink name plus size. We use a middle
    /// dot (· `U+00B7`) as the inner separator, matching every
    /// other Charts label (period chip presentation, list rows).
    private var titleText: String {
        let drinkName = drinkChoice?.displayName
            ?? String(localized: "charts.records.row.unknownDrink")
        if let sizeName = sizeChoice?.displayName {
            return "\(drinkName) · \(sizeName)"
        }
        return drinkName
    }

    /// `Place · City · 28 Apr · 14:32` with graceful component
    /// drops when fields are missing. Apple Wallet shows merchant
    /// + city + date in a similar middle-dot layout.
    private var subtitleText: String? {
        var parts: [String] = []
        if let placeName = placeName, !placeName.isEmpty {
            parts.append(placeName)
        }
        if let city = record.place.cityName,
           !city.isEmpty,
           // Only add city if it's not duplicating the place name.
           city != placeName {
            parts.append(city)
        }
        parts.append(dayFormatter.string(from: record.date))
        parts.append(timeFormatter.string(from: record.date))
        return parts.joined(separator: " · ")
    }

    /// `place.name` when the record has one (a real café from a map
    /// search), otherwise the first comma-separated chunk of
    /// `address` (e.g. `"123 Main St"`). Mirrors
    /// `Location.Place.displayTitle` so the row reads identically
    /// to other surfaces that show the same place.
    private var placeName: String? {
        if let name = record.place.name, !name.isEmpty {
            return name
        }
        let firstAddressChunk = record.place.address
            .split(separator: ",", maxSplits: 1)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        if let firstAddressChunk, !firstAddressChunk.isEmpty {
            return firstAddressChunk
        }
        return nil
    }

    private var dayFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        // `dd MMM` reads "28 Apr" / "28 апр." — no year (the period
        // chip in the recap header already brackets the year).
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f
    }

    private var timeFormatter: DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }

    private var accessibilityLabel: String {
        let priceText = record.price.formattedPrice(locale: locale)
        let subtitle = subtitleText ?? ""
        return "\(titleText). \(subtitle). \(priceText)"
    }
}

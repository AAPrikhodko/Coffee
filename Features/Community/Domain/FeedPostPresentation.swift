import Foundation

/// Display strings for one feed post (C141), shared by the Home card,
/// "All posts" and the post sheet. Pure, so it is tested without UI.
public struct FeedPostPresentation: Equatable, Sendable {

    public let authorName: String
    /// "Andrei P. 🇬🇪"
    public let authorTitle: String
    public let authorCountryCode: String?
    public let initials: String
    public let avatarURL: URL?
    public let drinkName: String
    public let sizeName: String?
    /// "Flat white · Fabrika, Tbilisi"
    public let summary: String
    /// "now", "5 min ago", "14 Dec"
    public let timeText: String
    /// The row's short form: "5 min", "2 h" (2026-12-15).
    public let shortTimeText: String
    /// "4.50 GEL" in the post's own currency; `nil` when the author's
    /// record had no price.
    public let priceText: String?
    /// "≈ 1.55 EUR" in the viewer's base currency, when it differs and
    /// a rate is known.
    public let convertedPriceText: String?
    public let rating: Int?
    public let placeTitle: String?
    /// The café's or the pin's street address (2026-12-15).
    public var placeAddress: String?
    /// "Tbilisi, Georgia 🇬🇪"
    public let placeSubtitle: String?
    public let photoURLs: [URL]
    /// Apple Maps search for the café: "Fabrika, Tbilisi, Georgia";
    /// without a café name, the address.
    public let mapsURL: URL?
    /// Apple Maps place id, when the café was picked from Maps: opens
    /// exactly that café rather than a search (2026-12-15).
    public var mapItemID: String?
    /// The viewer's own post: the row marks it "You".
    public let isMine: Bool
    public let cheersCount: Int
    public var postID: String = ""
    public var authorID: String = ""

    public static func make(
        post: FeedPost,
        catalogs: AppCatalogs,
        baseCurrencyCode: String?,
        fxSnapshot: FXSnapshot?,
        viewerID: String? = nil,
        now: Date = .now,
        locale: Locale = .current
    ) -> FeedPostPresentation {
        let drinkName = post.customDrink.map { custom in
            custom.emoji.isEmpty ? custom.name : "\(custom.emoji) \(custom.name)"
        } ?? DrinkTypeChoice.resolve(
            id: post.drinkTypeID,
            systemCatalog: catalogs,
            customDrinkTypes: []
        )?.displayName ?? String(localized: "charts.records.row.unknownDrink", locale: locale)

        // A custom size lives in the author's private catalog: unknown here.
        let sizeName = post.drinkSizeID.flatMap {
            DrinkSizeChoice.resolve(id: $0, systemCatalog: catalogs, customDrinkSizes: [])?.displayName
        }

        let placeName = post.place.name?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let placeAddress = post.place.address?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let cityName = post.place.cityName?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        let placeParts = [placeName, cityName].compactMap { $0 }
        let summary = placeParts.isEmpty ? drinkName : "\(drinkName) · \(placeParts.joined(separator: ", "))"

        let countryName = post.place.countryCode.flatMap { locale.localizedString(forRegionCode: $0) }
        let flag = post.place.countryCode.map { CountryCatalog.flagEmoji(for: $0) }
        let subtitleParts = [cityName, countryName].compactMap { $0 }
        let placeSubtitle: String? = subtitleParts.isEmpty
            ? nil
            : ([subtitleParts.joined(separator: ", ")] + [flag].compactMap { $0 }).joined(separator: " ")

        let converted: String? = {
            guard let price = post.price, price.amount > 0,
                  let base = baseCurrencyCode?.uppercased(), !base.isEmpty,
                  base != price.currencyCode,
                  let money = fxSnapshot?.convert(price, to: base)
            else { return nil }
            return "≈ \(money.formattedPrice(locale: locale))"
        }()

        let authorFlag = post.author.countryCode.map { CountryCatalog.flagEmoji(for: $0) }

        return FeedPostPresentation(
            authorName: post.author.displayName,
            authorTitle: [post.author.displayName, authorFlag].compactMap { $0 }.joined(separator: " "),
            authorCountryCode: post.author.countryCode,
            initials: initials(of: post.author.displayName),
            avatarURL: post.author.avatarURL,
            drinkName: drinkName,
            sizeName: sizeName,
            summary: summary,
            timeText: timeText(for: post.createdAt, now: now, locale: locale),
            shortTimeText: timeText(for: post.createdAt, now: now, locale: locale, short: true),
            priceText: post.price.map { $0.formattedPrice(locale: locale) },
            convertedPriceText: converted,
            rating: post.rating,
            placeTitle: placeName,
            placeAddress: placeAddress,
            placeSubtitle: placeSubtitle,
            photoURLs: post.photoURLs,
            mapsURL: mapsURL(place: placeName, subtitleParts: placeAddress.map { [$0] } ?? subtitleParts)
                ?? mapsURL(place: placeAddress, subtitleParts: []),
            mapItemID: post.place.mapItemID,
            isMine: viewerID != nil && viewerID == post.author.userID,
            cheersCount: post.cheersCount,
            postID: post.id,
            authorID: post.author.userID
        )
    }

    var rowContent: FeedPostRow.Content {
        FeedPostRow.Content(
            avatarURL: avatarURL,
            initials: initials,
            displayName: authorName,
            countryCode: authorCountryCode,
            summary: summary,
            timeText: shortTimeText,
            thumbnailURL: photoURLs.first,
            isMine: isMine,
            cheersCount: cheersCount,
            postID: postID
        )
    }

    static func mapsURL(place: String?, subtitleParts: [String]) -> URL? {
        guard let place, !place.isEmpty else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: ([place] + subtitleParts).joined(separator: ", "))]
        return components?.url
    }

    /// "Andrei P." → "AP"
    static func initials(of displayName: String) -> String {
        displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
            .joined()
            .uppercased()
    }

    static func timeText(for date: Date, now: Date, locale: Locale, short: Bool = false) -> String {
        let age = now.timeIntervalSince(date)
        if age < 60 {
            return String(localized: "feed.time.now", locale: locale)
        }
        if age < 24 * 60 * 60 {
            // Our own strings: ICU's abbreviated Russian reads "-1 ч".
            let minutes = Int(age / 60)
            if minutes < 60 {
                return short
                    ? String(localized: "feed.time.minutes \(minutes)", locale: locale)
                    : String(localized: "feed.time.minutesAgo \(minutes)", locale: locale)
            }
            return short
                ? String(localized: "feed.time.hours \(minutes / 60)", locale: locale)
                : String(localized: "feed.time.hoursAgo \(minutes / 60)", locale: locale)
        }
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.locale = locale
        if !Calendar.current.isDate(date, equalTo: now, toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

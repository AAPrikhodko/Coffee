import Foundation
import SwiftUI

/// Everything the public profile screen shows (C143), resolved to
/// display text. Decided 2026-12-15: numbers (cups · countries ·
/// cities), a few lines about their coffee, "In common with you" and
/// cheers received. No posts, no money.
public struct PublicProfilePresentation: Equatable {

    public struct Line: Equatable, Identifiable {
        /// 2026-12-15: "best cup" dropped — it said little about the person.
        /// `saved`: how many saved their cups to try (2026-12-15: a line
        /// like the others, not a card of its own).
        public enum Kind: String { case topDrink, topCity, rating, time, saved }
        public let kind: Kind
        public let value: String
        public var id: Kind { kind }
    }

    public struct Chip: Equatable, Identifiable, Hashable {
        public let text: String
        public var id: String { text }
    }

    public let displayName: String
    public let avatarURL: URL?
    public let initials: String
    public let countryLine: String?
    /// "Member since December 2026".
    public let sinceText: String
    public let cups: Int
    public let countries: Int
    public let cities: Int
    public let cheers: Int
    public let lines: [Line]
    public let isMine: Bool
    /// `nil` on your own profile.
    public let common: [Chip]?
    /// Shown when `common` is empty: what would be new for the viewer.
    public let newForYou: [Chip]

    public static func make(
        profile: CommunityProfile,
        isMine: Bool,
        viewer: ViewerCoffee?,
        catalogs: AppCatalogs,
        locale: Locale = .current
    ) -> PublicProfilePresentation {
        let h = profile.stats.highlights
        func drinkName(_ drink: ProfileHighlights.Drink) -> String {
            Self.drinkName(drink, catalogs: catalogs, locale: locale)
        }
        func countryName(_ code: String?) -> String? {
            guard let code, let country = CountryCatalog.find(code) else { return nil }
            return "\(country.flagEmoji) \(country.displayName)"
        }
        func flag(_ code: String?) -> String {
            code.flatMap { CountryCatalog.find($0)?.flagEmoji } ?? ""
        }

        var lines: [Line] = []
        if let drink = h.topDrink {
            lines.append(Line(kind: .topDrink, value: drinkName(drink)))
        }
        if let city = h.topCity {
            let value = [city.cityName, flag(city.countryCode)].filter { !$0.isEmpty }.joined(separator: " ")
            lines.append(Line(kind: .topCity, value: value))
        }
        if let average = h.ratingAverage, h.ratedCount > 0 {
            let number = average.formatted(.number.precision(.fractionLength(1)).locale(locale))
            lines.append(Line(kind: .rating, value: "★ \(number)"))
        }
        if let time = h.timeOfDay {
            lines.append(Line(kind: .time, value: Self.timeText(time, locale: locale)))
        }
        lines.append(Line(kind: .saved, value: profile.stats.cheers.formatted(.number.locale(locale))))
        var common: [Chip]?
        var newForYou: [Chip] = []
        if !isMine, let viewer {
            let shared = ProfileCommonality(highlights: h, viewer: viewer)
            var chips: [Chip] = []
            chips += shared.places.map { Chip(text: "☕ \($0)") }
            chips += shared.cities.map { Chip(text: "📍 \($0)") }
            if !shared.countryCodes.isEmpty {
                chips.append(Chip(text: shared.countryCodes.map(flag).joined(separator: " ")))
            }
            if let id = shared.drinkTypeID {
                chips.append(Chip(text: drinkName(.init(drinkTypeID: id))))
            }
            if let time = shared.timeOfDay {
                chips.append(Chip(text: Self.commonTimeText(time, locale: locale)))
            }
            common = chips
            if chips.isEmpty {
                if let id = shared.newDrinkTypeID {
                    newForYou.append(Chip(text: drinkName(.init(drinkTypeID: id))))
                }
                newForYou += shared.newCountryCodes.compactMap(countryName).map { Chip(text: $0) }
            }
        }

        return PublicProfilePresentation(
            displayName: profile.displayName,
            avatarURL: profile.avatarURL,
            initials: FeedPostPresentation.initials(of: profile.displayName),
            countryLine: countryName(profile.countryCode),
            sinceText: Self.sinceText(profile.joinedAt, locale: locale),
            cups: profile.stats.cups,
            countries: profile.stats.countries,
            cities: profile.stats.cities,
            cheers: profile.stats.cheers,
            lines: lines,
            isMine: isMine,
            common: common,
            newForYou: newForYou
        )
    }

    static func drinkName(_ drink: ProfileHighlights.Drink, catalogs: AppCatalogs, locale: Locale) -> String {
        if let name = drink.name {
            guard let emoji = drink.emoji, !emoji.isEmpty else { return name }
            return "\(emoji) \(name)"
        }
        return DrinkTypeChoice.resolve(id: drink.drinkTypeID, systemCatalog: catalogs, customDrinkTypes: [])?
            .displayName ?? String(localized: "charts.records.row.unknownDrink", locale: locale)
    }

    static func timeText(_ time: TimeOfDayBucket, locale: Locale) -> String {
        switch time {
        case .morning: String(localized: "profile.public.time.morning", locale: locale)
        case .afternoon: String(localized: "profile.public.time.afternoon", locale: locale)
        case .evening: String(localized: "profile.public.time.evening", locale: locale)
        }
    }

    static func commonTimeText(_ time: TimeOfDayBucket, locale: Locale) -> String {
        switch time {
        case .morning: String(localized: "profile.public.common.time.morning", locale: locale)
        case .afternoon: String(localized: "profile.public.common.time.afternoon", locale: locale)
        case .evening: String(localized: "profile.public.common.time.evening", locale: locale)
        }
    }

    /// "В сообществе с декабря 2026" / "Member since December 2026".
    /// `MMMM` is the genitive month in Russian, as the phrase needs.
    static func sinceText(_ date: Date, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "MMMM yyyy"
        let month = formatter.string(from: date)
        return String(localized: "profile.public.since \(month)", locale: locale)
    }
}

import Foundation

/// What a cup card can say. Text only, already in the person's language;
/// a `nil` field means the record has nothing to show there, so its
/// switch is not offered.
public struct ShareCupCard: Equatable, Sendable {

    public var drinkName: String
    public var artwork: DrinkArtwork
    /// "🇵🇹 Lisbon, Portugal". The only place detail that is always on.
    public var cityLine: String?
    public var placeName: String?
    public var dateText: String?
    public var priceText: String?
    public var rating: Int?
    public var note: String?
    /// 148 for the 148th cup of the diary.
    public var cupNumber: Int?
    public var highlight: Highlight?

    /// What makes this very cup special, for the badge on the picture.
    /// The app finds it and the person can only hide it, so the badge is
    /// always true. An ordinary cup has none.
    public enum Highlight: Equatable, Sendable {
        case newCountry(String)
        case newCity(String)
        case newDrink(String)
    }

    /// What the person chose to show. Everything that tells more than
    /// "a flat white in Lisbon" starts switched off, except the note
    /// (`startingOptions`).
    public struct Options: Equatable, Sendable {
        public var rating = true
        public var highlight = true
        public var price = false
        public var placeName = false
        public var date = false
        public var note = false
        public var cupNumber = false
        public var name = false
        public init() {}
    }

    /// A note written in the diary is on the card from the start: it is
    /// the person's own words, in plain sight on the preview.
    public var startingOptions: Options {
        var options = Options()
        options.note = note != nil
        return options
    }

    /// The card with the switched-off fields removed.
    public func showing(_ options: Options) -> ShareCupCard {
        var card = self
        if !options.rating { card.rating = nil }
        if !options.highlight { card.highlight = nil }
        if !options.price { card.priceText = nil }
        if !options.placeName { card.placeName = nil }
        if !options.date { card.dateText = nil }
        if !options.note { card.note = nil }
        if !options.cupNumber { card.cupNumber = nil }
        return card
    }

    /// Longer than this a note would push the photo off the card.
    public static let noteLimit = 160

    /// The diary note as the starting text for the card, on one line and
    /// cut after a whole word when it is too long.
    public static func startingNote(_ note: String?) -> String {
        let line = (note ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > noteLimit else { return line }
        let cut = line.prefix(noteLimit - 1)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return cut[..<end] + "…"
    }

    /// The card with the person's words for it; the diary is untouched.
    public func with(note: String) -> ShareCupCard {
        var card = self
        card.note = Self.clean(note)
        return card
    }

    /// - Parameters:
    ///   - allRecords: The whole diary, for the cup's number and the
    ///     badge. Without the record in it both stay `nil`.
    ///   - cityIndex: Which records share a city, as on the map: "Paris"
    ///     and "Париж" are one.
    public static func make(
        record: Record,
        drinkName: String,
        allRecords: [Record],
        cityIndex: CityIndex = .empty,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> ShareCupCard {
        let place = record.place
        let code = clean(place.countryCode)?.uppercased()
        let countryName = code.flatMap { locale.localizedString(forRegionCode: $0) }
        let line = [clean(place.cityName), countryName].compactMap { $0 }.joined(separator: ", ")
        let flag = code.map { CountryCatalog.flagEmoji(for: $0) } ?? ""

        var dateStyle = Date.FormatStyle(date: .long, time: .omitted, locale: locale)
        dateStyle.timeZone = timeZone

        let earlier = earlierRecords(than: record, in: allRecords)
        let artwork = DrinkArtwork(drinkTypeID: record.drinkTypeID)
        return ShareCupCard(
            drinkName: drinkName,
            artwork: artwork,
            cityLine: line.isEmpty ? nil : [flag, line].filter { !$0.isEmpty }.joined(separator: " "),
            placeName: publicPlaceName(place),
            dateText: record.date.formatted(dateStyle),
            priceText: record.price.formattedPrice(locale: locale),
            rating: record.rating,
            note: clean(record.notes),
            cupNumber: earlier.map { $0.count + 1 },
            highlight: earlier.flatMap {
                highlight(
                    of: record, after: $0, countryName: countryName, cityIndex: cityIndex,
                    // "Cortado" mid-sentence; a person's own drink keeps its spelling.
                    drinkName: artwork == .house ? drinkName : drinkName.lowercased(with: locale)
                )
            }
        )
    }

    /// The café's own name. A home, or a "name" that is really the
    /// street address, is never offered: the picture leaves the app.
    static func publicPlaceName(_ place: Location.Place) -> String? {
        guard place.placeTypeID != "home", let name = clean(place.name) else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if place.address.range(of: name, options: options.union(.anchored)) != nil,
           name.rangeOfCharacter(from: .decimalDigits) != nil {
            return nil
        }
        return name
    }

    /// The rarest thing wins: a country, then a city, then a drink.
    private static func highlight(
        of record: Record, after earlier: [Record], countryName: String?, cityIndex: CityIndex, drinkName: String
    ) -> Highlight? {
        // Everything is new in the first cup of a diary, so nothing is.
        guard !earlier.isEmpty else { return nil }
        if let countryName, let code = clean(record.place.countryCode)?.uppercased(),
           !earlier.contains(where: { clean($0.place.countryCode)?.uppercased() == code }) {
            return .newCountry(countryName)
        }
        if let city = clean(record.place.cityName), let id = cityIndex.cityID(forRecordID: record.id),
           !earlier.contains(where: { cityIndex.cityID(forRecordID: $0.id) == id }) {
            return .newCity(city)
        }
        if !earlier.contains(where: { $0.drinkTypeID == record.drinkTypeID }) {
            return .newDrink(drinkName)
        }
        return nil
    }

    /// By the date of the cup, not by when it was written down.
    private static func earlierRecords(than record: Record, in records: [Record]) -> [Record]? {
        guard records.contains(where: { $0.id == record.id }) else { return nil }
        return records.filter { other in
            guard other.id != record.id else { return false }
            if other.date != record.date { return other.date < record.date }
            return (other.createdAt, other.id.uuidString) < (record.createdAt, record.id.uuidString)
        }
    }

    private static func clean(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

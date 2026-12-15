import XCTest
@testable import Coffee

/// C143: public profile — highlights decoding, "In common with you",
/// the screen's lines and the record's local hour.
final class PublicProfileTests: XCTestCase {

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func record(
        drink: String = "latte",
        name: String? = "Fabrika",
        city: String? = "Tbilisi",
        country: String? = "GE",
        mapItemID: String? = nil,
        hour: Int = 9
    ) -> Record {
        let date = utc.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour))!
        return Record(
            userID: "me",
            drinkTypeID: drink,
            drinkSizeID: "medium",
            price: Money(amount: 3, currencyCode: "EUR"),
            date: date,
            place: Location.Place(
                name: name,
                coordinates: .init(latitude: 0, longitude: 0),
                address: "",
                cityName: city,
                countryCode: country,
                placeTypeID: "cafe",
                mapItemID: mapItemID
            ),
            createdAt: date,
            updatedAt: date
        )
    }

    // MARK: - Decoding

    func testDecodesHighlights() {
        let h = CommunityFirestoreMapper.decodeHighlights([
            "topDrink": ["drinkTypeID": "flatWhite"],
            "topCity": ["cityName": "Paris", "countryCode": "FR"],
            "ratingAverage": 4.3,
            "ratedCount": 6,
            "timeOfDay": "evening",
            "bestCup": [
                "postID": "p1",
                "drink": ["drinkTypeID": "u-1", "name": "Matcha", "emoji": "🍵"],
                "rating": 5,
                "placeName": "Molière",
                "cityName": "Paris",
                "countryCode": "FR",
            ] as [String: Any],
            "countryCodes": ["FR", "GE"],
            "cityKeys": ["FR|paris"],
            "placeKeys": ["m1"],
            "drinkTypeIDs": ["flatWhite"],
        ])
        XCTAssertEqual(h.topDrink, .init(drinkTypeID: "flatWhite"))
        XCTAssertEqual(h.topCity, .init(cityName: "Paris", countryCode: "FR"))
        XCTAssertEqual(h.ratingAverage, 4.3)
        XCTAssertEqual(h.timeOfDay, .evening)
        XCTAssertEqual(h.bestCup?.drink.name, "Matcha")
        XCTAssertEqual(h.countryCodes, ["FR", "GE"])
        XCTAssertEqual(CommunityFirestoreMapper.decodeHighlights(nil), .empty)
        XCTAssertNil(CommunityFirestoreMapper.decodeHighlights(["bestCup": ["postID": "p", "rating": 9]]).bestCup)
    }

    // MARK: - In common

    func testViewerCoffeeFromRecords() {
        let viewer = ViewerCoffee(
            records: [
                record(drink: "latte", hour: 8),
                record(drink: "latte", name: "Molière", city: "Paris", country: "FR", mapItemID: "m9", hour: 9),
                record(drink: "raf", hour: 20),
            ],
            calendar: utc
        )
        XCTAssertEqual(viewer.topDrinkTypeID, "latte")
        XCTAssertEqual(viewer.timeOfDay, .morning)
        XCTAssertEqual(viewer.countryCodes, ["GE", "FR"])
        XCTAssertEqual(viewer.places["fabrika|tbilisi"], "Fabrika")
        XCTAssertEqual(viewer.places["m9"], "Molière")
        XCTAssertEqual(viewer.cities["GE|tbilisi"], "Tbilisi")
    }

    func testCommonPlacesCitiesCountriesDrinkAndTime() {
        let viewer = ViewerCoffee(records: [record(), record(hour: 10)], calendar: utc)
        let theirs = ProfileHighlights(
            topDrink: .init(drinkTypeID: "latte"),
            timeOfDay: .morning,
            countryCodes: ["FR", "GE"],
            cityKeys: ["GE|tbilisi"],
            placeKeys: ["fabrika|tbilisi"]
        )
        let common = ProfileCommonality(highlights: theirs, viewer: viewer)
        XCTAssertEqual(common.places, ["Fabrika"])
        XCTAssertEqual(common.cities, ["Tbilisi"])
        XCTAssertEqual(common.countryCodes, ["GE"])
        XCTAssertEqual(common.drinkTypeID, "latte")
        XCTAssertEqual(common.timeOfDay, .morning)
        XCTAssertNil(common.newDrinkTypeID)
    }

    func testNothingInCommonShowsWhatIsNew() {
        let viewer = ViewerCoffee(records: [record()], calendar: utc)
        let theirs = ProfileHighlights(
            topDrink: .init(drinkTypeID: "raf"),
            timeOfDay: .evening,
            countryCodes: ["FR", "IT", "JP"]
        )
        let common = ProfileCommonality(highlights: theirs, viewer: viewer)
        XCTAssertTrue(common.isEmpty)
        XCTAssertEqual(common.newDrinkTypeID, "raf")
        XCTAssertEqual(common.newCountryCodes, ["FR", "IT"])
    }

    func testOwnDrinksAreNeverComparedOrNew() {
        let viewer = ViewerCoffee(records: [record(drink: "u-1")], calendar: utc)
        let theirs = ProfileHighlights(topDrink: .init(drinkTypeID: "u-1", name: "Matcha", emoji: "🍵"))
        let common = ProfileCommonality(highlights: theirs, viewer: viewer)
        XCTAssertNil(common.drinkTypeID)
        XCTAssertNil(common.newDrinkTypeID)
    }

    // MARK: - Presentation

    private func profile(_ highlights: ProfileHighlights) -> CommunityProfile {
        CommunityProfile(
            userID: "u",
            displayName: "Karina",
            avatarURL: nil,
            countryCode: "AU",
            achievementIDs: [],
            joinedAt: Date(timeIntervalSince1970: 0),
            stats: .init(cups: 12, countries: 3, cities: 4, places: 6, cheers: 7, highlights: highlights)
        )
    }

    func testLinesInOrderWithoutBestCup() {
        let p = PublicProfilePresentation.make(
            profile: profile(ProfileHighlights(
                topDrink: .init(drinkTypeID: "u-1", name: "Matcha", emoji: "🍵"),
                topCity: .init(cityName: "Paris", countryCode: "FR"),
                ratingAverage: 4.3,
                ratedCount: 4,
                timeOfDay: .evening,
                bestCup: .init(postID: "p", drink: .init(drinkTypeID: "u-1", name: "Matcha", emoji: nil),
                               rating: 5, placeName: "Molière", cityName: "Paris", countryCode: "FR")
            )),
            isMine: false,
            viewer: ViewerCoffee(),
            catalogs: .preview,
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(p.lines.map(\.kind), [.topDrink, .topCity, .rating, .time, .saved])
        XCTAssertEqual(p.lines[4].value, "7")
        XCTAssertEqual(p.lines[0].value, "🍵 Matcha")
        XCTAssertEqual(p.lines[2].value, "★ 4.3")
        XCTAssertEqual(p.cheers, 7)
        XCTAssertEqual(p.common, [])
    }

    func testMemberSinceReadsInTheGenitive() {
        let date = Date(timeIntervalSince1970: 1_797_000_000) // 11 Dec 2026
        XCTAssertEqual(
            PublicProfilePresentation.sinceText(date, locale: Locale(identifier: "en_US")),
            "Member since December 2026"
        )
        // The phrase comes from the app's language; the month form from
        // the locale: genitive in Russian.
        XCTAssertTrue(
            PublicProfilePresentation.sinceText(date, locale: Locale(identifier: "ru_RU")).hasSuffix("декабря 2026")
        )
    }

    func testOwnProfileHasNoInCommon() {
        let p = PublicProfilePresentation.make(
            profile: profile(.empty), isMine: true, viewer: nil, catalogs: .preview
        )
        XCTAssertNil(p.common)
        // Only the saved count, which every profile has.
        XCTAssertEqual(p.lines.map(\.kind), [.saved])
    }

    // MARK: - Record local hour

    func testRecordCarriesItsLocalHour() {
        let data = RecordFirestoreMapper(calendar: utc).encode(record(hour: 19))
        XCTAssertEqual(data[RecordFirestoreMapper.FieldKey.localHour] as? Int, 19)
    }

    // MARK: - Model

    @MainActor
    func testModelLoadsAndKnowsWhenSomeoneLeft() async {
        let present = profile(.empty)
        let model = PublicProfileModel(userID: "u", isMine: false) { _ in present }
        await model.reload()
        XCTAssertEqual(model.state, .loaded(present))
        let gone = PublicProfileModel(userID: "x", isMine: false) { _ in nil }
        await gone.reload()
        XCTAssertEqual(gone.state, .missing)
    }
}

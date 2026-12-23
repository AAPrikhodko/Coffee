import SwiftUI
import XCTest
@testable import Coffee

final class ShareCupCardTests: XCTestCase {

    private let locale = Locale(identifier: "en_US")
    private let utc = TimeZone(identifier: "UTC")!

    private func record(
        day: Double, country: String? = "PT", city: String? = "Lisbon", name: String? = nil,
        address: String = "Rua Nova 10, Lisbon", placeType: String = "cafe", rating: Int? = nil,
        notes: String? = nil, drink: String = "flatWhite"
    ) -> Record {
        let date = Date(timeIntervalSince1970: 1_772_496_000 + day * 86_400)
        return Record(
            userID: "u", drinkTypeID: drink, drinkSizeID: "ml200", price: Money(amount: 2.8, currencyCode: "EUR"),
            date: date,
            place: .init(name: name, coordinates: .init(latitude: 38.7, longitude: -9.1), address: address,
                         cityName: city, countryCode: country, placeTypeID: placeType),
            rating: rating, notes: notes, createdAt: date, updatedAt: date
        )
    }

    private func card(_ record: Record, in all: [Record]? = nil) -> ShareCupCard {
        .make(record: record, drinkName: "Flat white", allRecords: all ?? [record],
              cityIndex: .build(records: all ?? [record], now: .distantFuture), locale: locale, timeZone: utc)
    }

    func test_make_fillsEveryField() {
        let first = record(day: 0, country: "GE", city: "Tbilisi")
        let cup = record(day: 1, name: "Copenhagen Coffee Lab", rating: 5, notes: " Soft ")
        let card = card(cup, in: [cup, first])
        XCTAssertEqual(card.cityLine, "🇵🇹 Lisbon, Portugal")
        XCTAssertEqual(card.placeName, "Copenhagen Coffee Lab")
        XCTAssertEqual(card.dateText, "March 4, 2026")
        XCTAssertEqual(card.priceText, "€2.80")
        XCTAssertEqual(card.rating, 5)
        XCTAssertEqual(card.note, "Soft")
        XCTAssertEqual(card.cupNumber, 2)
        XCTAssertEqual(card.highlight, .newCountry("Portugal"))
        XCTAssertEqual(card.artwork, .flatWhite)
    }

    func test_defaultOptions_keepPrivateDetailsOff() {
        let first = record(day: 0, country: "GE")
        let cup = record(day: 1, name: "Lab", rating: 4, notes: "Mine")
        let shown = card(cup, in: [first, cup]).showing(.init())
        XCTAssertNil(shown.priceText)
        XCTAssertNil(shown.placeName)
        XCTAssertNil(shown.dateText)
        XCTAssertNil(shown.note)
        XCTAssertNil(shown.cupNumber)
        XCTAssertEqual(shown.rating, 4)
        XCTAssertEqual(shown.highlight, .newCountry("Portugal"))
        XCTAssertNotNil(shown.cityLine)
    }

    func test_note_startsFromTheDiary_andCanBeRewrittenForTheCard() {
        let own = card(record(day: 0, notes: "So\ncosy "))
        XCTAssertEqual(ShareCupCard.startingNote(own.note), "So cosy")
        XCTAssertEqual(own.with(note: " So cosy in Rome ").note, "So cosy in Rome")
        XCTAssertNil(own.with(note: "  ").note)
        XCTAssertEqual(ShareCupCard.startingNote(nil), "")
        var options = ShareCupCard.Options()
        XCTAssertNil(own.with(note: "Hi").showing(options).note)
        options.note = true
        XCTAssertEqual(card(record(day: 0)).with(note: "Hi").showing(options).note, "Hi")
    }

    func test_startingOptions_showTheNoteOnlyWhenThereIsOne() {
        XCTAssertTrue(card(record(day: 0, notes: "Soft")).startingOptions.note)
        XCTAssertFalse(card(record(day: 0, notes: "  ")).startingOptions.note)
        XCTAssertFalse(card(record(day: 0)).startingOptions.note)
        XCTAssertFalse(card(record(day: 0, notes: "Soft")).startingOptions.price)
    }

    func test_longNote_isCutAfterAWord() {
        let long = Array(repeating: "coffee", count: 60).joined(separator: " ")
        let start = ShareCupCard.startingNote(long)
        XCTAssertLessThanOrEqual(start.count, ShareCupCard.noteLimit)
        XCTAssertTrue(start.hasSuffix("coffee…"))
    }

    func test_highlight_onlyForTheFirstCup_andNeverForTheFirstCupEver() {
        let a = record(day: 0), b = record(day: 1), c = record(day: 2, country: "IT", city: "Rome")
        let all = [c, b, a]
        XCTAssertNil(card(a, in: all).highlight)
        XCTAssertNil(card(b, in: all).highlight)
        XCTAssertEqual(card(c, in: all).highlight, .newCountry("Italy"))
    }

    func test_highlight_countryBeatsCity_cityBeatsDrink() {
        let first = record(day: 0)
        let country = record(day: 1, country: "IT", city: "Rome", drink: "latte")
        let city = record(day: 2, country: "IT", city: "Milan", drink: "mocha")
        let drink = record(day: 3, country: "IT", city: "Milan", drink: "cortado")
        let ordinary = record(day: 4, country: "IT", city: "rome ", drink: "cortado")
        let all = [ordinary, drink, city, country, first]
        XCTAssertEqual(card(country, in: all).highlight, .newCountry("Italy"))
        XCTAssertEqual(card(city, in: all).highlight, .newCity("Milan"))
        // The helper names every drink "Flat white".
        XCTAssertEqual(card(drink, in: all).highlight, .newDrink("flat white"))
        XCTAssertNil(card(ordinary, in: all).highlight)
    }

    func test_highlight_sameCityInTwoLanguages_isNotNew() {
        let english = record(day: 0, city: "Lisbon"), russian = record(day: 1, city: "Лиссабон")
        let index = CityIndex.build(
            records: [english, russian], now: .distantFuture,
            localizedNames: ["PT:lisbon": "Лиссабон", "PT:лиссабон": "Лиссабон"]
        )
        let card = ShareCupCard.make(
            record: russian, drinkName: "Flat white", allRecords: [english, russian], cityIndex: index, locale: locale
        )
        XCTAssertNil(card.highlight)
    }

    func test_highlight_ownDrinkKeepsItsSpelling() {
        let first = record(day: 0), own = record(day: 1, drink: UUID().uuidString)
        let card = ShareCupCard.make(record: own, drinkName: "Раф Лаванда", allRecords: [first, own], locale: locale)
        XCTAssertEqual(card.highlight, .newDrink("Раф Лаванда"))
    }

    func test_cupNumber_countsByDate_notByWhenItWasAdded() {
        let late = record(day: 5), early = record(day: -30)
        XCTAssertEqual(card(early, in: [late, early]).cupNumber, 1)
        XCTAssertEqual(card(late, in: [late, early]).cupNumber, 2)
        XCTAssertNil(card(late, in: []).cupNumber)
    }

    func test_placeName_neverGivesAwayAHomeOrAnAddress() {
        XCTAssertNil(card(record(day: 0, name: "My flat", placeType: "home")).placeName)
        XCTAssertNil(card(record(day: 0, name: "Rua Nova 10")).placeName)
        XCTAssertNil(card(record(day: 0, name: "  ")).placeName)
        XCTAssertEqual(card(record(day: 0, name: "Fabrica")).placeName, "Fabrica")
    }

    func test_cityLine_withoutCityOrCountry() {
        XCTAssertEqual(card(record(day: 0, city: nil)).cityLine, "🇵🇹 Portugal")
        XCTAssertEqual(card(record(day: 0, country: nil)).cityLine, "Lisbon")
        XCTAssertNil(card(record(day: 0, country: nil, city: nil)).cityLine)
    }

    func test_artwork_everyCatalogDrinkHasItsOwn() throws {
        let catalog = try XCTUnwrap(Bundle.main.url(forResource: "drink_types", withExtension: "json"))
        let text = try String(contentsOf: catalog, encoding: .utf8)
        for artwork in DrinkArtwork.allCases where artwork != .house {
            XCTAssertTrue(text.contains("\"\(artwork.rawValue)\""), artwork.rawValue)
        }
        XCTAssertEqual(text.components(separatedBy: "\"id\"").count - 1, DrinkArtwork.allCases.count - 1)
        XCTAssertEqual(DrinkArtwork(drinkTypeID: UUID().uuidString), .house)
    }

    func test_everyCatalogDrinkHasThreePhotos() {
        for artwork in DrinkArtwork.allCases where artwork != .house {
            XCTAssertEqual(ShareCupPicture.ready(for: artwork).count, 3, artwork.rawValue)
        }
        // A person's own drink could be anything, so no photo pretends to be it.
        XCTAssertTrue(ShareCupPicture.ready(for: .house).isEmpty)
    }
}

final class ShareMapCardTests: XCTestCase {

    private func point(_ latitude: Double, _ longitude: Double) -> Location.Coordinates {
        .init(latitude: latitude, longitude: longitude)
    }

    private func card(cities: [(String, Double, Double)]) -> ShareMapCard {
        ShareMapCard(
            countries: [], cities: cities.map { .init(name: $0.0, coordinates: point($0.1, $0.2)) },
            cityCount: cities.count, cupCount: cities.count
        )
    }

    func test_neighbours_goOnAGlobe_withCityNames() {
        let options = card(cities: [("Lisbon", 38.7, -9.1), ("Rome", 41.9, 12.5), ("Tbilisi", 41.7, 44.8)])
            .suggestedOptions(centers: [:])
        XCTAssertEqual(options.projection, .globe)
        XCTAssertEqual(options.labels, .cities)
    }

    func test_severalContinents_goOnTheFlatMap() {
        let options = card(cities: [("New York", 40.7, -74), ("Rome", 41.9, 12.5), ("Tokyo", 35.7, 139.7)])
            .suggestedOptions(centers: [:])
        XCTAssertEqual(options.projection, .world)
        XCTAssertEqual(options.labels, .none)
    }

    func test_manyCities_haveNoNames() {
        let options = card(cities: (0..<7).map { ("City \($0)", 45, Double($0)) }).suggestedOptions(centers: [:])
        XCTAssertEqual(options.projection, .globe)
        XCTAssertEqual(options.labels, .none)
    }

    func test_flags_allFit_evenForTheWholeWorld() {
        for count in 1...250 {
            let grid = ShareMapCardView.FlagGrid(count: count)
            XCTAssertGreaterThanOrEqual(grid.rows * grid.perRow, count)
            XCTAssertLessThanOrEqual(grid.height, 170, "\(count)")
        }
    }

    func test_make_putsTheMostVisitedCountryFirst() {
        func aggregate(_ code: String, _ cups: Int) -> GeoMapCountryAggregate {
            .init(countryCode: code, cupsCount: cups, cities: [], firstSip: .now, lastSip: .now)
        }
        let card = ShareMapCard.make(
            aggregates: ["IT": aggregate("IT", 3), "GE": aggregate("GE", 9), "AT": aggregate("AT", 3)],
            cities: [], stats: .init(totalCups: 15, uniqueCities: 4, uniqueCountries: 3, favoriteCity: nil),
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(card.countries.map(\.code), ["GE", "AT", "IT"])
        XCTAssertEqual(card.countries.first?.name, "Georgia")
        XCTAssertEqual(card.cupCount, 15)
        XCTAssertEqual(card.cityCount, 4)
    }

    func test_enclosing_handlesTheDateLine() {
        let cap = GlobeCap.enclosing([point(0, 175), point(0, -175)])
        XCTAssertEqual(abs(cap.center.longitude), 180, accuracy: 0.5)
        XCTAssertEqual(cap.radiusDegrees, 5, accuracy: 0.5)
    }

    func test_enclosing_noPoints_andOnePoint() {
        XCTAssertEqual(GlobeCap.enclosing([]).radiusDegrees, 90)
        XCTAssertEqual(GlobeCap.enclosing([point(41.7, 44.8)]).radiusDegrees, 0, accuracy: 0.01)
    }

    func test_fittedGlobe_showsEveryCityOnTheCard() throws {
        let points = [point(38.7, -9.1), point(41.7, 44.8), point(59.3, 18), point(35.9, 14.5)]
        let globe = GlobeProjection.fitting(.enclosing(points), halfWidth: 148, middle: CGPoint(x: 180, y: 285))
        for city in points {
            let p = try XCTUnwrap(globe.point(city))
            XCTAssertTrue((15...345).contains(p.x) && (120...450).contains(p.y), "\(p)")
        }
    }

    func test_globe_hidesTheFarSide_andFollowsTheFinger() throws {
        let globe = GlobeProjection(center: point(0, 0), radius: 200, middle: CGPoint(x: 180, y: 285))
        XCTAssertNil(globe.point(point(0, 170)))
        XCTAssertEqual(try XCTUnwrap(globe.point(point(0, 0))), CGPoint(x: 180, y: 285))
        let turned = globe.turned(by: CGSize(width: 40, height: 0))
        XCTAssertGreaterThan(try XCTUnwrap(turned.point(point(0, 0))).x, 210)
        XCTAssertLessThanOrEqual(abs(globe.turned(by: CGSize(width: 0, height: 5000)).center.latitude), 75)
    }

    func test_worldMap_widensOnlyWhenNeeded() {
        let europe = WorldProjection(points: [point(40, 10)], width: 360, middleY: 245)
        XCTAssertEqual(europe.west, -128)
        XCTAssertEqual(europe.east, 156)
        let edges = WorldProjection(points: [point(21, -157), point(-41, 174)], width: 360, middleY: 245)
        XCTAssertEqual(edges.west, -180)
        XCTAssertEqual(edges.east, 180)
    }

    func test_labels_neverOverlap_andStayInside() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
        let items = (0..<8).map { MapLabelLayout.Item(anchor: CGPoint(x: 90 + $0 * 4, y: 100), size: CGSize(width: 60, height: 14), gap: 7) }
        let frames = MapLabelLayout.frames(for: items, in: bounds).compactMap { $0 }
        XCTAssertGreaterThan(frames.count, 1)
        for (index, frame) in frames.enumerated() {
            XCTAssertTrue(bounds.contains(frame))
            for other in frames.dropFirst(index + 1) { XCTAssertFalse(frame.intersects(other)) }
        }
    }

    func test_labels_doNotCoverOtherDots() {
        let anchor = CGPoint(x: 50, y: 50), neighbour = CGPoint(x: 75, y: 50)
        let frame = MapLabelLayout.frames(
            for: [.init(anchor: anchor, size: CGSize(width: 40, height: 14), gap: 7)],
            in: CGRect(x: 0, y: 0, width: 200, height: 200), obstacles: [anchor, neighbour]
        )[0]
        XCTAssertNotNil(frame)
        XCTAssertFalse(frame!.contains(neighbour))
    }

    func test_label_neverLandsOnAnotherCountry() {
        let neighbour = CGRect(x: 60, y: 30, width: 60, height: 40)
        let frame = MapLabelLayout.frames(
            for: [.init(anchor: CGPoint(x: 50, y: 50), size: CGSize(width: 40, height: 14), gap: 8, foreign: [neighbour])],
            in: CGRect(x: 0, y: 0, width: 200, height: 200)
        )[0]
        XCTAssertNotNil(frame)
        XCTAssertFalse(frame!.intersects(neighbour))
    }

    func test_label_ofACountryAtTheEdge_movesOntoTheCard() {
        let frame = MapLabelLayout.frames(
            for: [.init(anchor: CGPoint(x: 20, y: 50), size: CGSize(width: 80, height: 14))],
            in: CGRect(x: 8, y: 0, width: 200, height: 200)
        )[0]
        XCTAssertEqual(frame?.minX, 8)
    }

    @MainActor
    func test_export_isAStorySizedPicture() async throws {
        let geometry = ShareMapGeometry(countries: try await NaturalEarthCountryRepository().loadAll())
        let card = card(cities: [("Rome", 41.9, 12.5)])
        let view = ShareMapCardView(
            card: card, options: card.suggestedOptions(centers: geometry.centers), geometry: geometry,
            globe: ShareMapCardView.initialGlobe(for: card, geometry: geometry)
        )
        let image = try XCTUnwrap(ShareCardExporter.image(of: view)?.cgImage)
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1920)
        let url = try ShareCardExporter.jpegFile(of: view)
        XCTAssertGreaterThan(try Data(contentsOf: url).count, 50_000)
    }
}

final class ShareChoiceTests: XCTestCase {

    private let all = Set(HomeInsightKind.allCases)

    func test_firstTime_suggestsSixTilesWithoutMoney() {
        let tiles = SharePortraitRules.tiles(available: all, stored: nil)
        XCTAssertEqual(tiles.available.count, HomeInsightKind.allCases.count)
        XCTAssertEqual(tiles.picked, [
            .favouriteDrink, .timeOfDayPattern, .favouriteCity, .favouritePlace, .currentStreak, .bestRatedDrink,
        ])
        XCTAssertTrue(tiles.isFull)
    }

    func test_newDiary_hasOnlyWhatIsThere_andMoneyStaysOff() {
        let tiles = SharePortraitRules.tiles(available: [.lifetime, .lifetimeSpend, .latestSip], stored: nil)
        XCTAssertEqual(tiles.available, [.lifetime, .lifetimeSpend, .latestSip])
        XCTAssertEqual(tiles.picked, [.lifetime, .latestSip])
        XCTAssertEqual(tiles.most, 3)
    }

    func test_fullCard_takesAnotherOnlyAfterOneIsRemoved() {
        var tiles = SharePortraitRules.tiles(available: all, stored: nil)
        XCTAssertFalse(tiles.canToggle(.lifetimeSpend))
        tiles.toggle(.lifetimeSpend)
        XCTAssertFalse(tiles.picked.contains(.lifetimeSpend))
        tiles.toggle(.favouriteCity)
        tiles.toggle(.lifetimeSpend)
        XCTAssertEqual(tiles.picked.count, 6)
        XCTAssertEqual(tiles.picked.last, .lifetimeSpend)
    }

    func test_choiceIsRemembered() {
        var tiles = SharePortraitRules.tiles(available: all, stored: nil)
        tiles.toggle(.favouriteCity)
        XCTAssertEqual(SharePortraitRules.tiles(available: all, stored: tiles.stored).picked, tiles.picked)
        // The only picked tile is gone for now.
        XCTAssertFalse(SharePortraitRules.tiles(available: [.lifetime], stored: "currentStreak").picked.isEmpty)
    }

    func test_awards_noNewcomer_noMoneyByDefault_noneIsAChoice() {
        let earned = Set(AchievementID.allCases)
        let awards = SharePortraitRules.awards(available: earned, stored: nil)
        XCTAssertEqual(awards.picked, [.experimenter, .traveller, .explorer])
        XCTAssertFalse(awards.available.contains(.newcomer))
        XCTAssertTrue(awards.available.contains(.bigSpender))
        XCTAssertTrue(SharePortraitRules.awards(available: earned, stored: "").picked.isEmpty)
        XCTAssertTrue(SharePortraitRules.awards(available: [.bigSpender], stored: nil).picked.isEmpty)
    }

    func test_everyTileAndAwardHasAPlace() {
        XCTAssertEqual(Set(SharePortraitRules.tileOrder), all)
        XCTAssertEqual(Set(SharePortraitRules.awardOrder), Set(AchievementID.allCases).subtracting([.newcomer]))
    }
}

final class SharePortraitTests: XCTestCase {

    func test_awards_onlyWithANumber_andWithoutNewcomer() {
        let portrait = SharePortrait.make(
            insights: [.lifetime(totalCups: 1, bars: .init(period: .week, starts: [], values: [], bestIndex: nil, average: 1))],
            earned: [.newcomer, .experimenter, .traveller], achievements: [], records: [],
            profile: UserProfile(
                userID: "u", firstName: "A", lastName: nil, countryCode: "GE", baseCurrencyCode: "EUR", avatarURL: nil,
                privacyAcceptedAt: .now, createdAt: .now, updatedAt: .now
            ), fxSnapshot: nil, drinkName: { $0 }
        )
        XCTAssertEqual(portrait.tiles.map(\.id), [.lifetime])
        XCTAssertTrue(portrait.awards.isEmpty)
    }
}

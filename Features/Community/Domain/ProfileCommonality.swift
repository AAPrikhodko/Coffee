import Foundation

/// The viewer's own coffee, boiled down for "In common with you"
/// (C143). Built on the phone from the viewer's records; nothing of it
/// leaves the device.
public struct ViewerCoffee: Equatable, Sendable {
    /// Key → the viewer's own spelling, for display.
    public var places: [String: String] = [:]
    public var cities: [String: String] = [:]
    public var countryCodes: Set<String> = []
    public var drinkTypeIDs: Set<String> = []
    public var topDrinkTypeID: String?
    public var timeOfDay: TimeOfDayBucket?

    public init() {}

    public init(records: [Record], calendar: Calendar = .current) {
        var drinkCounts: [String: Int] = [:]
        var timeCounts: [TimeOfDayBucket: Int] = [:]
        let placeIndex = PlaceIndex(records: records)
        for record in records {
            let place = record.place
            if let key = ProfileHighlights.placeKey(name: place.name, cityName: place.cityName, mapItemID: place.mapItemID),
               places[key] == nil {
                places[key] = place.name ?? place.cityName ?? ""
            }
            // An older record of a café that a newer one identified.
            if let key = placeIndex.mapItemID(forRecordID: record.id), places[key] == nil {
                places[key] = place.name ?? place.cityName ?? ""
            }
            if let city = place.cityName?.trimmingCharacters(in: .whitespaces), !city.isEmpty {
                let key = ProfileHighlights.cityKey(cityName: city, countryCode: place.countryCode)
                if cities[key] == nil { cities[key] = city }
            }
            if let code = place.countryCode, !code.isEmpty { countryCodes.insert(code) }
            drinkTypeIDs.insert(record.drinkTypeID)
            drinkCounts[record.drinkTypeID, default: 0] += 1
            timeCounts[TimeOfDayBucket.bucket(for: record.date, calendar: calendar), default: 0] += 1
        }
        topDrinkTypeID = drinkCounts.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
        }?.key
        timeOfDay = timeCounts.max { lhs, rhs in
            lhs.value == rhs.value
                ? TimeOfDayBucket.allCases.firstIndex(of: lhs.key)! > TimeOfDayBucket.allCases.firstIndex(of: rhs.key)!
                : lhs.value < rhs.value
        }?.key
    }
}

/// "In common with you": one compact line of chips, or, when there is
/// nothing, what would be new for the viewer.
public struct ProfileCommonality: Equatable, Sendable {

    public static let chipLimit = 3

    /// Names in the viewer's own spelling.
    public var places: [String] = []
    public var cities: [String] = []
    public var countryCodes: [String] = []
    /// Their usual catalog drink, when it is the viewer's usual one too.
    public var drinkTypeID: String?
    public var timeOfDay: TimeOfDayBucket?

    /// Shown only when nothing is in common.
    public var newDrinkTypeID: String?
    public var newCountryCodes: [String] = []

    public var isEmpty: Bool {
        places.isEmpty && cities.isEmpty && countryCodes.isEmpty && drinkTypeID == nil && timeOfDay == nil
    }

    public init() {}

    public init(highlights: ProfileHighlights, viewer: ViewerCoffee) {
        places = highlights.placeKeys.compactMap { viewer.places[$0] }
            .filter { !$0.isEmpty }
            .sorted()
            .prefix(Self.chipLimit)
            .map { $0 }
        cities = highlights.cityKeys.compactMap { viewer.cities[$0] }
            .sorted()
            .prefix(Self.chipLimit)
            .map { $0 }
        countryCodes = highlights.countryCodes.filter { viewer.countryCodes.contains($0) }
            .prefix(Self.chipLimit)
            .map { $0 }
        if let theirs = highlights.topDrink, theirs.name == nil, theirs.drinkTypeID == viewer.topDrinkTypeID {
            drinkTypeID = theirs.drinkTypeID
        }
        if let theirs = highlights.timeOfDay, theirs == viewer.timeOfDay {
            timeOfDay = theirs
        }
        guard isEmpty else { return }
        if let theirs = highlights.topDrink, theirs.name == nil, !viewer.drinkTypeIDs.contains(theirs.drinkTypeID) {
            newDrinkTypeID = theirs.drinkTypeID
        }
        newCountryCodes = highlights.countryCodes.filter { !viewer.countryCodes.contains($0) }
            .prefix(2)
            .map { $0 }
    }
}

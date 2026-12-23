import Foundation

/// What a person picked for the card out of a list, up to a limit.
/// Until they pick something themselves the app suggests; afterwards the
/// choice is remembered (`stored`).
struct ShareChoice<ID: RawRepresentable & Hashable>: Equatable where ID.RawValue == String {

    /// In the order they appear on the card.
    let available: [ID]
    let limit: Int
    private(set) var chosen: Set<ID>

    /// - Parameter stored: `nil` when nothing was ever picked. An empty
    ///   string means "none", on purpose.
    init(available: [ID], suggested: [ID], limit: Int, stored: String?) {
        self.available = available
        self.limit = limit
        let suggestion = suggested.filter(available.contains).prefix(limit)
        guard let stored, !stored.isEmpty else {
            chosen = stored == nil ? Set(suggestion) : []
            return
        }
        let raw = Set(stored.split(separator: ",").map(String.init))
        let kept = available.filter { raw.contains($0.rawValue) }.prefix(limit)
        // Everything picked is gone for now (a streak ended): suggest again.
        chosen = Set(kept.isEmpty ? suggestion : kept)
    }

    var picked: [ID] { available.filter(chosen.contains) }
    var isFull: Bool { chosen.count >= limit }
    /// "6 of 6"; never promises more than there is.
    var most: Int { min(limit, available.count) }

    func canToggle(_ id: ID) -> Bool { chosen.contains(id) || !isFull }

    mutating func toggle(_ id: ID) {
        guard available.contains(id), canToggle(id) else { return }
        if chosen.remove(id) == nil { chosen.insert(id) }
    }

    var stored: String { picked.map(\.rawValue).joined(separator: ",") }
}

/// Which tiles and awards the coffee portrait can show.
enum SharePortraitRules {

    static let tileLimit = 6
    static let awardLimit = 3

    /// Who I am first, money and the last cup at the end.
    static let tileOrder: [HomeInsightKind] = [
        .favouriteDrink, .timeOfDayPattern, .favouriteCity, .favouritePlace, .currentStreak,
        .bestRatedDrink, .lifetime, .lifetimeSpend, .biggestSpend, .latestSip,
    ]

    /// Facts the tiles do not tell come first. "Newcomer" is given for
    /// opening a diary and says nothing.
    static let awardOrder: [AchievementID] = [
        .experimenter, .traveller, .explorer, .morningPerson, .afternoonPerson, .eveningPerson,
        .drinkLover, .streakKeeper, .bigSpender,
    ]

    /// Money goes on the card only when the person puts it there.
    static let suggestedTiles = tileOrder.filter { $0 != .lifetimeSpend && $0 != .biggestSpend }
    static let suggestedAwards = awardOrder.filter { $0 != .bigSpender }

    static func tiles(available: Set<HomeInsightKind>, stored: String?) -> ShareChoice<HomeInsightKind> {
        ShareChoice(
            available: tileOrder.filter(available.contains), suggested: suggestedTiles,
            limit: tileLimit, stored: stored
        )
    }

    static func awards(available: Set<AchievementID>, stored: String?) -> ShareChoice<AchievementID> {
        ShareChoice(
            available: awardOrder.filter(available.contains), suggested: suggestedAwards,
            limit: awardLimit, stored: stored
        )
    }
}

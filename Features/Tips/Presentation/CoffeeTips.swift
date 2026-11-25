import SwiftUI
import TipKit

/// App-wide TipKit switches (C114). Every tip carries both rules, so
/// flipping either one hides whatever popover is on screen.
enum CoffeeTipRules {
    /// Off after "Hide tips"; back on via Settings → "Show tips again".
    @Parameter static var isEnabled: Bool = true
    /// Tips explain data surfaces, so none show before the first record.
    @Parameter static var hasRecords: Bool = false
}

/// Owns the "show tips again" generation (C114).
///
/// `Tips.resetDatastore()` only works before `Tips.configure()`, i.e.
/// at launch. Instead every tip id carries a generation suffix: bumping
/// it mints never-seen tips, so they show again in the same session.
/// Screens rebuild their `TipGroup` when `generation` changes.
@MainActor
@Observable
final class TipsCenter {

    static let shared = TipsCenter()

    static let generationKey = "tips.generation"

    private(set) var generation: Int

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let setEnabled: (Bool) -> Void

    init(
        defaults: UserDefaults = .standard,
        setEnabled: @escaping (Bool) -> Void = { CoffeeTipRules.isEnabled = $0 }
    ) {
        self.defaults = defaults
        self.setEnabled = setEnabled
        self.generation = defaults.integer(forKey: Self.generationKey)
    }

    static func configure() {
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    func showAgain() {
        generation += 1
        defaults.set(generation, forKey: Self.generationKey)
        setEnabled(true)
    }

    func hideAll() {
        setEnabled(false)
    }
}

// MARK: - Tip shape

/// Shared shape of every Coffee tip: generation-scoped id, the two
/// global rules, and "Got it" / "Hide tips" actions.
protocol CoffeeTip: Tip {
    var baseID: String { get }
    var generation: Int { get }
}

extension CoffeeTip {
    var id: String { "\(baseID).\(generation)" }

    var rules: [Rule] {
        [
            #Rule(CoffeeTipRules.$isEnabled) { $0 },
            #Rule(CoffeeTipRules.$hasRecords) { $0 }
        ]
    }

    var actions: [Action] {
        [
            Action(id: CoffeeTipAction.gotIt) { Text("tips.action.gotIt") },
            Action(id: CoffeeTipAction.hideAll) { Text("tips.action.hideAll") }
        ]
    }
}

enum CoffeeTipAction {
    static let gotIt = "gotIt"
    static let hideAll = "hideAll"
}

extension View {
    /// Popover tip wired to the shared actions. `nil` shows nothing,
    /// which is how screens hold a tip back (e.g. during a celebration).
    func coffeeTip(_ tip: (any Tip)?, arrowEdge: Edge = .top) -> some View {
        popoverTip(tip, arrowEdge: arrowEdge) { action in
            switch action.id {
            case CoffeeTipAction.hideAll:
                TipsCenter.shared.hideAll()
            default:
                tip?.invalidate(reason: .actionPerformed)
            }
        }
    }
}

// MARK: - Home

struct HomeAchievementsTip: CoffeeTip {
    let baseID = "home.achievements"
    let generation: Int
    var title: Text { Text("tips.home.achievements.title") }
    var message: Text? { Text("tips.home.achievements.message") }
    var image: Image? { Image(systemName: "rosette") }
}

struct HomeInsightsTip: CoffeeTip {
    let baseID = "home.insights"
    let generation: Int
    var title: Text { Text("home.insights.sectionTitle") }
    var message: Text? { Text("tips.home.insights.message") }
    var image: Image? { Image(systemName: "square.grid.2x2") }
}

struct HomeProfileTip: CoffeeTip {
    let baseID = "home.profile"
    let generation: Int
    var title: Text { Text("tips.home.profile.title") }
    var message: Text? { Text("tips.home.profile.message") }
    var image: Image? { Image(systemName: "person.crop.circle") }
}

// MARK: - Charts

struct ChartsPeriodTip: CoffeeTip {
    let baseID = "charts.period"
    let generation: Int
    var title: Text { Text("tips.charts.period.title") }
    var message: Text? { Text("tips.charts.period.message") }
    var image: Image? { Image(systemName: "calendar") }
}

struct ChartsSwitchersTip: CoffeeTip {
    let baseID = "charts.switchers"
    let generation: Int
    var title: Text { Text("tips.charts.switchers.title") }
    var message: Text? { Text("tips.charts.switchers.message") }
    var image: Image? { Image(systemName: "chart.pie") }
}

struct ChartsGroupByTip: CoffeeTip {
    let baseID = "charts.groupBy"
    let generation: Int
    var title: Text { Text("tips.charts.groupBy.title") }
    var message: Text? { Text("tips.charts.groupBy.message") }
    var image: Image? { Image(systemName: "line.3.horizontal.decrease.circle") }
}

// MARK: - Map

struct MapStatsTip: CoffeeTip {
    let baseID = "map.stats"
    let generation: Int
    var title: Text { Text("tips.map.stats.title") }
    var message: Text? { Text("tips.map.stats.message") }
    var image: Image? { Image(systemName: "globe.europe.africa") }
}

struct MapModesTip: CoffeeTip {
    let baseID = "map.modes"
    let generation: Int
    var title: Text { Text("tips.map.modes.title") }
    var message: Text? { Text("tips.map.modes.message") }
    var image: Image? { Image(systemName: "map") }
}

struct MapAddHereTip: CoffeeTip {
    let baseID = "map.addHere"
    let generation: Int
    var title: Text { Text("tips.map.addHere.title") }
    var message: Text? { Text("tips.map.addHere.message") }
    var image: Image? { Image(systemName: "hand.tap") }
}

// MARK: - Groups

extension TipGroup {
    static func home(generation: Int) -> TipGroup {
        TipGroup(.ordered) {
            HomeAchievementsTip(generation: generation)
            HomeInsightsTip(generation: generation)
            HomeProfileTip(generation: generation)
        }
    }

    static func charts(generation: Int) -> TipGroup {
        TipGroup(.ordered) {
            ChartsPeriodTip(generation: generation)
            ChartsSwitchersTip(generation: generation)
            ChartsGroupByTip(generation: generation)
        }
    }

    static func map(generation: Int) -> TipGroup {
        TipGroup(.ordered) {
            MapStatsTip(generation: generation)
            MapModesTip(generation: generation)
            MapAddHereTip(generation: generation)
        }
    }
}

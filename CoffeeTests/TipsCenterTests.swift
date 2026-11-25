import XCTest
@testable import Coffee

@MainActor
final class TipsCenterTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "TipsCenterTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func test_freshInstall_startsAtGenerationZero() {
        XCTAssertEqual(TipsCenter(defaults: defaults, setEnabled: { _ in }).generation, 0)
    }

    func test_showAgain_bumpsAndPersistsGeneration_andEnablesTips() {
        var enabled: Bool?
        let center = TipsCenter(defaults: defaults, setEnabled: { enabled = $0 })

        center.showAgain()

        XCTAssertEqual(center.generation, 1)
        XCTAssertEqual(enabled, true)
        XCTAssertEqual(TipsCenter(defaults: defaults, setEnabled: { _ in }).generation, 1)
    }

    func test_hideAll_disablesWithoutTouchingGeneration() {
        var enabled: Bool?
        let center = TipsCenter(defaults: defaults, setEnabled: { enabled = $0 })

        center.hideAll()

        XCTAssertEqual(enabled, false)
        XCTAssertEqual(center.generation, 0)
    }

    func test_tipID_carriesGeneration() {
        XCTAssertEqual(HomeAchievementsTip(generation: 0).id, "home.achievements.0")
        XCTAssertEqual(HomeAchievementsTip(generation: 3).id, "home.achievements.3")
        XCTAssertNotEqual(MapAddHereTip(generation: 1).id, MapStatsTip(generation: 1).id)
    }
}

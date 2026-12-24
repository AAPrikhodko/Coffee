import XCTest
@testable import Coffee

final class AppUpdatePolicyTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func offer(
        installed: Int? = 3,
        _ announcement: AppUpdateAnnouncement,
        channel: AppUpdateChannel = .testFlight,
        history: AppUpdateHistory? = nil,
        language: String? = "en"
    ) -> AppUpdateOffer? {
        AppUpdatePolicy.offer(
            installedBuild: installed, announcement: announcement, channel: channel,
            history: history, languageCode: language, now: now
        )
    }

    func test_nothingAnnounced_offersNothing() {
        XCTAssertNil(offer(.init()))
    }

    func test_onlyANewerBuildIsOffered() {
        XCTAssertNil(offer(.init(testFlightBuild: 2)))
        XCTAssertNil(offer(.init(testFlightBuild: 3)))
        XCTAssertEqual(offer(.init(testFlightBuild: 4))?.build, 4)
        XCTAssertNil(offer(installed: nil, .init(testFlightBuild: 4)))
    }

    func test_eachChannelReadsItsOwnBuild() {
        let announcement = AppUpdateAnnouncement(testFlightBuild: 5, appStoreBuild: 3)
        XCTAssertEqual(offer(announcement, channel: .testFlight)?.build, 5)
        XCTAssertNil(offer(announcement, channel: .appStore))
    }

    func test_remindsOnceAfterThreeDays() {
        let announcement = AppUpdateAnnouncement(testFlightBuild: 4)
        func shown(_ times: Int, daysAgo: Double, build: Int = 4) -> AppUpdateHistory {
            .init(build: build, timesShown: times, lastShownAt: now.addingTimeInterval(-daysAgo * day))
        }
        XCTAssertNil(offer(announcement, history: shown(1, daysAgo: 2.9)))
        XCTAssertNotNil(offer(announcement, history: shown(1, daysAgo: 3)))
        XCTAssertNil(offer(announcement, history: shown(2, daysAgo: 30)))
        XCTAssertNotNil(offer(announcement, history: shown(2, daysAgo: 0, build: 3)), "a newer build starts over")
    }

    func test_required_ignoresHistory() {
        let seen = AppUpdateHistory(build: 5, timesShown: 2, lastShownAt: now)
        let found = offer(.init(testFlightBuild: 5, requiredBuild: 4), history: seen)
        XCTAssertEqual(found?.isRequired, true)
        XCTAssertEqual(offer(installed: 4, .init(testFlightBuild: 5, requiredBuild: 4))?.isRequired, false)
    }

    func test_required_neverLocksOutWithoutABuildToInstall() {
        XCTAssertNil(offer(.init(testFlightBuild: 3, requiredBuild: 40)))
        XCTAssertEqual(offer(.init(testFlightBuild: 4, requiredBuild: 40))?.isRequired, false)
        XCTAssertNil(offer(.init(testFlightBuild: 9, requiredBuild: 9), channel: .appStore))
    }

    func test_textFollowsTheLanguage() {
        let announcement = AppUpdateAnnouncement(testFlightBuild: 4, textEN: " Cards ", textRU: "Карточки")
        XCTAssertEqual(offer(announcement, language: "ru")?.text, "Карточки")
        XCTAssertEqual(offer(announcement, language: "de")?.text, "Cards")
        XCTAssertNil(offer(.init(testFlightBuild: 4, textRU: " \n"), language: "ru")?.text)
    }
}

@MainActor
final class AppUpdateCoordinatorTests: XCTestCase {

    private final class MemoryStore: AppUpdateHistoryStore, @unchecked Sendable {
        var history: AppUpdateHistory?
        func load() -> AppUpdateHistory? { history }
        func save(_ history: AppUpdateHistory) { self.history = history }
    }

    private struct SplitService: AppUpdateService {
        var old: AppUpdateAnnouncement
        var fresh: AppUpdateAnnouncement
        func cached() -> AppUpdateAnnouncement { old }
        func refresh() async -> AppUpdateAnnouncement { fresh }
    }

    private func make(_ service: any AppUpdateService, _ store: MemoryStore) -> AppUpdateCoordinator {
        AppUpdateCoordinator(service: service, store: store, channel: .testFlight, installedBuild: 3, languageCode: "en")
    }

    func test_countsOnlyWhenShown_andStaysQuietAfterLater() async {
        let store = MemoryStore()
        let sut = make(AppUpdateServiceMock(.init(testFlightBuild: 4)), store)
        await sut.check()
        XCTAssertNotNil(sut.offer)
        XCTAssertNil(store.history, "found, not shown yet")

        sut.present()
        XCTAssertTrue(sut.isPresenting)
        XCTAssertEqual(store.history?.timesShown, 1)

        await sut.check()
        XCTAssertNotNil(sut.offer, "a check must not empty the sheet on screen")
        XCTAssertEqual(store.history?.timesShown, 1)

        sut.dismiss()
        await sut.check()
        XCTAssertNil(sut.offer)
    }

    func test_requirementIsLiftedByAFreshAnswer() async {
        let locked = AppUpdateAnnouncement(testFlightBuild: 4, requiredBuild: 4)
        let sut = make(AppUpdateServiceMock(locked), MemoryStore())
        await sut.check()
        XCTAssertNotNil(sut.requiredOffer)
        XCTAssertNil(sut.offer)

        let lifted = make(SplitService(old: locked, fresh: .init()), MemoryStore())
        await lifted.check()
        XCTAssertNil(lifted.requiredOffer)
        XCTAssertNil(lifted.offer)
    }

    func test_historySurvivesARelaunch() throws {
        let name = "AppUpdateTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let history = AppUpdateHistory(build: 4, timesShown: 1, lastShownAt: Date(timeIntervalSince1970: 1_800_000_000))
        UserDefaultsAppUpdateHistoryStore(defaults: defaults).save(history)
        XCTAssertEqual(UserDefaultsAppUpdateHistoryStore(defaults: defaults).load(), history)
    }
}

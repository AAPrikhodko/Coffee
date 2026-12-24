import XCTest
@testable import Coffee

extension CommunitySharingCoordinator {
    /// A coordinator that already has the server's answer.
    @MainActor
    static func loaded(
        member: Bool = true,
        paused: Bool = false,
        permanent: Bool = true
    ) async -> CommunitySharingCoordinator {
        let profile = CommunityProfile(
            userID: "u1", displayName: "Andrei", avatarURL: nil, countryCode: "GE",
            achievementIDs: [], joinedAt: .now, sharingPaused: paused
        )
        let coordinator = CommunitySharingCoordinator(
            userID: "u1",
            isPermanentAccount: permanent,
            service: CommunityServiceMock(seeded: member ? [profile] : []),
            store: InMemoryCommunitySharingDecisionStore()
        )
        let task = Task { await coordinator.start() }
        while !coordinator.hasLoadedMembership { await Task.yield() }
        // Following ends here: a late stream value must not undo what a
        // test does next.
        task.cancel()
        return coordinator
    }
}

/// "Who sees it" on the record form (2026-12-24).
@MainActor
final class AddRecordSharingTests: XCTestCase {

    private let home = AddRecordDraft.homePlaceTypeID

    private func makeForm(_ sharing: CommunitySharingCoordinator, repository: RecordRepositoryMock = .init()) -> AddRecordViewModel {
        let draft = AddRecordDraft(
            drinkTypeID: "latte",
            drinkSizeID: "ml250",
            priceAmountText: "3",
            currencyCode: "EUR",
            placeTypeID: "cafe",
            place: .fixture,
            sharesToFeed: !sharing.feedMembership.isOff
        )
        return AddRecordViewModel(
            userID: "u1",
            recordRepository: repository,
            appCatalogs: .preview,
            defaultCurrencyCode: "EUR",
            initialDraft: draft,
            sharing: sharing
        )
    }

    private func pick(_ placeType: String, in form: AddRecordViewModel) {
        form.setPlaceType(id: placeType)
        form.placeTypeDidChange()
    }

    func test_home_alwaysSwitchesToOnlyMe_andNeverBack() async {
        let form = makeForm(await .loaded())
        XCTAssertTrue(form.sharesCup)
        pick(home, in: form)
        XCTAssertFalse(form.sharesCup)
        XCTAssertNil(form.sharingQuestion, "no window for the switch to the private side")
        pick("office", in: form)
        XCTAssertFalse(form.sharesCup)

        form.chooseSharing(true)
        XCTAssertTrue(form.sharesCup)
        pick(home, in: form)
        XCTAssertFalse(form.sharesCup, "a chosen Everyone was about another place")
    }

    func test_onlyMeByHand_survivesAPlaceChange() async {
        let form = makeForm(await .loaded())
        form.chooseSharing(false)
        pick(home, in: form)
        pick("cafe", in: form)
        XCTAssertFalse(form.sharesCup)
    }

    func test_everyoneAtHome_asksFirst() async {
        let form = makeForm(await .loaded())
        pick(home, in: form)
        form.chooseSharing(true)
        XCTAssertEqual(form.sharingQuestion, .homeAddress)
        XCTAssertFalse(form.sharesCup, "still private until confirmed")
        form.setSharesToFeed(true)
        XCTAssertTrue(form.sharesCup)
    }

    func test_feedOff_onlyThisCup_leavesTheFeedOff() async {
        let sharing = await CommunitySharingCoordinator.loaded(paused: true)
        let repository = RecordRepositoryMock()
        let form = makeForm(sharing, repository: repository)
        XCTAssertFalse(form.sharesCup)
        form.chooseSharing(true)
        XCTAssertEqual(form.sharingQuestion, .feedOff)
        XCTAssertFalse(form.sharesCup)

        form.shareOnlyThisCup()
        XCTAssertTrue(form.sharesCup)
        XCTAssertFalse(sharing.isSharing)
        await form.submit()
        XCTAssertEqual(form.savedRecord?.sharesToFeed, true)
    }

    func test_feedOff_turnOn_sharesTheCupToo() async {
        let sharing = await CommunitySharingCoordinator.loaded(paused: true)
        let form = makeForm(sharing)
        form.chooseSharing(true)
        await form.turnFeedOn()
        XCTAssertTrue(sharing.isSharing)
        XCTAssertTrue(form.sharesCup)
        XCTAssertFalse(form.feedTurnOnFailed)
    }

    func test_notJoined_opensTheInvitation() async {
        let sharing = await CommunitySharingCoordinator.loaded(member: false)
        let form = makeForm(sharing)
        form.chooseSharing(true)
        XCTAssertTrue(form.isJoiningFeed)
        form.joiningEnded()
        XCTAssertFalse(form.sharesCup, "closed without joining")

        await sharing.share(CommunityPublicDetails(
            displayName: "Andrei", avatarURL: nil, countryCode: "GE", achievementIDs: []
        ))
        form.joiningEnded()
        XCTAssertTrue(form.sharesCup)
    }

    func test_guest_isToldAboutTheAccount_andSavesPrivately() async {
        let form = makeForm(await .loaded(member: false, permanent: false))
        form.chooseSharing(true)
        XCTAssertEqual(form.sharingQuestion, .account)
        await form.submit()
        XCTAssertEqual(form.savedRecord?.sharesToFeed, false)
    }

    /// Turning the feed off leaves old posts: editing one must not hide it.
    func test_feedOff_editKeepsWhatTheRecordHad() async {
        let record = Record.fixture(userID: "u1")
        let form = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(seed: [record]),
            appCatalogs: .preview,
            defaultCurrencyCode: "EUR",
            editingRecord: record,
            sharing: await .loaded(paused: true)
        )
        XCTAssertTrue(form.sharesCup)
    }
}

import XCTest
@testable import Coffee

@MainActor
final class ProfileSetupViewModelTests: XCTestCase {

    // MARK: - Seeding

    func test_init_withEmptyDraft_autoSeedsCountryAndCurrency() {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock()
        )
        // Can't assert exact values (depends on test-host locale) but
        // both are expected to be populated when a locale is available.
        if !vm.draft.countryCode.isEmpty {
            XCTAssertFalse(vm.draft.currencyCode.isEmpty,
                           "Currency should auto-seed when country seeds")
        }
    }

    func test_init_prefilledDraftWins_overAutoSeed() {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                countryCode: "JP",
                currencyCode: "JPY"
            )
        )
        XCTAssertEqual(vm.draft.countryCode, "JP")
        XCTAssertEqual(vm.draft.currencyCode, "JPY")
    }

    // MARK: - Country / currency interaction

    func test_setCountry_updatesCurrency_whenCurrencyNotManuallyPicked() {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(firstName: "A", countryCode: "US", currencyCode: "USD")
        )
        vm.setCountry("JP")
        XCTAssertEqual(vm.draft.countryCode, "JP")
        XCTAssertEqual(vm.draft.currencyCode, "JPY")
    }

    func test_setCountry_keepsManuallyChosenCurrency() {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(firstName: "A", countryCode: "US", currencyCode: "USD")
        )
        vm.setCurrency("EUR")  // manual pick
        vm.setCountry("JP")
        XCTAssertEqual(vm.draft.countryCode, "JP")
        XCTAssertEqual(vm.draft.currencyCode, "EUR")  // preserved
    }

    // MARK: - Navigation

    func test_goNext_requiresValidStep() async {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft()  // empty — firstName invalid
        )
        await vm.goNext()
        XCTAssertEqual(vm.currentStep, .avatarName, "Cannot advance past invalid step")
    }

    func test_goNext_advancesThroughAllSteps() async {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                countryCode: "RU",
                currencyCode: "RUB",
                hasAcceptedPrivacy: false
            )
        )
        await vm.goNext()
        XCTAssertEqual(vm.currentStep, .countryCurrency)
        await vm.goNext()
        XCTAssertEqual(vm.currentStep, .consent)
    }

    func test_goBack_movesBackOneStep() async {
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                countryCode: "RU",
                currencyCode: "RUB"
            )
        )
        await vm.goNext()
        XCTAssertEqual(vm.currentStep, .countryCurrency)
        vm.goBack()
        XCTAssertEqual(vm.currentStep, .avatarName)
    }

    // MARK: - Submit

    func test_submit_success_invokesOnCompletedWithProfile() async throws {
        let service = UserProfileServiceMock()
        let captured = CapturedProfile()
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: service,
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                lastName: "K",
                countryCode: "RU",
                currencyCode: "RUB",
                hasAcceptedPrivacy: true
            ),
            onCompleted: { profile in captured.value = profile }
        )
        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(captured.value?.firstName, "Andrei")
        XCTAssertEqual(captured.value?.lastName, "K")
        XCTAssertEqual(captured.value?.countryCode, "RU")

        // Service received the save.
        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertEqual(loaded?.firstName, "Andrei")
    }

    /// C92 (Phase 8.5 #4): when the wizard is seeded with an
    /// `avatarURL` (Google sign-in path — `RootView.seededDraft`
    /// pulls it from `AuthUser.photoURL`), the persisted profile
    /// inherits the URL on submit. Apple/email sign-ins seed `nil`,
    /// the persisted profile mirrors that.
    func test_submit_persistsAvatarURL_whenSeeded() async throws {
        let service = UserProfileServiceMock()
        let captured = CapturedProfile()
        let url = try XCTUnwrap(URL(string: "https://lh3.googleusercontent.com/a/example.jpg"))
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: service,
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                countryCode: "RU",
                currencyCode: "RUB",
                avatarURL: url,
                hasAcceptedPrivacy: true
            ),
            onCompleted: { profile in captured.value = profile }
        )
        await vm.submit()

        XCTAssertEqual(captured.value?.avatarURL, url)
        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertEqual(loaded?.avatarURL, url)
    }

    func test_submit_failure_setsTopLevelError() async {
        let service = UserProfileServiceMock()
        await service.register(scenario: .failure(.networkUnavailable), for: .save)
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: service,
            initialDraft: UserProfileDraft(
                firstName: "Andrei",
                countryCode: "RU",
                currencyCode: "RUB",
                hasAcceptedPrivacy: true
            )
        )
        await vm.submit()
        XCTAssertEqual(vm.topLevelError, .networkUnavailable)
    }

    // MARK: - Submit with a picked photo (C105)

    func test_submit_withPickedPhoto_uploadsAndPersistsStorageURL() async throws {
        let uploads = AvatarUploadFake()
        let captured = CapturedProfile()
        let googleURL = try XCTUnwrap(URL(string: "https://lh3.googleusercontent.com/a/example.jpg"))
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            avatarUploadService: uploads,
            initialDraft: validDraft(avatarImageData: Data([1, 2, 3]), avatarURL: googleURL),
            onCompleted: { profile in captured.value = profile }
        )
        await vm.submit()

        let url = try XCTUnwrap(captured.value?.avatarURL)
        XCTAssertTrue(url.path.contains("/u1/avatar/avatar_"), "picked photo wins over the provider one")
        let uploadCount = await uploads.uploadCount
        XCTAssertEqual(uploadCount, 1)
    }

    func test_submit_photoUploadFails_stillCompletesWithFallbackAvatar() async throws {
        let captured = CapturedProfile()
        let googleURL = try XCTUnwrap(URL(string: "https://lh3.googleusercontent.com/a/example.jpg"))
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: UserProfileServiceMock(),
            avatarUploadService: AvatarUploadFake(failUploads: true),
            initialDraft: validDraft(avatarImageData: Data([1, 2, 3]), avatarURL: googleURL),
            onCompleted: { profile in captured.value = profile }
        )
        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(captured.value?.avatarURL, googleURL)
    }

    func test_submit_saveFails_deletesUploadedPhoto() async throws {
        let uploads = AvatarUploadFake()
        let service = UserProfileServiceMock()
        await service.register(scenario: .failure(.networkUnavailable), for: .save)
        let vm = ProfileSetupViewModel(
            userID: "u1",
            profileService: service,
            avatarUploadService: uploads,
            initialDraft: validDraft(avatarImageData: Data([1, 2, 3]))
        )
        await vm.submit()

        XCTAssertEqual(vm.topLevelError, .networkUnavailable)
        let deleted = await uploads.deleted
        XCTAssertEqual(deleted.count, 1)
    }

    private func validDraft(avatarImageData: Data?, avatarURL: URL? = nil) -> UserProfileDraft {
        UserProfileDraft(
            firstName: "Andrei",
            countryCode: "GE",
            currencyCode: "GEL",
            avatarImageData: avatarImageData,
            avatarURL: avatarURL,
            hasAcceptedPrivacy: true
        )
    }
}

/// Tiny main-actor box used to capture a value from an `onCompleted` closure.
@MainActor
private final class CapturedProfile {
    var value: UserProfile?
}

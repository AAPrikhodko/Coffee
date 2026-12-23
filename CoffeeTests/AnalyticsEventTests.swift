import XCTest
@testable import Coffee

// MARK: - Event payloads

final class AnalyticsEventTests: XCTestCase {

    private func record(
        drink: String = "americano",
        size: String = "ml250",
        placeType: String = "cafe",
        amount: Decimal = 3,
        countryCode: String? = "GE",
        rating: Int? = 4,
        photos: [String] = []
    ) -> Record {
        Record.fixture(
            drinkTypeID: drink,
            drinkSizeID: size,
            price: Money(amount: amount, currencyCode: "GEL"),
            place: Location.Place(
                name: "Secret café",
                coordinates: .init(latitude: 41.7, longitude: 44.8),
                address: "1 Private St",
                countryCode: countryCode,
                placeTypeID: placeType
            ),
            rating: rating,
            photoURLs: photos
        )
    }

    func test_recordInfo_keepsCatalogIDsAndCollapsesCustomOnes() {
        let builtIn = AnalyticsEvent.RecordInfo(record: record(), catalogs: .preview)
        XCTAssertEqual(builtIn.drinkTypeID, "americano")
        XCTAssertEqual(builtIn.drinkSizeID, "ml250")
        XCTAssertEqual(builtIn.placeTypeID, "cafe")

        let custom = AnalyticsEvent.RecordInfo(
            record: record(drink: UUID().uuidString, size: UUID().uuidString, placeType: UUID().uuidString),
            catalogs: .preview
        )
        XCTAssertEqual(custom.drinkTypeID, "custom")
        XCTAssertEqual(custom.drinkSizeID, "custom")
        XCTAssertEqual(custom.placeTypeID, "custom")
    }

    func test_recordAdded_parameters() {
        let info = AnalyticsEvent.RecordInfo(
            record: record(amount: 0, photos: ["a", "b"]),
            catalogs: .preview
        )
        let event = AnalyticsEvent.recordAdded(info, source: .map, totalRecords: 12)

        XCTAssertEqual(event.name, "record_added")
        XCTAssertEqual(event.parameters, [
            "drink": .string("americano"),
            "size": .string("ml250"),
            "place_type": .string("cafe"),
            "currency": .string("GEL"),
            "country": .string("GE"),
            "is_free": .int(1),
            "photo_count": .int(2),
            "rating": .int(4),
            "source": .string("map"),
            "total_records": .int(12),
        ])
    }

    func test_recordAdded_neverCarriesPlaceNameOrAddress() {
        let info = AnalyticsEvent.RecordInfo(record: record(), catalogs: .preview)
        let values = AnalyticsEvent.recordAdded(info, source: .home, totalRecords: nil)
            .parameters.values.map { "\($0)" }
        XCTAssertFalse(values.contains { $0.contains("Secret") || $0.contains("Private") })
    }

    func test_recordAdded_omitsOptionalParameters() {
        let info = AnalyticsEvent.RecordInfo(
            record: record(countryCode: nil, rating: nil),
            catalogs: .preview
        )
        let params = AnalyticsEvent.recordAdded(info, source: .calendar, totalRecords: nil).parameters
        XCTAssertNil(params["country"])
        XCTAssertNil(params["rating"])
        XCTAssertNil(params["total_records"])
    }

    func test_authEvents_useGA4RecommendedNames() {
        XCTAssertEqual(AnalyticsEvent.signUp(method: .apple).name, "sign_up")
        XCTAssertEqual(AnalyticsEvent.login(method: .email).name, "login")
        XCTAssertEqual(AnalyticsEvent.login(method: .google).parameters, ["method": .string("google")])
    }

    /// C146: community events carry no content.
    func test_communityEvents() {
        XCTAssertEqual(AnalyticsEvent.communityJoined.name, "community_joined")
        XCTAssertEqual(AnalyticsEvent.cheersGiven.name, "cheers_given")
        let shared = AnalyticsEvent.postShared(photoCount: 1, countryCode: "GE")
        XCTAssertEqual(shared.name, "post_shared")
        XCTAssertEqual(shared.parameters, ["photo_count": .int(1), "country": .string("GE")])
        let card = AnalyticsEvent.cardShared(.map)
        XCTAssertEqual(card.name, "card_shared")
        XCTAssertEqual(card.parameters, ["card": .string("map")])
        XCTAssertEqual(AnalyticsEvent.cardShared(.cup).parameters, ["card": .string("cup")])
        XCTAssertEqual(AnalyticsEvent.cardShared(.portrait).parameters, ["card": .string("portrait")])
        let reported = AnalyticsEvent.postReported(target: "post", reason: "spam")
        XCTAssertEqual(reported.name, "post_reported")
        XCTAssertEqual(reported.parameters, ["target": .string("post"), "reason": .string("spam")])
    }

    func test_stringValuesAreTruncatedTo100Characters() {
        let long = String(repeating: "x", count: 150)
        XCTAssertEqual((AnalyticsValue.string(long).rawValue as? String)?.count, 100)
    }

    func test_recordsBucket() {
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 0), "0")
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 1), "1-9")
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 9), "1-9")
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 10), "10-49")
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 199), "50-199")
        XCTAssertEqual(AnalyticsUserProperty.recordsBucket(for: 200), "200+")
    }
}

// MARK: - Auth decorator

final class AnalyticsTrackingAuthServiceTests: XCTestCase {

    private let appleCredential = ExternalCredential.apple(idToken: "t", rawNonce: "n", fullName: nil)

    func test_emailSignInAndSignUp() async throws {
        let analytics = AnalyticsServiceMock()
        let sut = AnalyticsTrackingAuthService(base: AuthServiceMock(), analytics: analytics)

        _ = try await sut.signUpWithEmail("a@b.co", password: "secret123")
        _ = try await sut.signInWithEmail("a@b.co", password: "secret123")

        XCTAssertEqual(analytics.events, [.signUp(method: .email), .login(method: .email)])
    }

    func test_guestSignInIsASignUp() async throws {
        let analytics = AnalyticsServiceMock()
        let sut = AnalyticsTrackingAuthService(base: AuthServiceMock(), analytics: analytics)

        _ = try await sut.signInAnonymously()

        XCTAssertEqual(analytics.events, [.signUp(method: .guest)])
    }

    func test_externalSignInOnFreshAccountIsASignUp() async throws {
        let analytics = AnalyticsServiceMock()
        let sut = AnalyticsTrackingAuthService(base: AuthServiceMock(), analytics: analytics)

        _ = try await sut.signIn(with: appleCredential)

        XCTAssertEqual(analytics.events, [.signUp(method: .apple)])
    }

    func test_isNewAccount_comparesCreationWithLastSignIn() {
        let created = Date(timeIntervalSince1970: 1_000_000)
        let fresh = AuthUser(id: "u", createdAt: created, lastSignInAt: created.addingTimeInterval(5))
        let returning = AuthUser(id: "u", createdAt: created, lastSignInAt: created.addingTimeInterval(86_400))
        XCTAssertTrue(AnalyticsTrackingAuthService.isNewAccount(fresh))
        XCTAssertFalse(AnalyticsTrackingAuthService.isNewAccount(returning))
    }

    func test_linkingIsAGuestUpgrade() async throws {
        let analytics = AnalyticsServiceMock()
        let guest = AuthUser(id: "g", isAnonymous: true, providers: [.anonymous])
        let sut = AnalyticsTrackingAuthService(base: AuthServiceMock(initialUser: guest), analytics: analytics)

        _ = try await sut.link(with: appleCredential)

        XCTAssertEqual(analytics.events, [.guestUpgraded(method: .apple)])
    }

    func test_failureLogsNothing() async {
        let analytics = AnalyticsServiceMock()
        let base = AuthServiceMock(overrides: [.signInEmail: .failure(.wrongPassword)])
        let sut = AnalyticsTrackingAuthService(base: base, analytics: analytics)

        _ = try? await sut.signInWithEmail("a@b.co", password: "nope")

        XCTAssertTrue(analytics.events.isEmpty)
    }
}

// MARK: - Identity sync

final class AnalyticsIdentitySyncTests: XCTestCase {

    func test_signedInGuest() {
        let analytics = AnalyticsServiceMock()
        AnalyticsIdentitySync.apply(
            .signedIn(AuthUser(id: "uid1", isAnonymous: true, providers: [.anonymous])),
            to: analytics
        )
        XCTAssertEqual(analytics.userIDs, ["uid1"])
        XCTAssertEqual(analytics.userProperty(.isGuest), .some("true"))
        XCTAssertEqual(analytics.userProperty(.loginMethod), .some("guest"))
    }

    func test_linkedGuestReportsRealProvider() {
        let user = AuthUser(id: "uid1", providers: [.anonymous, .google])
        XCTAssertEqual(AnalyticsIdentitySync.loginMethod(for: user), .google)
    }

    func test_signOutClearsIdentity() {
        let analytics = AnalyticsServiceMock()
        AnalyticsIdentitySync.apply(.signedIn(AuthUser(id: "uid1", providers: [.email])), to: analytics)
        AnalyticsIdentitySync.apply(.signedOut, to: analytics)

        XCTAssertEqual(analytics.userIDs, ["uid1", nil])
        XCTAssertEqual(analytics.userProperty(.isGuest), .some(nil))
        XCTAssertEqual(analytics.userProperty(.loginMethod), .some(nil))
    }

    func test_initializingChangesNothing() {
        let analytics = AnalyticsServiceMock()
        AnalyticsIdentitySync.apply(.initializing, to: analytics)
        XCTAssertTrue(analytics.userIDs.isEmpty)
    }
}

// MARK: - View model wiring

@MainActor
final class AnalyticsViewModelWiringTests: XCTestCase {

    private static let now = Date(timeIntervalSince1970: 1_777_550_400)
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    private func fill(_ vm: AddRecordViewModel) {
        vm.setDrinkType(id: "americano")
        vm.setDrinkSize(id: "ml250")
        vm.setPlaceType(id: "cafe")
        vm.draft.priceAmountText = "3.50"
        vm.draft.date = Self.now.addingTimeInterval(-3600)
        vm.setPlace(.fixture)
    }

    func test_addRecordSubmit_logsRecordAddedWithSourceAndTotal() async {
        let analytics = AnalyticsServiceMock()
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(clock: { Self.now }),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now },
            analytics: analytics,
            analyticsSource: .calendar,
            recordCountBeforeSave: 4
        )
        fill(vm)

        await vm.submit()

        guard case let .recordAdded(info, source, total)? = analytics.events.first else {
            return XCTFail("Expected record_added, got \(analytics.events)")
        }
        XCTAssertEqual(analytics.events.count, 1)
        XCTAssertEqual(info.drinkTypeID, "americano")
        XCTAssertEqual(source, .calendar)
        XCTAssertEqual(total, 5)
    }

    func test_addRecordSubmit_whenEditing_logsRecordEdited() async {
        let analytics = AnalyticsServiceMock()
        let existing = Record.fixture(
            userID: "u1",
            date: Self.now.addingTimeInterval(-7200),
            place: .fixture
        )
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(seed: [existing], clock: { Self.now }),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            editingRecord: existing,
            clock: { Self.now },
            analytics: analytics
        )
        vm.draft.rating = 5

        await vm.submit()

        XCTAssertNil(vm.topLevelError)
        XCTAssertEqual(analytics.events, [.recordEdited])
    }

    func test_addRecordSubmit_failureLogsNothing() async {
        let analytics = AnalyticsServiceMock()
        let vm = AddRecordViewModel(
            userID: "u1",
            recordRepository: RecordRepositoryMock(clock: { Self.now }),
            appCatalogs: .preview,
            defaultCurrencyCode: "USD",
            clock: { Self.now },
            analytics: analytics
        )

        await vm.submit()  // empty draft → validation error

        XCTAssertTrue(analytics.events.isEmpty)
    }

    private func makeHome(
        profile: UserProfile,
        records: [Record],
        analytics: AnalyticsService
    ) -> HomeViewModel {
        HomeViewModel(
            userID: "u1",
            profile: profile,
            recordRepository: RecordRepositoryMock(seed: records, clock: { Self.now }),
            fxService: FXServiceMock(snapshots: ["2026-04-26": .fixture()]),
            appCatalogs: .preview,
            baseCurrencyCode: "EUR",
            clock: { Self.now },
            calendar: Self.calendar,
            analytics: analytics
        )
    }

    private func profile(createdAt: Date) -> UserProfile {
        UserProfile(
            userID: "u1",
            firstName: "Test", lastName: nil,
            countryCode: "ge", baseCurrencyCode: "EUR",
            avatarURL: nil,
            privacyAcceptedAt: createdAt,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }

    private func waitUntil(timeout: TimeInterval = 1, _ predicate: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate(), Date() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    func test_home_brandNewUserLogsNewcomerUnlockAndUserProperties() async {
        let analytics = AnalyticsServiceMock()
        let vm = makeHome(profile: profile(createdAt: Self.now), records: [], analytics: analytics)
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { !vm.celebrationQueue.isEmpty }

        XCTAssertEqual(analytics.events, [.achievementUnlocked(id: "newcomer")])
        XCTAssertEqual(analytics.userProperty(.recordsBucket), .some("0"))
        XCTAssertEqual(analytics.userProperty(.baseCurrency), .some("EUR"))
        XCTAssertEqual(analytics.userProperty(.homeCountry), .some("GE"))
    }

    func test_home_crossDeviceReplayLogsNoUnlocks() async {
        let analytics = AnalyticsServiceMock()
        let records = ["americano", "espresso", "cappuccino", "latte", "mocha", "flatWhite", "cortado", "macchiato"].enumerated().map { idx, drink in
            Record.fixture(
                userID: "u1",
                drinkTypeID: drink,
                price: Money(amount: Decimal(idx + 1), currencyCode: "EUR"),
                date: Self.now.addingTimeInterval(-Double(idx) * 3600)
            )
        }
        let vm = makeHome(profile: profile(createdAt: Self.now), records: records, analytics: analytics)
        let task = Task { await vm.start() }
        defer { task.cancel() }
        await waitUntil { vm.isLoading == false && vm.achievements.count >= 2 }

        XCTAssertFalse(analytics.events.contains { if case .achievementUnlocked = $0 { return true } else { return false } })
        XCTAssertEqual(analytics.userProperty(.recordsBucket), .some("1-9"))
    }
}

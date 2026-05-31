import XCTest
@testable import Coffee

final class UserProfileDraftTests: XCTestCase {

    // MARK: - invalidFields

    func test_emptyDraft_hasAllFieldsInvalid() {
        let draft = UserProfileDraft()
        XCTAssertEqual(draft.invalidFields, [.firstName, .country, .currency, .privacy])
        XCTAssertFalse(draft.isValid)
    }

    func test_whitespaceOnlyFirstName_isInvalid() {
        var draft = UserProfileDraft(firstName: "   ", countryCode: "RU", currencyCode: "RUB", hasAcceptedPrivacy: true)
        XCTAssertTrue(draft.invalidFields.contains(.firstName))
        draft.firstName = "Andrei"
        XCTAssertFalse(draft.invalidFields.contains(.firstName))
    }

    func test_fullyFilledDraft_isValid() {
        let draft = UserProfileDraft(
            firstName: "Andrei",
            lastName: "K",
            countryCode: "RU",
            currencyCode: "RUB",
            avatarImageData: nil,
            hasAcceptedPrivacy: true
        )
        XCTAssertTrue(draft.isValid)
        XCTAssertTrue(draft.invalidFields.isEmpty)
    }

    // MARK: - build

    func test_build_returnsNilForInvalidDraft() {
        let draft = UserProfileDraft(firstName: "A", countryCode: "", currencyCode: "", hasAcceptedPrivacy: false)
        XCTAssertNil(draft.build(userID: "u1"))
    }

    func test_build_trimsNamesAndUsesNowTimestamps() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let draft = UserProfileDraft(
            firstName: "  Andrei  ",
            lastName: "  K  ",
            countryCode: "RU",
            currencyCode: "RUB",
            hasAcceptedPrivacy: true
        )

        let profile = draft.build(userID: "uid", now: date)
        XCTAssertNotNil(profile)
        XCTAssertEqual(profile?.firstName, "Andrei")
        XCTAssertEqual(profile?.lastName, "K")
        XCTAssertEqual(profile?.countryCode, "RU")
        XCTAssertEqual(profile?.baseCurrencyCode, "RUB")
        XCTAssertEqual(profile?.createdAt, date)
        XCTAssertEqual(profile?.updatedAt, date)
        XCTAssertEqual(profile?.privacyAcceptedAt, date)
    }

    func test_build_emptyLastName_becomesNil() {
        let draft = UserProfileDraft(
            firstName: "Andrei",
            lastName: "   ",
            countryCode: "RU",
            currencyCode: "RUB",
            hasAcceptedPrivacy: true
        )
        let profile = draft.build(userID: "uid")
        XCTAssertNil(profile?.lastName)
    }

    // MARK: - C92: avatarURL passthrough (Phase 8.5 #4)

    /// Google sign-ins always publish a profile photo URL via
    /// `User.photoURL`. C92 wires it through the draft so the
    /// persisted `UserProfile.avatarURL` inherits the provider photo
    /// on first save — locking the avatar behind Storage upgrade
    /// would otherwise leave Google users with empty initials when
    /// their provider already gave us a perfectly good photo URL.
    func test_build_threadsAvatarURLFromDraft() throws {
        let url = try XCTUnwrap(URL(string: "https://lh3.googleusercontent.com/a/example.jpg"))
        let draft = UserProfileDraft(
            firstName: "Andrei",
            lastName: "K",
            countryCode: "RU",
            currencyCode: "RUB",
            avatarURL: url,
            hasAcceptedPrivacy: true
        )

        let profile = draft.build(userID: "uid")
        XCTAssertEqual(profile?.avatarURL, url)
    }

    /// Apple and email sign-ins don't publish a `photoURL`; the
    /// draft carries `nil` and the persisted profile mirrors that —
    /// no spurious URL pollution, the existing initials fallback
    /// kicks in.
    func test_build_avatarURLNil_whenDraftHasNone() {
        let draft = UserProfileDraft(
            firstName: "Andrei",
            lastName: "K",
            countryCode: "RU",
            currencyCode: "RUB",
            hasAcceptedPrivacy: true
        )

        let profile = draft.build(userID: "uid")
        XCTAssertNil(profile?.avatarURL)
    }

    // MARK: - UserProfile derived

    func test_displayName_combinesFirstAndLast() {
        let profile = UserProfile(
            userID: "u", firstName: "Andrei", lastName: "K",
            countryCode: "RU", baseCurrencyCode: "RUB",
            avatarURL: nil, privacyAcceptedAt: .now,
            createdAt: .now, updatedAt: .now
        )
        XCTAssertEqual(profile.displayName, "Andrei K")
    }

    func test_displayName_firstOnlyWhenLastMissing() {
        let profile = UserProfile(
            userID: "u", firstName: "Andrei", lastName: nil,
            countryCode: "RU", baseCurrencyCode: "RUB",
            avatarURL: nil, privacyAcceptedAt: .now,
            createdAt: .now, updatedAt: .now
        )
        XCTAssertEqual(profile.displayName, "Andrei")
    }

    func test_initials_uppercasedFromBothNames() {
        let p1 = UserProfile(
            userID: "u", firstName: "andrei", lastName: "krylov",
            countryCode: "RU", baseCurrencyCode: "RUB",
            avatarURL: nil, privacyAcceptedAt: .now,
            createdAt: .now, updatedAt: .now
        )
        XCTAssertEqual(p1.initials, "AK")

        let p2 = UserProfile(
            userID: "u", firstName: "andrei", lastName: nil,
            countryCode: "RU", baseCurrencyCode: "RUB",
            avatarURL: nil, privacyAcceptedAt: .now,
            createdAt: .now, updatedAt: .now
        )
        XCTAssertEqual(p2.initials, "A")
    }
}

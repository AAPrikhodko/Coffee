import XCTest
@testable import Coffee

final class GuestUpgradeNameTests: XCTestCase {

    // MARK: - Helpers

    private func profile(
        firstName: String,
        lastName: String? = nil
    ) -> UserProfile {
        UserProfile(
            userID: "u1",
            firstName: firstName,
            lastName: lastName,
            countryCode: "KG",
            baseCurrencyCode: "KGS",
            avatarURL: nil,
            privacyAcceptedAt: .now,
            createdAt: .now,
            updatedAt: .now
        )
    }

    private func linked(displayName: String?) -> AuthUser {
        AuthUser(
            id: "u1",
            displayName: displayName,
            isAnonymous: false,
            providers: [.apple]
        )
    }

    // MARK: - Adopt

    func test_adoptsProviderNameOverThePlaceholder() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: UserProfile.guestPlaceholderName),
            linkedUser: linked(displayName: "Andrei Prikhodko")
        )
        XCTAssertEqual(outcome, .adopt(firstName: "Andrei", lastName: "Prikhodko"))
    }

    /// Single-word display names are common with Google accounts that
    /// never had a surname filled in.
    func test_singleWordDisplayNameLeavesLastNameEmpty() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: UserProfile.guestPlaceholderName),
            linkedUser: linked(displayName: "Andrei")
        )
        XCTAssertEqual(outcome, .adopt(firstName: "Andrei", lastName: nil))
    }

    /// Everything after the first space is the surname, so compound names
    /// survive instead of being truncated at the second word.
    func test_compoundSurnameIsKeptWhole() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: UserProfile.guestPlaceholderName),
            linkedUser: linked(displayName: "Ana Maria de Souza")
        )
        XCTAssertEqual(outcome, .adopt(firstName: "Ana", lastName: "Maria de Souza"))
    }

    func test_adoptsWhenProfileNameIsBlank() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: "   "),
            linkedUser: linked(displayName: "Andrei")
        )
        XCTAssertEqual(outcome, .adopt(firstName: "Andrei", lastName: nil))
    }

    /// A guest who typed the word "guest" themselves is indistinguishable
    /// from the auto-seeded placeholder, and adopting a real provider name
    /// over it loses nothing.
    func test_placeholderMatchIsCaseInsensitive() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: "guest"),
            linkedUser: linked(displayName: "Andrei")
        )
        XCTAssertEqual(outcome, .adopt(firstName: "Andrei", lastName: nil))
    }

    // MARK: - Keep

    func test_neverOverwritesAUserChosenName() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: "Андрей"),
            linkedUser: linked(displayName: "Andrei Prikhodko")
        )
        XCTAssertEqual(outcome, .keep)
    }

    /// A surname on its own is enough evidence that the user has been in
    /// the identity fields, even if the first name still reads "Guest".
    func test_placeholderFirstNameWithASurnameCountsAsUserChosen() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(
                firstName: UserProfile.guestPlaceholderName,
                lastName: "Prikhodko"
            ),
            linkedUser: linked(displayName: "Andrei Prikhodko")
        )
        XCTAssertEqual(outcome, .keep)
    }

    // MARK: - Ask

    func test_asksWhenProviderGivesNoName() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: UserProfile.guestPlaceholderName),
            linkedUser: linked(displayName: nil)
        )
        XCTAssertEqual(outcome, .ask)
    }

    func test_asksWhenProviderNameIsOnlyWhitespace() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: UserProfile.guestPlaceholderName),
            linkedUser: linked(displayName: "  \n ")
        )
        XCTAssertEqual(outcome, .ask)
    }

    /// A named profile short-circuits before the display name is even
    /// looked at — "keep" wins over "ask".
    func test_namedProfileWithoutProviderNameStillKeeps() {
        let outcome = GuestUpgradeName.resolve(
            profile: profile(firstName: "Andrei"),
            linkedUser: linked(displayName: nil)
        )
        XCTAssertEqual(outcome, .keep)
    }

    // MARK: - Placeholder constant

    /// The seeded guest profile has to keep matching the sentinel, or the
    /// adopt branch silently stops firing.
    func test_seededGuestProfileMatchesThePlaceholder() {
        let seeded = UserProfile.anonymousDefault(userID: "u1", countryCode: "KG")
        XCTAssertTrue(GuestUpgradeName.isPlaceholder(seeded))
    }
}

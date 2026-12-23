import XCTest
import FirebaseFirestore
@testable import Coffee

// MARK: - Encode

final class UserProfileFirestoreMapperEncodeTests: XCTestCase {

    private let mapper = UserProfileFirestoreMapper()

    private func profile(
        userID: String = "user-1",
        firstName: String = "Andrei",
        lastName: String? = "Volkov",
        countryCode: String = "RU",
        baseCurrencyCode: String = "RUB",
        avatarURL: URL? = URL(string: "https://example.com/a.jpg"),
        privacyAcceptedAt: Date = Date(timeIntervalSince1970: 700_000_000),
        createdAt: Date = Date(timeIntervalSince1970: 700_000_001),
        updatedAt: Date = Date(timeIntervalSince1970: 700_000_002)
    ) -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: firstName,
            lastName: lastName,
            countryCode: countryCode,
            baseCurrencyCode: baseCurrencyCode,
            avatarURL: avatarURL,
            privacyAcceptedAt: privacyAcceptedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    func test_encode_writesAllRequiredScalarFields() {
        let dict = mapper.encode(profile())
        XCTAssertEqual(dict["userID"] as? String, "user-1")
        XCTAssertEqual(dict["firstName"] as? String, "Andrei")
        XCTAssertEqual(dict["countryCode"] as? String, "RU")
        XCTAssertEqual(dict["baseCurrencyCode"] as? String, "RUB")
        XCTAssertNotNil(dict["privacyAcceptedAt"] as? Timestamp)
        XCTAssertNotNil(dict["createdAt"] as? Timestamp)
        XCTAssertNotNil(dict["updatedAt"] as? Timestamp)
    }

    func test_encode_carriesTheAppVersion_soSavingAProfileKeepsIt() {
        let dict = UserProfileFirestoreMapper(appVersion: "1.0 (3)").encode(profile())
        XCTAssertEqual(dict["appVersion"] as? String, "1.0 (3)")
    }

    func test_encode_omitsAnUnknownAppVersion() {
        XCTAssertNil(UserProfileFirestoreMapper(appVersion: nil).encode(profile())["appVersion"])
    }

    func test_versionUpdate_onlyWhenTheStoredVersionDiffers() {
        let mapper = UserProfileFirestoreMapper(appVersion: "1.0 (3)")
        XCTAssertEqual(mapper.versionUpdate(for: [:]) as? [String: String], ["appVersion": "1.0 (3)"])
        XCTAssertEqual(mapper.versionUpdate(for: ["appVersion": "1.0 (2)"]) as? [String: String], ["appVersion": "1.0 (3)"])
        XCTAssertNil(mapper.versionUpdate(for: ["appVersion": "1.0 (3)"]))
        XCTAssertNil(UserProfileFirestoreMapper(appVersion: nil).versionUpdate(for: [:]))
    }

    func test_decode_ignoresTheAppVersion() throws {
        let original = profile()
        let data = UserProfileFirestoreMapper(appVersion: "1.0 (3)").encode(original)
        XCTAssertEqual(try mapper.decode(data, documentID: "user-1"), original)
    }

    func test_appVersion_format() {
        XCTAssertEqual(AppVersion.string(from: ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "3"]), "1.0 (3)")
        XCTAssertNil(AppVersion.string(from: ["CFBundleShortVersionString": "1.0"]))
        XCTAssertNil(AppVersion.string(from: nil))
    }

    func test_encode_includesLastNameWhenPresent() {
        let dict = mapper.encode(profile(lastName: "Volkov"))
        XCTAssertEqual(dict["lastName"] as? String, "Volkov")
    }

    func test_encode_omitsLastNameWhenNil() {
        let dict = mapper.encode(profile(lastName: nil))
        XCTAssertNil(dict["lastName"])
    }

    func test_encode_omitsLastNameWhenEmpty() {
        // Mirrors UserProfileDraft.build() normalisation: empty
        // lastName is treated as no lastName at all.
        let dict = mapper.encode(profile(lastName: ""))
        XCTAssertNil(dict["lastName"])
    }

    func test_encode_includesAvatarURLAsString() {
        let url = URL(string: "https://cdn.example.com/u/1.jpg")!
        let dict = mapper.encode(profile(avatarURL: url))
        XCTAssertEqual(dict["avatarURL"] as? String, "https://cdn.example.com/u/1.jpg")
    }

    func test_encode_omitsAvatarURLWhenNil() {
        let dict = mapper.encode(profile(avatarURL: nil))
        XCTAssertNil(dict["avatarURL"])
    }

    func test_encode_writesDatesAsTimestamps() {
        let dict = mapper.encode(profile())
        let privacy = dict["privacyAcceptedAt"] as? Timestamp
        XCTAssertEqual(privacy?.dateValue(), Date(timeIntervalSince1970: 700_000_000))
        let created = dict["createdAt"] as? Timestamp
        XCTAssertEqual(created?.dateValue(), Date(timeIntervalSince1970: 700_000_001))
    }
}

// MARK: - Decode

final class UserProfileFirestoreMapperDecodeTests: XCTestCase {

    private let mapper = UserProfileFirestoreMapper()

    private func validDoc(
        userID: String = "user-1",
        firstName: String = "Andrei",
        lastName: String? = "Volkov",
        avatarURL: String? = "https://example.com/a.jpg"
    ) -> [String: Any] {
        var dict: [String: Any] = [
            "userID": userID,
            "firstName": firstName,
            "countryCode": "RU",
            "baseCurrencyCode": "RUB",
            "privacyAcceptedAt": Timestamp(date: Date(timeIntervalSince1970: 700_000_000)),
            "createdAt": Timestamp(date: Date(timeIntervalSince1970: 700_000_001)),
            "updatedAt": Timestamp(date: Date(timeIntervalSince1970: 700_000_002)),
        ]
        if let lastName { dict["lastName"] = lastName }
        if let avatarURL { dict["avatarURL"] = avatarURL }
        return dict
    }

    func test_decode_returnsProfileForWellFormedDocument() throws {
        let profile = try mapper.decode(validDoc(), documentID: "user-1")
        XCTAssertEqual(profile.userID, "user-1")
        XCTAssertEqual(profile.firstName, "Andrei")
        XCTAssertEqual(profile.lastName, "Volkov")
        XCTAssertEqual(profile.countryCode, "RU")
        XCTAssertEqual(profile.baseCurrencyCode, "RUB")
        XCTAssertEqual(profile.avatarURL?.absoluteString, "https://example.com/a.jpg")
        XCTAssertEqual(profile.privacyAcceptedAt, Date(timeIntervalSince1970: 700_000_000))
    }

    func test_decode_treatsMissingLastNameAsNil() throws {
        let profile = try mapper.decode(validDoc(lastName: nil), documentID: "user-1")
        XCTAssertNil(profile.lastName)
    }

    func test_decode_treatsEmptyLastNameAsNil() throws {
        let profile = try mapper.decode(validDoc(lastName: ""), documentID: "user-1")
        XCTAssertNil(profile.lastName)
    }

    func test_decode_treatsMissingAvatarURLAsNil() throws {
        let profile = try mapper.decode(validDoc(avatarURL: nil), documentID: "user-1")
        XCTAssertNil(profile.avatarURL)
    }

    func test_decode_treatsEmptyAvatarURLAsNil() throws {
        let profile = try mapper.decode(validDoc(avatarURL: ""), documentID: "user-1")
        XCTAssertNil(profile.avatarURL)
    }

    // MARK: - Document id / userID consistency

    func test_decode_throwsWhenEmbeddedUserIDDiffersFromDocumentID() {
        let doc = validDoc(userID: "different-user")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            guard case UserProfileFirestoreMapper.DecodingError.userIDMismatch(let docID, let embedded) = error else {
                return XCTFail("Expected .userIDMismatch, got \(error)")
            }
            XCTAssertEqual(docID, "user-1")
            XCTAssertEqual(embedded, "different-user")
        }
    }

    func test_decode_throwsWhenEmbeddedUserIDMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "userID")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            guard case UserProfileFirestoreMapper.DecodingError.userIDMismatch(_, let embedded) = error else {
                return XCTFail("Expected .userIDMismatch, got \(error)")
            }
            XCTAssertNil(embedded)
        }
    }

    // MARK: - Required-field errors

    func test_decode_throwsWhenFirstNameMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "firstName")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("firstName"))
        }
    }

    func test_decode_throwsWhenFirstNameEmpty() {
        var doc = validDoc()
        doc["firstName"] = ""
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("firstName"))
        }
    }

    func test_decode_throwsWhenCountryCodeMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "countryCode")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("countryCode"))
        }
    }

    func test_decode_throwsWhenBaseCurrencyMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "baseCurrencyCode")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("baseCurrencyCode"))
        }
    }

    func test_decode_throwsWhenPrivacyAcceptedAtMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "privacyAcceptedAt")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("privacyAcceptedAt"))
        }
    }

    func test_decode_throwsWhenLastNameWrongType() {
        var doc = validDoc()
        doc["lastName"] = 42
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("lastName"))
        }
    }

    func test_decode_throwsWhenAvatarURLIsWrongType() {
        // The "URL field is present but not a string" case — `URL(string:)`
        // on iOS 17+ is permissive enough that no plain string we could
        // pass is reliably rejected (it percent-encodes most malformed
        // input), so the wrong-type path is what we actually exercise
        // in tests. The `.invalidAvatarURL` branch in the mapper is
        // still kept as a defensive guard for any future Foundation
        // tightening.
        var doc = validDoc()
        doc["avatarURL"] = 42
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "user-1")) { error in
            XCTAssertEqual(error as? UserProfileFirestoreMapper.DecodingError, .missingOrInvalidField("avatarURL"))
        }
    }

    // MARK: - Round-trip

    func test_roundTrip_preservesAllFields() throws {
        let original = UserProfile(
            userID: "user-1",
            firstName: "Andrei",
            lastName: "Volkov",
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: URL(string: "https://example.com/a.jpg"),
            privacyAcceptedAt: Date(timeIntervalSince1970: 700_000_000),
            createdAt: Date(timeIntervalSince1970: 700_000_001),
            updatedAt: Date(timeIntervalSince1970: 700_000_002)
        )
        let encoded = mapper.encode(original)
        let decoded = try mapper.decode(encoded, documentID: original.userID)
        XCTAssertEqual(decoded, original)
    }

    func test_roundTrip_preservesProfileWithoutOptionals() throws {
        let original = UserProfile(
            userID: "user-1",
            firstName: "Andrei",
            lastName: nil,
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: Date(timeIntervalSince1970: 700_000_000),
            createdAt: Date(timeIntervalSince1970: 700_000_001),
            updatedAt: Date(timeIntervalSince1970: 700_000_002)
        )
        let encoded = mapper.encode(original)
        let decoded = try mapper.decode(encoded, documentID: original.userID)
        XCTAssertEqual(decoded, original)
    }
}

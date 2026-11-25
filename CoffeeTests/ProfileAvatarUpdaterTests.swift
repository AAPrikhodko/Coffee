import XCTest
import UIKit
@testable import Coffee

final class ProfileAvatarUpdaterTests: XCTestCase {

    private let googleURL = URL(string: "https://lh3.googleusercontent.com/a/example.jpg")!
    private let fixedID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!

    // MARK: - setAvatar

    func test_newPhoto_uploadsThenSavesThenDeletesPreviousUpload() async throws {
        let uploads = AvatarUploadFake()
        let service = UserProfileServiceMock()
        let old = try await uploads.uploadAvatar(jpegData: Data([1]), userID: "u1", avatarID: UUID())
        let updater = makeUpdater(uploads, service)

        let saved = try await updater.setAvatar(Data([2]), for: profile(avatarURL: old))

        let newURL = try XCTUnwrap(saved.avatarURL)
        XCTAssertNotEqual(newURL, old)
        XCTAssertTrue(newURL.path.contains("avatar_\(fixedID.uuidString)"))
        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertEqual(loaded?.avatarURL, newURL)
        let deleted = await uploads.deleted
        XCTAssertEqual(deleted, [old])
    }

    func test_newPhoto_overProviderPhoto_leavesProviderPhotoAlone() async throws {
        let uploads = AvatarUploadFake()
        let updater = makeUpdater(uploads, UserProfileServiceMock())

        _ = try await updater.setAvatar(Data([2]), for: profile(avatarURL: googleURL))

        let deleted = await uploads.deleted
        XCTAssertTrue(deleted.isEmpty)
    }

    func test_remove_savesNilAndDeletesPreviousUpload() async throws {
        let uploads = AvatarUploadFake()
        let service = UserProfileServiceMock()
        let old = try await uploads.uploadAvatar(jpegData: Data([1]), userID: "u1", avatarID: UUID())
        let updater = makeUpdater(uploads, service)

        let saved = try await updater.setAvatar(nil, for: profile(avatarURL: old))

        XCTAssertNil(saved.avatarURL)
        let uploadCount = await uploads.uploadCount
        XCTAssertEqual(uploadCount, 1, "removal must not upload anything")
        let deleted = await uploads.deleted
        XCTAssertEqual(deleted, [old])
    }

    func test_uploadFails_throwsAndLeavesProfileUntouched() async throws {
        let uploads = AvatarUploadFake(failUploads: true)
        let service = UserProfileServiceMock()
        let updater = makeUpdater(uploads, service)

        do {
            _ = try await updater.setAvatar(Data([2]), for: profile(avatarURL: googleURL))
            XCTFail("expected upload failure")
        } catch {}

        let loaded = try await service.loadProfile(for: "u1")
        XCTAssertNil(loaded, "nothing may be saved when the upload fails")
        let deleted = await uploads.deleted
        XCTAssertTrue(deleted.isEmpty)
    }

    func test_saveFails_deletesTheNewUploadAndKeepsTheOld() async throws {
        let uploads = AvatarUploadFake()
        let service = UserProfileServiceMock()
        await service.register(scenario: .failure(.networkUnavailable), for: .save)
        let old = try await uploads.uploadAvatar(jpegData: Data([1]), userID: "u1", avatarID: UUID())
        let updater = makeUpdater(uploads, service)

        do {
            _ = try await updater.setAvatar(Data([2]), for: profile(avatarURL: old))
            XCTFail("expected save failure")
        } catch {}

        let deleted = await uploads.deleted
        XCTAssertEqual(deleted.count, 1)
        XCTAssertNotEqual(deleted.first, old)
        XCTAssertTrue(deleted.first?.path.contains(fixedID.uuidString) ?? false)
    }

    // MARK: - isUploadedAvatar

    func test_isUploadedAvatar_recognisesStorageDownloadURL() throws {
        let url = try XCTUnwrap(URL(string:
            "https://firebasestorage.googleapis.com/v0/b/geolocoffee.appspot.com/o/users%2Fu1%2Favatar%2Favatar_ABC.jpg?alt=media&token=t"
        ))
        XCTAssertTrue(ProfileAvatarUpdater.isUploadedAvatar(url))
    }

    func test_isUploadedAvatar_rejectsProviderAndRecordPhotos() throws {
        let recordPhoto = try XCTUnwrap(URL(string:
            "https://firebasestorage.googleapis.com/v0/b/geolocoffee.appspot.com/o/users%2Fu1%2Frecords%2FR%2Fphoto_P.jpg?alt=media"
        ))
        XCTAssertFalse(ProfileAvatarUpdater.isUploadedAvatar(googleURL))
        XCTAssertFalse(ProfileAvatarUpdater.isUploadedAvatar(recordPhoto))
    }

    // MARK: - AvatarImageEncoder

    func test_encoder_reencodesSmallPNGAsJPEG() throws {
        let png = try XCTUnwrap(image(size: CGSize(width: 40, height: 20)).pngData())

        let jpeg = try XCTUnwrap(AvatarImageEncoder.jpeg(from: png))

        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
        XCTAssertEqual(UIImage(data: jpeg)?.size, CGSize(width: 40, height: 20))
    }

    func test_encoder_downscalesLongEdgeTo600() throws {
        let png = try XCTUnwrap(image(size: CGSize(width: 1200, height: 900)).pngData())

        let decoded = try XCTUnwrap(AvatarImageEncoder.jpeg(from: png).flatMap(UIImage.init(data:)))

        XCTAssertEqual(decoded.size.width, 600, accuracy: 1)
        XCTAssertEqual(decoded.size.height, 450, accuracy: 1)
    }

    func test_encoder_rejectsNonImageBytes() {
        XCTAssertNil(AvatarImageEncoder.jpeg(from: Data("not an image".utf8)))
    }

    // MARK: - Helpers

    private func makeUpdater(_ uploads: AvatarUploadFake, _ service: UserProfileServiceMock) -> ProfileAvatarUpdater {
        let id = fixedID
        return ProfileAvatarUpdater(uploader: uploads, profileService: service, makeID: { id })
    }

    private func profile(avatarURL: URL?) -> UserProfile {
        UserProfile(
            userID: "u1",
            firstName: "Andrei",
            lastName: nil,
            countryCode: "GE",
            baseCurrencyCode: "GEL",
            avatarURL: avatarURL,
            privacyAcceptedAt: Date(timeIntervalSince1970: 0),
            createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0)
        )
    }

    private func image(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.brown.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}

/// Records avatar uploads and deletes; optionally fails every upload.
actor AvatarUploadFake: AvatarUploadService {

    private let failUploads: Bool
    private(set) var uploadCount = 0
    private(set) var deleted: [URL] = []

    init(failUploads: Bool = false) {
        self.failUploads = failUploads
    }

    func uploadAvatar(jpegData: Data, userID: String, avatarID: UUID) async throws -> URL {
        if failUploads { throw PhotoUploadError.offline }
        uploadCount += 1
        return URL(string: "https://mock.coffee.app/users/\(userID)/avatar/avatar_\(avatarID.uuidString).jpg")!
    }

    func delete(url: URL) async throws {
        deleted.append(url)
    }
}

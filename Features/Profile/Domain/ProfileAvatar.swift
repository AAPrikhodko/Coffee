import Foundation
import UIKit

/// Stores profile photos. Implemented by the same Storage-backed service
/// that uploads record photos, under `users/{uid}/avatar/avatar_{id}.jpg`.
public protocol AvatarUploadService: Sendable {
    /// Uploads already-encoded JPEG bytes and returns the download URL.
    /// `avatarID` names the blob; a fresh id per upload means the new
    /// photo never overwrites the one the profile still points at.
    func uploadAvatar(jpegData: Data, userID: String, avatarID: UUID) async throws -> URL

    func delete(url: URL) async throws
}

/// Replaces or removes the profile photo: upload first, then point the
/// profile at it, then drop the previous blob.
///
/// The order keeps the profile pointing at a photo that exists at every
/// step. A failed save removes the just-uploaded blob so it doesn't sit in
/// Storage unreferenced; a failed cleanup of the old blob is ignored —
/// it costs bytes, not correctness, and `userDeleted` erases the whole
/// folder when the account goes.
public struct ProfileAvatarUpdater: Sendable {

    private let uploader: any AvatarUploadService
    private let profileService: any UserProfileService
    private let makeID: @Sendable () -> UUID
    private let clock: @Sendable () -> Date

    public init(
        uploader: any AvatarUploadService,
        profileService: any UserProfileService,
        makeID: @escaping @Sendable () -> UUID = { UUID() },
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.uploader = uploader
        self.profileService = profileService
        self.makeID = makeID
        self.clock = clock
    }

    /// `jpegData == nil` removes the photo.
    @discardableResult
    public func setAvatar(_ jpegData: Data?, for profile: UserProfile) async throws -> UserProfile {
        let newURL: URL?
        if let jpegData {
            newURL = try await uploader.uploadAvatar(
                jpegData: jpegData,
                userID: profile.userID,
                avatarID: makeID()
            )
        } else {
            newURL = nil
        }

        let saved: UserProfile
        do {
            saved = try await profileService.saveProfile(
                profile.withAvatarURL(newURL, updatedAt: clock())
            )
        } catch {
            if let newURL { try? await uploader.delete(url: newURL) }
            throw error
        }

        if let old = profile.avatarURL, old != newURL, Self.isUploadedAvatar(old) {
            try? await uploader.delete(url: old)
        }
        return saved
    }

    /// `true` for photos this app uploaded. Provider photos (Google's
    /// `lh3.googleusercontent.com`) are not ours to delete.
    public static func isUploadedAvatar(_ url: URL) -> Bool {
        url.path.contains("/avatar/avatar_")
    }
}

extension UserProfile {
    func withBaseCurrencyCode(_ code: String) -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: firstName,
            lastName: lastName,
            countryCode: countryCode,
            baseCurrencyCode: code,
            avatarURL: avatarURL,
            privacyAcceptedAt: privacyAcceptedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    func withAvatarURL(_ url: URL?, updatedAt: Date) -> UserProfile {
        UserProfile(
            userID: userID,
            firstName: firstName,
            lastName: lastName,
            countryCode: countryCode,
            baseCurrencyCode: baseCurrencyCode,
            avatarURL: url,
            privacyAcceptedAt: privacyAcceptedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

/// Turns picker output into what Storage accepts: JPEG, bounded size.
/// The picker hands back whatever the library holds — often HEIC or PNG —
/// and the Storage rule only admits `image/jpeg`.
public enum AvatarImageEncoder {

    public static let maxDimension: CGFloat = 600
    public static let jpegQuality: CGFloat = 0.85

    /// `nil` when the bytes aren't a decodable image. Always re-encodes,
    /// even when no downscale is needed, so the output is JPEG.
    public static func jpeg(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxDimension / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.jpegData(compressionQuality: jpegQuality)
    }
}

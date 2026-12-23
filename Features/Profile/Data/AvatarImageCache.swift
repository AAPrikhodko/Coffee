import CryptoKit
import Foundation
import UIKit

/// Memory + disk cache for profile photos, keyed by URL.
///
/// Firebase Storage serves avatars with `Cache-Control: max-age=0`, so
/// `AsyncImage` re-downloaded the photo on every visit. Each upload gets
/// a fresh URL (`avatar_{uuid}.jpg` plus its token), so a URL never
/// changes content and entries never need invalidating.
final class AvatarImageCache: @unchecked Sendable {

    static let shared = AvatarImageCache()

    /// Feed photos (2026-12-16): each copy in `feed/` has its own URL
    /// (random suffix + token), so the same rule holds.
    static let feedPhotos = AvatarImageCache(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("feed-photos", isDirectory: true)
    )

    /// Photos of the person's own records. The record screen fills it, so
    /// the share card has the photo from its first frame.
    static let recordPhotos = AvatarImageCache(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("record-photos", isDirectory: true)
    )

    private let memory = NSCache<NSURL, UIImage>()
    private let directory: URL
    private let fileManager: FileManager
    private let fetch: @Sendable (URL) async throws -> Data

    init(
        directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("avatars", isDirectory: true),
        fileManager: FileManager = .default,
        fetch: @escaping @Sendable (URL) async throws -> Data = { url in
            try await URLSession.shared.data(from: url).0
        }
    ) {
        self.directory = directory
        self.fileManager = fileManager
        self.fetch = fetch
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Memory first, then disk. Never touches the network.
    func cachedImage(for url: URL) -> UIImage? {
        if let image = memory.object(forKey: url as NSURL) { return image }
        guard let data = try? Data(contentsOf: fileURL(for: url)),
              let image = UIImage(data: data) else { return nil }
        memory.setObject(image, forKey: url as NSURL)
        return image
    }

    func image(for url: URL) async throws -> UIImage {
        if let cached = cachedImage(for: url) { return cached }
        let data = try await fetch(url)
        guard let image = UIImage(data: data) else { throw URLError(.cannotDecodeContentData) }
        store(data, image: image, for: url)
        return image
    }

    /// Seeds the cache with bytes we already hold, e.g. right after an
    /// upload, so the new photo shows without a download.
    func store(_ data: Data, for url: URL) {
        guard let image = UIImage(data: data) else { return }
        store(data, image: image, for: url)
    }

    private func store(_ data: Data, image: UIImage, for url: URL) {
        memory.setObject(image, forKey: url as NSURL)
        try? data.write(to: fileURL(for: url), options: .atomic)
    }

    private func fileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name)
    }
}

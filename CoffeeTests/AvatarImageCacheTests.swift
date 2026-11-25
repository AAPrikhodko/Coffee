import XCTest
import UIKit
@testable import Coffee

final class AvatarImageCacheTests: XCTestCase {

    private var directory: URL!
    private let url = URL(string: "https://example.com/users/u1/avatar/avatar_1.jpg?token=a")!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private static let jpeg: Data = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        .image { context in
            UIColor.brown.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        .jpegData(compressionQuality: 0.9)!

    private final class FetchCounter: @unchecked Sendable {
        var count = 0
    }

    private func makeCache(counter: FetchCounter = FetchCounter()) -> AvatarImageCache {
        AvatarImageCache(directory: directory) { _ in
            counter.count += 1
            return Self.jpeg
        }
    }

    func test_cachedImage_isNilBeforeAnything() {
        XCTAssertNil(makeCache().cachedImage(for: url))
    }

    func test_image_downloadsOnce_thenServesFromMemory() async throws {
        let counter = FetchCounter()
        let cache = makeCache(counter: counter)

        _ = try await cache.image(for: url)
        _ = try await cache.image(for: url)

        XCTAssertEqual(counter.count, 1)
        XCTAssertNotNil(cache.cachedImage(for: url))
    }

    func test_download_survivesToAFreshInstance_viaDisk() async throws {
        _ = try await makeCache().image(for: url)

        let counter = FetchCounter()
        let relaunched = makeCache(counter: counter)

        XCTAssertNotNil(relaunched.cachedImage(for: url))
        _ = try await relaunched.image(for: url)
        XCTAssertEqual(counter.count, 0)
    }

    func test_store_seedsWithoutNetwork() async throws {
        let counter = FetchCounter()
        let cache = makeCache(counter: counter)

        cache.store(Self.jpeg, for: url)
        _ = try await cache.image(for: url)

        XCTAssertEqual(counter.count, 0)
    }

    func test_differentURLs_areDifferentEntries() {
        let cache = makeCache()
        cache.store(Self.jpeg, for: url)

        let other = URL(string: "https://example.com/users/u1/avatar/avatar_2.jpg?token=b")!
        XCTAssertNil(cache.cachedImage(for: other))
    }

    func test_undecodableBytes_throw_andAreNotCached() async {
        let cache = AvatarImageCache(directory: directory) { _ in Data("nope".utf8) }

        do {
            _ = try await cache.image(for: url)
            XCTFail("expected a decode error")
        } catch {}
        XCTAssertNil(cache.cachedImage(for: url))
    }
}

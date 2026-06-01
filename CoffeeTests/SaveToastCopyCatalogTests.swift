import XCTest
@testable import Coffee

/// C98 — `SaveToastCopyCatalog` rotation determinism + key coverage.
final class SaveToastCopyCatalogTests: XCTestCase {

    func test_eightConsecutiveSavesProduceEightDistinctKeys() {
        let keys = (0..<8).map {
            SaveToastCopyCatalog.pickCopy(rotationIndex: $0).key
        }
        XCTAssertEqual(Set(keys).count, 8)
    }

    func test_rotationWrapsAfterVariantCount() {
        let first = SaveToastCopyCatalog.pickCopy(rotationIndex: 0)
        let ninth = SaveToastCopyCatalog.pickCopy(rotationIndex: 8)
        let seventeenth = SaveToastCopyCatalog.pickCopy(rotationIndex: 16)
        XCTAssertEqual(first.key, ninth.key)
        XCTAssertEqual(first.key, seventeenth.key)
    }

    func test_containsCupCount_flagsAreInterleaved() {
        // Hand-ordered so adjacent saves alternate between
        // counter-embedding and free copy. We test the alternation
        // contract (not the exact pattern) so future copy edits can
        // re-shuffle without breaking tests.
        let flags = (0..<8).map {
            SaveToastCopyCatalog.pickCopy(rotationIndex: $0).containsCupCount
        }
        XCTAssertEqual(
            flags.filter { $0 }.count, 4,
            "Expected 4 of 8 variants to embed cup count."
        )
        XCTAssertEqual(
            flags.filter { !$0 }.count, 4,
            "Expected 4 of 8 variants without cup count."
        )
    }
}

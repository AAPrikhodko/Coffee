import XCTest
@testable import Coffee

/// Tests for the bundled `WhatsNewCatalog` (Phase 7 / C79) — the
/// changelog surfaced in Settings → About → Version drill-down.
///
/// Catalog content is hand-curated copy; tests guard the
/// invariants that are easy to break by accident when adding a
/// new release entry:
///
/// - At least one entry exists (empty changelog would render the
///   defensive empty-state, which is fine but not what shipping
///   builds should do).
/// - Entry IDs are unique (`ForEach(entries)` would crash on dup).
/// - The seed v1.0 entry is present (regression guard — historical
///   first release marker should never disappear).
/// - Each entry's `releaseDate` resolves to a real `Date` (catches
///   typos like `month: 13`).
final class WhatsNewCatalogTests: XCTestCase {

    func test_entries_isNotEmpty() {
        XCTAssertFalse(WhatsNewCatalog.entries.isEmpty)
    }

    func test_entries_haveUniqueIDs() {
        let ids = WhatsNewCatalog.entries.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "duplicate entry id in catalog: \(ids)")
    }

    func test_entries_containSeedV1_0() {
        XCTAssertTrue(
            WhatsNewCatalog.entries.contains(where: { $0.id == "1.0" }),
            "seed v1.0 entry should never be removed — it's the first-release marker"
        )
    }

    func test_entries_releaseDatesResolveToValidDates() {
        for entry in WhatsNewCatalog.entries {
            var components = entry.releaseDate
            if components.calendar == nil {
                components.calendar = Calendar(identifier: .gregorian)
            }
            XCTAssertNotNil(
                components.date,
                "entry \(entry.id) has unresolvable releaseDate \(entry.releaseDate)"
            )
        }
    }

    func test_entries_versionStringsAreNonEmpty() {
        for entry in WhatsNewCatalog.entries {
            XCTAssertFalse(entry.version.isEmpty, "entry \(entry.id) has empty version")
        }
    }
}

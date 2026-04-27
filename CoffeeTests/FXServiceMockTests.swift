import XCTest
@testable import Coffee

final class FXServiceMockTests: XCTestCase {

    private func snapshot(forISODate isoDate: String, rates: [String: Decimal]) -> FXSnapshot {
        FXSnapshot(
            date: FXSnapshotMapper.parseISODate(isoDate)!,
            base: "EUR",
            fetchedAt: Date(),
            source: "frankfurter.dev",
            rates: rates
        )
    }

    func test_fetchSnapshot_returnsStoredSnapshot() async throws {
        let snap = snapshot(forISODate: "2026-04-26", rates: ["USD": Decimal(string: "1.08")!])
        let mock = FXServiceMock(snapshots: ["2026-04-26": snap])

        let result = try await mock.fetchSnapshot(forISODate: "2026-04-26")
        XCTAssertEqual(result, snap)
    }

    func test_fetchSnapshot_throwsNotFoundForUnknownDate() async {
        let mock = FXServiceMock()
        do {
            _ = try await mock.fetchSnapshot(forISODate: "1999-01-01")
            XCTFail("expected .notFound")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_latestSnapshot_returnsTheMostRecentByDate() async throws {
        let older = snapshot(forISODate: "2026-04-24", rates: ["USD": 1])
        let newer = snapshot(forISODate: "2026-04-26", rates: ["USD": 2])
        let mock = FXServiceMock(snapshots: [
            "2026-04-24": older,
            "2026-04-26": newer,
        ])

        let result = try await mock.latestSnapshot()
        XCTAssertEqual(result, newer)
    }

    func test_latestSnapshot_throwsNotFoundWhenStoreEmpty() async {
        let mock = FXServiceMock()
        do {
            _ = try await mock.latestSnapshot()
            XCTFail("expected .notFound")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_stubbedError_overridesEverything() async {
        let snap = snapshot(forISODate: "2026-04-26", rates: ["USD": 1])
        let mock = FXServiceMock(snapshots: ["2026-04-26": snap])
        mock.stubbedError = .offline

        do {
            _ = try await mock.latestSnapshot()
            XCTFail("expected .offline")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .offline)
        } catch {
            XCTFail("unexpected error: \(error)")
        }

        do {
            _ = try await mock.fetchSnapshot(forISODate: "2026-04-26")
            XCTFail("expected .offline")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .offline)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_upsert_overwritesExistingSnapshot() async throws {
        let original = snapshot(forISODate: "2026-04-26", rates: ["USD": 1])
        let mock = FXServiceMock(snapshots: ["2026-04-26": original])

        let updated = snapshot(forISODate: "2026-04-26", rates: ["USD": 2])
        mock.upsert(updated, forISODate: "2026-04-26")

        let result = try await mock.fetchSnapshot(forISODate: "2026-04-26")
        XCTAssertEqual(result, updated)
    }

    func test_setSnapshots_replacesEntireStore() async {
        let mock = FXServiceMock(snapshots: [
            "2026-04-24": snapshot(forISODate: "2026-04-24", rates: ["USD": 1]),
            "2026-04-25": snapshot(forISODate: "2026-04-25", rates: ["USD": 1]),
        ])

        mock.setSnapshots([
            "2026-04-26": snapshot(forISODate: "2026-04-26", rates: ["USD": 1]),
        ])

        do {
            _ = try await mock.fetchSnapshot(forISODate: "2026-04-24")
            XCTFail("expected .notFound after setSnapshots")
        } catch let error as FXServiceError {
            XCTAssertEqual(error, .notFound)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

import XCTest
@testable import Coffee

/// C98 — coordinator-level tests. Covers the suppression rule
/// (achievement unlock pre-empts), the toast / milestone branch
/// selection, the rotation-index increment per toast, the store
/// mark on milestone fire, and the dismiss path.
@MainActor
final class SaveCelebrationCoordinatorTests: XCTestCase {

    // MARK: - Reference clock + calendar

    private static let now = Date(timeIntervalSince1970: 1_780_660_800)

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    // MARK: - Helpers

    private func makeCoordinator(
        userID: String = "u1",
        history: [Record] = [],
        store: SaveMilestoneStore = InMemorySaveMilestoneStore()
    ) -> SaveCelebrationCoordinator {
        SaveCelebrationCoordinator(
            userIDProvider: { userID },
            historyProvider: { history },
            store: store,
            clock: { Self.now },
            calendar: Self.calendar
        )
    }

    private func record(
        currency: String = "USD",
        date: Date = SaveCelebrationCoordinatorTests.now,
        countryCode: String? = "GB"
    ) -> Record {
        Record.fixture(
            price: Money(amount: 4.50, currencyCode: currency),
            date: date,
            place: Location.Place(
                name: "Cafe",
                coordinates: Location.Coordinates(latitude: 0, longitude: 0),
                address: "x",
                countryCode: countryCode,
                placeTypeID: "cafe"
            )
        )
    }

    // MARK: - Tests

    func test_milestoneFires_whenEvaluatorReturnsNonNil() {
        let r = record()
        let store = InMemorySaveMilestoneStore()
        let coord = makeCoordinator(history: [r], store: store)

        coord.recordSaved(r, achievementUnlockPending: false)

        // history.count == 1 → firstCup fires (priority 0).
        guard case .milestone(let m) = coord.visibleEvent?.kind else {
            return XCTFail("Expected milestone, got \(String(describing: coord.visibleEvent))")
        }
        XCTAssertEqual(m, .firstCup)
        // And it's marked in the store.
        XCTAssertEqual(store.loadFiredIDs(for: "u1"), ["firstCup"])
    }

    func test_toastFires_whenNoMilestoneCandidate() {
        // 12 records with same place/country/currency, no novelty,
        // no streak (each on different far-past day), price below
        // expensive threshold. Save 12th record.
        let store = InMemorySaveMilestoneStore()
        let basePlace = Location.Place(
            name: "Same Cafe",
            coordinates: Location.Coordinates(latitude: 0, longitude: 0),
            address: "x",
            countryCode: nil,
            placeTypeID: "cafe"
        )
        let priors: [Record] = (0..<11).map { i in
            Record.fixture(
                price: Money(amount: 4, currencyCode: "USD"),
                date: Self.calendar.date(byAdding: .day, value: -(i + 50), to: Self.now)!,
                place: basePlace
            )
        }
        // Pre-fire firstCup, currencyNew(USD,1) so they don't fire.
        store.markFired(["firstCup", "currency:1"], for: "u1")

        let new = Record.fixture(
            price: Money(amount: 4, currencyCode: "USD"),
            date: Self.now,
            place: basePlace
        )
        let history = priors + [new]
        let coord = makeCoordinator(history: history, store: store)

        coord.recordSaved(new, achievementUnlockPending: false)

        // 12 records → not in cupTotal ladder. Streak 1 (only today).
        // No novelty. Sample for expensive: 11 ≥ 10 → median 4 →
        // threshold 8 → 4 < 8 → no expensive. → toast.
        guard case .toast(let payload) = coord.visibleEvent?.kind else {
            return XCTFail(
                "Expected toast, got \(String(describing: coord.visibleEvent))"
            )
        }
        XCTAssertEqual(payload.cupCount, 12)
    }

    func test_achievementUnlockPending_suppressesEverything() {
        let r = record()
        let coord = makeCoordinator(history: [r])

        coord.recordSaved(r, achievementUnlockPending: true)

        XCTAssertNil(coord.visibleEvent)
    }

    func test_dismissCurrent_clearsVisibleEvent() {
        let r = record()
        let coord = makeCoordinator(history: [r])

        coord.recordSaved(r, achievementUnlockPending: false)
        XCTAssertNotNil(coord.visibleEvent)

        coord.dismissCurrent()
        XCTAssertNil(coord.visibleEvent)
    }

    func test_rotationIndex_advancesAcrossToasts() {
        let store = InMemorySaveMilestoneStore()
        // Pre-fire firstCup + everything that could fire on a single
        // record save. Only path that remains is toast.
        store.markFired(
            ["firstCup", "country:1", "place:1", "currency:1"],
            for: "u1"
        )

        let r1 = record()
        let coord1 = makeCoordinator(history: [r1], store: store)
        coord1.recordSaved(r1, achievementUnlockPending: false)
        let firstKey: String? = {
            if case .toast(let p) = coord1.visibleEvent?.kind { return p.copy.key }
            return nil
        }()
        XCTAssertNotNil(firstKey, "Expected first toast")

        // Mark second-save's potential fires too — but with same
        // history.count=1, only firstCup-equivalents can fire and
        // they're all pre-marked, so toast path fires.
        let coord2 = makeCoordinator(history: [r1], store: store)
        coord2.recordSaved(r1, achievementUnlockPending: false)
        let secondKey: String? = {
            if case .toast(let p) = coord2.visibleEvent?.kind { return p.copy.key }
            return nil
        }()
        XCTAssertNotNil(secondKey, "Expected second toast")

        XCTAssertNotEqual(
            firstKey, secondKey,
            "Two consecutive toasts should pick different copy variants — rotation should advance."
        )
    }

    // MARK: - Deletion (C98.1)

    func test_recordDeleted_emitsDeletedToast() {
        let coord = makeCoordinator()

        coord.recordDeleted()

        guard case .toast(let payload) = coord.visibleEvent?.kind else {
            return XCTFail(
                "Expected toast event, got \(String(describing: coord.visibleEvent))"
            )
        }
        XCTAssertEqual(payload.variant, .deleted)
        XCTAssertEqual(payload.copy.key, "save.toast.deleted")
        XCTAssertFalse(payload.copy.containsCupCount)
        XCTAssertEqual(payload.cupCount, 0)
    }

    func test_recordDeleted_doesNotConsumeRotationIndex() {
        // Deletion uses a hard-coded copy, so it must not advance the
        // toast rotation counter (otherwise a delete-spam would skew
        // the variant rotation that drives positive saves).
        let store = InMemorySaveMilestoneStore()
        let coord = makeCoordinator(store: store)

        let before = store.nextToastRotationIndex(for: "u1")
        // peek again so we know the "next" value without mutating
        // beyond what we just took.
        let restoreTo = before
        // Restore so the delete call sees the same starting index.
        // (InMemorySaveMilestoneStore advances on every read; we want
        // a clean baseline.)
        _ = restoreTo

        coord.recordDeleted()

        let afterDelete = store.nextToastRotationIndex(for: "u1")
        // We took two indices manually (`before` + `afterDelete`),
        // so the gap must be exactly 1 — recordDeleted itself didn't
        // bump the counter.
        XCTAssertEqual(afterDelete, before + 1)
    }

    func test_recordDeleted_overridesPriorMilestone() {
        // Save fires a milestone; deleting right after replaces the
        // visible event with a delete toast.
        let r = record()
        let coord = makeCoordinator(history: [r])
        coord.recordSaved(r, achievementUnlockPending: false)
        guard case .milestone = coord.visibleEvent?.kind else {
            return XCTFail("Expected milestone before delete")
        }

        coord.recordDeleted()

        guard case .toast(let payload) = coord.visibleEvent?.kind else {
            return XCTFail("Expected toast after delete")
        }
        XCTAssertEqual(payload.variant, .deleted)
    }

    func test_milestoneStableID_persistsAcrossEvaluations() {
        // First save fires firstCup; second save with the same
        // history (same record id repeated) should NOT re-fire
        // firstCup — store filter excludes it.
        let store = InMemorySaveMilestoneStore()
        let r = record()
        let coord1 = makeCoordinator(history: [r], store: store)
        coord1.recordSaved(r, achievementUnlockPending: false)

        XCTAssertEqual(store.loadFiredIDs(for: "u1"), ["firstCup"])

        // New coordinator (simulating a fresh app launch with the
        // same store), same one-record history.
        let coord2 = makeCoordinator(history: [r], store: store)
        coord2.recordSaved(r, achievementUnlockPending: false)

        // firstCup excluded; next priority candidates: countryNew(GB,1)
        // place:1, currency:1. countryNew priority 3 wins.
        guard case .milestone(let m) = coord2.visibleEvent?.kind else {
            return XCTFail(
                "Expected fallback milestone, got \(String(describing: coord2.visibleEvent))"
            )
        }
        XCTAssertEqual(m, .countryNew(code: "GB", total: 1))
    }
}

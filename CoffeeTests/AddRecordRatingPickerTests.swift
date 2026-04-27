import XCTest
import SwiftUI
@testable import Coffee

/// Pure-logic tests for `AddRecordRatingPicker`.
///
/// We deliberately do not snapshot or render the SwiftUI view here —
/// the interesting parts are the two static helpers that decide what
/// a tap or VoiceOver swipe produces. Those run synchronously without
/// any SwiftUI machinery, so unit tests stay fast and stable.
final class AddRecordRatingPickerTests: XCTestCase {

    // MARK: - nextRating(currentRating:tappedIndex:)

    func test_nextRating_fromNil_setsTappedIndex() {
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: nil, tappedIndex: 1), 1)
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: nil, tappedIndex: 5), 5)
    }

    func test_nextRating_tappingDifferentStar_movesRating() {
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: 2, tappedIndex: 4), 4)
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: 5, tappedIndex: 1), 1)
    }

    /// The signature of the picker: tapping the *current* star clears
    /// the rating. This is the only tap path that produces `nil`,
    /// which is why it deserves its own assertion.
    func test_nextRating_tappingCurrentStar_clearsRating() {
        XCTAssertNil(AddRecordRatingPicker.nextRating(currentRating: 3, tappedIndex: 3))
        XCTAssertNil(AddRecordRatingPicker.nextRating(currentRating: 1, tappedIndex: 1))
        XCTAssertNil(AddRecordRatingPicker.nextRating(currentRating: 5, tappedIndex: 5))
    }

    func test_nextRating_clampsOutOfRangeIndex() {
        // Defensive — callers always pass 1…5 from the ForEach, but
        // a future refactor (e.g. wider star control) shouldn't be
        // able to crash the helper.
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: nil, tappedIndex: 0), 1)
        XCTAssertEqual(AddRecordRatingPicker.nextRating(currentRating: nil, tappedIndex: 7), 5)
    }

    // MARK: - adjusted(rating:direction:)

    func test_adjusted_incrementFromNil_startsAtOne() {
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: nil, direction: .increment), 1)
    }

    func test_adjusted_incrementWithinRange() {
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: 2, direction: .increment), 3)
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: 4, direction: .increment), 5)
    }

    func test_adjusted_incrementCappedAtFive() {
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: 5, direction: .increment), 5)
    }

    func test_adjusted_decrementFromNil_isNoOp() {
        XCTAssertNil(AddRecordRatingPicker.adjusted(rating: nil, direction: .decrement))
    }

    func test_adjusted_decrementWithinRange() {
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: 5, direction: .decrement), 4)
        XCTAssertEqual(AddRecordRatingPicker.adjusted(rating: 2, direction: .decrement), 1)
    }

    /// The "decrement past 1 lands on nil" path is what gives
    /// VoiceOver users a way to clear a rating without the
    /// tap-on-current-star gesture they can't easily reach.
    func test_adjusted_decrementFromOne_clearsRating() {
        XCTAssertNil(AddRecordRatingPicker.adjusted(rating: 1, direction: .decrement))
    }
}

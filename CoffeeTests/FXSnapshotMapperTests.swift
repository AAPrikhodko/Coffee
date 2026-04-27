import XCTest
import FirebaseFirestore
@testable import Coffee

final class FXSnapshotMapperTests: XCTestCase {

    private let mapper = FXSnapshotMapper()

    private func validDoc(
        date: String = "2026-04-26",
        base: String = "EUR",
        fetchedAt: Date = Date(timeIntervalSince1970: 1_745_678_400),
        source: String = "frankfurter.dev",
        rates: [String: Any] = [
            "USD": "1.0825",
            "GBP": "0.8612",
            "RUB": "98.42",
        ]
    ) -> [String: Any] {
        [
            "date": date,
            "base": base,
            "fetchedAt": Timestamp(date: fetchedAt),
            "source": source,
            "rates": rates,
        ]
    }

    // MARK: - Happy path

    func test_decode_returnsSnapshotForWellFormedDocument() throws {
        let snapshot = try mapper.decode(validDoc(), documentID: "2026-04-26")

        XCTAssertEqual(snapshot.base, "EUR")
        XCTAssertEqual(snapshot.source, "frankfurter.dev")
        XCTAssertEqual(snapshot.rates.count, 3)
        XCTAssertEqual(snapshot.rates["USD"], Decimal(string: "1.0825"))
        XCTAssertEqual(snapshot.rates["GBP"], Decimal(string: "0.8612"))
        XCTAssertEqual(snapshot.rates["RUB"], Decimal(string: "98.42"))
    }

    func test_decode_anchorsDateAtMidnightUTC() throws {
        let snapshot = try mapper.decode(validDoc(), documentID: "2026-04-26")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: snapshot.date)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 4)
        XCTAssertEqual(components.day, 26)
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 0)
        XCTAssertEqual(components.second, 0)
    }

    func test_decode_uppercasesRateKeys() throws {
        let doc = validDoc(rates: ["usd": "1.0825", "gbp": "0.8612"])
        let snapshot = try mapper.decode(doc, documentID: "2026-04-26")
        XCTAssertEqual(snapshot.rates.keys.sorted(), ["GBP", "USD"])
    }

    // MARK: - Invalid document IDs

    func test_decode_throwsForInvalidISODateInDocumentID() {
        XCTAssertThrowsError(try mapper.decode(validDoc(), documentID: "not-a-date")) { error in
            guard case FXSnapshotMapper.DecodingError.invalidISODate(let value) = error else {
                return XCTFail("Expected .invalidISODate, got \(error)")
            }
            XCTAssertEqual(value, "not-a-date")
        }
    }

    func test_decode_throwsWhenInDocumentDateMismatchesDocumentID() {
        let doc = validDoc(date: "2026-04-25")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            guard case FXSnapshotMapper.DecodingError.invalidISODate = error else {
                return XCTFail("Expected .invalidISODate for mismatch, got \(error)")
            }
        }
    }

    // MARK: - Missing required fields

    func test_decode_throwsWhenBaseMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "base")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("base"))
        }
    }

    func test_decode_throwsWhenSourceMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "source")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("source"))
        }
    }

    func test_decode_throwsWhenFetchedAtMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "fetchedAt")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("fetchedAt"))
        }
    }

    func test_decode_throwsWhenRatesMissing() {
        var doc = validDoc()
        doc.removeValue(forKey: "rates")
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("rates"))
        }
    }

    func test_decode_throwsWhenRatesIsWrongType() {
        var doc = validDoc()
        doc["rates"] = "not a map"
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("rates"))
        }
    }

    // MARK: - Rate-value robustness

    func test_decode_throwsForInvalidRateValueType() {
        let doc = validDoc(rates: ["USD": ["nested": "object"]])
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            XCTAssertEqual(error as? FXSnapshotMapper.DecodingError, .missingOrInvalidField("rates.USD"))
        }
    }

    func test_decode_throwsForUnparseableDecimalString() {
        let doc = validDoc(rates: ["USD": "not-a-number"])
        XCTAssertThrowsError(try mapper.decode(doc, documentID: "2026-04-26")) { error in
            guard case FXSnapshotMapper.DecodingError.invalidDecimal(let field, let value) = error else {
                return XCTFail("Expected .invalidDecimal, got \(error)")
            }
            XCTAssertEqual(field, "rates.USD")
            XCTAssertEqual(value, "not-a-number")
        }
    }

    func test_decode_acceptsNumericRateForForwardCompatibility() throws {
        // If we ever migrate the wire format from string to native
        // numeric, today's clients should still cope.
        let doc = validDoc(rates: ["USD": 1.0825 as Double])
        let snapshot = try mapper.decode(doc, documentID: "2026-04-26")
        // Double->String conversion via String(Double) for a 4-digit
        // value is exact, so the parsed Decimal matches the string form.
        XCTAssertEqual(snapshot.rates["USD"], Decimal(string: "1.0825"))
    }

    func test_decode_acceptsIntegerRateForForwardCompatibility() throws {
        let doc = validDoc(rates: ["JPY": 168 as Int])
        let snapshot = try mapper.decode(doc, documentID: "2026-04-26")
        XCTAssertEqual(snapshot.rates["JPY"], 168)
    }

    // MARK: - ISO date helpers

    func test_parseISODate_parsesValidDate() {
        XCTAssertNotNil(FXSnapshotMapper.parseISODate("2026-04-26"))
    }

    func test_parseISODate_rejectsMalformedStrings() {
        XCTAssertNil(FXSnapshotMapper.parseISODate("26-04-2026"))
        XCTAssertNil(FXSnapshotMapper.parseISODate("2026/04/26"))
        XCTAssertNil(FXSnapshotMapper.parseISODate(""))
    }

    func test_formatISODate_roundTripsThroughParse() {
        let original = "2026-04-26"
        let parsed = FXSnapshotMapper.parseISODate(original)!
        XCTAssertEqual(FXSnapshotMapper.formatISODate(parsed), original)
    }
}

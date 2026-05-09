import XCTest
import PDFKit
@testable import Coffee

/// Smoke tests for the C51c PDF renderer.
///
/// We don't assert pixel-level layout (would be brittle on a font
/// system update); instead we pin the **invariants** the renderer
/// promises:
///
/// - Always emits valid PDF data (`PDFDocument` parses it).
/// - Page count matches `computeTotalPages(report:)` — i.e. one cover
///   page plus one records page per `recordsPerPage` chunk.
/// - Cover-only output (empty records) is exactly 1 page.
/// - Document title flows through to the PDF metadata.
/// - The chunking helper partitions input as documented.
///
/// Pure layout / typography is exercised by manual smoke (C51d) on
/// the simulator — the renderer's surface is too imperative to lock
/// down with assertions without falling into snapshot-test fragility.
final class ChartsPDFRendererTests: XCTestCase {

    // MARK: - Fixtures

    private func makeReport(recordCount: Int) -> ChartsPDFReport {
        let records = (0..<recordCount).map { i in
            ChartsPDFReport.RecordRow(
                id: UUID(),
                dateText: "Apr \(i + 1)",
                timeText: "12:00",
                drinkText: "Espresso · 250 ml",
                placeText: "Pushkin Café · Moscow",
                priceText: "$3.50"
            )
        }
        let summary = ChartsPDFReport.Summary(
            totalValue: "$1,050.00",
            totalUnitSuffix: nil,
            measureLabel: "Spent",
            recordsCountText: "\(recordCount) records",
            unconvertedText: nil,
            delta: ChartsDelta(percent: 5.0, direction: .up)
        )
        let breakdown = [
            ChartsPDFReport.BreakdownItem(
                id: "espresso",
                name: "Espresso",
                valueText: "$700.00",
                percentText: "67%",
                recordsText: "2 records",
                colorIndex: 0
            ),
            ChartsPDFReport.BreakdownItem(
                id: "americano",
                name: "Americano",
                valueText: "$350.00",
                percentText: "33%",
                recordsText: "1 record",
                colorIndex: 1
            )
        ]
        return ChartsPDFReport(
            documentTitle: "Coffee Report",
            periodTitle: "April 2026",
            activeFilterTexts: ["Espresso"],
            generatedAtText: "Generated 9 May 2026",
            summary: summary,
            breakdownTitle: "By Drink",
            breakdown: breakdown,
            records: records
        )
    }

    // MARK: - Output validity

    func test_render_producesValidPDFData() {
        let report = makeReport(recordCount: 3)
        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        XCTAssertFalse(data.isEmpty)
        XCTAssertNotNil(PDFDocument(data: data))
    }

    func test_render_metadataCarriesDocumentTitle() {
        let report = makeReport(recordCount: 1)
        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        let pdf = PDFDocument(data: data)!
        let attributes = pdf.documentAttributes ?? [:]
        let title = attributes[PDFDocumentAttribute.titleAttribute] as? String
        XCTAssertEqual(title, "Coffee Report")
    }

    // MARK: - Page count invariants

    func test_pageCount_emptyRecords_isCoverOnly() {
        let report = makeReport(recordCount: 0)
        XCTAssertEqual(ChartsPDFRenderer.computeTotalPages(report: report), 1)

        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 1)
    }

    func test_pageCount_oneFullChunkOfRecords_isTwoPages() {
        // recordsPerPage records → 1 cover + 1 records page = 2.
        let report = makeReport(recordCount: ChartsPDFRenderer.Layout.recordsPerPage)
        XCTAssertEqual(ChartsPDFRenderer.computeTotalPages(report: report), 2)

        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 2)
    }

    func test_pageCount_chunkPlusOne_addsAnotherPage() {
        let report = makeReport(recordCount: ChartsPDFRenderer.Layout.recordsPerPage + 1)
        XCTAssertEqual(ChartsPDFRenderer.computeTotalPages(report: report), 3)

        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 3)
    }

    func test_pageCount_largeRecordSet_paginatesCorrectly() {
        // 100 records / 22 per page = 5 records pages → 6 total.
        let report = makeReport(recordCount: 100)
        let expectedRecordPages = Int(
            ceil(Double(100) / Double(ChartsPDFRenderer.Layout.recordsPerPage))
        )
        XCTAssertEqual(
            ChartsPDFRenderer.computeTotalPages(report: report),
            1 + expectedRecordPages
        )

        let data = ChartsPDFRenderer.render(report: report, donutImage: nil)
        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 1 + expectedRecordPages)
    }

    func test_render_withDonutImage_producesValidPDF() {
        // Tiny stub image — exercises the donut-paint code path
        // without depending on ImageRenderer / SwiftUI.
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10))
        let image = renderer.image { ctx in
            UIColor.brown.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let report = makeReport(recordCount: 5)
        let data = ChartsPDFRenderer.render(report: report, donutImage: image)
        XCTAssertNotNil(PDFDocument(data: data))
    }

    // MARK: - Chunking

    func test_chunked_partitionsExactly() {
        let parts = ChartsPDFRenderer.chunked([1, 2, 3, 4, 5], into: 2)
        XCTAssertEqual(parts, [[1, 2], [3, 4], [5]])
    }

    func test_chunked_emptyInput_producesEmptyOutput() {
        let parts: [[Int]] = ChartsPDFRenderer.chunked([], into: 5)
        XCTAssertTrue(parts.isEmpty)
    }

    func test_chunked_zeroSize_returnsSingleChunk() {
        // Defensive: non-positive page sizes are treated as
        // "everything in one chunk" rather than a divide-by-zero.
        let parts = ChartsPDFRenderer.chunked([1, 2, 3], into: 0)
        XCTAssertEqual(parts.count, 1)
        XCTAssertEqual(parts.first, [1, 2, 3])
    }
}

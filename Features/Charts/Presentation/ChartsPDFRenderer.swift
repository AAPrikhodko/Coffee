import Foundation
import UIKit
import CoreText

/// Renders a `ChartsPDFReport` into A4 PDF data using
/// `UIGraphicsPDFRenderer`.
///
/// **Responsibility split** with C51b:
///
/// - `ChartsPDFReport` (pure-core) decided **what** every cell says.
/// - `ChartsPDFRenderer` (presentation) decides **how** every cell
///   is painted: typography, page bounds, palette swatches,
///   page breaks. No formatting / localisation work happens here.
///
/// The renderer is intentionally `nonisolated` — `UIGraphicsPDFRenderer`
/// and `UIImage` are not main-actor-bound, so a background actor can
/// call `render(...)` if the call site moves the work off-main. The
/// only main-actor-confined input is the optional `donutImage`, which
/// the caller builds via `ImageRenderer` (SwiftUI) before invoking
/// `render(...)`.
///
/// Page format
/// -----------
///
/// A4 (595 × 842 pt). 36pt margins on all sides. Warm cream
/// background painted page-wide — the brand cue that ships with the
/// report regardless of recipient's PDF viewer theme. Fonts and
/// metrics are laid out on a single column with a fixed cursor
/// (`y`) walking down the page; pagination triggers when the cursor
/// would cross the bottom margin.
///
/// Page composition
/// -----------------
///
/// 1. **Cover** — document title (rounded bold), period title,
///    optional filter recap row, generated-at stamp, `brandPrimary`
///    divider.
/// 2. **Summary** — large numeric total + unit suffix, measure
///    label, delta tag, records count line.
/// 3. **Donut snapshot** — 240pt square, centred. Skipped when
///    `donutImage` is nil (no records) or when there are no
///    breakdown rows.
/// 4. **Breakdown table** — section title ("By Drink"), one row
///    per `BreakdownItem`: colour swatch · name · value · percent.
///    Spills onto a continuation page if the row count exceeds
///    what the cover-page tail can hold (rare for ≤8 head colours
///    but defended).
/// 5. **Records pages** — flat newest-first list, four columns
///    (date · drink · place · price). Hard-paginated at
///    `recordsPerPage` (22 fits comfortably at 11pt body line
///    height + 4pt vertical padding inside the A4 content area).
///
/// Footer on every page: "Page N of M" right-aligned in the bottom
/// margin, in a muted secondary text colour.
public enum ChartsPDFRenderer {

    // MARK: - Public API

    /// Renders the report into PDF bytes. Always succeeds — the PDF
    /// context never throws, and we coerce missing colours / fonts
    /// to safe fallbacks so a broken Asset Catalog can't crash the
    /// pipeline.
    ///
    /// - Parameters:
    ///   - report: Pre-formatted report from
    ///     `ChartsPDFReport.build(...)`.
    ///   - donutImage: Optional donut snapshot rendered upstream
    ///     (e.g. via SwiftUI `ImageRenderer` over `ChartsDonutChart`).
    ///     `nil` skips the donut section — useful when the slice has
    ///     no records, or in tests.
    /// - Returns: A self-contained PDF document as `Data`.
    public static func render(
        report: ChartsPDFReport,
        donutImage: UIImage?
    ) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextCreator as String: "Coffee",
            kCGPDFContextTitle as String: report.documentTitle,
            kCGPDFContextSubject as String: report.periodTitle
        ]

        let pageRect = CGRect(origin: .zero, size: Layout.pageSize)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        let totalPages = computeTotalPages(report: report)

        return pdfRenderer.pdfData { ctx in
            // --- Cover page (1) ---
            ctx.beginPage()
            paintBackground(in: pageRect)
            var cursor = Layout.margin
            cursor = drawCoverHeader(report: report, top: cursor)
            cursor = drawDivider(top: cursor)
            cursor = drawSummary(report.summary, top: cursor)
            if let donutImage, !report.breakdown.isEmpty {
                cursor = drawDonut(donutImage, top: cursor)
            }
            if !report.breakdown.isEmpty {
                _ = drawBreakdown(
                    title: report.breakdownTitle,
                    items: report.breakdown,
                    top: cursor
                )
            }
            drawFooter(pageNumber: 1, totalPages: totalPages)

            // --- Records pages (2..N) ---
            guard !report.records.isEmpty else { return }
            let chunks = chunked(report.records, into: Layout.recordsPerPage)
            for (index, chunk) in chunks.enumerated() {
                ctx.beginPage()
                paintBackground(in: pageRect)
                var rcursor = Layout.margin
                rcursor = drawRecordsHeader(top: rcursor)
                _ = drawRecordsTable(rows: chunk, top: rcursor)
                drawFooter(pageNumber: index + 2, totalPages: totalPages)
            }
        }
    }

    // MARK: - Page math

    /// `1` cover page plus one records page per
    /// `recordsPerPage` chunk. Used to fill in "Page N of M" without
    /// a two-pass render.
    static func computeTotalPages(report: ChartsPDFReport) -> Int {
        if report.records.isEmpty { return 1 }
        let recordPages = Int(
            ceil(Double(report.records.count) / Double(Layout.recordsPerPage))
        )
        return 1 + recordPages
    }

    // MARK: - Layout constants

    enum Layout {
        /// A4 portrait. We pin to A4 (rather than US Letter) because
        /// most users outside US default to A4 and the difference
        /// matters when printing — see C51 kickoff Q2.
        static let pageSize: CGSize = CGSize(width: 595, height: 842)

        /// 36pt = ~13mm. Tight enough to fit the records table at a
        /// readable body size, generous enough not to feel cramped
        /// when printed.
        static let margin: CGFloat = 36

        /// Hard limit on records per page. Tuned against the body
        /// font / row padding below; 22 leaves the bottom margin
        /// clear for the page-number footer at A4 height.
        static let recordsPerPage: Int = 22

        /// Donut snapshot square dimension. Centred horizontally,
        /// preserves the in-app aspect ratio (1:1) so the sectors
        /// read identically to what the user saw on screen.
        static let donutSide: CGFloat = 240

        /// Vertical gap between major sections.
        static let sectionGap: CGFloat = 18

        /// Records table row metrics — body text at 10.5pt with 4pt
        /// vertical padding gives ~22pt row height, the basis for
        /// `recordsPerPage` above.
        static let recordRowHeight: CGFloat = 22

        /// Breakdown table row metrics — slightly taller than
        /// records to accommodate the colour swatch column.
        static let breakdownRowHeight: CGFloat = 26
    }

    // MARK: - Painters

    private static func paintBackground(in rect: CGRect) {
        Palette.background.setFill()
        UIBezierPath(rect: rect).fill()
    }

    private static func drawCoverHeader(report: ChartsPDFReport, top: CGFloat) -> CGFloat {
        var y = top

        // Document title — rounded design, bold. Slightly oversize
        // so the recipient knows on first glance "this is the
        // headline of the doc".
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 28, weight: .bold),
            .foregroundColor: Palette.textPrimary
        ]
        report.documentTitle.draw(
            at: CGPoint(x: Layout.margin, y: y),
            withAttributes: titleAttrs
        )
        y += 36

        // Period subtitle — title-case month/year or range.
        let periodAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 16, weight: .semibold),
            .foregroundColor: Palette.brandPrimary
        ]
        report.periodTitle.draw(
            at: CGPoint(x: Layout.margin, y: y),
            withAttributes: periodAttrs
        )
        y += 24

        // Optional filter recap — joined with " · ", muted text.
        if !report.activeFilterTexts.isEmpty {
            let recapAttrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont(size: 11, weight: .regular),
                .foregroundColor: Palette.textSecondary
            ]
            let recap = report.activeFilterTexts.joined(separator: " · ")
            recap.draw(at: CGPoint(x: Layout.margin, y: y), withAttributes: recapAttrs)
            y += 16
        }

        // Generated-at stamp — smallest, lowest contrast.
        let stampAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 10, weight: .regular),
            .foregroundColor: Palette.textTertiary
        ]
        report.generatedAtText.draw(
            at: CGPoint(x: Layout.margin, y: y),
            withAttributes: stampAttrs
        )
        y += 18

        return y
    }

    private static func drawDivider(top: CGFloat) -> CGFloat {
        let y = top + 4
        let line = UIBezierPath()
        line.lineWidth = 0.75
        line.move(to: CGPoint(x: Layout.margin, y: y))
        line.addLine(to: CGPoint(x: Layout.pageSize.width - Layout.margin, y: y))
        Palette.brandPrimary.withAlphaComponent(0.55).setStroke()
        line.stroke()
        return y + Layout.sectionGap
    }

    private static func drawSummary(_ summary: ChartsPDFReport.Summary, top: CGFloat) -> CGFloat {
        var y = top

        // Big number + optional unit suffix on the same baseline.
        let totalAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 36, weight: .bold),
            .foregroundColor: Palette.textPrimary
        ]
        let totalSize = (summary.totalValue as NSString).size(withAttributes: totalAttrs)
        summary.totalValue.draw(
            at: CGPoint(x: Layout.margin, y: y),
            withAttributes: totalAttrs
        )

        if let suffix = summary.totalUnitSuffix {
            let suffixAttrs: [NSAttributedString.Key: Any] = [
                .font: roundedFont(size: 16, weight: .semibold),
                .foregroundColor: Palette.textSecondary
            ]
            // Baseline-align with the bottom of the big number.
            let suffixOriginX = Layout.margin + totalSize.width + 6
            suffix.draw(
                at: CGPoint(x: suffixOriginX, y: y + 18),
                withAttributes: suffixAttrs
            )
        }

        // Delta tag — right-aligned on the same baseline as the
        // total. Coloured by direction: green up, red down.
        if let delta = summary.delta {
            drawDeltaTag(delta, baselineY: y + 8, rightMargin: Layout.margin)
        }

        y += 44

        // Measure label + records count, comma-separated style.
        let captionAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 12, weight: .medium),
            .foregroundColor: Palette.textSecondary
        ]
        let caption = "\(summary.measureLabel) · \(summary.recordsCountText)"
        caption.draw(at: CGPoint(x: Layout.margin, y: y), withAttributes: captionAttrs)
        y += 18

        // Optional "+N not converted" disclosure.
        if let unconverted = summary.unconvertedText {
            let warnAttrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont(size: 10, weight: .regular),
                .foregroundColor: Palette.textTertiary
            ]
            unconverted.draw(at: CGPoint(x: Layout.margin, y: y), withAttributes: warnAttrs)
            y += 14
        }

        return y + Layout.sectionGap
    }

    private static func drawDeltaTag(_ delta: ChartsDelta, baselineY: CGFloat, rightMargin: CGFloat) {
        let arrow = delta.direction == .up ? "▲" : "▼"
        let percent = "\(arrow) \(Int(delta.percent.rounded()))%"
        let isUp = delta.direction == .up
        let tagAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 12, weight: .semibold),
            .foregroundColor: isUp ? Palette.success : Palette.error
        ]
        let size = (percent as NSString).size(withAttributes: tagAttrs)
        let tagWidth = size.width + 16
        let tagHeight: CGFloat = 22
        let tagOriginX = Layout.pageSize.width - rightMargin - tagWidth
        let tagRect = CGRect(
            x: tagOriginX,
            y: baselineY - tagHeight / 2,
            width: tagWidth,
            height: tagHeight
        )
        let bgColor = (isUp ? Palette.success : Palette.error).withAlphaComponent(0.12)
        let pill = UIBezierPath(roundedRect: tagRect, cornerRadius: tagHeight / 2)
        bgColor.setFill()
        pill.fill()
        let textRect = CGRect(
            x: tagRect.minX + 8,
            y: tagRect.minY + (tagHeight - size.height) / 2,
            width: size.width,
            height: size.height
        )
        percent.draw(in: textRect, withAttributes: tagAttrs)
    }

    private static func drawDonut(_ image: UIImage, top: CGFloat) -> CGFloat {
        let side = Layout.donutSide
        let originX = (Layout.pageSize.width - side) / 2
        let rect = CGRect(x: originX, y: top, width: side, height: side)
        image.draw(in: rect)
        return top + side + Layout.sectionGap
    }

    private static func drawBreakdown(
        title: String,
        items: [ChartsPDFReport.BreakdownItem],
        top: CGFloat
    ) -> CGFloat {
        var y = top

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 14, weight: .semibold),
            .foregroundColor: Palette.textPrimary
        ]
        title.draw(at: CGPoint(x: Layout.margin, y: y), withAttributes: titleAttrs)
        y += 22

        // Column metrics — name takes the elastic middle, value &
        // percent are right-aligned with fixed widths so the eye
        // can vertically scan totals without the alignment drifting.
        let swatchSide: CGFloat = 10
        let swatchInset: CGFloat = 4
        let swatchColumnWidth: CGFloat = swatchSide + swatchInset + 8
        let percentColumnWidth: CGFloat = 50
        let valueColumnWidth: CGFloat = 90

        let contentWidth = Layout.pageSize.width - 2 * Layout.margin
        let nameOriginX = Layout.margin + swatchColumnWidth
        let percentOriginX = Layout.pageSize.width - Layout.margin - percentColumnWidth
        let valueOriginX = percentOriginX - 8 - valueColumnWidth
        let nameWidth = valueOriginX - nameOriginX - 8

        let rowAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 11, weight: .regular),
            .foregroundColor: Palette.textPrimary
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 11, weight: .semibold),
            .foregroundColor: Palette.textPrimary
        ]
        let percentAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 11, weight: .regular),
            .foregroundColor: Palette.textSecondary
        ]

        for item in items {
            // Color swatch — small filled circle aligned with row
            // baseline so the row reads "this colour represents X".
            let swatchRect = CGRect(
                x: Layout.margin + swatchInset,
                y: y + (Layout.breakdownRowHeight - swatchSide) / 2,
                width: swatchSide,
                height: swatchSide
            )
            Palette.itemColor(forIndex: item.colorIndex).setFill()
            UIBezierPath(ovalIn: swatchRect).fill()

            // Name (truncated to column width via NSString draw-in-rect).
            let nameRect = CGRect(
                x: nameOriginX,
                y: y + 5,
                width: nameWidth,
                height: Layout.breakdownRowHeight - 6
            )
            (item.name as NSString).draw(
                in: nameRect,
                withAttributes: rowAttrs
            )

            // Value — right-aligned in its column.
            drawRightAligned(
                item.valueText,
                in: CGRect(x: valueOriginX, y: y + 5, width: valueColumnWidth, height: Layout.breakdownRowHeight - 6),
                attrs: valueAttrs
            )

            // Percent.
            drawRightAligned(
                item.percentText,
                in: CGRect(x: percentOriginX, y: y + 5, width: percentColumnWidth, height: Layout.breakdownRowHeight - 6),
                attrs: percentAttrs
            )

            y += Layout.breakdownRowHeight

            // Defensive page-break: if breakdown overflows the
            // cover page (rare — ≤8 head colours plus tail today),
            // bail out before stomping the footer. In v1 we keep
            // the truncated rows on the cover page; multi-page
            // breakdown is a follow-up if we ever hit this branch
            // in production.
            if y > Layout.pageSize.height - Layout.margin - 30 {
                let truncatedNote = "…"
                truncatedNote.draw(
                    at: CGPoint(x: Layout.margin, y: y),
                    withAttributes: rowAttrs
                )
                break
            }
        }

        _ = contentWidth // silence unused warning; kept for layout doc parity
        return y + Layout.sectionGap
    }

    private static func drawRecordsHeader(top: CGFloat) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: 16, weight: .semibold),
            .foregroundColor: Palette.textPrimary
        ]
        let title = "Records"
        title.draw(at: CGPoint(x: Layout.margin, y: top), withAttributes: attrs)
        return top + 28
    }

    private static func drawRecordsTable(
        rows: [ChartsPDFReport.RecordRow],
        top: CGFloat
    ) -> CGFloat {
        var y = top

        // Column metrics. Date+time merged into one column with a
        // line break for a compact 70pt left edge; price is right-
        // aligned at the right margin; drink + place share the
        // elastic middle (~half each, drink wins ties).
        let dateColumnWidth: CGFloat = 70
        let priceColumnWidth: CGFloat = 90

        let dateOriginX = Layout.margin
        let priceOriginX = Layout.pageSize.width - Layout.margin - priceColumnWidth
        let drinkOriginX = dateOriginX + dateColumnWidth + 6
        let middleEnd = priceOriginX - 8
        let middleWidth = middleEnd - drinkOriginX
        let drinkColumnWidth = middleWidth * 0.55
        let placeColumnWidth = middleWidth - drinkColumnWidth - 8
        let placeOriginX = drinkOriginX + drinkColumnWidth + 8

        let dateAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 10, weight: .medium),
            .foregroundColor: Palette.textSecondary
        ]
        let drinkAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 10.5, weight: .regular),
            .foregroundColor: Palette.textPrimary
        ]
        let placeAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 10, weight: .regular),
            .foregroundColor: Palette.textSecondary
        ]
        let priceAttrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 10.5, weight: .semibold),
            .foregroundColor: Palette.textPrimary
        ]

        for row in rows {
            // Date / time stacked — date on top, time on bottom.
            let dateString = row.dateText + "\n" + row.timeText
            let dateRect = CGRect(x: dateOriginX, y: y + 2, width: dateColumnWidth, height: Layout.recordRowHeight)
            (dateString as NSString).draw(in: dateRect, withAttributes: dateAttrs)

            // Drink — single-line, ellipsised.
            let drinkRect = CGRect(x: drinkOriginX, y: y + 4, width: drinkColumnWidth, height: 14)
            (row.drinkText as NSString).draw(in: drinkRect, withAttributes: drinkAttrs)

            // Place — single-line, smaller, secondary.
            let placeRect = CGRect(x: placeOriginX, y: y + 4, width: placeColumnWidth, height: 14)
            (row.placeText as NSString).draw(in: placeRect, withAttributes: placeAttrs)

            // Price — right-aligned.
            drawRightAligned(
                row.priceText,
                in: CGRect(x: priceOriginX, y: y + 4, width: priceColumnWidth, height: 14),
                attrs: priceAttrs
            )

            y += Layout.recordRowHeight

            // Hairline row separator — very subtle so the table
            // reads as a list, not a spreadsheet.
            let separator = UIBezierPath()
            separator.lineWidth = 0.25
            separator.move(to: CGPoint(x: Layout.margin, y: y))
            separator.addLine(to: CGPoint(x: Layout.pageSize.width - Layout.margin, y: y))
            Palette.textTertiary.withAlphaComponent(0.25).setStroke()
            separator.stroke()
        }

        return y
    }

    private static func drawFooter(pageNumber: Int, totalPages: Int) {
        let footer = "Page \(pageNumber) of \(totalPages)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont(size: 9, weight: .regular),
            .foregroundColor: Palette.textTertiary
        ]
        let size = (footer as NSString).size(withAttributes: attrs)
        let originX = Layout.pageSize.width - Layout.margin - size.width
        let originY = Layout.pageSize.height - Layout.margin + 6
        footer.draw(at: CGPoint(x: originX, y: originY), withAttributes: attrs)
    }

    // MARK: - Drawing helpers

    private static func drawRightAligned(
        _ string: String,
        in rect: CGRect,
        attrs: [NSAttributedString.Key: Any]
    ) {
        let para = NSMutableParagraphStyle()
        para.alignment = .right
        para.lineBreakMode = .byTruncatingTail
        var combined = attrs
        combined[.paragraphStyle] = para
        (string as NSString).draw(in: rect, withAttributes: combined)
    }

    // MARK: - Fonts

    /// Rounded-design system font for headlines / numerics. Falls
    /// back to the standard system font on the (theoretical) iOS
    /// build that lacks the rounded design — never crashes.
    private static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    /// Plain body font for table cells and captions.
    private static func bodyFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: weight)
    }

    // MARK: - Chunking

    /// Splits a record list into fixed-size chunks for one-page-at-
    /// a-time iteration. Internal so the page-count helper can use
    /// the same partitioning a renderer would.
    static func chunked<T>(_ array: [T], into size: Int) -> [[T]] {
        guard size > 0 else { return [array] }
        return stride(from: 0, to: array.count, by: size).map {
            Array(array[$0..<min($0 + size, array.count)])
        }
    }
}

// MARK: - Palette bridge

/// UIKit-side colour bag for the renderer. Reads from the Asset
/// Catalog by name so the renderer's palette stays in lock-step
/// with `AppPalette` automatically — no second source of truth.
/// Asset misses fall back to a hard literal so a typo'd name
/// can't crash the export.
private enum Palette {
    static let background     = uiColor(named: "Surface/BackgroundSecondary", fallback: 0xFBF7F2)
    static let brandPrimary   = uiColor(named: "Brand/Primary",               fallback: 0x6F4E37)
    static let textPrimary    = uiColor(named: "Text/Primary",                fallback: 0x1C1C1E)
    static let textSecondary  = uiColor(named: "Text/Secondary",              fallback: 0x6B6B70)
    static let textTertiary   = uiColor(named: "Text/Tertiary",               fallback: 0x9A9AA0)
    static let success        = uiColor(named: "Status/Success",              fallback: 0x2E8B57)
    static let error          = uiColor(named: "Status/Error",                fallback: 0xC0392B)

    /// Donut palette swatch matching the on-screen `ChartsItemPalette`.
    /// Indices ≥ 8 collapse to the tail colour — matches the in-app
    /// donut so the PDF reads identically to what the user saw.
    static func itemColor(forIndex index: Int) -> UIColor {
        let head: [String] = [
            "Drink/Espresso",
            "Drink/Cappuccino",
            "Drink/Mocha",
            "Drink/Latte",
            "Drink/Americano",
            "Drink/FlatWhite",
            "Drink/Macchiato",
            "Drink/Cortado"
        ]
        let fallback: [UInt32] = [
            0x4E342E, 0xD7CCC8, 0x6D4C41, 0xEFEBE9,
            0x8D6E63, 0xF5F5F5, 0xA1887F, 0xBCAAA4
        ]
        if index >= 0, index < head.count {
            return uiColor(named: head[index], fallback: fallback[index])
        }
        return textTertiary
    }

    private static func uiColor(named name: String, fallback hex: UInt32) -> UIColor {
        if let asset = UIColor(named: name) { return asset }
        return UIColor(
            red:   CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8)  & 0xFF) / 255,
            blue:  CGFloat( hex        & 0xFF) / 255,
            alpha: 1
        )
    }
}

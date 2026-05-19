import SwiftUI
import Charts

/// Detail-sheet mini-visualisations for Home v2 insights (C72).
///
/// Why an enum + dispatcher view (and not 4 separate top-level views)
/// ------------------------------------------------------------------
///
/// `HomeInsightContentBuilder.DetailContent` already speaks in pure-
/// data shapes (`LocalizedStringKey`, `Text`, plain `Int`s). Carrying
/// a typed enum payload for the chart keeps that contract — the
/// detail-sheet only knows "render an optional chart"; it doesn't
/// import Swift Charts directly and stays trivially equatable /
/// snapshotable. Sub-views (donut / heatmap / histogram / sparkline)
/// stay nested inside this file because they're never used outside
/// `HomeInsightChartView` and would otherwise litter the Home folder
/// with single-purpose chart primitives.
///
/// Why "only 4 of 9 insights get a chart"
/// --------------------------------------
///
/// Insights split into three buckets by C72 scope (see phase-status):
///
/// 1. **Tier 1+2 (4)** — `favouriteDrink`, `currentStreak`,
///    `timeOfDayPattern`, `lifetime`. Each has an aggregate shape
///    that's faster to read as a picture than as numbers. These get
///    charts in their detail sheets.
/// 2. **Tier 3 (3)** — `favouriteCity`, `favouritePlaceType`,
///    `bestRatedDrink`. Could be visualised but the chart wouldn't
///    add information the bullets don't already convey. Deferred.
/// 3. **Not visualisable (2)** — `biggestSpend`, `latestSip`.
///    Single-record insights; no aggregate to plot.
///
/// Adding a chart for an insight in (2) or (3) later just means a
/// new case in `HomeInsightChart` + a `chart:` argument in the
/// builder — the sheet layout absorbs it without code changes.
///
/// Why pre-computed payloads (not "pass the records")
/// --------------------------------------------------
///
/// `HomeInsightEvaluator` already did the windowing work for the
/// rule itself (counting days for the streak, bucketing time-of-day
/// for the pattern). Threading the same data through the payload
/// lets the chart render off a `[Int]` instead of re-bucketing
/// records inside SwiftUI's body — saves a recompute every
/// re-layout and keeps the view test-friendly (pure value input,
/// no calendar dependency).
public enum HomeInsightChart: Equatable, Sendable {

    /// Three-slice donut for `favouriteDrink`: top + runner-up +
    /// "Other" (the long tail). All counts are absolute (cups), the
    /// view normalises internally. A `runnerUpCount` of zero or a
    /// nil `runnerUpLabel` simply collapses to a two-slice donut.
    case donut(
        topCount: Int,
        topLabel: String,
        runnerUpCount: Int,
        runnerUpLabel: String?,
        otherCount: Int
    )

    /// 14-day activity heatmap for `currentStreak`. Each `Int` is
    /// the number of cups logged that day; `cupsPerDay.count` is
    /// expected to be `HomeInsightEvaluator.heatmapWindowDays`
    /// (14) but the view degrades safely for shorter arrays.
    /// Element order is oldest-first → newest-last.
    case heatmap(cupsPerDay: [Int])

    /// 3-bar histogram for `timeOfDayPattern` — one bar per bucket
    /// in `TimeOfDayBucket.allCases` order (morning, afternoon,
    /// evening). All three counts are always carried (zero is a
    /// valid value), so the view can lay out symmetric columns
    /// even when one bucket is empty.
    case histogram(
        morningCount: Int,
        afternoonCount: Int,
        eveningCount: Int
    )

    /// 12-month cup-count sparkline for long-term `lifetime`
    /// (≥ 90 days of history). Oldest first → newest last; expected
    /// length is `HomeInsightEvaluator.sparklineWindowMonths` (12).
    /// `peakIndex` marks the highest-count month (rendered as a
    /// `PointMark`); `peakLabel` is the pre-formatted "May 2026"
    /// string the caption shows; `avgPerActiveMonth` powers the
    /// second caption line.
    case sparklineMonthly(
        monthlyCounts: [Int],
        peakIndex: Int,
        peakLabel: String,
        avgPerActiveMonth: Double
    )

    /// 30-day daily-bar fallback for brand-new `lifetime` users
    /// (< 90 days of history). Oldest first → newest last; expected
    /// length is `HomeInsightEvaluator.sparklineWindowDays` (30).
    /// Renders as squat bar marks so the chart reads as a chart even
    /// with two or three populated days.
    case sparklineDaily(cupsPerDay: [Int])
}

// MARK: - Dispatcher view

/// Renders a `HomeInsightChart` value into one of four pure SwiftUI
/// sub-views. Sized as a fixed-height tile (no internal scroll),
/// padding-free so the caller controls horizontal insets — keeps the
/// sheet layout in one place.
public struct HomeInsightChartView: View {

    public let chart: HomeInsightChart

    public init(chart: HomeInsightChart) {
        self.chart = chart
    }

    /// Tile height. Matches Apple Health's per-metric detail tile
    /// (~140pt) — large enough to read the shape from arm's length,
    /// small enough to keep the chart subordinate to the narrative
    /// rows below it.
    public static let tileHeight: CGFloat = 140

    public var body: some View {
        Group {
            switch chart {
            case let .donut(topCount, topLabel, runnerUpCount, runnerUpLabel, otherCount):
                HomeInsightDonutChart(
                    topCount: topCount,
                    topLabel: topLabel,
                    runnerUpCount: runnerUpCount,
                    runnerUpLabel: runnerUpLabel,
                    otherCount: otherCount
                )

            case let .heatmap(cupsPerDay):
                HomeInsightHeatmapChart(cupsPerDay: cupsPerDay)

            case let .histogram(morning, afternoon, evening):
                HomeInsightHistogramChart(
                    morningCount: morning,
                    afternoonCount: afternoon,
                    eveningCount: evening
                )

            case let .sparklineMonthly(monthlyCounts, peakIndex, peakLabel, avg):
                HomeInsightSparklineChart(
                    monthlyCounts: monthlyCounts,
                    peakIndex: peakIndex,
                    peakLabel: peakLabel,
                    avgPerActiveMonth: avg
                )

            case let .sparklineDaily(cupsPerDay):
                HomeInsightSparklineDailyChart(cupsPerDay: cupsPerDay)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.tileHeight)
    }
}

// MARK: - Donut

/// Three-slice donut: top drink + runner-up + "Other". Brand-coloured
/// slices in descending opacity (1.0 / 0.55 / 0.20) so the eye reads
/// the dominance ranking without needing a legend; the labelled
/// legend underneath is for confirmation, not navigation.
private struct HomeInsightDonutChart: View {
    let topCount: Int
    let topLabel: String
    let runnerUpCount: Int
    let runnerUpLabel: String?
    let otherCount: Int

    private var slices: [Slice] {
        // Only include positive slices — Charts crashes on zero/
        // negative values and "0 cups of Latte" wouldn't read on a
        // donut anyway.
        var result: [Slice] = []
        if topCount > 0 {
            result.append(Slice(id: "top", label: topLabel, count: topCount, tone: 1.0))
        }
        if runnerUpCount > 0 {
            result.append(Slice(
                id: "runnerUp",
                label: runnerUpLabel ?? "",
                count: runnerUpCount,
                tone: 0.55
            ))
        }
        if otherCount > 0 {
            result.append(Slice(
                id: "other",
                label: NSLocalizedString(
                    "home.insights.chart.other",
                    comment: "Donut slice label for the long-tail of items beyond the top two"
                ),
                count: otherCount,
                tone: 0.20
            ))
        }
        return result
    }

    var body: some View {
        if slices.isEmpty {
            // Defensive: no cups → render nothing rather than a
            // crashing empty donut. The detail sheet's bullet rows
            // still anchor the screen.
            EmptyView()
        } else {
            HStack(spacing: AppSpacing.md) {
                Chart(slices) { slice in
                    SectorMark(
                        angle: .value("count", slice.count),
                        innerRadius: .ratio(0.62),
                        angularInset: 1.5
                    )
                    .cornerRadius(2)
                    .foregroundStyle(Color.app.brandPrimary.opacity(slice.tone))
                }
                .chartLegend(.hidden)
                .frame(width: HomeInsightChartView.tileHeight - 8,
                       height: HomeInsightChartView.tileHeight - 8)

                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    ForEach(slices) { slice in
                        legendRow(for: slice)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(donutAccessibilityLabel)
        }
    }

    @ViewBuilder
    private func legendRow(for slice: Slice) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Circle()
                .fill(Color.app.brandPrimary.opacity(slice.tone))
                .frame(width: 8, height: 8)
            Text(verbatim: slice.label)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: AppSpacing.xs)
            Text("home.insights.cups \(slice.count)")
                .font(.app.footnote.monospacedDigit())
                .foregroundStyle(Color.app.textSecondary)
        }
    }

    /// Plain-text VO summary: "Latte 14 cups, Cappuccino 8 cups,
    /// Other 5 cups" — the donut is read aloud as a single list so
    /// users with VoiceOver skip ring geometry and get the data.
    private var donutAccessibilityLabel: String {
        slices
            .map { "\($0.label) \($0.count)" }
            .joined(separator: ", ")
    }

    private struct Slice: Identifiable {
        let id: String
        let label: String
        let count: Int
        let tone: Double
    }
}

// MARK: - Heatmap

/// 14-day cups-per-day grid (2 rows × 7 columns, oldest top-left).
/// Each cell is a small rounded square coloured by intensity bucket:
/// brand-primary at 0.15 (no record), 0.40 (1 cup), 0.65 (2 cups),
/// 1.0 (3+ cups). The 4-step ramp mirrors GitHub's contribution
/// graph — discrete enough to read at a glance, fine enough to spot
/// the difference between a steady and a heavy day.
///
/// Empty-day opacity bumped from 0.08 → 0.15 in C72 polish v1: the
/// original was too faint to read as "this is a cell on a 0-cups
/// day" on light backgrounds — the grid lost its grid-shape and
/// read as a 7-wide row of active cells with floating gaps. 0.15
/// keeps zero-days visible without competing with the 1-cup tier.
///
/// Legend ("Less ▢ ▢ ▢ ▢ More") added in the same pass so the
/// colour-to-intensity mapping is self-documenting — matches the
/// GitHub contributions footer pattern users already recognise.
///
/// Hand-rolled (`LazyVGrid`) rather than Swift Charts because Charts
/// is line/bar/sector oriented; a calendar-shaped grid would fight
/// the framework's plotting axes.
private struct HomeInsightHeatmapChart: View {
    let cupsPerDay: [Int]

    /// Pinned at 7 (one column per weekday) so a 14-element input
    /// fills exactly two rows. Independent of the system calendar's
    /// `firstWeekday` — the cells aren't day-of-week aligned, they
    /// represent "N days ago" reading LTR top-to-bottom.
    private static let columns: Int = 7

    private static let cellSize: CGFloat = 16
    private static let cellSpacing: CGFloat = 6

    /// Opacity ramp shared between the grid cells and the legend
    /// swatches — single source of truth so they can never drift.
    /// Index = intensity tier; ramp[0] is the 0-cup tier.
    static let intensityRamp: [Double] = [0.15, 0.40, 0.65, 1.00]

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(
                        .fixed(Self.cellSize),
                        spacing: Self.cellSpacing
                    ),
                    count: Self.columns
                ),
                spacing: Self.cellSpacing
            ) {
                ForEach(Array(cupsPerDay.enumerated()), id: \.offset) { _, cups in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.app.brandPrimary.opacity(intensity(for: cups)))
                        .frame(width: Self.cellSize, height: Self.cellSize)
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: AppSpacing.sm) {
                Text("home.insights.chart.lastNDays \(cupsPerDay.count)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
                Spacer(minLength: AppSpacing.xs)
                legend
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heatmapAccessibilityLabel)
    }

    /// Inline "Less ▢ ▢ ▢ ▢ More" ramp. Four swatches mirror the
    /// four intensity tiers (0 / 1 / 2 / 3+ cups), oriented low →
    /// high, sandwiched between localised "Less" / "More" labels.
    /// Sized slightly smaller than the grid cells (12 vs 16) so the
    /// legend reads as supporting metadata, not a second row of data.
    private var legend: some View {
        HStack(spacing: 4) {
            Text("home.insights.chart.heatmap.legend.less")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textTertiary)
            ForEach(Self.intensityRamp.indices, id: \.self) { tierIndex in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.app.brandPrimary.opacity(Self.intensityRamp[tierIndex]))
                    .frame(width: 10, height: 10)
            }
            Text("home.insights.chart.heatmap.legend.more")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textTertiary)
        }
    }

    /// Maps a cup-count to a brand-primary opacity tier. Zero is
    /// kept non-zero so empty days don't disappear into the
    /// background — the grid stays a grid even on a no-activity
    /// fortnight.
    private func intensity(for cups: Int) -> Double {
        switch cups {
        case ..<1: return Self.intensityRamp[0]
        case 1:    return Self.intensityRamp[1]
        case 2:    return Self.intensityRamp[2]
        default:   return Self.intensityRamp[3]
        }
    }

    /// VO: "Activity over last 14 days: 7 days with coffee, 3 of
    /// them with multiple cups." Summarises the heatmap as a sentence
    /// rather than reading every cell.
    private var heatmapAccessibilityLabel: String {
        let activeDays = cupsPerDay.filter { $0 > 0 }.count
        let multiCupDays = cupsPerDay.filter { $0 >= 2 }.count
        return String(
            format: NSLocalizedString(
                "home.insights.chart.heatmap.a11y %lld %lld %lld",
                comment: "VO label for streak heatmap: <window days>, <active days>, <multi-cup days>"
            ),
            cupsPerDay.count, activeDays, multiCupDays
        )
    }
}

// MARK: - Histogram

/// 3-column histogram for the time-of-day pattern. Bars share the
/// same width and grow upward from a common baseline; the tallest
/// bar saturates to full brand-primary, the others to a softer 0.5
/// tone so the dominant bucket reads first. Bucket labels live under
/// each bar (reusing the existing `bucket.{morning,afternoon,evening}`
/// l10n keys).
private struct HomeInsightHistogramChart: View {
    let morningCount: Int
    let afternoonCount: Int
    let eveningCount: Int

    private var data: [(bucket: TimeOfDayBucket, count: Int)] {
        [
            (.morning, morningCount),
            (.afternoon, afternoonCount),
            (.evening, eveningCount)
        ]
    }

    private var maxCount: Int {
        max(morningCount, afternoonCount, eveningCount)
    }

    var body: some View {
        Chart {
            ForEach(data, id: \.bucket) { entry in
                BarMark(
                    x: .value("bucket", bucketShortLabel(entry.bucket)),
                    y: .value("count", entry.count)
                )
                .cornerRadius(4)
                .foregroundStyle(
                    Color.app.brandPrimary.opacity(
                        entry.count == maxCount && maxCount > 0 ? 1.0 : 0.45
                    )
                )
                .annotation(position: .top, alignment: .center, spacing: 2) {
                    Text("\(entry.count)")
                        .font(.app.footnote.monospacedDigit())
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic) { _ in
                AxisValueLabel()
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(histogramAccessibilityLabel)
    }

    /// Resolves the bucket's localized short name through the same
    /// xcstrings entry the tile primary uses
    /// (`home.insights.timeOfDayPattern.bucket.{morning|afternoon|evening}`).
    /// Inline `NSLocalizedString` rather than the `LocalizedStringKey`
    /// extension on `TimeOfDayBucket` because Swift Charts'
    /// `.value("bucket", ...)` needs a plain `String` for axis labels.
    private func bucketShortLabel(_ bucket: TimeOfDayBucket) -> String {
        NSLocalizedString(
            "home.insights.timeOfDayPattern.bucket.\(bucket.rawValue)",
            comment: "Histogram x-axis label for time-of-day bucket"
        )
    }

    private var histogramAccessibilityLabel: String {
        String(
            format: NSLocalizedString(
                "home.insights.chart.histogram.a11y %lld %lld %lld",
                comment: "VO label for time-of-day histogram: morning, afternoon, evening counts"
            ),
            morningCount, afternoonCount, eveningCount
        )
    }
}

// MARK: - Sparkline

/// 12-month cup-count sparkline (Apple Health long-term trend idiom).
/// Line + faint area fill, no axes, no grid — the shape is the signal.
/// One `PointMark` highlights the peak month so the user can pin the
/// "biggest month so far" without counting tick marks.
///
/// Two caption rows replace the old single "Last 12 months" line:
///
/// 1. Peak — "Peak: 14 cups in May 2026" (numbers monospaced)
/// 2. Avg  — "Average 7.2 cups / month (active months)"
///
/// Both come pre-formatted from the builder so the chart-view stays
/// locale-agnostic and re-renders are allocation-free.
private struct HomeInsightSparklineChart: View {
    let monthlyCounts: [Int]
    let peakIndex: Int
    let peakLabel: String
    let avgPerActiveMonth: Double

    private var points: [Point] {
        monthlyCounts.enumerated().map { Point(index: $0.offset, count: $0.element) }
    }

    private var peakCount: Int {
        guard monthlyCounts.indices.contains(peakIndex) else { return 0 }
        return monthlyCounts[peakIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Chart {
                ForEach(points) { point in
                    LineMark(
                        x: .value("month", point.index),
                        y: .value("cups", point.count)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.app.brandPrimary)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    AreaMark(
                        x: .value("month", point.index),
                        y: .value("cups", point.count)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color.app.brandPrimary.opacity(0.25),
                                Color.app.brandPrimary.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }

                if peakCount > 0 {
                    PointMark(
                        x: .value("month", peakIndex),
                        y: .value("cups", peakCount)
                    )
                    .symbolSize(64)
                    .foregroundStyle(Color.app.brandPrimary)
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text("\(peakCount)")
                            .font(.app.caption1.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.app.brandPrimary)
                    }
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartPlotStyle { plot in
                plot.background(Color.clear)
            }
            .frame(maxWidth: .infinity)

            // Two-line caption: peak + average. Wrapping in a
            // `VStack(alignment: .leading)` so both reads start at
            // the same column even when the second line is missing
            // (zero-history defensive case).
            VStack(alignment: .leading, spacing: 1) {
                Text("home.insights.chart.sparkline.peak \(peakCount) \(peakLabel)")
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
                Text("home.insights.chart.sparkline.avg \(avgString)")
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.textTertiary)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sparklineAccessibilityLabel)
    }

    /// "7.2" — single-decimal average, locale-aware separator.
    /// Static formatter to avoid per-redraw allocation.
    private var avgString: String {
        Self.avgFormatter.string(from: avgPerActiveMonth as NSNumber)
            ?? String(format: "%.1f", avgPerActiveMonth)
    }

    private static let avgFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return f
    }()

    private var sparklineAccessibilityLabel: String {
        let total = monthlyCounts.reduce(0, +)
        return String(
            format: NSLocalizedString(
                "home.insights.chart.sparkline.a11y %lld %lld %lld",
                comment: "VO label for sparkline: window months, total cups, peak month cups"
            ),
            monthlyCounts.count, total, peakCount
        )
    }

    private struct Point: Identifiable {
        let index: Int
        let count: Int
        var id: Int { index }
    }
}

// MARK: - Sparkline (daily fallback)

/// 30-day daily-bar sparkline. Shown for brand-new `lifetime` users
/// (< 90 days of history) where the monthly view would degenerate
/// into one or two lonely bars. Squat bar marks make the chart read
/// as a chart even with two or three populated days — line marks
/// would just be a horizontal segment.
///
/// Caption: "First N days" (shorter than the monthly caption — the
/// user already knows they're a new user, no need to apologise for
/// the chart).
private struct HomeInsightSparklineDailyChart: View {
    let cupsPerDay: [Int]

    private var bars: [Bar] {
        cupsPerDay.enumerated().map { Bar(index: $0.offset, count: $0.element) }
    }

    private var activeDays: Int {
        cupsPerDay.filter { $0 > 0 }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Chart {
                ForEach(bars) { bar in
                    BarMark(
                        x: .value("day", bar.index),
                        y: .value("cups", bar.count),
                        width: .ratio(0.55)
                    )
                    .cornerRadius(2)
                    .foregroundStyle(Color.app.brandPrimary.opacity(bar.count > 0 ? 1.0 : 0.0))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartPlotStyle { plot in
                plot.background(Color.clear)
            }
            .frame(maxWidth: .infinity)

            Text("home.insights.chart.sparkline.daily.caption \(cupsPerDay.count) \(activeDays)")
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            String(
                format: NSLocalizedString(
                    "home.insights.chart.sparkline.daily.a11y %lld %lld %lld",
                    comment: "VO label for daily sparkline: window days, active days, total cups"
                ),
                cupsPerDay.count, activeDays, cupsPerDay.reduce(0, +)
            )
        )
    }

    private struct Bar: Identifiable {
        let index: Int
        let count: Int
        var id: Int { index }
    }
}

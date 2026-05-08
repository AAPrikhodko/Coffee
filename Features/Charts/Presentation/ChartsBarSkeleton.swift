import SwiftUI

/// Pulsing horizontal-bar placeholder shown while the chart
/// view-model is loading its first records emit and the user is in
/// `.bar` chart mode.
///
/// Mirrors `ChartsDonutSkeleton`'s philosophy — same shape as the
/// real chart but emptied out, so the cold-launch fade-in reads as
/// "your bars are coming, not a different layout". The pulse uses
/// a single `@State` driving an `opacity` ping-pong, no `Timer` /
/// no `TimelineView` overhead. Apple Health Activity tab uses the
/// same trick on its bar-chart screens.
///
/// Why six rows
/// ------------
///
/// Six is the median number of items we see in real datasets
/// (drink types — 5–8, countries — 1–6, cities — 1–10). Renders
/// at ~60 % of the chart-area height regardless of how many real
/// items will land — the parent frames the skeleton at the same
/// height as the eventual chart, so the layout doesn't shift on
/// real data arrival.
struct ChartsBarSkeleton: View {

    @State private var pulseOn: Bool = false

    private static let rowCount: Int = 6

    /// Decreasing widths so the placeholder reads as "ranked bars"
    /// rather than a uniform grid — matches what the real bar
    /// chart will show (items sorted by value descending).
    private static let rowWidthFractions: [CGFloat] = [
        0.95, 0.78, 0.62, 0.46, 0.32, 0.20
    ]

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<Self.rowCount, id: \.self) { index in
                    skeletonRow(width: geo.size.width * Self.rowWidthFractions[index])
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .accessibilityLabel(Text("charts.bar.skeleton.accessibility"))
            .onAppear {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseOn.toggle()
                }
            }
        }
    }

    private func skeletonRow(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.app.textTertiary.opacity(pulseOn ? 0.30 : 0.18))
            .frame(width: width, height: 14)
    }
}

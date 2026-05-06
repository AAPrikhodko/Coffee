import SwiftUI

/// The chart card frame that hosts both the (eventual) donut/bar
/// and the centred hero info.
///
/// In **C43** the chart visualisation is intentionally absent — only
/// the hero text (big total + measure subtitle + record count) is
/// rendered, centred where the donut centre will sit in C45. The
/// donut/bar lands as an overlay/background of this card without
/// changing the surrounding layout.
///
/// Edge-peek (8 pt strips on either side)
/// --------------------------------------
///
/// The kickoff chose **arrow-nav + edge-peek** for period navigation:
/// the user uses the chevrons on `ChartsPeriodNavHeader`, but the
/// chart card hints that adjacent periods exist via 8 pt strips of
/// muted colour clinging to the card on each side. When the boundary
/// is reached (no previous / no next period), the corresponding
/// strip fades out — a quiet visual cue that nav is at an end.
///
/// We deliberately **don't** render miniature versions of the
/// adjacent charts here. The full carousel pattern (real previews
/// of prev/next) is a future polish; the static strip is a far
/// cheaper signal that meets the same UX intent.
struct ChartsHeroCard: View {

    let stats: ChartsStats
    let period: ChartsPeriod
    let isLoading: Bool
    let canGoPrev: Bool
    let canGoNext: Bool
    let locale: Locale

    init(
        stats: ChartsStats,
        period: ChartsPeriod,
        isLoading: Bool,
        canGoPrev: Bool,
        canGoNext: Bool,
        locale: Locale = .current
    ) {
        self.stats = stats
        self.period = period
        self.isLoading = isLoading
        self.canGoPrev = canGoPrev
        self.canGoNext = canGoNext
        self.locale = locale
    }

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            edgePeek(visible: canGoPrev)
            heroCard
            edgePeek(visible: canGoNext)
        }
        .padding(.horizontal, AppSpacing.lg)
    }

    // MARK: - Hero card

    private var heroCard: some View {
        VStack(spacing: AppSpacing.md) {
            if isLoading {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                heroInfo
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 240)
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.lg)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .appShadow(.soft)
    }

    @ViewBuilder
    private var heroInfo: some View {
        let display = ChartsTotalDisplay.format(stats: stats, locale: locale)
        VStack(spacing: AppSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text(display.value)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.app.textPrimary)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if let suffix = display.unitSuffix {
                    Text(suffix)
                        .font(.app.title3)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(display.valueAccessibility))

            Text(stats.measure.heroSubtitleKey)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)

            recordCountLine
        }
    }

    @ViewBuilder
    private var recordCountLine: some View {
        if stats.recordsInPeriod == 0 {
            Text("charts.records.none")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .padding(.top, AppSpacing.xs)
        } else {
            HStack(spacing: AppSpacing.sm) {
                Text("charts.records.count \(stats.recordsInPeriod)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                if stats.unconvertedRecordsCount > 0 {
                    Text("charts.records.unconverted \(stats.unconvertedRecordsCount)")
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.warning)
                }
            }
            .padding(.top, AppSpacing.xs)
        }
    }

    // MARK: - Edge-peek

    private func edgePeek(visible: Bool) -> some View {
        AppShape.sm
            .fill(Color.app.backgroundSecondary)
            .frame(width: 8, height: 240)
            .opacity(visible ? 1 : 0)
            .accessibilityHidden(true)
    }
}

// MARK: - ChartsMeasure UI metadata

extension ChartsMeasure {
    /// Subtitle shown under the big number ("Spent in this period",
    /// "Cups recorded", "Litres consumed"). Localised; the period
    /// chip carries the actual time-frame label.
    var heroSubtitleKey: LocalizedStringKey {
        switch self {
        case .spent:  return "charts.hero.subtitle.spent"
        case .cups:   return "charts.hero.subtitle.cups"
        case .liters: return "charts.hero.subtitle.liters"
        }
    }
}

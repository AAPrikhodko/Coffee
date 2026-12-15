import SwiftUI

/// Detail sheet for a single Home v2 insight (C70 baseline; R1 layout
/// + anchored Close introduced in C72 polish v1; three-zone layout
/// in C72 polish v3.1).
private struct DetailHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

public struct HomeInsightDetailSheet: View {

    @Environment(\.dismiss) private var dismiss
    @State private var showsDescriptionInfo = false
    @State private var measuredHeaderHeight: CGFloat = 0

    public let content: HomeInsightContentBuilder.DetailContent
    public let drinkTypeName: (String) -> String?

    public init(
        content: HomeInsightContentBuilder.DetailContent,
        drinkTypeName: @escaping (String) -> String? = { _ in nil }
    ) {
        self.content = content
        self.drinkTypeName = drinkTypeName
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        headerZone
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: DetailHeaderHeightKey.self,
                                        value: proxy.size.height
                                    )
                                }
                            )

                        if hasBodyContent {
                            bodyZone
                                .frame(
                                    minHeight: bodyZoneMinHeight(
                                        in: geometry.size.height
                                    ),
                                    alignment: .top
                                )
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onPreferenceChange(DetailHeaderHeightKey.self) { height in
                    measuredHeaderHeight = height
                }

                closeButton
            }
        }
        .background(Color.app.sheetBackground)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.sheetBackground)
    }

    /// Fills the sheet between the header and Close so the secondary
    /// band reads as one continuous zone (C72 polish v3.2).
    private func bodyZoneMinHeight(in totalHeight: CGFloat) -> CGFloat {
        max(
            0,
            totalHeight
                - measuredHeaderHeight
                - closeZoneHeight
                - AppSpacing.md
        )
    }

    private var closeZoneHeight: CGFloat {
        50 + AppSpacing.md * 2
    }

    private var hasBodyContent: Bool {
        content.chart != nil
            || !(content.topSpendEntries?.isEmpty ?? true)
            || !content.stats.isEmpty
    }

    // MARK: - Zone 1 — header

    private var headerZone: some View {
        heroHeader
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.xl)
            .padding(.bottom, AppSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.app.sheetBackground)
    }

    // MARK: - Zone 2 — charts + stats

    private var bodyZone: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            if let chart = content.chart {
                VStack(alignment: .leading, spacing: 1) {
                    HomeInsightChartView(chart: chart)

                    if let footnote = content.chartFootnote {
                        Text(footnote)
                            .font(.app.caption2)
                            .foregroundStyle(Color.app.textTertiary)
                    }
                }
            }

            if let entries = content.topSpendEntries, !entries.isEmpty {
                topSpendList(entries)
            }

            if !content.stats.isEmpty {
                statsGrid
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.app.backgroundSecondary)
    }

    // MARK: - Zone 3 — close

    private var closeButton: some View {
        AppButton.secondary(
            "home.insights.detail.close",
            size: .medium
        ) {
            dismiss()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(Color.app.sheetBackground)
    }

    private var heroHeader: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: content.symbolName)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.app.brandPrimary.opacity(0.10)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                heroValueText

                Text(content.title)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                descriptionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var descriptionRow: some View {
        HStack(alignment: .top, spacing: AppSpacing.xs) {
            Text(content.description)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let infoKey = content.descriptionInfoKey {
                Button {
                    showsDescriptionInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("home.insights.detail.descriptionInfo.a11y"))
                .popover(isPresented: $showsDescriptionInfo) {
                    descriptionInfoPopover(infoKey)
                }
            }
        }
    }

    @ViewBuilder
    private var heroValueText: some View {
        if content.heroValueIsNumeric {
            content.heroValue
                .font(.app.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        } else {
            content.heroValue
                .font(.app.title2.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }

    private func topSpendList(_ entries: [HomeInsightTopSpendEntry]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("home.insights.chart.topSpend.title")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)

            VStack(spacing: AppSpacing.xs) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    topSpendRow(rank: index + 1, entry: entry)
                }
            }
        }
    }

    @ViewBuilder
    private func topSpendRow(rank: Int, entry: HomeInsightTopSpendEntry) -> some View {
        let drink = drinkTypeName(entry.drinkTypeID)
            ?? NSLocalizedString("home.insights.unknownDrink", comment: "")
        let cityOrDash = entry.cityName?.isEmpty == false ? entry.cityName! : "—"
        let dateText = HomeInsightContentBuilder.shortDateFormatter.string(from: entry.date)

        HStack(alignment: .center, spacing: AppSpacing.sm) {
            topSpendRankBadge(rank)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.convertedPrice.formatted())
                    .font(.app.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textPrimary)

                Text("home.insights.chart.topSpend.subtitle \(drink) \(cityOrDash) \(dateText)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.sm)
        .background(AppShape.md.fill(Color.app.background))
        .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 0.5))
    }

    private func descriptionInfoPopover(_ key: LocalizedStringKey) -> some View {
        ScrollView {
            Text(key)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 300)
        .frame(maxHeight: 280)
        .padding(AppSpacing.lg)
        .presentationCompactAdaptation(.popover)
    }

    @ViewBuilder
    private func topSpendRankBadge(_ rank: Int) -> some View {
        switch rank {
        case 1:
            Image(systemName: "medal.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color(red: 0.85, green: 0.65, blue: 0.13))
                .frame(width: 24, height: 24)
        case 2:
            Image(systemName: "medal.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(red: 0.72, green: 0.74, blue: 0.78))
                .frame(width: 24, height: 24)
        case 3:
            Image(systemName: "medal.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(red: 0.72, green: 0.50, blue: 0.30))
                .frame(width: 24, height: 24)
        default:
            Text("\(rank)")
                .font(.app.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textTertiary)
                .frame(width: 24, height: 24)
        }
    }

    private var statsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            alignment: .leading,
            spacing: AppSpacing.sm
        ) {
            ForEach(Array(content.stats.enumerated()), id: \.offset) { _, item in
                statCard(item)
            }
        }
    }

    @ViewBuilder
    private func statCard(_ item: HomeInsightContentBuilder.DetailStatItem) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            statValueText(item)

            Text(item.label)
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.background))
    }

    @ViewBuilder
    private func statValueText(_ item: HomeInsightContentBuilder.DetailStatItem) -> some View {
        if item.valueIsNumeric {
            item.value
                .font(.app.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        } else {
            item.value
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }
}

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

    /// 2026-12-20: the sheet is as tall as its content, so nothing
    /// hides below the fold and nothing scrolls inside a half sheet.
    /// It scrolls only if the content is taller than the screen.
    public var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                headerZone
                if hasBodyContent {
                    bodyZone
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: DetailHeaderHeightKey.self, value: proxy.size.height)
                }
            )
        }
        .scrollBounceBehavior(.basedOnSize)
        .onPreferenceChange(DetailHeaderHeightKey.self) { height in
            measuredHeaderHeight = height
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            closeButton
        }
        .overlay(alignment: .topTrailing) { infoTip }
        .animation(.easeOut(duration: 0.15), value: showsDescriptionInfo)
        .background(Color.app.sheetBackground)
        .presentationDetents([detent])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.app.sheetBackground)
    }

    private var detent: PresentationDetent {
        measuredHeaderHeight > 0 ? .height(measuredHeaderHeight + closeZoneHeight) : .medium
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
            // 2026-12-20: the brand gradient of an earned award, so the
            // header stands out in the dark theme too.
            .background(
                LinearGradient(
                    colors: [Color.app.brandPrimary, Color.app.brandSecondary],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }

    // MARK: - Zone 2 — charts + stats

    private var bodyZone: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            if let chart = content.chart {
                VStack(alignment: .leading, spacing: 1) {
                    HomeInsightChartView(chart: chart)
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

    /// 2026-12-20, variant A: the title sits above the value like on
    /// the tile, so the big value is never read as part of the title;
    /// the catchy line goes under it, the facts behind ⓘ.
    private var heroHeader: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: content.symbolName)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.app.textOnBrand)
                .symbolRenderingMode(.monochrome)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Color.white.opacity(0.16)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1.5))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                    Text(content.title)
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textOnBrand.opacity(0.75))
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    infoButton
                }

                heroValueText

                if let subtitle = content.heroSubtitle {
                    subtitle
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textOnBrand.opacity(0.75))
                        .lineLimit(2)
                }

                Text(content.description)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
                    .lineLimit(2)
                    .padding(.top, AppSpacing.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var infoButton: some View {
        if let infoKey = content.descriptionInfoKey {
            Button {
                showsDescriptionInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.app.body)
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.8))
                    .frame(minWidth: 32, minHeight: 32, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("home.insights.detail.descriptionInfo.a11y"))
            .accessibilityHint(Text(infoKey))
        }
    }

    /// 2026-12-20: our own tip instead of a system popover: the popover's
    /// glass took the colour of the gradient header and showed a second,
    /// lighter layer around the text. One solid card, a tap anywhere
    /// closes it.
    @ViewBuilder
    private var infoTip: some View {
        if showsDescriptionInfo, let infoKey = content.descriptionInfoKey {
            ZStack(alignment: .topTrailing) {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { showsDescriptionInfo = false }
                Text(infoKey)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(AppSpacing.md)
                    .frame(maxWidth: 300, alignment: .leading)
                    .background(AppShape.lg.fill(Color.app.surfaceRaised))
                    .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                    .appShadow(.soft)
                    .padding(.top, AppSpacing.xl + 36)
                    .padding(.horizontal, AppSpacing.lg)
                    .onTapGesture { showsDescriptionInfo = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing)))
            }
        }
    }

    @ViewBuilder
    private var heroValueText: some View {
        if content.heroValueIsNumeric {
            content.heroValue
                .font(.app.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textOnBrand)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        } else {
            content.heroValue
                .font(.app.title2.weight(.semibold))
                .foregroundStyle(Color.app.textOnBrand)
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
        let cityOrDash = entry.cityName?.isEmpty == false ? entry.cityName! : "–"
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

    /// 2026-12-20: cards in a row are the same height, whichever
    /// label wraps.
    private var statsGrid: some View {
        let rows = stride(from: 0, to: content.stats.count, by: 2).map {
            Array(content.stats[$0..<min($0 + 2, content.stats.count)])
        }
        return VStack(spacing: AppSpacing.sm) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: AppSpacing.sm) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, item in
                        statCard(item)
                    }
                    if row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

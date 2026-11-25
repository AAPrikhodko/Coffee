import SwiftUI

/// Rich record preview for the `latestSip` detail sheet (C72 polish v3).
///
/// Wallet / Health record-card pattern: drink avatar, name, place +
/// date metadata, price on the right — more context than the stat
/// cards without duplicating the footer tile's tap-to-open affordance
/// (the sheet is already open).
public struct HomeInsightRecordDetailCard: View {

    public let record: Record
    public let drinkChoice: DrinkTypeChoice?

    public init(record: Record, drinkChoice: DrinkTypeChoice?) {
        self.record = record
        self.drinkChoice = drinkChoice
    }

    public var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            drinkAvatar
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                drinkLabel
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                if let placeLine = HomeInsightContentBuilder.latestSipPlaceLine(for: record.place) {
                    Text(verbatim: placeLine)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }

                Text(verbatim: HomeInsightContentBuilder.longDateFormatter.string(from: record.date))
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)

                if let rating = record.rating {
                    Text("home.insights.latestSip.detail.rating \(rating)")
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: record.price.formattedPrice())
                .font(.app.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var drinkLabel: some View {
        switch drinkChoice {
        case .system(let type):
            Text(LocalizedStringKey(type.localizationKey))
        case .custom(let type):
            Text(verbatim: type.name)
        case .none:
            Text("home.recent.drink.unknown")
        }
    }

    @ViewBuilder
    private var drinkAvatar: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.10))
            switch drinkChoice {
            case .system(let type):
                if let assetName = type.iconAssetName {
                    Image(assetName)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: type.sfSymbolName)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            case .custom(let type):
                Text(type.emoji)
                    .font(.system(size: 26))
            case .none:
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
        }
    }
}

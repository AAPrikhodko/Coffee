import SwiftUI

/// Full-width footer tile that surfaces the user's most-recent record
/// at the bottom of the Home v2 insight zone (C71, kept in **C93**
/// after the unified-tile rebuild).
///
/// Why a separate component (not just another `HomeInsightTile`)
/// -------------------------------------------------------------
///
/// `latestSip` is fundamentally different from the other 8 insights:
///
/// - It is **punctual** ("here's what you just did"), not
///   aggregated ("here's a pattern in your data"). Aggregates belong
///   above; "what's new" belongs at the bottom, where it doesn't
///   crowd the headline narrative.
/// - It carries record-shaped data — drink avatar, place + city,
///   timestamp, price — that doesn't fit `TileContent`'s SF-Symbol
///   icon-chip shape. The drink avatar is **content** (per-drink
///   emoji / asset / SF Symbol) not chrome, so swapping it inside
///   `HomeInsightTile`'s body would force the tile to branch on
///   insight kind for icon rendering — a leaky abstraction.
///
/// Visual rhythm
/// -------------
///
/// Identical chrome to `HomeInsightTile` — 44pt brand-tinted disc on
/// the left, eyebrow / primary / secondary stack in the middle,
/// trailing value (price) + chevron on the right, `surfaceRaised`
/// background, `AppShape.lg`. The eye reads the latestSip card as a
/// natural sibling at the bottom of the deck.
///
/// Tap on the whole card opens the same `HomeInsightDetailSheet` the
/// tiles use — one interaction pattern across the entire insight
/// zone.
public struct HomeLatestSipFooter: View {

    public let record: Record
    /// Resolved drink choice (system catalog or user custom). `nil`
    /// when the record points at a deleted custom drink — the
    /// avatar falls back to a neutral cup glyph and the drink name
    /// to "Unknown drink", matching the pre-C71 `HomeRecordRow`
    /// degradation.
    public let drinkChoice: DrinkTypeChoice?
    public let onTap: () -> Void

    public init(
        record: Record,
        drinkChoice: DrinkTypeChoice?,
        onTap: @escaping () -> Void
    ) {
        self.record = record
        self.drinkChoice = drinkChoice
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                drinkAvatar
                    .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text("home.insights.latestSip.footer.eyebrow")
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textSecondary)
                        .textCase(.uppercase)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    drinkLabel
                        .font(.app.body.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(verbatim: secondaryLine)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: AppSpacing.sm)

                Text(verbatim: record.price.formattedPrice())
                    .font(.app.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textPrimary)

                Image(systemName: "chevron.right")
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(AppSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .appShadow(.soft)
            .contentShape(AppShape.lg)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Subviews / helpers

    /// "{place name}, {city} · 2h ago" with graceful drops when
    /// fields are missing. Always carries a relative time so the
    /// secondary line is never empty.
    private var secondaryLine: String {
        let placeBit = HomeInsightContentBuilder.latestSipPlaceLine(for: record.place)
        let timeBit = HomeInsightContentBuilder.relativeDateString(from: record.date)
        if let placeBit, !placeBit.isEmpty {
            return "\(placeBit) · \(timeBit)"
        }
        return timeBit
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
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            case .custom(let type):
                Text(type.emoji)
                    .font(.system(size: 24))
            case .none:
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
        }
    }
}

import SwiftUI

/// Everything the coffee portrait can show, in words: the tiles of "My
/// coffee in numbers" and the earned awards with today's numbers.
struct SharePortrait {

    struct Tile: Identifiable {
        let id: HomeInsightKind
        let title: LocalizedStringKey
        let value: Text
        var detail: Text?
    }

    struct Award: Identifiable {
        let id: AchievementID
        let symbolName: String
        let title: LocalizedStringKey
        /// "10 drinks": what the person has now, not what the award asks.
        let value: Text
    }

    var tiles: [Tile]
    var awards: [Award]

    static func make(
        insights: [HomeInsight],
        earned: [AchievementID],
        achievements: [Achievement],
        records: [Record],
        profile: UserProfile,
        fxSnapshot: FXSnapshot?,
        now: Date = .now,
        drinkName: (String) -> String?
    ) -> SharePortrait {
        SharePortrait(
            tiles: insights.map { insight in
                let tile = HomeInsightContentBuilder.tile(for: insight, drinkTypeName: drinkName, now: now)
                var value = tile.primary
                if case .currentStreak(let days, _, _) = insight {
                    value = Text("home.insights.heroValue.days \(days)")
                }
                return Tile(id: insight.kind, title: tile.title, value: value, detail: detail(insight, drinkName: drinkName))
            },
            awards: earned.compactMap { id in
                guard id != .newcomer, let entry = AchievementCatalog.entry(for: id),
                      let stat = AchievementDetailStats.stat(
                        for: achievements.first { $0.id == id } ?? Achievement(id: id),
                        records: records, profile: profile, fxSnapshot: fxSnapshot, now: now
                      ), let value = value(stat) else { return nil }
                return Award(id: id, symbolName: entry.symbolName, title: LocalizedStringKey(entry.titleKey), value: value)
            }
        )
    }

    /// The small line under a tile's answer.
    private static func detail(_ insight: HomeInsight, drinkName: (String) -> String?) -> Text? {
        switch insight {
        case .lifetime(_, let bars):
            average(bars.average.formatted(.number.precision(.fractionLength(0...(bars.average < 10 ? 1 : 0)))), bars.period)
        case .lifetimeSpend(let total, _, let bars):
            average(bars.average.formatted(.currency(code: total.currencyCode).precision(.fractionLength(0))), bars.period)
        case .favouriteDrink(_, let count, let total, _, _, _, _):
            Text("share.portrait.cupsOf \(count) \(total)")
        case .favouriteCity(_, _, let count, _, _, _, _, _), .favouritePlace(_, _, _, let count, _, _, _, _, _):
            Text("share.map.cups \(count)")
        case .currentStreak(let days, let longest, _):
            days >= longest ? Text("share.portrait.record") : Text("home.insights.currentStreak.hero.sub.longest \(longest)")
        case .biggestSpend(_, _, let drink, let city, _, _):
            Text(verbatim: [drinkName(drink), city].compactMap { $0 }.joined(separator: ", "))
        case .bestRatedDrink(_, let average, _, _, _):
            Text("share.portrait.average \(average.formatted(.number.precision(.fractionLength(1))))")
        case .timeOfDayPattern(_, let share, _, _, _):
            Text("share.portrait.percent \(Int((share * 100).rounded()))")
        case .latestSip(let record):
            drinkName(record.drinkTypeID).map { Text(verbatim: $0) }
        }
    }

    private static func average(_ value: String, _ period: HomeInsightBars.Period) -> Text {
        period == .month ? Text("share.portrait.perMonth \(value)") : Text("share.portrait.perWeek \(value)")
    }

    private static func value(_ stat: AchievementDetailStat) -> Text? {
        switch stat {
        case .daysSinceJoined: nil
        case .distinctDrinkTypes(let count): Text("share.portrait.drinks \(count)")
        case .timeOfDayCups(_, let count), .drinkLoverShare(let count, _): Text("share.map.cups \(count)")
        case .longestStreak(let days): Text("home.insights.heroValue.days \(days)")
        case .lifetimeSpend(let total): Text(verbatim: total.formatted())
        case .distinctPlaces(let count): Text("home.insights.stat.card.value.places \(count)")
        case .distinctCountries(let count): Text("share.map.countries \(count)")
        }
    }
}

/// "My coffee portrait": the picked tiles, and a quiet row of medals.
struct SharePortraitCardView: View {

    let tiles: [SharePortrait.Tile]
    let awards: [SharePortrait.Award]
    var signature: ShareCardFooter.Signature?
    var theme: ShareCardTheme = .dark

    private var rows: [[SharePortrait.Tile]] {
        stride(from: 0, to: tiles.count, by: 2).map { Array(tiles[$0..<min($0 + 2, tiles.count)]) }
    }

    /// Fewer tiles are taller; medals need a little of the height.
    private var tileHeight: CGFloat {
        switch rows.count {
        case ...2: 132
        default: awards.isEmpty ? 114 : 96
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShareCardTitle(first: "share.portrait.title.first", second: "share.portrait.title.second", theme: theme)
            VStack(spacing: 10) {
                ForEach(rows, id: \.first?.id) { row in
                    // An odd tile takes the whole row.
                    HStack(spacing: 10) { ForEach(row, content: tile) }
                }
            }
            .padding(.top, 20)
            if !awards.isEmpty {
                HStack(alignment: .top, spacing: 6) { ForEach(awards, content: medal) }
                    .padding(.top, 18)
            }
            Spacer(minLength: 0)
            ShareCardFooter(theme: theme, signature: signature)
        }
        .padding(.horizontal, ShareCardStyle.margin)
        .padding(.top, 44)
        .padding(.bottom, 36)
        .shareCardFrame(theme)
    }

    private func tile(_ tile: SharePortrait.Tile) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tile.title)
                .font(ShareCardStyle.font(11.5, .medium))
                .foregroundStyle(theme.muted)
            tile.value
                .font(ShareCardStyle.font(rows.count > 2 ? 20 : 23, .bold))
                .foregroundStyle(theme.text)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            tile.detail?
                .font(ShareCardStyle.font(11.5))
                .foregroundStyle(theme.gold)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: tileHeight)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func medal(_ award: SharePortrait.Award) -> some View {
        VStack(spacing: 1) {
            Circle()
                .fill(theme.gold)
                .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: award.symbolName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.onGold)
                }
                .padding(.bottom, 4)
            award.value
                .font(ShareCardStyle.font(14, .bold))
                .foregroundStyle(theme.text)
            Text(award.title)
                .font(ShareCardStyle.font(11, .medium))
                .foregroundStyle(theme.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
    }
}

struct SharePortraitSheet: View {

    let portrait: SharePortrait

    @State private var tiles: ShareChoice<HomeInsightKind>
    @State private var awards: ShareChoice<AchievementID>
    @State private var showsName = false
    @State private var theme = ShareCardTheme.dark
    @State private var personPhoto: UIImage?
    @Environment(\.shareCardSource) private var source

    private static let tilesKey = "share.portrait.tiles"
    private static let awardsKey = "share.portrait.awards"

    init(portrait: SharePortrait) {
        self.portrait = portrait
        _tiles = State(initialValue: SharePortraitRules.tiles(
            available: Set(portrait.tiles.map(\.id)), stored: UserDefaults.standard.string(forKey: Self.tilesKey)
        ))
        _awards = State(initialValue: SharePortraitRules.awards(
            available: Set(portrait.awards.map(\.id)), stored: UserDefaults.standard.string(forKey: Self.awardsKey)
        ))
    }

    private func tile(_ id: HomeInsightKind) -> SharePortrait.Tile? { portrait.tiles.first { $0.id == id } }
    private func award(_ id: AchievementID) -> SharePortrait.Award? { portrait.awards.first { $0.id == id } }

    var body: some View {
        ShareCardSheet(kind: .portrait, isReady: !tiles.picked.isEmpty) {
            SharePortraitCardView(
                tiles: tiles.picked.compactMap(tile),
                awards: awards.picked.compactMap(award),
                signature: showsName ? source.signature(photo: personPhoto) : nil,
                theme: theme
            )
        } overlay: {
            EmptyView()
        } controls: {
            VStack(spacing: AppSpacing.md) {
                ShareCardThemePicker(theme: $theme)
                section("share.portrait.tiles", count: tiles.picked.count, of: tiles.most, columns: 2) {
                    ForEach(tiles.available.compactMap(tile)) { tile in
                        choice(id: tile.id.rawValue, isOn: tiles.chosen.contains(tile.id), isEnabled: tiles.canToggle(tile.id)) {
                            tiles.toggle(tile.id)
                            // An empty card is never sent, nor remembered.
                            if !tiles.picked.isEmpty { UserDefaults.standard.set(tiles.stored, forKey: Self.tilesKey) }
                        } label: { isOn in
                            HStack(spacing: AppSpacing.xs) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(tile.title)
                                        .font(.app.caption2)
                                        .foregroundStyle(Color.app.textSecondary)
                                    tile.value
                                        .font(.app.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.app.textPrimary)
                                }
                                Spacer(minLength: 0)
                                mark(isOn)
                            }
                            .padding(.horizontal, AppSpacing.sm)
                            .frame(minHeight: 52)
                        }
                    }
                }
                if !awards.available.isEmpty {
                    section("home.top.awards.title", count: awards.picked.count, of: awards.most, columns: 3) {
                        ForEach(awards.available.compactMap(award)) { award in
                            choice(id: award.id.rawValue, isOn: awards.chosen.contains(award.id), isEnabled: awards.canToggle(award.id)) {
                                awards.toggle(award.id)
                                UserDefaults.standard.set(awards.stored, forKey: Self.awardsKey)
                            } label: { isOn in
                                VStack(spacing: 2) {
                                    Image(systemName: award.symbolName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Color.app.textOnBrand)
                                        .frame(width: 34, height: 34)
                                        .background(Color.app.brandAccent, in: Circle())
                                        .padding(.bottom, 2)
                                    award.value
                                        .font(.app.footnote.weight(.semibold))
                                        .foregroundStyle(Color.app.textPrimary)
                                    Text(award.title)
                                        .font(.app.caption2)
                                        .foregroundStyle(Color.app.textSecondary)
                                }
                                .padding(.horizontal, AppSpacing.xxs)
                                .padding(.vertical, AppSpacing.sm)
                                .frame(maxWidth: .infinity)
                                .overlay(alignment: .topTrailing) { mark(isOn).padding(6) }
                            }
                        }
                    }
                }
                if source.personName != nil {
                    ShareCardSwitches(rows: [.init(id: "name", title: "share.map.name", isOn: $showsName)])
                }
            }
        }
        .task { personPhoto = await source.loadPersonPhoto() }
        .analyticsScreen(.sharePortrait)
    }

    private func section(
        _ title: LocalizedStringKey, count: Int, of most: Int, columns: Int, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(spacing: AppSpacing.sm) {
            HStack {
                Text(title)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("home.insights.stat.card.value.cupsOfTotal \(count) \(most)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.sm), count: columns),
                spacing: AppSpacing.sm, content: content
            )
        }
        .padding(.top, AppSpacing.xs)
    }

    /// One tap puts a fact on the card or takes it off. With the card
    /// full the others fade until something is taken off.
    private func choice(
        id: String, isOn: Bool, isEnabled: Bool, action: @escaping () -> Void,
        @ViewBuilder label: (Bool) -> some View
    ) -> some View {
        Button(action: action) {
            label(isOn)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .background(Color.app.surfaceRaised, in: AppShape.md)
                .overlay(AppShape.md.stroke(isOn ? Color.app.brandPrimary : Color.app.borderSubtle, lineWidth: isOn ? 1.5 : 0.5))
                .contentShape(AppShape.md)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("share.choice.\(id)")
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private func mark(_ isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 17))
            .foregroundStyle(isOn ? Color.app.brandPrimary : Color.app.borderStrong)
            .accessibilityHidden(true)
    }
}

import SwiftUI

/// A member's public profile (C143), pushed from the author card of a
/// post. Cards like Home: who, the numbers, a few lines about their
/// coffee, "In common with you", cheers received. Your own reads
/// "How others see you" and has no "In common".
struct PublicProfileView: View {

    // `@State` so a re-render of the sheet does not start over.
    @State private var model: PublicProfileModel
    @State private var isSharing = false
    let present: (CommunityProfile) -> PublicProfilePresentation
    /// C144: "…" → Report / Hide author; `onHidden` closes the sheet.
    let moderation: CommunityModeration?
    let onHidden: () -> Void

    init(
        model: PublicProfileModel,
        moderation: CommunityModeration? = nil,
        onHidden: @escaping () -> Void = {},
        present: @escaping (CommunityProfile) -> PublicProfilePresentation
    ) {
        _model = State(initialValue: model)
        self.moderation = moderation
        self.onHidden = onHidden
        self.present = present
    }


    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.sheetBackgroundSecondary)
        .navigationTitle(model.isMine ? Text("profile.public.title.mine") : Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .communityModerationMenu(
            model.isMine ? nil : moderation,
            target: .profile(userID: model.userID),
            placement: .topBarTrailing,
            onHidden: onHidden
        )
        .toolbar {
            if model.isMine, let mine {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isSharing = true
                    } label: {
                        Image(app: .share)
                    }
                    .accessibilityLabel(Text("share.card.a11y"))
                    .accessibilityIdentifier("profile.public.share")
                    .sheet(isPresented: $isSharing) { ShareProfileSheet(profile: mine) }
                }
            }
        }
        .task { await model.reload() }
        .analyticsScreen(.publicProfile)
    }

    /// The loaded page, once there is a cup to tell about.
    private var mine: PublicProfilePresentation? {
        guard case .loaded(let profile) = model.state, profile.stats.cups > 0 else { return nil }
        return present(profile)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
        case .missing:
            EmptyState("profile.public.missing.title", description: "profile.public.missing.message", icon: .people)
        case .failed:
            EmptyState(
                "feed.list.error.title",
                description: "feed.list.error.message",
                icon: .people,
                actionTitle: "common.retry",
                action: { Task { await model.reload() } }
            )
        case .loaded(let profile):
            loaded(present(profile))
        }
    }

    private func loaded(_ p: PublicProfilePresentation) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            header(p)
            numbers(p)
            linesCard(p)
            // 2026-12-15: "In common" / "New for you" hidden for now
            // (did not read well); `chipsCard` stays for a later pass.
        }
    }

    // MARK: - Header

    private func header(_ p: PublicProfilePresentation) -> some View {
        VStack(spacing: AppSpacing.xs) {
            ProfileAvatarView(url: p.avatarURL, initials: p.initials, size: 80)
                .padding(.bottom, AppSpacing.xxs)
            Text(verbatim: p.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let country = p.countryLine {
                Text(verbatim: country)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Text(verbatim: p.sinceText)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.sm)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Numbers

    /// Three tiles like GeoStats (2026-12-15): icon, rolling number, label.
    private func numbers(_ p: PublicProfilePresentation) -> some View {
        HStack(spacing: AppSpacing.sm) {
            numberTile(p.cups, symbol: "cup.and.saucer", label: "profile.public.cups")
            numberTile(p.countries, symbol: "globe", label: "profile.public.countries")
            numberTile(p.cities, symbol: "building.2", label: "profile.public.cities")
        }
    }

    private func numberTile(_ value: Int, symbol: String, label: LocalizedStringKey) -> some View {
        VStack(spacing: AppSpacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(height: 28)
                .accessibilityHidden(true)
            OdometerNumber(
                value: value,
                font: .system(.title, design: .rounded),
                weight: .bold,
                foregroundStyle: Color.app.textPrimary
            )
            Text(label)
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, AppSpacing.lg)
        .padding(.horizontal, AppSpacing.xs)
        .frame(maxWidth: .infinity)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(value)") + Text(verbatim: " ") + Text(label))
    }

    // MARK: - Lines

    private func linesCard(_ p: PublicProfilePresentation) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(p.lines.enumerated()), id: \.element.id) { index, line in
                if index > 0 {
                    Rectangle()
                        .fill(Color.app.borderStrong.opacity(0.7))
                        .frame(height: 0.5)
                        .padding(.leading, AppSpacing.md)
                }
                lineRow(line)
            }
        }
        .appCard(padding: 0)
    }

    private func lineRow(_ line: PublicProfilePresentation.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(Self.title(for: line.kind))
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
            Spacer(minLength: AppSpacing.sm)
            Text(verbatim: line.value)
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + 2)
        .accessibilityElement(children: .combine)
    }

    static func title(for kind: PublicProfilePresentation.Line.Kind) -> LocalizedStringKey {
        switch kind {
        case .topDrink: "profile.public.topDrink"
        case .topCity: "profile.public.topCity"
        case .rating: "profile.public.rating"
        case .time: "profile.public.time"
        case .saved: "profile.public.saved"
        }
    }

    // MARK: - In common

    private func chipsCard(title: LocalizedStringKey, chips items: [PublicProfilePresentation.Chip]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(title)
                .font(HomeCardTitle.font)
                .foregroundStyle(Color.app.textPrimary)
                .accessibilityAddTraits(.isHeader)
            chips(items)
        }
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 0)
    }

    private func chips(_ chips: [PublicProfilePresentation.Chip]) -> some View {
        ChipFlowLayout(spacing: AppSpacing.xs) {
            ForEach(chips) { chip in
                Text(verbatim: chip.text)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, AppSpacing.sm)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.app.brandPrimary.opacity(0.09)))
            }
        }
    }

}

/// Chips that wrap onto the next line.
struct ChipFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

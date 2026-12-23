import MapKit
import SwiftUI

/// One post, opened from the feed (C141). 2026-12-20 layout: photos on
/// top, then the cup as the headline (drink, then size · price with the
/// base-currency equivalent, stars), then one list card like Settings —
/// who, where (opens Apple Maps), "Want to try". A chevron only on rows
/// that open something. Everything is leading-aligned.
/// Someone else's post has the cheer button pinned at the bottom,
/// like "Add coffee"; your own shows who cheered instead (C142).
/// The author card gains a chevron once public profiles exist (C143);
/// the "…" menu (Report, Hide author) is C144.
struct FeedPostSheet: View {

    let presentation: FeedPostPresentation
    var cheers: PostCheersModel?
    var onCheersOutcome: (PostCheersModel.TapOutcome) -> Void = { _ in }
    /// C143: the author's public profile, pushed from the author card.
    var authorProfile: (() -> PublicProfileView)?
    /// 2026-12-20: a cheerer's public profile, from the "Want to try" list.
    var cheererProfile: ((String) -> PublicProfileView)?
    /// C144: "…" → Report / Hide author on someone else's post.
    var moderation: CommunityModeration?
    /// 2026-12-16: "…" → Remove from feed on your own post. The record
    /// stays in the diary; `true` when the record was marked.
    var onRemoveFromFeed: (() async -> Bool)?
    /// "…" → Share on your own post: the picture of that cup.
    var shareSheet: (() -> ShareCupSheet)?

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingRemoval = false
    @State private var isSharing = false
    @State private var removalFailed = false
    @Environment(\.openURL) private var openURL
    @State private var carouselIndex = 0
    @State private var viewerIndex = 0
    @State private var isViewerPresented = false
    /// `nil` until the person drags: then their choice wins.
    @State private var chosenDetent: PresentationDetent?

    /// Measured heights of the scrolling content and the pinned bar.
    @State private var contentHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0

    /// 2026-12-15: a post with photos opens at full height, so the cup
    /// and the place under the photo are in view, not hidden below it.
    /// 2026-12-20: one without photos opens as tall as its content
    /// (a fixed half sheet cut the list off).
    private var detent: Binding<PresentationDetent> {
        Binding(
            get: { chosenDetent ?? (presentation.photoURLs.isEmpty ? fittedDetent : .large) },
            set: { chosenDetent = $0 }
        )
    }

    /// Content, the pinned bar and the navigation bar on top.
    private var fittedDetent: PresentationDetent {
        contentHeight > 0 ? .height(contentHeight + barHeight + 64) : .medium
    }

    private var detents: Set<PresentationDetent> {
        presentation.photoURLs.isEmpty ? [fittedDetent, .large] : [.medium, .large]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.md) {
                    photoHero
                    cupHeader
                    infoList
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.xl)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .background(Color.app.sheetBackgroundSecondary)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let cheers, !cheers.isMine {
                    FeedPostCheersBar(model: cheers, onOutcome: onCheersOutcome)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .communityModerationMenu(
                presentation.isMine ? nil : moderation,
                target: .post(id: presentation.postID, authorID: presentation.authorID),
                placement: .topBarLeading,
                onHidden: { dismiss() }
            )
            .toolbar {
                if presentation.isMine, onRemoveFromFeed != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            if shareSheet != nil {
                                Button {
                                    isSharing = true
                                } label: {
                                    Label("share.card.cta", app: .share)
                                }
                            }
                            Button(role: .destructive) {
                                isConfirmingRemoval = true
                            } label: {
                                Label("feed.remove.menu", systemImage: "eye.slash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .accessibilityLabel(Text("feed.menu.a11y"))
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("common.done").fontWeight(.semibold)
                    }
                }
            }
            .alert("feed.remove.confirm.title", isPresented: $isConfirmingRemoval) {
                Button("common.cancel", role: .cancel) {}
                Button("feed.remove.confirm.cta", role: .destructive) {
                    Task {
                        if await onRemoveFromFeed?() == true {
                            dismiss()
                        } else {
                            removalFailed = true
                        }
                    }
                }
            } message: {
                Text("feed.remove.confirm.message")
            }
            .alert("feed.remove.failed", isPresented: $removalFailed) {
                Button("common.ok", role: .cancel) {}
            }
        }
        .presentationDetents(detents, selection: detent)
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isSharing) { shareSheet?() }
        .fullScreenCover(isPresented: $isViewerPresented) {
            RecordPhotoViewer(photoURLs: presentation.photoURLs, initialIndex: viewerIndex)
        }
        .analyticsScreen(.feedPost)
    }

    // MARK: - Photos

    @ViewBuilder
    private var photoHero: some View {
        let urls = presentation.photoURLs
        if !urls.isEmpty {
            TabView(selection: $carouselIndex) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else if phase.error != nil {
                            Color.app.backgroundSecondary
                                .overlay(Image(app: .photo).foregroundStyle(Color.app.textTertiary))
                        } else {
                            Color.app.backgroundSecondary.overlay(ProgressView().tint(Color.app.brandPrimary))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .tag(index)
                    .onTapGesture {
                        viewerIndex = index
                        isViewerPresented = true
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: urls.count > 1 ? .automatic : .never))
            .frame(height: 280)
            .clipShape(AppShape.lg)
            .appShadow(.soft)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("record.detail.photo.a11y \(carouselIndex + 1) \(urls.count)"))
        }
    }

    // MARK: - Cup

    /// The cup is the headline: what it is, big; size, price and stars
    /// under it.
    private var cupHeader: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(verbatim: presentation.drinkName)
                .font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)

            if presentation.sizeName != nil || presentation.priceText != nil {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                    if let size = presentation.sizeName {
                        Text(verbatim: size)
                            .font(.app.body)
                            .foregroundStyle(Color.app.textSecondary)
                    }
                    if presentation.sizeName != nil, presentation.priceText != nil {
                        Text(verbatim: "·")
                            .font(.app.body)
                            .foregroundStyle(Color.app.textTertiary)
                            .accessibilityHidden(true)
                    }
                    if let price = presentation.priceText {
                        Text(verbatim: price)
                            .font(.app.headline)
                            .monospacedDigit()
                            .foregroundStyle(Color.app.textPrimary)
                        if let converted = presentation.convertedPriceText {
                            Text(verbatim: converted)
                                .font(.app.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(Color.app.textSecondary)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityElement(children: .combine)
            }

            if let rating = presentation.rating {
                HStack(spacing: 3) {
                    ForEach(Record.ratingRange, id: \.self) { star in
                        Image(app: star <= rating ? .star : .starOutline)
                            .font(.system(size: 14))
                            .foregroundStyle(star <= rating ? Color.app.brandAccent : Color.app.textTertiary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("addRecord.rating.value \(rating)"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Info list

    private var hasPlace: Bool {
        presentation.placeTitle != nil || presentation.placeAddress != nil || presentation.placeSubtitle != nil
    }

    private var showsCheersRow: Bool {
        guard let cheers else { return false }
        return cheers.isMine || cheers.count > 0
    }

    /// Who, where, "Want to try" — one card, rows split by hairlines.
    private var infoList: some View {
        VStack(spacing: 0) {
            authorRow
            if hasPlace {
                rowDivider
                placeRow
            }
            if showsCheersRow, let cheers {
                rowDivider
                cheersRow(cheers)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .compositingGroup()
        .appShadow(.soft)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 32 + AppSpacing.md)
    }

    private func listRow<Leading: View>(
        title: Text,
        subtitle: Text?,
        value: Text? = nil,
        showsChevron: Bool,
        @ViewBuilder leading: () -> Leading
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            leading()
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                if let subtitle {
                    subtitle
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: AppSpacing.sm)
            if let value {
                value
                    .font(.app.body)
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textSecondary)
                    .contentTransition(.numericText())
            }
            if showsChevron {
                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm + AppSpacing.xxs)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Color.app.brandPrimary)
            .accessibilityHidden(true)
    }

    // MARK: Author

    private func authorRowContent(showsChevron: Bool) -> some View {
        listRow(
            title: Text(verbatim: presentation.authorTitle),
            subtitle: Text(verbatim: presentation.timeText),
            showsChevron: showsChevron
        ) {
            ProfileAvatarView(url: presentation.avatarURL, initials: presentation.initials, size: 32)
        }
    }

    @ViewBuilder
    private var authorRow: some View {
        if let authorProfile {
            NavigationLink {
                authorProfile()
            } label: {
                authorRowContent(showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("feed.post.author.a11yHint"))
        } else {
            authorRowContent(showsChevron: false)
        }
    }

    // MARK: "Want to try"

    /// Your own post: the count and a chevron to everyone who wants to
    /// try it (2026-12-20). Someone else's: the count only.
    @ViewBuilder
    private func cheersRow(_ cheers: PostCheersModel) -> some View {
        let opens = cheers.isMine && cheers.count > 0
        let row = listRow(
            title: Text("feed.post.cheers.row"),
            subtitle: nil,
            value: Text(verbatim: "\(cheers.count)"),
            showsChevron: opens
        ) {
            rowIcon("bookmark.fill")
        }
        .animation(.default, value: cheers.count)

        Group {
            if opens {
                NavigationLink {
                    FeedPostCheerersList(model: cheers, profile: cheererProfile)
                } label: {
                    row
                }
                .buttonStyle(.plain)
            } else {
                row
            }
        }
        .task {
            if cheers.isMine { await cheers.load() }
        }
    }

    // MARK: - Place

    private var canOpenMaps: Bool { presentation.mapItemID != nil || presentation.mapsURL != nil }

    /// The exact café by its Apple Maps id; a name search when there is
    /// none or Maps no longer knows it.
    private func openInMaps() async {
        if let rawID = presentation.mapItemID,
           let identifier = MKMapItem.Identifier(rawValue: rawID),
           let item = try? await MKMapItemRequest(mapItemIdentifier: identifier).mapItem {
            item.openInMaps()
            return
        }
        if let url = presentation.mapsURL { openURL(url) }
    }

    /// The café over its address; the address already names city and
    /// country, so it replaces the "City, Country" line.
    private var placeRow: some View {
        let title = presentation.placeTitle ?? presentation.placeAddress ?? presentation.placeSubtitle ?? ""
        let subtitle: String? = presentation.placeTitle != nil
            ? presentation.placeAddress ?? presentation.placeSubtitle
            : nil
        return Button {
            Task { await openInMaps() }
        } label: {
            listRow(
                title: Text(verbatim: title),
                subtitle: subtitle.map { Text(verbatim: $0) },
                showsChevron: canOpenMaps
            ) {
                rowIcon("mappin.circle.fill")
            }
        }
        .buttonStyle(.plain)
        .disabled(!canOpenMaps)
        .accessibilityHint(canOpenMaps ? Text("feed.post.place.mapsHint") : Text(verbatim: ""))
    }
}

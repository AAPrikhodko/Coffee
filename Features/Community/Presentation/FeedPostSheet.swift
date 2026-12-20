import MapKit
import SwiftUI

/// One post, opened from the feed (C141; laid out 2026-12-15 as
/// cards, like Home): photos on top, then one card per thing — who,
/// the cup (drink · size, price with the base-currency equivalent,
/// stars), where (opens Apple Maps). Everything is leading-aligned.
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

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingRemoval = false
    @State private var removalFailed = false
    @Environment(\.openURL) private var openURL
    @State private var carouselIndex = 0
    @State private var viewerIndex = 0
    @State private var isViewerPresented = false
    /// `nil` until the person drags: then their choice wins.
    @State private var chosenDetent: PresentationDetent?

    /// 2026-12-15: a post with photos opens at full height, so the cup
    /// and the place under the photo are in view, not hidden below it.
    private var detent: Binding<PresentationDetent> {
        Binding(
            get: { chosenDetent ?? (presentation.photoURLs.isEmpty ? .medium : .large) },
            set: { chosenDetent = $0 }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.md) {
                    photoHero
                    authorCard
                    cupCard
                    placeCard
                    if let cheers {
                        if cheers.isMine {
                            FeedPostCheerersCard(model: cheers, profile: cheererProfile)
                        } else if cheers.count > 0 {
                            FeedPostWantCountCard(count: cheers.count)
                        }
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.xl)
            }
            .background(Color.app.sheetBackgroundSecondary)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let cheers, !cheers.isMine {
                    FeedPostCheersBar(model: cheers, onOutcome: onCheersOutcome)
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
        .presentationDetents([.medium, .large], selection: detent)
        .presentationDragIndicator(.visible)
        .fullScreenCover(isPresented: $isViewerPresented) {
            RecordPhotoViewer(photoURLs: presentation.photoURLs, initialIndex: viewerIndex)
        }
        .analyticsScreen(.feedPost)
    }

    // MARK: - Author

    @ViewBuilder
    private var authorCard: some View {
        if let authorProfile {
            NavigationLink {
                authorProfile()
            } label: {
                authorCardContent(showsChevron: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("feed.post.author.a11yHint"))
        } else {
            authorCardContent(showsChevron: false)
        }
    }

    private func authorCardContent(showsChevron: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            ProfileAvatarView(url: presentation.avatarURL, initials: presentation.initials, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: presentation.authorTitle)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                Text(verbatim: presentation.timeText)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 0)
        .accessibilityElement(children: .combine)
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

    private var cupCard: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(verbatim: [presentation.drinkName, presentation.sizeName].compactMap { $0 }.joined(separator: " · "))
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)

            if let price = presentation.priceText {
                HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                    Text(verbatim: price)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.app.textPrimary)
                    if let converted = presentation.convertedPriceText {
                        Text(verbatim: converted)
                            .font(.app.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Color.app.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }

            if let rating = presentation.rating {
                HStack(spacing: AppSpacing.xxs) {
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
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 0)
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

    @ViewBuilder
    private var placeCard: some View {
        if presentation.placeTitle != nil || presentation.placeAddress != nil || presentation.placeSubtitle != nil {
            Button {
                Task { await openInMaps() }
            } label: {
                HStack(spacing: AppSpacing.md) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = presentation.placeTitle ?? presentation.placeAddress {
                            Text(verbatim: title)
                                .font(.app.subheadline.weight(.semibold))
                                .foregroundStyle(Color.app.textPrimary)
                        }
                        // Café name above, its address under it. The
                        // address already names city and country, so
                        // it replaces the "City, Country" line.
                        if presentation.placeTitle != nil, let address = presentation.placeAddress {
                            Text(verbatim: address)
                                .font(.app.footnote)
                                .foregroundStyle(Color.app.textSecondary)
                        } else if presentation.placeAddress == nil, let subtitle = presentation.placeSubtitle {
                            Text(verbatim: subtitle)
                                .font(.app.footnote)
                                .foregroundStyle(Color.app.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if canOpenMaps {
                        Image(app: .chevronRight)
                            .font(.app.footnote.weight(.semibold))
                            .foregroundStyle(Color.app.textTertiary)
                            .accessibilityHidden(true)
                    }
                }
                .padding(AppSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canOpenMaps)
            .appCard(padding: 0)
            .accessibilityHint(canOpenMaps ? Text("feed.post.place.mapsHint") : Text(verbatim: ""))
        }
    }
}

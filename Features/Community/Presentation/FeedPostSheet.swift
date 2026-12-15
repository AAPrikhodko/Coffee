import SwiftUI

/// One post, opened from the feed (C141; laid out 2026-12-15 as
/// cards, like Home): photos on top, then one card per thing — who,
/// the cup (drink · size, price with the base-currency equivalent,
/// stars), where (opens Apple Maps). Everything is leading-aligned.
/// Someone else's post has the cheer button pinned at the bottom,
/// like "Add coffee"; your own shows who cheered instead (C142).
/// The author card gains a chevron once public profiles exist (C143);
/// the "…" menu arrives in C144.
struct FeedPostSheet: View {

    let presentation: FeedPostPresentation
    var cheers: PostCheersModel?
    var onCheersOutcome: (PostCheersModel.TapOutcome) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var carouselIndex = 0
    @State private var viewerIndex = 0
    @State private var isViewerPresented = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.md) {
                    photoHero
                    authorCard
                    cupCard
                    placeCard
                    if let cheers, cheers.isMine {
                        FeedPostCheerersCard(model: cheers)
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("common.done").fontWeight(.semibold)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .fullScreenCover(isPresented: $isViewerPresented) {
            RecordPhotoViewer(photoURLs: presentation.photoURLs, initialIndex: viewerIndex)
        }
        .analyticsScreen(.feedPost)
    }

    // MARK: - Author

    private var authorCard: some View {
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
        }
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

    @ViewBuilder
    private var placeCard: some View {
        if presentation.placeTitle != nil || presentation.placeSubtitle != nil {
            Button {
                if let url = presentation.mapsURL { openURL(url) }
            } label: {
                HStack(spacing: AppSpacing.md) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.app.brandPrimary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = presentation.placeTitle {
                            Text(verbatim: title)
                                .font(.app.subheadline.weight(.semibold))
                                .foregroundStyle(Color.app.textPrimary)
                        }
                        if let subtitle = presentation.placeSubtitle {
                            Text(verbatim: subtitle)
                                .font(.app.footnote)
                                .foregroundStyle(Color.app.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if presentation.mapsURL != nil {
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
            .disabled(presentation.mapsURL == nil)
            .appCard(padding: 0)
            .accessibilityHint(presentation.mapsURL == nil ? Text(verbatim: "") : Text("feed.post.place.mapsHint"))
        }
    }
}

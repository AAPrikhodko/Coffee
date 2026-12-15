import SwiftUI

/// One post, opened from the feed (C141). Built on `RecordDetailSheet`:
/// photo carousel, centred headline (drink · size, price, stars), then
/// an uppercase-eyebrow section for the café. Adds the author row and
/// the price in the viewer's base currency. No map: posts carry no
/// coordinates. Cheers sit under the headline (C142); the "…" menu
/// arrives in C144.
struct FeedPostSheet: View {

    let presentation: FeedPostPresentation
    var cheers: PostCheersModel?
    var onCheersOutcome: (PostCheersModel.TapOutcome) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var carouselIndex = 0
    @State private var viewerIndex = 0
    @State private var isViewerPresented = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    author
                    photoHero
                    headline
                    if let cheers {
                        FeedPostCheersView(model: cheers, onOutcome: onCheersOutcome)
                    }
                    placeSection
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xxl)
            }
            .background(Color.app.backgroundSecondary)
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

    private var author: some View {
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

    // MARK: - Headline

    private var headline: some View {
        VStack(spacing: AppSpacing.xs) {
            Text(verbatim: [presentation.drinkName, presentation.sizeName].compactMap { $0 }.joined(separator: " · "))
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            if let price = presentation.priceText {
                Text(verbatim: price)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            if let converted = presentation.convertedPriceText {
                Text(verbatim: converted)
                    .font(.app.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Color.app.textSecondary)
            }

            if let rating = presentation.rating {
                HStack(spacing: AppSpacing.xxs) {
                    ForEach(Record.ratingRange, id: \.self) { star in
                        Image(app: star <= rating ? .star : .starOutline)
                            .font(.system(size: 15))
                            .foregroundStyle(star <= rating ? Color.app.brandAccent : Color.app.textTertiary)
                    }
                }
                .padding(.top, AppSpacing.xxs)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("addRecord.rating.value \(rating)"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Place

    @ViewBuilder
    private var placeSection: some View {
        if presentation.placeTitle != nil || presentation.placeSubtitle != nil {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("addRecord.section.place")
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)

                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AppSpacing.md)
                .background(AppShape.lg.fill(Color.app.surfaceRaised))
                .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

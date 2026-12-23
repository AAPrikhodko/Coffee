import SwiftUI
import MapKit

/// Read-only detail for a single logged coffee (C101a).
///
/// Why this screen exists
/// ----------------------
///
/// Until now the app was write-only for half of what the AddRecord
/// wizard collects: the photo, the note and the rating went into
/// Firestore and were never rendered anywhere again. Rows in Charts,
/// Calendar and the two GeoMap sheets all show drink, size, price,
/// place and date — nothing else — and tapping them did nothing.
///
/// Presentation: a sheet, not a push
/// ---------------------------------
///
/// Three of the four surfaces that open this are themselves sheets
/// sitting at a `.medium` detent. Pushing into their navigation stack
/// would render a photo-led page inside half a screen, so we present
/// over them at `.large` instead and every surface gets the same
/// full-height canvas. The reading order follows Wallet's transaction
/// detail: the visual anchor first, then the amount, then the
/// supporting facts.
///
/// Editing (C101b) hangs off this screen rather than off the rows
/// that lead here: the rows show four fields, so a swipe-to-edit from
/// one of them would drop the user into a form full of values they
/// were never shown. Coming through the detail means they have seen
/// the record before changing it. `makeEditViewModel` is optional so
/// a host that cannot build the form — previews, mostly — simply
/// renders without the button instead of failing to compile.
struct RecordDetailSheet: View {

    let catalogs: AppCatalogs
    let customDrinkTypes: [UserDrinkType]
    let customDrinkSizes: [UserDrinkSize]
    let locale: Locale
    let makeEditViewModel: ((Record) -> AddRecordViewModel)?

    /// The record as it currently stands.
    ///
    /// Held in state rather than read from the caller because an edit
    /// finished on top of this screen has to be visible when the form
    /// closes. The lists behind are stream-backed and refresh
    /// themselves; this sheet is the one surface holding a snapshot.
    @State private var record: Record

    @State private var editViewModel: AddRecordViewModel?
    @State private var isSharing = false

    @Environment(\.shareCardSource) private var shareCardSource

    @Environment(\.dismiss) private var dismiss

    /// Index of the photo the full-screen viewer opens on. Kept
    /// separate from the presentation flag so dismissing the viewer
    /// doesn't reset the carousel behind it.
    @State private var viewerIndex: Int = 0
    @State private var isViewerPresented: Bool = false

    /// Page currently visible in the hero carousel.
    @State private var carouselIndex: Int = 0

    init(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize] = [],
        locale: Locale = .current,
        makeEditViewModel: ((Record) -> AddRecordViewModel)? = nil
    ) {
        _record = State(initialValue: record)
        self.catalogs = catalogs
        self.customDrinkTypes = customDrinkTypes
        self.customDrinkSizes = customDrinkSizes
        self.locale = locale
        self.makeEditViewModel = makeEditViewModel
    }

    private var presentation: RecordDetailPresentation {
        RecordDetailPresentation.make(
            record: record,
            catalogs: catalogs,
            customDrinkTypes: customDrinkTypes,
            customDrinkSizes: customDrinkSizes,
            locale: locale
        )
    }

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.recordDetail)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    photoHero
                    headline
                    notesSection
                    placeSection
                    editedFootnote
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.xxl)
            }
            .background(Color.app.backgroundSecondary)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let makeEditViewModel {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            editViewModel = makeEditViewModel(record)
                        } label: {
                            Image(app: .edit)
                        }
                        .accessibilityLabel(Text("record.detail.edit"))
                        .accessibilityIdentifier("record.detail.edit")
                    }
                    // Without it iOS 26 draws both icons as one button.
                    if #available(iOS 26, *) {
                        ToolbarSpacer(.fixed, placement: .topBarLeading)
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isSharing = true
                    } label: {
                        Image(app: .share)
                    }
                    .accessibilityLabel(Text("share.card.a11y"))
                    .accessibilityIdentifier("record.detail.share")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("common.done")
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editViewModel) { model in
            AddRecordView(viewModel: model)
        }
        .sheet(isPresented: $isSharing) {
            let presentation = presentation
            ShareCupSheet(
                card: .make(
                    record: record,
                    drinkName: presentation.drinkName,
                    allRecords: shareCardSource.records,
                    cityIndex: shareCardSource.cityIndex,
                    locale: locale
                ),
                photoURL: presentation.photoURLs.indices.contains(carouselIndex)
                    ? presentation.photoURLs[carouselIndex]
                    : presentation.photoURLs.first
            )
        }
        .onChange(of: editViewModel?.savedRecord) { _, saved in
            // The form dismisses itself on save; picking the update up
            // here keeps this screen from showing the pre-edit values
            // underneath it.
            if let saved { record = saved }
        }
        .fullScreenCover(isPresented: $isViewerPresented) {
            RecordPhotoViewer(
                photoURLs: presentation.photoURLs,
                initialIndex: viewerIndex
            )
        }
    }

    // MARK: - Photo hero

    /// Carousel of the record's photos, or nothing at all when there
    /// are none. We deliberately don't render a grey placeholder box
    /// for photo-less records — the overwhelming majority on Free
    /// have no photo, and an empty frame would make every one of
    /// them look like a failed load.
    @ViewBuilder
    private var photoHero: some View {
        let urls = presentation.photoURLs
        if !urls.isEmpty {
            TabView(selection: $carouselIndex) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    RecordPhotoPage(url: url)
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
            .accessibilityHint(Text("record.detail.photo.hint"))
        }
    }

    // MARK: - Headline

    /// Drink, price, date and rating stacked centre-aligned. The
    /// price gets the rounded display treatment the price numpad
    /// established in C31 — it's the one number on the screen the
    /// eye should land on first.
    private var headline: some View {
        VStack(spacing: AppSpacing.xs) {
            Text(verbatim: drinkLine)
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Text(verbatim: presentation.priceText)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(verbatim: presentation.dateText)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)

            if let rating = presentation.rating {
                ratingStars(rating)
                    .padding(.top, AppSpacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var drinkLine: String {
        guard let sizeName = presentation.sizeName else {
            return presentation.drinkName
        }
        return "\(presentation.drinkName) · \(sizeName)"
    }

    private func ratingStars(_ rating: Int) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            ForEach(Record.ratingRange, id: \.self) { star in
                Image(app: star <= rating ? .star : .starOutline)
                    .font(.system(size: 15))
                    .foregroundStyle(
                        star <= rating ? Color.app.brandAccent : Color.app.textTertiary
                    )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("addRecord.rating.value \(rating)"))
    }

    // MARK: - Notes

    @ViewBuilder
    private var notesSection: some View {
        if let notes = presentation.notes {
            section(titleKey: "addRecord.section.notes") {
                Text(verbatim: notes)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .padding(AppSpacing.md)
                    .background(AppShape.lg.fill(Color.app.surfaceRaised))
                    .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            }
        }
    }

    // MARK: - Place

    /// Static map plus the address as captured when the record was
    /// saved. Tapping hands the coordinates to Apple Maps — the one
    /// action a user actually wants from a place they've been to
    /// ("take me back there"), and the reason the card isn't just a
    /// decorative thumbnail.
    private var placeSection: some View {
        section(titleKey: "addRecord.section.place") {
            VStack(alignment: .leading, spacing: 0) {
                mapCanvas
                addressBlock
            }
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .clipShape(AppShape.lg)
        }
    }

    private var mapCanvas: some View {
        Map(
            position: .constant(
                .region(MKCoordinateRegion(
                    center: presentation.coordinates.clCoordinate,
                    latitudinalMeters: 500,
                    longitudinalMeters: 500
                ))
            ),
            interactionModes: []
        )
        .frame(height: 170)
        .allowsHitTesting(false)
        .overlay { centrePin }
        .accessibilityHidden(true)
    }

    /// Same teardrop the AddRecord preview and the full picker use,
    /// so the place reads as the same object across the app.
    private var centrePin: some View {
        ZStack {
            Image(app: .pinDrop)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color.app.brandPrimary)
                .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
                .offset(y: -13)
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.4))
                .frame(width: 5, height: 5)
        }
    }

    private var addressBlock: some View {
        Button {
            openInMaps()
        } label: {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    if !presentation.placeTitle.isEmpty {
                        Text(verbatim: presentation.placeTitle)
                            .font(.app.subheadline.weight(.semibold))
                            .foregroundStyle(Color.app.textPrimary)
                            .multilineTextAlignment(.leading)
                    }
                    if !presentation.addressText.isEmpty,
                       presentation.addressText != presentation.placeTitle {
                        Text(verbatim: presentation.addressText)
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
            }
            .padding(AppSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("record.detail.openInMaps"))
    }

    private func openInMaps() {
        let item = MKMapItem(
            placemark: MKPlacemark(coordinate: presentation.coordinates.clCoordinate)
        )
        item.name = presentation.placeTitle.isEmpty ? nil : presentation.placeTitle
        item.openInMaps()
    }

    // MARK: - Footnote

    @ViewBuilder
    private var editedFootnote: some View {
        if let editedAtText = presentation.editedAtText {
            Text("record.detail.edited \(editedAtText)")
                .font(.app.caption1)
                .foregroundStyle(Color.app.textTertiary)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Section chrome

    private func section<Content: View>(
        titleKey: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(titleKey)
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
#Preview("With photo and note") {
    RecordDetailSheet(
        record: .fixture(
            rating: 4,
            notes: "Best flat white on this side of the river. Ask for the Ethiopian.",
            photoURLs: ["https://images.unsplash.com/photo-1509042239860-f550ce710b93"]
        ),
        catalogs: .preview,
        customDrinkTypes: []
    )
}

#Preview("Bare record") {
    RecordDetailSheet(
        record: .fixture(rating: nil, notes: nil),
        catalogs: .preview,
        customDrinkTypes: []
    )
}
#endif

/// One photo of the carousel. Loads through the shared cache, which the
/// share card reads as well.
private struct RecordPhotoPage: View {

    let url: URL
    @State private var image: UIImage?
    @State private var hasFailed = false

    init(url: URL) {
        self.url = url
        _image = State(initialValue: AvatarImageCache.recordPhotos.cachedImage(for: url))
    }

    var body: some View {
        ZStack {
            Color.app.backgroundSecondary
            if let image {
                // An overlay keeps a wide photo from widening the page.
                Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
            } else if hasFailed {
                VStack(spacing: AppSpacing.sm) {
                    Image(app: .photo)
                        .font(.system(size: 28))
                    Text("record.detail.photo.failed")
                        .font(.app.footnote)
                }
                .foregroundStyle(Color.app.textTertiary)
            } else {
                ProgressView()
                    .tint(Color.app.brandPrimary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .task(id: url) {
            hasFailed = false
            image = AvatarImageCache.recordPhotos.cachedImage(for: url)
            guard image == nil else { return }
            image = try? await AvatarImageCache.recordPhotos.image(for: url)
            hasFailed = image == nil && !Task.isCancelled
        }
    }
}

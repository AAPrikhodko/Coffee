import SwiftUI

/// Per-record bottom sheet opened from a pin's callout disclosure
/// chevron in the GeoMap tab (C60).
///
/// Layout
/// ------
///
/// ```
/// ┌──────────────────────────────────┐
/// │  [Done]            Record        │  inline navbar
/// ├──────────────────────────────────┤
/// │  ╭──────── photo ────────╮       │  hidden when no photos
/// │  ╰───────────────────────╯       │
/// │  ⬤ Cappuccino · 250 ml           │  drink card
/// │  📍 Pushkin Café                 │  place card
/// │     Tverskaya 7, Moscow 🇷🇺      │
/// │  📅 8 May 2026 · 14:32           │  detail rows
/// │  💵 250 ₽                        │
/// │  ⭐ ⭐ ⭐ ⭐ ⭕                   │  hidden if no rating
/// │  📝 Best one this week.          │  hidden if no note
/// │                                  │
/// │  [ 🗑 Delete record ]             │  destructive
/// └──────────────────────────────────┘
/// ```
///
/// What's deliberately deferred
/// ----------------------------
///
/// - **Edit** — Phase 6 ships delete-only (D34); the cross-tab
///   edit flow is its own future C-checkpoint reusing
///   `AddRecordView` in edit mode.
/// - **Tap-photo → full-screen viewer** — galleries this view
///   shows are pages of `AsyncImage`s; tapping doesn't zoom.
///   Adding a `.fullScreenCover` viewer is small but non-trivial
///   (gestures, pinch-to-zoom, share); deferred to a Photo polish
///   step rather than padding C60 scope.
/// - **Country flag emoji next to city** — derivation is two
///   lines, but it composes with `SF Symbol` text awkwardly on
///   narrow widths; landed in C62 next to the country-tap sheet
///   where it already does the heavy lifting.
struct RecordDetailSheet: View {

    let record: Record
    let catalogs: AppCatalogs
    let customDrinkTypes: [UserDrinkType]
    /// Async delete callback — view-model takes the record (we
    /// already have it in scope) so the parent can route through
    /// `viewModel.deleteRecord(_:)` without passing the VM here.
    let onDelete: (Record) async -> Void
    let onClose: () -> Void

    @Environment(\.locale) private var locale

    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false

    init(
        record: Record,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        onDelete: @escaping (Record) async -> Void,
        onClose: @escaping () -> Void
    ) {
        self.record = record
        self.catalogs = catalogs
        self.customDrinkTypes = customDrinkTypes
        self.onDelete = onDelete
        self.onClose = onClose
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.md) {
                    if !validPhotoURLs.isEmpty {
                        photoGallery
                    }
                    drinkCard
                    placeCard
                    detailsCard
                    if let note = record.notes, !note.isEmpty {
                        noteCard(note)
                    }
                    deleteButton
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.md)
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("geoMap.recordDetail.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { onClose() }
                        .fontWeight(.semibold)
                        .disabled(isDeleting)
                }
            }
            .alert(
                "charts.records.delete.confirm.title",
                isPresented: $showDeleteConfirm
            ) {
                Button("common.cancel", role: .cancel) { }
                Button("common.delete", role: .destructive) {
                    Task { await runDelete() }
                }
            } message: {
                Text("charts.records.delete.confirm.message")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Photo gallery

    @ViewBuilder
    private var photoGallery: some View {
        // Single photo → static AsyncImage; multi → TabView page
        // style with a tiny dot indicator. Height is fixed at
        // 240pt so the drink card lands at a predictable scroll
        // offset whether there are 0, 1 or 5 photos.
        if validPhotoURLs.count == 1, let only = validPhotoURLs.first {
            photoImage(only)
                .frame(maxWidth: .infinity)
                .frame(height: 240)
                .clipShape(AppShape.lg)
        } else {
            TabView {
                ForEach(validPhotoURLs.indices, id: \.self) { index in
                    photoImage(validPhotoURLs[index])
                        .frame(maxWidth: .infinity)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 240)
            .clipShape(AppShape.lg)
        }
    }

    @ViewBuilder
    private func photoImage(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            case .empty:
                ZStack {
                    Color.app.surfaceRaised
                    ProgressView()
                }
            case .failure:
                ZStack {
                    Color.app.surfaceRaised
                    Image(systemName: "photo")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(Color.app.textTertiary)
                }
            @unknown default:
                Color.app.surfaceRaised
            }
        }
    }

    // MARK: - Drink card

    private var drinkCard: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            drinkAvatar
            VStack(alignment: .leading, spacing: 2) {
                Text(drinkDisplayName)
                    .font(.app.title3.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                if let sizeName {
                    Text(sizeName)
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .appCard()
    }

    @ViewBuilder
    private var drinkAvatar: some View {
        ZStack {
            Circle()
                .fill(AppPalette.drinkColor(token: record.drinkTypeID).opacity(0.18))
            if let custom = customDrinkType {
                Text(custom.emoji)
                    .font(.system(size: 28))
            } else {
                Image(systemName: drinkSymbolName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(AppPalette.drinkColor(token: record.drinkTypeID))
            }
        }
        .frame(width: 56, height: 56)
    }

    // MARK: - Place card

    private var placeCard: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.app.brandPrimary.opacity(0.10)))
            VStack(alignment: .leading, spacing: 4) {
                Text(record.place.displayTitle)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                if let cityCountryLine, !cityCountryLine.isEmpty {
                    Text(cityCountryLine)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(2)
                }
                if !record.place.address.isEmpty,
                   record.place.address != record.place.displayTitle {
                    Text(record.place.address)
                        .font(.app.caption2)
                        .foregroundStyle(Color.app.textTertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .appCard()
    }

    // MARK: - Details card

    private var detailsCard: some View {
        VStack(spacing: AppSpacing.sm) {
            detailRow(
                symbol: "calendar",
                primary: dateText,
                secondary: timeText
            )
            detailRow(
                symbol: "creditcard.fill",
                primary: record.price.formatted(locale: locale),
                secondary: nil
            )
            if let rating = record.rating {
                ratingRow(rating: rating)
            }
        }
        .appCard()
    }

    private func detailRow(symbol: String, primary: String, secondary: String?) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 24)
            Text(primary)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
            Spacer(minLength: AppSpacing.sm)
            if let secondary {
                Text(secondary)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    private func ratingRow(rating: Int) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "star.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 24)
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { star in
                    Image(systemName: star <= rating ? "star.fill" : "star")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(star <= rating
                                         ? Color.app.brandAccent
                                         : Color.app.textTertiary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func noteCard(_ note: String) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "note.text")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.textSecondary)
                Text("geoMap.recordDetail.note.title")
                    .font(.app.caption1.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .textCase(.uppercase)
            }
            Text(note)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .appCard()
    }

    // MARK: - Delete

    private var deleteButton: some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text("geoMap.recordDetail.delete")
                    .font(.app.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.md)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.red.opacity(0.92))
        .disabled(isDeleting)
        .padding(.top, AppSpacing.sm)
    }

    private func runDelete() async {
        isDeleting = true
        await onDelete(record)
        // We don't manually close — the live records stream will
        // republish without `record.id`, the parent's
        // `.sheet(item: $selectedRecord)` driver becomes nil
        // because nothing in the new snapshot satisfies the bound
        // identity, and SwiftUI dismisses the sheet for us.
        // Belt-and-braces: also call onClose so a stalled stream
        // (e.g. offline) doesn't leave the sheet stuck.
        onClose()
        isDeleting = false
    }

    // MARK: - Strings

    private var customDrinkType: UserDrinkType? {
        customDrinkTypes.first { $0.id.uuidString == record.drinkTypeID }
    }

    private var drinkDisplayName: String {
        if let custom = customDrinkType {
            return custom.name
        }
        if let system = catalogs.drinkType(id: record.drinkTypeID) {
            return system.displayName
        }
        return String(localized: "geoMap.callout.unknownDrink")
    }

    private var drinkSymbolName: String {
        catalogs.drinkType(id: record.drinkTypeID)?.sfSymbolName
            ?? "cup.and.saucer.fill"
    }

    private var sizeName: String? {
        catalogs.drinkSize(id: record.drinkSizeID)?.displayName
    }

    /// `City 🇷🇺` — flag emoji appended when an alpha-2 country code
    /// is present. Both legs degrade independently: missing city
    /// drops to country code; missing country drops the flag.
    private var cityCountryLine: String? {
        var parts: [String] = []
        if let city = record.place.cityName, !city.isEmpty {
            parts.append(city)
        }
        if let code = record.place.countryCode, !code.isEmpty {
            if let flag = Self.countryFlag(for: code) {
                parts.append(flag)
            } else {
                parts.append(code)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private var dateText: String {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("dMMMy")
        return f.string(from: record.date)
    }

    private var timeText: String {
        let f = DateFormatter()
        f.locale = locale
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: record.date)
    }

    private var validPhotoURLs: [URL] {
        record.photoURLs.compactMap { URL(string: $0) }
    }

    /// Mirrors `ChartsFilterChipsRow.countryFlag(for:)`. Defensive
    /// against legacy / hand-typed values that aren't 2 ASCII
    /// letters.
    private static func countryFlag(for code: String) -> String? {
        let trimmed = code.uppercased()
        guard trimmed.count == 2,
              trimmed.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        let base: UInt32 = 127_397 // 0x1F1E6 - 'A'
        var scalars = String.UnicodeScalarView()
        for scalar in trimmed.unicodeScalars {
            guard let merged = UnicodeScalar(base + scalar.value) else { return nil }
            scalars.append(merged)
        }
        return String(scalars)
    }
}

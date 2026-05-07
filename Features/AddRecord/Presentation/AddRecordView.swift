import SwiftUI

/// "New record" form.
///
/// Lays out four sections (per Phase 2 spec line 112):
///
/// 1. Drink — type + size pickers, push to a list view.
/// 2. Price — amount + currency. Currency push to searchable list.
/// 3. Date — wheel `DatePicker` with `displayedComponents: .date`,
///    upper bound = today.
/// 4. Place — type picker + map preview placeholder. The map flow
///    lands in C27; this section currently shows a disabled "coming
///    next" hint so the form looks complete.
///
/// Wraps everything in its own `NavigationStack` so the screen is
/// self-contained — host views push it via NavigationLink or present
/// it as a sheet without leaking pickers into the parent stack.
public struct AddRecordView: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    /// Disclosure state for the rating + note section. Collapsed by
    /// default — the spec calls these fields "optional", so we
    /// don't want them stealing the user's first-glance attention.
    /// Local `@State` (not driven by the view model) because the
    /// expansion is purely a presentation concern with no impact
    /// on the saved record.
    @State private var isOptionalExpanded: Bool = false

    /// Drives the custom-numpad price-input sheet. Local `@State`
    /// for the same reason: the sheet edits the draft directly, the
    /// view model doesn't need to know whether the sheet is up.
    @State private var isPriceSheetPresented: Bool = false

    public init(viewModel: AddRecordViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            Form {
                drinkSection
                priceSection
                dateSection
                placeSection
                AddRecordPhotosSection(viewModel: viewModel)
                optionalSection
                if let topLevelError = viewModel.topLevelError {
                    errorSection(topLevelError)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("addRecord.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(isPresented: $isPriceSheetPresented) {
                AddRecordPriceInputSheet(viewModel: viewModel)
            }
            // Photo-cap paywall lives on the form (not the photos
            // section) because `.sheet` modifiers higher in the
            // hierarchy compose more reliably than ones nested
            // inside a `Section`. The picker-side custom-entity
            // paywalls (C35) are scoped to their own pickers — no
            // collision with this one because they're on different
            // navigation stacks.
            .sheet(isPresented: photoPaywallBinding) {
                PaywallSheet(block: viewModel.paywallBlock) {
                    viewModel.dismissPaywall()
                }
            }
            .onChange(of: viewModel.savedRecord) { _, saved in
                if saved != nil { dismiss() }
            }
            .task {
                // Holds the user-drink-types subscription open for
                // the lifetime of the form. SwiftUI cancels the
                // task on dismiss; the repository's `onTermination`
                // unhooks the Firestore listener.
                await viewModel.start()
            }
        }
    }

    /// Drives the photo-paywall sheet. We bind on the photo case of
    /// `BlockReason` only — custom-entity paywalls (C35) live on
    /// the picker views and don't bubble up here.
    private var photoPaywallBinding: Binding<Bool> {
        Binding(
            get: {
                guard case .photoLimitReached = viewModel.paywallBlock else { return false }
                return true
            },
            set: { isPresented in
                if !isPresented { viewModel.dismissPaywall() }
            }
        )
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.action.cancel") { dismiss() }
                .accessibilityIdentifier("addRecord.cancel")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("addRecord.action.add") {
                Task { await viewModel.submit() }
            }
            .fontWeight(.semibold)
            .disabled(!viewModel.canSubmit)
            .accessibilityIdentifier("addRecord.submit")
        }
    }

    // MARK: - Sections

    private var drinkSection: some View {
        Section {
            NavigationLink {
                AddRecordDrinkPicker(viewModel: viewModel)
            } label: {
                pickerRow(
                    label: "addRecord.field.drinkType",
                    value: viewModel.selectedDrinkTypeChoice?.displayName,
                    placeholder: "addRecord.placeholder.choose"
                )
            }
            .accessibilityIdentifier("addRecord.drinkType")

            NavigationLink {
                AddRecordSizePicker(viewModel: viewModel)
            } label: {
                pickerRow(
                    label: "addRecord.field.drinkSize",
                    value: viewModel.selectedDrinkSizeChoice?.displayName,
                    placeholder: "addRecord.placeholder.choose"
                )
            }
            .accessibilityIdentifier("addRecord.drinkSize")
        } header: {
            Text("addRecord.section.drink")
        }
    }

    private var priceSection: some View {
        Section {
            Button {
                isPriceSheetPresented = true
            } label: {
                HStack(spacing: AppSpacing.md) {
                    Text("addRecord.field.amount")
                        .foregroundStyle(Color.app.textPrimary)
                    Spacer()
                    priceSummary
                    Image(app: .chevronRight)
                        .imageScale(.small)
                        .foregroundStyle(Color.app.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addRecord.priceRow")
        } header: {
            Text("addRecord.section.price")
        }
    }

    /// Trailing text on the price row: locale-formatted amount
    /// (placeholder color when empty) followed by the currency code,
    /// matching the iOS pattern for read-only summary rows.
    @ViewBuilder
    private var priceSummary: some View {
        let isEmpty = viewModel.draft.priceAmountText.isEmpty
        let amount = AddRecordNumpadEngine.displayString(
            text: viewModel.draft.priceAmountText,
            locale: .current
        )
        HStack(spacing: AppSpacing.xs) {
            Text(amount)
                .foregroundStyle(isEmpty ? Color.app.textTertiary : Color.app.textPrimary)
            Text(viewModel.selectedCurrency?.code ?? viewModel.draft.currencyCode)
                .foregroundStyle(Color.app.textSecondary)
        }
        .font(.app.body)
        .monospacedDigit()
    }

    private var dateSection: some View {
        Section {
            DatePicker(
                "addRecord.field.date",
                selection: $viewModel.draft.date,
                in: viewModel.minAllowedDate...viewModel.maxAllowedDate,
                displayedComponents: .date
            )
            .accessibilityIdentifier("addRecord.date")
        } header: {
            Text("addRecord.section.date")
        }
    }

    private var placeSection: some View {
        Section {
            NavigationLink {
                AddRecordPlaceTypePicker(viewModel: viewModel)
            } label: {
                pickerRow(
                    label: "addRecord.field.placeType",
                    value: viewModel.selectedPlaceTypeChoice?.displayName,
                    placeholder: "addRecord.placeholder.choose"
                )
            }
            .accessibilityIdentifier("addRecord.placeType")

            NavigationLink {
                LocationDetailMapView(
                    viewModel: viewModel.makeDetailMapViewModel(),
                    searchViewModelFactory: { current in
                        viewModel.makeSearchViewModel(currentRegion: current)
                    },
                    onSelect: { picked in viewModel.setPlace(picked) }
                )
            } label: {
                AddRecordMapPreview(
                    place: viewModel.draft.place,
                    fallbackCoordinates: viewModel.defaultPlaceCoordinates
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addRecord.placePicker")
        } header: {
            Text("addRecord.section.place")
        }
    }

    private var optionalSection: some View {
        Section {
            DisclosureGroup(isExpanded: $isOptionalExpanded) {
                ratingRow
                noteEditor
            } label: {
                Text("addRecord.section.optional")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textSecondary)
                    .accessibilityIdentifier("addRecord.optionalDisclosure")
            }
        }
    }

    private var ratingRow: some View {
        HStack(spacing: AppSpacing.md) {
            Text("addRecord.field.rating")
                .foregroundStyle(Color.app.textPrimary)
            Spacer()
            AddRecordRatingPicker(rating: $viewModel.draft.rating)
                .accessibilityIdentifier("addRecord.rating")
        }
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            TextField(
                "addRecord.placeholder.notes",
                text: $viewModel.draft.notes,
                axis: .vertical
            )
            .lineLimit(3...6)
            .textInputAutocapitalization(.sentences)
            .accessibilityIdentifier("addRecord.notes")

            HStack {
                Spacer()
                Text(verbatim: "\(viewModel.draft.notes.count)/\(AddRecordDraft.maxNotesLength)")
                    .font(.app.caption2)
                    .foregroundStyle(noteCounterColor)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
        }
    }

    /// Counter goes warm-amber once the user is bumping into the
    /// 1000-char limit. We don't actively block typing — the draft
    /// truncates on `build(...)` — but the colour change makes it
    /// obvious that further keystrokes won't survive the save.
    private var noteCounterColor: Color {
        viewModel.draft.notes.count >= AddRecordDraft.maxNotesLength
            ? Color.app.warning
            : Color.app.textTertiary
    }

    private func errorSection(_ error: AddRecordError) -> some View {
        Section {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                Image(app: .error)
                    .foregroundStyle(Color.app.error)
                Text(error.localizedMessageKey)
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer(minLength: AppSpacing.sm)
                Button {
                    viewModel.dismissTopLevelError()
                } label: {
                    Image(app: .close)
                        .foregroundStyle(Color.app.textTertiary)
                }
                .buttonStyle(.plain)
            }
            .accessibilityIdentifier("addRecord.error")
        }
    }

    // MARK: - Picker row helper

    @ViewBuilder
    private func pickerRow(
        label: LocalizedStringKey,
        value: String?,
        placeholder: LocalizedStringKey
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            Text(label)
                .foregroundStyle(Color.app.textPrimary)
            Spacer()
            if let value, !value.isEmpty {
                Text(value)
                    .foregroundStyle(Color.app.textSecondary)
            } else {
                Text(placeholder)
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
    }
}

// MARK: - Error copy

private extension AddRecordError {
    var localizedMessageKey: LocalizedStringKey {
        switch self {
        case .invalidDraft:                 return "addRecord.error.invalidDraft"
        case .permissionDenied:             return "addRecord.error.permissionDenied"
        case .offline:                      return "addRecord.error.offline"
        case .photoUploadFailed(let reason):
            switch reason {
            case .permissionDenied:         return "addRecord.error.photoUpload.permissionDenied"
            case .offline:                  return "addRecord.error.photoUpload.offline"
            case .sizeExceeded:             return "addRecord.error.photoUpload.sizeExceeded"
            case .storageNotProvisioned:    return "addRecord.error.photoUpload.storageNotProvisioned"
            case .other:                    return "addRecord.error.photoUpload.unknown"
            }
        case .underlying:                   return "addRecord.error.unknown"
        }
    }
}

#if DEBUG
#Preview("AddRecord — empty") {
    let container = ServiceContainer.preview()
    return AddRecordView(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository
        )
    )
}

#Preview("AddRecord — pre-filled") {
    let container = ServiceContainer.preview()
    return AddRecordView(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "EUR",
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository,
            initialDraft: AddRecordDraft(
                drinkTypeID: "americano",
                drinkSizeID: "ml250",
                priceAmountText: "3.50",
                currencyCode: "EUR",
                placeTypeID: "cafe"
            )
        )
    )
}
#endif

import SwiftUI

/// "New record" form.
///
/// **Post-C95 layout** — six top-level Form sections, each headed by
/// a brand-amber SF Symbol icon (Apple Settings sub-page idiom):
///
/// 1. **Drink** (`cup.and.saucer.fill`) — inline `Picker(.wheel)`
///    expanded on tap, "Manage all drinks" footer pushes the full
///    `AddRecordDrinkPicker` for add-custom / delete flows.
/// 2. **Size** (`mug.fill`) — same inline-wheel pattern for sizes.
///    Drink + size share a single `InlinePicker` state so only one
///    wheel is open at a time.
/// 3. **Price** (`creditcard.fill`) — tap → numpad sheet (`.medium`
///    detent after C96).
/// 4. **Date** (`calendar`) — inline `DatePicker(.date)` clamped to
///    `[registeredAt, now]`.
/// 5. **Place** (`mappin.and.ellipse`) — map preview pushes
///    `LocationDetailMapView` for pin and address selection. The
///    place-type picker that previously lived here moved to the
///    wizard's Step 3 in C97 — placeTypeID is auto-derived from the
///    POI category in C96, so the daily-log path doesn't surface
///    it.
/// 6. **Photos / Optional / Error** — unchanged from C30/C36.
///
/// **Smart defaults (C95).** When the host (`HomeViewModel.makeAddRecordViewModel`)
/// builds the VM it pre-seeds the draft with the user's most-recent
/// drink type, size and place type via `AddRecordSmartDefaults`.
/// Caller-provided fields (Calendar's per-day flow, GeoMap's
/// prefill) win over the memory.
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

    /// Inline wheel-picker expansion state for drink and size rows
    /// (C95). Tap on the row toggles the wheel — one wheel open at
    /// a time so the form never gets taller than necessary. Mirrors
    /// Apple Calendar's "Repeat" / "Alert" inline drill-down (tap
    /// row → wheel slides in below; tap again → collapses).
    @State private var expandedInlinePicker: InlinePicker?

    /// Identifies which inline wheel is currently expanded. Used
    /// rather than two parallel `Bool` flags so the "single open at
    /// a time" rule is enforced at the type level.
    private enum InlinePicker {
        case drinkType
        case drinkSize
    }

    public init(viewModel: AddRecordViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            Form {
                drinkSection
                sizeSection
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
                async let observation: Void = viewModel.start()
                // C96: best-effort one-shot fill of place + place-
                // type from the device's coordinates. Runs in
                // parallel with `start()` so the user can already
                // type drink/size/price while the radio fires up
                // its first GPS fix.
                async let autoDetect: Void = viewModel.autoDetectInitialPlaceIfNeeded()
                _ = await (observation, autoDetect)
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
            addCTAPill
        }
    }

    /// Toolbar trailing CTA — brand-amber pill (Apple Reminders "Done"
    /// idiom). Visually warmer than a plain blue text button, and the
    /// shape mutates into the `Next →` / `Add` variants used by the
    /// wizard step CTAs introduced in C97 — keeping a single visual
    /// language for the form's primary action across all steps.
    private var addCTAPill: some View {
        Button {
            Task { await viewModel.submit() }
        } label: {
            Text("addRecord.action.add")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.vertical, AppSpacing.xs)
                .padding(.horizontal, AppSpacing.md)
                .background(
                    Capsule().fill(Color.app.brandPrimary.opacity(0.12))
                )
                .opacity(viewModel.canSubmit ? 1.0 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!viewModel.canSubmit)
        .accessibilityIdentifier("addRecord.submit")
    }

    // MARK: - Sections

    /// Drink section — `Picker(.wheel)` collapsed by default, expands
    /// inline on tap (Apple Calendar "Repeat" pattern). Below the
    /// wheel, a single "Manage all drinks" row pushes the full
    /// `AddRecordDrinkPicker` for add-custom and delete flows. Sister
    /// section for size lives just below — they share the
    /// `InlinePicker` state so only one wheel is open at a time.
    private var drinkSection: some View {
        Section {
            inlinePickerRow(
                label: "addRecord.field.drinkType",
                value: viewModel.selectedDrinkTypeChoice?.displayName,
                kind: .drinkType,
                identifier: "addRecord.drinkType"
            )

            if expandedInlinePicker == .drinkType {
                drinkTypeWheel
                managePushRow(
                    label: "addRecord.drinkType.manage",
                    destination: { AddRecordDrinkPicker(viewModel: viewModel) },
                    identifier: "addRecord.drinkType.manage"
                )
            }
        } header: {
            sectionHeader("addRecord.section.drink", systemImage: "cup.and.saucer.fill")
        }
    }

    private var sizeSection: some View {
        Section {
            inlinePickerRow(
                label: "addRecord.field.drinkSize",
                value: viewModel.selectedDrinkSizeChoice?.displayName,
                kind: .drinkSize,
                identifier: "addRecord.drinkSize"
            )

            if expandedInlinePicker == .drinkSize {
                drinkSizeWheel
                managePushRow(
                    label: "addRecord.drinkSize.manage",
                    destination: { AddRecordSizePicker(viewModel: viewModel) },
                    identifier: "addRecord.drinkSize.manage"
                )
            }
        } header: {
            sectionHeader("addRecord.section.size", systemImage: "mug.fill")
        }
    }

    /// Tappable row with right-aligned current value (Apple Clock
    /// "Repeat" idiom). Trailing chevron flips up/down based on the
    /// expanded wheel — the user reads the affordance without
    /// having to remember "tap to expand".
    @ViewBuilder
    private func inlinePickerRow(
        label: LocalizedStringKey,
        value: String?,
        kind: InlinePicker,
        identifier: String
    ) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                if expandedInlinePicker == kind {
                    expandedInlinePicker = nil
                } else {
                    expandedInlinePicker = kind
                }
            }
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(label)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if let value, !value.isEmpty {
                    Text(value)
                        .foregroundStyle(Color.app.textSecondary)
                } else {
                    Text("addRecord.placeholder.choose")
                        .foregroundStyle(Color.app.textTertiary)
                }
                Image(systemName: expandedInlinePicker == kind ? "chevron.up" : "chevron.down")
                    .imageScale(.small)
                    .foregroundStyle(Color.app.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    /// Drink wheel. Custom drinks render with their user-chosen emoji
    /// prefix, system drinks render plain (all eight bundled drinks
    /// share the same SF Symbol — adding the same emoji to every row
    /// would just be noise). The visual asymmetry doubles as the
    /// section divider: glance tells you which rows are "yours".
    private var drinkTypeWheel: some View {
        Picker(
            selection: $viewModel.draft.drinkTypeID,
            content: {
                ForEach(viewModel.customDrinkTypes) { custom in
                    Text(verbatim: "\(custom.emoji) \(custom.name)")
                        .tag(custom.id.uuidString as String?)
                }
                ForEach(viewModel.systemDrinkTypes) { system in
                    Text(LocalizedStringKey(system.localizationKey))
                        .tag(system.id as String?)
                }
            },
            label: { Text("addRecord.field.drinkType") }
        )
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .clipped()
        .accessibilityIdentifier("addRecord.drinkType.wheel")
    }

    private var drinkSizeWheel: some View {
        Picker(
            selection: $viewModel.draft.drinkSizeID,
            content: {
                ForEach(viewModel.customDrinkSizes) { custom in
                    Text(custom.displayName)
                        .tag(custom.id.uuidString as String?)
                }
                ForEach(viewModel.systemDrinkSizes) { system in
                    Text(system.displayName)
                        .tag(system.id as String?)
                }
            },
            label: { Text("addRecord.field.drinkSize") }
        )
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .clipped()
        .accessibilityIdentifier("addRecord.drinkSize.wheel")
    }

    /// "Manage all …" footer pushes the full picker view (with custom-
    /// add and swipe-to-delete affordances). The wheel covers 99% of
    /// the daily-log path; this row is the escape hatch for power-
    /// users adding a new drink type / size.
    @ViewBuilder
    private func managePushRow<Destination: View>(
        label: LocalizedStringKey,
        destination: @escaping () -> Destination,
        identifier: String
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack {
                Text(label)
                    .foregroundStyle(Color.app.brandPrimary)
                Spacer()
            }
        }
        .accessibilityIdentifier(identifier)
    }

    /// Section header with a brand-amber-tinted SF Symbol prefix.
    /// Apple Settings sub-pages use the same idiom (Notifications,
    /// Privacy & Security) — the icon turns the otherwise-uppercase
    /// header into a warm visual anchor.
    @ViewBuilder
    private func sectionHeader(_ titleKey: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.app.brandPrimary)
                .imageScale(.small)
            Text(titleKey)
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
            sectionHeader("addRecord.section.price", systemImage: "creditcard.fill")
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
            sectionHeader("addRecord.section.date", systemImage: "calendar")
        }
    }

    /// Place section is now map-only — the place-type picker moved to
    /// the wizard's Step 3 in C97 (auto-derived from POI category in
    /// C96). Keeping just the map row here makes the daily-log path
    /// shorter and matches the Apple Calendar event-location idiom
    /// (one tap = one detail screen for both pin and address).
    private var placeSection: some View {
        Section {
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
                    fallbackCoordinates: viewModel.defaultPlaceCoordinates,
                    isAutoDetecting: viewModel.isAutoDetectingPlace
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addRecord.placePicker")
        } header: {
            sectionHeader("addRecord.section.place", systemImage: "mappin.and.ellipse")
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

import SwiftUI

/// "New record" wizard — 3-step thematic chain (W3-A, C97).
///
/// Replaces the single-Form layout from C95/C96 with three short
/// pages, each carrying a question-style headline so the form
/// reads as a small conversation instead of a tax return:
///
/// 1. **What did you have?** — drink, size, price.
///    Mandatory; CTA "Continue" is gated on all three being valid.
/// 2. **Pin the moment** — date and place. Auto-detect keeps
///    running under the hood (started from the outer `.task`),
///    so by the time the user lands on Step 2 the map preview
///    usually already carries an address. Mandatory; CTA
///    "Continue" is gated on `place != nil` and a valid date.
/// 3. **Make it yours** — photos, rating, notes, and an optional
///    place-type override slot for the row dropped from page 1
///    in C95. All optional; CTA "Add coffee" calls `submit()`.
///
/// Apple precedents
/// ----------------
///
/// - Step indicator: three small dots, `iOS PageControl` idiom.
///   Tap a past dot to step back; future dots are non-tappable
///   (forward navigation requires passing each step's gate).
/// - Hero block: rounded brand-tinted card with question +
///   subtitle + SF Symbol — mirrors Apple Wallet's "Add Card"
///   onboarding pages.
/// - CTA pill: same brand-amber capsule from C95, now sticky
///   bottom on every step. Step 3 swaps the label to
///   "Add coffee" and routes to `submit()` instead of
///   advancing.
///
/// State strategy
/// --------------
///
/// `AddRecordViewModel.draft` is the single source of truth for
/// every field across all three steps. Going back-and-forth
/// preserves user input automatically. Local `@State` is reserved
/// for purely presentational concerns (current step, expanded
/// inline wheel, price-sheet presentation).
public struct AddRecordView: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    /// Active wizard step. Starts at `.what`; advances on each
    /// CTA tap until Step 3 calls `submit()`.
    @State private var step: WizardStep = .what

    /// Drives the custom-numpad price-input sheet. Local `@State`
    /// because the sheet edits the draft directly — the view model
    /// doesn't need to know whether the sheet is up.
    @State private var isPriceSheetPresented: Bool = false

    /// Inline wheel-picker expansion state for the drink and size
    /// rows on Step 1. Tap on the row toggles the wheel — one
    /// wheel open at a time so the page never gets taller than
    /// necessary. Mirrors Apple Calendar's "Repeat" / "Alert"
    /// inline drill-down. Reset on every step transition so
    /// returning to Step 1 from Step 2 doesn't revive a stale
    /// expansion.
    @State private var expandedInlinePicker: InlinePicker?

    /// Identifies which inline wheel is currently expanded. Used
    /// rather than two parallel `Bool` flags so the "single open
    /// at a time" rule is enforced at the type level.
    private enum InlinePicker {
        case drinkType
        case drinkSize
    }

    /// Three thematic pages of the wizard. `Int` raw values double
    /// as the dot index, so `.allCases` powers the page indicator
    /// without an extra mapping.
    private enum WizardStep: Int, CaseIterable, Identifiable {
        case what    // drink / size / price
        case pin     // date / place
        case make    // photos / rating / notes / place-type override

        var id: Int { rawValue }

        var headline: LocalizedStringKey {
            switch self {
            case .what: return "addRecord.wizard.step1.headline"
            case .pin:  return "addRecord.wizard.step2.headline"
            case .make: return "addRecord.wizard.step3.headline"
            }
        }

        var subtitle: LocalizedStringKey {
            switch self {
            case .what: return "addRecord.wizard.step1.sub"
            case .pin:  return "addRecord.wizard.step2.sub"
            case .make: return "addRecord.wizard.step3.sub"
            }
        }

        var symbol: String {
            switch self {
            case .what: return "cup.and.saucer.fill"
            case .pin:  return "mappin.and.ellipse"
            case .make: return "sparkles"
            }
        }
    }

    public init(viewModel: AddRecordViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stepIndicator
                stepHero
                stepFormContainer
                Spacer(minLength: 0)
                ctaBar
            }
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("addRecord.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { cancelToolbar }
            .sheet(isPresented: $isPriceSheetPresented) {
                AddRecordPriceInputSheet(viewModel: viewModel)
            }
            .sheet(isPresented: photoPaywallBinding) {
                PaywallSheet(block: viewModel.paywallBlock) {
                    viewModel.dismissPaywall()
                }
            }
            .onChange(of: viewModel.savedRecord) { _, saved in
                if saved != nil { dismiss() }
            }
            .task {
                // start() observes custom drinks/sizes/places +
                // recents; autoDetect fills place + placeTypeID
                // from device coordinates. They run in parallel
                // so the user can already type drink/size/price
                // on Step 1 while the radio fires up its first
                // GPS fix.
                async let observation: Void = viewModel.start()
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
    private var cancelToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.action.cancel") { dismiss() }
                .accessibilityIdentifier("addRecord.cancel")
        }
    }

    // MARK: - Step indicator

    /// Three small dots — Apple PageControl idiom. Active dot is
    /// brand-primary at full opacity; passed dots stay
    /// brand-primary at low opacity (signals "you can come back");
    /// future dots are textTertiary (signals "not reachable yet").
    /// Past dots are tappable so the user can step back without
    /// hunting for a back button. Forward jumps are gated by the
    /// CTA pill — we never let the user skip a mandatory step
    /// just by tapping ahead.
    private var stepIndicator: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(WizardStep.allCases) { dot in
                dotButton(for: dot)
            }
        }
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("addRecord.wizard.indicator.a11y \(step.rawValue + 1) \(WizardStep.allCases.count)"))
    }

    @ViewBuilder
    private func dotButton(for dot: WizardStep) -> some View {
        let isCurrent = dot == step
        let isPast = dot.rawValue < step.rawValue
        let fill: Color = {
            if isCurrent { return Color.app.brandPrimary }
            if isPast    { return Color.app.brandPrimary.opacity(0.35) }
            return Color.app.textTertiary.opacity(0.4)
        }()
        Button {
            guard isPast else { return }
            withAnimation(.snappy(duration: 0.22)) {
                step = dot
                expandedInlinePicker = nil
            }
        } label: {
            Circle()
                .fill(fill)
                .frame(width: isCurrent ? 9 : 7, height: isCurrent ? 9 : 7)
                .animation(.snappy(duration: 0.22), value: step)
        }
        .buttonStyle(.plain)
        .disabled(!isPast)
        .accessibilityHidden(true)
    }

    // MARK: - Step hero

    /// Rounded brand-tinted card with the question headline, a soft
    /// subtitle and an SF Symbol — Apple Wallet "Add Card"
    /// onboarding idiom. Compact (~88pt) so it doesn't eat scroll
    /// real estate; cross-fades on step transitions.
    private var stepHero: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: step.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(step.headline)
                    .font(.app.title3.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(step.subtitle)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(step)
        .transition(.opacity.combined(with: .move(edge: .top)))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Step body

    /// Wrapping container that sliding-cross-fades the form when
    /// `step` changes. The `id(step)` forces SwiftUI to treat each
    /// step's `Form` as a fresh subtree so the `.transition`
    /// modifier actually fires.
    private var stepFormContainer: some View {
        ZStack {
            switch step {
            case .what: stepWhatForm
            case .pin:  stepPinForm
            case .make: stepMakeForm
            }
        }
        .id(step)
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        ))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Step 1 — What did you have?

    private var stepWhatForm: some View {
        Form {
            drinkSection
            sizeSection
            priceSection
            if let topLevelError = viewModel.topLevelError {
                errorSection(topLevelError)
            }
        }
        .scrollContentBackground(.hidden)
    }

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

    // MARK: - Step 2 — Pin the moment

    private var stepPinForm: some View {
        Form {
            dateSection
            placeSection
            if let topLevelError = viewModel.topLevelError {
                errorSection(topLevelError)
            }
        }
        .scrollContentBackground(.hidden)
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

    // MARK: - Step 3 — Make it yours

    private var stepMakeForm: some View {
        Form {
            AddRecordPhotosSection(viewModel: viewModel)
            ratingSection
            notesSection
            placeTypeOverrideSection
            if let topLevelError = viewModel.topLevelError {
                errorSection(topLevelError)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var ratingSection: some View {
        Section {
            HStack(spacing: AppSpacing.md) {
                Text("addRecord.field.rating")
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                AddRecordRatingPicker(rating: $viewModel.draft.rating)
                    .accessibilityIdentifier("addRecord.rating")
            }
        } header: {
            sectionHeader("addRecord.section.rating", systemImage: "star.fill")
        }
    }

    private var notesSection: some View {
        Section {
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
        } header: {
            sectionHeader("addRecord.section.notes", systemImage: "text.bubble.fill")
        }
    }

    /// Optional override slot for the place-type the auto-detect
    /// path filled in from the snapped POI's category. The picker
    /// covers the long tail (office / home / park / hotel / …) the
    /// MapKit POI categories don't expose.
    private var placeTypeOverrideSection: some View {
        Section {
            NavigationLink {
                AddRecordPlaceTypePicker(viewModel: viewModel)
            } label: {
                HStack(spacing: AppSpacing.md) {
                    Text("addRecord.field.placeType")
                        .foregroundStyle(Color.app.textPrimary)
                    Spacer()
                    if let choice = viewModel.selectedPlaceTypeChoice {
                        Text(choice.displayName)
                            .foregroundStyle(Color.app.textSecondary)
                            .lineLimit(1)
                    } else {
                        Text("addRecord.placeholder.choose")
                            .foregroundStyle(Color.app.textTertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("addRecord.placeTypeRow")
        } header: {
            sectionHeader("addRecord.section.placeType", systemImage: "tag.fill")
        }
    }

    // MARK: - CTA bar

    /// Sticky bottom CTA bar. Step 1/2 show a brand-amber "Continue"
    /// pill that advances when its step's mandatory fields are
    /// valid. Step 3's pill flips to "Add coffee" and routes to
    /// `submit()` — the same call site the C95/C96 toolbar pill
    /// used, so existing tests / VM contract are unchanged.
    private var ctaBar: some View {
        VStack(spacing: 0) {
            ctaPill
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm)
        }
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var ctaPill: some View {
        let enabled = isCurrentStepCTAEnabled
        Button {
            advanceFromCurrentStep()
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Text(currentCTALabel)
                    .font(.app.headline)
                if step != .make {
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                }
            }
            .foregroundStyle(Color.app.textOnBrand)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                Capsule().fill(enabled ? Color.app.brandPrimary : Color.app.brandPrimary.opacity(0.35))
            )
            .opacity(enabled ? 1.0 : 0.85)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || viewModel.isSubmitting)
        .accessibilityIdentifier("addRecord.submit")
    }

    private var currentCTALabel: LocalizedStringKey {
        switch step {
        case .what, .pin: return "addRecord.wizard.continue"
        case .make:       return "addRecord.action.add"
        }
    }

    /// Per-step gate. Step 1 needs drink + size + valid price /
    /// currency; Step 2 needs `place` and a valid date; Step 3 is
    /// the full draft validity check (covers anything the user
    /// might have invalidated by stepping back).
    private var isCurrentStepCTAEnabled: Bool {
        let invalid = viewModel.invalidFields
        switch step {
        case .what:
            return invalid.intersection([.drinkType, .drinkSize, .priceAmount, .currency]).isEmpty
        case .pin:
            return invalid.intersection([.date, .place]).isEmpty
        case .make:
            return viewModel.canSubmit
        }
    }

    private func advanceFromCurrentStep() {
        switch step {
        case .what:
            withAnimation(.snappy(duration: 0.25)) {
                step = .pin
                expandedInlinePicker = nil
            }
        case .pin:
            withAnimation(.snappy(duration: 0.25)) {
                step = .make
                expandedInlinePicker = nil
            }
        case .make:
            Task { await viewModel.submit() }
        }
    }

    // MARK: - Reusable helpers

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

    @ViewBuilder
    private func sectionHeader(_ titleKey: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.app.brandPrimary)
                .imageScale(.small)
            Text(titleKey)
        }
    }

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
#Preview("Wizard — empty (Step 1)") {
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

#Preview("Wizard — pre-filled (Step 1)") {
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

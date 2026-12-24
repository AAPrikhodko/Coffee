import SwiftUI
import PhotosUI

/// "New record" wizard — 3-step thematic chain (W3-A, polished in C97.1).
///
/// The form is split into three short pages so it reads as a small
/// conversation instead of a tax return:
///
/// 1. **What's in your cup?** — drink, size, price (mandatory).
/// 2. **Pin the moment** — date, place (mandatory).
/// 3. **Add the details** — photos, rating, place-type, notes (optional).
///
/// C97.1 polish — what changed
/// ---------------------------
///
/// - **Free navigation**. The body is a `TabView(.page)` so the user
///   can horizontally swipe between Step 1↔2↔3 and re-edit anything
///   at any point. The same swipe is wired to `Back`/`Next` buttons
///   in the navigation bar (Cancel/Next on Step 1, Back/Next on
///   Step 2, Back/Add on Step 3). There is no "Continue" pill at the
///   bottom anymore — the toolbar holds every navigation control.
/// - **Validation feedback** lives in a single bottom indicator
///   (3 numbered badges connected by a line, sitting in the
///   `safeAreaInset(edge: .bottom)`). A badge with a checkmark =
///   that step's mandatory fields are all filled. A badge with the
///   step number = something is still missing. Tap a badge to jump
///   straight to that step. When the user is on Step 3 and tries
///   `Add` while invalid, a small caption under the indicator
///   spells out which step still needs work — so they know without
///   guessing.
/// - **Centered hero** on every page (icon + question; Step 3 adds
///   "Who sees it" for someone who shares).
///   Apple Wallet "Add Card" idiom; the rest of the page (section
///   headers, rows) keeps the standard left-aligned `Form` look.
/// - **Section labels are thematic** (Your brew / How big? / How
///   much? / When? / Where? / Worth it? / The setting / Coffee
///   thoughts) so the page header doesn't echo the row label
///   verbatim ("Drink: Espresso" sits cleanly under "Your brew").
/// - **Inline wheels** for drink, size and place-type (Apple
///   Calendar Repeat/Alert idiom) — tap a row, the wheel expands
///   under it; "Manage all …" footer pushes to the full picker.
/// - **No row chevrons** anywhere. Apple Settings drops the chevron
///   on rows that obviously drill down, and so do we.
/// - **Map preview** is full-bleed (no leading icon on the address
///   capsule); place-type chevron and "Tap to choose" hint are
///   gone. Auto-detect (C96) still fills the place + place-type the
///   moment the form appears.
/// - **Numpad currency chip** drops the `$/€/¥` glyph (it duplicates
///   the same symbol shown in the amount display two rows below).
///   Only the ISO code stays.
///
/// State strategy
/// --------------
///
/// `AddRecordViewModel.draft` is the single source of truth for
/// every field across all three steps; going back-and-forth
/// preserves user input automatically. Local `@State` is reserved
/// for purely presentational concerns:
///
/// - `step` — currently visible page.
/// - `expandedInlinePicker` — which inline wheel (if any) is open.
///   Reset on every step transition so returning to Step 1 from
///   Step 3 doesn't revive a stale expansion.
/// - `isPriceSheetPresented` — drives the numpad sheet.
/// - `didAttemptSubmit` — set when the user taps `Add` while
///   `canSubmit == false`. Surfaces the "missing fields" caption
///   under the indicator so we don't nag on first appearance but
///   do explain after the user explicitly tries to submit.
public struct AddRecordView: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    /// Honours the "Reduce Motion" accessibility toggle — when on, the
    /// current-step ring stops pulsing and stays static. Apple's HIG
    /// requires every decorative repeating animation to do this.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var step: WizardStep = .what
    @State private var isPriceSheetPresented: Bool = false
    @State private var expandedInlinePicker: InlinePicker?

    /// Flips `true` the first time the user taps `Add` while the
    /// draft is invalid. Drives the "missing fields" caption under
    /// the bottom indicator. Reset to `false` on submit success
    /// (the form dismisses anyway, but defensive).
    @State private var didAttemptSubmit: Bool = false
    /// A vertical `TextField` turns Return into a newline, so the notes
    /// keyboard has no built-in way out — hence the Done button,
    /// interactive scroll-dismiss, and clearing focus on every step change.
    @FocusState private var isNotesFocused: Bool
    @State private var isCameraPresented: Bool = false
    @State private var isPhotosPickerPresented: Bool = false
    @State private var pickerSelection: [PhotosPickerItem] = []

    /// Identifies which inline wheel is currently expanded. Used
    /// rather than parallel `Bool` flags so the "single open at a
    /// time" rule is enforced at the type level.
    private enum InlinePicker {
        case drinkType
        case drinkSize
        case placeType
    }

    /// Three thematic pages of the wizard. `Int` raw values double
    /// as the step index, so `.allCases` powers the bottom badge
    /// indicator without an extra mapping.
    private enum WizardStep: Int, CaseIterable, Identifiable {
        case what    // drink / size / price
        case pin     // date / place
        case make    // photos / rating / place-type / notes

        var id: Int { rawValue }

        var headline: LocalizedStringKey {
            switch self {
            case .what: return "addRecord.wizard.step1.headline"
            case .pin:  return "addRecord.wizard.step2.headline"
            case .make: return "addRecord.wizard.step3.headline"
            }
        }

        /// Hero icons are deliberately distinct from the section
        /// header icons used inside each page (drink section uses
        /// `cup.and.saucer.fill`, place uses `mappin.and.ellipse`,
        /// rating uses `star.fill`) — repeating the same glyph at
        /// two zoom levels reads as a bug.
        var symbol: String {
            switch self {
            case .what: return "cup.and.heat.waves.fill"
            case .pin:  return "clock.fill"
            case .make: return "sparkles"
            }
        }
    }

    public init(viewModel: AddRecordViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        analyticsTrackedBody
            .analyticsScreen(viewModel.isEditing ? .editRecord : .addRecord)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        NavigationStack {
            TabView(selection: pageBinding) {
                stepWhatPage
                    .tag(WizardStep.what)
                stepPinPage
                    .tag(WizardStep.pin)
                stepMakePage
                    .tag(WizardStep.make)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .scrollDismissesKeyboard(.interactively)
            // Saving freezes the whole form, paging included: a swipe to
            // another step mid-upload used to leave the user editing a
            // draft that was already on its way to Firestore.
            .disabled(viewModel.isSubmitting)
            .allowsHitTesting(!viewModel.isSubmitting)
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle(viewModel.isEditing ? "addRecord.title.edit" : "addRecord.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { wizardToolbar }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // While typing a note the badges would ride on top of the
                // keyboard and eat the little room left for the text.
                if !isNotesFocused {
                    bottomBar
                        .disabled(viewModel.isSubmitting)
                        .transition(.opacity)
                }
            }
            .interactiveDismissDisabled(viewModel.isSubmitting)
            .sheet(isPresented: $isPriceSheetPresented) {
                AddRecordPriceInputSheet(viewModel: viewModel)
            }
            .addRecordFeedQuestions(viewModel)
            .sheet(isPresented: photoPaywallBinding) {
                PaywallSheet(block: viewModel.paywallBlock) {
                    viewModel.dismissPaywall()
                }
            }
            .fullScreenCover(isPresented: $isCameraPresented) {
                CameraPicker(
                    onPick: { image in
                        isCameraPresented = false
                        if let jpeg = AddRecordPhotosSection.encodeJPEG(image) {
                            viewModel.addDraftPhoto(jpegData: jpeg)
                        }
                    },
                    onCancel: { isCameraPresented = false }
                )
                .ignoresSafeArea()
            }
            .photosPicker(
                isPresented: $isPhotosPickerPresented,
                selection: $pickerSelection,
                maxSelectionCount: max(1, viewModel.photoLimit - viewModel.draftPhotos.count),
                matching: .images,
                preferredItemEncoding: .compatible
            )
            .onChange(of: pickerSelection) { _, items in
                guard !items.isEmpty else { return }
                pickerSelection = []
                Task { await AddRecordPhotosSection.loadPickerSelection(items, into: viewModel) }
            }
            .onChange(of: viewModel.draft.placeTypeID) {
                viewModel.placeTypeDidChange()
            }
            .onChange(of: viewModel.savedRecord) { _, saved in
                if saved != nil { dismiss() }
            }
            .task {
                async let observation: Void = viewModel.start()
                async let autoDetect: Void = viewModel.autoDetectInitialPlaceIfNeeded()
                _ = await (observation, autoDetect)
            }
        }
    }

    /// Resets `expandedInlinePicker` whenever the user swipes pages
    /// so a wheel left open on one step doesn't reappear when they
    /// bounce back. Animation matches `.tabViewStyle(.page)`.
    private var pageBinding: Binding<WizardStep> {
        Binding(
            get: { step },
            set: { newValue in
                guard newValue != step else { return }
                expandedInlinePicker = nil
                isNotesFocused = false
                step = newValue
            }
        )
    }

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

    /// Per-step navigation controls.
    /// - Step 1: `Cancel` (dismiss) ← • → `Next` (always enabled)
    /// - Step 2: `Back` (prev step) ← • → `Next` (always enabled)
    /// - Step 3: `Back` (prev step) ← • → `Add` (gated on `canSubmit`)
    @ToolbarContentBuilder
    private var wizardToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            switch step {
            case .what:
                Button("addRecord.action.cancel") { dismiss() }
                    .disabled(viewModel.isSubmitting)
                    .accessibilityIdentifier("addRecord.cancel")
            case .pin, .make:
                Button("addRecord.action.back") { goBack() }
                    .disabled(viewModel.isSubmitting)
                    .accessibilityIdentifier("addRecord.back")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            switch step {
            case .what, .pin:
                Button("addRecord.action.next") { goNext() }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("addRecord.next")
            case .make:
                if viewModel.isSubmitting {
                    ProgressView()
                        .accessibilityLabel("addRecord.submitting.a11y")
                } else {
                    Button(
                        viewModel.isEditing
                            ? "addRecord.action.save"
                            : "addRecord.action.add"
                    ) { attemptSubmit() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("addRecord.submit")
                }
            }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("common.done") { isNotesFocused = false }
                .fontWeight(.semibold)
        }
    }

    private func goBack() {
        guard let prev = WizardStep(rawValue: step.rawValue - 1) else { return }
        isNotesFocused = false
        withAnimation(.snappy(duration: 0.22)) {
            step = prev
            expandedInlinePicker = nil
        }
    }

    private func goNext() {
        guard let next = WizardStep(rawValue: step.rawValue + 1) else { return }
        isNotesFocused = false
        withAnimation(.snappy(duration: 0.22)) {
            step = next
            expandedInlinePicker = nil
        }
    }

    private func attemptSubmit() {
        isNotesFocused = false
        guard viewModel.canSubmit else {
            didAttemptSubmit = true
            // Send the user back to the first incomplete step so
            // the missing field is visible without manual hunting.
            if let firstIncomplete = firstIncompleteStep() {
                withAnimation(.snappy(duration: 0.22)) {
                    step = firstIncomplete
                    expandedInlinePicker = nil
                }
            }
            return
        }
        Task { await viewModel.submit() }
    }

    // MARK: - Step pages

    /// Each TabView page is a `VStack` with the hero on top and the
    /// `Form` filling the rest. The hero deliberately stays outside
    /// the Form so it never scrolls away — the user always sees
    /// "where they are" in the wizard.
    private var stepWhatPage: some View {
        VStack(spacing: 0) {
            stepHero(for: .what)
            stepWhatForm
        }
    }

    private var stepPinPage: some View {
        VStack(spacing: 0) {
            stepHero(for: .pin)
            stepPinForm
        }
    }

    /// The hero steps aside while a note is being typed: with the
    /// keyboard up it would leave the note a sliver of screen.
    private var stepMakePage: some View {
        VStack(spacing: 0) {
            if !isNotesFocused {
                stepHero(for: .make)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            stepMakeForm
        }
        .animation(.snappy(duration: 0.22), value: isNotesFocused)
    }

    // MARK: - Hero

    /// Centered icon + question + subtitle. Compact (~120pt total)
    /// so it doesn't eat scroll space; matches Apple Wallet's
    /// "Add Card" page header.
    private func stepHero(for s: WizardStep) -> some View {
        VStack(spacing: AppSpacing.xs) {
            ZStack {
                Circle()
                    .fill(Color.app.brandPrimary.opacity(0.14))
                    .frame(width: 56, height: 56)
                Image(systemName: s.symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
            Text(s.headline)
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            // 2026-12-16: no subtitles on any step — the fields say
            // what they are, and the asterisks what is required.
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.xs)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Step 1 — What's in your cup?

    /// C97.2 polish: `.listSectionSpacing(.compact)` on Steps 1 and 3
    /// so an expanded inline wheel (drink/size on Step 1, place-type
    /// on Step 3) fits the visible form area without forced scroll.
    /// Step 2 keeps the default — its two sections (date + map
    /// preview) already sit with plenty of air. The earlier
    /// `.listSectionSpacing(20)` was visually indistinguishable from
    /// the default ~24-32pt; `.compact` gives the proper ~10pt
    /// drop and is Apple's canonical "tight" preset (Settings,
    /// Photos sharing, Wallet add-card use it).
    private var stepWhatForm: some View {
        Form {
            Group {
                drinkSection
                sizeSection
                priceSection
                if let topLevelError = viewModel.topLevelError {
                    errorSection(topLevelError)
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .scrollContentBackground(.hidden)
        .listSectionSpacing(.compact)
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
            sectionHeader("addRecord.section.drink", systemImage: "cup.and.saucer.fill", isRequired: true)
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
            sectionHeader("addRecord.section.size", systemImage: "mug.fill", isRequired: true)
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
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addRecord.priceRow")
        } header: {
            sectionHeader("addRecord.section.price", systemImage: "creditcard.fill", isRequired: true)
        }
    }

    @ViewBuilder
    private var priceSummary: some View {
        if viewModel.draft.isFree {
            Text("addRecord.price.free")
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
        } else {
            paidPriceSummary
        }
    }

    @ViewBuilder
    private var paidPriceSummary: some View {
        // An empty price used to read "0 EUR", which looks filled in.
        if viewModel.draft.priceAmountText.isEmpty {
            Text("addRecord.price.notSet")
                .font(.app.body)
                .foregroundStyle(Color.app.textTertiary)
        } else {
            enteredPriceSummary
        }
    }

    private var enteredPriceSummary: some View {
        let amount = AddRecordNumpadEngine.displayString(
            text: viewModel.draft.priceAmountText,
            locale: .current
        )
        return HStack(spacing: AppSpacing.xs) {
            Text(amount)
                .foregroundStyle(Color.app.textPrimary)
            // C100a.2: cross-fade the currency code when auto-detect
            // swaps it (e.g., RUB → EUR for a Russian profile in
            // Paris). `.contentTransition(.opacity)` + the local
            // `.animation(_:value:)` makes the abrupt swap read as
            // a smooth refresh.
            Text(viewModel.selectedCurrency?.code ?? viewModel.draft.currencyCode)
                .foregroundStyle(Color.app.textSecondary)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.35), value: viewModel.draft.currencyCode)
        }
        .font(.app.body)
        .monospacedDigit()
    }

    // MARK: - Step 2 — Pin the moment

    private var stepPinForm: some View {
        Form {
            Group {
                dateSection
                placeSection
                if let topLevelError = viewModel.topLevelError {
                    errorSection(topLevelError)
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .scrollContentBackground(.hidden)
    }

    private var dateSection: some View {
        Section {
            DatePicker(
                "addRecord.field.date",
                selection: $viewModel.draft.date,
                in: viewModel.minAllowedDate...viewModel.maxAllowedDate,
                displayedComponents: [.date, .hourAndMinute]
            )
            .accessibilityIdentifier("addRecord.date")
        } header: {
            sectionHeader("addRecord.section.date", systemImage: "calendar", isRequired: true)
        }
    }

    /// C97.2 polish #10: hidden `NavigationLink` + visible map
    /// preview overlay. SwiftUI's vanilla
    /// `NavigationLink { dest } label: { content }` inside a `Form`
    /// always reserves ~24pt of trailing space for the stock
    /// chevron — which previously squeezed the map preview. The
    /// `Button { … } + .navigationDestination(isPresented:)` swap
    /// would normally fix it, but `.navigationDestination` placed
    /// on a `TabView(.page)` chain doesn't fire reliably (TabView
    /// page-style creates its own navigation context that swallows
    /// destinations).
    ///
    /// Workaround: ZStack with an *invisible* `NavigationLink`
    /// underneath an `.allowsHitTesting(false)` `AddRecordMapPreview`.
    /// The link receives the tap (because the map view declines
    /// hit-testing), pushes the destination via the ambient
    /// NavigationStack, and is opacity-0 so neither the chevron
    /// nor the link's chrome shows. The map then renders at full
    /// row width (combined with `.listRowInsets(EdgeInsets())`).
    /// Apple-native idiom — Settings uses the same trick on rows
    /// like "Account Settings" where the entire row is a card and
    /// the chevron would clutter the design.
    private var placeSection: some View {
        Section {
            ZStack {
                NavigationLink {
                    LocationDetailMapView(
                        viewModel: viewModel.makeDetailMapViewModel(),
                        searchViewModelFactory: { current in
                            viewModel.makeSearchViewModel(currentRegion: current)
                        },
                        onSelect: { picked in viewModel.setPlace(picked) }
                    )
                } label: {
                    EmptyView()
                }
                .opacity(0)

                AddRecordMapPreview(
                    place: viewModel.draft.place,
                    fallbackCoordinates: viewModel.defaultPlaceCoordinates,
                    isAutoDetecting: viewModel.isAutoDetectingPlace
                )
                .allowsHitTesting(false)
            }
            .listRowInsets(EdgeInsets())
            .accessibilityIdentifier("addRecord.placePicker")
        } header: {
            sectionHeader("addRecord.section.place", systemImage: "mappin.and.ellipse", isRequired: true)
        }
    }

    // MARK: - Step 3 — Add the details

    /// Order matters here: photos first (most visual / least typing),
    /// rating second (one tap), place-type third (mostly auto-filled
    /// by C96 — the user just confirms or tweaks), notes last (most
    /// typing — keep it at the bottom so the keyboard doesn't
    /// occlude anything else).
    private var stepMakeForm: some View {
        ScrollViewReader { proxy in
            Form {
                Group {
                    AddRecordPhotosSection(
                        viewModel: viewModel,
                        isCameraPresented: $isCameraPresented,
                        isPhotosPickerPresented: $isPhotosPickerPresented
                    )
                        .simultaneousGesture(TapGesture().onEnded { isNotesFocused = false })
                    feedSection
                    ratingSection
                    placeTypeSection
                    notesSection
                    if let topLevelError = viewModel.topLevelError {
                        errorSection(topLevelError)
                    }
                }
                // Warm card rows in dark mode (2026-12-15, "Espresso").
                .listRowBackground(Color.app.surfaceRaised)
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            // The TabView's modifier doesn't reach the Form's own scroll
            // view, so the swipe-down dismissal has to be set here.
            .scrollDismissesKeyboard(.interactively)
            // The wheel opens at the edge of the screen: bring all of it in.
            // "Who sees it" stays in view, since "home" changes it.
            .onChange(of: expandedInlinePicker) { _, picker in
                guard picker == .placeType else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation(.snappy(duration: 0.25)) {
                        proxy.scrollTo(Self.placeTypeBottomID, anchor: .bottom)
                    }
                }
            }
            .onChange(of: isNotesFocused) { _, isFocused in
                guard isFocused else { return }
                withAnimation(.snappy(duration: 0.22)) { expandedInlinePicker = nil }
                Task { @MainActor in
                    // Wait out the keyboard and hero animations, or the
                    // scroll targets a layout that is about to change.
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.snappy(duration: 0.25)) {
                        proxy.scrollTo(Self.notesBottomID, anchor: .bottom)
                    }
                }
            }
        }
    }

    private static let notesBottomID = "addRecord.notes.row"
    private static let placeTypeBottomID = "addRecord.placeType.bottom"


    /// After the photo: seen without a scroll, and not the first thing.
    @ViewBuilder
    private var feedSection: some View {
        if viewModel.sharing != nil {
            Section {
                AddRecordFeedRow(
                    sharesToFeed: viewModel.sharesCup,
                    isBackdated: viewModel.isBackdatedForFeed,
                    warnsAboutHome: viewModel.sharesCup && viewModel.isAtHome && !viewModel.isBackdatedForFeed,
                    onChange: { viewModel.chooseSharing($0) }
                )
                .listRowInsets(EdgeInsets(top: 0, leading: AppSpacing.lg, bottom: 0, trailing: AppSpacing.sm))
                .simultaneousGesture(TapGesture().onEnded { isNotesFocused = false })
            }
        }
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
            .simultaneousGesture(TapGesture().onEnded { isNotesFocused = false })
        } header: {
            sectionHeader("addRecord.section.rating", systemImage: "star.fill")
        }
    }

    /// Inline wheel mirroring `drinkSection` / `sizeSection`. The
    /// "Manage all places" footer pushes the full picker for
    /// long-tail edits (delete custom, add new with paywall, etc.).
    private var placeTypeSection: some View {
        Section {
            inlinePickerRow(
                label: "addRecord.field.placeType",
                value: viewModel.selectedPlaceTypeChoice?.displayName,
                kind: .placeType,
                identifier: "addRecord.placeTypeRow"
            )

            if expandedInlinePicker == .placeType {
                placeTypeWheel
                managePushRow(
                    label: "addRecord.placeType.manage",
                    destination: { AddRecordPlaceTypePicker(viewModel: viewModel) },
                    identifier: "addRecord.placeType.manage"
                )
                .id(Self.placeTypeBottomID)
            }
        } header: {
            sectionHeader("addRecord.section.placeType", systemImage: "tag.fill")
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
                .focused($isNotesFocused)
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
            .id(Self.notesBottomID)
        } header: {
            sectionHeader("addRecord.section.notes", systemImage: "text.bubble.fill")
        }
    }

    // MARK: - Bottom bar

    /// Bottom area pinned via `safeAreaInset`. Holds the 3-badge
    /// step indicator and an optional "what's missing" caption that
    /// only appears after the user taps `Add` while the draft is
    /// still invalid.
    private var bottomBar: some View {
        VStack(spacing: AppSpacing.xs) {
            stepIndicator
            if didAttemptSubmit, !viewModel.canSubmit,
               let hint = AddRecordMissingFields.hint(invalid: viewModel.invalidFields) {
                Text(verbatim: hint)
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.warning)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.lg)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, AppSpacing.sm)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    // MARK: - Step indicator

    /// Three numbered badges connected by a 2pt line. Each badge:
    ///   - filled brand-primary with white number when that step's
    ///     mandatory fields are all complete,
    ///   - outlined gray with brand-primary number otherwise.
    /// The current step gets an extra concentric ring so the user
    /// always knows where they are. Tapping any badge jumps to that
    /// step (free navigation).
    ///
    /// C97.2 polish:
    ///   - **Number, always.** Pre-C97.2 we showed `checkmark` on
    ///     completed steps and the number on incompletes. With smart
    ///     defaults (C95) + auto-detect (C96), Steps 2 & 3 are
    ///     usually pre-completed on first appear → user saw
    ///     `[1 — ✓ — ✓]` which read as "where are 2 and 3?".
    ///     Showing the number unconditionally (Apple Wallet "Add
    ///     Card" onboarding idiom) keeps the row symmetric — state
    ///     is conveyed by fill colour, not by glyph swap.
    ///   - **Pulsing ring on current**, only when that step is
    ///     incomplete. Apple Find My / Health "live" idiom: pulse =
    ///     "this is where you should look", static = "everything
    ///     here is fine". Stops automatically on Reduce Motion.
    private var stepIndicator: some View {
        HStack(spacing: 0) {
            badge(for: .what)
            connector(after: .what)
            badge(for: .pin)
            connector(after: .pin)
            badge(for: .make)
        }
        .padding(.horizontal, AppSpacing.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(
            "addRecord.wizard.indicator.a11y \(step.rawValue + 1) \(WizardStep.allCases.count)"
        ))
    }

    private func badge(for s: WizardStep) -> some View {
        let isCurrent = s == step
        let isComplete = isStepMandatoryComplete(s)
        let fillColor: Color = isComplete ? Color.app.brandPrimary : Color.clear
        let strokeColor: Color = isComplete
            ? Color.app.brandPrimary
            : Color.app.textTertiary.opacity(0.6)
        let numberColor: Color = isComplete
            ? Color.app.textOnBrand
            : Color.app.brandPrimary
        let shouldPulse = isCurrent && !isComplete && !reduceMotion

        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                step = s
                expandedInlinePicker = nil
            }
        } label: {
            ZStack {
                Circle()
                    .fill(fillColor)
                    .frame(width: 28, height: 28)
                Circle()
                    .stroke(strokeColor, lineWidth: 1.5)
                    .frame(width: 28, height: 28)
                Text("\(s.rawValue + 1)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(numberColor)
                if isCurrent {
                    currentRing(pulsing: shouldPulse)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Concentric "you are here" ring around the current step badge.
    /// Two flavours:
    ///   - `pulsing == true` (current step is incomplete + Reduce
    ///     Motion off): clock-driven sin-wave breathing, scale
    ///     1.0 ↔ 1.12 + opacity 0.55 ↔ 0.25 over a 1.2s period.
    ///     ~38pt resting diameter, ~43pt at apex — stays comfortably
    ///     inside the 44pt button frame so it doesn't visually
    ///     overlap the adjacent connector lines.
    ///   - `pulsing == false` (current is complete OR Reduce Motion
    ///     on): static 38pt ring at fixed 0.5 opacity. Same visual
    ///     baseline so toggling Reduce Motion doesn't change layout.
    ///
    /// Implementation note (C97.2 fix #2)
    /// ----------------------------------
    /// Earlier draft used `@State currentRingPulse` toggled in
    /// `.onAppear` + `.animation(.repeatForever, value:)`. That
    /// pattern fails the round-trip case: `currentRingPulse` was
    /// already `true` after the first appearance, so subsequent
    /// re-appearances (Step 1 → Step 2 → Step 1) didn't observe
    /// any change → animation never restarted, ring sat frozen.
    /// `TimelineView(.animation)` is clock-driven and re-evaluates
    /// every frame; lifecycle is automatic, no @State, no
    /// `onAppear`/`onChange` choreography. Cost is negligible
    /// (one 38pt circle at 60fps) and the animation is identical
    /// to what users expect from `.symbolEffect(.pulse)`.
    @ViewBuilder
    private func currentRing(pulsing: Bool) -> some View {
        if pulsing {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                // sin → 0…1 with a 1.2s period.
                let phase = (sin(t * 2 * .pi / 1.2) + 1) / 2
                let scale: CGFloat = 1.0 + 0.12 * phase
                let opacity = 0.55 - 0.30 * phase
                Circle()
                    .stroke(Color.app.brandPrimary.opacity(opacity), lineWidth: 1.5)
                    .frame(width: 38, height: 38)
                    .scaleEffect(scale)
            }
        } else {
            Circle()
                .stroke(Color.app.brandPrimary.opacity(0.5), lineWidth: 1.5)
                .frame(width: 38, height: 38)
        }
    }

    private func connector(after s: WizardStep) -> some View {
        guard let next = WizardStep(rawValue: s.rawValue + 1) else {
            return AnyView(EmptyView())
        }
        let bothComplete = isStepMandatoryComplete(s) && isStepMandatoryComplete(next)
        return AnyView(
            Rectangle()
                .fill(bothComplete
                    ? Color.app.brandPrimary
                    : Color.app.textTertiary.opacity(0.35))
                .frame(height: 2)
                .frame(maxWidth: .infinity)
        )
    }

    /// Mandatory-field gate per step. Step 3's `placeType` is normally
    /// pre-filled by smart defaults (C95) or auto-detect (C96), but we
    /// still gate on it so the badge correctly flips when the user
    /// clears it via the wheel.
    private func isStepMandatoryComplete(_ s: WizardStep) -> Bool {
        let invalid = viewModel.invalidFields
        switch s {
        case .what:
            return invalid.intersection([.drinkType, .drinkSize, .priceAmount, .currency]).isEmpty
        case .pin:
            return invalid.intersection([.date, .place]).isEmpty
        case .make:
            return invalid.intersection([.placeType]).isEmpty
        }
    }

    private func firstIncompleteStep() -> WizardStep? {
        WizardStep.allCases.first(where: { !isStepMandatoryComplete($0) })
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
            isNotesFocused = false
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
                        .lineLimit(1)
                } else {
                    Text("addRecord.placeholder.choose")
                        .foregroundStyle(Color.app.textTertiary)
                }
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

    private var placeTypeWheel: some View {
        Picker(
            selection: $viewModel.draft.placeTypeID,
            content: {
                ForEach(viewModel.customPlaceTypes) { custom in
                    Text(verbatim: "\(custom.emoji) \(custom.name)")
                        .tag(custom.id.uuidString as String?)
                }
                ForEach(viewModel.systemPlaceTypes) { system in
                    Text(LocalizedStringKey(system.localizationKey))
                        .tag(system.id as String?)
                }
            },
            label: { Text("addRecord.field.placeType") }
        )
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .clipped()
        .accessibilityIdentifier("addRecord.placeType.wheel")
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
    private func sectionHeader(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        isRequired: Bool = false
    ) -> some View {
        HStack(spacing: AppSpacing.xxs) {
            Image(systemName: systemImage)
                .foregroundStyle(Color.app.brandPrimary)
                .imageScale(.small)
            // 2026-12-16: a required field ends with a raised red
            // asterisk, the usual mark; the step subtitles that used
            // to list them are gone.
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(titleKey)
                if isRequired {
                    Text(verbatim: "*")
                        .foregroundStyle(Color.app.error)
                        .baselineOffset(4)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(isRequired ? Text("addRecord.field.required.a11y") : Text(verbatim: ""))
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

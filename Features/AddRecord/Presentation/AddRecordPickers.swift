import SwiftUI

// MARK: - Section-header counter helper

/// Returns the trailing counter view for the "My …" section header
/// of every picker. Centralises the visibility rules so the three
/// picker bodies stay short and identical.
///
/// Visibility rules live in `CustomCatalogCounter`; at the upsell cap
/// we add a small `lock.fill` glyph and switch to the brand colour so
/// the user reads the counter as a CTA rather than a passive metric.
@ViewBuilder
private func customSectionCounter(count: Int, limit: Int?, offersUpgrade: Bool) -> some View {
    if let limit, CustomCatalogCounter.isVisible(count: count, limit: limit, offersUpgrade: offersUpgrade) {
        let isLocked = CustomCatalogCounter.isLocked(count: count, limit: limit, offersUpgrade: offersUpgrade)
        HStack(spacing: AppSpacing.xxs) {
            Text(verbatim: "\(count)/\(limit)")
                .monospacedDigit()
            if isLocked {
                Image(systemName: "lock.fill")
                    .imageScale(.small)
            }
        }
        .font(.app.caption2.weight(.medium))
        .foregroundStyle(
            isLocked ? Color.app.brandPrimary : Color.app.textTertiary
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isLocked
                ? Text("addRecord.section.counter.locked \(count) \(limit)")
                : Text("addRecord.section.counter \(count) \(limit)")
        )
    }
}

/// Footer under the "My …" section once the protective cap is hit.
@MainActor @ViewBuilder
private func protectiveCapFooter(_ viewModel: AddRecordViewModel, kind: CustomEntityKind) -> some View {
    if CustomCatalogCounter.isAtProtectiveCap(
        count: viewModel.customEntityCount(kind),
        limit: viewModel.customEntityLimit(kind),
        offersUpgrade: viewModel.offersUpgrade
    ) {
        Text(CustomCatalogCapCopy.key(for: kind, limit: kind.protectiveCap))
    }
}

/// `+` is disabled at the protective cap; with an upgrade on offer it
/// stays tappable and routes to the paywall.
@MainActor
private func isAddBlockedWithoutUpgrade(_ viewModel: AddRecordViewModel, kind: CustomEntityKind) -> Bool {
    !viewModel.offersUpgrade && !viewModel.canAddCustomEntity(kind)
}

/// Binding that drives the paywall sheet from the view model's
/// shared `paywallBlock` field. Identical wiring across all three
/// pickers, so it's defined once at file scope.
private func paywallSheetBinding(_ viewModel: AddRecordViewModel) -> Binding<Bool> {
    Binding(
        get: { viewModel.paywallBlock != nil },
        set: { isPresented in
            if !isPresented { viewModel.dismissPaywall() }
        }
    )
}

// MARK: - Drink type picker

/// Pushed list view for selecting a `DrinkTypeChoice`. Custom user
/// drinks live in their own "My drinks" section above the bundled
/// catalog so the user's own additions feel first-class. A toolbar
/// `+` opens the Add-sheet — the most discoverable Apple-native
/// placement, and it keeps the list itself uncluttered.
struct AddRecordDrinkPicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isAddSheetPresented: Bool = false

    var body: some View {
        List {
            Group {
                if !viewModel.customDrinkTypes.isEmpty {
                    Section {
                        ForEach(viewModel.customDrinkTypes) { type in
                            customRow(type)
                        }
                        .onDelete(perform: deleteCustom)
                    } header: {
                        HStack {
                            Text("addRecord.drinkType.section.my")
                            Spacer()
                            customSectionCounter(
                                count: viewModel.customDrinkTypes.count,
                                limit: viewModel.customEntityLimit(.drinkType),
                                offersUpgrade: viewModel.offersUpgrade
                            )
                        }
                    } footer: {
                        protectiveCapFooter(viewModel, kind: .drinkType)
                    }
                }
                Section("addRecord.drinkType.section.standard") {
                    ForEach(viewModel.systemDrinkTypes) { type in
                        systemRow(type)
                    }
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.drinkType")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    // The `+` always tries to open the add sheet —
                    // the VM's gate redirects to the paywall when
                    // the Free cap is hit.
                    if viewModel.requestPresentAddCustomSheet(.drinkType) {
                        isAddSheetPresented = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("addRecord.drinkType.add")
                .accessibilityIdentifier("addRecord.drinkType.add")
                .disabled(viewModel.isMutatingCustomDrinkTypes || isAddBlockedWithoutUpgrade(viewModel, kind: .drinkType))
            }
        }
        .sheet(isPresented: $isAddSheetPresented) {
            AddCustomDrinkTypeSheet(viewModel: viewModel) { didSave in
                isAddSheetPresented = false
                if didSave { dismiss() }
            }
        }
        .sheet(isPresented: paywallSheetBinding(viewModel)) {
            PaywallSheet(block: viewModel.paywallBlock) {
                viewModel.dismissPaywall()
            }
        }
        .alert(
            "addRecord.customDrink.errorTitle",
            isPresented: errorAlertBinding,
            presenting: viewModel.customDrinkTypeError
        ) { _ in
            Button("addRecord.customDrink.errorDismiss", role: .cancel) {
                viewModel.dismissCustomDrinkTypeError()
            }
        } message: { error in
            Text(error.localizedKey)
        }
    }

    @ViewBuilder
    private func systemRow(_ type: CatalogDrinkType) -> some View {
        Button {
            viewModel.setDrinkType(id: type.id)
            dismiss()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: type.sfSymbolName)
                    .frame(width: 28)
                    .foregroundStyle(Color.app.brandPrimary)
                Text(LocalizedStringKey(type.localizationKey))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.drinkTypeID == type.id {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.drinkType.\(type.id)")
    }

    @ViewBuilder
    private func customRow(_ type: UserDrinkType) -> some View {
        Button {
            viewModel.setDrinkType(id: type.id.uuidString)
            dismiss()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(type.emoji)
                    .font(.system(size: 22))
                    .frame(width: 28)
                Text(type.name)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.drinkTypeID == type.id.uuidString {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.drinkType.custom.\(type.id.uuidString)")
    }

    private func deleteCustom(at offsets: IndexSet) {
        let targets = offsets.compactMap { viewModel.customDrinkTypes[safe: $0] }
        for target in targets {
            Task { await viewModel.deleteCustomDrinkType(id: target.id) }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.customDrinkTypeError != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissCustomDrinkTypeError() }
            }
        )
    }
}

// MARK: - Convenience

private extension Array {
    /// Bounds-checked subscript so the swipe-to-delete handler
    /// doesn't crash on a pathological IndexSet.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private extension AddCustomDrinkTypeError {
    /// Localisation key that the alert message binds to. Keeps
    /// the picker view clean of switch-on-error.
    var localizedKey: LocalizedStringKey {
        switch self {
        case .nameEmpty:
            return "addRecord.customDrink.error.nameEmpty"
        case .nameTooLong(let limit):
            return "addRecord.customDrink.error.nameTooLong \(limit)"
        case .emojiInvalid:
            return "addRecord.customDrink.error.emojiInvalid"
        case .permissionDenied:
            return "addRecord.customDrink.error.permissionDenied"
        case .offline:
            return "addRecord.customDrink.error.offline"
        case .underlying:
            return "addRecord.customDrink.error.underlying"
        }
    }
}

// MARK: - Drink size picker

/// Pushed list view for selecting a `DrinkSizeChoice`. Custom user
/// sizes live in their own "My sizes" section above the bundled
/// catalog so the user's own additions feel first-class. A toolbar
/// `+` opens the Add-sheet — symmetric with the drink-type picker.
struct AddRecordSizePicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isAddSheetPresented: Bool = false

    var body: some View {
        List {
            Group {
                if !viewModel.customDrinkSizes.isEmpty {
                    Section {
                        ForEach(viewModel.customDrinkSizes) { size in
                            customSizeRow(size)
                        }
                        .onDelete(perform: deleteCustom)
                    } header: {
                        HStack {
                            Text("addRecord.drinkSize.section.my")
                            Spacer()
                            customSectionCounter(
                                count: viewModel.customDrinkSizes.count,
                                limit: viewModel.customEntityLimit(.drinkSize),
                                offersUpgrade: viewModel.offersUpgrade
                            )
                        }
                    } footer: {
                        protectiveCapFooter(viewModel, kind: .drinkSize)
                    }
                }
                Section("addRecord.drinkSize.section.standard") {
                    ForEach(viewModel.systemDrinkSizes) { size in
                        systemSizeRow(size)
                    }
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.drinkSize")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if viewModel.requestPresentAddCustomSheet(.drinkSize) {
                        isAddSheetPresented = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("addRecord.drinkSize.add")
                .accessibilityIdentifier("addRecord.drinkSize.add")
                .disabled(viewModel.isMutatingCustomDrinkSizes || isAddBlockedWithoutUpgrade(viewModel, kind: .drinkSize))
            }
        }
        .sheet(isPresented: $isAddSheetPresented) {
            AddCustomDrinkSizeSheet(viewModel: viewModel) { didSave in
                isAddSheetPresented = false
                if didSave { dismiss() }
            }
        }
        .sheet(isPresented: paywallSheetBinding(viewModel)) {
            PaywallSheet(block: viewModel.paywallBlock) {
                viewModel.dismissPaywall()
            }
        }
        // Non-duplicate failures (validation/permission/offline) get
        // an alert. The duplicate cases are surfaced inline by the
        // sheet itself before it dismisses, so they never reach here.
        .alert(
            "addRecord.customSize.errorTitle",
            isPresented: errorAlertBinding,
            presenting: viewModel.customDrinkSizeError
        ) { _ in
            Button("addRecord.customSize.errorDismiss", role: .cancel) {
                viewModel.dismissCustomDrinkSizeError()
            }
        } message: { error in
            Text(error.localizedKey)
        }
    }

    @ViewBuilder
    private func systemSizeRow(_ size: CatalogDrinkSize) -> some View {
        Button {
            viewModel.setDrinkSize(id: size.id)
            dismiss()
        } label: {
            HStack {
                Text(size.displayName)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.drinkSizeID == size.id {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.drinkSize.\(size.id)")
    }

    @ViewBuilder
    private func customSizeRow(_ size: UserDrinkSize) -> some View {
        Button {
            viewModel.setDrinkSize(id: size.id.uuidString)
            dismiss()
        } label: {
            HStack {
                Text(size.displayName)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.drinkSizeID == size.id.uuidString {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.drinkSize.custom.\(size.id.uuidString)")
    }

    private func deleteCustom(at offsets: IndexSet) {
        let targets = offsets.compactMap { viewModel.customDrinkSizes[safe: $0] }
        for target in targets {
            Task { await viewModel.deleteCustomDrinkSize(id: target.id) }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: {
                guard let error = viewModel.customDrinkSizeError else { return false }
                // Duplicates are inline-only — never alert on them.
                return !error.isDuplicate
            },
            set: { isPresented in
                if !isPresented { viewModel.dismissCustomDrinkSizeError() }
            }
        )
    }
}

private extension AddCustomDrinkSizeError {
    /// Localisation key the alert message binds to. Keeps the
    /// picker view clean of switch-on-error.
    var localizedKey: LocalizedStringKey {
        switch self {
        case .volumeOutOfRange(let min, let max):
            return "addRecord.customSize.error.volumeOutOfRange \(min) \(max)"
        case .duplicateSystem, .duplicateCustom:
            // These never reach the alert — sheet handles them inline.
            return "addRecord.customSize.error.underlying"
        case .permissionDenied:
            return "addRecord.customSize.error.permissionDenied"
        case .offline:
            return "addRecord.customSize.error.offline"
        case .underlying:
            return "addRecord.customSize.error.underlying"
        }
    }
}

// MARK: - Place type picker

/// Pushed list view for selecting a `PlaceTypeChoice`. Custom user
/// places live in their own "My places" section above the bundled
/// catalog so the user's own additions feel first-class. A toolbar
/// `+` opens the Add-sheet — symmetric with the drink-type and
/// drink-size pickers.
///
/// Visual asymmetry is deliberate: system places render with their
/// SF Symbol (matches the rest of the app's Apple-look), custom
/// places render with the user's emoji — same approach as
/// `HomeRecordRow.drinkAvatar`. Forcing the user to pick an SF
/// Symbol from a 4000-icon library would tank UX.
struct AddRecordPlaceTypePicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isAddSheetPresented: Bool = false

    var body: some View {
        List {
            if !viewModel.customPlaceTypes.isEmpty {
                Section {
                    ForEach(viewModel.customPlaceTypes) { type in
                        customRow(type)
                    }
                    .onDelete(perform: deleteCustom)
                } header: {
                    HStack {
                        Text("addRecord.placeType.section.my")
                        Spacer()
                        customSectionCounter(
                            count: viewModel.customPlaceTypes.count,
                            limit: viewModel.customEntityLimit(.placeType),
                            offersUpgrade: viewModel.offersUpgrade
                        )
                    }
                } footer: {
                    protectiveCapFooter(viewModel, kind: .placeType)
                }
            }
            Section("addRecord.placeType.section.standard") {
                ForEach(viewModel.systemPlaceTypes) { type in
                    systemRow(type)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.placeType")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if viewModel.requestPresentAddCustomSheet(.placeType) {
                        isAddSheetPresented = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("addRecord.placeType.add")
                .accessibilityIdentifier("addRecord.placeType.add")
                .disabled(viewModel.isMutatingCustomPlaceTypes || isAddBlockedWithoutUpgrade(viewModel, kind: .placeType))
            }
        }
        .sheet(isPresented: $isAddSheetPresented) {
            AddCustomPlaceTypeSheet(viewModel: viewModel) { didSave in
                isAddSheetPresented = false
                if didSave { dismiss() }
            }
        }
        .sheet(isPresented: paywallSheetBinding(viewModel)) {
            PaywallSheet(block: viewModel.paywallBlock) {
                viewModel.dismissPaywall()
            }
        }
        .alert(
            "addRecord.customPlace.errorTitle",
            isPresented: errorAlertBinding,
            presenting: viewModel.customPlaceTypeError
        ) { _ in
            Button("addRecord.customPlace.errorDismiss", role: .cancel) {
                viewModel.dismissCustomPlaceTypeError()
            }
        } message: { error in
            Text(error.localizedKey)
        }
    }

    @ViewBuilder
    private func systemRow(_ type: CatalogPlaceType) -> some View {
        Button {
            viewModel.setPlaceType(id: type.id)
            dismiss()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: type.sfSymbolName)
                    .frame(width: 28)
                    .foregroundStyle(Color.app.brandPrimary)
                Text(LocalizedStringKey(type.localizationKey))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.placeTypeID == type.id {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.placeType.\(type.id)")
    }

    @ViewBuilder
    private func customRow(_ type: UserPlaceType) -> some View {
        Button {
            viewModel.setPlaceType(id: type.id.uuidString)
            dismiss()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(type.emoji)
                    .font(.system(size: 22))
                    .frame(width: 28)
                Text(type.name)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if viewModel.draft.placeTypeID == type.id.uuidString {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.placeType.custom.\(type.id.uuidString)")
    }

    private func deleteCustom(at offsets: IndexSet) {
        let targets = offsets.compactMap { viewModel.customPlaceTypes[safe: $0] }
        for target in targets {
            Task { await viewModel.deleteCustomPlaceType(id: target.id) }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.customPlaceTypeError != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissCustomPlaceTypeError() }
            }
        )
    }
}

private extension AddCustomPlaceTypeError {
    /// Localisation key the alert message binds to. Keeps the
    /// picker view clean of switch-on-error.
    var localizedKey: LocalizedStringKey {
        switch self {
        case .nameEmpty:
            return "addRecord.customPlace.error.nameEmpty"
        case .nameTooLong(let limit):
            return "addRecord.customPlace.error.nameTooLong \(limit)"
        case .emojiInvalid:
            return "addRecord.customPlace.error.emojiInvalid"
        case .permissionDenied:
            return "addRecord.customPlace.error.permissionDenied"
        case .offline:
            return "addRecord.customPlace.error.offline"
        case .underlying:
            return "addRecord.customPlace.error.underlying"
        }
    }
}

// MARK: - Currency picker

/// Pushed list view for selecting a `CatalogCurrency`. Layout mirrors
/// the profile-setup currency picker:
///
/// 1. Optional "popular" section with the curated top-10 currencies
///    (only shown when the search query is empty).
/// 2. "All" section listing every ISO 4217 currency the device knows
///    about, sorted by localised display name.
struct AddRecordCurrencyPicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery: String = ""

    var body: some View {
        List {
            if searchQuery.isEmpty {
                Section("addRecord.currency.popular") {
                    ForEach(CurrencyCatalog.popular) { currency in
                        currencyRow(currency)
                    }
                }
            }
            Section("addRecord.currency.all") {
                ForEach(filteredCurrencies) { currency in
                    currencyRow(currency)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.currency")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: Text("addRecord.currency.searchPlaceholder"))
    }

    private var filteredCurrencies: [CatalogCurrency] {
        CurrencyCatalog.search(searchQuery)
    }

    @ViewBuilder
    private func currencyRow(_ currency: CatalogCurrency) -> some View {
        Button {
            viewModel.setCurrency(code: currency.code)
            dismiss()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(currency.symbol)
                    .font(.app.body.weight(.semibold))
                    .frame(width: 36, alignment: .leading)
                    .foregroundStyle(Color.app.textPrimary)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(currency.displayName)
                        .foregroundStyle(Color.app.textPrimary)
                    Text(currency.code)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textTertiary)
                }
                Spacer()
                if viewModel.selectedCurrency?.code == currency.code {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.currency.\(currency.code)")
    }
}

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
                if let topLevelError = viewModel.topLevelError {
                    errorSection(topLevelError)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("addRecord.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onChange(of: viewModel.savedRecord) { _, saved in
                if saved != nil { dismiss() }
            }
        }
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
                    value: viewModel.selectedDrinkType?.displayName,
                    placeholder: "addRecord.placeholder.choose"
                )
            }
            .accessibilityIdentifier("addRecord.drinkType")

            NavigationLink {
                AddRecordSizePicker(viewModel: viewModel)
            } label: {
                pickerRow(
                    label: "addRecord.field.drinkSize",
                    value: viewModel.selectedDrinkSize?.displayName,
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
            HStack(spacing: AppSpacing.md) {
                TextField(
                    "addRecord.placeholder.amount",
                    text: $viewModel.draft.priceAmountText
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier("addRecord.priceAmount")

                NavigationLink {
                    AddRecordCurrencyPicker(viewModel: viewModel)
                } label: {
                    Text(viewModel.selectedCurrency?.code ?? viewModel.draft.currencyCode)
                        .font(.app.body.weight(.semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                        .frame(minWidth: 56)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("addRecord.currency")
            }
        } header: {
            Text("addRecord.section.price")
        }
    }

    private var dateSection: some View {
        Section {
            DatePicker(
                "addRecord.field.date",
                selection: $viewModel.draft.date,
                in: ...viewModel.maxAllowedDate,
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
                    value: viewModel.selectedPlaceType?.displayName,
                    placeholder: "addRecord.placeholder.choose"
                )
            }
            .accessibilityIdentifier("addRecord.placeType")

            NavigationLink {
                LocationDetailMapView(
                    viewModel: viewModel.makeDetailMapViewModel(),
                    searchViewModelFactory: { viewModel.makeSearchViewModel() },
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
        case .invalidDraft:     return "addRecord.error.invalidDraft"
        case .permissionDenied: return "addRecord.error.permissionDenied"
        case .offline:          return "addRecord.error.offline"
        case .underlying:       return "addRecord.error.unknown"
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
            defaultCurrencyCode: "USD"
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

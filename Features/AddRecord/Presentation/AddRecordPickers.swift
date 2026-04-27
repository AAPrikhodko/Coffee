import SwiftUI

// MARK: - Drink type picker

/// Pushed list view for selecting a `CatalogDrinkType`. Tapping a row
/// stamps the choice onto the draft and pops back to the form.
struct AddRecordDrinkPicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(viewModel.drinkTypes) { type in
                rowButton(for: type)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.drinkType")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func rowButton(for type: CatalogDrinkType) -> some View {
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
                if viewModel.selectedDrinkType?.id == type.id {
                    Image(app: .checkmark)
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.drinkType.\(type.id)")
    }
}

// MARK: - Drink size picker

struct AddRecordSizePicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(viewModel.drinkSizes) { size in
                Button {
                    viewModel.setDrinkSize(id: size.id)
                    dismiss()
                } label: {
                    HStack {
                        Text(size.displayName)
                            .foregroundStyle(Color.app.textPrimary)
                        Spacer()
                        if viewModel.selectedDrinkSize?.id == size.id {
                            Image(app: .checkmark)
                                .foregroundStyle(Color.app.brandPrimary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("addRecord.drinkSize.\(size.id)")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.drinkSize")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Place type picker

struct AddRecordPlaceTypePicker: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(viewModel.placeTypes) { type in
                Button {
                    viewModel.setPlaceType(id: type.id)
                    dismiss()
                } label: {
                    HStack(spacing: AppSpacing.md) {
                        Text(type.emoji)
                            .frame(width: 28)
                        Text(LocalizedStringKey(type.localizationKey))
                            .foregroundStyle(Color.app.textPrimary)
                        Spacer()
                        if viewModel.selectedPlaceType?.id == type.id {
                            Image(app: .checkmark)
                                .foregroundStyle(Color.app.brandPrimary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("addRecord.placeType.\(type.id)")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.background.ignoresSafeArea())
        .navigationTitle("addRecord.field.placeType")
        .navigationBarTitleDisplayMode(.inline)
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
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.currency.\(currency.code)")
    }
}

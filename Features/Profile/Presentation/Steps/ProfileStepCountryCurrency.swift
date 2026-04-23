import SwiftUI

/// Step 2 — country + base currency pickers.
///
/// Country is pre-selected from `Locale.current.region`; picking a new
/// country silently updates the currency **only** when the user has not
/// manually chosen one (see `ProfileSetupViewModel.setCountry`).
struct ProfileStepCountryCurrency: View {

    @Bindable var viewModel: ProfileSetupViewModel

    @State private var isPresentingCountryPicker = false
    @State private var isPresentingCurrencyPicker = false

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                heading

                VStack(spacing: AppSpacing.md) {
                    countryRow
                    currencyRow
                }

                Text("profile.countryCurrency.disclaimer")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppSpacing.md)
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.xl)
        }
        .background(Color.app.background)
        .sheet(isPresented: $isPresentingCountryPicker) {
            CountryPickerSheet(
                selectedCode: viewModel.draft.countryCode,
                onSelect: { country in
                    viewModel.setCountry(country.code)
                }
            )
        }
        .sheet(isPresented: $isPresentingCurrencyPicker) {
            CurrencyPickerSheet(
                selectedCode: viewModel.draft.currencyCode,
                onSelect: { currency in
                    viewModel.setCurrency(currency.code)
                }
            )
        }
    }

    // MARK: - Subviews

    private var heading: some View {
        VStack(spacing: AppSpacing.xs) {
            Text("profile.step.countryCurrency.title")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
            Text("profile.step.countryCurrency.subtitle")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var countryRow: some View {
        Button {
            isPresentingCountryPicker = true
        } label: {
            pickerRow(
                icon: .flag,
                titleKey: "profile.country.label",
                leading: selectedCountry?.flagEmoji,
                primary: selectedCountry?.displayName ?? NSLocalizedString("profile.country.empty", comment: ""),
                secondary: selectedCountry?.code
            )
        }
        .buttonStyle(.plain)
    }

    private var currencyRow: some View {
        Button {
            isPresentingCurrencyPicker = true
        } label: {
            pickerRow(
                icon: .currency,
                titleKey: "profile.currency.label",
                leading: selectedCurrency?.symbol,
                primary: selectedCurrency?.displayName ?? NSLocalizedString("profile.currency.empty", comment: ""),
                secondary: selectedCurrency?.code
            )
        }
        .buttonStyle(.plain)
    }

    private func pickerRow(
        icon: AppIcon,
        titleKey: LocalizedStringKey,
        leading: String?,
        primary: String,
        secondary: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xs) {
                Image(app: icon)
                    .foregroundStyle(Color.app.textTertiary)
                Text(titleKey)
                    .font(.app.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.app.textPrimary)
            }

            HStack(spacing: AppSpacing.md) {
                if let leading {
                    Text(leading)
                        .font(.system(size: 24))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 44, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(primary)
                        .font(.app.body)
                        .foregroundStyle(Color.app.textPrimary)
                    if let secondary {
                        Text(secondary)
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textTertiary)
                    }
                }
                Spacer()
                Image(app: .chevronRight)
                    .foregroundStyle(Color.app.textTertiary)
            }
            .padding(.vertical, AppSpacing.md)
            .padding(.horizontal, AppSpacing.md)
            .frame(minHeight: 56)
            .background(AppShape.md.fill(Color.app.surfaceRaised))
            .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 1))
        }
    }

    // MARK: - Lookups

    private var selectedCountry: Country? {
        CountryCatalog.find(viewModel.draft.countryCode)
    }

    private var selectedCurrency: CatalogCurrency? {
        CurrencyCatalog.find(viewModel.draft.currencyCode)
    }
}

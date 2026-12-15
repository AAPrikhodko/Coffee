import SwiftUI

/// Sheet-style currency picker backed by `CurrencyCatalog`.
///
/// Shows two sections when no search query is active:
/// - **Popular** — the 10 currencies picked in Phase 0.
/// - **All** — the remaining ISO 4217 list, localised and sorted.
///
/// While the user is typing, the popular section collapses into the
/// filtered list so the user does not see duplicates.
struct CurrencyPickerSheet: View {

    @Environment(\.dismiss) private var dismiss

    let selectedCode: String
    /// Base-currency changes re-price the whole app, so that caller asks
    /// before `onSelect` fires. Shown over the list itself: an alert
    /// raised by the parent while this sheet is dismissing never appears.
    var confirmsChange: Bool = false
    let onSelect: (CatalogCurrency) -> Void

    @State private var query: String = ""
    @State private var pendingCurrency: CatalogCurrency?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        Section {
                            ForEach(CurrencyCatalog.popular) { currency in
                                row(for: currency)
                            }
                        } header: {
                            Text("profile.currency.popularSection")
                        }

                        Section {
                            ForEach(CurrencyCatalog.all) { currency in
                                row(for: currency)
                            }
                        } header: {
                            Text("profile.currency.allSection")
                        }
                    } else {
                        ForEach(CurrencyCatalog.search(query)) { currency in
                            row(for: currency)
                        }
                    }
                }
                // Warm card rows in dark mode (2026-12-15, "Espresso").
                .listRowBackground(Color.app.surfaceRaised)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.app.background)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("profile.currency.pickerTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.dismiss") { dismiss() }
                }
            }
            .alert(
                Text("account.currency.confirm.title \(pendingCurrency?.code ?? "")"),
                isPresented: Binding(
                    get: { pendingCurrency != nil },
                    set: { if !$0 { pendingCurrency = nil } }
                ),
                presenting: pendingCurrency
            ) { currency in
                Button("account.currency.confirm.cta") {
                    onSelect(currency)
                    dismiss()
                }
                Button("common.cancel", role: .cancel) {}
            } message: { _ in
                Text("account.currency.confirm.message")
            }
        }
    }

    // MARK: - Row

    private func row(for currency: CatalogCurrency) -> some View {
        Button {
            if confirmsChange && currency.code != selectedCode {
                pendingCurrency = currency
            } else {
                onSelect(currency)
                dismiss()
            }
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(currency.symbol)
                    .font(.app.bodyEmphasized)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(currency.displayName)
                        .font(.app.body)
                        .foregroundStyle(Color.app.textPrimary)
                    Text(currency.code)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textTertiary)
                }
                Spacer()
                if currency.code == selectedCode {
                    Image(app: .checkmark)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .padding(.vertical, AppSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview {
    CurrencyPickerSheet(selectedCode: "USD", onSelect: { _ in })
}
#endif

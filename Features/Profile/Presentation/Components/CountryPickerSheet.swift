import SwiftUI

/// Sheet-style country picker backed by `CountryCatalog`.
///
/// Single scrollable list with a search field pinned at the top. For ~250
/// rows a searchable list is faster than a grouped A-Z layout and does
/// not require clever index bar work.
struct CountryPickerSheet: View {

    @Environment(\.dismiss) private var dismiss

    let selectedCode: String
    let onSelect: (Country) -> Void

    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { country in
                    Button {
                        onSelect(country)
                        dismiss()
                    } label: {
                        row(for: country)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.app.surfaceRaised)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.app.background)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("profile.country.pickerTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.dismiss") { dismiss() }
                }
            }
        }
    }

    // MARK: - Rows

    private func row(for country: Country) -> some View {
        HStack(spacing: AppSpacing.md) {
            Text(country.flagEmoji)
                .font(.system(size: 28))
                .lineLimit(1)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(country.displayName)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                Text(country.code)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
            }
            Spacer()
            if country.code == selectedCode {
                Image(app: .checkmark)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
        }
        .padding(.vertical, AppSpacing.xs)
        .contentShape(Rectangle())
    }

    // MARK: - Data

    private var filtered: [Country] {
        CountryCatalog.search(query)
    }
}

#if DEBUG
#Preview {
    CountryPickerSheet(selectedCode: "US", onSelect: { _ in })
}
#endif

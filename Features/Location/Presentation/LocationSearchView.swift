import SwiftUI

/// Search-by-text place picker, presented as a sheet from
/// `LocationDetailMapView`.
///
/// UX:
/// - Search field at the top (`.searchable`-bound), 250ms debounce.
/// - List of results with title (POI / street) and subtitle (full
///   address). Tap to select.
/// - Empty state when query < 2 chars.
/// - Inline error banner with retry CTA when the search service
///   throws (network, rate-limit, etc.).
public struct LocationSearchView: View {

    @Bindable var viewModel: LocationSearchViewModel
    private let onCancel: () -> Void

    public init(
        viewModel: LocationSearchViewModel,
        onCancel: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onCancel = onCancel
    }

    public var body: some View {
        list
            .navigationTitle("location.search.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("location.action.cancel") { onCancel() }
                        .accessibilityIdentifier("locationSearch.cancel")
                }
            }
            .searchable(
                text: $viewModel.query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text("location.search.placeholder")
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
    }

    @ViewBuilder
    private var list: some View {
        if let error = viewModel.error {
            errorState(error)
        } else if viewModel.results.isEmpty {
            emptyState
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        List {
            ForEach(viewModel.results) { result in
                Button {
                    viewModel.select(result)
                } label: {
                    row(for: result)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("locationSearch.row.\(result.id.uuidString)")
            }
        }
        .listStyle(.plain)
        .overlay(alignment: .top) {
            if viewModel.isSearching {
                ProgressView()
                    .controlSize(.small)
                    .padding(.top, AppSpacing.sm)
            }
        }
    }

    private func row(for result: Location.PlaceSearchResult) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(app: .pin)
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(result.title)
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                Text(result.subtitle)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.vertical, AppSpacing.xxs)
    }

    private var emptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(app: .search)
                .font(.system(size: 32))
                .foregroundStyle(Color.app.textTertiary)
            Text(viewModel.isSearching ? "location.search.loading" : emptyMessageKey)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
        .accessibilityIdentifier("locationSearch.empty")
    }

    private var emptyMessageKey: LocalizedStringKey {
        viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2
            ? "location.search.hint"
            : "location.search.empty"
    }

    private func errorState(_ error: Location.PlaceSearchError) -> some View {
        VStack(spacing: AppSpacing.md) {
            Image(app: .warning)
                .font(.system(size: 32))
                .foregroundStyle(Color.app.warning)
            Text(error.localizedMessageKey)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
            Button("location.action.retry") {
                viewModel.retry()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("locationSearch.retry")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
    }
}

// MARK: - Error copy

private extension Location.PlaceSearchError {
    var localizedMessageKey: LocalizedStringKey {
        switch self {
        case .networkUnavailable: return "location.error.network"
        case .rateLimited:        return "location.error.rateLimited"
        case .queryTooShort:      return "location.search.hint"
        case .unknown:            return "location.error.unknown"
        }
    }
}

#if DEBUG
#Preview("Search — empty") {
    NavigationStack {
        LocationSearchView(
            viewModel: LocationSearchViewModel(
                searchService: Location.PlaceSearchServiceMock()
            ),
            onCancel: {}
        )
    }
}

#Preview("Search — results") {
    let vm = LocationSearchViewModel(
        searchService: Location.PlaceSearchServiceMock()
    )
    vm.query = "co"
    return NavigationStack {
        LocationSearchView(viewModel: vm, onCancel: {})
    }
}
#endif

import SwiftUI

/// Search-by-text place picker, presented as a sheet from
/// `LocationDetailMapView`.
///
/// UX:
/// - Search field at the top (`.searchable`-bound), 250ms debounce.
/// - Empty query → "Recent" section with the user's last 5 saved
///   places. Tap any row → instantly select (no resolve hop).
/// - Typed query → completer suggestions. Each row shows a small
///   spinner on tap while we resolve coordinates, then dismisses
///   the sheet via `pickedResult`.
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
        } else if hasTypedQuery {
            suggestionsList
        } else {
            recentsList
        }
    }

    private var hasTypedQuery: Bool {
        viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    // MARK: - Suggestions

    @ViewBuilder
    private var suggestionsList: some View {
        if viewModel.suggestions.isEmpty {
            suggestionsEmptyState
        } else {
            List {
                Section {
                    ForEach(viewModel.suggestions) { suggestion in
                        suggestionRow(suggestion)
                    }
                } header: {
                    Text("location.search.suggestions.section")
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textSecondary)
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
    }

    private func suggestionRow(_ suggestion: Location.PlaceSearchSuggestion) -> some View {
        Button {
            viewModel.select(suggestion)
        } label: {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                Image(app: .pin)
                    .foregroundStyle(Color.app.brandPrimary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(suggestion.title)
                        .font(.app.body.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                    if !suggestion.subtitle.isEmpty {
                        Text(suggestion.subtitle)
                            .font(.app.footnote)
                            .foregroundStyle(Color.app.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if viewModel.resolvingSuggestionID == suggestion.id {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.app.brandPrimary)
                }
            }
            .contentShape(Rectangle())
            .padding(.vertical, AppSpacing.xxs)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.resolvingSuggestionID != nil
                  && viewModel.resolvingSuggestionID != suggestion.id)
        .accessibilityIdentifier("locationSearch.suggestion.\(suggestion.id.uuidString)")
    }

    private var suggestionsEmptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(app: .search)
                .font(.system(size: 32))
                .foregroundStyle(Color.app.textTertiary)
            Text(viewModel.isSearching ? "location.search.loading" : "location.search.empty")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
        .accessibilityIdentifier("locationSearch.suggestions.empty")
    }

    // MARK: - Recents

    @ViewBuilder
    private var recentsList: some View {
        if viewModel.recentPlaces.isEmpty {
            recentsEmptyState
        } else {
            List {
                Section {
                    ForEach(viewModel.recentPlaces) { recent in
                        recentRow(recent)
                    }
                } header: {
                    Text("location.search.recents.section")
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            .listStyle(.plain)
        }
    }

    private func recentRow(_ recent: Location.RecentPlace) -> some View {
        Button {
            viewModel.selectRecent(recent)
        } label: {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                Image(app: .clock)
                    .foregroundStyle(Color.app.textSecondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                    Text(recent.place.displayTitle)
                        .font(.app.body.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                    Text(recent.place.address)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .padding(.vertical, AppSpacing.xxs)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("locationSearch.recent.\(recent.id.uuidString)")
    }

    private var recentsEmptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(app: .clock)
                .font(.system(size: 32))
                .foregroundStyle(Color.app.textTertiary)
            Text("location.search.empty.recents")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
            Text("location.search.hint")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(AppSpacing.xl)
        .accessibilityIdentifier("locationSearch.recents.empty")
    }

    // MARK: - Error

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
            .tint(Color.app.brandPrimary)
            .foregroundStyle(Color.app.textOnBrand)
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
        case .resolveFailed:      return "location.error.resolveFailed"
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

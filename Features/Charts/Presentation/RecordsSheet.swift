import SwiftUI

/// Records detail sheet (C49).
///
/// Opens from the hero card's `topRightBadge` ("N записей") tap. Shows
/// the actual records that contributed to the badge count, in a flat
/// newest-first list, with swipe-to-delete and pull-to-refresh.
///
/// Why a separate sheet (not the drill-down list)
/// ----------------------------------------------
///
/// The Charts tab list section deliberately shows **groupings only**
/// (Coffee / Country / City buckets) — never raw records. Mixing
/// "you logged 6 espressos this month" with the per-coffee aggregate
/// rows would put two different mental models on the same screen.
/// Records live in a separate surface that the user opts into by
/// tapping the count badge — once they're inside the sheet the
/// model is "you're looking at transactions", same as Apple Wallet.
///
/// Layout
/// ------
///
/// - **Nav bar** (`.inline` title): "N записей" plural-aware; trailing
///   `Done` button dismisses.
/// - **Section header**: recap line "Apr 2026 · Espresso · US" so the
///   user remembers what slice they're looking at without scrolling
///   back to Charts. Apple Calendar event-list pattern.
/// - **List body**: `ForEach` of `ChartsRecordRow` with
///   `.swipeActions(.trailing)` → red Delete with a confirm alert.
/// - **Detents**: `.medium` initial (covers ~5 rows on iPhone 17 Pro)
///   plus `.large` for long lists. `.medium` allows background
///   interaction so the user can change period chips without
///   dismissing — Apple Maps "place card" pattern.
/// - **Pull-to-refresh**: replays the FX snapshot (the same path the
///   Charts root view uses), so currency conversion catches up after
///   network restored.
struct RecordsSheet: View {

    @Bindable var viewModel: ChartsViewModel

    /// Currently selected sector / list-row in the Charts UI. The
    /// sheet narrows to records inside that bucket when set, or
    /// shows the full period × filters slice when `nil`.
    let selectedItemID: String?

    let locale: Locale

    @Environment(\.dismiss) private var dismiss

    /// Pending deletion candidate. Set when the user swipes a row
    /// and taps "Delete" — opens the confirm alert. Cleared on
    /// either confirm or cancel.
    @State private var recordPendingDeletion: Record?

    init(
        viewModel: ChartsViewModel,
        selectedItemID: String?,
        locale: Locale = .current
    ) {
        self.viewModel = viewModel
        self.selectedItemID = selectedItemID
        self.locale = locale
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(navigationTitleKey)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        shareButton
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Text("common.done")
                                .fontWeight(.semibold)
                        }
                    }
                }
                .background(Color.app.backgroundSecondary)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Allow the user to pop back to the Charts surface and
        // adjust filters / period without dismissing the sheet
        // first. Apple Maps place-card pattern.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .alert(
            "charts.records.delete.confirm.title",
            isPresented: deleteAlertBinding,
            presenting: recordPendingDeletion
        ) { record in
            Button("common.delete", role: .destructive) {
                Task { await viewModel.deleteRecord(record) }
                recordPendingDeletion = nil
            }
            Button("common.cancel", role: .cancel) {
                recordPendingDeletion = nil
            }
        } message: { _ in
            Text("charts.records.delete.confirm.message")
        }
    }

    // MARK: - Body branches

    @ViewBuilder
    private var content: some View {
        let records = viewModel.recordsForSheet(selectedItemID: selectedItemID)
        if records.isEmpty {
            emptyState
        } else {
            recordList(records: records)
        }
    }

    // MARK: - List

    private func recordList(records: [Record]) -> some View {
        List {
            Section {
                ForEach(records) { record in
                    ChartsRecordRow(
                        record: record,
                        catalogs: viewModel.appCatalogs,
                        customDrinkTypes: viewModel.customDrinkTypes,
                        locale: locale
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            recordPendingDeletion = record
                        } label: {
                            Label("common.delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                recapHeader
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable {
            await viewModel.refreshFXSnapshot()
        }
    }

    // MARK: - Recap header (period + filters + sector)

    /// Small line under the nav bar that summarises the slice. We
    /// keep it inside the section header (rather than a separate
    /// container) so it scrolls away with the list — Apple Mail
    /// thread view does the same.
    @ViewBuilder
    private var recapHeader: some View {
        let parts = recapParts
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .textCase(nil)
                .padding(.bottom, AppSpacing.xs)
        }
    }

    /// `[period, filter1, filter2, …, sectorTitle]` — period
    /// always present; filters and selected sector tag append
    /// when present. We render with a middle-dot separator,
    /// matching the row subtitle style.
    private var recapParts: [String] {
        var parts: [String] = []
        parts.append(periodRecapText)
        for filter in viewModel.activeFilters {
            let display = viewModel.filterDisplayResolver.display(filter)
            if let leading = display.leading, !leading.isEmpty {
                parts.append("\(leading) \(display.title)")
            } else {
                parts.append(display.title)
            }
        }
        if let sectorTitle = sectorRecapTitle {
            parts.append(sectorTitle)
        }
        return parts
    }

    /// Resolves the period chip presentation to a plain `String`
    /// for the recap line. We can't render `LocalizedStringKey`
    /// directly inside a `Text(joined(...))` so we materialise
    /// the localised value via `String(localized:)` for the
    /// preset case.
    private var periodRecapText: String {
        switch viewModel.periodChipPresentation {
        case .localizedKey(let key):
            return String(localized: String.LocalizationValue(key))
        case .literal(let value):
            return value
        }
    }

    /// Title of the currently-selected donut sector / list row, when
    /// any. We resolve via `filterDisplayResolver` so countries get
    /// flag-prefixed names and custom drinks get their emoji.
    /// The "Unknown" bucket has no human-readable label, so we
    /// substitute the localised "Other" string.
    private var sectorRecapTitle: String? {
        guard
            let selectedItemID,
            let item = viewModel.stats.items.first(where: { $0.id == selectedItemID })
        else { return nil }
        guard let filterValue = item.filterValue else {
            return String(localized: "charts.donut.selected.unknown")
        }
        let kind: ChartsFilter.Kind
        switch viewModel.stats.groupBy {
        case .drinkType: kind = .drinkType
        case .country:   kind = .country
        case .city:      kind = .city
        }
        let display = viewModel.filterDisplayResolver.display(
            ChartsFilter(kind: kind, value: filterValue)
        )
        if let leading = display.leading, !leading.isEmpty {
            return "\(leading) \(display.title)"
        }
        return display.title
    }

    // MARK: - Empty state

    /// Defensive fallback. The badge that opens this sheet only
    /// appears when `count > 0`, so the user shouldn't normally see
    /// this. It can fire after a delete-all-then-pull-to-refresh
    /// sequence, or if the active filters change underneath the
    /// sheet via the open background-interaction surface.
    private var emptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 36))
                .foregroundStyle(Color.app.textTertiary)
            Text("charts.records.empty.title")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
            Text("charts.records.empty.description")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Helpers

    private var navigationTitleKey: LocalizedStringKey {
        let count = viewModel.recordsForSheet(selectedItemID: selectedItemID).count
        return "charts.records.badge \(count)"
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { recordPendingDeletion != nil },
            set: { isPresented in
                if !isPresented { recordPendingDeletion = nil }
            }
        )
    }

    // MARK: - Share / CSV export (C50)

    /// Toolbar leading: `ShareLink` over a lazily-built
    /// `ChartsCSVDocument`. Disabled when the current slice is
    /// empty — there's nothing useful to share, and a no-op
    /// share-sheet would be a dead tap target.
    ///
    /// We deliberately keep the share affordance icon-only
    /// (`square.and.arrow.up`) — the system share-sheet picker
    /// then renders the document name in its preview, so the user
    /// sees what they're sharing without us double-labelling it
    /// in the toolbar.
    @ViewBuilder
    private var shareButton: some View {
        let records = viewModel.recordsForSheet(selectedItemID: selectedItemID)
        let isEnabled = !records.isEmpty
        ShareLink(
            item: csvDocument(for: records),
            preview: SharePreview(
                Text("charts.records.export.label"),
                image: Image(systemName: "tablecells")
            )
        ) {
            Image(systemName: "square.and.arrow.up")
                .accessibilityLabel(Text("charts.records.export.label"))
        }
        .disabled(!isEnabled)
        // Soft fade rather than full-disabled greyout — the share
        // glyph still reads as "share will be here once you have
        // records", same affordance Apple Mail uses for its
        // toolbar buttons in empty mailboxes.
        .opacity(isEnabled ? 1.0 : 0.4)
    }

    /// Builds the `Transferable` document on demand. Cheap — just
    /// runs the pure `ChartsCSVExporter.format(...)` over the
    /// already-derived `records` slice. The actual disk write is
    /// deferred to the moment the user picks a share destination
    /// (see `ChartsCSVDocument.transferRepresentation`).
    private func csvDocument(for records: [Record]) -> ChartsCSVDocument {
        let csv = ChartsCSVExporter.format(
            records: records,
            catalogs: viewModel.appCatalogs,
            customDrinkTypes: viewModel.customDrinkTypes,
            customDrinkSizes: viewModel.customDrinkSizes,
            calendar: viewModel.calendar,
            includeBOM: true
        )
        let filename = ChartsCSVDocument.suggestedFilename(
            now: viewModel.now(),
            calendar: viewModel.calendar
        )
        return ChartsCSVDocument(csv: csv, suggestedFilename: filename)
    }
}

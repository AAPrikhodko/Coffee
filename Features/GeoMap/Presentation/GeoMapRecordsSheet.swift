import SwiftUI

/// Unified records sheet for the GeoMap tab (C60 polish v1).
///
/// Opens from two places:
///
/// 1. **Pin tap** → 1-row sheet for the tapped record. The user
///    sees a single `ChartsRecordRow`, can swipe to delete (with
///    confirm), or dismisses the sheet to go back to the map.
/// 2. **Cluster tap on a GPS-overlap cluster** → N-row sheet for
///    all members. The standard cluster behaviour is animated
///    zoom-in to the bounding rect, but when members share
///    (near-)identical coordinates further zoom can't separate
///    them — the sheet becomes the affordance instead.
///
/// Why this view (and why not Charts' `RecordsSheet`)
/// --------------------------------------------------
///
/// Charts' `RecordsSheet` is a full-blown analytics surface:
/// period recap, filter chips, sector tag, CSV/PDF export menu,
/// background-interactive `.medium` detent so the user can keep
/// adjusting Charts filters while the sheet floats on top. None
/// of that applies here — the GeoMap sheet is purely "look at
/// this record(s) and optionally delete". Reusing Charts' sheet
/// would bring the entire VM-binding ceremony just to suppress
/// most of the chrome at runtime.
///
/// What we deliberately keep consistent with Charts/Calendar
/// --------------------------------------------------------
///
/// - **`List(.insetGrouped) + ChartsRecordRow`** — same row
///   widget the Charts records sheet and the Calendar day-detail
///   list use, so identical records look identical across tabs.
/// - **`.swipeActions(.trailing)` + delete confirm alert** —
///   identical destructive-action pattern, matches the C49 / C55
///   safety contract (no accidental delete on a 1-finger swipe).
/// - **`.medium / .large` detents + drag indicator** — same as
///   Charts and the day detail.
/// - **Empty state** — auto-dismiss when the bound `recordIDs`
///   are all gone (cluster member deleted out from under us);
///   `.onChange(of: records.isEmpty)` triggers `dismiss()`.
struct GeoMapRecordsSheet: View {

    /// Live records bound to the sheet — driven by VM lookup of
    /// the wrapper's `recordIDs`. `GeoMapTabView` recomputes this
    /// on every body re-render so a stream emit (e.g. delete
    /// from another surface) flows through here without stale
    /// references.
    let records: [Record]

    let catalogs: AppCatalogs
    let customDrinkTypes: [UserDrinkType]
    let customDrinkSizes: [UserDrinkSize]
    let locale: Locale

    /// Async delete callback. Routed to
    /// `GeoMapTabViewModel.deleteRecord(_:)` by the parent view.
    /// We don't manually pop the row — VM observes the live
    /// stream and the sheet either re-renders with one fewer row
    /// (multi case) or auto-dismisses (single-row case becoming
    /// empty).
    let onDelete: (Record) async -> Void

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    @Environment(\.dismiss) private var dismiss

    /// Pending deletion candidate (set on swipe, cleared on
    /// confirm or cancel). Identical pattern to Charts'
    /// `RecordsSheet.recordPendingDeletion`.
    @State private var recordPendingDeletion: Record?

    /// Record whose detail sheet is open (C101a).
    @State private var recordForDetail: Record?

    init(
        records: [Record],
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize] = [],
        locale: Locale = .current,
        onDelete: @escaping (Record) async -> Void,
        makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)? = nil
    ) {
        self.records = records
        self.catalogs = catalogs
        self.customDrinkTypes = customDrinkTypes
        self.customDrinkSizes = customDrinkSizes
        self.locale = locale
        self.onDelete = onDelete
        self.makeEditRecord = makeEditRecord
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(navigationTitleKey)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Text("common.done")
                                .fontWeight(.semibold)
                        }
                    }
                }
                .background(Color.app.sheetBackgroundSecondary)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .alert(
            "charts.records.delete.confirm.title",
            isPresented: deleteAlertBinding,
            presenting: recordPendingDeletion
        ) { record in
            Button("common.delete", role: .destructive) {
                Task { await onDelete(record) }
                recordPendingDeletion = nil
            }
            Button("common.cancel", role: .cancel) {
                recordPendingDeletion = nil
            }
        } message: { _ in
            Text("charts.records.delete.confirm.message")
        }
        .sheet(item: $recordForDetail) { record in
            RecordDetailSheet(
                record: record,
                catalogs: catalogs,
                customDrinkTypes: customDrinkTypes,
                customDrinkSizes: customDrinkSizes,
                locale: locale,
                makeEditViewModel: makeEditRecord
            )
        }
        // Auto-dismiss when the bound records have all been
        // deleted (single-row case becoming empty after a swipe,
        // or cluster members deleted from elsewhere).
        .onChange(of: records.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    // MARK: - Body branches

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            emptyState
        } else {
            recordList
        }
    }

    private var recordList: some View {
        List {
            Group {
                Section {
                    ForEach(records) { record in
                        Button {
                            recordForDetail = record
                        } label: {
                            ChartsRecordRow(
                                record: record,
                                catalogs: catalogs,
                                customDrinkTypes: customDrinkTypes,
                                customDrinkSizes: customDrinkSizes,
                                locale: locale
                            )
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                recordPendingDeletion = record
                            } label: {
                                Label("common.delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    /// Shown briefly while the auto-dismiss `.onChange` fires —
    /// or, defensively, if the parent ever opens the sheet with
    /// an empty `records` array (shouldn't happen with the VM
    /// guards in `presentRecord(byID:)` / `presentRecords(byIDs:)`).
    private var emptyState: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 36))
                .foregroundStyle(Color.app.textTertiary)
            Text("charts.records.empty.title")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - Helpers

    /// Plural-aware "N records" / "1 record" using the same
    /// localised stringsdict the Charts records sheet uses
    /// (`charts.records.badge` — already shipped, plural-aware).
    private var navigationTitleKey: LocalizedStringKey {
        "charts.records.badge \(records.count)"
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { recordPendingDeletion != nil },
            set: { isPresented in
                if !isPresented { recordPendingDeletion = nil }
            }
        )
    }
}

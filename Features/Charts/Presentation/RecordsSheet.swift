import SwiftUI
import UIKit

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

    /// Entitlements gate (C51d). PDF export is Premium-only — the
    /// menu shows a `lock.fill` icon next to "Export as PDF" when
    /// `canExportPDF()` is blocked, and a tap routes to
    /// `PaywallSheet` instead of running the export.
    let entitlementsService: any EntitlementsService

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.analytics) private var analytics

    /// Pending deletion candidate. Set when the user swipes a row
    /// and taps "Delete" — opens the confirm alert. Cleared on
    /// either confirm or cancel.
    @State private var recordPendingDeletion: Record?

    /// Record whose detail sheet is open (C101a). Presented over
    /// this sheet rather than pushed into its navigation stack —
    /// see `RecordDetailSheet` for why.
    @State private var recordForDetail: Record?

    /// URL of the temp CSV file to share. Set synchronously by the
    /// share button's tap-handler immediately before the share
    /// sheet is presented. `nil` when no share is in flight.
    /// Stored in `@State` so we can hand the same URL to the
    /// `UIActivityViewController` wrapper after presentation.
    @State private var exportURL: URL?

    /// Drives presentation of the system share sheet
    /// (`UIActivityViewController`). Decoupled from `exportURL` so
    /// SwiftUI can dismiss the sheet (sets this to `false`) without
    /// us having to nil out the URL synchronously — that nil would
    /// race the dismissal animation and cause an empty share sheet
    /// flash on its way out.
    @State private var isShareSheetPresented: Bool = false

    /// Surfaced when CSV / PDF write to `tmp/` fails (disk full,
    /// sandbox issue). Rare, but better than silently swallowing
    /// the error and giving the user a no-op tap.
    @State private var exportErrorMessage: String?

    /// Drives presentation of `PaywallSheet` when a Free user taps
    /// "Export as PDF". `nil` = paywall hidden; non-nil = the
    /// `BlockReason` that triggered it (today only
    /// `.pdfExportRequiresPremium`, but typed as the enum so we
    /// can route future Premium gates here without rewiring).
    @State private var paywallBlock: BlockReason?

    /// PDF export is hidden in 1.0: on device the share sheet came up
    /// empty after the menu closed. The report pipeline stays intact
    /// so a later release can bring it back.
    private static let isPDFExportEnabled = false

    init(
        viewModel: ChartsViewModel,
        selectedItemID: String?,
        entitlementsService: any EntitlementsService,
        locale: Locale = .current,
        makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)? = nil
    ) {
        self.viewModel = viewModel
        self.selectedItemID = selectedItemID
        self.entitlementsService = entitlementsService
        self.locale = locale
        self.makeEditRecord = makeEditRecord
    }

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.records)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        NavigationStack {
            content
                .navigationTitle(navigationTitleKey)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        exportMenu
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
                .background(Color.app.sheetBackgroundSecondary)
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
        // System share sheet, presented imperatively from the
        // share-button tap-handler. Conditionally instantiating
        // `ShareSheet` only when `exportURL != nil` avoids the
        // empty-items flash on dismissal.
        .sheet(isPresented: $isShareSheetPresented) {
            if let exportURL {
                ShareSheet(items: [exportURL])
            }
        }
        .sheet(item: $recordForDetail) { record in
            RecordDetailSheet(
                record: record,
                catalogs: viewModel.appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                customDrinkSizes: viewModel.customDrinkSizes,
                locale: locale,
                makeEditViewModel: makeEditRecord
            )
        }
        .alert(
            "common.error",
            isPresented: exportErrorBinding,
            presenting: exportErrorMessage
        ) { _ in
            Button("common.ok", role: .cancel) { exportErrorMessage = nil }
        } message: { message in
            Text(verbatim: message)
        }
        // Paywall sheet (C51d). Shown when a Free user taps
        // "Export as PDF". `BlockReason` isn't `Identifiable` so we
        // route it through a derived `Bool` binding; the body still
        // captures the most recently assigned `paywallBlock` value.
        .sheet(isPresented: paywallPresentedBinding) {
            if let paywallBlock {
                PaywallSheet(block: paywallBlock) {
                    self.paywallBlock = nil
                }
            }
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
            Group {
                Section {
                    ForEach(records) { record in
                        Button {
                            recordForDetail = record
                        } label: {
                            ChartsRecordRow(
                                record: record,
                                catalogs: viewModel.appCatalogs,
                                customDrinkTypes: viewModel.customDrinkTypes,
                                customDrinkSizes: viewModel.customDrinkSizes,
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
                } header: {
                    recapHeader
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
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

    // MARK: - Export menu (CSV C50 + PDF C51d)

    /// Toolbar leading: a `Menu` with two destinations — CSV and PDF.
    /// CSV is always available (Free tier feature); PDF is gated
    /// behind `EntitlementsService.canExportPDF()` and gets a
    /// `lock.fill` icon next to the row when blocked.
    ///
    /// **Why a Menu (not two separate icons)?** Two icons in a
    /// toolbar implies two separate operations of equal weight; in
    /// practice "share" is one user intent ("get this data out of
    /// the app") and the format is a sub-decision. Folding both
    /// formats under a single glyph also matches how Apple groups
    /// CSV / PDF / PNG exports in apps like Numbers and Reminders.
    /// The glyph is a file, not the share arrow: that one means
    /// "send a picture of a cup or the map" everywhere else.
    ///
    /// **Why not `ShareLink + Transferable`?** The earlier C50
    /// implementation used `ShareLink` with a `Transferable`
    /// conformance, which eagerly evaluated the representation in
    /// the toolbar and triggered an infinite SwiftUI body re-render
    /// loop on iOS 26 simulator (`EXC_BAD_ACCESS code=2`). Both
    /// menu items below run imperatively from `Button` taps, build
    /// the document on the spot, and present
    /// `UIActivityViewController` through `.sheet` — nothing
    /// happens until the user actually taps.
    ///
    /// Disabled state: when there are no records to export, both
    /// menu items go inactive and the menu glyph fades (Apple Mail
    /// empty-mailbox pattern) — the affordance stays visible so
    /// the user understands "share lives here once you have data".
    private var exportMenu: some View {
        let records = viewModel.recordsForSheet(selectedItemID: selectedItemID)
        let isEnabled = !records.isEmpty
        let canExportPDF = entitlementsService.canExportPDF()
        return Menu {
            Button {
                handleExportCSV(records: records)
            } label: {
                Label("charts.records.export.csv", systemImage: "tablecells")
            }
            if Self.isPDFExportEnabled {
                Button {
                    handleExportPDF(records: records, check: canExportPDF)
                } label: {
                    if case .blocked = canExportPDF {
                        // SwiftUI Menu can render two systemImages per
                        // row out of the box — we put the format glyph
                        // on the leading edge (consistent with the CSV
                        // row above) and bake the lock into the title
                        // text via `\(Image(systemName:))` so it sits
                        // visually next to the label.
                        Label {
                            HStack(spacing: AppSpacing.xs) {
                                Text("charts.records.export.pdf")
                                Image(systemName: "lock.fill")
                                    .imageScale(.small)
                                    .foregroundStyle(Color.app.brandPrimary)
                            }
                        } icon: {
                            Image(systemName: "doc.richtext")
                        }
                    } else {
                        Label("charts.records.export.pdf", systemImage: "doc.richtext")
                    }
                }
            }
        } label: {
            Image(app: .export)
                .accessibilityLabel(Text("charts.records.export.label"))
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.4)
    }

    /// Builds the CSV from the current slice, writes it to `tmp/`,
    /// and presents the system share sheet. Synchronous on main —
    /// CSV bodies in the Free scope are a few KB even for hundreds
    /// of records, blocking the main thread is invisible.
    private func handleExportCSV(records: [Record]) {
        let document = ChartsCSVDocument(
            csv: ChartsCSVExporter.format(
                records: records,
                catalogs: viewModel.appCatalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                customDrinkSizes: viewModel.customDrinkSizes,
                calendar: viewModel.calendar,
                includeBOM: true
            ),
            suggestedFilename: ChartsCSVDocument.suggestedFilename(
                now: viewModel.now(),
                calendar: viewModel.calendar
            )
        )
        do {
            exportURL = try document.writeToTemporaryDirectory()
            isShareSheetPresented = true
            analytics.log(.exportCSV(recordCount: records.count))  // C103c
        } catch {
            exportErrorMessage = error.localizedDescription
        }
    }

    /// Builds the PDF — but only if the user is entitled. Free →
    /// route to `PaywallSheet(.pdfExportRequiresPremium)` instead
    /// of running the export. Premium → snapshot the donut via
    /// `ImageRenderer`, build the render-ready
    /// `ChartsPDFReport`, hand both to `ChartsPDFRenderer`, write
    /// the PDF bytes to `tmp/`, and present the system share sheet.
    ///
    /// PDF rendering is heavier than CSV (donut snapshot +
    /// per-page text drawing) but still measured in tens of ms for
    /// a few hundred records — synchronous on main is fine; if
    /// profiling ever surfaces a stutter we'll move it to a
    /// background actor (renderer is `nonisolated`, only the
    /// donut snapshot needs the main actor).
    @MainActor
    private func handleExportPDF(records: [Record], check: EntitlementCheck) {
        if case .blocked(let reason) = check {
            paywallBlock = reason
            return
        }
        let report = viewModel.pdfReport(
            selectedItemID: selectedItemID,
            locale: locale,
            documentTitle: String(localized: "charts.records.export.pdf.documentTitle", locale: locale)
        )
        let donut = viewModel.donutSnapshotForPDF()
        let pdfData = ChartsPDFRenderer.render(report: report, donutImage: donut)
        let filename = pdfFilename(now: viewModel.now(), calendar: viewModel.calendar)
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            // Best-effort cleanup of a previous export with the
            // same suggested name (same calendar day → same name).
            try? FileManager.default.removeItem(at: url)
            try pdfData.write(to: url, options: .atomic)
            exportURL = url
            isShareSheetPresented = true
        } catch {
            exportErrorMessage = error.localizedDescription
        }
        _ = records // signature parity with CSV; PDF builds via VM
    }

    /// `coffee-records-{yyyy-MM-dd}.pdf` — same convention as the
    /// CSV filename so the recipient sees a sibling pair when
    /// both formats end up in the Files app.
    private func pdfFilename(now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "coffee-records-\(formatter.string(from: now)).pdf"
    }

    private var exportErrorBinding: Binding<Bool> {
        Binding(
            get: { exportErrorMessage != nil },
            set: { isPresented in
                if !isPresented { exportErrorMessage = nil }
            }
        )
    }

    private var paywallPresentedBinding: Binding<Bool> {
        Binding(
            get: { paywallBlock != nil },
            set: { isPresented in
                if !isPresented { paywallBlock = nil }
            }
        )
    }
}

// `ShareSheet` (the `UIViewControllerRepresentable` wrapper around
// `UIActivityViewController`) was promoted to
// `Shared/UIKitBridges/ShareSheet.swift` in Phase 7 / C79 — Settings
// → About also exports CSV, so the wrapper is now a shared bridge
// rather than a private struct in this file.

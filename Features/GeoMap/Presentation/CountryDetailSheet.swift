import SwiftUI

/// Country detail sheet for the GeoMap Countries mode (C62).
///
/// Two visual states driven by the same view, depending on
/// whether the user has any records in the tapped country:
///
/// 1. **Visited country** → header card (🇮🇹 Italy · N cups ·
///    "May 2024 — Apr 2026") + `List` of city sections, each
///    containing `ChartsRecordRow`s with swipe-to-delete. Same
///    delete-confirm-alert pattern as `GeoMapRecordsSheet` /
///    Charts `RecordsSheet` / Calendar day-detail. Sections by
///    city deliver the spec call-out: "записей в стране может
///    быть много и как-то организовать их" — grouping by city
///    is the natural organisation that falls out of the data
///    we already aggregate in `GeoMapCountryAggregate`.
///
/// 2. **Unvisited country** → `EmptyState` with the country's
///    flag, "You haven't been here yet" copy, and a primary
///    CTA "Add coffee in {Country}" that hands control back to
///    the parent. Per spec: "если нажав на страну, в которой
///    еще не пил кофе… кнопка 'Добавить напиток'… страна по
///    умолчанию будет отображаться выбранная". The
///    country-prefill into the AddRecord place picker is
///    deferred to a follow-up polish (the place model needs
///    coordinates + address, which an ISO alone can't supply —
///    a `prefilledCountryHint` plumb-through is its own
///    refactor and lands together with C65's long-press →
///    "Add coffee here" affordance).
///
/// Why a single sheet (not two)
/// ----------------------------
///
/// Both branches share the navigation stack chrome, the
/// dismiss button, the `.medium / .large` detents (visited)
/// or `.medium` (unvisited), the auto-dismiss-on-empty hook
/// (deleting the last record in a country auto-closes), and
/// the alert-binding plumbing. Splitting them would duplicate
/// 60% of this file's surface for no compositional gain.
///
/// What this sheet deliberately does NOT do
/// ----------------------------------------
///
/// - **No edit affordance.** Same contract as the other Phase
///   4-6 record surfaces: edit lives in a future cross-tab
///   C-checkpoint (see "Edit Record (cross-tab)" debt). Swipe
///   shows Delete only.
/// - **No drink-type breakdown / spend-per-country.** Those
///   live in the GeoStats sheet (C64) — duplicating them here
///   would crowd the UI and pre-empt the dedicated stats
///   surface.
/// - **No country-prefill in the AddRecord CTA (yet).** See
///   the unvisited-state doc above.
struct CountryDetailSheet: View {

    // MARK: - Inputs

    let iso: String
    let aggregate: GeoMapCountryAggregate?
    let records: [Record]
    let catalogs: AppCatalogs
    let customDrinkTypes: [UserDrinkType]
    let customDrinkSizes: [UserDrinkSize]
    let locale: Locale

    /// Merged, display-ready city of a record (C132). `nil` puts the
    /// record under "Unknown city".
    let cityLabel: (Record) -> CityLabel?

    /// Async delete callback for the swipe action. Identical
    /// shape to `GeoMapRecordsSheet.onDelete` so the parent can
    /// route both straight into `viewModel.deleteRecord(_:)`.
    let onDelete: (Record) async -> Void

    /// Tapping the unvisited-state CTA fires this. The parent
    /// is expected to dismiss this sheet and open AddRecord
    /// next — see the call site in `GeoMapTabView` for the
    /// brief delay rationale.
    let onAddCoffee: () -> Void

    /// C101b: opens the AddRecord form in edit mode for a record the
    /// user is looking at. Optional so previews can render without an
    /// AddRecord dependency graph.
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    // MARK: - Init (with sensible defaults)

    init(
        iso: String,
        aggregate: GeoMapCountryAggregate?,
        records: [Record],
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        customDrinkSizes: [UserDrinkSize] = [],
        locale: Locale = .current,
        cityLabel: @escaping (Record) -> CityLabel?,
        onDelete: @escaping (Record) async -> Void,
        onAddCoffee: @escaping () -> Void,
        makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)? = nil
    ) {
        self.iso = iso
        self.aggregate = aggregate
        self.records = records
        self.catalogs = catalogs
        self.customDrinkTypes = customDrinkTypes
        self.customDrinkSizes = customDrinkSizes
        self.locale = locale
        self.cityLabel = cityLabel
        self.onDelete = onDelete
        self.onAddCoffee = onAddCoffee
        self.makeEditRecord = makeEditRecord
    }

    // MARK: - Local state

    @Environment(\.dismiss) private var dismiss

    /// Pending deletion candidate for the swipe → confirm flow.
    /// Same pattern as `GeoMapRecordsSheet`, Charts' `RecordsSheet`
    /// and Calendar's day detail.
    @State private var recordPendingDeletion: Record?

    /// Record whose detail sheet is open (C101a).
    @State private var recordForDetail: Record?

    // MARK: - Body

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(countryDisplayName)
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
        .presentationDetents(detents)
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
        // Auto-dismiss when the user deletes the last record in
        // the country — otherwise they'd stare at an empty city
        // list with no rows to act on. Mirrors the
        // `GeoMapRecordsSheet.onChange(of: records.isEmpty)`
        // pattern.
        .onChange(of: records.isEmpty) { _, isEmpty in
            if isEmpty && aggregate == nil {
                // Was visited (records non-empty) but every
                // record was deleted — country has flipped to
                // unvisited mid-sheet. Pop back to the map; a
                // re-tap can reopen the unvisited branch.
                dismiss()
            }
        }
    }

    // MARK: - Content branches

    @ViewBuilder
    private var content: some View {
        if aggregate != nil, !records.isEmpty {
            visitedBody
        } else {
            unvisitedBody
        }
    }

    /// Visited state: header card on top, sections-by-city list
    /// below. Header lives outside the List so the totals stay
    /// pinned while the list scrolls.
    private var visitedBody: some View {
        VStack(spacing: 0) {
            visitedHeader
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.sm)
            visitedList
        }
    }

    /// Header card: flag (large), country name + cups counter,
    /// first→last sip date range.
    private var visitedHeader: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            if let flag = countryFlag(for: iso) {
                Text(flag)
                    .font(.system(size: 44))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(LocalizedStringKey("geoMap.country.cups \(records.count)"))
                    .font(.app.title3.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .monospacedDigit()
                if let range = sipRangeText {
                    Text(range)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(.regularMaterial, in: AppShape.lg)
    }

    /// Sections by city. Each section header shows the city
    /// name (or localised "Unknown city") and per-city cups
    /// count; rows render `ChartsRecordRow` with swipe-to-delete.
    private var visitedList: some View {
        List {
            Group {
                ForEach(citySections) { section in
                    Section {
                        ForEach(section.records) { record in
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
                    } header: {
                        cityHeader(for: section)
                    }
                }
            }
            // Warm card rows in dark mode (2026-12-15, "Espresso").
            .listRowBackground(Color.app.surfaceRaised)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private func cityHeader(for section: CitySection) -> some View {
        HStack {
            // City names are user / geocoder data — we render
            // them verbatim so we don't accidentally route them
            // through the string catalog. The "Unknown city"
            // fallback is the only localised key in this row.
            if let name = section.cityName, !name.isEmpty {
                Text(verbatim: name)
            } else {
                Text("geoMap.country.city.unknown")
            }
            Spacer(minLength: AppSpacing.sm)
            Text(LocalizedStringKey("geoMap.country.city.cups \(section.records.count)"))
                .monospacedDigit()
        }
    }

    /// Unvisited state: dedicated `EmptyState` with the
    /// country's flag prefixed onto the title and the primary
    /// CTA. Spec requirement: tapping unvisited country shows a
    /// "you haven't been here" message + Add-coffee CTA with
    /// the country implicitly selected.
    private var unvisitedBody: some View {
        EmptyState(
            LocalizedStringKey("geoMap.country.empty.title \(emptyTitleSubject)"),
            description: "geoMap.country.empty.subtitle",
            icon: .tabGeoMap,
            actionTitle: LocalizedStringKey("geoMap.country.cta.add \(countryDisplayName)"),
            action: onAddCoffee
        )
    }

    // MARK: - Derived

    /// Title for the empty-state heading. Renders as
    /// "🇮🇹 Italy" when we have a flag, plain country name
    /// otherwise. Accepts the rare "ISO without an emoji
    /// fallback" case (e.g. Kosovo "XK" → renders as `XK 🇽🇰`
    /// or just "XK" if the regional indicator pair is invalid).
    private var emptyTitleSubject: String {
        if let flag = countryFlag(for: iso) {
            return "\(flag) \(countryDisplayName)"
        }
        return countryDisplayName
    }

    /// Localised country name via Foundation. `Locale.current`
    /// gives us "Italy" in `en`, "Италия" in `ru`, etc. for
    /// every ISO 3166-1 alpha-2 code without us shipping a
    /// catalogue. Fallback to the raw ISO code when Foundation
    /// can't resolve (rare — tiny territories or our
    /// `ISOOverridesCatalog` codes that aren't standard, like
    /// Kosovo "XK").
    private var countryDisplayName: String {
        locale.localizedString(forRegionCode: iso) ?? iso
    }

    /// "May 8, 2024 — Apr 30, 2026" for the visited header.
    /// Suppressed when first/last sip are on the same calendar
    /// day (single-record country) — the row date in the list
    /// already conveys the timestamp.
    private var sipRangeText: String? {
        guard let aggregate else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("dMMMy")

        let first = formatter.string(from: aggregate.firstSip)
        let last = formatter.string(from: aggregate.lastSip)

        if first == last {
            return first
        }
        return "\(first) — \(last)"
    }

    private var detents: Set<PresentationDetent> {
        // Visited country can hold many records — allow the
        // user to pull up to a full sheet to scroll the list.
        // Unvisited is compact (header + CTA) → medium only.
        if aggregate != nil, !records.isEmpty {
            return [.medium, .large]
        }
        return [.medium]
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { recordPendingDeletion != nil },
            set: { isPresented in
                if !isPresented { recordPendingDeletion = nil }
            }
        )
    }

    // MARK: - City grouping

    /// Newest-first sections grouped by merged city (C132), so
    /// "Paris" and "Париж" share one section. Records without a
    /// city collapse into a single "Unknown city" section, sorted
    /// to the bottom.
    private var citySections: [CitySection] {
        var byCity: [String?: [Record]] = [:]
        var names: [String: String] = [:]
        for record in records {
            let label = cityLabel(record)
            if let label { names[label.id] = label.name }
            byCity[label?.id, default: []].append(record)
        }

        let sections: [CitySection] = byCity.map { (cityID, records) in
            CitySection(
                cityID: cityID,
                cityName: cityID.flatMap { names[$0] },
                records: records.sorted { $0.date > $1.date }
            )
        }

        // Sort sections: by record count desc, then city name
        // asc, with `nil` city last. Mirrors the
        // `aggregate.cities` sort so the sheet header (city
        // count) matches the list order.
        return sections.sorted { lhs, rhs in
            if lhs.records.count != rhs.records.count {
                return lhs.records.count > rhs.records.count
            }
            switch (lhs.cityName, rhs.cityName) {
            case (nil, nil): return false
            case (nil, _):   return false
            case (_, nil):   return true
            case (let l?, let r?): return l.localizedStandardCompare(r) == .orderedAscending
            }
        }
    }

    // MARK: - Flag emoji

    /// Two ASCII letters → unicode regional-indicator pair
    /// (`"IT"` → "🇮🇹"). Same trick as
    /// `ChartsFilterChipsRow.countryFlag(for:)` — duplicated
    /// here to keep the GeoMap module self-contained; if a
    /// third call site ever appears we'll lift it into
    /// `Shared/`.
    private func countryFlag(for code: String) -> String? {
        let trimmed = code.uppercased()
        guard trimmed.count == 2,
              trimmed.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return nil
        }
        let base: UInt32 = 127_397 // 0x1F1E6 - 'A'
        var scalars = String.UnicodeScalarView()
        for scalar in trimmed.unicodeScalars {
            guard let merged = UnicodeScalar(base + scalar.value) else { return nil }
            scalars.append(merged)
        }
        return String(scalars)
    }

    // MARK: - Section value type

    private struct CitySection: Identifiable {
        let cityID: String?
        let cityName: String?
        let records: [Record]
        var id: String { cityID ?? "__unknown__" }
    }
}

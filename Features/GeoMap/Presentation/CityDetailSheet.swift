import SwiftUI

/// City sheet for the "My country" mode (C118), opened from a city
/// circle. Same shape as `CountryDetailSheet`: summary card on top,
/// newest-first records below with swipe-to-delete and record detail.
struct CityDetailSheet: View {

    let cityID: String
    let viewModel: GeoMapTabViewModel
    let catalogs: AppCatalogs
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?

    var body: some View {
        NavigationStack {
            CityDetailView(
                cityID: cityID,
                viewModel: viewModel,
                catalogs: catalogs,
                makeEditRecord: makeEditRecord
            )
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Body of the city sheet without its own `NavigationStack`, so the
/// cities list can push it.
struct CityDetailView: View {

    let cityID: String
    let viewModel: GeoMapTabViewModel
    let catalogs: AppCatalogs
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?
    var locale: Locale = .current

    @Environment(\.dismiss) private var dismiss
    @State private var recordPendingDeletion: Record?
    @State private var recordForDetail: Record?

    private var city: GeoMapCity? { viewModel.city(id: cityID) }
    private var records: [Record] { viewModel.recordsForCity(id: cityID) }

    var body: some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(records) { record in
                    Button {
                        recordForDetail = record
                    } label: {
                        ChartsRecordRow(
                            record: record,
                            catalogs: catalogs,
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
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.backgroundSecondary)
        .navigationTitle(city.map { Text(verbatim: $0.name) } ?? Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.selectedCity = nil
                    viewModel.isCityListPresented = false
                } label: {
                    Text("common.done").fontWeight(.semibold)
                }
            }
        }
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
        .sheet(item: $recordForDetail) { record in
            RecordDetailSheet(
                record: record,
                catalogs: catalogs,
                customDrinkTypes: viewModel.customDrinkTypes,
                customDrinkSizes: viewModel.customDrinkSizes,
                locale: locale,
                makeEditViewModel: makeEditRecord
            )
        }
        // The last cup deleted: the city no longer exists, go back.
        .onChange(of: city == nil) { _, isGone in
            if isGone { dismiss() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            Image(systemName: "building.2.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.app.textOnBrand)
                .frame(width: 48, height: 48)
                .background(Color.app.brandPrimary, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text("geoMap.country.cups \(city?.cupsCount ?? 0)")
                    .font(.app.title3.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .monospacedDigit()
                Text(subtitle)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.md)
        .background(.regularMaterial, in: AppShape.lg)
        .accessibilityElement(children: .combine)
    }

    /// "3 places · 8 May 2024 – 30 Apr 2026"; one date when every cup
    /// fell on the same day.
    private var subtitle: String {
        let places = String(localized: "geoMap.myCountry.places \(GeoMapCityAggregate.distinctPlacesCount(in: records))")
        guard let city else { return places }
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.dateTemplate = "dMMMy"
        return "\(places) · \(formatter.string(from: city.firstVisit, to: city.lastVisit))"
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { recordPendingDeletion != nil },
            set: { if !$0 { recordPendingDeletion = nil } }
        )
    }
}

/// Cities of the home country behind the "My country" pill (C118):
/// most cups first, tap pushes the city sheet body.
struct MyCountryCitiesSheet: View {

    let viewModel: GeoMapTabViewModel
    let catalogs: AppCatalogs
    let makeEditRecord: (@MainActor (Record) -> AddRecordViewModel)?
    var locale: Locale = .current

    var body: some View {
        let summary = viewModel.citySummary
        NavigationStack {
            List {
                Section {
                    ForEach(summary.cities) { city in
                        NavigationLink(value: city.id) {
                            HStack {
                                Text(verbatim: city.name)
                                    .foregroundStyle(Color.app.textPrimary)
                                Spacer(minLength: AppSpacing.sm)
                                Text("geoMap.country.cups \(city.cupsCount)")
                                    .font(.app.subheadline)
                                    .foregroundStyle(Color.app.textSecondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                } footer: {
                    if summary.unassignedCount > 0 {
                        Text("geoMap.myCountry.unassigned \(summary.unassignedCount)")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.app.backgroundSecondary)
            .navigationTitle(Text(verbatim: countryTitle(summary.countryCode)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.isCityListPresented = false
                    } label: {
                        Text("common.done").fontWeight(.semibold)
                    }
                }
            }
            .navigationDestination(for: String.self) { id in
                CityDetailView(
                    cityID: id,
                    viewModel: viewModel,
                    catalogs: catalogs,
                    makeEditRecord: makeEditRecord,
                    locale: locale
                )
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func countryTitle(_ code: String) -> String {
        let name = locale.localizedString(forRegionCode: code) ?? code
        guard let flag = Self.flag(for: code) else { return name }
        return "\(flag) \(name)"
    }

    private static func flag(for code: String) -> String? {
        let upper = code.uppercased()
        guard upper.count == 2, upper.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        var scalars = String.UnicodeScalarView()
        for scalar in upper.unicodeScalars {
            guard let regional = UnicodeScalar(127_397 + scalar.value) else { return nil }
            scalars.append(regional)
        }
        return String(scalars)
    }
}

/// Top pill of the "My country" mode: "Explored N cities · M cups".
struct MyCountryPill: View {

    let summary: GeoMapCitySummary
    let onTap: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onTap()
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "building.2")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                Text(verbatim: title)
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.app.textSecondary)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.sm)
            .frame(minHeight: 44)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(Color.app.borderSubtle.opacity(0.6), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.10), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityHint("geoMap.myCountry.pill.a11y.hint")
    }

    private var title: String {
        let cities = String(localized: "geoMap.myCountry.pill.cities \(summary.cities.count)")
        let cups = String(localized: "geoMap.country.cups \(summary.cupsCount)")
        return "\(cities) · \(cups)"
    }
}

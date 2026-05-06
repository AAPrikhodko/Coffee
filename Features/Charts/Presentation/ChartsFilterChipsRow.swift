import SwiftUI

/// Strip of pills above the chart that surfaces the user's active
/// `ChartsFilter`s.
///
/// In C43 the strip is mostly empty — the only path that populates
/// `activeFilters` today is the `ChartsPreferences` blob loaded on
/// `start()`. C47 ships drill-down filters (tap a row in the list →
/// `applyFilter`) and the strip starts to fill up; C47 also adds the
/// long-press contextMenu (Replace / Remove). For now each chip
/// shows an `×` button that calls back into the view-model.
///
/// Why a horizontal `ScrollView`
/// -----------------------------
///
/// Apple-native multi-chip strips (Mail filters, Music search
/// chips) all scroll horizontally. With three filter axes max
/// (drinkType / country / city) two chips fit on most phones, the
/// third forces a scroll on small devices and accessibility text
/// sizes. `.scrollIndicators(.hidden)` keeps the visual quiet —
/// the count is small enough that the user never gets lost.
struct ChartsFilterChipsRow: View {

    let filters: [ChartsFilter]
    let resolver: ChartsFilterDisplayResolver
    let onRemove: (ChartsFilter) -> Void

    var body: some View {
        if filters.isEmpty {
            EmptyView()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.sm) {
                    ForEach(filters) { filter in
                        chip(for: filter)
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
            }
        }
    }

    @ViewBuilder
    private func chip(for filter: ChartsFilter) -> some View {
        let display = resolver.display(filter)
        Button {
            onRemove(filter)
        } label: {
            HStack(spacing: AppSpacing.xs) {
                if let leading = display.leading {
                    Text(leading)
                        .font(.app.subheadline)
                }
                Text(display.title)
                    .font(.app.subheadline)
                    .lineLimit(1)
                Image(app: .close)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
            }
            .padding(.vertical, AppSpacing.sm)
            .padding(.horizontal, AppSpacing.md)
            .foregroundStyle(Color.app.textOnBrand)
            .background(AppShape.pill.fill(Color.app.brandPrimary))
        }
        .buttonStyle(.plain)
        .contentShape(AppShape.pill)
        .accessibilityLabel(Text(display.accessibilityLabel))
        .accessibilityHint(Text("charts.filter.remove.hint"))
    }
}

// MARK: - ChartsFilterDisplayResolver

/// Resolves a `ChartsFilter` (kind + stable id) to display strings —
/// emoji/icon prefix, title, and a full accessibility sentence.
///
/// Keeps `ChartsFilterChipsRow` decoupled from `AppCatalogs` and
/// custom-drink repositories: the view-model assembles a resolver
/// from whatever sources it has and hands it in. Tests construct
/// resolvers with hand-crafted dictionaries.
public struct ChartsFilterDisplayResolver: Sendable {

    public struct Display: Equatable, Sendable {
        public let leading: String?
        public let title: String
        public let accessibilityLabel: String

        public init(leading: String? = nil, title: String, accessibilityLabel: String) {
            self.leading = leading
            self.title = title
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public let display: @Sendable (ChartsFilter) -> Display

    public init(display: @escaping @Sendable (ChartsFilter) -> Display) {
        self.display = display
    }

    /// Default resolver wired to the system catalog + user
    /// repositories. The view-model is the only caller in C43 —
    /// builds a resolver via this factory so the strip renders
    /// emojis for custom drinks, country flags for countries, and
    /// raw city names for cities.
    @MainActor
    public static func live(
        appCatalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        locale: Locale = .current
    ) -> ChartsFilterDisplayResolver {
        // Snapshot the inputs into immutable maps so the closure
        // is `@Sendable`-safe and doesn't re-derive on every chip
        // render.
        let systemDrinks: [String: CatalogDrinkType] = appCatalogs.drinkTypes
            .reduce(into: [:]) { $0[$1.id] = $1 }
        let customDrinks: [String: UserDrinkType] = customDrinkTypes
            .reduce(into: [:]) { $0[$1.id.uuidString] = $1 }

        return ChartsFilterDisplayResolver { filter in
            switch filter.kind {
            case .drinkType:
                if let system = systemDrinks[filter.value] {
                    return Display(
                        leading: nil,
                        title: system.displayName,
                        accessibilityLabel: system.displayName
                    )
                }
                if let custom = customDrinks[filter.value] {
                    return Display(
                        leading: custom.emoji,
                        title: custom.name,
                        accessibilityLabel: custom.name
                    )
                }
                return Display(
                    leading: nil,
                    title: filter.value,
                    accessibilityLabel: filter.value
                )

            case .country:
                let flag = countryFlag(for: filter.value)
                let name = locale.localizedString(forRegionCode: filter.value) ?? filter.value
                return Display(
                    leading: flag,
                    title: name,
                    accessibilityLabel: name
                )

            case .city:
                return Display(
                    leading: nil,
                    title: filter.value,
                    accessibilityLabel: filter.value
                )
            }
        }
    }

    // MARK: - Helpers

    /// Maps an ISO 3166-1 alpha-2 country code to its regional-
    /// indicator flag emoji ("US" → 🇺🇸). Returns `nil` when the
    /// input isn't 2 ASCII letters — defensive against legacy or
    /// hand-typed values.
    private static func countryFlag(for code: String) -> String? {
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
}

import SwiftUI
import TipKit

/// Strip of pills above the chart.
///
/// **C46** folded the period chip in here as the first, always-
/// visible pill — replacing the standalone `ChartsPeriodNavHeader`.
/// The period chip is non-removable (no `×`); a `chevron.down`
/// trailing glyph signals "tap to open picker". The arrow nav was
/// dropped because the picker sheet covers most period changes
/// today, and the carousel (C48) will replace stepping for
/// adjacent periods later.
///
/// Subsequent pills come from `activeFilters` and are removable
/// (each has the `×` glyph). Tapping the body of a non-period chip
/// removes the filter outright; long-press contextMenu (Replace /
/// Remove) is a future polish.
///
/// Why a horizontal `ScrollView`
/// -----------------------------
///
/// Apple-native multi-chip strips (Mail filters, Music search
/// chips) all scroll horizontally. With four pills max (period +
/// up to three filter axes) two or three fit on most phones, the
/// fourth forces a scroll on small devices and accessibility text
/// sizes. `.scrollIndicators(.hidden)` keeps the visual quiet —
/// the count is small enough that the user never gets lost.
struct ChartsFilterChipsRow: View {

    let periodPresentation: ChartsPeriod.ChipPresentation
    let filters: [ChartsFilter]
    let resolver: ChartsFilterDisplayResolver
    let onTapPeriod: () -> Void
    let onRemove: (ChartsFilter) -> Void
    var periodTip: (any Tip)? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                periodChip
                    .coffeeTip(periodTip, arrowEdge: .top)
                ForEach(filters) { filter in
                    chip(for: filter)
                }
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    // MARK: - Period chip (always first, non-removable)

    @ViewBuilder
    private var periodChip: some View {
        Button(action: onTapPeriod) {
            HStack(spacing: AppSpacing.xs) {
                periodTitleText
                Image(app: .chevronDown)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
            }
            .padding(.vertical, AppSpacing.xs)
            .padding(.horizontal, AppSpacing.sm)
            .foregroundStyle(Color.app.textOnBrand)
            .background(AppShape.pill.fill(Color.app.brandPrimary))
        }
        .buttonStyle(.plain)
        .contentShape(AppShape.pill)
        .accessibilityHint(Text("charts.period.openSheet.hint"))
    }

    /// **C48 polish v1 — anim F:** the chip text cross-fades on
    /// period change instead of replacing instantly. The pill
    /// itself stays put (same brand background, same shape) —
    /// only the inner label fades. Reads as a polite "the value
    /// updated" beat that catches the eye after carousel
    /// settle / period-sheet apply, without competing with the
    /// hero number's tick-up.
    @ViewBuilder
    private var periodTitleText: some View {
        Group {
            switch periodPresentation {
            case .localizedKey(let key):
                Text(LocalizedStringKey(key))
                    .font(.app.subheadline)
                    .lineLimit(1)
            case .literal(let value):
                Text(value)
                    .font(.app.subheadline)
                    .lineLimit(1)
                    .monospacedDigit()
            }
        }
        .id(presentationKey)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.25), value: presentationKey)
    }

    /// Stable identity for the title text. We can't `.id(...)` the
    /// presentation case directly (`ChipPresentation` is an enum
    /// with associated values; identity is meant to flip on
    /// content change). Mapping into a `String` discriminator
    /// gives `Group.id` a clean trigger for the cross-fade.
    private var presentationKey: String {
        switch periodPresentation {
        case .localizedKey(let key): return "k:\(key)"
        case .literal(let v):        return "v:\(v)"
        }
    }

    // MARK: - Filter chips (removable)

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
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.app.textOnBrand.opacity(0.85))
            }
            .padding(.vertical, AppSpacing.xs)
            .padding(.horizontal, AppSpacing.sm)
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
    /// `cityNames` (city id → display name, C132) for cities.
    @MainActor
    public static func live(
        appCatalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType],
        cityNames: [String: String] = [:],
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
                // A deleted custom drink: records keep its UUID.
                let unknown = String(localized: "charts.records.row.unknownDrink", locale: locale)
                return Display(
                    leading: nil,
                    title: unknown,
                    accessibilityLabel: unknown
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
                // A city gone from the records leaves its id
                // ("FR:paris"); show the name part rather than the key.
                let name = cityNames[filter.value]
                    ?? filter.value.split(separator: ":", maxSplits: 1).last.map(String.init)
                    ?? filter.value
                return Display(
                    leading: nil,
                    title: name,
                    accessibilityLabel: name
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

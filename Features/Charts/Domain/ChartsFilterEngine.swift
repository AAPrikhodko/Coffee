import Foundation

/// Pure rules over the `[ChartsFilter]` state — what's available to
/// group by, what happens when the user taps a row, what cascades
/// when a chip is removed.
///
/// Every method is `static`, value-in/value-out: tests call them
/// directly, and the view-model passes its current `activeFilters`
/// through them between user actions. There is no shared mutable
/// state here — composing actions ("apply X, then ask what to group
/// by next") is just function composition.
///
/// Cascade rules
/// -------------
///
/// 1. `applyingFilter(_:to:)` enforces "at most one filter per kind":
///    a new filter of an already-filtered kind **replaces** the old
///    one. This matches the future "Replace" context-menu in C47 and
///    avoids the legacy bug where `applyingFilter` could append
///    `[country: US, country: RU]` despite the UI never showing two
///    country chips.
///
/// 2. `removingFilter(_:from:)` cascades **country → city**: removing
///    the country filter also drops any city filter, because the
///    city filter without a country filter is meaningless (cities
///    aren't unique across countries). No other cascades — drink
///    type and country/city are independent axes.
///
/// 3. `availableGroupBys(activeFilters:)` hides any group-by whose
///    kind already has an active filter, plus a special-case for
///    city: shown only when **exactly one** country filter is
///    active and no city filter yet — a city group across multiple
///    countries would mix Springfield, IL with Springfield, MO.
///
/// 4. `nextGroupBy(after:activeFilters:)` advances to the first
///    available group-by that isn't `current`. The use-case is
///    "user just tapped a drink-type row — show country next" and
///    similar. If there's only one available option (or none), we
///    return `nil`: the UI then renders the "no more grouping
///    options" empty state.
public enum ChartsFilterEngine {

    // MARK: - availableGroupBys

    /// Returns the group-by options the user can pick right now,
    /// in the order `ChartsGroupBy.allCases` declares them.
    public static func availableGroupBys(activeFilters: [ChartsFilter]) -> [ChartsGroupBy] {
        let activeKinds = Set(activeFilters.map(\.kind))
        let countryFilterCount = activeFilters.filter { $0.kind == .country }.count
        let hasCityFilter = activeFilters.contains { $0.kind == .city }

        var result: [ChartsGroupBy] = []
        if !activeKinds.contains(.drinkType) {
            result.append(.drinkType)
        }
        if !activeKinds.contains(.country) {
            result.append(.country)
        }
        // City availability is conditional on the surrounding country
        // filter (see rule 3 in the type-level doc).
        if countryFilterCount == 1 && !hasCityFilter {
            result.append(.city)
        }
        return result
    }

    // MARK: - applyingFilter / removingFilter

    /// Returns a new filter list with `filter` applied, replacing
    /// any same-kind filter that was previously active.
    /// Empty / whitespace `value`s are dropped — they'd produce a
    /// degenerate "filter on nothing" chip otherwise.
    public static func applyingFilter(
        _ filter: ChartsFilter,
        to activeFilters: [ChartsFilter]
    ) -> [ChartsFilter] {
        let trimmed = filter.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return activeFilters }

        var result = activeFilters.filter { $0.kind != filter.kind }
        result.append(filter)
        return result
    }

    /// Returns a new filter list with `filter` removed. Cascades:
    /// removing a country filter also strips any city filters.
    public static func removingFilter(
        _ filter: ChartsFilter,
        from activeFilters: [ChartsFilter]
    ) -> [ChartsFilter] {
        var result = activeFilters.filter { $0 != filter }
        if filter.kind == .country {
            result.removeAll { $0.kind == .city }
        }
        return result
    }

    // MARK: - normaliseFilters

    /// Cleans up an externally-supplied filter list (typically read
    /// back from persistence) so the rest of the engine can rely on
    /// its invariants:
    ///
    /// 1. At most one filter per kind (the same rule
    ///    `applyingFilter` enforces — duplicates are collapsed
    ///    last-wins, mirroring how the user would have produced the
    ///    state interactively).
    /// 2. Empty / whitespace values dropped — they'd render as
    ///    "filter on nothing" chips.
    /// 3. A city filter is only meaningful with exactly one country
    ///    filter; otherwise it's stripped to keep the chip strip
    ///    consistent with `availableGroupBys`.
    public static func normaliseFilters(
        _ filters: [ChartsFilter]
    ) -> [ChartsFilter] {
        var result: [ChartsFilter] = []
        for filter in filters {
            result = applyingFilter(filter, to: result)
        }
        let countryFilterCount = result.filter { $0.kind == .country }.count
        if countryFilterCount != 1 {
            result.removeAll { $0.kind == .city }
        }
        return result
    }

    // MARK: - nextGroupBy / resolvedGroupBy

    /// Picks the next group-by after `current` to advance to —
    /// typically called right after `applyingFilter(...)` to
    /// surface a new axis to drill into. Returns `nil` when the
    /// only remaining option is `current` itself, or when there
    /// are no available group-bys at all (terminal "all three
    /// filters active" state).
    public static func nextGroupBy(
        after current: ChartsGroupBy,
        activeFilters: [ChartsFilter]
    ) -> ChartsGroupBy? {
        let available = availableGroupBys(activeFilters: activeFilters)
        return available.first(where: { $0 != current })
    }

    /// Resolves the group-by the UI should display when its current
    /// pick is no longer available (e.g. `current = .country` but
    /// the user just applied a country filter, so `.country` is
    /// hidden). Returns the first available option or `nil` when
    /// the set is empty.
    public static func resolvedGroupBy(
        preferring preferred: ChartsGroupBy,
        activeFilters: [ChartsFilter]
    ) -> ChartsGroupBy? {
        let available = availableGroupBys(activeFilters: activeFilters)
        if available.contains(preferred) { return preferred }
        return available.first
    }
}

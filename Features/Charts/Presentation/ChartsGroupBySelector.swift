import SwiftUI

/// Pill-with-menu selector for the active `ChartsGroupBy` axis.
///
/// Pattern is Apple Health's "Day · Apr 30 ⌄" / "View by …" header
/// pill: a soft surface-raised pill with the current selection
/// inline, a `chevron.down` glyph trailing, and a tap-to-open menu
/// listing the available options with a checkmark on the active one.
///
/// Why pill + menu, not segmented control
/// --------------------------------------
///
/// `availableGroupBys` is **dynamic** — `.city` only joins the list
/// once the user has filtered to a single country (per
/// `ChartsFilterEngine.availableGroupBys` rule 3). A segmented
/// control would have to grow / shrink to match, which both looks
/// jumpy and disorients the muscle memory of "the third tab is
/// city". The menu always shows the same trigger and only the menu
/// content adapts.
///
/// Selection state is owned by `ChartsViewModel`. We pass the
/// current `groupBy`, the `availableGroupBys` snapshot, and a
/// callback the menu calls when the user taps an option. The VM
/// then runs through `ChartsFilterEngine.resolvedGroupBy(...)`
/// inside `setGroupBy(_:)`, which makes the binding's
/// "set" path safe even if the option somehow becomes unavailable
/// between menu open and tap.
struct ChartsGroupBySelector: View {

    let groupBy: ChartsGroupBy
    let availableGroupBys: [ChartsGroupBy]
    let onSelect: (ChartsGroupBy) -> Void

    /// True when the user has applied enough filters that no other
    /// axis remains to switch to (`availableGroupBys.count <= 1`).
    /// In that state we render a static, greyed-out pill instead of
    /// a tappable menu — same slot, same width, just disabled. The
    /// pattern matches Apple Health's `View by` header when only
    /// one option is left: it stays visible but stops being
    /// interactive, so layout doesn't jump and discoverability
    /// stays intact.
    private var isExhausted: Bool {
        availableGroupBys.count <= 1
    }

    var body: some View {
        if isExhausted {
            disabledPill
                .accessibilityLabel(Text("charts.groupBy.exhausted.label"))
        } else {
            menu
        }
    }

    private var menu: some View {
        Menu {
            Picker(
                selection: Binding(
                    get: { groupBy },
                    set: { onSelect($0) }
                ),
                label: Text("charts.groupBy.label")
            ) {
                ForEach(availableGroupBys, id: \.self) { option in
                    Label(option.titleKey, systemImage: option.iconName)
                        .tag(option)
                }
            }
        } label: {
            pillLabel
        }
        .accessibilityHint(Text("charts.groupBy.menu.hint"))
    }

    private var pillLabel: some View {
        HStack(spacing: AppSpacing.xs) {
            Text("charts.groupBy.label")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
            Text(groupBy.titleKey)
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
            Image(app: .chevronDown)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(AppShape.pill.fill(Color.app.surfaceRaised))
        .overlay(AppShape.pill.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .contentShape(AppShape.pill)
    }

    private var disabledPill: some View {
        HStack(spacing: AppSpacing.xs) {
            Text("charts.groupBy.exhausted")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(AppShape.pill.fill(Color.app.backgroundSecondary))
        .overlay(AppShape.pill.stroke(Color.app.borderSubtle.opacity(0.6), lineWidth: 0.5))
        .contentShape(AppShape.pill)
    }
}

// MARK: - ChartsGroupBy presentation metadata

extension ChartsGroupBy {

    /// Localized name shown in the pill label and the menu rows.
    var titleKey: LocalizedStringKey {
        switch self {
        case .drinkType: return "charts.groupBy.drinkType"
        case .country:   return "charts.groupBy.country"
        case .city:      return "charts.groupBy.city"
        }
    }

    /// SF Symbol used as the leading icon inside the menu rows.
    /// Sticks to the same iconography family the measure switcher
    /// uses (`cup.and.saucer.fill`) so the visual language stays
    /// consistent across Charts.
    var iconName: String {
        switch self {
        case .drinkType: return "cup.and.saucer.fill"
        case .country:   return "globe"
        case .city:      return "building.2.fill"
        }
    }
}

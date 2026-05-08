import SwiftUI

/// Segmented control for picking the active measure (Spent / Cups /
/// Liters) under the chart hero.
///
/// Uses Apple's native `Picker(.segmented)` — selection animation,
/// haptic, accessibility traits, dynamic type all come for free.
/// `.tint(Color.app.brandPrimary)` colours the selected segment with
/// the brand colour, matching the rest of the app's interactive
/// surfaces (filter chips, primary buttons, paywall CTAs).
///
/// Each segment is rendered as a `Label`: SF Symbol for
/// glanceability + localised text for explicit labelling. Apple's
/// segmented Picker shrinks to icon-only when horizontal space is
/// tight (small phones, accessibility text sizes), keeping the
/// component layout-stable across screen sizes.
struct ChartsMeasureSwitcher: View {
    @Binding var measure: ChartsMeasure
    /// Optional callback fired when the user picks a new measure.
    /// The view-model setter (`setMeasure`) does the actual work
    /// (recompute + persist); the binding is kept as the source of
    /// truth so SwiftUI animates the selection naturally.
    let onChange: (ChartsMeasure) -> Void

    init(
        measure: Binding<ChartsMeasure>,
        onChange: @escaping (ChartsMeasure) -> Void = { _ in }
    ) {
        self._measure = measure
        self.onChange = onChange
    }

    var body: some View {
        Picker("charts.measure.picker", selection: $measure) {
            ForEach(ChartsMeasure.allCases, id: \.self) { measure in
                // Compound label keeps VoiceOver text intact while
                // `.labelStyle(.iconOnly)` reduces the visible
                // segment content to just the SF Symbol — this is
                // the polish-v2 D6 behaviour: icons-only segmented
                // control, leaving a clear horizontal slot on the
                // right for the chart-type toggle landing in C47.
                Label(measure.titleKey, systemImage: measure.iconName)
                    .labelStyle(.iconOnly)
                    .tag(measure)
            }
        }
        .pickerStyle(.segmented)
        .tint(Color.app.brandPrimary)
        .onChange(of: measure) { _, newValue in
            onChange(newValue)
        }
    }
}

// MARK: - ChartsMeasure UI metadata

extension ChartsMeasure {
    /// Localised title shown in the segmented picker.
    var titleKey: LocalizedStringKey {
        switch self {
        case .spent:  return "charts.measure.spent"
        case .cups:   return "charts.measure.cups"
        case .liters: return "charts.measure.liters"
        }
    }

    /// SF Symbol used as the segmented-picker glyph. Picked for
    /// glanceability — `.spent` reads as money universally,
    /// `.cups` reuses the same coffee-cup glyph the brand uses,
    /// `.liters` reads as a drop / fluid.
    var iconName: String {
        switch self {
        case .spent:  return "creditcard.fill"
        case .cups:   return "cup.and.saucer.fill"
        case .liters: return "drop.fill"
        }
    }
}

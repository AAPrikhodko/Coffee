import SwiftUI

/// Bottom sheet that explains a delta tag in plain language.
///
/// Triggered by tapping the soft delta tag in the hero card
/// ("↑ 250 чашек"). The tag itself is intentionally compact —
/// users want **why** that number appeared, and on a small font
/// the inline "vs 1-7 April" context only adds noise. The sheet
/// expands the same delta into a sentence with subject, period,
/// and a short description of what's being compared.
///
/// Layout (top → bottom):
///
/// ```
///  ┌──────────────────────────────────────┐
///  │       Траты за месяц выросли         │   <- title (combined per-locale grammar)
///  │                                      │
///  │            ↓ 610 034 ₽               │   <- big absolute delta
///  │                                      │
///  │  Показываем как изменилось значение  │
///  │  между выбранным периодом и предыд.  │   <- description (period-agnostic)
///  │                                      │
///  │           [   Понятно   ]            │   <- dismiss CTA
///  └──────────────────────────────────────┘
/// ```
///
/// Localisation rule
/// -----------------
///
/// Title is a single key per direction (`charts.delta.sheet.title.up %@ %@`
/// / `.down %@ %@`) with two positional substitutions —
/// **subject** ("Траты"/"Cups"/etc.) and **period phrase** ("за
/// месяц"/"this month"/etc.). Each language uses its own word
/// order via `%1$@` / `%2$@`, baking the verb agreement into the
/// template. Subject + period strings are themselves localised
/// keys, looked up via `String(localized:)` and passed as
/// substitution arguments.
///
/// Description is intentionally **measure-agnostic and
/// period-agnostic** — one short sentence covers every case.
/// It's the explainer sentence, not the headline; precision
/// belongs in the title.
struct ChartsDeltaInfoSheet: View {

    let measure: ChartsMeasure
    let direction: ChartsDelta.Direction
    let period: ChartsPeriod
    let absoluteValueText: String
    let absoluteSuffixText: String?
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.lg) {
            Text(titleStringKey)
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            bigValue

            Text("charts.delta.sheet.description")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            AppButton(
                "charts.delta.sheet.dismiss",
                variant: .primary,
                size: .medium,
                action: onDismiss
            )
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.xl)
        .padding(.bottom, AppSpacing.lg)
        .frame(maxWidth: .infinity)
        .presentationDetents([.fraction(0.36), .medium])
        .presentationBackground(Color.app.sheetBackground)
        .presentationDragIndicator(.visible)
    }

    // MARK: - Pieces

    private var bigValue: some View {
        let arrow = direction == .up ? "arrow.up.right" : "arrow.down.right"
        let tint = direction == .up ? Color.app.success : Color.app.error
        return HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Image(systemName: arrow)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(tint.opacity(0.9))
            Text(absoluteValueText)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let suffix = absoluteSuffixText {
                Text(suffix)
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
    }

    // MARK: - Strings

    /// Builds the title key with two positional substitutions —
    /// subject + period phrase. We resolve both inner keys via
    /// `String(localized:)` so they read in the user's locale,
    /// then hand them to the outer `LocalizedStringKey`
    /// interpolation, which produces the `%@ %@` format under
    /// the hood.
    private var titleStringKey: LocalizedStringKey {
        let subject = String(localized: subjectStringKey)
        let periodPhrase = String(localized: periodStringKey)
        switch direction {
        case .up:
            return "charts.delta.sheet.title.up \(subject) \(periodPhrase)"
        case .down:
            return "charts.delta.sheet.title.down \(subject) \(periodPhrase)"
        }
    }

    /// Subject noun for the active measure (capitalised — it's
    /// the title's first word). "Траты" / "Spending", etc.
    private var subjectStringKey: String.LocalizationValue {
        switch measure {
        case .spent:  return "charts.delta.sheet.subject.spent"
        case .cups:   return "charts.delta.sheet.subject.cups"
        case .liters: return "charts.delta.sheet.subject.liters"
        }
    }

    /// Period phrase ("за месяц"/"this month"/etc.) — one of five
    /// tokens. `.custom` and any forward-compatible preset map to
    /// the generic "за период" / "this period".
    private var periodStringKey: String.LocalizationValue {
        switch period {
        case .thisWeek:  return "charts.delta.sheet.period.thisWeek"
        case .thisMonth: return "charts.delta.sheet.period.thisMonth"
        case .thisYear:  return "charts.delta.sheet.period.thisYear"
        case .allTime:   return "charts.delta.sheet.period.allTime"
        case .custom:    return "charts.delta.sheet.period.custom"
        }
    }
}

import SwiftUI

/// Period navigation header: ←  Apr 2026  → with the current period
/// title centred between two chevron buttons.
///
/// Why the chevrons live here (not on the chart card)
/// --------------------------------------------------
///
/// The kickoff settled on **arrow-nav + edge-peek**: the chevrons
/// drive period changes, the 8 pt strips on either side of the chart
/// merely *hint* that adjacent periods exist. Putting the buttons
/// here (above the card, hugging the title) means a) thumbs reach
/// them naturally without dancing around chart content, b) tap zones
/// are big and named in VoiceOver, c) the chart card itself stays a
/// quiet visual centre of mass.
///
/// The centre title is rendered as a non-tappable label in C43;
/// `onTapTitle` is reserved for **C44** which ships the Period
/// sheet — the wrapper passes `{}` until then. Keeping the parameter
/// in the API now means C44 is a one-line hookup.
struct ChartsPeriodNavHeader: View {

    let presentation: ChartsPeriod.ChipPresentation
    let canGoPrev: Bool
    let canGoNext: Bool
    let onPrev: () -> Void
    let onNext: () -> Void
    let onTapTitle: () -> Void

    init(
        presentation: ChartsPeriod.ChipPresentation,
        canGoPrev: Bool,
        canGoNext: Bool,
        onPrev: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onTapTitle: @escaping () -> Void = {}
    ) {
        self.presentation = presentation
        self.canGoPrev = canGoPrev
        self.canGoNext = canGoNext
        self.onPrev = onPrev
        self.onNext = onNext
        self.onTapTitle = onTapTitle
    }

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            chevronButton(
                icon: .chevronLeft,
                accessibilityKey: "charts.period.previous",
                isEnabled: canGoPrev,
                action: onPrev
            )

            Spacer(minLength: 0)

            titleLabel
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            chevronButton(
                icon: .chevronRight,
                accessibilityKey: "charts.period.next",
                isEnabled: canGoNext,
                action: onNext
            )
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
    }

    // MARK: - Components

    @ViewBuilder
    private var titleLabel: some View {
        Button(action: onTapTitle) {
            switch presentation {
            case .localizedKey(let key):
                Text(LocalizedStringKey(key))
                    .font(.app.title2)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            case .literal(let value):
                Text(value)
                    .font(.app.title2)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .monospacedDigit()
            }
        }
        .buttonStyle(.plain)
    }

    private func chevronButton(
        icon: AppIcon,
        accessibilityKey: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(app: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(
                    isEnabled
                        ? Color.app.textPrimary
                        : Color.app.textTertiary
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityKey)
    }
}

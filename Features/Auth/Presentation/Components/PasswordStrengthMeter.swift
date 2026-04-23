import SwiftUI

/// Three-segment meter that reflects `PasswordValidator.strength(_:)`.
///
/// Empty input renders as three muted segments; any non-empty password
/// paints at least one segment so users get immediate affordance feedback.
/// The label beside the bars is localized and describes the tier.
struct PasswordStrengthMeter: View {
    let strength: PasswordStrength
    let isVisible: Bool

    private let totalSegments = 3

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            HStack(spacing: 4) {
                ForEach(0..<totalSegments, id: \.self) { index in
                    Capsule()
                        .fill(color(for: index))
                        .frame(height: 4)
                        .animation(.easeOut(duration: 0.2), value: strength)
                }
            }
            .frame(maxWidth: .infinity)

            Text(labelKey)
                .font(.app.footnote)
                .fontWeight(.medium)
                .foregroundStyle(labelColor)
                .monospacedDigit()
                .frame(minWidth: 56, alignment: .trailing)
        }
        .opacity(isVisible ? 1 : 0)
        .animation(.easeInOut(duration: 0.15), value: isVisible)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(labelKey))
    }

    // MARK: - Appearance

    private func color(for index: Int) -> Color {
        let filled = strength.rawValue
        guard index < filled else { return Color.app.borderSubtle }
        switch strength {
        case .weak:   return Color.app.error
        case .fair:   return Color.app.warning
        case .good:   return Color.app.info
        case .strong: return Color.app.success
        }
    }

    private var labelKey: LocalizedStringKey {
        switch strength {
        case .weak:   return "auth.field.password.strength.weak"
        case .fair:   return "auth.field.password.strength.fair"
        case .good:   return "auth.field.password.strength.good"
        case .strong: return "auth.field.password.strength.strong"
        }
    }

    private var labelColor: Color {
        switch strength {
        case .weak:   return Color.app.error
        case .fair:   return Color.app.warning
        case .good:   return Color.app.info
        case .strong: return Color.app.success
        }
    }
}

#if DEBUG
#Preview("Strength tiers") {
    VStack(alignment: .leading, spacing: AppSpacing.md) {
        ForEach(PasswordStrength.allCases, id: \.self) { s in
            PasswordStrengthMeter(strength: s, isVisible: true)
        }
    }
    .padding()
    .background(Color.app.background)
}
#endif

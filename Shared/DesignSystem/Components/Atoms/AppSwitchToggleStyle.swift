import SwiftUI

/// 2026-12-20: the system switch keeps a white thumb, which melts into
/// the cream "on" track in the dark theme. Same shape and size as the
/// system switch; the thumb is dark in the dark theme, white in light.
public struct AppSwitchToggleStyle: ToggleStyle {

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: AppSpacing.sm) {
            configuration.label
            Capsule()
                .fill(configuration.isOn ? Color.app.brandPrimary : offTrack)
                .overlay(
                    Capsule().strokeBorder(Color.app.textTertiary.opacity(configuration.isOn ? 0 : 0.25), lineWidth: 1)
                )
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(thumbColor(isOn: configuration.isOn))
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .padding(2)
                }
                .opacity(isEnabled ? 1 : 0.5)
                .animation(.snappy(duration: 0.2), value: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
                .sensoryFeedback(.selection, trigger: configuration.isOn)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(Text(configuration.isOn ? "1" : "0"))
        .accessibilityAction { configuration.isOn.toggle() }
    }

    /// Light: the system's grey track, so the white thumb shows.
    private var offTrack: Color {
        colorScheme == .dark ? Color.app.surfaceRaised : Color.black.opacity(0.12)
    }

    private func thumbColor(isOn: Bool) -> Color {
        guard colorScheme == .dark else { return .white }
        return isOn ? Color.app.background : Color.app.textSecondary
    }
}

public extension ToggleStyle where Self == AppSwitchToggleStyle {
    static var app: AppSwitchToggleStyle { AppSwitchToggleStyle() }
}

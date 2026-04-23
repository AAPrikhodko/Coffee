//
//  AppButton.swift
//  Coffee — Design System • Atoms
//
//  The one and only button component in product UI. Variants map to the
//  intent ladder from Apple HIG: primary → secondary → tertiary → destructive.
//  Sizes are controlled explicitly instead of relying on Dynamic Type so
//  that CTAs on onboarding / paywall remain visually dominant.
//

import SwiftUI

public struct AppButton: View {

    // MARK: Types

    public enum Variant: Sendable {
        /// Solid filled button for the single most important action on screen.
        case primary
        /// Outlined button for supporting actions on the same screen.
        case secondary
        /// Text-only button for low-emphasis actions (e.g. "Skip", "Learn more").
        case tertiary
        /// Destructive action (delete, sign out). Uses semantic error color.
        case destructive
    }

    public enum Size: Sendable {
        case small   // 36pt min height, caption font
        case medium  // 48pt min height, body font
        case large   // 56pt min height, headline font
    }

    // MARK: Input

    private let titleKey: LocalizedStringKey
    private let leadingIcon: AppIcon?
    private let trailingIcon: AppIcon?
    private let variant: Variant
    private let size: Size
    private let isLoading: Bool
    private let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled: Bool

    public init(
        _ titleKey: LocalizedStringKey,
        variant: Variant = .primary,
        size: Size = .medium,
        leadingIcon: AppIcon? = nil,
        trailingIcon: AppIcon? = nil,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.titleKey = titleKey
        self.variant = variant
        self.size = size
        self.leadingIcon = leadingIcon
        self.trailingIcon = trailingIcon
        self.isLoading = isLoading
        self.action = action
    }

    // MARK: View

    public var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.sm) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(foreground)
                        .transition(.opacity)
                } else {
                    if let leadingIcon {
                        Image(app: leadingIcon)
                            .imageScale(.medium)
                    }
                    Text(titleKey)
                        .font(font)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    if let trailingIcon {
                        Image(app: trailingIcon)
                            .imageScale(.medium)
                    }
                }
            }
            .foregroundStyle(foreground)
            .padding(.vertical, verticalPadding)
            .padding(.horizontal, horizontalPadding)
            .frame(minHeight: minHeight)
            .frame(maxWidth: .infinity)
            .background(background)
            .overlay(borderOverlay)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(AppButtonPressStyle())
        .disabled(isLoading)
        .opacity(isEnabled ? 1 : 0.5)
        .animation(.easeOut(duration: 0.15), value: isLoading)
        .accessibilityAddTraits(isLoading ? .updatesFrequently : [])
    }

    // MARK: Appearance tokens

    private var shape: RoundedRectangle {
        AppShape.md
    }

    private var minHeight: CGFloat {
        switch size {
        case .small:  return 36
        case .medium: return 48
        case .large:  return 56
        }
    }

    private var verticalPadding: CGFloat {
        switch size {
        case .small:  return AppSpacing.sm
        case .medium: return AppSpacing.md
        case .large:  return AppSpacing.lg
        }
    }

    private var horizontalPadding: CGFloat {
        switch size {
        case .small:  return AppSpacing.md
        case .medium: return AppSpacing.lg
        case .large:  return AppSpacing.xl
        }
    }

    private var font: Font {
        switch size {
        case .small:  return .app.subheadline
        case .medium: return .app.body
        case .large:  return .app.headline
        }
    }

    private var foreground: Color {
        switch variant {
        case .primary:     return Color.app.textOnBrand
        case .secondary:   return Color.app.brandPrimary
        case .tertiary:    return Color.app.brandPrimary
        case .destructive: return Color.app.error
        }
    }

    @ViewBuilder
    private var background: some View {
        switch variant {
        case .primary:
            shape.fill(Color.app.brandPrimary)
        case .secondary:
            shape.fill(Color.app.surfaceRaised)
        case .tertiary:
            Color.clear
        case .destructive:
            shape.fill(Color.app.error.opacity(0.12))
        }
    }

    @ViewBuilder
    private var borderOverlay: some View {
        switch variant {
        case .secondary:
            shape.stroke(Color.app.borderStrong, lineWidth: 1)
        case .destructive:
            shape.stroke(Color.app.error.opacity(0.3), lineWidth: 1)
        case .primary, .tertiary:
            EmptyView()
        }
    }
}

// MARK: - Convenience factories

public extension AppButton {
    static func primary(
        _ titleKey: LocalizedStringKey,
        size: Size = .medium,
        leadingIcon: AppIcon? = nil,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> AppButton {
        AppButton(titleKey, variant: .primary, size: size,
                  leadingIcon: leadingIcon, isLoading: isLoading, action: action)
    }

    static func secondary(
        _ titleKey: LocalizedStringKey,
        size: Size = .medium,
        leadingIcon: AppIcon? = nil,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> AppButton {
        AppButton(titleKey, variant: .secondary, size: size,
                  leadingIcon: leadingIcon, isLoading: isLoading, action: action)
    }

    static func tertiary(
        _ titleKey: LocalizedStringKey,
        size: Size = .medium,
        leadingIcon: AppIcon? = nil,
        trailingIcon: AppIcon? = nil,
        action: @escaping () -> Void
    ) -> AppButton {
        AppButton(titleKey, variant: .tertiary, size: size,
                  leadingIcon: leadingIcon, trailingIcon: trailingIcon, action: action)
    }

    static func destructive(
        _ titleKey: LocalizedStringKey,
        size: Size = .medium,
        leadingIcon: AppIcon? = nil,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> AppButton {
        AppButton(titleKey, variant: .destructive, size: size,
                  leadingIcon: leadingIcon, isLoading: isLoading, action: action)
    }
}

// MARK: - Press style

/// Gives buttons a subtle scale-down + dim on press. Applied by `AppButton`.
private struct AppButtonPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

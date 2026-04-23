//
//  AppToast.swift
//  Coffee — Design System • Molecules
//
//  Transient bottom-anchored snackbar. Typically wired to a global
//  `ErrorPresenter` / `Toast` queue — for now the view and modifier are
//  reusable stand-alone, and Phase 1 Commit #15 will hook them into the
//  app-wide presenter.
//

import SwiftUI

public struct AppToast: View {

    public enum Tone: Sendable {
        case neutral, success, warning, error
    }

    private let tone: Tone
    private let titleKey: LocalizedStringKey
    private let icon: AppIcon?

    public init(
        _ titleKey: LocalizedStringKey,
        tone: Tone = .neutral,
        icon: AppIcon? = nil
    ) {
        self.titleKey = titleKey
        self.tone = tone
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: AppSpacing.sm) {
            if let icon {
                Image(app: icon)
                    .foregroundStyle(foreground)
            }
            Text(titleKey)
                .font(.app.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(foreground)
                .lineLimit(2)
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.lg)
        .background(AppShape.pill.fill(background))
        .appShadow(.medium)
    }

    private var foreground: Color {
        switch tone {
        case .neutral: return Color.app.textOnBrand
        case .success: return Color.app.textOnBrand
        case .warning: return Color.app.textOnAccent
        case .error:   return Color.app.textOnBrand
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: return Color.app.brandPrimary
        case .success: return Color.app.success
        case .warning: return Color.app.warning
        case .error:   return Color.app.error
        }
    }
}

// MARK: - Modifier

public extension View {
    /// Overlay a transient toast at the bottom of the receiver. The caller
    /// controls the presentation state and auto-dismiss timing.
    ///
    /// ```swift
    /// RootView()
    ///     .appToast(isPresented: $showToast) {
    ///         AppToast("toast.saved", tone: .success, icon: .success)
    ///     }
    /// ```
    func appToast<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder toast: () -> Content
    ) -> some View {
        self.overlay(alignment: .bottom) {
            if isPresented.wrappedValue {
                toast()
                    .padding(.bottom, AppSpacing.xl)
                    .padding(.horizontal, AppSpacing.lg)
                    .transition(
                        .move(edge: .bottom).combined(with: .opacity)
                    )
                    .zIndex(1)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: isPresented.wrappedValue)
    }
}

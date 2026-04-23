//
//  LoadingOverlay.swift
//  Coffee — Design System • Molecules
//
//  Blocking loading overlay for long-running operations. Shows a spinner
//  and an optional status message over a semi-transparent background.
//  Use via `.appLoadingOverlay(isPresented:messageKey:)` on any view.
//

import SwiftUI

public struct LoadingOverlay: View {
    private let messageKey: LocalizedStringKey?

    public init(message: LocalizedStringKey? = nil) {
        self.messageKey = message
    }

    public var body: some View {
        ZStack {
            Color.app.background
                .opacity(0.7)
                .ignoresSafeArea()

            VStack(spacing: AppSpacing.md) {
                ProgressView()
                    .controlSize(.large)
                    .tint(Color.app.brandPrimary)
                if let messageKey {
                    Text(messageKey)
                        .font(.app.callout)
                        .foregroundStyle(Color.app.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(AppSpacing.xl)
            .background(AppShape.lg.fill(Color.app.surfaceElevated))
            .appShadow(.medium)
        }
        .transition(.opacity.animation(.easeOut(duration: 0.2)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("accessibility.loading"))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

public extension View {
    /// Overlay the receiver with a blocking loading spinner when `isPresented`
    /// is `true`. The underlying view is dimmed and non-interactive.
    func appLoadingOverlay(
        isPresented: Bool,
        message: LocalizedStringKey? = nil
    ) -> some View {
        self.overlay {
            if isPresented {
                LoadingOverlay(message: message)
                    .allowsHitTesting(true)
            }
        }
    }
}

//
//  AppCard.swift
//  Coffee — Design System • Atoms
//
//  Canonical card surface: raised background, continuous corners, soft
//  shadow. Exposed both as a View modifier (so arbitrary content can be
//  cardified) and as a concrete view for when the content is just a label.
//

import SwiftUI

public extension View {
    /// Wrap the view into a design-system card surface.
    ///
    /// ```swift
    /// VStack { ... }
    ///     .appCard(padding: AppSpacing.lg)
    /// ```
    func appCard(
        padding: CGFloat = AppSpacing.lg,
        elevation: AppShadow = .soft
    ) -> some View {
        self
            .padding(padding)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .appShadow(elevation)
    }
}

/// Tappable card. Falls back to a regular non-interactive card when
/// `action` is `nil`.
public struct AppCard<Content: View>: View {
    private let action: (() -> Void)?
    private let padding: CGFloat
    private let elevation: AppShadow
    private let content: Content

    public init(
        padding: CGFloat = AppSpacing.lg,
        elevation: AppShadow = .soft,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.elevation = elevation
        self.action = action
        self.content = content()
    }

    public var body: some View {
        if let action {
            Button(action: action) {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appCard(padding: padding, elevation: elevation)
            }
            .buttonStyle(.plain)
        } else {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(padding: padding, elevation: elevation)
        }
    }
}

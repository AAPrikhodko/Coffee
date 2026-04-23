//
//  AppShadows.swift
//  Coffee — Design System
//
//  Elevation tokens. Shadows in the Paper & Gold palette stay warm and
//  subtle — we use neutral black at low alpha so the effect fades out on
//  the ink-brown dark background, where elevation is communicated through
//  surface color instead. Never apply raw `.shadow(...)` in product UI;
//  always use one of these tokens via `.appShadow(.soft)`.
//

import SwiftUI

/// A named elevation style.
public struct AppShadow: Sendable, Hashable {
    public let color: Color
    public let radius: CGFloat
    public let x: CGFloat
    public let y: CGFloat

    public init(color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }
}

public extension AppShadow {
    /// Barely-there depth for default cards, list rows.
    static let soft = AppShadow(
        color: .black.opacity(0.04),
        radius: 8,
        y: 2
    )

    /// Raised sheets, selected / hovered cards, section headers on scroll.
    static let medium = AppShadow(
        color: .black.opacity(0.08),
        radius: 16,
        y: 4
    )

    /// Floating elements: FAB, pill overlays on the map, toast messages.
    static let strong = AppShadow(
        color: .black.opacity(0.12),
        radius: 24,
        y: 8
    )
}

public extension View {
    /// Apply a design-system elevation token.
    ///
    /// ```swift
    /// Card { ... }
    ///     .appShadow(.soft)
    /// ```
    func appShadow(_ shadow: AppShadow) -> some View {
        self.shadow(
            color: shadow.color,
            radius: shadow.radius,
            x: shadow.x,
            y: shadow.y
        )
    }
}

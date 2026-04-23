//
//  DrinkIcon.swift
//  Coffee — Design System
//
//  Rendering strategy for drink icons. The project ships six PNG imagesets
//  (Americano, Cappuccino, Espresso, Flat White, Latte, Macchiato) and two
//  seeded drinks added in Phase 0 (Mocha, Cortado) that fall back to a
//  tinted SF Symbol until bespoke artwork is commissioned.
//
//  Product code should not Image(...) a drink directly. Use `DrinkIconView`.
//  When Phase 2 introduces a data-driven `DrinkType` catalog, the view will
//  receive a token string from the catalog row and resolve it here.
//

import SwiftUI

/// Seeded drink icons. The raw value is also the catalog token that the
/// Phase 2 `DrinkType` struct will carry.
public enum DrinkIcon: String, CaseIterable, Sendable {
    case espresso
    case americano
    case cappuccino
    case latte
    case flatWhite   = "flat_white"
    case macchiato
    case mocha
    case cortado

    /// Name of the PNG imageset in `Assets.xcassets`. Nil when we rely on
    /// the SF Symbol fallback (Mocha, Cortado).
    public var imageAssetName: String? {
        switch self {
        case .espresso:   return "Espresso"
        case .americano:  return "Americano"
        case .cappuccino: return "Cappuccino"
        case .latte:      return "Latte"
        case .flatWhite:  return "Flat White"
        case .macchiato:  return "Macchiato"
        case .mocha, .cortado: return nil
        }
    }

    /// SF Symbol name used as a fallback (and as the authoritative source
    /// for Mocha / Cortado until PNG artwork is added).
    public var sfSymbolName: String {
        switch self {
        case .espresso, .americano:
            return "cup.and.saucer.fill"
        case .cappuccino, .latte, .flatWhite, .macchiato, .mocha, .cortado:
            return "cup.and.heat.waves.fill"
        }
    }

    /// The design-system accent color associated with this drink.
    public var accentColor: Color {
        AppPalette.drinkColor(token: rawValue)
    }
}

/// Canonical view for rendering a drink icon. Always scales to fit, always
/// respects the drink's design-system accent color (via symbol fallback).
public struct DrinkIconView: View {
    private let icon: DrinkIcon
    private let renderingMode: Image.TemplateRenderingMode?

    /// - Parameter icon: The drink to render.
    /// - Parameter renderingMode: Override for the PNG rendering mode.
    ///   Default `.original` keeps hand-painted PNG colors intact; pass
    ///   `.template` to tint the asset with the current `foregroundStyle`.
    public init(
        _ icon: DrinkIcon,
        renderingMode: Image.TemplateRenderingMode? = .original
    ) {
        self.icon = icon
        self.renderingMode = renderingMode
    }

    public var body: some View {
        if let assetName = icon.imageAssetName {
            Image(assetName)
                .renderingMode(renderingMode)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(Text(icon.accessibilityLabel))
        } else {
            Image(systemName: icon.sfSymbolName)
                .resizable()
                .scaledToFit()
                .foregroundStyle(icon.accentColor)
                .accessibilityLabel(Text(icon.accessibilityLabel))
        }
    }
}

// MARK: - Accessibility

private extension DrinkIcon {
    /// English default; once the string catalog ships we will replace this
    /// with `String(localized:)` keys under `drink.accessibility.*`.
    var accessibilityLabel: String {
        switch self {
        case .espresso:   return "Espresso"
        case .americano:  return "Americano"
        case .cappuccino: return "Cappuccino"
        case .latte:      return "Latte"
        case .flatWhite:  return "Flat white"
        case .macchiato:  return "Macchiato"
        case .mocha:      return "Mocha"
        case .cortado:    return "Cortado"
        }
    }
}

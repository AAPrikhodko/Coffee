//
//  AppColors.swift
//  Coffee — Design System
//
//  Canonical color tokens for the Paper & Gold palette.
//  Every color used anywhere in the app MUST come from this file.
//  Never reach into `Assets.xcassets` directly, never use `Color(hex:)`,
//  never use system colors (`.blue`, `.systemBackground`, …) in product UI.
//
//  Light mode = warm paper. Dark mode = ink brown (not pure black).
//  Pairs are tuned to keep WCAG AA contrast for text-on-surface.
//

import SwiftUI

// MARK: - Palette

/// Canonical palette. Prefer the `Color.app` façade in view code.
public enum AppPalette {

    // MARK: Brand

    /// Deep espresso. Primary brand color — for primary CTAs, tab bar tint,
    /// active states. In dark mode it flips to a cream so it reads on ink brown.
    public static let brandPrimary = Color("Brand/Primary", bundle: .main)

    /// Cinnamon. Supporting brand color for secondary surfaces, chips, pills.
    public static let brandSecondary = Color("Brand/Secondary", bundle: .main)

    /// Warm gold. Used sparingly for celebration: achievements, streaks,
    /// premium, highlights. This is also the app-wide `AccentColor`.
    public static let brandAccent = Color("Brand/Accent", bundle: .main)

    // MARK: Surface

    /// Default screen background (warm ivory / ink brown).
    public static let background = Color("Surface/BackgroundPrimary", bundle: .main)

    /// Slightly recessed background for grouped sections.
    public static let backgroundSecondary = Color("Surface/BackgroundSecondary", bundle: .main)

    /// Cards and raised containers on top of `background`.
    public static let surfaceRaised = Color("Surface/Raised", bundle: .main)

    /// Modals, sheets, popovers — carries a subtle warm tint.
    public static let surfaceElevated = Color("Surface/Elevated", bundle: .main)

    /// Background of a part-height sheet (2026-12-15, "Espresso"). In
    /// dark mode a step lighter than the page, so the sheet stands out
    /// from the dimmed screen behind it; in light mode the sheet keeps
    /// its own `background`.
    public static let sheetBackground = sheet(light: background)

    /// As `sheetBackground`, for sheets that sit on `backgroundSecondary`.
    public static let sheetBackgroundSecondary = sheet(light: backgroundSecondary)

    private static func sheet(light: Color) -> Color {
        let dark = UIColor(named: "Surface/Sheet") ?? .black
        let lightColor = UIColor(light)
        return Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? dark.resolvedColor(with: traits)
                : lightColor.resolvedColor(with: traits)
        })
    }

    // MARK: Text

    public static let textPrimary = Color("Text/Primary", bundle: .main)
    public static let textSecondary = Color("Text/Secondary", bundle: .main)
    public static let textTertiary = Color("Text/Tertiary", bundle: .main)

    /// Text drawn on top of `brandPrimary` / `brandSecondary` surfaces.
    public static let textOnBrand = Color("Text/OnBrand", bundle: .main)

    /// Text drawn on top of the gold accent (always dark for contrast).
    public static let textOnAccent = Color("Text/OnAccent", bundle: .main)

    // MARK: Border

    /// Hairline separators, subtle card borders.
    public static let borderSubtle = Color("Border/Subtle", bundle: .main)

    /// Focus rings, active outlines, stronger dividers.
    public static let borderStrong = Color("Border/Strong", bundle: .main)

    // MARK: Semantic

    public static let success = Color("Semantic/Success", bundle: .main)
    public static let warning = Color("Semantic/Warning", bundle: .main)
    public static let error   = Color("Semantic/Error",   bundle: .main)
    public static let info    = Color("Semantic/Info",    bundle: .main)

    // MARK: Drink accents

    /// Tokenised accent colors for the seeded drink catalog.
    /// Used in charts, pills, and drink cards. Custom user-defined drinks
    /// (Premium) store a color token string and resolve through
    /// `AppPalette.drinkColor(token:)`.
    public enum DrinkAccent {
        public static let espresso   = Color("Drink/Espresso",   bundle: .main)
        public static let americano  = Color("Drink/Americano",  bundle: .main)
        public static let cappuccino = Color("Drink/Cappuccino", bundle: .main)
        public static let latte      = Color("Drink/Latte",      bundle: .main)
        public static let flatWhite  = Color("Drink/FlatWhite",  bundle: .main)
        public static let macchiato  = Color("Drink/Macchiato",  bundle: .main)
        public static let mocha      = Color("Drink/Mocha",      bundle: .main)
        public static let cortado    = Color("Drink/Cortado",    bundle: .main)
    }

    /// Looks up a drink accent by its seeded token name (case-insensitive,
    /// punctuation-insensitive). Falls back to `brandAccent` for unknown tokens.
    ///
    /// This is the single bridge between data (drink catalog rows) and the
    /// design system. When custom user drinks are added, they store the same
    /// token string, and this resolver either finds a seeded color or returns
    /// the gold accent as a safe default.
    public static func drinkColor(token: String) -> Color {
        let normalized = token
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        switch normalized {
        case "espresso":   return DrinkAccent.espresso
        case "americano":  return DrinkAccent.americano
        case "cappuccino": return DrinkAccent.cappuccino
        case "latte":      return DrinkAccent.latte
        case "flatwhite":  return DrinkAccent.flatWhite
        case "macchiato":  return DrinkAccent.macchiato
        case "mocha":      return DrinkAccent.mocha
        case "cortado":    return DrinkAccent.cortado
        default:           return brandAccent
        }
    }
}

// MARK: - Color façade

public extension Color {
    /// Design-system palette entry point.
    /// Usage:
    /// ```swift
    /// Text("Hello").foregroundStyle(Color.app.textPrimary)
    /// Rectangle().fill(Color.app.surfaceRaised)
    /// ```
    static let app = AppPalette.self
}

// MARK: - ShapeStyle convenience

public extension ShapeStyle where Self == Color {
    /// Mirrors `Color.app` for places that expect a `ShapeStyle`
    /// (e.g. `.foregroundStyle(.app.textPrimary)` reads nicer than
    /// `.foregroundStyle(Color.app.textPrimary)`).
    static var app: AppPalette.Type { AppPalette.self }
}

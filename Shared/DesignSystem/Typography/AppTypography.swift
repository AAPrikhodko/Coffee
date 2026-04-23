//
//  AppTypography.swift
//  Coffee — Design System
//
//  Canonical text styles. System fonts only (SF Pro Rounded for headings,
//  SF Pro Text for body/caption). All text in the product must use these
//  tokens — no ad-hoc `.font(.system(size: 17))` calls in view code.
//
//  Native iOS styles are Dynamic Type-aware out of the box.
//  Display styles use a fixed size because they appear only on onboarding
//  and paywall screens whose layout is tuned for those specific sizes;
//  when Phase 9 A/B tests the paywall, we may revisit scaling.
//

import SwiftUI

// MARK: - Typography

/// Canonical type scale. Use via the `Font.app` façade in view code.
public enum AppTypography {

    // MARK: Display (onboarding, paywall, hero sections)

    /// 40pt, bold, rounded. Hero headlines on welcome / paywall.
    public static let displayLarge: Font =
        .system(size: 40, weight: .bold, design: .rounded)

    /// 32pt, semibold, rounded. Section hero text on onboarding pages.
    public static let displayMedium: Font =
        .system(size: 32, weight: .semibold, design: .rounded)

    // MARK: Native iOS (Dynamic Type-aware)

    /// Screen-level title. 34pt at default Dynamic Type.
    public static let largeTitle: Font =
        .system(.largeTitle, design: .rounded)

    /// Prominent section title. 28pt at default Dynamic Type.
    public static let title1: Font =
        .system(.title, design: .rounded).weight(.semibold)

    /// 22pt at default Dynamic Type.
    public static let title2: Font =
        .system(.title2, design: .rounded).weight(.semibold)

    /// 20pt at default Dynamic Type. Rounded switches off here —
    /// smaller sizes read better in default SF Pro Text.
    public static let title3: Font =
        .system(.title3).weight(.semibold)

    /// Emphasised list item titles and form labels. 17pt semibold.
    public static let headline: Font =
        .system(.headline)

    /// Default body copy. 17pt regular.
    public static let body: Font =
        .system(.body)

    /// Emphasised inline body. 17pt semibold. Use sparingly.
    public static let bodyEmphasized: Font =
        .system(.body).weight(.semibold)

    /// Call-to-action helper text, helper labels. 16pt.
    public static let callout: Font =
        .system(.callout)

    /// Secondary row text, metadata. 15pt.
    public static let subheadline: Font =
        .system(.subheadline)

    /// Footnotes, legal copy, fine print. 13pt.
    public static let footnote: Font =
        .system(.footnote)

    /// Caption under images / chips. 12pt.
    public static let caption1: Font =
        .system(.caption)

    /// Tiniest caption. 11pt. Use extremely sparingly.
    public static let caption2: Font =
        .system(.caption2)

    // MARK: Numeric

    /// Body-sized, monospaced digits. For counters, timers, prices in
    /// charts — anywhere digits must not "jump" when the value changes.
    public static let monoNumeric: Font =
        .system(.body, design: .monospaced)
}

// MARK: - Font façade

public extension Font {
    /// Design-system type scale entry point.
    /// Usage:
    /// ```swift
    /// Text("Welcome").font(.app.displayLarge)
    /// Text("48 cups").font(.app.monoNumeric)
    /// ```
    static let app = AppTypography.self
}

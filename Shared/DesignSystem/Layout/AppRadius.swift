//
//  AppRadius.swift
//  Coffee — Design System
//
//  Corner radius tokens and `RoundedRectangle` helpers. We always use
//  `.continuous` corner style (Apple's squircle) — it matches iOS system
//  chrome and feels softer than the mathematical `.circular` rounding.
//

import SwiftUI
import CoreGraphics

/// Corner radius scale. Pair with `AppShape` helpers in view code.
public enum AppRadius {
    /// 0pt. Sharp corners.
    public static let none: CGFloat = 0

    /// 4pt. Tiny chips, tags.
    public static let xs: CGFloat = 4

    /// 8pt. Secondary controls, small cards.
    public static let sm: CGFloat = 8

    /// 12pt. Input fields, list rows, default row background.
    public static let md: CGFloat = 12

    /// 16pt. Cards, primary containers.
    public static let lg: CGFloat = 16

    /// 24pt. Sheet top corners, hero cards.
    public static let xl: CGFloat = 24

    /// Effectively infinite — use for pill-shaped buttons and chips.
    public static let pill: CGFloat = 999
}

/// Pre-configured `RoundedRectangle` factories with the continuous corner
/// style. Prefer these over `RoundedRectangle(cornerRadius:)` to keep
/// corner style consistent and avoid repeating `style: .continuous`.
public enum AppShape {
    public static var xs:   RoundedRectangle { .init(cornerRadius: AppRadius.xs,   style: .continuous) }
    public static var sm:   RoundedRectangle { .init(cornerRadius: AppRadius.sm,   style: .continuous) }
    public static var md:   RoundedRectangle { .init(cornerRadius: AppRadius.md,   style: .continuous) }
    public static var lg:   RoundedRectangle { .init(cornerRadius: AppRadius.lg,   style: .continuous) }
    public static var xl:   RoundedRectangle { .init(cornerRadius: AppRadius.xl,   style: .continuous) }
    public static var pill: RoundedRectangle { .init(cornerRadius: AppRadius.pill, style: .continuous) }

    /// Custom radius with continuous corners.
    public static func custom(_ radius: CGFloat) -> RoundedRectangle {
        .init(cornerRadius: radius, style: .continuous)
    }
}

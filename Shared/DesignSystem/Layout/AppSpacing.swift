//
//  AppSpacing.swift
//  Coffee — Design System
//
//  4pt spacing grid. Every paddings/gap in the app must use one of these
//  tokens. No ad-hoc `.padding(13)` calls in view code.
//

import CoreGraphics

/// Spacing scale on a 4pt grid.
///
/// Usage:
/// ```swift
/// VStack(spacing: AppSpacing.md) { … }
///     .padding(.horizontal, AppSpacing.lg)
/// ```
public enum AppSpacing {
    /// 2pt. Hairline gap; inside icon pairs.
    public static let xxs: CGFloat = 2

    /// 4pt. Very tight groupings.
    public static let xs: CGFloat = 4

    /// 8pt. Gap between related atoms (label ↔ control).
    public static let sm: CGFloat = 8

    /// 12pt. Row padding, list cell interiors.
    public static let md: CGFloat = 12

    /// 16pt. Card padding, default screen horizontal padding.
    public static let lg: CGFloat = 16

    /// 24pt. Section separation.
    public static let xl: CGFloat = 24

    /// 32pt. Major block breaks.
    public static let xxl: CGFloat = 32

    /// 48pt. Hero section breathing room.
    public static let xxxl: CGFloat = 48

    /// 64pt. Onboarding, empty states, dramatic breaks.
    public static let huge: CGFloat = 64
}

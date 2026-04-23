//
//  AppBadge.swift
//  Coffee — Design System • Atoms
//
//  Inline non-interactive label. Used for "NEW", "PREMIUM", counts, and
//  semantic status tags. For interactive pills use `AppChip`.
//

import SwiftUI

public struct AppBadge: View {

    public enum Tone: Sendable {
        case neutral
        case brand
        case accent
        case success
        case warning
        case error
        case info
    }

    private let titleKey: LocalizedStringKey
    private let tone: Tone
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
        HStack(spacing: AppSpacing.xxs) {
            if let icon {
                Image(app: icon)
                    .imageScale(.small)
            }
            Text(titleKey)
                .font(.app.caption1)
                .fontWeight(.semibold)
                .textCase(.uppercase)
                .tracking(0.5)
        }
        .foregroundStyle(foreground)
        .padding(.vertical, AppSpacing.xxs)
        .padding(.horizontal, AppSpacing.sm)
        .background(AppShape.pill.fill(background))
    }

    private var foreground: Color {
        switch tone {
        case .neutral: return Color.app.textSecondary
        case .brand:   return Color.app.textOnBrand
        case .accent:  return Color.app.textOnAccent
        case .success: return Color.app.success
        case .warning: return Color.app.warning
        case .error:   return Color.app.error
        case .info:    return Color.app.info
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: return Color.app.backgroundSecondary
        case .brand:   return Color.app.brandPrimary
        case .accent:  return Color.app.brandAccent
        case .success: return Color.app.success.opacity(0.15)
        case .warning: return Color.app.warning.opacity(0.15)
        case .error:   return Color.app.error.opacity(0.15)
        case .info:    return Color.app.info.opacity(0.15)
        }
    }
}

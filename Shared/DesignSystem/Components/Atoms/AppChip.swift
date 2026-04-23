//
//  AppChip.swift
//  Coffee — Design System • Atoms
//
//  Selectable pill used for filters, multi-choice pickers, and tags.
//  Always pill-shaped. For inline read-only labels use `AppBadge`.
//

import SwiftUI

public struct AppChip: View {
    private let titleKey: LocalizedStringKey
    private let leadingIcon: AppIcon?
    private let isSelected: Bool
    private let action: () -> Void

    public init(
        _ titleKey: LocalizedStringKey,
        leadingIcon: AppIcon? = nil,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) {
        self.titleKey = titleKey
        self.leadingIcon = leadingIcon
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.xs) {
                if let leadingIcon {
                    Image(app: leadingIcon)
                        .imageScale(.small)
                }
                Text(titleKey)
                    .font(.app.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .foregroundStyle(foreground)
            .padding(.vertical, AppSpacing.sm)
            .padding(.horizontal, AppSpacing.md)
            .background(
                AppShape.pill.fill(background)
            )
            .overlay(
                AppShape.pill.stroke(borderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contentShape(AppShape.pill)
        .animation(.easeOut(duration: 0.15), value: isSelected)
    }

    private var foreground: Color {
        isSelected ? Color.app.textOnBrand : Color.app.textPrimary
    }

    private var background: Color {
        isSelected ? Color.app.brandPrimary : Color.clear
    }

    private var borderColor: Color {
        isSelected ? Color.app.brandPrimary : Color.app.borderStrong
    }
}

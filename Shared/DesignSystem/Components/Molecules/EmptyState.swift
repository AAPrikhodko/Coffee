//
//  EmptyState.swift
//  Coffee — Design System • Molecules
//
//  Centered empty-state placeholder: icon + title + description + optional
//  primary action. Use it for empty lists, empty chart periods, etc.
//

import SwiftUI

public struct EmptyState: View {

    private let titleKey: LocalizedStringKey
    private let descriptionKey: LocalizedStringKey?
    private let icon: AppIcon
    private let actionTitleKey: LocalizedStringKey?
    private let action: (() -> Void)?

    public init(
        _ titleKey: LocalizedStringKey,
        description: LocalizedStringKey? = nil,
        icon: AppIcon = .coffee,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.titleKey = titleKey
        self.descriptionKey = description
        self.icon = icon
        self.actionTitleKey = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: AppSpacing.lg) {
            Image(app: icon)
                .font(.system(size: 64, weight: .regular, design: .rounded))
                .foregroundStyle(Color.app.textTertiary)
                .padding(.bottom, AppSpacing.sm)

            VStack(spacing: AppSpacing.sm) {
                Text(titleKey)
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textPrimary)
                    .multilineTextAlignment(.center)
                if let descriptionKey {
                    Text(descriptionKey)
                        .font(.app.callout)
                        .foregroundStyle(Color.app.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }

            if let actionTitleKey, let action {
                AppButton.primary(actionTitleKey, action: action)
                    .padding(.top, AppSpacing.sm)
                    .frame(maxWidth: 280)
            }
        }
        .padding(AppSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

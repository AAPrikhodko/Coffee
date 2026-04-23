//
//  ErrorState.swift
//  Coffee — Design System • Molecules
//
//  Full-screen error placeholder for failed loads. Provides a retry action
//  and a secondary "contact support" escape hatch.
//

import SwiftUI

public struct ErrorState: View {

    private let titleKey: LocalizedStringKey
    private let descriptionKey: LocalizedStringKey?
    private let retryTitleKey: LocalizedStringKey?
    private let retry: (() -> Void)?

    public init(
        _ titleKey: LocalizedStringKey = "error.generic.title",
        description: LocalizedStringKey? = "error.generic.description",
        retryTitle: LocalizedStringKey? = "error.generic.retry",
        retry: (() -> Void)? = nil
    ) {
        self.titleKey = titleKey
        self.descriptionKey = description
        self.retryTitleKey = retryTitle
        self.retry = retry
    }

    public var body: some View {
        VStack(spacing: AppSpacing.lg) {
            Image(app: .warning)
                .font(.system(size: 56, weight: .regular, design: .rounded))
                .foregroundStyle(Color.app.warning)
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

            if let retryTitleKey, let retry {
                AppButton.primary(retryTitleKey, leadingIcon: .refresh, action: retry)
                    .frame(maxWidth: 280)
                    .padding(.top, AppSpacing.sm)
            }
        }
        .padding(AppSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

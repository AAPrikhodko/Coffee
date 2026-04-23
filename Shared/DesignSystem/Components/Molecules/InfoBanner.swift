//
//  InfoBanner.swift
//  Coffee — Design System • Molecules
//
//  Inline contextual banner for non-modal messages (e.g. "You're offline",
//  "Verify your email"). For transient messages use `AppToast` instead.
//

import SwiftUI

public struct InfoBanner: View {

    public enum Tone: Sendable {
        case info, success, warning, error
    }

    private let tone: Tone
    private let titleKey: LocalizedStringKey
    private let descriptionKey: LocalizedStringKey?
    private let actionTitleKey: LocalizedStringKey?
    private let action: (() -> Void)?
    private let onDismiss: (() -> Void)?

    public init(
        tone: Tone = .info,
        title: LocalizedStringKey,
        description: LocalizedStringKey? = nil,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.tone = tone
        self.titleKey = title
        self.descriptionKey = description
        self.actionTitleKey = actionTitle
        self.action = action
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(app: icon)
                .font(.app.body)
                .foregroundStyle(toneColor)

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(titleKey)
                    .font(.app.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.app.textPrimary)

                if let descriptionKey {
                    Text(descriptionKey)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                }

                if let actionTitleKey, let action {
                    Button(action: action) {
                        Text(actionTitleKey)
                            .font(.app.footnote)
                            .fontWeight(.semibold)
                            .foregroundStyle(toneColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, AppSpacing.xxs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(app: .close)
                        .imageScale(.small)
                        .foregroundStyle(Color.app.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(AppSpacing.md)
        .background(AppShape.md.fill(background))
        .overlay(AppShape.md.stroke(toneColor.opacity(0.2), lineWidth: 1))
    }

    private var icon: AppIcon {
        switch tone {
        case .info:    return .info
        case .success: return .success
        case .warning: return .warning
        case .error:   return .error
        }
    }

    private var toneColor: Color {
        switch tone {
        case .info:    return Color.app.info
        case .success: return Color.app.success
        case .warning: return Color.app.warning
        case .error:   return Color.app.error
        }
    }

    private var background: Color {
        toneColor.opacity(0.08)
    }
}

//
//  SectionHeader.swift
//  Coffee — Design System • Molecules
//
//  Section heading above grouped content. Supports an optional trailing
//  accessory (most commonly a "See all" button).
//

import SwiftUI

public struct SectionHeader<Accessory: View>: View {

    private let titleKey: LocalizedStringKey
    private let subtitleKey: LocalizedStringKey?
    private let accessory: Accessory

    public init(
        _ titleKey: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.titleKey = titleKey
        self.subtitleKey = subtitle
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(titleKey)
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textPrimary)
                if let subtitleKey {
                    Text(subtitleKey)
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            Spacer(minLength: AppSpacing.md)
            accessory
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
    }
}

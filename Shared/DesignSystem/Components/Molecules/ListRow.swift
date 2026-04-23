//
//  ListRow.swift
//  Coffee — Design System • Molecules
//
//  Canonical row for vertical lists: leading slot, title + optional subtitle,
//  trailing slot. Use this over the stock `HStack { ... }` layout so that
//  padding, typography, and minimum tappable height stay consistent.
//

import SwiftUI

public struct ListRow<Leading: View, Trailing: View>: View {

    private let titleKey: LocalizedStringKey
    private let subtitleKey: LocalizedStringKey?
    private let leading: Leading
    private let trailing: Trailing
    private let action: (() -> Void)?

    public init(
        _ titleKey: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.titleKey = titleKey
        self.subtitleKey = subtitle
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    content
                }
                .buttonStyle(.plain)
            } else {
                content
            }
        }
    }

    private var content: some View {
        HStack(spacing: AppSpacing.md) {
            leading
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                Text(titleKey)
                    .font(.app.body)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.app.textPrimary)
                if let subtitleKey {
                    Text(subtitleKey)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, AppSpacing.md)
        .padding(.horizontal, AppSpacing.lg)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

// MARK: - Convenience

public extension ListRow where Leading == Image, Trailing == Image {
    /// A common icon-leading + chevron-trailing row.
    init(
        _ titleKey: LocalizedStringKey,
        icon: AppIcon,
        subtitle: LocalizedStringKey? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            titleKey,
            subtitle: subtitle,
            action: action,
            leading: { Image(app: icon) },
            trailing: { Image(app: .chevronRight) }
        )
    }
}

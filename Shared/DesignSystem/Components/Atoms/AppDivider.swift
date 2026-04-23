//
//  AppDivider.swift
//  Coffee — Design System • Atoms
//
//  Canonical hairline divider in `borderSubtle`. Use this instead of the
//  stock SwiftUI `Divider()` so dividers stay consistent with the palette.
//

import SwiftUI

public struct AppDivider: View {

    public enum Orientation {
        case horizontal
        case vertical
    }

    private let orientation: Orientation

    public init(_ orientation: Orientation = .horizontal) {
        self.orientation = orientation
    }

    public var body: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(
                width:  orientation == .vertical   ? 1 : nil,
                height: orientation == .horizontal ? 1 : nil
            )
            .accessibilityHidden(true)
    }
}

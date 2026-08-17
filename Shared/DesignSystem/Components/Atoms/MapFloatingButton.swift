//
//  MapFloatingButton.swift
//  Coffee — Design System • Atoms
//
//  Canonical floating control for anything rendered on top of a map:
//  the GeoMap tab action bar and the AddRecord detail-map picker.
//  Both surfaces previously kept private copies of the same 48pt
//  circle, which drifted apart the moment one of them was retuned
//  (C100c: the detail map needed denser material for legibility over
//  dark hybrid tiles, the GeoMap copy did not follow).
//
//  Apple Maps uses the same idiom for compass / location / 3D: a
//  translucent circle that reads as chrome floating above content,
//  never as part of it.
//

import SwiftUI

public struct MapFloatingButton: View {

    /// Diameter presets. `regular` is the utility control size used
    /// across map chrome; `prominent` is reserved for a screen's
    /// single primary action (Apple HIG floating action button).
    public enum Size {
        case regular
        case prominent

        var diameter: CGFloat {
            switch self {
            case .regular:   return 48
            case .prominent: return 56
            }
        }

        var glyphSize: CGFloat {
            switch self {
            case .regular:   return 18
            case .prominent: return 22
            }
        }
    }

    private let symbolName: String
    private let size: Size
    private let isEnabled: Bool
    private let action: () -> Void

    /// Preferred entry point — takes a semantic icon token so product
    /// code never embeds raw SF Symbol strings.
    public init(
        icon: AppIcon,
        size: Size = .regular,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            symbolName: icon.rawValue,
            size: size,
            isEnabled: isEnabled,
            action: action
        )
    }

    /// Escape hatch for call sites whose glyph is computed at runtime
    /// (e.g. the GeoMap map-style toggle, which derives its symbol
    /// from the currently active style).
    public init(
        symbolName: String,
        size: Size = .regular,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.symbolName = symbolName
        self.size = size
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: size.glyphSize, weight: .semibold))
                .foregroundStyle(isEnabled ? Color.app.brandPrimary : Color.app.textTertiary)
                .frame(width: size.diameter, height: size.diameter)
                // `.regularMaterial` rather than `.ultraThinMaterial`
                // (C100c): over busy map tiles — Paris rooftops, park
                // greens, water blues — the thinner material let the
                // background bleed through far enough that the brand
                // glyph lost contrast. The denser scrim keeps the
                // control legible on every map style without turning
                // it into an opaque box.
                .background(.regularMaterial, in: Circle())
                .appShadow(.strong)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

#if DEBUG
#Preview("Map floating buttons") {
    ZStack {
        LinearGradient(
            colors: [.green.opacity(0.6), .blue.opacity(0.6)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        VStack(spacing: AppSpacing.md) {
            MapFloatingButton(icon: .search) {}
            MapFloatingButton(icon: .remove) {}
            MapFloatingButton(icon: .locationOn, isEnabled: false) {}
            MapFloatingButton(icon: .add, size: .prominent) {}
        }
    }
}
#endif

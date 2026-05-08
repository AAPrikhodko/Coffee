import SwiftUI

/// Pulsing donut-ring placeholder shown while the chart
/// view-model is loading its first records emit.
///
/// Why a skeleton over a spinner
/// -----------------------------
///
/// A `ProgressView` tells the user "something is happening".
/// A skeleton ring of the same shape and size as the eventual
/// donut tells them **what** is happening — "your chart is
/// coming, not a different layout". Less surprise on the cold-
/// launch fade-in; matches Apple Health's Activity tab and
/// Wallet's transactions list during load.
///
/// The pulse uses a single `@State` driving an `opacity`
/// ping-pong so the View doesn't spawn a `Timer` or render
/// expensive gradients. `repeatForever(autoreverses: true)`
/// loops cleanly until the parent unmounts the view (which it
/// does the moment `isLoading` flips false).
struct ChartsDonutSkeleton: View {

    @State private var pulseOn: Bool = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let strokeWidth = side * 0.20
            Circle()
                .strokeBorder(
                    Color.app.textTertiary.opacity(pulseOn ? 0.30 : 0.18),
                    lineWidth: strokeWidth
                )
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .accessibilityLabel(Text("charts.donut.skeleton.accessibility"))
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                        pulseOn.toggle()
                    }
                }
        }
    }
}

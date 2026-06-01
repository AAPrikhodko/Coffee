import SwiftUI

/// Glue view that pulls a `SaveCelebrationEvent` apart and renders
/// the matching child (toast or milestone overlay) in the right
/// screen anchor (Phase 8.5 / C98).
///
/// Why a separate host instead of inlining in `RootView`
/// -----------------------------------------------------
///
/// The shell already overlays `UnlockCelebrationView` (C85) and may
/// in the future stack additional global affordances (Phase 9
/// notification banner, Phase 10 paywall trigger). Keeping the
/// save-celebration glue in its own view keeps the shell readable
/// and gives previews a stand-alone rendering surface that doesn't
/// require booting the whole app shell.
@MainActor
struct SaveCelebrationHost: View {

    let event: SaveCelebrationEvent
    let onDismiss: () -> Void

    var body: some View {
        switch event.kind {
        case .toast(let payload):
            VStack {
                Spacer()
                SaveToastView(payload: payload, onDismiss: onDismiss)
                    .padding(.bottom, AppSpacing.xl)
                    .padding(.horizontal, AppSpacing.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(
                .move(edge: .bottom).combined(with: .opacity)
            )

        case .milestone(let milestone):
            VStack {
                SaveMilestoneOverlay(milestone: milestone, onDismiss: onDismiss)
                    .padding(.top, AppSpacing.xxl)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(
                .asymmetric(
                    insertion: .scale(scale: 0.85).combined(with: .opacity),
                    removal: .opacity
                )
            )
        }
    }
}

#Preview("Host — toast") {
    SaveCelebrationHost(
        event: SaveCelebrationEvent(
            kind: .toast(
                SaveToastPayload(
                    cupCount: 42,
                    copy: SaveToastCopy(
                        key: "save.toast.copy.1",
                        containsCupCount: true
                    )
                )
            ),
            nonce: UUID()
        ),
        onDismiss: {}
    )
    .background(Color.app.background)
}

#Preview("Host — milestone") {
    SaveCelebrationHost(
        event: SaveCelebrationEvent(
            kind: .milestone(.cupTotal(count: 100)),
            nonce: UUID()
        ),
        onDismiss: {}
    )
    .background(Color.app.background)
}

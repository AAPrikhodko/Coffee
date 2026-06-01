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
            // C98.1 v2: bottom padding bumped to `huge * 2` (128pt).
            //
            // History
            // -------
            //
            // - Original C98: `AppSpacing.xl` (24pt). Visually merged
            //   into Home / Calendar's sticky "Add coffee" CTA — both
            //   share rounded-pill silhouette + similar fill, the 8pt
            //   gap read as no gap.
            // - C98.1 first attempt: `huge + lg` (80pt). Math-clean
            //   on paper (CTA top sits at ~155pt from screen bottom,
            //   toast bottom at ~163pt → 8pt margin), but in practice
            //   `.safeAreaInset(.bottom)` on the *tab* doesn't
            //   propagate to the *root-level* overlay where this host
            //   lives, so the toast is anchored to the tab-bar safe
            //   area only and the 8pt margin disappears under
            //   `AppButton.primary(.large)`'s 56pt frame + button
            //   shadow. Verified on the simulator (screenshots in the
            //   chat).
            //
            // C98.1 v2 (current)
            // ------------------
            //
            // 128pt = `huge * 2`. Breakdown vs Home/Calendar's CTA
            // assembly:
            //
            //   `AppButton.primary(.large)` minHeight = 56pt
            // + `.padding(.bottom, AppSpacing.lg)`     = 16pt
            // + visual breathing room                  = 56pt
            // = 128pt
            //
            // So the toast bottom always sits ≥56pt above the CTA
            // top (Home / Calendar). On tabs without a CTA (Charts /
            // GeoMap / Settings) the toast simply floats a bit
            // higher above the tab bar — Apple's CarPlay /
            // notification banners use a similar elevated dock so it
            // still reads as "bottom-anchored ack pill", not "stuck
            // mid-screen". One global value, no per-tab branching.
            //
            // Long-term fix
            // -------------
            //
            // The cleaner architectural answer is to render this host
            // *inside* each tab via a `.toastOverlay()` view modifier
            // so SwiftUI's safe-area resolution naturally pushes the
            // toast up clear of any per-tab `.safeAreaInset`. Filed
            // as `c98.1-toast-host-per-tab` in `phase-status.md` for
            // a future polish pass; not blocking today.
            VStack {
                Spacer()
                SaveToastView(payload: payload, onDismiss: onDismiss)
                    .padding(.bottom, AppSpacing.huge * 2)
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

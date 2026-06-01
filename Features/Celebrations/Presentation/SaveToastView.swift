import SwiftUI

/// Bottom-anchored "we counted that" toast that fires on every save
/// without a milestone or achievement-unlock taking the slot
/// (Phase 8.5 / C98).
///
/// Tone
/// ----
///
/// "Не навязчиво." Pill-shaped, brand-primary fill, 1.8s on screen,
/// tappable to dismiss early. The cup-counter variant ticks from
/// `cupCount - 1` to `cupCount` via `.contentTransition(.numericText)`
/// — Apple Find My's distance-readout idiom — so the user catches a
/// hint of their progress without needing a dedicated counter tile.
///
/// Why a custom view (and not just `AppToast`)
/// -------------------------------------------
///
/// `AppToast` (DesignSystem) is a one-shot pill that takes a single
/// `LocalizedStringKey`. To get the rolling-counter animation we need
/// (a) a `@State`-backed `displayedCount` that ticks on appear,
/// (b) a `String(format:)` round-trip for the cup-count variants —
/// neither of which fit the `AppToast` API. We borrow its visual
/// recipe (pill + brand fill + medium shadow) instead.
///
/// Lifetime
/// --------
///
/// The host (`MainAuthenticatedShell`) keys this view's identity off
/// `SaveCelebrationEvent.id` (the per-dispatch nonce), so two
/// consecutive saves cleanly rebuild the view — no stale animation
/// state, no missed haptics. Auto-dismiss happens internally via a
/// `Task` that calls `onDismiss` after `displayDuration`; the parent
/// then nils `coordinator.visibleEvent` and the view animates out
/// via the parent's transition modifier.
@MainActor
struct SaveToastView: View {

    let payload: SaveToastPayload
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Drives the rolling counter. Initialised one below the target
    /// in `init` so `.task` can animate up to the target value.
    @State private var displayedCount: Int

    /// Total time the toast stays on screen before auto-dismiss.
    /// Slightly longer than the 1.5s the iOS system uses for
    /// HealthKit save acknowledgements — we want the counter roll
    /// to be readable.
    private static let displayDuration: Duration = .milliseconds(1800)

    /// Time between view appearance and the start of the counter
    /// roll. Small delay so the spring entry from the parent
    /// transition settles before the digits start moving — the two
    /// animations on top of each other read as a single "the app
    /// noticed you" beat.
    private static let rollDelay: Duration = .milliseconds(80)

    init(payload: SaveToastPayload, onDismiss: @escaping () -> Void) {
        self.payload = payload
        self.onDismiss = onDismiss
        _displayedCount = State(initialValue: max(0, payload.cupCount - 1))
    }

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: iconName)
                .font(.app.headline)
                .foregroundStyle(Color.app.textOnBrand)
            textContent
        }
        .padding(.vertical, AppSpacing.sm)
        .padding(.horizontal, AppSpacing.lg)
        .background(AppShape.pill.fill(backgroundFill))
        .appShadow(.medium)
        .contentShape(AppShape.pill)
        .onTapGesture { onDismiss() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .sensoryFeedback(.success, trigger: payload.cupCount)
        .task {
            try? await Task.sleep(for: Self.rollDelay)
            if reduceMotion {
                displayedCount = payload.cupCount
            } else {
                withAnimation(.snappy(duration: 0.55, extraBounce: 0.08)) {
                    displayedCount = payload.cupCount
                }
            }
            // Sleep the rest of the display window, then auto-dismiss.
            try? await Task.sleep(for: Self.displayDuration - Self.rollDelay)
            guard !Task.isCancelled else { return }
            onDismiss()
        }
    }

    /// SF Symbol shown on the left edge. Brand-coloured glyph for
    /// `.saved` (positive feedback), neutral trash for `.deleted`
    /// (acknowledgement, not celebration).
    private var iconName: String {
        switch payload.variant {
        case .saved:   return "checkmark.circle.fill"
        case .deleted: return "trash.fill"
        }
    }

    /// Pill fill colour. `.saved` reuses the brand-primary celebration
    /// hue; `.deleted` switches to `textSecondary` so a removal
    /// doesn't read as "achievement". Same shape, different tone.
    private var backgroundFill: Color {
        switch payload.variant {
        case .saved:   return Color.app.brandPrimary
        case .deleted: return Color.app.textSecondary
        }
    }

    /// VoiceOver label. Save toasts include the cup count ("Cup 137
    /// saved"); delete toasts read the localised "Removed" copy
    /// directly.
    private var accessibilityLabel: Text {
        switch payload.variant {
        case .saved:
            return Text("save.toast.a11yLabel \(payload.cupCount)")
        case .deleted:
            return Text("save.toast.deleted.a11yLabel")
        }
    }

    @ViewBuilder
    private var textContent: some View {
        if payload.copy.containsCupCount {
            // `String(format:)` substitutes %lld at the moment
            // `displayedCount` changes, and `.contentTransition`
            // hands the digit-by-digit animation off to SwiftUI.
            Text(String(format: NSLocalizedString(payload.copy.key, comment: ""), displayedCount))
                .contentTransition(.numericText(value: Double(displayedCount)))
                .monospacedDigit()
                .font(.app.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.app.textOnBrand)
        } else {
            Text(payload.copy.localizedStringKey)
                .font(.app.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.app.textOnBrand)
        }
    }
}

#Preview("Save toast — counter variant") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        VStack {
            Spacer()
            SaveToastView(
                payload: SaveToastPayload(
                    cupCount: 137,
                    copy: SaveToastCopy(
                        key: "save.toast.copy.1",
                        containsCupCount: true
                    )
                ),
                onDismiss: {}
            )
            .padding(.bottom, AppSpacing.xl)
        }
    }
}

#Preview("Save toast — free copy") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        VStack {
            Spacer()
            SaveToastView(
                payload: SaveToastPayload(
                    cupCount: 12,
                    copy: SaveToastCopy(
                        key: "save.toast.copy.0",
                        containsCupCount: false
                    )
                ),
                onDismiss: {}
            )
            .padding(.bottom, AppSpacing.xl)
        }
    }
}

#Preview("Save toast — deleted") {
    ZStack {
        Color.app.background.ignoresSafeArea()
        VStack {
            Spacer()
            SaveToastView(
                payload: SaveToastPayload(
                    variant: .deleted,
                    cupCount: 0,
                    copy: SaveToastCopy(
                        key: "save.toast.deleted",
                        containsCupCount: false
                    )
                ),
                onDismiss: {}
            )
            .padding(.bottom, AppSpacing.xl)
        }
    }
}

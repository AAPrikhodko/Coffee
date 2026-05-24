import SwiftUI

/// Custom swipe-actions row used in My Catalogs list views (C77 polish v1).
///
/// We can't use SwiftUI's stock `swipeActions` modifier here because
/// the My Catalogs list views are built on a `ScrollView { VStack }`
/// of "coffee-pill" cards (not `List`) — a deliberate choice from
/// C77 polish v1 that brought the list views in visual lock-step
/// with the My Catalogs hub and the rest of Settings (`Form` was
/// dropped from Settings root in C73 polish v3 for the same reason).
///
/// Behaviour (drink + place rows, "edit + delete" pair)
/// ----------------------------------------------------
/// 1. Pan from the trailing edge → row slides leftward, revealing
///    two stacked buttons: leading (orange) "Edit", trailing (red)
///    "Delete". Slide caps at `actionsWidth` (≈164pt for 2 actions).
/// 2. Tap on a revealed action → fires its callback and snaps the
///    row closed.
/// 3. Tap anywhere on the row body while open → snaps closed (matches
///    iOS Mail / Reminders).
/// 4. Pan back past 25% threshold → snaps closed; below → snaps
///    open (`SwipeActionMode.snap` with rubber-banding).
/// 5. Long swipe past `fullSwipeThreshold` (~75% of card width) →
///    fires the **destructive** action automatically (full-swipe
///    delete, mirrors `swipeActions(allowsFullSwipe: true)`).
///
/// We deliberately disable full-swipe for the leading/edit action —
/// "edit by accident on a long swipe" is the kind of footgun that
/// makes the gesture feel scary. Full-swipe is only the destructive
/// action by convention (and `swipeActions` in stock SwiftUI
/// matches: `allowsFullSwipe` applies to `.destructive` role only).
///
/// Delete-only mode (size rows)
/// ----------------------------
/// Pass an empty `actions` array except for the destructive one,
/// or use the `.destructiveOnly(...)` factory. Visually identical
/// to two-action mode but with a single 88pt-wide button that
/// fully fills the slide-out.
///
/// State / cancellation
/// --------------------
/// `@State private var offset` drives the slide. We coordinate
/// "only one row open at a time" via a binding-based group so
/// opening row B closes row A — the parent threads `currentlyOpen`
/// through the modifier.
struct SwipeableRow<Content: View>: View {

    /// Swipe action descriptor. Order in the array determines
    /// visual order from leading to trailing (when revealed,
    /// trailing-most action is the right-most button).
    struct Action: Identifiable {
        let id = UUID()
        let titleKey: LocalizedStringKey
        let systemImage: String
        let role: ButtonRole?
        let tint: Color
        let perform: () -> Void
    }

    let actions: [Action]
    @ViewBuilder let content: () -> Content

    /// External coordination — the parent passes a UUID-binding
    /// shared by all rows, and `SwipeableRow` writes its own id
    /// here when it opens. Other rows watching the same binding
    /// snap closed when the value changes.
    @Binding var openRowID: UUID?
    private let rowID: UUID

    /// Width of one action button (the full reveal is `actions.count * actionWidth`).
    private static var actionWidth: CGFloat { 82 }

    /// Threshold at which a release fires the destructive action
    /// in full-swipe mode (fraction of card width). 0.55 ≈ deliberate
    /// long swipe, not an accidental glide.
    private static var fullSwipeThreshold: CGFloat { 0.55 }

    @State private var offset: CGFloat = 0
    @GestureState private var dragTranslation: CGFloat = 0
    @State private var cardWidth: CGFloat = 0

    /// Computed reveal width (positive = slide left to reveal trailing).
    private var revealedWidth: CGFloat {
        CGFloat(actions.count) * Self.actionWidth
    }

    init(
        rowID: UUID,
        openRowID: Binding<UUID?>,
        actions: [Action],
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.rowID = rowID
        self._openRowID = openRowID
        self.actions = actions
        self.content = content
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // Action layer — pinned to trailing, revealed as the
            // content slides left. Z-order matters: action layer
            // below content (which slides on top of it).
            actionLayer

            // Content layer — the row body itself.
            content()
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .preference(key: SwipeableRowWidthKey.self, value: proxy.size.width)
                    }
                )
                .offset(x: currentOffset)
                .gesture(dragGesture)
                .onTapGesture {
                    if isOpen { close() }
                }
        }
        .onPreferenceChange(SwipeableRowWidthKey.self) { width in
            cardWidth = width
        }
        .onChange(of: openRowID) { _, newValue in
            if newValue != rowID, isOpen { closeWithoutClearingOpenID() }
        }
        .clipped()
    }

    // MARK: - Layers

    @ViewBuilder
    private var actionLayer: some View {
        HStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { _, action in
                Button {
                    action.perform()
                    close()
                } label: {
                    VStack(spacing: AppSpacing.xs) {
                        Image(systemName: action.systemImage)
                            .font(.system(size: 18, weight: .semibold))
                        Text(action.titleKey)
                            .font(.app.caption2)
                    }
                    .foregroundStyle(.white)
                    .frame(width: Self.actionWidth)
                    .frame(maxHeight: .infinity)
                    .background(action.tint)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Gesture

    private var currentOffset: CGFloat {
        let combined = offset + dragTranslation
        // Clamp: leftward slide only (negative offset). Allow a
        // tiny rubber-band on the right edge for ergonomic feel.
        if combined > 0 { return combined / 4 }
        // Limit leftward to revealedWidth. Beyond that we still
        // visualize the full-swipe with progressive resistance
        // up to cardWidth so the gesture has somewhere to go.
        if combined < -cardWidth { return -cardWidth }
        return combined
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .updating($dragTranslation) { value, state, _ in
                // Bias horizontal: only update when the gesture is
                // dominantly horizontal — otherwise the parent
                // ScrollView gets the vertical scroll. SwiftUI's
                // simultaneous-gesture resolution handles this
                // mostly correctly, but we guard explicitly to
                // avoid accidental swipe-on-vertical-scroll.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                state = value.translation.width
            }
            .onEnded { value in
                let predictedEnd = value.predictedEndTranslation.width
                let total = offset + predictedEnd
                let destructive = actions.first(where: { $0.role == .destructive })

                // Full-swipe: only fires for destructive role and
                // only when the row was opened from the trailing
                // edge (negative offset).
                if let destructive,
                   cardWidth > 0,
                   total < -(cardWidth * Self.fullSwipeThreshold) {
                    withAnimation(.snappy(duration: 0.25)) {
                        offset = -cardWidth
                    } completion: {
                        destructive.perform()
                        // Reset offset so the row is closed when
                        // the alert / list update lands. If the
                        // alert is cancelled, the row stays put
                        // (good — UX cue that the action wasn't
                        // committed).
                        withAnimation(.snappy(duration: 0.2)) {
                            offset = 0
                        }
                    }
                    openRowID = nil
                    return
                }

                if total < -(revealedWidth * 0.5) {
                    open()
                } else {
                    close()
                }
            }
    }

    // MARK: - State helpers

    private var isOpen: Bool { offset < -1 }

    private func open() {
        withAnimation(.snappy(duration: 0.2)) { offset = -revealedWidth }
        openRowID = rowID
    }

    private func close() {
        withAnimation(.snappy(duration: 0.2)) { offset = 0 }
        if openRowID == rowID { openRowID = nil }
    }

    /// Closes without clearing the shared `openRowID` — used when
    /// a *different* row opened, so we don't accidentally clobber
    /// its newly-set value.
    private func closeWithoutClearingOpenID() {
        withAnimation(.snappy(duration: 0.2)) { offset = 0 }
    }
}

// MARK: - Width preference key

private struct SwipeableRowWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

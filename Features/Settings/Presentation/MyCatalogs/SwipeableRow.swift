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
/// 4. Release past half the actions' width → snaps open; otherwise
///    snaps closed.
/// 5. No full-swipe: dragging past the actions only rubber-bands.
///    Deleting by a long swipe felt too easy to trigger by accident,
///    so delete always takes a tap on the button.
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

    @State private var offset: CGFloat = 0
    /// Plain `@State`, not `@GestureState`: a gesture state snaps back
    /// to 0 without animation on release, so the row jumped shut for a
    /// frame before `offset` animated it open. Settling folds the drag
    /// into `offset` inside one animation instead.
    @State private var dragTranslation: CGFloat = 0
    /// Detects a drag cancelled by the parent scroll view, where
    /// `onEnded` never fires.
    @GestureState private var isDragging: Bool = false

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
                .offset(x: currentOffset)
                .gesture(dragGesture)
                .onTapGesture {
                    if isOpen { close() }
                }
        }
        .onChange(of: openRowID) { _, newValue in
            if newValue != rowID, isOpen { closeWithoutClearingOpenID() }
        }
        .onChange(of: isDragging) { _, dragging in
            if !dragging, dragTranslation != 0 { settle(predictedTranslation: dragTranslation) }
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
        // Past the actions the row resists instead of following.
        if combined < -revealedWidth {
            return -revealedWidth + (combined + revealedWidth) / 4
        }
        return combined
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                // Bias horizontal: only update when the gesture is
                // dominantly horizontal — otherwise the parent
                // ScrollView gets the vertical scroll. SwiftUI's
                // simultaneous-gesture resolution handles this
                // mostly correctly, but we guard explicitly to
                // avoid accidental swipe-on-vertical-scroll.
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                dragTranslation = value.translation.width
            }
            .onEnded { value in
                settle(predictedTranslation: value.predictedEndTranslation.width)
            }
    }

    // MARK: - State helpers

    private var isOpen: Bool { offset < -1 }

    /// Snaps open or shut from wherever the finger left the row.
    private func settle(predictedTranslation: CGFloat) {
        if offset + predictedTranslation < -(revealedWidth * 0.5) {
            open()
        } else {
            close()
        }
    }

    private func open() {
        withAnimation(.snappy(duration: 0.2)) {
            offset = -revealedWidth
            dragTranslation = 0
        }
        openRowID = rowID
    }

    private func close() {
        withAnimation(.snappy(duration: 0.2)) {
            offset = 0
            dragTranslation = 0
        }
        if openRowID == rowID { openRowID = nil }
    }

    /// Closes without clearing the shared `openRowID` — used when
    /// a *different* row opened, so we don't accidentally clobber
    /// its newly-set value.
    private func closeWithoutClearingOpenID() {
        withAnimation(.snappy(duration: 0.2)) {
            offset = 0
            dragTranslation = 0
        }
    }
}


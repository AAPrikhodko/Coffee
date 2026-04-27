import SwiftUI

/// Five-star rating control bound to an optional integer.
///
/// Behaviour mirrors the rating pattern users already know from
/// Apple Music / Files / Shortcuts:
///
/// - Tap a star → set the rating to that star's index (1…5).
/// - Tap the *currently selected* star → reset to `nil`. This is
///   the only way to clear the rating; we deliberately do not
///   render a "clear" button to keep the chrome minimal.
/// - VoiceOver users see one logical control with `.isAdjustable`
///   so swipe-up / swipe-down increments and decrements without
///   having to navigate through five separate buttons.
///
/// `nextRating(currentRating:tappedIndex:)` and
/// `adjusted(rating:direction:)` are exposed as static helpers so
/// the tap and adjustable-action logic can be unit-tested without
/// SwiftUI.
public struct AddRecordRatingPicker: View {

    @Binding private var rating: Int?

    public init(rating: Binding<Int?>) {
        self._rating = rating
    }

    public var body: some View {
        HStack(spacing: AppSpacing.sm) {
            ForEach(1...5, id: \.self) { index in
                Button {
                    withAnimation(.snappy(duration: 0.15)) {
                        rating = Self.nextRating(
                            currentRating: rating,
                            tappedIndex: index
                        )
                    }
                } label: {
                    starImage(for: index)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("addRecord.field.rating"))
        .accessibilityValue(accessibilityValue)
        // `.accessibilityAdjustableAction` itself flags this view as
        // an adjustable element to VoiceOver — no separate trait
        // (`AccessibilityTraits` doesn't expose an `isAdjustable`
        // member, despite the symmetry with `isButton` / `isHeader`).
        .accessibilityAdjustableAction { direction in
            withAnimation(.snappy(duration: 0.15)) {
                rating = Self.adjusted(rating: rating, direction: direction)
            }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private func starImage(for index: Int) -> some View {
        let isFilled = (rating ?? 0) >= index
        Image(app: isFilled ? .star : .starOutline)
            .font(.title2)
            .foregroundStyle(isFilled ? Color.app.brandAccent : Color.app.textTertiary)
            .contentShape(Rectangle())
            .frame(minWidth: 32, minHeight: 32)
    }

    private var accessibilityValue: Text {
        if let rating {
            return Text("addRecord.rating.value \(rating)")
        } else {
            return Text("addRecord.rating.unrated")
        }
    }
}

// MARK: - Pure logic (testable)

extension AddRecordRatingPicker {

    /// Computes the rating produced by tapping star `tappedIndex`
    /// when the current rating is `currentRating`.
    ///
    /// Tapping the currently selected star clears the rating; any
    /// other tap sets it to that index. `tappedIndex` is assumed
    /// to be in `1…5` — out-of-range inputs are clamped to keep
    /// the helper total.
    public static func nextRating(currentRating: Int?, tappedIndex: Int) -> Int? {
        let clamped = max(1, min(5, tappedIndex))
        if currentRating == clamped { return nil }
        return clamped
    }

    /// Maps a VoiceOver adjustable swipe (`.increment` / `.decrement`)
    /// to a new rating.
    ///
    /// - Increment from `nil` starts at 1; from 5 it stays at 5.
    /// - Decrement from `nil` is a no-op (no rating below "unrated").
    /// - Decrement from 1 returns to `nil` so VoiceOver users have a
    ///   way to clear the rating without resorting to a tap gesture.
    public static func adjusted(
        rating: Int?,
        direction: AccessibilityAdjustmentDirection
    ) -> Int? {
        switch direction {
        case .increment:
            guard let rating else { return 1 }
            return min(5, rating + 1)
        case .decrement:
            guard let rating else { return nil }
            return rating == 1 ? nil : rating - 1
        @unknown default:
            return rating
        }
    }
}

#if DEBUG
#Preview("Rating — empty") {
    StatefulPreviewWrapper(nil as Int?) { binding in
        AddRecordRatingPicker(rating: binding)
            .padding()
            .background(Color.app.background)
    }
}

#Preview("Rating — 3 stars") {
    StatefulPreviewWrapper(3 as Int?) { binding in
        AddRecordRatingPicker(rating: binding)
            .padding()
            .background(Color.app.background)
    }
}

/// Preview-only state holder so we can drive a `Binding` from a `#Preview`.
private struct StatefulPreviewWrapper<Value, Content: View>: View {
    @State private var value: Value
    private let content: (Binding<Value>) -> Content

    init(_ initialValue: Value, @ViewBuilder content: @escaping (Binding<Value>) -> Content) {
        self._value = State(initialValue: initialValue)
        self.content = content
    }

    var body: some View {
        content($value)
    }
}
#endif

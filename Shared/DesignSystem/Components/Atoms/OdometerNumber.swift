//
//  OdometerNumber.swift
//  Coffee — Design System • Atoms
//
//  Slot-machine / odometer-style number View. Each digit position
//  rolls independently when the underlying value changes, like a
//  Las Vegas reel — the visual idiom Apple Wallet uses for the
//  payment-success amount and Apple Music Replay uses for the
//  end-of-year hero counters.
//
//  Why a custom component (and not just `.contentTransition(.numericText())`)
//  -------------------------------------------------------------------------
//
//  Apple's `.contentTransition(.numericText())` modifier applied to
//  a `Text` containing both words and digits does **not** isolate
//  the digit substring — the whole text vertically cross-fades on
//  change. That looked muddled in the C64 polish v1 hero phrase
//  ("Вы посетили N стран, M городов..." — the words cross-faded
//  together with the numbers, and the user called it out).
//
//  This component sidesteps the ambiguity by rendering each digit
//  in its own pure-number `Text` cell, so when the value changes
//  only the cells that actually changed roll. The roll inside each
//  cell is still `.contentTransition(.numericText())` — Apple's
//  built-in numeric transition is *clean* on single-digit Text;
//  the issue was only the mixed-content case.
//
//  Why digits live in stable positional cells (and not a `ForEach` over `Array(String(value))`)
//  --------------------------------------------------------------------------------------------
//
//  Identifying digit cells by their **position from the right**
//  (units → tens → hundreds → ...) makes "12 → 100" roll the
//  shared cells (units 2 → 0, tens 1 → 0) and *insert* the new
//  hundreds cell from the leading edge with a tiny `.scale + .opacity`
//  transition. Identifying by left-to-right index instead would
//  re-key every cell on a digit-count change, killing the
//  per-digit roll and replacing it with a flat cross-fade of the
//  whole number — exactly the bug we're fixing.
//
//  Where to use
//  ------------
//
//  - GeoStats sheet hero numbers + tile numbers (C64 polish v2).
//  - StatsOverlay pill numbers (C64 polish v2).
//  - Future hosts: Charts hero number, Calendar streak counter,
//    Home insights number badges. Adoption in those surfaces is
//    intentionally deferred to their respective polish windows
//    (`OdometerNumber adoption` debt in `phase-status.md`) — this
//    polish ships the component itself and adopts it in GeoMap
//    only.
//

import SwiftUI

public struct OdometerNumber: View {

    /// Live value. Internal `displayValue` mirrors it inside
    /// `withAnimation` so the digit-cell roll is animated.
    private let value: Int

    /// Type face. Defaults to a comfortable rounded title — the
    /// look the GeoStats hero block needs. Callers in tile / pill
    /// contexts pass smaller fonts.
    private let font: Font
    private let weight: Font.Weight
    private let foregroundStyle: AnyShapeStyle

    /// When `true`, the component starts at `0` and animates up to
    /// `value` on first appearance. When `false`, it renders
    /// `value` immediately with no animation. Useful for previews,
    /// snapshot tests, and surfaces (like Charts hero) that
    /// animate via their own transition.
    private let animateOnAppear: Bool

    /// First-appearance roll duration. ≥ live-update because we're
    /// rolling from 0 — gives the user time to read the climb.
    private let appearDuration: Double

    /// Live-update roll duration. Short, snappy — typically 1–2
    /// digits change at a time and we want the eye to catch the
    /// shift quickly.
    private let updateDuration: Double

    @State private var displayValue: Int

    public init(
        value: Int,
        font: Font = .system(.title, design: .rounded),
        weight: Font.Weight = .bold,
        foregroundStyle: some ShapeStyle = Color.app.textPrimary,
        animateOnAppear: Bool = true,
        appearDuration: Double = 0.55,
        updateDuration: Double = 0.25
    ) {
        self.value = value
        self.font = font
        self.weight = weight
        self.foregroundStyle = AnyShapeStyle(foregroundStyle)
        self.animateOnAppear = animateOnAppear
        self.appearDuration = appearDuration
        self.updateDuration = updateDuration
        self._displayValue = State(initialValue: animateOnAppear ? 0 : value)
    }

    public var body: some View {
        HStack(spacing: 0) {
            if displayValue < 0 {
                Text(verbatim: "−")
                    .font(font)
                    .fontWeight(weight)
                    .monospacedDigit()
                    .foregroundStyle(foregroundStyle)
                    .transition(.opacity)
            }
            ForEach(Self.positionedDigits(of: displayValue), id: \.position) { item in
                DigitCell(
                    digit: item.digit,
                    font: font,
                    weight: weight,
                    foregroundStyle: foregroundStyle
                )
                .transition(
                    .asymmetric(
                        insertion: .scale(scale: 0.4, anchor: .leading)
                            .combined(with: .opacity),
                        removal: .scale(scale: 0.4, anchor: .leading)
                            .combined(with: .opacity)
                    )
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(value, format: .number))
        // C64 polish v3 — appear-roll fix
        // -------------------------------
        //
        // Polish v2 used `.onAppear { withAnimation { displayValue = value } }`.
        // The roll never showed because the View first appears
        // **mid sheet-presentation** — UIKit's sheet transition
        // animator runs at the same moment the SwiftUI scene
        // mounts, and `withAnimation` calls fired during another
        // active animation get swallowed: the roll snaps straight
        // to the end value with no visible interpolation. Same
        // root cause as the long-standing
        // `contentTransition(.numericText())` "doesn't animate
        // inside a freshly-presented sheet" gotcha.
        //
        // The fix is to defer the roll until **after** the sheet's
        // own transition has settled. ~280 ms covers the
        // `.medium` / `.height(N)` detent animation across iOS
        // 17.4 — 18.x; landing the trigger one frame after means
        // SwiftUI sees a clean animation context and the per-cell
        // `.contentTransition(.numericText(value:))` reels run as
        // designed. `.task { try? await Task.sleep(...) }` is
        // simpler than wiring a custom AnimatableModifier.
        .task {
            guard animateOnAppear, displayValue != value else { return }
            try? await Task.sleep(for: .milliseconds(appearDelayMS))
            withAnimation(.snappy(duration: appearDuration)) {
                displayValue = value
            }
        }
        .onChange(of: value) { _, newValue in
            withAnimation(.snappy(duration: updateDuration)) {
                displayValue = newValue
            }
        }
    }

    /// Delay before the appear-roll kicks in, in milliseconds.
    /// Tuned to land just after the system sheet-presentation
    /// transition (`~250–270 ms` on iOS 17.4 / 18.x). A slightly
    /// longer wait would still work but eats into the user's
    /// "first read" of the screen.
    private let appearDelayMS: Int = 280
}

// MARK: - Pure-core digit decomposition

extension OdometerNumber {

    /// One digit + its **position from the right** (0 = units,
    /// 1 = tens, ...). The position acts as the `ForEach` id, so
    /// adding a new leading digit inserts a single new cell at
    /// the leading edge instead of remounting every cell.
    public struct PositionedDigit: Equatable, Sendable {

        /// Power-of-10 the digit lives at. `0` for units, `1` for
        /// tens, `2` for hundreds, ...
        public let position: Int

        /// The digit itself, `0...9`.
        public let digit: Int

        public init(position: Int, digit: Int) {
            self.position = position
            self.digit = digit
        }
    }

    /// Decomposes `value` into positional digits, **highest place
    /// first** (so the array reads left-to-right like the printed
    /// number). Negative values are handled by the caller via the
    /// minus-sign cell — this function works on `abs(value)`.
    ///
    /// - For `value == 0` returns a single `PositionedDigit(0, 0)`
    ///   so the View renders "0" instead of an empty HStack.
    /// - For `Int.min` we still take `abs()` via `Int(magnitude)`
    ///   to side-step the overflow trap.
    public static func positionedDigits(of value: Int) -> [PositionedDigit] {
        // `abs(Int.min)` traps; routing through `magnitude` (UInt)
        // and clamping at Int.max keeps the function total. Realistic
        // call sites never hit this path — counts are non-negative
        // and far below 10^18 — but the guard keeps tests trivial.
        let magnitude = Int(clamping: value.magnitude)
        let chars = String(magnitude)
        let count = chars.count
        return chars.enumerated().map { offset, char in
            PositionedDigit(
                position: count - 1 - offset,
                digit: Int(String(char)) ?? 0
            )
        }
    }
}

// MARK: - DigitCell

/// One reel position. Rolls via the native
/// `.contentTransition(.numericText(value:))` API, which is clean
/// when the host `Text` contains nothing but a single digit. The
/// `value:` parameter is the salient numeric value SwiftUI uses
/// to pick the rolling direction.
private struct DigitCell: View {

    let digit: Int
    let font: Font
    let weight: Font.Weight
    let foregroundStyle: AnyShapeStyle

    var body: some View {
        // C64 polish v3 — Text init fix
        // -----------------------------
        //
        // Polish v2 built the digit through `Text(verbatim: "\(digit)")`.
        // The verbatim initialiser preserves the string but
        // doesn't carry the **numeric identity** SwiftUI's
        // `.contentTransition(.numericText(value:))` modifier
        // needs to animate between two digit cells: the runtime
        // sees two opaque strings and falls back to a flat
        // cross-fade (or no transition at all when the strings
        // are identical between two `body` evals — common when
        // the cell stays at the same digit through a parent re-
        // render).
        //
        // `Text(_:format:)` with `IntegerFormatStyle.number` keeps
        // the renderer in numeric-text mode. The transition then
        // morphs between digits character-by-character, which is
        // exactly the "slot-machine roll" we promised in the
        // component doc.
        Text(digit, format: .number.grouping(.never))
            .font(font)
            .fontWeight(weight)
            .monospacedDigit()
            .foregroundStyle(foregroundStyle)
            .contentTransition(.numericText(value: Double(digit)))
    }
}

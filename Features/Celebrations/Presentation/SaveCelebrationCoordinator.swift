import Foundation
import Observation

/// Single-source-of-truth for "is there a save-celebration on screen
/// right now, and which one?" (Phase 8.5 / C98).
///
/// Where this fits
/// ---------------
///
/// `AddRecordViewModel.submit()` ends with an `onSubmitted: (Record)`
/// callback. The shell (`MainAuthenticatedShell`) wires that callback
/// to `recordSaved(_:achievementUnlockPending:)` here. The coordinator
/// then either:
///
/// 1. **No-ops** if an achievement unlock is currently pending —
///    `UnlockCelebrationView` (C85) takes the slot. Two celebrations
///    on top of each other is the antithesis of "не надоесть".
/// 2. **Shows a milestone overlay** (`SaveMilestoneOverlay`) when the
///    pure-core `SaveMilestoneEvaluator` returns non-nil.
/// 3. **Shows a silent toast** (`SaveToastView`) otherwise — every
///    save gets at least this minimal acknowledgement.
///
/// In all three branches the coordinator is the only mutator of
/// `visibleEvent`; views simply read it (via `@Observable`) and
/// render accordingly.
///
/// State strategy
/// --------------
///
/// `@Observable` (Swift Observation framework) so SwiftUI views can
/// `@Bindable` or `@State` it directly. Single instance per
/// authenticated session, owned by `MainAuthenticatedShell.@State`,
/// the same lifetime as `MainTabViewModels`. On sign-out the shell
/// drops the coordinator → fresh one for the next user.
///
/// Threading
/// ---------
///
/// `@MainActor` — toast / overlay state mutations only happen from
/// the main run loop (every save callback ultimately fires on
/// MainActor through SwiftUI's task hops). The injected
/// `historyProvider` and `userIDProvider` closures are also
/// `@MainActor` since they typically read from `HomeViewModel` and
/// `AuthService`, both MainActor-bound.
@MainActor
@Observable
public final class SaveCelebrationCoordinator {

    // MARK: - Public state

    /// The celebration currently visible on screen. `nil` between
    /// saves and on freshly-dismissed events. View-layer reads this
    /// reactively and renders either a toast or a milestone overlay.
    public private(set) var visibleEvent: SaveCelebrationEvent?

    // MARK: - Dependencies

    private let userIDProvider: @MainActor () -> String
    private let historyProvider: @MainActor () -> [Record]
    private let store: SaveMilestoneStore
    private let clock: @Sendable () -> Date
    private let calendar: Calendar

    // MARK: - Init

    /// - Parameters:
    ///   - userIDProvider: Returns the currently-authenticated user
    ///     ID, used by `SaveMilestoneStore` for per-user keying.
    ///     Closure (rather than a captured string) so a sign-in /
    ///     sign-out swap doesn't require rebuilding the coordinator.
    ///   - historyProvider: Returns the latest records snapshot.
    ///     Typically backed by `homeViewModel.records`. Coordinator
    ///     deliberately doesn't subscribe to the repository directly
    ///     to avoid creating a duplicate Firestore snapshot listener
    ///     — the shell already maintains one through `HomeViewModel`.
    ///   - store: Persistence for fired-milestone IDs and toast
    ///     rotation index.
    ///   - clock: Wall-clock time. Injected for testability.
    ///   - calendar: User-locale calendar. Drives streak day-boundary
    ///     maths and the `expensive` month-stable-ID derivation.
    public init(
        userIDProvider: @escaping @MainActor () -> String,
        historyProvider: @escaping @MainActor () -> [Record],
        store: SaveMilestoneStore,
        clock: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.userIDProvider = userIDProvider
        self.historyProvider = historyProvider
        self.store = store
        self.clock = clock
        self.calendar = calendar
    }

    // MARK: - Public API

    /// Decides what (if anything) to show after a successful save.
    /// Idempotent for the same record id — calling twice with the
    /// same record will fire two events visually, which is what we
    /// want for the rare case of a "save retry" producing two
    /// distinct records.
    ///
    /// - Parameters:
    ///   - record: The record that was just persisted.
    ///   - achievementUnlockPending: `true` if `HomeViewModel` is
    ///     about to enqueue an achievement-unlock celebration on
    ///     this save. The shell reads this from
    ///     `homeViewModel.celebrationQueue.isEmpty == false` right
    ///     after the save resolves. When `true`, the coordinator
    ///     suppresses both toast and milestone — the achievement
    ///     overlay covers the celebration responsibility.
    public func recordSaved(
        _ record: Record,
        achievementUnlockPending: Bool
    ) {
        guard !achievementUnlockPending else {
            return
        }

        let userID = userIDProvider()
        // The repository's `observeAll()` stream emits the new record
        // asynchronously, so by the time `onSubmitted` fires the
        // `historyProvider()` snapshot may not yet contain it.
        // Appending defensively means the evaluator always sees the
        // post-save state regardless of how the upstream observer is
        // wired (stream-backed Firestore, in-memory mock, etc.).
        let observed = historyProvider()
        let history: [Record] = observed.contains(where: { $0.id == record.id })
            ? observed
            : observed + [record]
        let firedIDs = store.loadFiredIDs(for: userID)

        if let milestone = SaveMilestoneEvaluator.evaluate(
            newRecord: record,
            history: history,
            firedMilestoneIDs: firedIDs,
            clock: clock(),
            calendar: calendar
        ) {
            store.markFired(
                [milestone.stableID(calendar: calendar)],
                for: userID
            )
            visibleEvent = SaveCelebrationEvent(
                kind: .milestone(milestone),
                nonce: UUID()
            )
        } else {
            let index = store.nextToastRotationIndex(for: userID)
            let copy = SaveToastCopyCatalog.pickCopy(rotationIndex: index)
            let payload = SaveToastPayload(
                cupCount: history.count,
                copy: copy
            )
            visibleEvent = SaveCelebrationEvent(
                kind: .toast(payload),
                nonce: UUID()
            )
        }
    }

    /// Shows a "Removed" toast when a record is deleted (Phase 8.5
    /// / C98.1). Bypasses the milestone evaluator entirely — deletion
    /// is never a celebration, just a quiet confirmation. Same shape
    /// as `recordSaved`'s toast branch (`.id`-rebuilt view, light
    /// haptic, auto-dismiss) but with a distinct visual variant.
    public func recordDeleted() {
        let payload = SaveToastPayload(
            variant: .deleted,
            cupCount: 0,
            copy: SaveToastCopy(
                key: "save.toast.deleted",
                containsCupCount: false
            )
        )
        visibleEvent = SaveCelebrationEvent(
            kind: .toast(payload),
            nonce: UUID()
        )
    }

    /// Clears the visible event. Called from the toast / overlay's
    /// auto-dismiss timer or tap-to-dismiss gesture.
    public func dismissCurrent() {
        visibleEvent = nil
    }
}

// MARK: - Event payload

/// The celebration event currently visible. `nonce` is freshly
/// generated per dispatch so SwiftUI's `.id(_:)` trick reliably
/// rebuilds the view between two consecutive saves of the same kind
/// (e.g. two toasts back-to-back) — without the nonce the second
/// toast's `Equatable` value could match the first and SwiftUI would
/// skip the entry animation.
public struct SaveCelebrationEvent: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case toast(SaveToastPayload)
        case milestone(SaveMilestone)
    }

    public let kind: Kind
    public let nonce: UUID

    public var id: UUID { nonce }

    /// "50 cups" and the like, not a toast or a dear cup.
    var isRoundCupNumber: Bool {
        if case .milestone(.cupTotal) = kind { true } else { false }
    }
}

/// The data a `SaveToastView` needs to render: which copy variant
/// to use (already picked by `SaveToastCopyCatalog` for save-toasts,
/// or hard-coded for delete-toasts) and which visual variant
/// (`.saved` brand-primary fill + check / `.deleted` muted secondary
/// fill + trash) to draw.
///
/// Why one struct, two variants
/// ----------------------------
///
/// "Saved" and "Deleted" are the same UX primitive — bottom-anchored
/// pill, ~1.8s visible, tap-to-dismiss, light haptic. The only thing
/// that differs is the icon and the fill colour. Splitting into two
/// SwiftUI views would duplicate the lifetime / accessibility /
/// haptic plumbing for no architectural gain, so they share
/// `SaveToastView` and switch on `variant` internally.
public struct SaveToastPayload: Equatable, Sendable {
    /// "Saved" → checkmark + brandPrimary fill + cup-count counter
    /// (when the copy embeds `%lld`).
    /// "Deleted" → trash glyph + textSecondary fill + no counter.
    public enum Variant: Equatable, Sendable {
        case saved
        case deleted
    }

    public let variant: Variant
    public let cupCount: Int
    public let copy: SaveToastCopy

    public init(variant: Variant = .saved, cupCount: Int, copy: SaveToastCopy) {
        self.variant = variant
        self.cupCount = cupCount
        self.copy = copy
    }
}

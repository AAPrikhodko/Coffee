import Foundation

// MARK: - Block reason

/// Why a Free-gated action was rejected. Carries enough context for
/// the paywall to render a tailored message ("3/3 drinks reached")
/// without round-tripping back to the service.
///
/// The enum is open-ended on purpose — Phase 3 only emits
/// `.customLimitReached`, but Phase 5 (photos) and Phase 4 (extended
/// charts history) will add their own cases here. Each new case is
/// a new branch in `PaywallSheet` — keeping the data behind a single
/// type means the paywall stays the only surface that knows how to
/// translate a block into copy.
public enum BlockReason: Equatable, Sendable {
    /// User hit the per-kind cap on custom entities. `current >= limit`
    /// when this case is emitted — `current` is included so analytics
    /// can distinguish "exactly at limit" from "stale state retried".
    case customLimitReached(kind: CustomEntityKind, limit: Int, current: Int)

    /// User hit the per-record photo cap. Free is `1`, Premium is
    /// `Record.maxPhotoCount` (10) — see `EntitlementsService` impls.
    /// Same `current >= limit` invariant as `customLimitReached`.
    case photoLimitReached(limit: Int, current: Int)

    /// User tried to export a PDF report on a Free plan. Unlike the
    /// quota-style cases above this one carries no numeric payload —
    /// it's a binary tier gate (Premium-only feature). Modelled as a
    /// distinct `BlockReason` rather than a generic
    /// `.featureRequiresPremium(...)` so the paywall sheet can pull
    /// feature-specific copy ("Export branded PDF reports") without
    /// switching on a stringly-typed feature id.
    case pdfExportRequiresPremium
}

// MARK: - Check result

/// Outcome of a single entitlement check. Modeled as a sum type so
/// the call site is forced to pattern-match — there's no "true/false"
/// shorthand that loses the `BlockReason` payload.
public enum EntitlementCheck: Equatable, Sendable {
    case allowed
    case blocked(BlockReason)
}

// MARK: - Service

/// Single seam for "is the user allowed to do X?" decisions.
///
/// Implementations are stateless value types so the container can
/// hold one and pass it freely across actor boundaries; `Sendable`
/// is satisfied automatically by the empty struct conformance.
///
/// Why a protocol (instead of a concrete `EntitlementsService`
/// struct that switches on `isPremium`)?
///
/// - StoreKit-driven entitlement state lands in C35.x, well after
///   this checkpoint. When that lands, the live implementation will
///   subscribe to `Transaction.currentEntitlements` and republish
///   premium state — the call site won't change.
/// - Tests want to drop in a deterministic `Free` or `Premium`
///   variant without spinning up StoreKit Configuration files.
///
/// All members are pure — no async, no IO. The picker calls them
/// inline from a `Button` action, so introducing latency here would
/// regress UI responsiveness on the hot path.
public protocol EntitlementsService: Sendable {
    /// `true` if the user has an active Premium subscription. Drives
    /// counter visibility in the picker section headers and the
    /// presence of the lock-icon glyph.
    var isPremium: Bool { get }

    /// Cap on the given custom entity kind. `nil` means unlimited
    /// (Premium). Free returns `3` for every kind today; the value
    /// is centralised on the implementation, not hard-coded into
    /// view models.
    func customEntityLimit(_ kind: CustomEntityKind) -> Int?

    /// Single seam used by `AddRecordViewModel` before persisting
    /// a new custom entity, and by the picker before opening the
    /// "Add custom" sheet. Implementations must be cheap (no IO)
    /// because the picker's `+` button calls them on the main
    /// actor in response to a tap.
    func canAddCustomEntity(_ kind: CustomEntityKind, currentCount: Int) -> EntitlementCheck

    /// Cap on photos a user can attach to a single record. Free is
    /// `1`, Premium is `Record.maxPhotoCount` (10). We pin Premium
    /// to a finite cap rather than `nil` so Storage rules and the
    /// picker UI both have a deterministic upper bound to enforce —
    /// the cap can be lifted in one place when product reasons exist.
    func photoLimit() -> Int

    /// Single seam called by `AddRecordViewModel` before adding
    /// another photo to the draft and by the photos picker `+`
    /// before kicking off camera / library flow.
    func canAddPhoto(currentCount: Int) -> EntitlementCheck

    /// Single seam called by the records sheet's share menu before
    /// launching the PDF render. `.allowed` for Premium, `.blocked`
    /// for Free. Phase-plan D11 pins **CSV → Free**, **PDF → Premium**:
    /// CSV stays available regardless of this check, only the PDF
    /// menu item gates on the result.
    func canExportPDF() -> EntitlementCheck
}

// MARK: - Free

/// Default implementation while the app is pre-StoreKit. Every user
/// sits on the Free plan with a hard `3` cap on each custom entity
/// kind — the agreed Phase 3 split (see `docs/phase-plan.md` →
/// "Free vs Premium предварительный split").
///
/// We expose the limit as a static so both production code and
/// tests reference a single number — no risk of "the test claims
/// limit is 3 but the live code uses 5".
public struct FreeEntitlementsService: EntitlementsService {

    /// The Phase 3 cap. Centralised here so a future change is a
    /// one-line edit; the picker counter, the paywall copy and the
    /// VM gate all read it through `customEntityLimit(_:)`.
    public static let customEntityLimit: Int = 3

    public init() {}

    public var isPremium: Bool { false }

    public func customEntityLimit(_ kind: CustomEntityKind) -> Int? {
        Self.customEntityLimit
    }

    public func canAddCustomEntity(_ kind: CustomEntityKind, currentCount: Int) -> EntitlementCheck {
        let limit = Self.customEntityLimit
        if currentCount >= limit {
            return .blocked(
                .customLimitReached(kind: kind, limit: limit, current: currentCount)
            )
        }
        return .allowed
    }

    /// Free users get exactly one photo per record — that's the
    /// upgrade hook for C36. The constant is fixed at the type level
    /// so the paywall copy and the picker counter never disagree.
    public static let photoLimit: Int = 1

    public func photoLimit() -> Int { Self.photoLimit }

    public func canAddPhoto(currentCount: Int) -> EntitlementCheck {
        let limit = Self.photoLimit
        if currentCount >= limit {
            return .blocked(.photoLimitReached(limit: limit, current: currentCount))
        }
        return .allowed
    }

    /// Free users see the PDF menu row but it presents `PaywallSheet`
    /// with `.pdfExportRequiresPremium` context. The CSV row in the
    /// same menu remains tappable — see C50 for that path.
    public func canExportPDF() -> EntitlementCheck {
        .blocked(.pdfExportRequiresPremium)
    }
}

// MARK: - Premium

/// Stand-in for the StoreKit-backed implementation that lands in
/// C35.x. Useful right now for SwiftUI previews of the unlocked UI
/// state ("no counter, no lock icon") and for unit tests that want
/// to assert the gate is fully open.
///
/// Kept in the same file as `FreeEntitlementsService` so the two
/// stay in lock-step — adding a new `EntitlementsService` member
/// forces both implementations to update together.
public struct PremiumEntitlementsService: EntitlementsService {

    public init() {}

    public var isPremium: Bool { true }

    public func customEntityLimit(_ kind: CustomEntityKind) -> Int? { nil }

    public func canAddCustomEntity(_ kind: CustomEntityKind, currentCount: Int) -> EntitlementCheck {
        .allowed
    }

    /// Premium photo cap. Pinned to `Record.maxPhotoCount` so the
    /// schema-level ceiling and the per-tier limit travel together —
    /// raising one without the other would let Premium UI accept
    /// uploads the Storage rules then reject.
    public func photoLimit() -> Int { Record.maxPhotoCount }

    public func canAddPhoto(currentCount: Int) -> EntitlementCheck {
        let limit = Record.maxPhotoCount
        if currentCount >= limit {
            return .blocked(.photoLimitReached(limit: limit, current: currentCount))
        }
        return .allowed
    }

    public func canExportPDF() -> EntitlementCheck { .allowed }
}

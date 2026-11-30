import Foundation
import Observation

/// View-model for Settings → My Catalogs (C77 + polish v1).
///
/// One ViewModel for all three drill-downs (Drinks · Sizes · Places) —
/// the trio is conceptually a single "user catalogs" surface and the
/// observation cost is trivial (each repository's `observe(userID:)`
/// is a Firestore snapshot listener; running all three is the same
/// shape we already do in `HomeViewModel` for record-row resolution).
///
/// Owns
/// ----
///
/// - Three live `[T]` lists (`drinkTypes`, `drinkSizes`, `placeTypes`),
///   sorted by `createdAt` desc — recency-first matches the AddRecord
///   picker UX so the same item appears at the same row position
///   across both surfaces.
/// - `error: MyCatalogsError?` — single error slot used by all three
///   list views; rendered via `.alert(item:)`. Mirrors the
///   `EditProfileSheet` pattern (C76).
/// - `isMutating: Bool` — coarse-grained busy flag flipped during
///   any in-flight `delete` / `update` / `add`. Drives a `ProgressView`
///   overlay on the active list view + disables further taps.
/// - `paywallBlock: BlockReason?` — single field shared by all three
///   list views (only one paywall sheet on screen at a time, so the
///   list the user is currently in owns the binding). Mirror of
///   `AddRecordViewModel.paywallBlock` byte-for-byte.
///
/// Add path (C77 polish v1)
/// ------------------------
///
/// Added in C77 polish v1 — Settings → list view'ы получили `+` toolbar
/// button, который теперь существует параллельно с `+` в AddRecord
/// pickers. Same gate (`requestPresentAddCustomSheet(_:) -> Bool`),
/// same `PaywallSheet` reuse — no new monetization surface to design,
/// just another entry point into the existing flow.
///
/// Sizes — `addDrinkSize(volumeML:)` mirrors `AddRecordViewModel`'s
/// dedup logic byte-for-byte: bundled-system match → friendly hint
/// "you already have this in the standard catalog"; existing-custom
/// match → "you already have this size". Volume edit on existing
/// custom sizes остаётся out-of-scope (волумь в записи стал бы
/// retroactively misleading; полное обоснование — C77 closure).
///
/// "Default item protection"
/// -------------------------
///
/// System-bundled `CatalogDrinkType` / `CatalogPlaceType` /
/// `CatalogDrinkSize` items are **never** visible here — the VM
/// physically reads only from user-side repositories, the bundled
/// JSON catalog comes from a separate dependency (`appCatalogs`)
/// which we use here purely for **dedup** at add-time (not for
/// listing). Listing UI shows only user customs.
@MainActor
@Observable
public final class MyCatalogsViewModel {

    public private(set) var drinkTypes: [UserDrinkType] = []
    public private(set) var drinkSizes: [UserDrinkSize] = []
    public private(set) var placeTypes: [UserPlaceType] = []

    public private(set) var isLoading: Bool = true
    public private(set) var isMutating: Bool = false
    public var error: MyCatalogsError?

    /// Active paywall block, if any. Set when an add-flow gate
    /// rejects the entitlement check. The list views drive
    /// `PaywallSheet` presentation through `paywallSheetBinding(_:)`.
    /// Cleared on `dismissPaywall()` (and implicitly the next time
    /// `requestPresentAddCustomSheet(_:)` succeeds).
    public var paywallBlock: BlockReason?

    /// Toast-style hint after a Settings-side size add — e.g.
    /// "You already have 350 ml" or "350 ml is already in the
    /// standard catalog, no need to add a custom one." Cleared
    /// when the user dismisses or after a `clock`-driven delay
    /// in the view (we just expose the field; presentation owns
    /// the timer). nil on success / no-op.
    public var sizeAddHint: SizeAddHint?

    private let userID: String
    private let drinkTypeRepository: any UserDrinkTypeRepository
    private let drinkSizeRepository: any UserDrinkSizeRepository
    private let placeTypeRepository: any UserPlaceTypeRepository
    /// Bundled system catalog. Used **only** by `addDrinkSize` for
    /// dedup hints; not used for listing. Threaded so the VM stays
    /// pure (no `AppCatalogs.shared` access) and tests can swap.
    private let appCatalogs: AppCatalogs
    private let entitlementsService: any EntitlementsService
    /// Wall-clock for `createdAt` stamping. Defaulted, swappable
    /// for tests. Mirrors `AddRecordViewModel.clock` exactly.
    private let clock: () -> Date

    public init(
        userID: String,
        drinkTypeRepository: any UserDrinkTypeRepository,
        drinkSizeRepository: any UserDrinkSizeRepository,
        placeTypeRepository: any UserPlaceTypeRepository,
        appCatalogs: AppCatalogs,
        entitlementsService: any EntitlementsService,
        clock: @escaping () -> Date = { Date() }
    ) {
        self.userID = userID
        self.drinkTypeRepository = drinkTypeRepository
        self.drinkSizeRepository = drinkSizeRepository
        self.placeTypeRepository = placeTypeRepository
        self.appCatalogs = appCatalogs
        self.entitlementsService = entitlementsService
        self.clock = clock
    }

    // MARK: - Observation

    /// Kicks off three concurrent observation loops. Driver is the
    /// `MyCatalogsHubView`'s `.task` so cancellation cleanly tears
    /// down all three Firestore listeners on tab switch / pop.
    /// First emit on each stream flips `isLoading` to `false`.
    public func start() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in await self?.observeDrinkTypes() }
            group.addTask { [weak self] in await self?.observeDrinkSizes() }
            group.addTask { [weak self] in await self?.observePlaceTypes() }
        }
    }

    private func observeDrinkTypes() async {
        for await batch in drinkTypeRepository.observe(userID: userID) {
            drinkTypes = Self.sortedRecencyDescendingTypes(batch)
            isLoading = false
        }
    }

    private func observeDrinkSizes() async {
        for await batch in drinkSizeRepository.observe(userID: userID) {
            drinkSizes = Self.sortedRecencyDescendingSizes(batch)
            isLoading = false
        }
    }

    private func observePlaceTypes() async {
        for await batch in placeTypeRepository.observe(userID: userID) {
            placeTypes = Self.sortedRecencyDescendingPlaceTypes(batch)
            isLoading = false
        }
    }

    // MARK: - Sort helpers

    /// Recency-first sort with a stable secondary key on
    /// `id.uuidString` so identical `createdAt` (possible on
    /// emulator / test seeds) doesn't produce flicker between
    /// observation ticks. Mirrors `AddRecordViewModel`'s helpers
    /// byte-for-byte so the same picker order shows up in both
    /// surfaces.
    private static func sortedRecencyDescendingTypes(_ types: [UserDrinkType]) -> [UserDrinkType] {
        types.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private static func sortedRecencyDescendingSizes(_ sizes: [UserDrinkSize]) -> [UserDrinkSize] {
        sizes.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private static func sortedRecencyDescendingPlaceTypes(_ types: [UserPlaceType]) -> [UserPlaceType] {
        types.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    // MARK: - Entitlements / paywall

    /// Whether the user is on Premium. Drives counter visibility
    /// in section headers and toolbar `+` lock-icon glyph (when
    /// we add it in a future polish — for v1, list views show the
    /// counter "N/3" only for Free).
    public var isPremium: Bool { entitlementsService.isPremium }

    /// See `EntitlementsService.offersUpgrade`.
    public var offersUpgrade: Bool { entitlementsService.offersUpgrade }

    /// `false` at the cap; mirrors `AddRecordViewModel.canAddCustomEntity(_:)`.
    public func canAddCustomEntity(_ kind: CustomEntityKind) -> Bool {
        entitlementsService.canAddCustomEntity(kind, currentCount: customEntityCount(kind)) == .allowed
    }

    /// Cap on the given custom-entity kind. `nil` means unlimited
    /// (Premium). The list views read this to render the section
    /// header counter "n/3".
    public func customEntityLimit(_ kind: CustomEntityKind) -> Int? {
        entitlementsService.customEntityLimit(kind)
    }

    /// Current count of user-authored entities of `kind`. Drives
    /// the numerator in the section-header counter and the gate's
    /// `currentCount` argument. Mirrors `AddRecordViewModel`.
    public func customEntityCount(_ kind: CustomEntityKind) -> Int {
        switch kind {
        case .drinkType: return drinkTypes.count
        case .drinkSize: return drinkSizes.count
        case .placeType: return placeTypes.count
        }
    }

    /// Toolbar `+` hook. Consults the entitlements gate before
    /// opening the add sheet — at the limit, sets `paywallBlock` so
    /// the list view presents the paywall instead of the add sheet.
    /// Returns `true` if the caller should proceed with opening the
    /// add sheet, `false` if the paywall takes over.
    @discardableResult
    public func requestPresentAddCustomSheet(_ kind: CustomEntityKind) -> Bool {
        let count = customEntityCount(kind)
        switch entitlementsService.canAddCustomEntity(kind, currentCount: count) {
        case .allowed:
            return true
        case .blocked(let reason):
            surfaceBlock(reason)
            return false
        }
    }

    public func dismissPaywall() {
        paywallBlock = nil
    }

    /// Raises the paywall only when there is something to buy; otherwise
    /// the view has already disabled the at-limit `+`.
    private func surfaceBlock(_ reason: BlockReason) {
        guard entitlementsService.offersUpgrade else { return }
        paywallBlock = reason
    }

    public func dismissSizeAddHint() {
        sizeAddHint = nil
    }

    // MARK: - Drink type mutations

    public func deleteDrinkType(id: UUID) async {
        let didCommit = await mutate {
            try await self.drinkTypeRepository.delete(id: id, userID: self.userID)
        }
        // Optimistic local removal — mirrors `AddRecordViewModel`
        // post-delete drop. Without it the row can linger on screen
        // until the Firestore snapshot listener delivers the next
        // batch (race with in-flight `SwipeableRow` slide-back
        // animation), and a `pop + push` of the list view makes it
        // disappear — exactly the bug pattern reported in C77 polish v2.
        if didCommit { drinkTypes.removeAll { $0.id == id } }
    }

    /// Caller passes the new `name` and `emoji`; we rebuild the
    /// `UserDrinkType` value-object preserving the original `id`
    /// and `createdAt` (validated via `UserDrinkType.validate`).
    /// Returns `true` on commit, `false` on validation failure or
    /// network error — the sheet uses this to decide whether to
    /// dismiss or stay open with an inline hint.
    @discardableResult
    public func updateDrinkType(
        id: UUID,
        newName: String,
        newEmoji: String
    ) async -> Bool {
        guard let original = drinkTypes.first(where: { $0.id == id }) else {
            error = .notFound
            return false
        }
        switch UserDrinkType.validate(name: newName, emoji: newEmoji) {
        case .failure:
            // Sheet pre-validates with the same predicate, so
            // hitting this branch means a TOCTOU race between
            // typing and tapping Save. Surface as generic.
            error = .validation
            return false
        case .success(let pair):
            let updated = UserDrinkType(
                id: original.id,
                name: pair.name,
                emoji: pair.emoji,
                createdAt: original.createdAt
            )
            let didCommit = await mutate {
                try await self.drinkTypeRepository.update(updated, userID: self.userID)
            }
            // Optimistic local replace — without it the sheet
            // dismisses on the same SwiftUI tick the row would
            // otherwise need to redraw, and the listener-driven
            // batch arrives one async hop later. User sees stale
            // name/emoji until pop+push of the list view (same
            // bug pattern as the C77 polish v2.1 delete fix).
            if didCommit, let idx = drinkTypes.firstIndex(where: { $0.id == id }) {
                drinkTypes[idx] = updated
                drinkTypes = Self.sortedRecencyDescendingTypes(drinkTypes)
            }
            return didCommit
        }
    }

    /// Adds a brand-new custom drink type. Validates → gate →
    /// persists. Returns `true` on success (sheet dismisses) or
    /// `false` on validation/network/paywall failure (sheet stays
    /// open with hint or paywall takes over). Mirror of
    /// `AddRecordViewModel.addCustomDrinkType` minus the
    /// `draft.drinkTypeID` selection (Settings has no draft).
    @discardableResult
    public func addDrinkType(name: String, emoji: String) async -> Bool {
        switch UserDrinkType.validate(name: name, emoji: emoji) {
        case .failure:
            error = .validation
            return false
        case .success(let pair):
            // Defense-in-depth: toolbar `+` already gated through
            // `requestPresentAddCustomSheet`, but the sheet might
            // be opened by other paths in the future (Siri Shortcut,
            // deeplink) — keep the gate at the write boundary too.
            let gate = entitlementsService.canAddCustomEntity(
                .drinkType, currentCount: drinkTypes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }
            let new = UserDrinkType(
                id: UUID(),
                name: pair.name,
                emoji: pair.emoji,
                createdAt: clock()
            )
            let didCommit = await mutate {
                try await self.drinkTypeRepository.add(new, userID: self.userID)
            }
            // Optimistic local insert — same rationale as the
            // delete branch (and matching `AddRecordViewModel.
            // addCustomDrinkType`). Re-sort with the canonical
            // helper so secondary-key tiebreakers stay stable
            // until the listener-delivered batch overwrites.
            if didCommit, !drinkTypes.contains(where: { $0.id == new.id }) {
                drinkTypes = Self.sortedRecencyDescendingTypes(drinkTypes + [new])
            }
            return didCommit
        }
    }

    // MARK: - Drink size mutations

    public func deleteDrinkSize(id: UUID) async {
        let didCommit = await mutate {
            try await self.drinkSizeRepository.delete(id: id, userID: self.userID)
        }
        if didCommit { drinkSizes.removeAll { $0.id == id } }
    }

    /// Adds a custom drink size with smart dedup. Mirrors
    /// `AddRecordViewModel.addCustomDrinkSize` byte-for-byte:
    /// - If the volume already exists in the bundled catalog →
    ///   `sizeAddHint = .duplicateSystem(volumeML:)` (no write,
    ///   user closes sheet without adding).
    /// - If it already exists in the user's customs →
    ///   `sizeAddHint = .duplicateCustom(volumeML:)` (no write).
    /// - Otherwise → entitlements gate → persist → success.
    /// Returns `true` if the sheet should dismiss (write succeeded
    /// OR friendly dup hint shown — both are "ok, you're done"
    /// outcomes), `false` if it should stay open (validation/paywall/
    /// network failure).
    @discardableResult
    public func addDrinkSize(volumeML: Int) async -> Bool {
        switch UserDrinkSize.validate(volumeML: volumeML) {
        case .failure:
            error = .validation
            return false
        case .success(let cleaned):
            if appCatalogs.drinkSizes.first(where: { $0.volumeML == cleaned }) != nil {
                sizeAddHint = .duplicateSystem(volumeML: cleaned)
                return true
            }
            if drinkSizes.first(where: { $0.volumeML == cleaned }) != nil {
                sizeAddHint = .duplicateCustom(volumeML: cleaned)
                return true
            }
            // Gate runs after dedup so Free users at the cap still
            // get the silent dedup outcome (no paywall on a no-op).
            let gate = entitlementsService.canAddCustomEntity(
                .drinkSize, currentCount: drinkSizes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }
            let new = UserDrinkSize(
                id: UUID(),
                volumeML: cleaned,
                createdAt: clock()
            )
            let didCommit = await mutate {
                try await self.drinkSizeRepository.add(new, userID: self.userID)
            }
            if didCommit, !drinkSizes.contains(where: { $0.id == new.id }) {
                drinkSizes = Self.sortedRecencyDescendingSizes(drinkSizes + [new])
            }
            return didCommit
        }
    }

    // MARK: - Place type mutations

    public func deletePlaceType(id: UUID) async {
        let didCommit = await mutate {
            try await self.placeTypeRepository.delete(id: id, userID: self.userID)
        }
        if didCommit { placeTypes.removeAll { $0.id == id } }
    }

    @discardableResult
    public func updatePlaceType(
        id: UUID,
        newName: String,
        newEmoji: String
    ) async -> Bool {
        guard let original = placeTypes.first(where: { $0.id == id }) else {
            error = .notFound
            return false
        }
        switch UserPlaceType.validate(name: newName, emoji: newEmoji) {
        case .failure:
            error = .validation
            return false
        case .success(let pair):
            let updated = UserPlaceType(
                id: original.id,
                name: pair.name,
                emoji: pair.emoji,
                createdAt: original.createdAt
            )
            let didCommit = await mutate {
                try await self.placeTypeRepository.update(updated, userID: self.userID)
            }
            if didCommit, let idx = placeTypes.firstIndex(where: { $0.id == id }) {
                placeTypes[idx] = updated
                placeTypes = Self.sortedRecencyDescendingPlaceTypes(placeTypes)
            }
            return didCommit
        }
    }

    @discardableResult
    public func addPlaceType(name: String, emoji: String) async -> Bool {
        switch UserPlaceType.validate(name: name, emoji: emoji) {
        case .failure:
            error = .validation
            return false
        case .success(let pair):
            let gate = entitlementsService.canAddCustomEntity(
                .placeType, currentCount: placeTypes.count
            )
            if case .blocked(let reason) = gate {
                surfaceBlock(reason)
                return false
            }
            let new = UserPlaceType(
                id: UUID(),
                name: pair.name,
                emoji: pair.emoji,
                createdAt: clock()
            )
            let didCommit = await mutate {
                try await self.placeTypeRepository.add(new, userID: self.userID)
            }
            if didCommit, !placeTypes.contains(where: { $0.id == new.id }) {
                placeTypes = Self.sortedRecencyDescendingPlaceTypes(placeTypes + [new])
            }
            return didCommit
        }
    }

    // MARK: - Mutation helper

    /// Wraps a write with the `isMutating` flag and error mapping.
    /// Returns `true` on success — callers that gate UX on commit
    /// (close sheet on save) read the result; delete-only callers
    /// can `_ = await mutate { ... }` and rely on the live stream
    /// to remove the row visually.
    @discardableResult
    private func mutate(_ work: () async throws -> Void) async -> Bool {
        isMutating = true
        defer { isMutating = false }
        do {
            try await work()
            return true
        } catch let error as UserDrinkTypeRepositoryError {
            self.error = MyCatalogsError(drinkTypeError: error)
            return false
        } catch let error as UserDrinkSizeRepositoryError {
            self.error = MyCatalogsError(drinkSizeError: error)
            return false
        } catch let error as UserPlaceTypeRepositoryError {
            self.error = MyCatalogsError(placeTypeError: error)
            return false
        } catch {
            self.error = .underlying
            return false
        }
    }
}

// MARK: - Size add hint

/// Friendly outcome of `addDrinkSize(_:)` when the requested volume
/// already exists somewhere. Used by the size-add sheet (and by the
/// list view as a transient toast on dismiss) to explain why no
/// new row showed up — without classifying it as an error.
public enum SizeAddHint: Equatable {
    case duplicateSystem(volumeML: Int)
    case duplicateCustom(volumeML: Int)
}

// MARK: - Error model

/// Coarse-grained error surface used by all three list views.
/// We deliberately map the three repository error enums to the same
/// shape — the user-visible message differs only in tone, not
/// content ("Couldn't delete this drink", "Couldn't delete this
/// place" — same root cause, no actionable distinction).
public enum MyCatalogsError: Identifiable, Equatable {
    case offline
    case permissionDenied
    case validation
    case notFound
    case underlying

    public var id: String {
        switch self {
        case .offline: return "offline"
        case .permissionDenied: return "permissionDenied"
        case .validation: return "validation"
        case .notFound: return "notFound"
        case .underlying: return "underlying"
        }
    }

    init(drinkTypeError: UserDrinkTypeRepositoryError) {
        switch drinkTypeError {
        case .offline: self = .offline
        case .permissionDenied: self = .permissionDenied
        case .invalid: self = .validation
        case .underlying: self = .underlying
        }
    }

    init(drinkSizeError: UserDrinkSizeRepositoryError) {
        switch drinkSizeError {
        case .offline: self = .offline
        case .permissionDenied: self = .permissionDenied
        case .invalid: self = .validation
        case .underlying: self = .underlying
        }
    }

    init(placeTypeError: UserPlaceTypeRepositoryError) {
        switch placeTypeError {
        case .offline: self = .offline
        case .permissionDenied: self = .permissionDenied
        case .invalid: self = .validation
        case .underlying: self = .underlying
        }
    }
}

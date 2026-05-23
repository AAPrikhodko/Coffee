import Foundation
import Observation

/// View-model for Settings → My Catalogs (C77).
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
///   `EditProfileSheet` / `BaseCurrencyDetailView` pattern (C76).
/// - `isMutating: Bool` — coarse-grained busy flag flipped during
///   any in-flight `delete` / `update`. Drives a `ProgressView`
///   overlay on the active list view + disables further taps.
///
/// Does **not** own
/// ----------------
///
/// - **Edit form state** — that lives in `EditCatalogItemSheet` as
///   `@State` (it's pure UI state, no need to round-trip through the
///   VM). The sheet calls `vm.updateDrinkType(...)` on Save and the
///   live snapshot stream re-yields the updated list.
/// - **Custom-size add/edit** — Sizes are delete-only by C77 design
///   (volume edit would mutate audit data on records that already
///   reference the size; users delete + re-add via AddRecord).
/// - **System catalog items** — `CatalogDrinkType` / `CatalogPlaceType`
///   / `CatalogDrinkSize` are bundled, read-only, never shown here.
///   "Default item protection" by virtue of the data source split —
///   the VM physically can't reach the bundled JSON catalog through
///   any of the user-side repositories.
@MainActor
@Observable
public final class MyCatalogsViewModel {

    public private(set) var drinkTypes: [UserDrinkType] = []
    public private(set) var drinkSizes: [UserDrinkSize] = []
    public private(set) var placeTypes: [UserPlaceType] = []

    public private(set) var isLoading: Bool = true
    public private(set) var isMutating: Bool = false
    public var error: MyCatalogsError?

    private let userID: String
    private let drinkTypeRepository: any UserDrinkTypeRepository
    private let drinkSizeRepository: any UserDrinkSizeRepository
    private let placeTypeRepository: any UserPlaceTypeRepository

    public init(
        userID: String,
        drinkTypeRepository: any UserDrinkTypeRepository,
        drinkSizeRepository: any UserDrinkSizeRepository,
        placeTypeRepository: any UserPlaceTypeRepository
    ) {
        self.userID = userID
        self.drinkTypeRepository = drinkTypeRepository
        self.drinkSizeRepository = drinkSizeRepository
        self.placeTypeRepository = placeTypeRepository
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
            drinkTypes = batch.sorted { $0.createdAt > $1.createdAt }
            isLoading = false
        }
    }

    private func observeDrinkSizes() async {
        for await batch in drinkSizeRepository.observe(userID: userID) {
            drinkSizes = batch.sorted { $0.createdAt > $1.createdAt }
            isLoading = false
        }
    }

    private func observePlaceTypes() async {
        for await batch in placeTypeRepository.observe(userID: userID) {
            placeTypes = batch.sorted { $0.createdAt > $1.createdAt }
            isLoading = false
        }
    }

    // MARK: - Drink type mutations

    public func deleteDrinkType(id: UUID) async {
        await mutate {
            try await self.drinkTypeRepository.delete(id: id, userID: self.userID)
        }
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
            return await mutate {
                try await self.drinkTypeRepository.update(updated, userID: self.userID)
            }
        }
    }

    // MARK: - Drink size mutations

    public func deleteDrinkSize(id: UUID) async {
        await mutate {
            try await self.drinkSizeRepository.delete(id: id, userID: self.userID)
        }
    }

    // MARK: - Place type mutations

    public func deletePlaceType(id: UUID) async {
        await mutate {
            try await self.placeTypeRepository.delete(id: id, userID: self.userID)
        }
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
            return await mutate {
                try await self.placeTypeRepository.update(updated, userID: self.userID)
            }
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

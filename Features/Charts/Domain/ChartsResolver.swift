import Foundation

/// Side-table the `ChartsStats.compute(...)` pure function uses to
/// look up data that lives outside `Record` itself.
///
/// Today there's only one such datum — drink-size volume in mL — but
/// keeping it behind a struct of closures lets the resolver grow
/// (e.g. country display names, custom-drink colours for the donut)
/// without churning the `compute(...)` signature on every addition.
///
/// Why a closure-bag rather than `AppCatalogs`
/// --------------------------------------------
///
/// `compute(...)` is meant to stay catalog-agnostic so unit tests
/// don't have to construct a full `AppCatalogs` + `[UserDrinkSize]`
/// to verify a one-line edge case. The view-model layer assembles a
/// resolver from whichever sources it has at hand (system catalogs,
/// user repositories, FX, etc.) and passes it in — tests pass a
/// `.fixed(volumesML:)` resolver in two lines.
///
/// `volumeML` returns `nil` for unknown drink-size ids (orphaned
/// custom sizes that the user has since deleted). The compute pass
/// treats those records the way it treats FX-conversion failures:
/// they count toward `recordCount` of their group, but don't
/// contribute to `value`, and they bump `unconvertedRecordsCount` so
/// the UI can disclose "+N records not measured".
public struct ChartsResolver: Sendable {

    /// Returns the volume in millilitres for the given drink-size
    /// id, or `nil` if the id is unknown to both the system catalog
    /// and the user's custom-size repository.
    public let volumeML: @Sendable (_ drinkSizeID: String) -> Int?

    public init(
        volumeML: @escaping @Sendable (_ drinkSizeID: String) -> Int?
    ) {
        self.volumeML = volumeML
    }

    /// Convenience for tests: build a resolver from a static
    /// `drinkSizeID -> volumeML` map.
    public static func fixed(volumesML: [String: Int]) -> ChartsResolver {
        ChartsResolver(volumeML: { volumesML[$0] })
    }

    /// Resolver that returns `nil` for every id. Used as a placeholder
    /// when the chart is in a measure that doesn't need volume
    /// (`.spent` / `.cups`); compute() never queries it in that case
    /// but the API stays uniform.
    public static let none = ChartsResolver(volumeML: { _ in nil })
}

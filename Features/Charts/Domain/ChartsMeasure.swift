import Foundation

/// What the Charts tab is measuring across records.
///
/// Three orthogonal axes the user can switch between without changing
/// period or filters. Each maps to a different aggregation rule in
/// `ChartsStats.compute(...)`:
///
/// - `.spent` — sum of `record.price` converted to `baseCurrencyCode`
///   via `FXSnapshot`. Records whose currency is missing from the
///   snapshot (or whose snapshot is itself absent) bump
///   `unconvertedRecordsCount` and contribute zero to value.
/// - `.cups` — `records.count`. Always exact, never partial.
/// - `.liters` — sum of `volumeML / 1000` per record, where `volumeML`
///   comes from `ChartsResolver.volumeML(for:)`. A record with an
///   unknown drink-size id (orphaned custom size) bumps
///   `unconvertedRecordsCount` exactly the way an FX-failure does for
///   `.spent` — symmetric semantics keep the "+N not measured"
///   disclosure honest across measures.
public enum ChartsMeasure: String, CaseIterable, Hashable, Sendable, Codable {
    case spent
    case cups
    case liters
}

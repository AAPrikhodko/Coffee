import Foundation

/// Pure-async helper that powers Settings → About → "Export records as
/// CSV". Fetches one snapshot of the user's records + custom catalog
/// entries, hands them to the existing `ChartsCSVExporter.format(...)`
/// pipeline, writes the result to a `tmp/` URL, and returns it.
///
/// ## Why a free function on an enum, not a `@Observable` view-model
///
/// Settings → About → Export is a single user intent — tap row, get
/// share sheet — with **no observable state**: no progress,
/// cancellation, or live-updating preview. A view-model would add an
/// instance, a lifetime, an init signature, and an `@Observable`
/// dance for nothing. A static `func` on an enum is the smallest
/// surface that does the job and is trivially testable (one call,
/// one assertion on the returned URL contents).
///
/// ## Why one-shot fetch, not a long-lived listener
///
/// The user's intent is "snapshot the data **right now** and share
/// it". A live observer would churn through Firestore mid-share and
/// could change the file under the user's feet. We grab the first
/// emission of each `observe(...)` stream, then break out — clean
/// task lifecycle, no leaks, deterministic in tests.
///
/// ## Difference from `RecordsSheet.handleExportCSV`
///
/// `RecordsSheet` exports the **current filter slice** (period +
/// drink + country + city, whatever the user has dialed in). This
/// service exports **all records, all-time, no filter** — the user's
/// data-portability/GDPR escape hatch from Settings. Both share the
/// underlying `ChartsCSVExporter.format(...)` byte-for-byte; only
/// the input slice differs.
///
/// ## Output
///
/// A URL pointing into `FileManager.default.temporaryDirectory`,
/// suggested filename `coffee-records-{yyyy-MM-dd}.csv`. Caller is
/// expected to immediately hand the URL to `ShareSheet(items:)` —
/// once the share completes the system will eventually clean up
/// `tmp/`. We don't bother deleting it ourselves; if the same name
/// already exists (two exports same day), `ChartsCSVDocument.write`
/// removes it before writing fresh.
public enum SettingsCSVExportService {

    /// Resolves the records + custom-catalog snapshot and returns
    /// the temp URL of the written CSV.
    ///
    /// - Parameters:
    ///   - userID: Firebase UID — passed to the per-user catalog
    ///     observers (record repo's `observeAll` is already
    ///     scoped to the signed-in user via the container).
    ///   - recordRepository: One-shot snapshot source (we read
    ///     the first emission, then drop the listener).
    ///   - drinkTypeRepository: Custom drink types observer.
    ///   - drinkSizeRepository: Custom drink sizes observer.
    ///   - placeTypeRepository: Custom place types observer.
    ///   - catalogs: Bundled system catalog (drives display
    ///     names + size-ml lookup for stock entries).
    ///   - calendar: User's gregorian calendar in their TZ —
    ///     drives date/time column formatting.
    ///   - now: Clock for the suggested filename. Injected so
    ///     tests can pin a stable date.
    /// - Throws: Any error from the underlying file write
    ///   (`ChartsCSVDocument.writeToTemporaryDirectory()`); the
    ///   caller should surface it as a user-facing alert.
    /// - Returns: URL of the freshly-written CSV file.
    public static func exportAllRecords(
        userID: String,
        recordRepository: any RecordRepository,
        drinkTypeRepository: any UserDrinkTypeRepository,
        drinkSizeRepository: any UserDrinkSizeRepository,
        placeTypeRepository: any UserPlaceTypeRepository,
        catalogs: AppCatalogs,
        calendar: Calendar,
        now: Date
    ) async throws -> URL {

        async let records = firstSnapshot(of: recordRepository.observeAll())
        async let drinkTypes = firstSnapshot(of: drinkTypeRepository.observe(userID: userID))
        async let drinkSizes = firstSnapshot(of: drinkSizeRepository.observe(userID: userID))
        // Place types currently aren't read by `ChartsCSVExporter` (the
        // exporter resolves place display from `record.place.name`,
        // not from the user's place-type catalog), but we fetch and
        // hold the snapshot so the operation has a single
        // deterministic moment-in-time across all four streams. If
        // the exporter grows a place-type column, the data is
        // already here.
        async let _placeTypes = firstSnapshot(of: placeTypeRepository.observe(userID: userID))

        // Newest-first sort to match the `RecordsSheet` ordering —
        // CSV consumers are used to the most recent activity at
        // the top of the file (mirrors a bank-statement export).
        let recordsSorted = (await records).sorted { $0.date > $1.date }

        let csv = ChartsCSVExporter.format(
            records: recordsSorted,
            catalogs: catalogs,
            customDrinkTypes: await drinkTypes,
            customDrinkSizes: await drinkSizes,
            calendar: calendar,
            includeBOM: true
        )
        _ = await _placeTypes

        let document = ChartsCSVDocument(
            csv: csv,
            suggestedFilename: ChartsCSVDocument.suggestedFilename(
                now: now,
                calendar: calendar
            )
        )
        return try document.writeToTemporaryDirectory()
    }

    /// Reads the first emission of an `AsyncStream` and returns
    /// it. The stream is implicitly cancelled when this Task
    /// finishes (`for await` exits the loop on the first `break`,
    /// the surrounding async-let's task ends, the stream's
    /// continuation observes termination).
    ///
    /// Returns an empty array if the stream finishes without
    /// emitting (shouldn't happen for the repos we use, but
    /// the type-safe fallback keeps the call sites clean).
    private static func firstSnapshot<T>(of stream: AsyncStream<[T]>) async -> [T] {
        for await batch in stream {
            return batch
        }
        return []
    }
}

import Foundation

/// Plain value-type wrapper around a CSV body + its suggested filename.
///
/// **Why not `Transferable`?** Earlier C50 attempted to use SwiftUI
/// `ShareLink(item: ChartsCSVDocument)` with a `Transferable`
/// conformance + `FileRepresentation`. That triggered an infinite
/// SwiftUI body re-render → `EXC_BAD_ACCESS code=2` (stack overflow)
/// at sheet open on iOS 26 simulator. Root cause was eager evaluation
/// of the Transferable representation by `ShareLink` when it lives
/// inside a sheet's toolbar — every body render tried to materialise
/// the preview, which read observable state on the VM, which
/// re-triggered body. Replacing the Transferable + ShareLink path
/// with a plain `Button` → `UIActivityViewController` (in
/// `RecordsSheet`) bypasses the eager-evaluation loop entirely.
///
/// The struct now does two things only:
///
/// 1. Carry the raw CSV body and its suggested filename together.
/// 2. Write itself to a temp file on demand (`writeToTemporaryDirectory()`),
///    returning the URL the share-sheet hands to recipients.
///
/// Both responsibilities are intentionally synchronous and side-effect-
/// free until `writeToTemporaryDirectory()` is called — the value can
/// be constructed and held in `@State` without touching disk.
struct ChartsCSVDocument {

    /// Full CSV body. BOM-prefixed when produced by
    /// `ChartsCSVExporter.format(includeBOM: true)`.
    let csv: String

    /// Filename surfaced to the recipient (Mail subject, Files saver,
    /// AirDrop receiver). Format: `coffee-records-{yyyy-MM-dd}.csv`.
    let suggestedFilename: String

    /// Writes the CSV body to `FileManager.default.temporaryDirectory`
    /// under `suggestedFilename` and returns the resulting URL. Any
    /// existing file at the same path is removed first — same suggested
    /// filename across two consecutive shares in the same calendar day
    /// would otherwise serve the recipient a stale snapshot.
    ///
    /// Synchronous on purpose: callers (the share button tap-handler)
    /// run on the main actor and the CSV bodies are tiny in the Free
    /// scope (a few KB even for hundreds of records). If the dataset
    /// ever grows enough to matter, push the write off-main inside a
    /// `Task.detached`.
    func writeToTemporaryDirectory() throws -> URL {
        let url = FileManager.default
            .temporaryDirectory
            .appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: url)
        try csv.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

extension ChartsCSVDocument {

    /// Builds the conventional filename for a share at `now`.
    /// Pinned to `en_US_POSIX` + the supplied calendar so the
    /// `yyyy-MM-dd` format renders stably regardless of the user's
    /// locale (some locales would otherwise emit `yyyy.MM.dd` or
    /// `MM/dd/yyyy`, which is unhelpful in a filename).
    static func suggestedFilename(now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return "coffee-records-\(formatter.string(from: now)).csv"
    }
}

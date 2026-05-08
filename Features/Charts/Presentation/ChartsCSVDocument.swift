import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// `Transferable` wrapper around a CSV string for the C50 share-sheet.
///
/// Why `Transferable` (and not a raw URL passed to `ShareLink`)?
///
/// - **Lazy file write.** `FileRepresentation`'s closure runs **only**
///   when the user actually invokes a share destination (Mail, Files,
///   AirDrop, …). If we built a `URL` upfront and handed it to
///   `ShareLink(item: url)`, every body re-render of the records
///   sheet would re-write `tmp/coffee-records-…csv` to disk —
///   noticeable on large slices and pointless until share is tapped.
/// - **Stable suggested filename.** `.suggestedFileName` lets us name
///   the temp file once (`coffee-records-2026-05-08.csv`) and have
///   that name flow through to Mail subject, Files saver dialog, and
///   AirDrop receiver. The system can't infer that from a URL alone
///   because `tmp/` paths use random uuids by default.
/// - **`UTType.commaSeparatedText`** identifies the payload to every
///   recipient: Mail attaches with the right MIME, Files saves with
///   `.csv` extension, Numbers/Excel auto-open it.
///
/// The struct itself is a plain value — a `String` plus a filename.
/// Construction is cheap; the heavyweight CSV work is already done by
/// `ChartsCSVExporter.format(...)` upstream and the result is
/// captured here as-is.
struct ChartsCSVDocument: Transferable {

    /// Full CSV body, BOM-prefixed when the producer asked for it.
    /// We don't sanitise here — the exporter is the only construction
    /// site and is already RFC 4180 compliant.
    let csv: String

    /// Filename the share-sheet suggests to the recipient. Format:
    /// `coffee-records-{yyyy-MM-dd}.csv`. The date is the moment of
    /// share, not the period boundaries — the period (and any
    /// active filters / sector) is already encoded in the sheet's
    /// recap header at the moment the user taps share, and embedding
    /// it in the filename would produce noisy strings like
    /// `coffee-records-thisMonth-Espresso-US-2026-05-08.csv`.
    let suggestedFilename: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { document in
            let url = FileManager.default
                .temporaryDirectory
                .appendingPathComponent(document.suggestedFilename)
            // Best-effort cleanup of an old file with the same name
            // from a previous share in the same calendar day. Same
            // filename → same suggested name → otherwise the
            // recipient sees a stale snapshot if the previous file
            // wasn't moved out of `tmp/`.
            try? FileManager.default.removeItem(at: url)
            try document.csv.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
        .suggestedFileName { $0.suggestedFilename }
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

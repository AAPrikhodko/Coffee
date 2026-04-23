import Foundation
import SwiftUI

/// Typed facade over `Localizable.xcstrings` keys.
///
/// Prefer `L10n` over raw string literals so the compiler catches typos and
/// refactoring tools can rename keys safely. SwiftUI consumes `LocalizedStringKey`
/// directly (e.g. `Text(L10n.Common.continue_)`), while imperative code uses
/// `.string` (backed by `NSLocalizedString`).
public enum L10n {
    public enum App {
        public static let name = LocalizedStringKey("app.name")
        public static let tagline = LocalizedStringKey("app.tagline")
    }

    public enum Common {
        public static let back = LocalizedStringKey("common.back")
        public static let cancel = LocalizedStringKey("common.cancel")
        public static let close = LocalizedStringKey("common.close")
        public static let confirm = LocalizedStringKey("common.confirm")
        public static let continue_ = LocalizedStringKey("common.continue")
        public static let delete = LocalizedStringKey("common.delete")
        public static let done = LocalizedStringKey("common.done")
        public static let edit = LocalizedStringKey("common.edit")
        public static let loading = LocalizedStringKey("common.loading")
        public static let next = LocalizedStringKey("common.next")
        public static let ok = LocalizedStringKey("common.ok")
        public static let retry = LocalizedStringKey("common.retry")
        public static let save = LocalizedStringKey("common.save")
        public static let search = LocalizedStringKey("common.search")
        public static let skip = LocalizedStringKey("common.skip")

        public enum Error {
            public static let title = LocalizedStringKey("common.error.title")
            public static let generic = LocalizedStringKey("common.error.generic")
            public static let network = LocalizedStringKey("common.error.network")
        }
    }
}

/// Imperative lookup for non-SwiftUI contexts (alerts, analytics, logs).
///
/// Uses the main bundle's `Localizable.xcstrings` as the table source.
public enum LocalizedString {
    public static func callAsFunction(_ key: StaticString, comment: String = "") -> String {
        NSLocalizedString(String(describing: key), comment: comment)
    }

    public static func string(for key: String, comment: String = "") -> String {
        NSLocalizedString(key, comment: comment)
    }
}

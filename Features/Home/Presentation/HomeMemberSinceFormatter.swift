import Foundation

/// Produces the "{month} {year}" segment shown in
/// `HomeIdentityHeader` next to the user's profile, plugged into the
/// `home.identity.memberSince %@` localisation key.
///
/// Lives in its own type so unit tests can pin the format for every
/// locale we ship: the home screen would silently regress if Apple
/// ever tweaked `Date.FormatStyle` defaults, and a free-standing
/// formatter is much easier to assert against than a SwiftUI `Text`.
///
/// The formatter intentionally takes a `Locale` parameter (default
/// `.current`) instead of using `Locale.autoupdatingCurrent` —
/// callers in tests can pass a fixed locale to make assertions
/// deterministic, while production code picks up the user's
/// preferred locale automatically.
public enum HomeMemberSinceFormatter {

    /// Formats the given date as a localised wide month + 4-digit
    /// year. Examples:
    /// - `en_US` → "April 2026"
    /// - `ru_RU` → "апрель 2026 г."
    /// - `es_ES` → "abril de 2026"
    /// - `ja_JP` → "2026年4月"
    public static func format(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(
            Date.FormatStyle(date: .omitted, time: .omitted)
                .locale(locale)
                .year()
                .month(.wide)
        )
    }
}

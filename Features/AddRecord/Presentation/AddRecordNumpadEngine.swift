import Foundation

/// Pure logic backing the custom numpad sheet.
///
/// The sheet stores the typed amount in `AddRecordDraft.priceAmountText`
/// using a canonical, locale-independent dotted format (e.g. `"1234.50"`).
/// All keystroke transformations live here as static functions so they
/// are trivial to unit-test without a `View` involved, and so the sheet
/// is a thin presentation layer over a well-defined state machine.
///
/// Display formatting is the inverse: given the canonical text and the
/// user's locale, produce the grouped, separator-aware string shown in
/// the big amount label (e.g. `"1,234.5"` in `en_US`, `"1 234,5"` in
/// `ru_RU`). The currency symbol is *not* prepended here — the sheet
/// composes that itself so it can style symbol and number differently.
public enum AddRecordNumpadEngine {

    /// Canonical decimal separator stored in `priceAmountText`. The
    /// rest of the codebase parses both `.` and `,` (see
    /// `AddRecordDraft.parsePrice`), but the numpad always emits `.`
    /// so the saved record is locale-independent.
    public static let canonicalSeparator: Character = "."

    /// Practical upper bound on the integer part. 12 digits caps at
    /// 999,999,999,999 — far beyond any realistic coffee bill but
    /// still well within `Decimal` precision. Prevents the user from
    /// typing forever and overflowing display layout.
    public static let maxIntegerDigits: Int = 12

    // MARK: - Currency metadata

    /// Number of fractional digits the given ISO 4217 code uses.
    /// Derived from `NumberFormatter` (which knows that JPY = 0,
    /// USD = 2, BHD = 3, etc.) so we don't ship a hard-coded table.
    /// Falls back to 2 for unknown codes — matches the Money struct.
    public static func fractionDigits(forCurrencyCode code: String) -> Int {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        // `NumberFormatter` defaults to 2 for unknown codes; but if the
        // currency code is empty / nonsense iOS still gives us 2, so
        // we accept that default rather than guessing.
        return formatter.maximumFractionDigits
    }

    // MARK: - Mutators

    /// Returns the canonical price text after typing `digit` (`0...9`).
    ///
    /// Rules:
    /// - Out-of-range digits are dropped (defensive — UI only feeds
    ///   `0...9`).
    /// - A leading zero on the integer part is replaced, not appended:
    ///   typing `"5"` after `"0"` produces `"5"`, not `"05"`. Typing
    ///   `"0"` after `"0"` is a no-op.
    /// - Once the integer part hits `maxIntegerDigits`, further digits
    ///   are rejected (no separator yet).
    /// - After the separator, additional digits are rejected once the
    ///   fraction reaches the currency's `fractionDigits`. Currencies
    ///   with `fractionDigits == 0` (JPY, KRW, …) accept no fraction
    ///   at all — typing the separator was already gated upstream.
    public static func appending(
        digit: Int,
        to text: String,
        currencyCode: String
    ) -> String {
        guard (0...9).contains(digit) else { return text }
        let digitChar = Character("\(digit)")

        // Leading-zero replacement on integer-only input.
        if text == "0" {
            return digit == 0 ? text : String(digitChar)
        }

        if let separatorIndex = text.firstIndex(of: canonicalSeparator) {
            let fraction = text[text.index(after: separatorIndex)...]
            let allowedFractionDigits = fractionDigits(forCurrencyCode: currencyCode)
            if fraction.count >= allowedFractionDigits {
                return text
            }
            return text + String(digitChar)
        }

        // Integer-only path.
        if text.count >= maxIntegerDigits {
            return text
        }
        return text + String(digitChar)
    }

    /// Returns the canonical price text after typing the decimal
    /// separator. Inserts `"0"` first if the field is empty so the
    /// result always parses as a number (`"0.5"` rather than `".5"`).
    /// No-op when the currency disallows fractional digits or the
    /// separator is already present.
    public static func appendingDecimalSeparator(
        to text: String,
        currencyCode: String
    ) -> String {
        guard fractionDigits(forCurrencyCode: currencyCode) > 0 else { return text }
        if text.contains(canonicalSeparator) { return text }
        if text.isEmpty { return "0" + String(canonicalSeparator) }
        return text + String(canonicalSeparator)
    }

    /// Returns the canonical price text after a single backspace.
    /// Removes the trailing character; on `"0."` the dot is removed
    /// first so the integer part survives. Backspacing the empty
    /// string is a no-op.
    public static func backspaced(text: String) -> String {
        guard !text.isEmpty else { return text }
        return String(text.dropLast())
    }

    /// Clears the field. Exposed as a function to keep all numpad
    /// mutations in one place (and to match the other helpers'
    /// signature).
    public static func cleared() -> String { "" }

    // MARK: - Display

    /// Formats the canonical price text for the big amount label.
    ///
    /// Uses the locale's grouping separator on the integer part and
    /// the locale's decimal separator between integer and fraction;
    /// the fraction part is rendered exactly as typed (so trailing
    /// zeroes survive: `"1.20"` stays `"1.20"` and is not collapsed
    /// to `"1.2"`).
    ///
    /// An empty input renders as the locale's `"0"` so the label is
    /// never blank — the sheet styles it as a placeholder.
    public static func displayString(
        text: String,
        locale: Locale
    ) -> String {
        let groupingSeparator = locale.groupingSeparator ?? ""
        let decimalSeparator = locale.decimalSeparator ?? "."

        if text.isEmpty {
            return "0"
        }

        let parts = text.split(
            separator: canonicalSeparator,
            maxSplits: 1,
            omittingEmptySubsequences: false
        )
        let integerPart = parts.first.map(String.init) ?? ""
        let fractionPart: String? = parts.count > 1 ? String(parts[1]) : nil

        let groupedInteger = applyingGrouping(
            to: integerPart,
            separator: groupingSeparator
        )

        if let fractionPart {
            return groupedInteger + decimalSeparator + fractionPart
        }
        return groupedInteger
    }

    /// Inserts `separator` every three digits from the right of
    /// `digits`. Skips the work when the separator is empty (some
    /// locales return `""` for `groupingSeparator`).
    ///
    /// - Note: We do this by hand rather than going through
    /// `NumberFormatter` so trailing dots and zeroes survive the
    /// round-trip — formatters reject `"1."` and reformat `"1.20"`
    /// as `"1.2"`.
    private static func applyingGrouping(
        to digits: String,
        separator: String
    ) -> String {
        guard !separator.isEmpty, digits.count > 3 else { return digits }
        var result = ""
        result.reserveCapacity(digits.count + digits.count / 3)
        for (offset, char) in digits.reversed().enumerated() {
            if offset > 0 && offset % 3 == 0 {
                result.append(contentsOf: separator.reversed())
            }
            result.append(char)
        }
        return String(result.reversed())
    }
}

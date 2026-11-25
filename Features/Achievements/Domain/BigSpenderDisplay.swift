import Foundation

/// Shows Big Spender amounts in the user's base currency (C109).
///
/// The rule itself stays anchored to USD (`AchievementEvaluator
/// .bigSpenderUSDThreshold`) so the badge means the same thing for
/// everyone; only the copy is translated into money the user thinks in.
/// Converted amounts are rounded to two significant digits — "about
/// 5 900 ₽", not "5 932 ₽" — because the copy promises an estimate.
public struct BigSpenderDisplay: Sendable {

    public let baseCurrencyCode: String
    public let fxSnapshot: FXSnapshot?

    public init(baseCurrencyCode: String, fxSnapshot: FXSnapshot?) {
        self.baseCurrencyCode = baseCurrencyCode.uppercased()
        self.fxSnapshot = fxSnapshot
    }

    /// No base currency known: show the anchor as-is.
    public static let anchorOnly = BigSpenderDisplay(
        baseCurrencyCode: AchievementEvaluator.bigSpenderAnchorCurrency,
        fxSnapshot: nil
    )

    /// Falls back to the anchor currency when there is no rate, rather
    /// than showing a number in the wrong currency.
    public func amount(anchorAmount: Decimal) -> Money {
        let anchor = Money(amount: anchorAmount, currencyCode: AchievementEvaluator.bigSpenderAnchorCurrency)
        guard baseCurrencyCode != anchor.currencyCode,
              let converted = fxSnapshot?.convert(anchor, to: baseCurrencyCode) else {
            return anchor
        }
        return Money(amount: Self.roughly(converted.amount), currencyCode: converted.currencyCode)
    }

    public func formatted(anchorAmount: Decimal, locale: Locale = .current) -> String {
        amount(anchorAmount: anchorAmount).formatted(locale: locale, fractionDigits: 0)
    }

    /// Two significant digits for 100 and up, whole units below.
    static func roughly(_ value: Decimal) -> Decimal {
        let double = NSDecimalNumber(decimal: value).doubleValue
        guard double >= 100 else { return Decimal(double.rounded()) }
        let step = pow(10, floor(log10(double)) - 1)
        return Decimal((double / step).rounded() * step)
    }
}

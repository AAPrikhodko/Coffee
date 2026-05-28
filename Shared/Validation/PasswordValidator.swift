import Foundation

/// Stateless password validator used on sign-up forms.
///
/// Firebase itself enforces a 6-character minimum and that's the only hard
/// gate we keep at validate-time. Anything stronger (letter + digit, length
/// ≥ 8, mixed case, symbols) is surfaced through `strength(_:)` and rendered
/// as an inline warning in the UI so users can still submit a weak password
/// — the alternative (block submit) was too aggressive and confusing in
/// manual smoke (#14, C87 polish).
public enum PasswordValidator {
    /// Hard minimum enforced by Firebase Identity Toolkit. Below this the
    /// server itself rejects the request, so we mirror it here to fail fast
    /// in the UI without a roundtrip.
    public static let minimumLength = 6

    public static func validate(_ raw: String) -> ValidationResult {
        if raw.isEmpty {
            return .invalid(reason: .passwordEmpty)
        }
        if raw.count < minimumLength {
            return .invalid(reason: .passwordTooShort(minimum: minimumLength))
        }
        return .valid
    }

    /// Coarse strength estimation in the range 0..<4 used to drive the
    /// strength meter on sign-up. Intentionally simple — we do not try to
    /// estimate entropy or dictionary proximity; that is what the backend
    /// does via Identity Toolkit signals.
    ///
    /// `validate(_:)` only enforces a 6-char floor, but the strength meter
    /// keeps the more demanding 8-char baseline so a 6-7 char password still
    /// reads as ".weak" and triggers the inline warning (#14).
    public static func strength(_ raw: String) -> PasswordStrength {
        let recommendedLength = 8
        let hasLetter = raw.rangeOfCharacter(from: .letters) != nil
        let hasDigit = raw.rangeOfCharacter(from: .decimalDigits) != nil
        var score = 0
        // Baseline: ≥8 chars *and* a letter+digit mix. Lone-class passwords
        // ("password", "12345678") stay weak even at 8+ chars.
        if raw.count >= recommendedLength, hasLetter, hasDigit { score += 1 }
        if raw.count >= 12 { score += 1 }
        if raw.rangeOfCharacter(from: .symbols.union(.punctuationCharacters)) != nil { score += 1 }
        if raw.rangeOfCharacter(from: .uppercaseLetters) != nil
            && raw.rangeOfCharacter(from: .lowercaseLetters) != nil { score += 1 }
        return PasswordStrength(rawValue: min(score, 3)) ?? .weak
    }

    public static func matches(_ password: String, confirmation: String) -> ValidationResult {
        password == confirmation
            ? .valid
            : .invalid(reason: .passwordConfirmationMismatch)
    }
}

public enum PasswordStrength: Int, Sendable, CaseIterable {
    case weak = 0
    case fair = 1
    case good = 2
    case strong = 3
}

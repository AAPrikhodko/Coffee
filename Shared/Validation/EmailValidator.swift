import Foundation

/// Stateless email validator.
///
/// Deliberately lenient: we accept anything RFC-5322-ish that Firebase would
/// accept itself (`local@domain.tld`). The server is the ultimate authority;
/// the client check exists only to fail fast before a network round-trip and
/// to flip the submit button state.
public enum EmailValidator {
    private static let pattern = #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#

    public static func validate(_ raw: String) -> ValidationResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .invalid(reason: .emailEmpty)
        }
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
            return .invalid(reason: .emailMalformed)
        }
        return .valid
    }

    /// Normalized representation for submission — lowercased and whitespace-trimmed
    /// so `  Foo@Bar.com ` and `foo@bar.com` hit the same Firebase account.
    public static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

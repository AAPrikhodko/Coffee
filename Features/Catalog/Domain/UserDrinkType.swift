import Foundation

/// A drink type the user has created on top of the bundled catalog.
///
/// Lives at `/users/{uid}/drinkTypes/{id}` (D1 of the Phase 3 kickoff).
/// Records reference it by `drinkTypeID: String` — same contract as
/// system drink types — so the rest of the schema stays untouched.
/// User-typed ids use UUID strings, which never collide with the
/// camelCase ids of `CatalogDrinkType` (`espresso`, `flatWhite`, …).
///
/// We deliberately keep the model minimal: name + emoji + createdAt.
/// SF Symbol pickers and custom assets were considered and dropped —
/// emoji is Apple-native (every iOS keyboard has it), warm-feeling,
/// and avoids asset-management plumbing for v1.
public struct UserDrinkType: Equatable, Hashable, Identifiable, Sendable {

    /// Stable identifier. UUID so it never collides with the
    /// camelCase ids of the bundled `CatalogDrinkType`.
    public let id: UUID

    /// Display name shown in pickers and on records. Trimmed,
    /// non-empty, ≤ `maxNameCharacters`.
    public let name: String

    /// Single extended grapheme cluster representing an emoji.
    /// One character — not a string of emojis. Validated through
    /// `validate(name:emoji:)`.
    public let emoji: String

    /// Wall-clock instant the user added this drink. Drives
    /// recency-first ordering in the picker.
    public let createdAt: Date

    public init(id: UUID, name: String, emoji: String, createdAt: Date) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.createdAt = createdAt
    }
}

// MARK: - Validation

extension UserDrinkType {

    /// Maximum number of characters the user-facing name may
    /// contain after trimming. Mirrors the same UX cap the iOS
    /// Reminders app applies to list titles — large enough to fit
    /// "Iced Cinnamon Almond Macchiato", short enough to render
    /// in one line of the picker row.
    public static let maxNameCharacters: Int = 30

    public enum ValidationError: Error, Equatable, Sendable {
        case nameEmpty
        case nameTooLong(maxCharacters: Int)
        case emojiEmpty
        case emojiTooManyCharacters
        case emojiNotAnEmoji
    }

    /// Cleans up user input before persisting. Rules:
    ///
    /// - `name`: trims surrounding whitespace, rejects empty, caps
    ///   at `maxNameCharacters` *after* trimming so dangling spaces
    ///   don't eat the budget.
    /// - `emoji`: trims whitespace, must contain exactly one
    ///   `Character`, and that character must have at least one
    ///   scalar with `isEmojiPresentation` so plain ASCII letters
    ///   ("A"`, `"1"`) don't slip through.
    ///
    /// Returns the normalised pair on success — call sites use the
    /// cleaned name/emoji rather than re-trimming.
    public static func validate(
        name: String,
        emoji: String
    ) -> Result<(name: String, emoji: String), ValidationError> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return .failure(.nameEmpty) }
        guard trimmedName.count <= maxNameCharacters else {
            return .failure(.nameTooLong(maxCharacters: maxNameCharacters))
        }

        let trimmedEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmoji.isEmpty else { return .failure(.emojiEmpty) }
        guard trimmedEmoji.count == 1 else { return .failure(.emojiTooManyCharacters) }
        guard let firstCharacter = trimmedEmoji.first,
              firstCharacter.isCoffeeEmoji else {
            return .failure(.emojiNotAnEmoji)
        }

        return .success((name: trimmedName, emoji: trimmedEmoji))
    }
}

// MARK: - Character helpers

private extension Character {
    /// True when this single grapheme is renderable as an emoji.
    /// Named `isCoffeeEmoji` to avoid colliding with future
    /// Foundation extensions that may add a generic `isEmoji`.
    ///
    /// Two paths qualify:
    /// 1. At least one scalar has `isEmojiPresentation = true` —
    ///    the natural-emoji case like ☕ 🍵 🥛.
    /// 2. The grapheme has a scalar with `isEmoji = true` plus
    ///    U+FE0F (VARIATION SELECTOR-16) — the explicit emoji
    ///    form of dual-purpose characters like ☕️ 🍽️ ☎️.
    ///    The system place/drink catalogs ship glyphs of this
    ///    shape, so users would be surprised if "the same" emoji
    ///    got rejected when they typed it for a custom entry.
    ///
    /// We deliberately don't accept bare `isEmoji = true` (which
    /// is `true` for ASCII digits and `#`, `*`) without VS16
    /// because those render as plain text glyphs.
    var isCoffeeEmoji: Bool {
        let scalars = unicodeScalars
        if scalars.contains(where: { $0.properties.isEmojiPresentation }) {
            return true
        }
        let hasVS16 = scalars.contains(where: { $0.value == 0xFE0F })
        let hasEmojiBase = scalars.contains(where: { $0.properties.isEmoji })
        return hasVS16 && hasEmojiBase
    }
}

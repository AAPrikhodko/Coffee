import Foundation

/// A place type the user has created on top of the bundled catalog.
///
/// Lives at `/users/{uid}/placeTypes/{id}` (D1 of the Phase 3
/// kickoff). Records reference it by `placeTypeID: String` — same
/// contract as system place types — so the rest of the schema
/// stays untouched. User-typed ids use UUID strings, which never
/// collide with the camelCase ids of `CatalogPlaceType` (`cafe`,
/// `trainStation`, …).
///
/// Shape rationale
/// ---------------
///
/// We mirror `UserDrinkType` byte-for-byte: name + emoji + createdAt.
/// The bundled catalog renders system places with SF Symbols (a
/// strong Apple-look that fits the rest of the app), but that asset
/// vocabulary doesn't extend to user-authored content — letting a
/// user pick from 4000 SF Symbols would be a UX disaster, and there
/// is no Apple-blessed "user icon" set. Emoji is the natural fit:
/// every iOS keyboard ships with it, every locale renders it without
/// translation, and it matches the precedent set by `UserDrinkType`.
///
/// We deliberately keep `name` + `emoji` validation identical to
/// `UserDrinkType.validate`. Pickers and rows render the two
/// surfaces side-by-side, so any divergence in input rules would
/// just confuse the user ("why does the drink form accept this
/// emoji but the place form doesn't?").
public struct UserPlaceType: Equatable, Hashable, Identifiable, Sendable {

    /// Stable identifier. UUID so it never collides with the
    /// camelCase ids of the bundled `CatalogPlaceType`.
    public let id: UUID

    /// Display name shown in pickers. Trimmed, non-empty,
    /// ≤ `maxNameCharacters`.
    public let name: String

    /// Single extended grapheme cluster representing an emoji.
    /// One character — not a string of emojis. Validated through
    /// `validate(name:emoji:)`.
    public let emoji: String

    /// Wall-clock instant the user added this place type. Drives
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

extension UserPlaceType {

    /// Maximum number of characters the user-facing name may
    /// contain after trimming. Same cap as `UserDrinkType` —
    /// long enough for "My favourite neighbourhood roastery",
    /// short enough to render in one line of the picker row.
    public static let maxNameCharacters: Int = 30

    public enum ValidationError: Error, Equatable, Sendable {
        case nameEmpty
        case nameTooLong(maxCharacters: Int)
        case emojiEmpty
        case emojiTooManyCharacters
        case emojiNotAnEmoji
    }

    /// Cleans up user input before persisting. Identical contract
    /// to `UserDrinkType.validate(name:emoji:)`; see that doc
    /// comment for the per-rule rationale. Returns the normalised
    /// pair on success.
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
              firstCharacter.isPlaceEmoji else {
            return .failure(.emojiNotAnEmoji)
        }

        return .success((name: trimmedName, emoji: trimmedEmoji))
    }
}

// MARK: - Character helpers

private extension Character {
    /// True when this single grapheme is renderable as an emoji.
    /// Named `isPlaceEmoji` to avoid colliding with the same
    /// extension on `Character` declared in `UserDrinkType.swift`
    /// (Swift forbids duplicate declarations of the same property
    /// on a type even across files in the same module).
    ///
    /// Two paths qualify:
    /// 1. At least one scalar has `isEmojiPresentation = true` —
    ///    the common case for "naturally emoji" characters like
    ///    ☕ 🏠 🌳.
    /// 2. The grapheme contains a scalar with `isEmoji = true` AND
    ///    U+FE0F (VARIATION SELECTOR-16) — the explicit emoji
    ///    presentation form of dual-purpose characters like ✈️
    ///    🍽️ 🏖️. Without this branch our system catalog itself
    ///    (which already uses these glyphs for `airport`,
    ///    `restaurant`, …) couldn't be reproduced as a custom
    ///    place type.
    ///
    /// We deliberately don't accept bare `isEmoji = true` because
    /// that property is `true` for ASCII digits (`"1"`, `"#"`)
    /// without the VS16 modifier, which renders as plain text.
    var isPlaceEmoji: Bool {
        let scalars = unicodeScalars
        if scalars.contains(where: { $0.properties.isEmojiPresentation }) {
            return true
        }
        let hasVS16 = scalars.contains(where: { $0.value == 0xFE0F })
        let hasEmojiBase = scalars.contains(where: { $0.properties.isEmoji })
        return hasVS16 && hasEmojiBase
    }
}

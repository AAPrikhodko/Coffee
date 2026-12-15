import SwiftUI

/// Shared edit / add sheet for `UserDrinkType` and `UserPlaceType`
/// (Phase 7 / C77 + polish v1). Both kinds have identical shape —
/// `id` (locked) + `name` (string ≤30 chars) + `emoji` (single grapheme)
/// + `createdAt` (locked) — so a single sheet handles add and edit
/// for both, dispatched on `Kind`.
///
/// C77 polish v1: added `.newDrinkType` / `.newPlaceType` cases so
/// the same sheet drives the toolbar `+` add flow on the list views.
/// Visual recipe stays identical for add and edit; only the title,
/// pre-fill, and Save-enable predicate differ. We deliberately do
/// **not** use `AddCustom*Sheet` from AddRecord here — those are
/// tightly coupled to `AddRecordViewModel`, while this sheet just
/// returns `(name, emoji)` through a closure.
///
/// Visual recipe is intentionally byte-for-byte identical to the
/// `AddCustom*Sheet` family in `AddRecord/Presentation/`:
///
/// - Big circular preview at the top (96pt circle with current emoji).
/// - 2×5 grid of quick-pick chips (kind-specific glyphs) + a "More"
///   tile that raises the system emoji keyboard via `EmojiKeyboardField`.
/// - Single-line name field with live `n/30` counter and validation
///   error hint.
/// - Toolbar: leading `Cancel`, trailing `Save` (disabled when the
///   form is invalid OR identical to the original — Apple Settings
///   pattern: no-op save is silently blocked, no toast).
///
/// We deliberately do **not** abstract this with `AddCustom*Sheet`
/// for v1 — those sheets are tightly coupled to `AddRecordViewModel`
/// (`isMutatingCustomDrinkTypes`, `customDrinkTypeError`,
/// `addCustomDrinkType`) and refactoring them carries regression
/// risk for AddRecord flows. Shared visual language is enough; the
/// behavioural seam stays at the call-site.
///
/// On Save: validates via the matching `UserDrinkType.validate` /
/// `UserPlaceType.validate`, calls the parent VM's update closure
/// async, dismisses on success, leaves the sheet open with the
/// validation hint on failure.
struct EditCatalogItemSheet: View {

    /// What we're editing. Carries both the original value (for
    /// pre-fill + change detection) and the kind-specific quick-pick
    /// vocabulary so the call-site doesn't need to thread it.
    enum Kind {
        case drinkType(initial: UserDrinkType)
        case placeType(initial: UserPlaceType)
        case newDrinkType
        case newPlaceType

        /// Default emoji seeded for the add flow. Picked to match
        /// `AddCustomDrinkTypeSheet.defaultEmoji` / `AddCustomPlaceTypeSheet.defaultEmoji`
        /// — same form-validity-on-open guarantee.
        static let newDrinkTypeDefaultEmoji = "☕"
        static let newPlaceTypeDefaultEmoji = "🏠"

        /// `true` for the add flow — drives `canSave` (skip change
        /// detection) and a slightly different copy in the toolbar
        /// title.
        var isNew: Bool {
            switch self {
            case .newDrinkType, .newPlaceType: return true
            case .drinkType, .placeType: return false
            }
        }

        var initialName: String {
            switch self {
            case .drinkType(let initial): return initial.name
            case .placeType(let initial): return initial.name
            case .newDrinkType, .newPlaceType: return ""
            }
        }

        var initialEmoji: String {
            switch self {
            case .drinkType(let initial): return initial.emoji
            case .placeType(let initial): return initial.emoji
            case .newDrinkType: return Self.newDrinkTypeDefaultEmoji
            case .newPlaceType: return Self.newPlaceTypeDefaultEmoji
            }
        }

        var quickPicks: [String] {
            switch self {
            // Mirrors `AddCustomDrinkTypeSheet.quickPicks` byte-for-byte
            // so the picker on AddRecord and the edit sheet on Settings
            // offer the same set — users don't see one tool with extra
            // glyphs and another without.
            case .drinkType, .newDrinkType:
                return ["☕", "🍵", "🧋", "🥤", "🥛", "🌱", "🍫", "🍨", "🍯"]
            // Mirrors `AddCustomPlaceTypeSheet.quickPicks` byte-for-byte.
            case .placeType, .newPlaceType:
                return ["🏠", "🏢", "☕", "🍽️", "🍸", "✈️", "🚆", "🌳", "🏨"]
            }
        }

        var navigationTitleKey: LocalizedStringKey {
            switch self {
            case .drinkType:    return "settings.myCatalogs.edit.drinkType.title"
            case .placeType:    return "settings.myCatalogs.edit.placeType.title"
            case .newDrinkType: return "settings.myCatalogs.add.drinkType.title"
            case .newPlaceType: return "settings.myCatalogs.add.placeType.title"
            }
        }

        var maxNameCharacters: Int {
            switch self {
            case .drinkType, .newDrinkType: return UserDrinkType.maxNameCharacters
            case .placeType, .newPlaceType: return UserPlaceType.maxNameCharacters
            }
        }

        /// Runs the kind-specific validator. We don't surface the
        /// specific failure case in copy (drink and place share
        /// the same set of errors), but we do gate the Save button.
        func validate(name: String, emoji: String) -> Bool {
            switch self {
            case .drinkType, .newDrinkType:
                return (try? UserDrinkType.validate(name: name, emoji: emoji).get()) != nil
            case .placeType, .newPlaceType:
                return (try? UserPlaceType.validate(name: name, emoji: emoji).get()) != nil
            }
        }
    }

    let kind: Kind
    /// Closure that performs the actual write through `MyCatalogsViewModel`.
    /// Returns `true` on commit, `false` on validation/network failure.
    /// Sheet stays open on `false` (user can retry / fix).
    let onSave: (_ name: String, _ emoji: String) async -> Bool

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var emoji: String
    @State private var isEmojiKeyboardActive: Bool = false
    @State private var isSaving: Bool = false
    @FocusState private var nameFocused: Bool

    init(kind: Kind, onSave: @escaping (_ name: String, _ emoji: String) async -> Bool) {
        self.kind = kind
        self.onSave = onSave
        _name = State(initialValue: kind.initialName)
        _emoji = State(initialValue: kind.initialEmoji)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.xl) {
                    preview
                    quickPickGrid
                    nameField
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.lg)
                .padding(.bottom, AppSpacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.app.sheetBackground.ignoresSafeArea())
            .navigationTitle(kind.navigationTitleKey)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { nameFocused = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isSaving)
        .background(emojiKeyboardField)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("common.cancel") { dismiss() }
                .disabled(isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("common.save") { Task { await save() } }
                .disabled(!canSave)
        }
    }

    /// Save is enabled iff (a) inputs validate AND (b) — for edit
    /// only — at least one of name/emoji actually changed (Apple
    /// no-op-write idiom). Add flow skips (b) since "no change vs
    /// initial" is meaningless for an empty draft.
    /// Trim-comparison on name avoids "save" lighting up just
    /// because the user added a trailing space.
    private var canSave: Bool {
        guard !isSaving else { return false }
        guard kind.validate(name: name, emoji: emoji) else { return false }
        if kind.isNew { return true }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed != kind.initialName) || (emoji != kind.initialEmoji)
    }

    // MARK: - Preview

    @ViewBuilder
    private var preview: some View {
        ZStack {
            Circle().fill(Color.app.surfaceRaised)
            Circle().stroke(Color.app.borderSubtle, lineWidth: 0.5)
            Text(emoji).font(.system(size: 56))
        }
        .frame(width: 96, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("settings.myCatalogs.edit.preview.a11y")
        .accessibilityValue(Text(emoji))
    }

    // MARK: - Quick-pick grid

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: AppSpacing.sm), count: 5)
    }

    @ViewBuilder
    private var quickPickGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: AppSpacing.sm) {
            ForEach(kind.quickPicks, id: \.self) { pick in
                quickPickChip(pick)
            }
            moreChip
        }
    }

    @ViewBuilder
    private func quickPickChip(_ pick: String) -> some View {
        Button {
            emoji = pick
            nameFocused = true
        } label: {
            chipBackground(isSelected: emoji == pick) {
                Text(pick).font(.system(size: 28))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(emoji == pick ? .isSelected : [])
    }

    @ViewBuilder
    private var moreChip: some View {
        Button {
            nameFocused = false
            isEmojiKeyboardActive = true
        } label: {
            chipBackground(isSelected: false) {
                Image(systemName: "face.smiling")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("settings.myCatalogs.edit.moreEmoji")
    }

    @ViewBuilder
    private func chipBackground<Content: View>(
        isSelected: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    isSelected
                        ? Color.app.brandPrimary.opacity(0.12)
                        : Color.app.surfaceRaised
                )
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isSelected ? Color.app.brandPrimary : Color.app.borderSubtle,
                    lineWidth: isSelected ? 1.5 : 0.5
                )
            content()
        }
        .frame(height: 56)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Hidden emoji keyboard host

    @ViewBuilder
    private var emojiKeyboardField: some View {
        EmojiKeyboardField(isActive: $isEmojiKeyboardActive) { picked in
            emoji = picked
            nameFocused = true
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: - Name field

    @ViewBuilder
    private var nameField: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(alignment: .center, spacing: AppSpacing.sm) {
                TextField("settings.myCatalogs.edit.name.placeholder", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
                Text("\(name.count)/\(kind.maxNameCharacters)")
                    .font(.app.caption2)
                    .monospacedDigit()
                    .foregroundStyle(
                        name.count > kind.maxNameCharacters
                            ? Color.app.error
                            : Color.app.textTertiary
                    )
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.app.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.app.borderSubtle, lineWidth: 0.5)
            )
        }
    }

    // MARK: - Save

    @MainActor
    private func save() async {
        guard canSave else { return }
        isSaving = true
        defer { isSaving = false }
        let didCommit = await onSave(name, emoji)
        if didCommit { dismiss() }
    }
}

#if DEBUG
#Preview("Edit drink type") {
    EditCatalogItemSheet(
        kind: .drinkType(
            initial: UserDrinkType(
                id: UUID(),
                name: "Matcha Latte",
                emoji: "🍵",
                createdAt: .now
            )
        ),
        onSave: { _, _ in true }
    )
}

#Preview("Edit place type") {
    EditCatalogItemSheet(
        kind: .placeType(
            initial: UserPlaceType(
                id: UUID(),
                name: "Bookshop café",
                emoji: "📚",
                createdAt: .now
            )
        ),
        onSave: { _, _ in true }
    )
}
#endif

import SwiftUI

/// "Add custom drink" form, presented as a medium-detent sheet from
/// the drink picker's toolbar `+`.
///
/// The sheet is built around a single idea: **picking the icon should
/// take one tap**, not a trip into the system keyboard. SwiftUI's
/// `TextField` can't programmatically open the emoji keyboard, so
/// asking the user to "type an emoji" lands them in a buttery
/// alphabetical layout where they see no obvious affordance for the
/// emoji panel — which was the C32-polish bug report we fixed here.
///
/// Layout:
/// - Big circular preview at the top (default `☕`, swaps live as the
///   user picks). It anchors the eye and confirms the choice without
///   reading the chip grid below.
/// - 2×5 grid of coffee-themed quick picks + a "More" tile that
///   raises the system emoji keyboard via `EmojiKeyboardField`.
/// - Name field with a live `n/30` counter and inline error hint.
///
/// Validation is symmetric: the toolbar "Add" button consults the
/// **same** `UserDrinkType.validate` predicate as the domain layer,
/// so the user never gets to tap "Add" only to be rejected by the
/// model. This was the second half of the bug — the previous client
/// check accepted any non-empty `emoji`, including ASCII letters.
struct AddCustomDrinkTypeSheet: View {

    @Bindable var viewModel: AddRecordViewModel
    /// Called when the sheet finishes interacting. `didSave == true`
    /// when a new drink type was persisted (the parent picker pops
    /// itself in response, so the user sees their pick stamped on
    /// the form).
    let onClose: (_ didSave: Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var emoji: String = AddCustomDrinkTypeSheet.defaultEmoji
    @State private var isEmojiKeyboardActive: Bool = false
    @FocusState private var nameFocused: Bool

    /// Default selection seeded into the preview so the form is
    /// valid the moment the user types a name. Picked because it's
    /// the universal "coffee" symbol — feels native to the app's
    /// theme, and reduces decision fatigue for the most common case
    /// ("I drink coffee, just give me a name field").
    static let defaultEmoji: String = "☕"

    /// Coffee-themed quick picks in the 2×5 grid (last cell is the
    /// "More" affordance). Order is curated, not random:
    /// 1. Hot coffees + tea → daily core.
    /// 2. Cold drinks + dairy → second-tier popularity.
    /// 3. Sweet/garnish → niche but useful for desserts and matcha.
    /// Keeping the list to 9 leaves room for the More tile without
    /// pushing the grid past two rows on the smallest iPhone.
    static let quickPicks: [String] = [
        "☕", "🍵", "🧋", "🥤", "🥛",
        "🌱", "🍫", "🍨", "🍯",
    ]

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
            .navigationTitle("addRecord.customDrink.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { nameFocused = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isMutatingCustomDrinkTypes)
        .background(emojiKeyboardField)
    }

    // MARK: - Preview

    @ViewBuilder
    private var preview: some View {
        ZStack {
            Circle()
                .fill(Color.app.surfaceRaised)
            Circle()
                .stroke(Color.app.borderSubtle, lineWidth: 0.5)
            Text(emoji)
                .font(.system(size: 56))
        }
        .frame(width: 96, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("addRecord.customDrink.preview")
        .accessibilityValue(Text(emoji))
    }

    // MARK: - Quick-pick grid

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: AppSpacing.sm), count: 5)
    }

    @ViewBuilder
    private var quickPickGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: AppSpacing.sm) {
            ForEach(Self.quickPicks, id: \.self) { pick in
                quickPickChip(pick)
            }
            moreChip
        }
    }

    @ViewBuilder
    private func quickPickChip(_ pick: String) -> some View {
        Button {
            emoji = pick
            // Refocus the name so muscle memory ("tap chip → keep
            // typing") works without an extra tap.
            nameFocused = true
        } label: {
            chipBackground(isSelected: emoji == pick) {
                Text(pick).font(.system(size: 28))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addRecord.customDrink.quickPick.\(pick)")
        .accessibilityAddTraits(emoji == pick ? .isSelected : [])
    }

    @ViewBuilder
    private var moreChip: some View {
        Button {
            // Take focus away from name first — UIKit's
            // becomeFirstResponder can fight an already-focused
            // SwiftUI field if we don't yield it explicitly.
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
        .accessibilityLabel("addRecord.customDrink.moreEmoji")
        .accessibilityIdentifier("addRecord.customDrink.moreEmoji")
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

    /// Mounted in `.background` so the field exists in the hierarchy
    /// regardless of whether the keyboard is currently showing — that
    /// way `becomeFirstResponder()` finds a real `UIView` to attach
    /// to on the first "More" tap.
    @ViewBuilder
    private var emojiKeyboardField: some View {
        EmojiKeyboardField(isActive: $isEmojiKeyboardActive) { picked in
            emoji = picked
            // Send focus back to name so the user can immediately
            // continue typing the drink's name.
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
                TextField("addRecord.customDrink.name.placeholder", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
                    .accessibilityIdentifier("addRecord.customDrink.name")
                Text("\(name.count)/\(UserDrinkType.maxNameCharacters)")
                    .font(.app.caption2)
                    .monospacedDigit()
                    .foregroundStyle(
                        name.count > UserDrinkType.maxNameCharacters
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

            if let hint = nameHint {
                Text(hint)
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.error)
                    .padding(.horizontal, AppSpacing.xs)
            } else {
                Text("addRecord.customDrink.footer")
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.textTertiary)
                    .padding(.horizontal, AppSpacing.xs)
            }
        }
    }

    private var nameHint: LocalizedStringKey? {
        guard name.count > UserDrinkType.maxNameCharacters else { return nil }
        return "addRecord.customDrink.name.tooLong \(UserDrinkType.maxNameCharacters)"
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.customDrink.cancel") {
                onClose(false)
            }
            .disabled(viewModel.isMutatingCustomDrinkTypes)
            .accessibilityIdentifier("addRecord.customDrink.cancel")
        }
        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.isMutatingCustomDrinkTypes {
                ProgressView()
            } else {
                Button("addRecord.customDrink.save") {
                    Task { await save() }
                }
                .fontWeight(.semibold)
                .disabled(!isClientSideValid)
                .accessibilityIdentifier("addRecord.customDrink.save")
            }
        }
    }

    // MARK: - Validation & save

    /// Mirrors the domain predicate exactly so the "Add" button only
    /// lights up for input the model will actually accept. The old
    /// implementation diverged here — it allowed any non-empty
    /// `emoji`, including a single ASCII letter, which led to the
    /// dreaded "tap Add → see error alert" UX.
    private var isClientSideValid: Bool {
        if case .success = UserDrinkType.validate(name: name, emoji: emoji) {
            return true
        }
        return false
    }

    private func save() async {
        guard isClientSideValid else { return }
        let didSave = await viewModel.addCustomDrinkType(name: name, emoji: emoji)
        if didSave { onClose(true) }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Add custom drink — empty") {
    let container = ServiceContainer.preview()
    return AddCustomDrinkTypeSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository
        ),
        onClose: { _ in }
    )
}
#endif

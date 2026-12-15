import SwiftUI

/// "Add custom place" form, presented as a medium-detent sheet from
/// the place-type picker's toolbar `+`.
///
/// Mirrors `AddCustomDrinkTypeSheet` byte-for-byte — same large
/// preview, same 2×5 grid of quick-pick chips, same hidden
/// `EmojiKeyboardField` for "More emoji". The only thing that
/// changes is the curated quick-pick set, which leans into
/// place-y emojis (homes, offices, transport, parks) instead of
/// coffee variants.
///
/// Validation is symmetric: the toolbar "Add" button consults the
/// **same** `UserPlaceType.validate` predicate as the domain layer,
/// so the user never gets to tap "Add" only to be rejected by the
/// model.
struct AddCustomPlaceTypeSheet: View {

    @Bindable var viewModel: AddRecordViewModel
    /// Called when the sheet finishes interacting. `didSave == true`
    /// when a new place type was persisted (the parent picker pops
    /// itself in response, so the user sees their pick stamped on
    /// the form).
    let onClose: (_ didSave: Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var emoji: String = AddCustomPlaceTypeSheet.defaultEmoji
    @State private var isEmojiKeyboardActive: Bool = false
    @FocusState private var nameFocused: Bool

    /// Default selection seeded into the preview so the form is
    /// valid the moment the user types a name. 📍 is the universal
    /// "place" symbol — it matches the bundled "other" entry's
    /// emoji and reads as a generic pin in any locale.
    static let defaultEmoji: String = "📍"

    /// Place-themed quick picks in the 2×5 grid (last cell is the
    /// "More" affordance). Order is curated:
    /// 1. Daily anchors (home / office / cafe / restaurant) → top.
    /// 2. Transport hubs (airport / station) → mid.
    /// 3. Leisure (park / bar / hotel) → bottom.
    /// Keeping the list to 9 leaves room for the More tile without
    /// pushing the grid past two rows on the smallest iPhone.
    static let quickPicks: [String] = [
        "🏠", "🏢", "☕", "🍽️", "🍸",
        "✈️", "🚆", "🌳", "🏨",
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
            .navigationTitle("addRecord.customPlace.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { nameFocused = true }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isMutatingCustomPlaceTypes)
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
        .accessibilityLabel("addRecord.customPlace.preview")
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
        .accessibilityIdentifier("addRecord.customPlace.quickPick.\(pick)")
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
        .accessibilityLabel("addRecord.customPlace.moreEmoji")
        .accessibilityIdentifier("addRecord.customPlace.moreEmoji")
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
                TextField("addRecord.customPlace.name.placeholder", text: $name)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await save() } }
                    .accessibilityIdentifier("addRecord.customPlace.name")
                Text("\(name.count)/\(UserPlaceType.maxNameCharacters)")
                    .font(.app.caption2)
                    .monospacedDigit()
                    .foregroundStyle(
                        name.count > UserPlaceType.maxNameCharacters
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
                Text("addRecord.customPlace.footer")
                    .font(.app.caption2)
                    .foregroundStyle(Color.app.textTertiary)
                    .padding(.horizontal, AppSpacing.xs)
            }
        }
    }

    private var nameHint: LocalizedStringKey? {
        guard name.count > UserPlaceType.maxNameCharacters else { return nil }
        return "addRecord.customPlace.name.tooLong \(UserPlaceType.maxNameCharacters)"
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.customPlace.cancel") {
                onClose(false)
            }
            .disabled(viewModel.isMutatingCustomPlaceTypes)
            .accessibilityIdentifier("addRecord.customPlace.cancel")
        }
        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.isMutatingCustomPlaceTypes {
                ProgressView()
            } else {
                Button("addRecord.customPlace.save") {
                    Task { await save() }
                }
                .fontWeight(.semibold)
                .disabled(!isClientSideValid)
                .accessibilityIdentifier("addRecord.customPlace.save")
            }
        }
    }

    // MARK: - Validation & save

    /// Mirrors the domain predicate exactly so the "Add" button only
    /// lights up for input the model will actually accept.
    private var isClientSideValid: Bool {
        if case .success = UserPlaceType.validate(name: name, emoji: emoji) {
            return true
        }
        return false
    }

    private func save() async {
        guard isClientSideValid else { return }
        let didSave = await viewModel.addCustomPlaceType(name: name, emoji: emoji)
        if didSave { onClose(true) }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Add custom place — empty") {
    let container = ServiceContainer.preview()
    return AddCustomPlaceTypeSheet(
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

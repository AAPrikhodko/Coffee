import SwiftUI

/// Settings → My Catalogs → Drinks (Phase 7 / C77 + polish v1).
///
/// Lists the user's custom drink types with swipe Edit + Delete and
/// a toolbar `+` for adding new drinks (gated by entitlements; Free
/// users beyond the cap raise `PaywallSheet`).
///
/// C77 polish v1 — visual consistency
/// ----------------------------------
/// Switched from `List(.insetGrouped)` to a coffee-pill `ScrollView { VStack }`
/// to match the My Catalogs hub and the Settings root. Inset divider
/// between rows, single rounded card per section, brand shadow.
/// Swipe gesture is custom (`SwipeableRow`) — see that file for the
/// gesture model. We deliberately surface two actions on swipe
/// (Edit + Delete) since `Catalog item` is a namable atom and
/// "edit-on-swipe" is a natural primary affordance — the existing
/// "tap row → open edit sheet" stays as the obvious primary tap
/// target, swipe is the shortcut.
///
/// Empty state — coffee-warm copy
/// ------------------------------
/// Headline + body that reads like a friendly invitation rather than
/// a "go away and find a +" instruction. Primary CTA goes straight
/// into the add flow (gated by entitlements — same gate as the
/// toolbar `+`).
///
/// Delete confirmation alert tells the user that records still
/// referencing the drink will render as "Unknown drink" — this is
/// what `Choice.resolve(...)` does for orphan ids today, no schema
/// change. We don't ask if they want to re-stamp the records:
/// that would mutate audit data on records they didn't open.
struct MyDrinkTypesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var editing: UserDrinkType?
    @State private var pendingDelete: UserDrinkType?
    @State private var isAddSheetPresented: Bool = false
    @State private var openRowID: UUID?

    var body: some View {
        Group {
            if viewModel.drinkTypes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.drinks.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { addToolbar }
        .sheet(item: $editing) { item in
            EditCatalogItemSheet(
                kind: .drinkType(initial: item),
                onSave: { name, emoji in
                    await viewModel.updateDrinkType(
                        id: item.id,
                        newName: name,
                        newEmoji: emoji
                    )
                }
            )
        }
        .sheet(isPresented: $isAddSheetPresented) {
            EditCatalogItemSheet(
                kind: .newDrinkType,
                onSave: { name, emoji in
                    await viewModel.addDrinkType(name: name, emoji: emoji)
                }
            )
        }
        .sheet(isPresented: paywallSheetBinding) {
            PaywallSheet(block: viewModel.paywallBlock) {
                viewModel.dismissPaywall()
            }
        }
        .alert(
            "settings.myCatalogs.delete.confirm.title",
            isPresented: deleteConfirmBinding,
            presenting: pendingDelete
        ) { item in
            Button("settings.myCatalogs.delete.confirm.cta", role: .destructive) {
                Task { await viewModel.deleteDrinkType(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.drinks.delete.message \(item.emoji) \(item.name)")
        }
        .overlay { if viewModel.isMutating { mutatingOverlay } }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var addToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                presentAddSheet()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
            }
            .accessibilityLabel("settings.myCatalogs.drinks.add.a11y")
            .disabled(!viewModel.offersUpgrade && !viewModel.canAddCustomEntity(.drinkType))
        }
    }

    private func presentAddSheet() {
        if viewModel.requestPresentAddCustomSheet(.drinkType) {
            isAddSheetPresented = true
        }
        // else: VM populated `paywallBlock` and `paywallSheetBinding`
        // raises PaywallSheet automatically.
    }

    // MARK: - List (coffee-pill)

    @ViewBuilder
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                sectionHeader
                cardSection
                footerHint
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.xl)
        }
    }

    @ViewBuilder
    private var sectionHeader: some View {
        HStack(spacing: AppSpacing.xs) {
            Text("settings.myCatalogs.drinks.section.header")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)

            Spacer(minLength: 0)

            // Counter mirrors AddRecord picker headers byte-for-byte
            // (visibility rules + lock glyph + brand CTA colour).
            // See `MyCatalogsSectionCounter` for the full rationale.
            MyCatalogsSectionCounter(
                count: viewModel.drinkTypes.count,
                limit: viewModel.customEntityLimit(.drinkType),
                offersUpgrade: viewModel.offersUpgrade
            )
        }
        .padding(.horizontal, AppSpacing.md)
    }

    @ViewBuilder
    private var cardSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(viewModel.drinkTypes.enumerated()), id: \.element.id) { index, item in
                SwipeableRow(
                    rowID: item.id,
                    openRowID: $openRowID,
                    actions: [
                        SwipeableRow.Action(
                            titleKey: "common.edit",
                            systemImage: "pencil",
                            role: nil,
                            tint: Color.orange,
                            perform: { editing = item }
                        ),
                        SwipeableRow.Action(
                            titleKey: "common.delete",
                            systemImage: "trash",
                            role: .destructive,
                            tint: Color.app.error,
                            perform: { pendingDelete = item }
                        ),
                    ]
                ) {
                    rowBody(for: item)
                }

                if index < viewModel.drinkTypes.count - 1 {
                    rowDivider
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppShape.lg.fill(Color.app.surfaceRaised))
        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .compositingGroup()
        .appShadow(.soft)
        .clipShape(AppShape.lg)
    }

    /// Static row body — no `Button` wrapper, no chevron.
    /// Edit / delete actions live exclusively under the swipe gesture
    /// (C77 polish v2): we removed tap-to-edit because it duplicated
    /// swipe-Edit and created a `Button` × `DragGesture` conflict
    /// where short swipes registered as taps and dropped the user
    /// straight into the edit sheet. Discoverability of the swipe
    /// affordance is carried by the section footer copy.
    @ViewBuilder
    private func rowBody(for item: UserDrinkType) -> some View {
        HStack(spacing: AppSpacing.md) {
            Text(item.emoji)
                .font(.system(size: 28))
                .frame(width: 36, height: 36)

            Text(item.name)
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 56)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.app.surfaceRaised)
        .contentShape(Rectangle())
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 36 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    /// Two-line footer — first line carries the **value framing**
    /// ("your personal drink shelf"), second line is a subtle
    /// gesture hint replacing the chevron+button affordances we
    /// dropped in polish v2. Visual hierarchy mirrors Apple's
    /// inset-grouped Form footer (`footnote textSecondary` over
    /// `caption2 textTertiary`), so the row reads as "warm copy
    /// with a procedural tail" rather than two equally-loud lines.
    @ViewBuilder
    private var footerHint: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if CustomCatalogCounter.isAtProtectiveCap(
                count: viewModel.drinkTypes.count,
                limit: viewModel.customEntityLimit(.drinkType),
                offersUpgrade: viewModel.offersUpgrade
            ) {
                Text(CustomCatalogCapCopy.key(for: .drinkType, limit: CustomEntityKind.drinkType.protectiveCap))
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Text("settings.myCatalogs.drinks.footer.value")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
            Text("settings.myCatalogs.drinks.footer.gesture")
                .font(.app.caption2)
                .foregroundStyle(Color.app.textTertiary)
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.top, AppSpacing.xs)
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        EmptyState(
            "settings.myCatalogs.drinks.empty.title",
            description: "settings.myCatalogs.drinks.empty.description",
            icon: .coffee,
            actionTitle: "settings.myCatalogs.drinks.empty.cta",
            action: presentAddSheet
        )
    }

    // MARK: - Mutating overlay

    @ViewBuilder
    private var mutatingOverlay: some View {
        Color.app.background.opacity(0.6)
            .ignoresSafeArea()
            .overlay {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(Color.app.brandPrimary)
                    .scaleEffect(1.2)
            }
    }

    // MARK: - Helpers

    private var deleteConfirmBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { newValue in if !newValue { pendingDelete = nil } }
        )
    }

    private var paywallSheetBinding: Binding<Bool> {
        Binding(
            get: { viewModel.paywallBlock != nil },
            set: { isPresented in
                if !isPresented { viewModel.dismissPaywall() }
            }
        )
    }
}

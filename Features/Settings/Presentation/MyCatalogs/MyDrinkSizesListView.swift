import SwiftUI

/// Settings → My Catalogs → Sizes (Phase 7 / C77 + polish v1).
///
/// Lists the user's custom drink sizes with **swipe-to-delete only**.
/// Volume edit is intentionally **not** shipped — changing the
/// volume of a size that's already referenced by records would
/// retroactively mutate the audit data ("the entry was 350 ml but
/// now it's 375 ml"), which is a worse behaviour than asking the
/// user to delete + re-add.
///
/// Add path (C77 polish v1): toolbar `+` raises
/// `AddCatalogDrinkSizeSheet` (numpad-based, gated by the same
/// entitlements check as drinks/places). Mirrors the visual
/// recipe of `AddCustomDrinkSizeSheet` from AddRecord.
struct MyDrinkSizesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var pendingDelete: UserDrinkSize?
    @State private var isAddSheetPresented: Bool = false
    @State private var openRowID: UUID?

    var body: some View {
        Group {
            if viewModel.drinkSizes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.sizes.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { addToolbar }
        .sheet(isPresented: $isAddSheetPresented) {
            AddCatalogDrinkSizeSheet(viewModel: viewModel) { _ in
                isAddSheetPresented = false
            }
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
                Task { await viewModel.deleteDrinkSize(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.sizes.delete.message \(item.displayName)")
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
            .accessibilityLabel("settings.myCatalogs.sizes.add.a11y")
            .disabled(!viewModel.offersUpgrade && !viewModel.canAddCustomEntity(.drinkSize))
        }
    }

    private func presentAddSheet() {
        if viewModel.requestPresentAddCustomSheet(.drinkSize) {
            isAddSheetPresented = true
        }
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
            Text("settings.myCatalogs.sizes.section.header")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)

            Spacer(minLength: 0)

            MyCatalogsSectionCounter(
                count: viewModel.drinkSizes.count,
                limit: viewModel.customEntityLimit(.drinkSize),
                offersUpgrade: viewModel.offersUpgrade
            )
        }
        .padding(.horizontal, AppSpacing.md)
    }

    @ViewBuilder
    private var cardSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(viewModel.drinkSizes.enumerated()), id: \.element.id) { index, item in
                SwipeableRow(
                    rowID: item.id,
                    openRowID: $openRowID,
                    actions: [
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

                if index < viewModel.drinkSizes.count - 1 {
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

    @ViewBuilder
    private func rowBody(for item: UserDrinkSize) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "drop.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 36, height: 36, alignment: .center)
                .accessibilityHidden(true)

            Text(item.displayName)
                .font(.app.body.monospacedDigit())
                .foregroundStyle(Color.app.textPrimary)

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

    /// Two-line footer — first line is value framing, second line is
    /// the **edit-restriction explainer** (sizes can't be renamed —
    /// audit-data invariant on records that already reference the
    /// volume). Sizes don't get a gesture hint because the only
    /// affordance is delete, which is universally understood.
    @ViewBuilder
    private var footerHint: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if CustomCatalogCounter.isAtProtectiveCap(
                count: viewModel.drinkSizes.count,
                limit: viewModel.customEntityLimit(.drinkSize),
                offersUpgrade: viewModel.offersUpgrade
            ) {
                Text(CustomCatalogCapCopy.key(for: .drinkSize, limit: CustomEntityKind.drinkSize.protectiveCap))
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Text("settings.myCatalogs.sizes.footer.value")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
            Text("settings.myCatalogs.sizes.footer.restriction")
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
            "settings.myCatalogs.sizes.empty.title",
            description: "settings.myCatalogs.sizes.empty.description",
            icon: .coffee,
            actionTitle: "settings.myCatalogs.sizes.empty.cta",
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

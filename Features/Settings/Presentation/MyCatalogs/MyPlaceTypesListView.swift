import SwiftUI

/// Settings → My Catalogs → Places (Phase 7 / C77 + polish v1).
///
/// Mirror of `MyDrinkTypesListView` for `UserPlaceType`. Same row
/// recipe (emoji + name + chevron), same swipe Edit + Delete pair,
/// same `EditCatalogItemSheet` (`.placeType` and `.newPlaceType`
/// kinds), same paywall gate. System catalog place types are not
/// shown — implicit "default item protection" via the data source
/// split.
struct MyPlaceTypesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var editing: UserPlaceType?
    @State private var pendingDelete: UserPlaceType?
    @State private var isAddSheetPresented: Bool = false
    @State private var openRowID: UUID?

    var body: some View {
        Group {
            if viewModel.placeTypes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.places.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { addToolbar }
        .sheet(item: $editing) { item in
            EditCatalogItemSheet(
                kind: .placeType(initial: item),
                onSave: { name, emoji in
                    await viewModel.updatePlaceType(
                        id: item.id,
                        newName: name,
                        newEmoji: emoji
                    )
                }
            )
        }
        .sheet(isPresented: $isAddSheetPresented) {
            EditCatalogItemSheet(
                kind: .newPlaceType,
                onSave: { name, emoji in
                    await viewModel.addPlaceType(name: name, emoji: emoji)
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
                Task { await viewModel.deletePlaceType(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.places.delete.message \(item.emoji) \(item.name)")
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
            .accessibilityLabel("settings.myCatalogs.places.add.a11y")
            .disabled(!viewModel.offersUpgrade && !viewModel.canAddCustomEntity(.placeType))
        }
    }

    private func presentAddSheet() {
        if viewModel.requestPresentAddCustomSheet(.placeType) {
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
            Text("settings.myCatalogs.places.section.header")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)

            Spacer(minLength: 0)

            MyCatalogsSectionCounter(
                count: viewModel.placeTypes.count,
                limit: viewModel.customEntityLimit(.placeType),
                offersUpgrade: viewModel.offersUpgrade
            )
        }
        .padding(.horizontal, AppSpacing.md)
    }

    @ViewBuilder
    private var cardSection: some View {
        VStack(spacing: 0) {
            ForEach(Array(viewModel.placeTypes.enumerated()), id: \.element.id) { index, item in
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

                if index < viewModel.placeTypes.count - 1 {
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

    /// Static row body — see `MyDrinkTypesListView.rowBody(for:)` for
    /// the rationale behind dropping the `Button` wrapper + chevron
    /// in C77 polish v2. Tap-to-edit was replaced by swipe-Edit.
    @ViewBuilder
    private func rowBody(for item: UserPlaceType) -> some View {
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

    /// Two-line footer — see `MyDrinkTypesListView.footerHint` for
    /// the rationale (value framing + subtle gesture tail).
    @ViewBuilder
    private var footerHint: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if CustomCatalogCounter.isAtProtectiveCap(
                count: viewModel.placeTypes.count,
                limit: viewModel.customEntityLimit(.placeType),
                offersUpgrade: viewModel.offersUpgrade
            ) {
                Text(CustomCatalogCapCopy.key(for: .placeType, limit: CustomEntityKind.placeType.protectiveCap))
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            Text("settings.myCatalogs.places.footer.value")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
            Text("settings.myCatalogs.places.footer.gesture")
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
            "settings.myCatalogs.places.empty.title",
            description: "settings.myCatalogs.places.empty.description",
            icon: .map,
            actionTitle: "settings.myCatalogs.places.empty.cta",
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

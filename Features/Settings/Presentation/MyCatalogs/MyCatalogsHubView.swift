import SwiftUI

/// Settings → My Catalogs root (Phase 7 / C77).
///
/// Three-row hub that drills into per-category list views:
///
/// - Drinks → `MyDrinkTypesListView` (rename + delete)
/// - Sizes  → `MyDrinkSizesListView` (delete only)
/// - Places → `MyPlaceTypesListView` (rename + delete)
///
/// Each row shows a count badge so the user has a peripheral
/// awareness of how much they've customised without drilling in.
/// "Default item protection" is implicit — system bundled catalogs
/// are not surfaced here at all (they live in `AppCatalogs`, never
/// in any of the three repositories the VM observes).
///
/// One ViewModel for all three drill-downs (`MyCatalogsViewModel`)
/// so the count badges are live (Firestore snapshot listeners) and
/// the drill-downs share state — opening / closing them doesn't
/// thrash listeners.
struct MyCatalogsHubView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    var body: some View {
        analyticsTrackedBody
            .analyticsScreen(.myCatalogs)  // C103c
    }

    @ViewBuilder
    private var analyticsTrackedBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                hubSection
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.title")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.start() }
        .alert(item: $viewModel.error) { error in
            Alert(
                title: Text(errorTitle(for: error)),
                message: Text(errorMessage(for: error)),
                dismissButton: .default(Text("common.ok"))
            )
        }
    }

    // MARK: - Hub section

    @ViewBuilder
    private var hubSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("settings.myCatalogs.section.header")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
                .padding(.leading, AppSpacing.md)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                catalogRow(
                    titleKey: "settings.myCatalogs.drinks.row",
                    systemImage: "cup.and.saucer.fill",
                    count: viewModel.drinkTypes.count,
                    isLoading: viewModel.isLoading
                ) {
                    MyDrinkTypesListView(viewModel: viewModel)
                }

                rowDivider

                catalogRow(
                    titleKey: "settings.myCatalogs.sizes.row",
                    systemImage: "drop.fill",
                    count: viewModel.drinkSizes.count,
                    isLoading: viewModel.isLoading
                ) {
                    MyDrinkSizesListView(viewModel: viewModel)
                }

                rowDivider

                catalogRow(
                    titleKey: "settings.myCatalogs.places.row",
                    systemImage: "mappin.and.ellipse",
                    count: viewModel.placeTypes.count,
                    isLoading: viewModel.isLoading
                ) {
                    MyPlaceTypesListView(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)

            Text("settings.myCatalogs.footer")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .padding(.horizontal, AppSpacing.md)
                .padding(.top, AppSpacing.xs)
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 24 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func catalogRow<Destination: View>(
        titleKey: LocalizedStringKey,
        systemImage: String,
        count: Int,
        isLoading: Bool,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: AppSpacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)

                Text(titleKey)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: AppSpacing.sm)

                // Live count badge — `—` while the first snapshot
                // is loading so the row doesn't flash "0" before
                // real data arrives. Subtle, monospaced for digit
                // alignment if multiple rows differ in count width.
                // `Text(verbatim:)` so Xcode's auto-localization
                // doesn't extract the em-dash as a localizable key.
                Text(verbatim: isLoading ? "–" : "\(count)")
                    .font(.app.subheadline.monospacedDigit())
                    .foregroundStyle(Color.app.textSecondary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Error copy

    private func errorTitle(for error: MyCatalogsError) -> LocalizedStringKey {
        switch error {
        case .offline:          return "settings.myCatalogs.error.offline.title"
        case .permissionDenied: return "settings.myCatalogs.error.permission.title"
        case .validation:       return "settings.myCatalogs.error.validation.title"
        case .notFound:         return "settings.myCatalogs.error.notFound.title"
        case .underlying:       return "common.error"
        }
    }

    private func errorMessage(for error: MyCatalogsError) -> LocalizedStringKey {
        switch error {
        case .offline:          return "settings.myCatalogs.error.offline.message"
        case .permissionDenied: return "settings.myCatalogs.error.permission.message"
        case .validation:       return "settings.myCatalogs.error.validation.message"
        case .notFound:         return "settings.myCatalogs.error.notFound.message"
        case .underlying:       return "settings.myCatalogs.error.underlying.message"
        }
    }
}

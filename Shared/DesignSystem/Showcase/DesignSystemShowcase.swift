//
//  DesignSystemShowcase.swift
//  Coffee — Design System • Showcase
//
//  Visual QA surface for the entire design system: colors, typography,
//  spacing, icons, atoms, molecules. Visible only in DEBUG builds; entry
//  points (Settings → Developer → Design System) are also DEBUG-only.
//

#if DEBUG

import SwiftUI

public struct DesignSystemShowcase: View {

    @State private var selectedSection: Section = .colors
    @State private var textValue: String = ""
    @State private var emailValue: String = ""
    @State private var passwordValue: String = ""
    @State private var chipSelection: Int = 0
    @State private var showToast: Bool = false

    public init() {}

    enum Section: String, CaseIterable, Identifiable {
        case colors, typography, spacing, icons, atoms, molecules
        var id: Self { self }
        var titleKey: String {
            switch self {
            case .colors:     return "Colors"
            case .typography: return "Typography"
            case .spacing:    return "Spacing & Radius"
            case .icons:      return "Icons"
            case .atoms:      return "Atoms"
            case .molecules:  return "Molecules"
            }
        }
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.app.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: AppSpacing.xl) {
                        switch selectedSection {
                        case .colors:     colorsSection
                        case .typography: typographySection
                        case .spacing:    spacingSection
                        case .icons:      iconsSection
                        case .atoms:      atomsSection
                        case .molecules:  moleculesSection
                        }
                    }
                    .padding(.vertical, AppSpacing.lg)
                }
            }
            .navigationTitle("Design System")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Section", selection: $selectedSection) {
                        ForEach(Section.allCases) { section in
                            Text(section.titleKey).tag(section)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .appToast(isPresented: $showToast) {
                AppToast("Saved successfully", tone: .success, icon: .success)
            }
        }
    }

    // MARK: - Colors

    private var colorsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            colorGroup("Brand", rows: [
                ("brandPrimary",   Color.app.brandPrimary),
                ("brandSecondary", Color.app.brandSecondary),
                ("brandAccent",    Color.app.brandAccent)
            ])
            colorGroup("Surface", rows: [
                ("background",          Color.app.background),
                ("backgroundSecondary", Color.app.backgroundSecondary),
                ("surfaceRaised",       Color.app.surfaceRaised),
                ("surfaceElevated",     Color.app.surfaceElevated)
            ])
            colorGroup("Text", rows: [
                ("textPrimary",   Color.app.textPrimary),
                ("textSecondary", Color.app.textSecondary),
                ("textTertiary",  Color.app.textTertiary),
                ("textOnBrand",   Color.app.textOnBrand),
                ("textOnAccent",  Color.app.textOnAccent)
            ])
            colorGroup("Border", rows: [
                ("borderSubtle", Color.app.borderSubtle),
                ("borderStrong", Color.app.borderStrong)
            ])
            colorGroup("Semantic", rows: [
                ("success", Color.app.success),
                ("warning", Color.app.warning),
                ("error",   Color.app.error),
                ("info",    Color.app.info)
            ])
            colorGroup("Drink accents", rows: DrinkIcon.allCases.map {
                ($0.rawValue, $0.accentColor)
            })
        }
    }

    private func colorGroup(_ title: String, rows: [(String, Color)]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            SectionHeader(LocalizedStringKey(title))
            VStack(spacing: 0) {
                ForEach(rows, id: \.0) { (name, color) in
                    HStack(spacing: AppSpacing.md) {
                        AppShape.sm.fill(color)
                            .frame(width: 44, height: 44)
                            .overlay(AppShape.sm.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                        Text(name)
                            .font(.app.body)
                            .foregroundStyle(Color.app.textPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.sm)
                    AppDivider()
                }
            }
        }
    }

    // MARK: - Typography

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            SectionHeader("Type scale")
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                typeRow("displayLarge",    font: .app.displayLarge)
                typeRow("displayMedium",   font: .app.displayMedium)
                typeRow("largeTitle",      font: .app.largeTitle)
                typeRow("title1",          font: .app.title1)
                typeRow("title2",          font: .app.title2)
                typeRow("title3",          font: .app.title3)
                typeRow("headline",        font: .app.headline)
                typeRow("body",            font: .app.body)
                typeRow("bodyEmphasized",  font: .app.bodyEmphasized)
                typeRow("callout",         font: .app.callout)
                typeRow("subheadline",     font: .app.subheadline)
                typeRow("footnote",        font: .app.footnote)
                typeRow("caption1",        font: .app.caption1)
                typeRow("caption2",        font: .app.caption2)
                typeRow("monoNumeric 123456789", font: .app.monoNumeric)
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    private func typeRow(_ text: String, font: Font) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(Color.app.textPrimary)
    }

    // MARK: - Spacing & radius

    private var spacingSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            SectionHeader("Spacing")
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                spacingBar("xxs (2)",  AppSpacing.xxs)
                spacingBar("xs (4)",   AppSpacing.xs)
                spacingBar("sm (8)",   AppSpacing.sm)
                spacingBar("md (12)",  AppSpacing.md)
                spacingBar("lg (16)",  AppSpacing.lg)
                spacingBar("xl (24)",  AppSpacing.xl)
                spacingBar("xxl (32)", AppSpacing.xxl)
                spacingBar("xxxl (48)", AppSpacing.xxxl)
                spacingBar("huge (64)", AppSpacing.huge)
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Radius")
            HStack(spacing: AppSpacing.md) {
                radiusSwatch("xs",   AppRadius.xs)
                radiusSwatch("sm",   AppRadius.sm)
                radiusSwatch("md",   AppRadius.md)
                radiusSwatch("lg",   AppRadius.lg)
                radiusSwatch("xl",   AppRadius.xl)
                radiusSwatch("pill", AppRadius.pill)
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Shadows")
            VStack(spacing: AppSpacing.lg) {
                shadowSwatch("soft",   .soft)
                shadowSwatch("medium", .medium)
                shadowSwatch("strong", .strong)
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    private func spacingBar(_ label: String, _ size: CGFloat) -> some View {
        HStack(spacing: AppSpacing.md) {
            Text(label)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 100, alignment: .leading)
            Rectangle()
                .fill(Color.app.brandPrimary)
                .frame(width: size, height: 16)
        }
    }

    private func radiusSwatch(_ label: String, _ radius: CGFloat) -> some View {
        VStack(spacing: AppSpacing.xs) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.app.brandPrimary)
                .frame(width: 56, height: 56)
            Text(label)
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
        }
    }

    private func shadowSwatch(_ label: String, _ shadow: AppShadow) -> some View {
        HStack(spacing: AppSpacing.lg) {
            AppShape.lg.fill(Color.app.surfaceRaised)
                .frame(width: 80, height: 56)
                .appShadow(shadow)
            Text(label)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
            Spacer()
        }
    }

    // MARK: - Icons

    private var iconsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            SectionHeader("Semantic icons")
            let icons: [AppIcon] = [
                .chevronLeft, .chevronRight, .close, .checkmark, .back,
                .add, .edit, .delete, .share, .search, .filter, .refresh,
                .tabHome, .tabCalendar, .tabCharts, .tabGeoMap, .tabSettings,
                .personCircle, .signOut,
                .success, .warning, .error, .info, .loading,
                .coffee, .map, .pin, .camera, .photo, .clock,
                .apple, .email, .password, .anonymous,
                .crown, .star, .trophy, .flame, .sparkle,
                .bell, .bellSlash, .locationOn, .locationOff
            ]
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.sm), count: 5),
                spacing: AppSpacing.md
            ) {
                ForEach(icons, id: \.rawValue) { icon in
                    VStack(spacing: AppSpacing.xs) {
                        Image(app: icon)
                            .font(.title2)
                            .foregroundStyle(Color.app.brandPrimary)
                            .frame(height: 32)
                        Text(icon.rawValue)
                            .font(.app.caption2)
                            .foregroundStyle(Color.app.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Drink icons")
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.md), count: 4),
                spacing: AppSpacing.lg
            ) {
                ForEach(DrinkIcon.allCases, id: \.self) { drink in
                    VStack(spacing: AppSpacing.xs) {
                        DrinkIconView(drink)
                            .frame(width: 56, height: 56)
                        Text(drink.rawValue)
                            .font(.app.caption2)
                            .foregroundStyle(Color.app.textSecondary)
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    // MARK: - Atoms

    private var atomsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            SectionHeader("Buttons")
            VStack(spacing: AppSpacing.sm) {
                AppButton.primary("Primary action") {}
                AppButton.secondary("Secondary action") {}
                AppButton.tertiary("Tertiary action") {}
                AppButton.destructive("Destructive action") {}
                AppButton.primary("Loading…", isLoading: true) {}
                AppButton.primary("With icon", leadingIcon: .sparkle) {}
                AppButton.primary("Small size", size: .small) {}
                AppButton.primary("Large size", size: .large) {}
                AppButton.primary("Disabled") {}
                    .disabled(true)
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Chips")
            HStack(spacing: AppSpacing.sm) {
                ForEach(0..<4) { i in
                    AppChip(
                        LocalizedStringKey("Chip \(i + 1)"),
                        leadingIcon: .star,
                        isSelected: chipSelection == i
                    ) {
                        chipSelection = i
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Badges")
            HStack(spacing: AppSpacing.sm) {
                AppBadge("NEW",      tone: .brand)
                AppBadge("PREMIUM",  tone: .accent, icon: .crown)
                AppBadge("SUCCESS",  tone: .success)
                AppBadge("WARNING",  tone: .warning)
                AppBadge("ERROR",    tone: .error)
                AppBadge("INFO",     tone: .info)
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Card")
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Card title")
                    .font(.app.headline)
                    .foregroundStyle(Color.app.textPrimary)
                Text("Card body copy goes here. Cards wrap arbitrary content and carry a soft shadow.")
                    .font(.app.subheadline)
                    .foregroundStyle(Color.app.textSecondary)
            }
            .appCard()
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Text fields")
            VStack(spacing: AppSpacing.md) {
                AppTextField(
                    label: "Name",
                    placeholder: "Enter your name",
                    text: $textValue,
                    helper: "This is how we'll greet you."
                )
                AppTextField(
                    label: "Email",
                    placeholder: "you@example.com",
                    text: $emailValue,
                    kind: .email,
                    leadingIcon: .email
                )
                AppTextField(
                    label: "Password",
                    placeholder: "••••••••",
                    text: $passwordValue,
                    kind: .password,
                    error: passwordValue.count < 6 && !passwordValue.isEmpty ? "Too short" : nil,
                    leadingIcon: .password
                )
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }

    // MARK: - Molecules

    private var moleculesSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xl) {
            SectionHeader("List rows", subtitle: "With subtitle and trailing chevron") {
                AppButton.tertiary("See all") {}
            }
            VStack(spacing: 0) {
                ListRow("Account", icon: .personCircle, subtitle: "Manage your profile") {}
                AppDivider().padding(.horizontal, AppSpacing.lg)
                ListRow("Notifications", icon: .bell, subtitle: "Daily reminder at 09:00") {}
                AppDivider().padding(.horizontal, AppSpacing.lg)
                ListRow("Privacy", icon: .password) {}
            }
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Info banners")
            VStack(spacing: AppSpacing.sm) {
                InfoBanner(tone: .info,    title: "You're offline",
                           description: "Changes will sync when you reconnect.")
                InfoBanner(tone: .success, title: "Verified",
                           description: "Your email has been verified.")
                InfoBanner(tone: .warning, title: "Weak password",
                           description: "Use at least 8 characters.",
                           actionTitle: "Fix now", action: {})
                InfoBanner(tone: .error,   title: "Failed to save",
                           description: "Please try again later.",
                           actionTitle: "Retry", action: {},
                           onDismiss: {})
            }
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Empty state")
            EmptyState(
                "No records yet",
                description: "Add your first coffee to start tracking.",
                icon: .coffee,
                actionTitle: "Add a coffee",
                action: {}
            )
            .frame(height: 320)
            .appCard()
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Error state")
            ErrorState(
                "Something went wrong",
                description: "We couldn't load your records. Please try again.",
                retryTitle: "Retry",
                retry: {}
            )
            .frame(height: 320)
            .appCard()
            .padding(.horizontal, AppSpacing.lg)

            SectionHeader("Toast")
            AppButton.primary("Show toast") {
                showToast = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    showToast = false
                }
            }
            .padding(.horizontal, AppSpacing.lg)
        }
    }
}

#Preview("Light") {
    DesignSystemShowcase()
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    DesignSystemShowcase()
        .preferredColorScheme(.dark)
}

#endif

import SwiftUI

/// Settings → Account drill-down (C74).
///
/// Layout (top-down):
///
/// ```
/// ┌─────────────────────────────────────────────┐
/// │              ◯◯◯  (avatar 80pt)             │
/// │              Andrei Prikhodko               │
/// │              🇷🇺 Russia                      │
/// │              Member since April 2026        │
/// │                                             │
/// │  PROFILE                                    │
/// │  ┌───────────────────────────────────────┐  │
/// │  │ ✎ Edit profile                     ›  │  │
/// │  └───────────────────────────────────────┘  │
/// │                                             │
/// │  SESSION                                    │
/// │  ┌───────────────────────────────────────┐  │
/// │  │ ⎋ Sign Out                            │  │
/// │  │ ─────────────────────────────────     │  │
/// │  │ ⊗ Delete Account                      │  │
/// │  └───────────────────────────────────────┘  │
/// └─────────────────────────────────────────────┘
/// ```
///
/// Identity hero is a centered, card-less block (Apple Settings → Apple
/// ID pattern) so the visual emphasis stays on "this is *you*" and not
/// on a tappable affordance.
///
/// The two action sections (Profile / Session) reuse the same coffee-pill
/// chrome as `SettingsTabView` — `surfaceRaised` fill + `borderSubtle`
/// 0.5pt stroke + `appShadow(.soft)` + `AppShape.lg`. Card chrome is
/// inlined here (rather than extracted to a shared file) because C74 is
/// the only second consumer; we'll extract a shared `SettingsCard` only
/// once C75/C76 add a third or fourth call-site.
///
/// Sign Out & Delete Account
/// -------------------------
///
/// **Sign Out** — closure provided by the parent (`AppRouter.signOut()`).
/// Tap = immediate sign-out (no confirm dialog — sign-in is one tap away
/// from the auth screen, recovery is cheap).
///
/// **Delete Account** — Apple App Review (iOS 14+) requires an in-app
/// account-deletion path. Two-step UX:
///
/// 1. Tap → confirmation `Alert` ("Permanently delete?").
/// 2. On confirm → `onDeleteAccount()` (calls `Auth.deleteUser()`).
///    - Success → auth stream emits `.signedOut`, router re-resolves.
///    - `AuthError.requiresRecentLogin` → second alert ("session
///       expired, sign out and back in, then try again") with a Sign
///       Out button. Apple-compliant: the user never leaves the app.
///    - Other errors → generic error alert with retry / cancel.
///
/// Firestore data cleanup (records, custom catalogs, Storage assets)
/// is **not** performed in v1 — Apple compliance only requires the
/// auth-side delete. Full GDPR cleanup is deferred to a Cloud Function
/// in Phase 9 / 10 (see `docs/phase-status.md` → "Известные долги").
struct AccountDetailView: View {

    let profile: UserProfile
    let userProfileService: any UserProfileService
    let onSignOut: () -> Void
    /// Throws `AuthError`. Caller (`AppRouter.deleteAccount()`) has
    /// already done provider-agnostic mapping, so the only cases that
    /// matter to us here are `.requiresRecentLogin` and "everything
    /// else" (generic).
    let onDeleteAccount: () async throws -> Void

    // MARK: - Local state

    @State private var isPresentingEditProfile: Bool = false
    @State private var isPresentingDeleteConfirm: Bool = false
    @State private var deleteError: DeleteError?
    @State private var isDeleting: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                identityHero
                profileSection
                sessionSection
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.md)
            .padding(.bottom, AppSpacing.xl)
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.account.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isPresentingEditProfile) {
            EditProfileSheet(
                profile: profile,
                userProfileService: userProfileService
            )
        }
        // Two-step delete: tap row → confirm dialog → call closure →
        // success or error alert. `confirmationDialog` is preferred over
        // `alert` for destructive actions (Apple HIG — multi-button red
        // bottom sheet instead of pop-up).
        .confirmationDialog(
            "settings.account.delete.confirm.title",
            isPresented: $isPresentingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("settings.account.delete.confirm.cta", role: .destructive) {
                Task { await runDelete() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("settings.account.delete.confirm.message")
        }
        .alert(
            errorAlertTitleKey,
            isPresented: errorAlertBinding,
            presenting: deleteError
        ) { error in
            switch error {
            case .requiresRecentLogin:
                Button("settings.account.delete.error.signOut", role: .destructive) {
                    onSignOut()
                }
                Button("common.cancel", role: .cancel) { deleteError = nil }
            case .generic:
                Button("common.ok", role: .cancel) { deleteError = nil }
            }
        } message: { error in
            Text(error.messageKey)
        }
        .disabled(isDeleting)
        .overlay {
            if isDeleting {
                Color.app.background.opacity(0.6)
                    .ignoresSafeArea()
                    .overlay {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(Color.app.brandPrimary)
                            .scaleEffect(1.2)
                    }
            }
        }
    }

    // MARK: - Identity hero

    /// Centered identity block — avatar + name + country + member-since.
    /// Card-less by design (Apple Settings → Apple ID pattern) so the
    /// hero reads as "this is *you*" rather than a tap target.
    private var identityHero: some View {
        VStack(spacing: AppSpacing.sm) {
            avatarView
                .padding(.bottom, AppSpacing.xs)

            Text(profile.displayName)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)

            if let country = CountryCatalog.find(profile.countryCode) {
                HStack(spacing: AppSpacing.xxs) {
                    Text(verbatim: country.flagEmoji)
                        .font(.app.subheadline)
                    Text(verbatim: country.displayName)
                        .font(.app.subheadline)
                        .foregroundStyle(Color.app.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }

            Text(
                "home.identity.memberSince \(HomeMemberSinceFormatter.format(profile.createdAt))"
            )
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.lg)
    }

    private var avatarView: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(profile.initials.isEmpty ? "☕" : profile.initials)
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
        .frame(width: 88, height: 88)
    }

    // MARK: - Profile section

    private var profileSection: some View {
        section(headerKey: "settings.account.section.profile") {
            Button {
                isPresentingEditProfile = true
            } label: {
                cardRow(
                    titleKey: "settings.account.editProfile.row",
                    systemImage: "square.and.pencil",
                    role: .neutral
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Session section

    private var sessionSection: some View {
        section(headerKey: "settings.account.section.session") {
            Button(role: .destructive) {
                onSignOut()
            } label: {
                cardRow(
                    titleKey: "settings.account.signOut.row",
                    systemImage: "rectangle.portrait.and.arrow.right",
                    role: .destructive
                )
            }
            .buttonStyle(.plain)

            sectionDivider

            Button(role: .destructive) {
                isPresentingDeleteConfirm = true
            } label: {
                cardRow(
                    titleKey: "settings.account.delete.row",
                    systemImage: "trash",
                    role: .destructive
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Section helper

    /// Renders a section: small uppercase eyebrow header + one grouped
    /// coffee-pill island. Mirrors `SettingsTabView.section(...)` —
    /// kept inline here for now (extract to a shared helper when C75
    /// adds a third caller).
    @ViewBuilder
    private func section<Content: View>(
        headerKey: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(headerKey)
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)
                .padding(.leading, AppSpacing.md)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
            .compositingGroup()
            .appShadow(.soft)
        }
    }

    /// Inset hairline divider between two rows in the same section.
    /// Inset matches the title-text leading edge (12pt cardRow padding +
    /// 24pt icon column + 12pt HStack spacing = 48pt). Same as
    /// `SettingsTabView.rowDivider`.
    private var sectionDivider: some View {
        Rectangle()
            .fill(Color.app.borderSubtle)
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 24 + AppSpacing.md)
            .accessibilityHidden(true)
    }

    // MARK: - Card row

    /// Three role variants: `.neutral` mirrors `SettingsTabView.cardRow`
    /// (textPrimary title, brandPrimary icon, trailing chevron),
    /// `.destructive` paints title + icon in `Color.app.error` and drops
    /// the chevron (Sign Out / Delete are actions, not navigation).
    private enum RowRole {
        case neutral
        case destructive
    }

    @ViewBuilder
    private func cardRow(
        titleKey: LocalizedStringKey,
        systemImage: String,
        role: RowRole
    ) -> some View {
        let tint: Color = (role == .destructive) ? Color.app.error : Color.app.brandPrimary
        let titleColor: Color = (role == .destructive) ? Color.app.error : Color.app.textPrimary

        HStack(spacing: AppSpacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            Text(titleKey)
                .font(.app.body)
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: AppSpacing.sm)

            if role == .neutral {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Delete flow

    @MainActor
    private func runDelete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await onDeleteAccount()
            // Success: the auth state stream emits `.signedOut` and the
            // router re-resolves to the auth flow — this view is
            // unmounted automatically.
        } catch let error as AuthError where error == .requiresRecentLogin {
            deleteError = .requiresRecentLogin
        } catch {
            deleteError = .generic
        }
    }

    // MARK: - Error model

    /// Minimal local error view-model. We don't need the full `AuthError`
    /// surface here — only the two branches the user can act on.
    private enum DeleteError: Identifiable {
        case requiresRecentLogin
        case generic

        var id: String {
            switch self {
            case .requiresRecentLogin: return "requiresRecentLogin"
            case .generic: return "generic"
            }
        }

        var messageKey: LocalizedStringKey {
            switch self {
            case .requiresRecentLogin: return "settings.account.delete.error.requiresRecentLogin.message"
            case .generic: return "settings.account.delete.error.generic.message"
            }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { deleteError != nil },
            set: { newValue in
                if !newValue { deleteError = nil }
            }
        )
    }

    private var errorAlertTitleKey: LocalizedStringKey {
        switch deleteError {
        case .requiresRecentLogin: return "settings.account.delete.error.requiresRecentLogin.title"
        case .generic, .none: return "common.error"
        }
    }
}

#if DEBUG
#Preview("Account detail") {
    NavigationStack {
        AccountDetailView(
            profile: UserProfile(
                userID: "preview",
                firstName: "Andrei",
                lastName: "Prikhodko",
                countryCode: "RU",
                baseCurrencyCode: "USD",
                avatarURL: nil,
                privacyAcceptedAt: .now,
                createdAt: .now.addingTimeInterval(-86_400 * 90),
                updatedAt: .now
            ),
            userProfileService: UserProfileServiceMock(),
            onSignOut: {},
            onDeleteAccount: {}
        )
    }
}
#endif

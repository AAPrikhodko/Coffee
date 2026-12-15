import SwiftUI

/// The "…" menu on someone else's post or profile (C144): "Report"
/// with a reason, and "Hide author". A report thanks and offers to
/// hide the author too; hiding asks first, then calls `onHidden` (the
/// post sheet closes).
struct CommunityModerationMenu: ViewModifier {

    let moderation: CommunityModeration?
    let target: CommunityReportTarget
    let placement: ToolbarItemPlacement
    var onHidden: () -> Void = {}

    @State private var confirmsHide = false
    @State private var reportResult: CommunityModeration.ReportResult?

    private var isAvailable: Bool {
        moderation?.canModerate(authorID: target.authorID) ?? false
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                if isAvailable {
                    ToolbarItem(placement: placement) { menu }
                }
            }
            .alert("feed.hide.confirm.title", isPresented: $confirmsHide) {
                Button("feed.hide.confirm.button", role: .destructive) { hide() }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("feed.hide.confirm.message")
            }
            .alert(reportAlertTitle, isPresented: reportAlertBinding) {
                if reportResult != .failed, !(moderation?.hiddenAuthorIDs.contains(target.authorID) ?? true) {
                    Button("feed.hide.button") { confirmsHide = true }
                }
                Button("common.done", role: .cancel) {}
            } message: {
                Text(reportResult == .failed ? "feed.report.failed.message" : "feed.report.done.message")
            }
    }

    private var menu: some View {
        Menu {
            Menu {
                ForEach(CommunityReportReason.allCases, id: \.self) { reason in
                    Button(Self.title(for: reason)) { send(reason) }
                }
            } label: {
                Label("feed.report.button", systemImage: "flag")
            }
            Button(role: .destructive) {
                confirmsHide = true
            } label: {
                Label("feed.hide.button", systemImage: "eye.slash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .accessibilityLabel(Text("feed.menu.a11y"))
        }
        .accessibilityIdentifier("feed.moderation.menu")
    }

    private var reportAlertTitle: LocalizedStringKey {
        reportResult == .failed ? "feed.report.failed.title" : "feed.report.done.title"
    }

    private var reportAlertBinding: Binding<Bool> {
        Binding(get: { reportResult != nil }, set: { if !$0 { reportResult = nil } })
    }

    private func send(_ reason: CommunityReportReason) {
        guard let moderation else { return }
        Task { reportResult = await moderation.report(target, reason: reason) }
    }

    private func hide() {
        guard let moderation else { return }
        Task {
            if await moderation.hide(target.authorID) { onHidden() }
        }
    }

    static func title(for reason: CommunityReportReason) -> LocalizedStringKey {
        switch reason {
        case .spam: "feed.report.reason.spam"
        case .offensive: "feed.report.reason.offensive"
        case .sexual: "feed.report.reason.sexual"
        case .violence: "feed.report.reason.violence"
        case .notCoffee: "feed.report.reason.notCoffee"
        case .other: "feed.report.reason.other"
        }
    }
}

extension View {
    func communityModerationMenu(
        _ moderation: CommunityModeration?,
        target: CommunityReportTarget,
        placement: ToolbarItemPlacement,
        onHidden: @escaping () -> Void = {}
    ) -> some View {
        modifier(CommunityModerationMenu(moderation: moderation, target: target, placement: placement, onHidden: onHidden))
    }
}

extension EnvironmentValues {
    /// Authors the viewer hid (C144), set by Home; feed lists drop
    /// their posts.
    @Entry var hiddenAuthorIDs: Set<String> = []
}

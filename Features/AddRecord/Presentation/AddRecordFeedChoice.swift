import SwiftUI

/// "Who sees it" on Step 3 of the record form (2026-12-24): a row like
/// the others, both answers in sight. Everyone gets it, also those whose
/// feed is off: then it stands on "Only me", and "Everyone" asks.
struct AddRecordFeedRow: View {

    let sharesToFeed: Bool
    /// 2026-12-20: drunk over a day before saving, so the feed is not
    /// an option: "Only me" with no choice, and ⓘ says why.
    var isBackdated = false
    /// Shared from "Home": the address goes out with it.
    var warnsAboutHome = false
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            Text("addRecord.feed.title")
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if warnsAboutHome {
                AddRecordFeedNote(
                    systemImage: AppIcon.warning.rawValue,
                    tint: Color.app.brandAccent,
                    text: "addRecord.feed.home.warning"
                )
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
            Spacer(minLength: AppSpacing.xs)
            if isBackdated {
                AddRecordFeedNote(
                    systemImage: "info.circle",
                    tint: Color.app.textTertiary,
                    text: "addRecord.feed.backdated.info"
                )
                Label("addRecord.feed.private", systemImage: "lock.fill")
                    .labelStyle(FeedAnswerLabelStyle())
                    .foregroundStyle(Color.app.textSecondary)
                    .padding(.trailing, AppSpacing.sm)
                    .accessibilityIdentifier("addRecord.feed.backdated")
            } else {
                AddRecordFeedSwitch(sharesToFeed: sharesToFeed, onChange: onChange)
            }
        }
        .frame(minHeight: 52)
        .animation(.snappy(duration: 0.25), value: warnsAboutHome)
        .sensoryFeedback(.selection, trigger: sharesToFeed)
    }
}

/// Two answers on a quiet track. Not the brand fill: that belongs to the
/// main button, and this is one field among others.
private struct AddRecordFeedSwitch: View {

    let sharesToFeed: Bool
    let onChange: (Bool) -> Void

    @Namespace private var namespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            answer(true, "addRecord.feed.shared", "person.2.fill")
            answer(false, "addRecord.feed.private", "lock.fill")
        }
        .padding(3)
        .background(Capsule().fill(Color.app.backgroundSecondary))
        .fixedSize()
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: sharesToFeed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("addRecord.feed.choice")
    }

    private func answer(_ shares: Bool, _ title: LocalizedStringKey, _ symbol: String) -> some View {
        let isSelected = shares == sharesToFeed
        return Button {
            guard !isSelected else { return }
            onChange(shares)
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(FeedAnswerLabelStyle())
                .foregroundStyle(isSelected ? Color.app.textPrimary : Color.app.textSecondary)
                .padding(.horizontal, AppSpacing.md)
                .frame(minHeight: 32)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.16) : Color.white)
                            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                            .matchedGeometryEffect(id: "thumb", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(shares ? "addRecord.feed.shared" : "addRecord.feed.private")
    }
}

private struct FeedAnswerLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: AppSpacing.xs) {
            configuration.icon.font(.app.caption1.weight(.medium))
            configuration.title.font(.app.subheadline.weight(.medium)).lineLimit(1)
        }
    }
}

/// A small icon that says its one sentence when tapped.
private struct AddRecordFeedNote: View {

    let systemImage: String
    let tint: Color
    let text: LocalizedStringKey

    @State private var isShown = false

    var body: some View {
        Button {
            isShown = true
        } label: {
            Image(systemName: systemImage)
                .font(.app.subheadline)
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A full touch area without pushing the neighbours apart.
        .padding(.horizontal, -10)
        .accessibilityLabel(Text(text))
        .popover(isPresented: $isShown) {
            Text(text)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 260, alignment: .leading)
                .padding(AppSpacing.lg)
                .presentationCompactAdaptation(.popover)
        }
    }
}

// MARK: - Questions

extension View {
    /// Everything "Everyone" may have to ask first.
    func addRecordFeedQuestions(_ viewModel: AddRecordViewModel) -> some View {
        modifier(AddRecordFeedQuestions(viewModel: viewModel))
    }
}

private struct AddRecordFeedQuestions: ViewModifier {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.feedIdentity) private var identity

    func body(content: Content) -> some View {
        content
            .background {
                AddRecordFeedAlertPresenter(
                    question: viewModel.sharingQuestion,
                    onAnswer: answer
                )
            }
            .alert("community.share.error.other", isPresented: $viewModel.feedTurnOnFailed) {
                Button("common.ok", role: .cancel) {}
            }
            .sheet(isPresented: $viewModel.isJoiningFeed, onDismiss: { viewModel.joiningEnded() }) {
                if let sharing = viewModel.sharing, let identity {
                    CommunitySharingPromptSheet(
                        coordinator: sharing,
                        details: identity.details,
                        initials: identity.initials,
                        previewSummary: identity.previewSummary,
                        onFinished: { viewModel.isJoiningFeed = false }
                    )
                }
            }
    }

    private func answer(_ answer: AddRecordFeedAnswer) {
        viewModel.sharingQuestion = nil
        switch answer {
        case .onlyThisCup: viewModel.shareOnlyThisCup()
        case .always: Task { await viewModel.turnFeedOn() }
        case .cancel: break
        }
    }
}

enum AddRecordFeedAnswer {
    case onlyThisCup, always, cancel
}

/// The system alert, put together by hand for a red "Cancel". SwiftUI's
/// `.alert` has red only for a destructive button, and next to one it adds
/// a "Cancel" of its own: two of them in one window (2026-12-24).
struct AddRecordFeedAlertPresenter: UIViewControllerRepresentable {

    let question: AddRecordViewModel.SharingQuestion?
    let onAnswer: (AddRecordFeedAnswer) -> Void

    final class Coordinator {
        weak var alert: UIAlertController?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        guard let question, context.coordinator.alert == nil else { return }
        let alert = Self.makeAlert(for: question, onAnswer: onAnswer)
        context.coordinator.alert = alert
        // Not from inside a SwiftUI update.
        Task { @MainActor in
            controller.present(alert, animated: true)
        }
    }

    static func makeAlert(
        for question: AddRecordViewModel.SharingQuestion,
        onAnswer: @escaping (AddRecordFeedAnswer) -> Void
    ) -> UIAlertController {
        let title: String
        let message: String
        let buttons: [(title: String, style: UIAlertAction.Style, answer: AddRecordFeedAnswer)]
        let cancel = String(localized: "common.cancel")

        switch question {
        case .feedOff:
            title = String(localized: "addRecord.feed.off.title")
            message = String(localized: "addRecord.feed.off.message")
            buttons = [
                (String(localized: "addRecord.feed.off.onlyThis"), .default, .onlyThisCup),
                (String(localized: "addRecord.feed.off.turnOn"), .default, .always),
                (cancel, .destructive, .cancel)
            ]
        case .account:
            title = String(localized: "addRecord.feed.account.title")
            message = String(localized: "addRecord.feed.account.message")
            buttons = [(String(localized: "common.ok"), .cancel, .cancel)]
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.view.tintColor = UIColor(Color.app.brandPrimary)
        for button in buttons {
            alert.addAction(UIAlertAction(title: button.title, style: button.style) { _ in
                onAnswer(button.answer)
            })
        }
        return alert
    }
}

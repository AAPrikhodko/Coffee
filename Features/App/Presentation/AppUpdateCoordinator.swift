import Foundation
import Observation

/// Decides whether to tell the person about a newer build. Checked on
/// launch and every time the app comes back to the screen.
@MainActor
@Observable
final class AppUpdateCoordinator {

    /// An update the person may put off: a sheet.
    private(set) var offer: AppUpdateOffer?
    /// An update they may not: covers the app.
    private(set) var requiredOffer: AppUpdateOffer?
    private(set) var isPresenting = false

    let channel: AppUpdateChannel

    private let service: any AppUpdateService
    private let store: any AppUpdateHistoryStore
    private let installedBuild: Int?
    private let languageCode: String?
    private let now: () -> Date

    init(
        service: any AppUpdateService,
        store: any AppUpdateHistoryStore,
        channel: AppUpdateChannel = .current,
        installedBuild: Int? = AppVersion.build,
        languageCode: String? = Bundle.main.preferredLocalizations.first,
        now: @escaping () -> Date = Date.init
    ) {
        self.service = service
        self.store = store
        self.channel = channel
        self.installedBuild = installedBuild
        self.languageCode = languageCode
        self.now = now
    }

    func check() async {
        // A required update known from last time does not wait for the network.
        apply(service.cached(), requiredOnly: true)
        let fresh = await service.refresh()
        apply(fresh, requiredOnly: false)
    }

    /// Called when the sheet can really appear.
    func present() {
        guard let offer, !isPresenting else { return }
        isPresenting = true
        let previous = store.load().flatMap { $0.build == offer.build ? $0.timesShown : nil } ?? 0
        store.save(AppUpdateHistory(build: offer.build, timesShown: previous + 1, lastShownAt: now()))
    }

    func dismiss() {
        isPresenting = false
        offer = nil
    }

    private func apply(_ announcement: AppUpdateAnnouncement, requiredOnly: Bool) {
        let found = AppUpdatePolicy.offer(
            installedBuild: installedBuild,
            announcement: announcement,
            channel: channel,
            history: store.load(),
            languageCode: languageCode,
            now: now()
        )
        if let found, found.isRequired {
            requiredOffer = found
            dismiss()
        } else if !requiredOnly {
            requiredOffer = nil
            // The sheet on screen keeps its text until it is closed.
            if !isPresenting { offer = found }
        }
    }
}

extension AppUpdateChannel {
    /// TestFlight builds carry a sandbox receipt, App Store builds do not.
    static var current: AppUpdateChannel {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? .testFlight : .appStore
    }
}

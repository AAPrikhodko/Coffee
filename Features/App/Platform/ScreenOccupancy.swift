import UIKit

/// Whether a sheet, alert or tip is already up. SwiftUI drops a sheet
/// asked for while another one is showing, and no single view knows about
/// the sheets of all the tabs.
@MainActor
enum ScreenOccupancy {
    static var isSomethingPresented: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .contains { $0.presentedViewController != nil }
    }
}

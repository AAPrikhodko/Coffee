import DeviceCheck
import FirebaseAppCheck
import FirebaseCore

/// Firebase App Check attestation (Phase 9 release prep). Every
/// Firestore, Storage and Auth request then carries a token proving
/// it came from this app on a genuine device, so a scraped
/// `GoogleService-Info.plist` alone can no longer talk to the backend
/// once enforcement is switched on in the console.
///
/// - Release: App Attest; DeviceCheck on the rare device where App
///   Attest is unsupported. TestFlight and App Store builds always use
///   App Attest's production environment, whatever the entitlement
///   says.
/// - Debug (simulator and device): the debug provider. It logs a
///   "Firebase App Check debug token" on first launch; register it
///   under App Check → Apps → Manage debug tokens, or debug builds are
///   rejected once enforcement is on.
///
/// Must be installed before `FirebaseApp.configure()`.
final class CoffeeAppCheckProviderFactory: NSObject, AppCheckProviderFactory {

    static func install() {
        AppCheck.setAppCheckProviderFactory(CoffeeAppCheckProviderFactory())
    }

    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        if DCAppAttestService.shared.isSupported {
            return AppAttestProvider(app: app)
        }
        return DeviceCheckProvider(app: app)
        #endif
    }
}

import SwiftUI

/// User-facing theme choice for the whole app (C75).
///
/// Persisted as a raw string in `UserDefaults` under the key
/// `"appTheme"` via `@AppStorage` — one source of truth read by
/// `RootView` (applies `.preferredColorScheme(_:)` to the entire tree)
/// and by `SettingsTabView` / `AppearanceDetailView` (display + edit).
///
/// Three options match Apple's Display & Brightness pattern:
///
/// - `.system` — follow the device-level setting (no override). The
///   most common default; lets users who flip device-side dark mode
///   on a schedule see the same in-app.
/// - `.light` — force the light palette regardless of the device.
/// - `.dark` — force the dark palette regardless of the device.
///
/// Future "warm/sepia" 4th variant (Phase 7 spec mentions as
/// optional) is **deferred** — would require palette swap in
/// `AppColors`, not just a `ColorScheme` override.
public enum AppTheme: String, CaseIterable, Identifiable, Sendable, Codable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    /// `nil` for `.system` — SwiftUI then falls back to the parent /
    /// device colour scheme. `.light` / `.dark` force the palette.
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    /// Localizable display name (Settings → Appearance → Theme list,
    /// trailing value on the Settings row, accessibility label).
    public var localizedNameKey: LocalizedStringKey {
        switch self {
        case .system: return "settings.appearance.theme.option.system"
        case .light:  return "settings.appearance.theme.option.light"
        case .dark:   return "settings.appearance.theme.option.dark"
        }
    }

    /// Plain `String` variant — used where SwiftUI APIs need a concrete
    /// String (e.g. `cardRow(value:)` trailing on Settings, which is
    /// shared with currency / version rows that already pass `String`).
    public var displayName: String {
        switch self {
        case .system: return NSLocalizedString("settings.appearance.theme.option.system", comment: "")
        case .light:  return NSLocalizedString("settings.appearance.theme.option.light", comment: "")
        case .dark:   return NSLocalizedString("settings.appearance.theme.option.dark", comment: "")
        }
    }

    /// SF Symbol picked for the theme list row + (future) Settings
    /// row leading icon. Reuses Apple-conventional glyphs:
    /// gear for "follow system", sun for light, moon for dark.
    public var systemImageName: String {
        switch self {
        case .system: return "gearshape.fill"
        case .light:  return "sun.max.fill"
        case .dark:   return "moon.fill"
        }
    }

    // MARK: - AppStorage helpers

    /// Canonical AppStorage key — referenced by both `RootView` (the
    /// reader that applies `.preferredColorScheme`) and the
    /// Appearance detail view (the writer). Living in one place keeps
    /// them in sync if we ever rename.
    public static let storageKey = "appTheme"

    /// Decoder for the raw AppStorage value with a safe fallback to
    /// `.system`. Used by readers that don't want to declare their own
    /// `@AppStorage` (e.g. tests, snapshot helpers).
    public static func resolve(rawValue: String) -> AppTheme {
        AppTheme(rawValue: rawValue) ?? .system
    }
}

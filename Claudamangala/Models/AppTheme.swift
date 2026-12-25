import SwiftUI

/// The popover's look (Preferences → Appearance). New themes add a case here and their
/// styles in ThemeViews.swift; views ask the environment, never check a theme themselves.
enum AppTheme: String, CaseIterable, Identifiable {
    /// macOS 26's clear Liquid Glass (the default).
    case liquidGlass
    /// A frosted, behind-window blur like the Wi-Fi and Control Center menus.
    case frosted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidGlass: return "Liquid Glass"
        case .frosted: return "Frosted"
        }
    }

    var subtitle: String {
        switch self {
        case .liquidGlass:
            return "Default. Clear macOS glass that shows what's behind the popover."
        case .frosted:
            return "A frosted background like the Wi-Fi and Control Center menus. Easier to read over busy windows."
        }
    }
}

enum ThemePreferences {
    static let themeKey = "appTheme"
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .liquidGlass
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

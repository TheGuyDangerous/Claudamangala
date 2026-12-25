import Foundation

enum OAuthRefreshMode: String, CaseIterable {
    case local
    case cloud

    var title: String {
        switch self {
        case .local:
            return "Local refresh"
        case .cloud:
            return "Cloud refresh"
        }
    }
}

enum RefreshPreferences {
    static let oauthRefreshModeKey = "oauthRefreshMode"

    static func oauthRefreshMode(canUseCloudRefresh: Bool) -> OAuthRefreshMode {
        let stored = oauthRefreshMode
        if stored == .cloud, !canUseCloudRefresh {
            return .local
        }
        return stored
    }

    static var oauthRefreshMode: OAuthRefreshMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: oauthRefreshModeKey),
                  let mode = OAuthRefreshMode(rawValue: raw)
            else {
                return .local
            }
            return mode
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: oauthRefreshModeKey)
        }
    }
}

extension RefreshPreferences {
    /// Codex has its own Manual refresh setting (Preferences → Codex), separate from Claude's.
    static let codexRefreshModeKey = "codexRefreshMode"

    static func codexRefreshMode(canUseCloudRefresh: Bool) -> OAuthRefreshMode {
        guard canUseCloudRefresh else { return .local }
        let raw = UserDefaults.standard.string(forKey: codexRefreshModeKey) ?? ""
        // Cloud by default: the pipeline holds a lease while it refreshes.
        return OAuthRefreshMode(rawValue: raw) ?? .cloud
    }
}

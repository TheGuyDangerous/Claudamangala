import Foundation

enum CodexPreferences {
    /// Codex accounts are opt-in: until this is on, they're hidden and + adds Claude only.
    static let enabledKey = "codexSupportEnabled"
    /// Refresh due Codex logins on this Mac (for anyone without the cloud pipeline).
    static let autoLocalRefreshKey = "codexAutoLocalRefresh"
    /// Fetch Codex limits every time the menu opens (Claude has its own setting).
    static let fetchUsageOnMenuOpenKey = "codexUsageFetchOnMenuOpen"

    /// Until Codex has its own choice, its limits follow Claude's "Refresh limits on menu
    /// open" (both used that one setting before Codex got its own).
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [fetchUsageOnMenuOpenKey: UsagePreferences.fetchOnMenuOpen])
    }

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var autoLocalRefresh: Bool {
        get { UserDefaults.standard.bool(forKey: autoLocalRefreshKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoLocalRefreshKey) }
    }

    static var fetchUsageOnMenuOpen: Bool {
        get { UserDefaults.standard.bool(forKey: fetchUsageOnMenuOpenKey) }
        set { UserDefaults.standard.set(newValue, forKey: fetchUsageOnMenuOpenKey) }
    }
}

/// Which Claude account was last applied on this Mac, for the "active" badge when the
/// Mac's credentials no longer match the saved copy exactly (tokens rotate on refresh).
enum ActiveAccountPreferences {
    static let lastAppliedClaudeAccountIdKey = "lastAppliedClaudeAccountId"

    static var lastAppliedClaudeAccountId: String? {
        get { UserDefaults.standard.string(forKey: lastAppliedClaudeAccountIdKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastAppliedClaudeAccountIdKey) }
    }
}

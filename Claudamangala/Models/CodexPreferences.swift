import Foundation

enum CodexPreferences {
    static let enabledKey = "codexSupportEnabled"
    static let autoLocalRefreshKey = "codexAutoLocalRefresh"
    static let fetchUsageOnMenuOpenKey = "codexUsageFetchOnMenuOpen"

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

enum ActiveAccountPreferences {
    static let lastAppliedClaudeAccountIdKey = "lastAppliedClaudeAccountId"

    static var lastAppliedClaudeAccountId: String? {
        get { UserDefaults.standard.string(forKey: lastAppliedClaudeAccountIdKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastAppliedClaudeAccountIdKey) }
    }
}

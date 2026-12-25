import Foundation

enum CodexPreferences {
    /// Codex accounts are opt-in: until this is on, they're hidden and + adds Claude only.
    static let enabledKey = "codexSupportEnabled"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
}

import Foundation

struct ClaudeAccountUsage: Equatable {
    var fiveHourAvailable: Double?
    var weeklyAvailable: Double?
    var fiveHourResetsAt: Date?
    var weeklyResetsAt: Date?
    var isLoading = false
    var hasError = false
    var isStored = false

    static let loading = ClaudeAccountUsage(isLoading: true)

    var hasData: Bool {
        fiveHourAvailable != nil || weeklyAvailable != nil
    }

    static func fromStored(account: ClaudeAccount) -> ClaudeAccountUsage {
        guard account.hasStoredUsage else {
            return ClaudeAccountUsage(hasError: false)
        }
        return ClaudeAccountUsage(
            fiveHourAvailable: account.fiveHourAvailable,
            weeklyAvailable: account.weeklyAvailable,
            fiveHourResetsAt: account.fiveHourResetsAt,
            weeklyResetsAt: account.weeklyResetsAt,
            isStored: true
        )
    }

    var fiveHourDisplay: String {
        Self.usedDisplay(fromAvailable: fiveHourAvailable)
    }

    var weeklyDisplay: String {
        Self.usedDisplay(fromAvailable: weeklyAvailable)
    }

    static func usedValue(fromAvailable available: Double) -> Double {
        min(100, max(0, 100 - available))
    }

    static func usedDisplay(fromAvailable available: Double?) -> String {
        guard let available else { return "—" }
        return "\(Int(usedValue(fromAvailable: available).rounded()))%"
    }

    static func refreshTimeDisplay(resetsAt: Date?) -> String? {
        guard let resetsAt else { return nil }
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Asia/Kolkata")
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: resetsAt) + " IST"
    }
}

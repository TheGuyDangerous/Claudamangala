import Foundation

/// What a saved account holds. Firestore field `kind`; documents without it are `.credentials`.
enum AccountKind: String, Codable {
    /// A `claudeAiOauth` session (access + refresh token) that the pipeline keeps fresh.
    case credentials
    /// A long-lived token from `claude setup-token`. Never refreshed; Apply writes it
    /// to `~/.claude/oauth-token`.
    case oauthToken
}

struct ClaudeAccount: Codable, Identifiable, Equatable {
    var id: String?
    /// Firebase Auth UID of the user who owns this account document.
    var ownerUid: String?
    var label: String
    var accessToken: String
    var refreshToken: String
    var expiresAt: Double
    var scopes: [String]
    var active: Bool

    var lastRefreshStatus: String
    var lastError: String?
    var consecutiveFailures: Int

    var lastRefreshedAt: Date?
    var createdAt: Date?
    var updatedAt: Date?

    var fiveHourAvailable: Double?
    var weeklyAvailable: Double?
    var fiveHourResetsAt: Date?
    var weeklyResetsAt: Date?
    var usageUpdatedAt: Date?

    var kind: AccountKind = .credentials

    var isOAuthToken: Bool {
        kind == .oauthToken
    }

    var hasStoredUsage: Bool {
        fiveHourAvailable != nil || weeklyAvailable != nil
    }

    /// Stable identity for SwiftUI lists (Firestore document id, or label fallback).
    var listId: String {
        id ?? label
    }

    var expiresInDescription: String {
        if isOAuthToken { return "long-lived token" }
        let remainingMs = expiresAt - Date().timeIntervalSince1970 * 1000
        if remainingMs <= 0 { return "expired" }
        let minutes = Int(remainingMs / 60_000)
        if minutes < 60 { return "expires in \(minutes)m" }
        return "expires in \(minutes / 60)h \(minutes % 60)m"
    }

    var refreshStatusDescription: String {
        isOAuthToken ? "not needed" : lastRefreshStatus
    }

    var isExpiringSoon: Bool {
        if isOAuthToken { return false }
        let remainingMs = expiresAt - Date().timeIntervalSince1970 * 1000
        return remainingMs <= 2 * 60 * 60 * 1000
    }

    /// What the per-account Copy button puts on the clipboard: the bare token for
    /// token accounts, the `claudeAiOauth` JSON otherwise.
    func clipboardText() throws -> String {
        isOAuthToken ? accessToken : try credentialsClipboardJSON()
    }

    func credentialsClipboardJSON() throws -> String {
        let oauth: [String: Any] = [
            "accessToken": accessToken,
            "refreshToken": refreshToken,
            "expiresAt": expiresAt,
            "scopes": scopes,
        ]
        let wrapper: [String: Any] = ["claudeAiOauth": oauth]
        let data = try JSONSerialization.data(
            withJSONObject: wrapper,
            options: [.prettyPrinted, .sortedKeys]
        )
        guard let string = String(data: data, encoding: .utf8) else {
            throw ClipboardError.encodingFailed
        }
        return string
    }
}

enum ClipboardError: Error, LocalizedError {
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Could not encode credentials for the clipboard."
        }
    }
}

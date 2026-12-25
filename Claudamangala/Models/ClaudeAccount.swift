import Foundation

/// What a saved account holds. Firestore field `kind`; documents without it are `.credentials`.
enum AccountKind: String, Codable {
    /// A `claudeAiOauth` session (access + refresh token) that the pipeline keeps fresh.
    case credentials
    /// A long-lived token from `claude setup-token`. Never refreshed; Apply writes it
    /// to `~/.claude/oauth-token`.
    case oauthToken
}

/// Which login a saved account holds. Firestore field `provider`; documents without it are `.claude`.
enum AccountProvider: String, Codable, CaseIterable, Identifiable {
    case claude
    /// A Codex login (`~/.codex/auth.json`, used by the ChatGPT app and the Codex CLI).
    case codex

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }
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

    var provider: AccountProvider = .claude
    /// Codex accounts: the whole `auth.json`. The token fields above mirror it.
    var codexAuthJson: String?
    var codexAccountId: String?
    var codexLoginOwnerId: String?
    var email: String?
    var planType: String?

    /// Who did the last successful refresh: "cloud" (the pipeline), "local" (Claudamangala
    /// on a Mac), or "mac" (this Mac's ChatGPT app / Codex CLI; Claudamangala saved it).
    var lastRefreshSource: String?
    /// Codex refresh bookkeeping, shared with the pipeline.
    var lastAttemptAt: Date?
    var refreshLeaseUntil: Date?

    var isOAuthToken: Bool {
        kind == .oauthToken
    }

    var isCodex: Bool {
        provider == .codex
    }

    /// The saved Codex login, parsed. Nil for Claude accounts.
    var codexAuth: CodexAuth? {
        guard isCodex, let codexAuthJson else { return nil }
        return try? CodexAuth.parse(codexAuthJson)
    }

    /// Whether `auth` is this account's Codex sign-in (its tokens may have rotated since).
    func holdsCodexLogin(_ auth: CodexAuth) -> Bool {
        guard isCodex else { return false }
        return CodexAuth.sameLogin(
            loginOwnerId: codexLoginOwnerId, accountId: codexAccountId, email: email, refreshToken: refreshToken,
            otherLoginOwnerId: auth.loginOwnerId, otherAccountId: auth.accountId,
            otherEmail: auth.email, otherRefreshToken: auth.refreshToken
        )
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
        let hours = minutes / 60
        if hours >= 24 { return "expires in \(hours / 24)d \(hours % 24)h" }
        return "expires in \(hours)h \(minutes % 60)m"
    }

    var refreshStatusDescription: String {
        if isOAuthToken { return "not needed" }
        guard lastRefreshStatus == "success", let source = lastRefreshSourceTitle else { return lastRefreshStatus }
        return "success · \(source)"
    }

    var lastRefreshSourceTitle: String? {
        switch lastRefreshSource {
        case "cloud": return "cloud"
        case "local": return "local"
        case "mac": return isCodex ? "ChatGPT app" : "this Mac"
        default: return nil
        }
    }

    var isExpiringSoon: Bool {
        if isOAuthToken { return false }
        let remainingMs = expiresAt - Date().timeIntervalSince1970 * 1000
        // Codex logins are refreshed with days to spare; under two days means refreshes are failing.
        let threshold: Double = isCodex ? 2 * 24 * 60 * 60 * 1000 : 2 * 60 * 60 * 1000
        return remainingMs <= threshold
    }

    /// What the per-account Copy button puts on the clipboard: the bare token for
    /// token accounts, the auth.json for Codex, the `claudeAiOauth` JSON otherwise.
    func clipboardText() throws -> String {
        if isCodex {
            guard let codexAuthJson else { throw ClipboardError.encodingFailed }
            return codexAuthJson
        }
        return isOAuthToken ? accessToken : try credentialsClipboardJSON()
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

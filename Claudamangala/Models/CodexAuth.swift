import Foundation

/// A Codex login: the contents of `~/.codex/auth.json`, which the ChatGPT app and the
/// Codex CLI share. The JSON text is kept as it was written, so fields Codex adds in
/// later versions survive being saved, synced and applied.
///
/// Codex refresh tokens are single-use: each refresh returns a new one and the old one
/// stops working. Two copies of one login must never both be refreshed.
struct CodexAuth: Equatable {
    /// The auth.json text.
    let rawJSON: String

    let accessToken: String
    let refreshToken: String
    let idToken: String
    /// `tokens.account_id`: the ChatGPT workspace.
    let accountId: String?
    /// `tokens.login_owner_id`: one completed sign-in. Token rotation keeps it.
    let loginOwnerId: String?
    /// `last_refresh` as written, and parsed.
    let lastRefreshRaw: String?
    let lastRefresh: Date?

    let email: String?
    let planType: String?
    let accessTokenExpiresAt: Date?

    static func == (lhs: CodexAuth, rhs: CodexAuth) -> Bool {
        lhs.rawJSON == rhs.rawJSON
    }

    /// Parses a pasted or read `auth.json`. Only ChatGPT logins are accepted.
    static func parse(_ text: String) throws -> CodexAuth {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CodexAuthError.empty }
        guard
            let data = trimmed.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw CodexAuthError.notJSON }

        guard let tokens = object["tokens"] as? [String: Any] else {
            if let key = object["OPENAI_API_KEY"] as? String, !key.isEmpty {
                throw CodexAuthError.apiKeyLogin
            }
            throw CodexAuthError.missingTokens
        }
        if let mode = object["auth_mode"] as? String, mode.lowercased() != "chatgpt" {
            throw CodexAuthError.unsupportedMode(mode)
        }
        guard
            let accessToken = tokens["access_token"] as? String, !accessToken.isEmpty,
            let refreshToken = tokens["refresh_token"] as? String, !refreshToken.isEmpty,
            let idToken = tokens["id_token"] as? String, !idToken.isEmpty
        else { throw CodexAuthError.missingTokens }

        let idClaims = Self.jwtClaims(idToken) ?? [:]
        let authClaims = idClaims["https://api.openai.com/auth"] as? [String: Any] ?? [:]
        let profileClaims = idClaims["https://api.openai.com/profile"] as? [String: Any] ?? [:]
        let accessExp = (Self.jwtClaims(accessToken)?["exp"] as? NSNumber)?.doubleValue
        let lastRefreshRaw = object["last_refresh"] as? String

        return CodexAuth(
            rawJSON: trimmed,
            accessToken: accessToken,
            refreshToken: refreshToken,
            idToken: idToken,
            accountId: tokens["account_id"] as? String,
            loginOwnerId: tokens["login_owner_id"] as? String,
            lastRefreshRaw: lastRefreshRaw,
            lastRefresh: lastRefreshRaw.flatMap(Self.parseDate),
            email: (idClaims["email"] as? String) ?? (profileClaims["email"] as? String),
            planType: authClaims["chatgpt_plan_type"] as? String,
            accessTokenExpiresAt: accessExp.map { Date(timeIntervalSince1970: $0) }
        )
    }

    /// The access token's expiry in ms since epoch (the `expiresAt` the account list shows).
    var expiresAtMs: Double {
        (accessTokenExpiresAt?.timeIntervalSince1970 ?? 0) * 1000
    }

    /// Same rule as the pipeline: a week after the last refresh (Codex itself waits 8 days),
    /// or sooner if the 10-day access token is down to its last 3 days.
    func isRefreshDue(now: Date = Date()) -> Bool {
        guard let lastRefresh else { return true }
        if now.timeIntervalSince(lastRefresh) >= 7 * 86_400 { return true }
        if let expires = accessTokenExpiresAt, expires.timeIntervalSince(now) <= 3 * 86_400 { return true }
        return false
    }

    /// Whether this is the same sign-in as `other`, even after its tokens rotated.
    func isSameLogin(as other: CodexAuth) -> Bool {
        Self.sameLogin(
            loginOwnerId: loginOwnerId, accountId: accountId, email: email, refreshToken: refreshToken,
            otherLoginOwnerId: other.loginOwnerId, otherAccountId: other.accountId,
            otherEmail: other.email, otherRefreshToken: other.refreshToken
        )
    }

    static func sameLogin(
        loginOwnerId: String?, accountId: String?, email: String?, refreshToken: String,
        otherLoginOwnerId: String?, otherAccountId: String?, otherEmail: String?, otherRefreshToken: String
    ) -> Bool {
        if refreshToken == otherRefreshToken { return true }
        if let loginOwnerId, let otherLoginOwnerId { return loginOwnerId == otherLoginOwnerId }
        // Logins written before login_owner_id existed: same workspace and same person.
        guard let accountId, accountId == otherAccountId, let email, email == otherEmail else { return false }
        return true
    }

    /// The login after a refresh: new tokens (keeping any the response left out) and a
    /// new `last_refresh`. Everything else in the JSON is kept.
    func applyingRefresh(
        accessToken newAccess: String?,
        refreshToken newRefresh: String?,
        idToken newId: String?,
        now: Date = Date()
    ) throws -> CodexAuth {
        guard
            let data = rawJSON.data(using: .utf8),
            var object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            var tokens = object["tokens"] as? [String: Any]
        else { throw CodexAuthError.notJSON }

        if let newAccess, !newAccess.isEmpty { tokens["access_token"] = newAccess }
        if let newRefresh, !newRefresh.isEmpty { tokens["refresh_token"] = newRefresh }
        if let newId, !newId.isEmpty { tokens["id_token"] = newId }
        object["tokens"] = tokens
        object["last_refresh"] = Self.formatDate(now)

        let output = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        guard let text = String(data: output, encoding: .utf8) else { throw CodexAuthError.notJSON }
        return try Self.parse(text)
    }

    // MARK: - Helpers

    static func jwtClaims(_ token: String) -> [String: Any]? {
        let segments = token.split(separator: ".")
        guard segments.count == 3 else { return nil }
        var payload = String(segments[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload.append("=") }
        guard let data = Data(base64Encoded: payload) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Codex writes `last_refresh` with microseconds ("…44.580483Z"); the pipeline with
    /// milliseconds. ISO8601DateFormatter only reads up to milliseconds, so trim first.
    static func parseDate(_ value: String) -> Date? {
        var text = value
        if let dot = text.firstIndex(of: "."), let end = text[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            let fraction = text[text.index(after: dot)..<end]
            if fraction.count > 3 {
                text = String(text[..<dot]) + "." + fraction.prefix(3) + text[end...]
            }
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    static func formatDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

enum CodexAuthError: Error, LocalizedError {
    case empty
    case notJSON
    case missingTokens
    case apiKeyLogin
    case unsupportedMode(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Paste the contents of ~/.codex/auth.json."
        case .notJSON:
            return "That isn't valid JSON. Paste the whole ~/.codex/auth.json file."
        case .missingTokens:
            return "This JSON has no ChatGPT login (tokens.access_token, refresh_token and id_token). Sign in to the ChatGPT app or run `codex login` first."
        case .apiKeyLogin:
            return "This auth.json uses an API key, not a ChatGPT login. Only ChatGPT logins can be saved here."
        case .unsupportedMode(let mode):
            return "This auth.json uses \"\(mode)\" login. Only ChatGPT logins can be saved here."
        }
    }
}

import Foundation

/// Refreshes a Codex login with the request Codex itself makes. Used for a manual
/// Refresh when the cloud pipeline isn't available; the pipeline does the weekly ones.
enum CodexOAuthRefreshService {
    private static let endpoint = URL(string: "https://auth.openai.com/oauth/token")!
    /// Codex CLI's public OAuth client id (the one `codex login` uses), not a secret.
    private static let defaultClientId = "app_EMoamEEZ73f0CkXaXp7hrann"

    static func refresh(_ auth: CodexAuth) async throws -> CodexAuth {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 45
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_id": clientId(for: auth),
            "grant_type": "refresh_token",
            "refresh_token": auth.refreshToken,
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CodexOAuthError.network }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        guard (200 ... 299).contains(http.statusCode), let access = json["access_token"] as? String else {
            throw CodexOAuthError.rejected(status: http.statusCode, code: errorCode(json))
        }
        return try auth.applyingRefresh(
            accessToken: access,
            refreshToken: json["refresh_token"] as? String,
            idToken: json["id_token"] as? String
        )
    }

    private static func clientId(for auth: CodexAuth) -> String {
        guard
            let data = auth.rawJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tokens = object["tokens"] as? [String: Any],
            let provenance = tokens["oauth_provenance"] as? [String: Any],
            let recorded = provenance["client_id"] as? String,
            recorded.hasPrefix("app_")
        else { return defaultClientId }
        return recorded
    }

    private static func errorCode(_ json: [String: Any]) -> String? {
        if let error = json["error"] as? [String: Any] { return error["code"] as? String }
        return (json["error_code"] as? String) ?? (json["error"] as? String)
    }
}

/// The 5-hour and weekly Codex limits, from the endpoint the Codex CLI reads.
enum CodexUsageService {
    private static let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    static func fetch(accessToken: String, accountId: String?) async throws -> ClaudeAccountUsage {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if let accountId, !accountId.isEmpty {
            request.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Claudamangala/1.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ClaudeUsageError.network }
        guard http.statusCode == 200 else { throw ClaudeUsageError.http(http.statusCode) }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let limits = json?["rate_limit"] as? [String: Any] else { throw ClaudeUsageError.parse }

        // primary_window is the 5-hour window, secondary_window the weekly one.
        let windows = [limits["primary_window"], limits["secondary_window"]].map { $0 as? [String: Any] }
        func window(seconds: Double) -> [String: Any]? {
            windows.compactMap { $0 }.first { number($0["limit_window_seconds"]) == seconds }
        }
        let fiveHour = window(seconds: 18_000) ?? windows[0]
        let weekly = window(seconds: 604_800) ?? windows[1]

        guard fiveHour != nil || weekly != nil else { throw ClaudeUsageError.parse }
        return ClaudeAccountUsage(
            fiveHourAvailable: number(fiveHour?["used_percent"]).map { 100 - $0 },
            weeklyAvailable: number(weekly?["used_percent"]).map { 100 - $0 },
            fiveHourResetsAt: number(fiveHour?["reset_at"]).map { Date(timeIntervalSince1970: $0) },
            weeklyResetsAt: number(weekly?["reset_at"]).map { Date(timeIntervalSince1970: $0) }
        )
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: return number.doubleValue
        case let string as String: return Double(string)
        default: return nil
        }
    }
}

enum CodexOAuthError: Error, LocalizedError {
    case network
    case rejected(status: Int, code: String?)

    var errorDescription: String? {
        switch self {
        case .network:
            return "No internet connection."
        case .rejected(_, let code?) where code == "refresh_token_reused":
            return "This login's refresh token was already used (another app or Mac refreshed it first). Sign in again and paste the new auth.json."
        case .rejected(_, let code?) where code == "refresh_token_expired":
            return "This login's refresh token has expired. Sign in again and paste the new auth.json."
        case .rejected(_, let code?) where code == "refresh_token_invalidated":
            return "This login was signed out. Sign in again and paste the new auth.json."
        case .rejected(let status, let code):
            return "Codex refresh failed (HTTP \(status)\(code.map { ", \($0)" } ?? ""))."
        }
    }
}

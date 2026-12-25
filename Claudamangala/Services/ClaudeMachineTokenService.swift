import Darwin
import Foundation

/// The machine-wide OAuth token file, `~/.claude/oauth-token`.
///
/// When the file exists, `~/.local/bin/claude` and `~/.zprofile` export it as
/// `CLAUDE_CODE_OAUTH_TOKEN`, which Claude Code prefers over the saved login in
/// `~/.claude/.credentials.json`. Deleting the file puts this Mac back on that login.
enum ClaudeMachineTokenService {
    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("oauth-token")
    }

    static var displayPath: String { "~/.claude/oauth-token" }

    /// The token applied on this Mac, or nil when there is none.
    static func readToken() -> String? {
        guard let data = try? Data(contentsOf: fileURL),
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    /// Writes the token readable by this user only. The file is created with
    /// mode 600 and moved into place, so it is never briefly world-readable.
    static func writeToken(_ token: String) throws {
        let fm = FileManager.default
        let url = fileURL
        let directory = url.deletingLastPathComponent()

        do {
            if !fm.fileExists(atPath: directory.path) {
                try fm.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            }
        } catch {
            throw ClaudeMachineTokenError.writeFailed(error.localizedDescription)
        }

        let temp = directory.appendingPathComponent(".oauth-token.\(UUID().uuidString)")
        guard fm.createFile(
            atPath: temp.path,
            contents: Data(token.utf8),
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw ClaudeMachineTokenError.writeFailed("could not create a temporary file")
        }
        guard rename(temp.path, url.path) == 0 else {
            let reason = String(cString: strerror(errno))
            try? fm.removeItem(at: temp)
            throw ClaudeMachineTokenError.writeFailed(reason)
        }
    }

    static func removeToken() throws {
        let url = fileURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw ClaudeMachineTokenError.removeFailed(error.localizedDescription)
        }
    }
}

/// Validates a pasted long-lived OAuth token (`claude setup-token`).
enum OAuthTokenInput {
    static let prefix = "sk-ant-oat"

    /// Accepts the bare token, or a pasted `export CLAUDE_CODE_OAUTH_TOKEN=...` line.
    static func normalize(_ text: String) throws -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw OAuthTokenInputError.empty }

        for lead in ["export ", "CLAUDE_CODE_OAUTH_TOKEN="] where value.hasPrefix(lead) {
            value = String(value.dropFirst(lead.count))
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t"))

        if value.hasPrefix("sk-ant-api") {
            throw OAuthTokenInputError.apiKey
        }
        guard value.hasPrefix(prefix),
              value.count > 40,
              value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else {
            throw OAuthTokenInputError.invalid
        }
        return value
    }
}

enum OAuthTokenInputError: Error, LocalizedError {
    case empty
    case apiKey
    case invalid

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Paste the OAuth token first."
        case .apiKey:
            return "This is an API key (sk-ant-api…). Paste the OAuth token from `claude setup-token` (sk-ant-oat…)."
        case .invalid:
            return "That doesn't look like an OAuth token. It starts with sk-ant-oat."
        }
    }
}

enum ClaudeMachineTokenError: Error, LocalizedError {
    case writeFailed(String)
    case removeFailed(String)

    var errorDescription: String? {
        switch self {
        case .writeFailed(let message):
            return "Could not write \(ClaudeMachineTokenService.displayPath): \(message)"
        case .removeFailed(let message):
            return "Could not delete \(ClaudeMachineTokenService.displayPath): \(message)"
        }
    }
}

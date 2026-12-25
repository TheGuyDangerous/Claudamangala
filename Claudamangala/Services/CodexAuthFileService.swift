import Darwin
import Foundation

/// This Mac's Codex login, `~/.codex/auth.json`. The ChatGPT app and the Codex CLI both
/// read it (a running ChatGPT app only on launch, or when its own token needs refreshing).
enum CodexAuthFileService {
    static var fileURL: URL {
        codexHome.appendingPathComponent("auth.json")
    }

    static var displayPath: String { "~/.codex/auth.json" }

    /// `$CODEX_HOME` if this app was started with it, else `~/.codex` (what Codex uses).
    private static var codexHome: URL {
        if let custom = ProcessInfo.processInfo.environment["CODEX_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    /// The file's text, or nil when there is no file.
    static func readText() -> String? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Writes the login readable by this user only. The file is created with mode 600 and
    /// moved into place, so Codex never reads a half-written file.
    static func write(_ auth: CodexAuth) throws {
        let fm = FileManager.default
        let url = fileURL
        let directory = url.deletingLastPathComponent()

        do {
            if !fm.fileExists(atPath: directory.path) {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
        } catch {
            throw CodexAuthFileError.writeFailed(error.localizedDescription)
        }

        let temp = directory.appendingPathComponent(".auth.json.claudamangala.\(UUID().uuidString)")
        let text = auth.rawJSON.hasSuffix("\n") ? auth.rawJSON : auth.rawJSON + "\n"
        guard fm.createFile(atPath: temp.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw CodexAuthFileError.writeFailed("could not create a temporary file")
        }
        guard rename(temp.path, url.path) == 0 else {
            let reason = String(cString: strerror(errno))
            try? fm.removeItem(at: temp)
            throw CodexAuthFileError.writeFailed(reason)
        }
    }
}

/// What this Mac's `~/.codex/auth.json` holds.
enum CodexMachineLogin: Equatable {
    case none
    case unreadable(String)
    case login(CodexAuth)

    static func current() -> CodexMachineLogin {
        guard let text = CodexAuthFileService.readText() else { return .none }
        do {
            return .login(try CodexAuth.parse(text))
        } catch {
            return .unreadable(error.localizedDescription)
        }
    }

    var auth: CodexAuth? {
        if case .login(let auth) = self { return auth }
        return nil
    }
}

enum CodexAuthFileError: Error, LocalizedError {
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .writeFailed(let message):
            return "Could not write \(CodexAuthFileService.displayPath): \(message)"
        }
    }
}

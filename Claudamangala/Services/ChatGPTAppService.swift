import AppKit
import Foundation

/// The ChatGPT desktop app (it carries Codex). A running copy reads `~/.codex/auth.json`
/// only when it starts, so after Apply it has to restart to use the new login.
enum ChatGPTAppService {
    static let bundleIdentifier = "com.openai.codex"

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    /// Quits the app (as ⌘Q does, so it can save its state) and opens it again in the background.
    @MainActor
    static func restart() async throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        guard let url = running.first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        else { throw ChatGPTAppError.notInstalled }

        for app in running { app.terminate() }
        for _ in 0 ..< 75 where !running.allSatisfy(\.isTerminated) {
            try await Task.sleep(for: .milliseconds(200))
        }
        guard running.allSatisfy(\.isTerminated) else { throw ChatGPTAppError.didNotQuit }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

enum ChatGPTAppError: Error, LocalizedError {
    case notInstalled
    case didNotQuit

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "The ChatGPT app isn't installed."
        case .didNotQuit:
            return "ChatGPT didn't quit (it may be asking about running tasks). Quit it with ⌘Q and open it again."
        }
    }
}

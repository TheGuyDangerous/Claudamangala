import AppKit
import SwiftUI

/// Copies this Mac's `~/.codex/auth.json`. Returns the feedback text for the button.
@MainActor
func copyCodexMachineLoginToClipboard() -> String {
    guard let text = CodexAuthFileService.readText() else { return "Not found" }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    return "Copied ✓"
}

/// "Found current login …" line, the same shape as Claude's "Found current session …".
struct CodexLoginSummary: View {
    let auth: CodexAuth

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.green)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var text: String {
        var who = [auth.email, auth.planType.map { $0.capitalized }].compactMap { $0 }.joined(separator: " · ")
        if !who.isEmpty { who = " (\(who))" }
        return "Found current login\(who), \(Self.expiry(auth))."
    }

    static func expiry(_ auth: CodexAuth) -> String {
        guard let expires = auth.accessTokenExpiresAt else { return "no expiry" }
        let minutes = Int(expires.timeIntervalSinceNow / 60)
        if minutes <= 0 { return "expired (it refreshes on next use)" }
        if minutes < 60 { return "expires in \(minutes)m" }
        let hours = minutes / 60
        if hours >= 24 { return "expires in \(hours / 24)d \(hours % 24)h" }
        return "expires in \(hours)h \(minutes % 60)m"
    }
}

/// Warns when a login is already saved: two saved copies would both get refreshed, and a
/// Codex refresh token only works once.
struct CodexDuplicateWarning: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let auth: CodexAuth
    var editingAccountId: String?

    var body: some View {
        if let duplicate = accountsViewModel.accounts.first(where: { $0.id != editingAccountId && $0.holdsCodexLogin(auth) }) {
            Text("Already saved as \"\(duplicate.label)\". Saving the same login twice makes the copies refresh separately, and one of them stops working.")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Paste box for a Codex `auth.json` (Add → Codex → JSON, and Edit), styled like Claude's JSON box.
struct CodexJSONField: View {
    @Bindable var accountsViewModel: AccountsViewModel
    @Binding var jsonText: String
    var editingAccountId: String?
    var caption = "Paste ~/.codex/auth.json."
    var editorHeight: ClosedRange<CGFloat> = 120 ... 160

    private var parsed: Result<CodexAuth, Error>? {
        guard !jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        do { return .success(try CodexAuth.parse(jsonText)) } catch { return .failure(error) }
    }

    var body: some View {
        Text(caption)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        TextEditor(text: $jsonText)
            .font(.system(.caption, design: .monospaced))
            .frame(minHeight: editorHeight.lowerBound, maxHeight: editorHeight.upperBound)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
            )

        switch parsed {
        case .success(let auth)?:
            CodexDuplicateWarning(accountsViewModel: accountsViewModel, auth: auth, editingAccountId: editingAccountId)
        case .failure(let error)?:
            Text(error.localizedDescription)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        case nil:
            EmptyView()
        }
    }
}

/// Confirms writing a Codex account to `~/.codex/auth.json`, then offers to restart the
/// ChatGPT app, which only reads the file when it starts.
struct CodexApplyPanel: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let account: ClaudeAccount
    let onFinished: () -> Void
    let onSuccess: (String) -> Void

    @State private var applyError: String?
    @State private var isApplying = false
    @State private var applied = false
    @State private var isRestarting = false
    @State private var restartError: String?
    @State private var copyFeedback: String?

    /// The Mac's current login, when it's a different sign-in that isn't saved anywhere.
    private var unsavedMachineLogin: CodexAuth? {
        guard let local = accountsViewModel.codexMachine.auth else { return nil }
        if account.holdsCodexLogin(local) { return nil }
        if accountsViewModel.codexMachineAccount != nil { return nil }
        return local
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelBackHeader(title: applied ? "Codex Account Applied" : "Switch Codex Account", onBack: onFinished)

            if applied {
                appliedBody
            } else {
                confirmBody
            }

            if let applyError {
                Text(applyError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            accountsViewModel.reloadCodexMachine()
        }
    }

    @ViewBuilder
    private var confirmBody: some View {
        Text("Switch Codex to \"\(account.label)\"?")
            .font(.body)

        Text("This writes \(CodexAuthFileService.displayPath), the login the ChatGPT app and Codex CLI share on this Mac.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        if let unsaved = unsavedMachineLogin {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("The login on this Mac (\(unsaved.email ?? "unknown account")) isn't saved in Claudamangala. Copy it first, or you'll have to sign in again to get it back.")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(copyFeedback ?? "Copy") {
                    let message = copyCodexMachineLoginToClipboard()
                    copyFeedback = message
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copyFeedback == message { copyFeedback = nil }
                    }
                }
                .themedButtonStyle()
            }
            .font(.caption)
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(0.05))
            }
        }

        HStack {
            Spacer()
            Button("Cancel") { onFinished() }
                .buttonStyle(.plain)
                .disabled(isApplying)

            Button {
                apply()
            } label: {
                if isApplying {
                    ProgressView().controlSize(.small)
                } else {
                    Text(unsavedMachineLogin == nil ? "Apply" : "Replace & Apply")
                }
            }
            .themedButtonStyle()
            .disabled(isApplying)
        }
    }

    @ViewBuilder
    private var appliedBody: some View {
        Text("\"\(account.label)\" is now this Mac's Codex login.")
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)

        if ChatGPTAppService.isRunning {
            Text("The ChatGPT app is open and keeps its old login until it restarts. Codex CLI sessions that are already running need a restart too; new ones use the new login.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("The ChatGPT app and new Codex CLI sessions use it from their next start.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let restartError {
            Text(restartError)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }

        HStack {
            Spacer()
            Button("Done") { onFinished() }
                .buttonStyle(.plain)
                .disabled(isRestarting)

            if ChatGPTAppService.isRunning || isRestarting {
                Button {
                    restart()
                } label: {
                    if isRestarting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Restart ChatGPT")
                    }
                }
                .themedButtonStyle()
                .disabled(isRestarting)
            }
        }
    }

    private func apply() {
        guard !isApplying else { return }
        isApplying = true
        applyError = nil

        Task {
            do {
                try await accountsViewModel.applyCodexAccount(account)
                await MainActor.run {
                    onSuccess(account.id ?? account.label)
                    applied = true
                    isApplying = false
                }
            } catch {
                await MainActor.run {
                    applyError = error.localizedDescription
                    isApplying = false
                }
            }
        }
    }

    private func restart() {
        guard !isRestarting else { return }
        isRestarting = true
        restartError = nil
        Task { @MainActor in
            do {
                try await ChatGPTAppService.restart()
                onFinished()
            } catch {
                restartError = error.localizedDescription
                isRestarting = false
            }
        }
    }
}

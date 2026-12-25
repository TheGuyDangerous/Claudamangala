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

/// Main page line: which Codex login this Mac's ChatGPT app and Codex CLI use.
struct CodexMachineStatusRow: View {
    @Bindable var accountsViewModel: AccountsViewModel

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .foregroundStyle(.secondary)
            switch accountsViewModel.codexMachine {
            case .login(let auth):
                Text("Codex on this Mac:")
                if let saved = accountsViewModel.codexMachineAccount {
                    Text(saved.label)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(auth.email ?? "a login")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("· not saved")
                        .foregroundStyle(.orange)
                        .help("This login isn't saved in Claudamangala. Add it with + → Codex to back it up and keep it refreshed.")
                }
            case .none:
                Text("Codex on this Mac: signed out")
                    .foregroundStyle(.secondary)
            case .unreadable:
                Text("Codex on this Mac: \(CodexAuthFileService.displayPath) can't be read")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.primary.opacity(0.05))
        }
    }
}

/// Paste box for a Codex `auth.json`, shared by the Add and Edit panels.
struct CodexAuthField: View {
    @Bindable var accountsViewModel: AccountsViewModel
    @Binding var jsonText: String
    /// The account being edited, so its own login isn't reported as a duplicate.
    var editingAccountId: String?

    @State private var machineText: String?

    private var trimmed: String {
        jsonText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsed: Result<CodexAuth, Error>? {
        guard !trimmed.isEmpty else { return nil }
        do { return .success(try CodexAuth.parse(jsonText)) } catch { return .failure(error) }
    }

    /// Another saved account that already holds this sign-in.
    private var duplicate: ClaudeAccount? {
        guard case .success(let auth)? = parsed else { return nil }
        return accountsViewModel.accounts.first { $0.id != editingAccountId && $0.holdsCodexLogin(auth) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Paste \(CodexAuthFileService.displayPath) (the ChatGPT app and Codex CLI share it). It's backed up in Firebase and refreshed by the pipeline a week after each refresh.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextEditor(text: $jsonText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 110, maxHeight: 150)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                )

            switch parsed {
            case .success(let auth)?:
                Text(summary(auth))
                    .font(.caption)
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            case .failure(let error)?:
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            case nil:
                EmptyView()
            }

            if let duplicate {
                Text("This login is already saved as \"\(duplicate.label)\". Saving it twice means two copies get refreshed, and one of them stops working.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let machineText, machineText.trimmingCharacters(in: .whitespacesAndNewlines) != trimmed {
                Button("Use this Mac's \(CodexAuthFileService.displayPath)") {
                    jsonText = machineText
                }
                .buttonStyle(.plain)
                .font(.caption)
            }
        }
        .onAppear {
            machineText = CodexAuthFileService.readText()
        }
    }

    private func summary(_ auth: CodexAuth) -> String {
        var parts = ["Found a ChatGPT login"]
        if let email = auth.email { parts.append(email) }
        if let plan = auth.planType { parts.append(plan) }
        return parts.joined(separator: " · ")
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
                .buttonStyle(.glass)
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
            .buttonStyle(.glass)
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
                .buttonStyle(.glass)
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

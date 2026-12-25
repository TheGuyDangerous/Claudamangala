import SwiftUI

struct ApplyConfirmPanel: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let account: ClaudeAccount
    let onFinished: () -> Void
    let onSuccess: (String) -> Void

    @AppStorage(ApplyDestinationPreferences.destinationKey) private var applyDestinationRaw = ApplyDestination.keychain.rawValue
    @State private var applyError: String?
    @State private var isApplying = false

    private var applyDestination: ApplyDestination {
        ApplyDestination(rawValue: applyDestinationRaw) ?? .keychain
    }

    private var applyDestinationCopy: String {
        switch applyDestination {
        case .keychain:
            return "This will replace the Claude Code session currently stored in the macOS Keychain."
        case .credentialsFile:
            return "This will write ~/.claude/.credentials.json. If that file is missing, it will be created; if it already exists, Apply updates the session inside it."
        }
    }

    /// The token applied on this Mac, when it is not the one this Apply writes.
    private var otherMachineToken: String? {
        guard let token = accountsViewModel.machineToken else { return nil }
        if account.isOAuthToken, token == account.accessToken { return nil }
        return token
    }

    /// Applying a JSON login while a token is applied: the token would keep winning.
    private var isTokenConflict: Bool {
        !account.isOAuthToken && otherMachineToken != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelBackHeader(
                title: isTokenConflict ? "Token Already Exists" : "Switch Account",
                onBack: onFinished
            )

            if isTokenConflict {
                Text("An OAuth token is applied on this Mac, and Claude Code always uses it before ~/.claude/.credentials.json. Override it with the \"\(account.label)\" JSON?")
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)

                MachineTokenBackupRow(accountsViewModel: accountsViewModel)

                Text("Delete Token & Apply removes \(ClaudeMachineTokenService.displayPath) first. \(applyDestinationCopy)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Switch to \"\(account.label)\"?")
                    .font(.body)

                Text(account.isOAuthToken ? tokenApplyCopy : applyDestinationCopy)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if account.isOAuthToken, otherMachineToken != nil {
                    MachineTokenBackupRow(accountsViewModel: accountsViewModel)
                }
            }

            if let applyError {
                Text(applyError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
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
                        Text(isTokenConflict ? "Delete Token & Apply" : "Apply")
                    }
                }
                .buttonStyle(.glass)
                .disabled(isApplying)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            accountsViewModel.reloadMachineToken()
        }
    }

    private var tokenApplyCopy: String {
        "This writes the token to \(ClaudeMachineTokenService.displayPath). Claude Code on this Mac (new terminals, the cmux Chief) uses it instead of ~/.claude/.credentials.json, which stays as it is. Restart open sessions to pick it up."
    }

    private func apply() {
        guard !isApplying else { return }
        isApplying = true
        applyError = nil
        let removingMachineToken = isTokenConflict

        Task {
            do {
                try await accountsViewModel.applyAccount(account, removingMachineToken: removingMachineToken)
                await MainActor.run {
                    onSuccess(account.id ?? account.label)
                    onFinished()
                }
            } catch {
                await MainActor.run {
                    applyError = error.localizedDescription
                    isApplying = false
                }
            }
        }
    }
}

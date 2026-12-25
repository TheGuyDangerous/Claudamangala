import SwiftUI

/// Preferences section for credentials file mode: shows whether the `claude` wrapper is
/// set up on this Mac, with Setup / Remove.
struct FileModePreferenceSection: View {
    @AppStorage(ApplyDestinationPreferences.destinationKey) private var applyDestinationRaw = ApplyDestination.keychain.rawValue

    @State private var status: ClaudeFileModeService.Status = ClaudeFileModeService.status()
    @State private var isWorking = false
    @State private var confirmingRemove = false
    @State private var message: String?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            Text("Claude Code login")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Credentials file mode")
                            .font(.body.weight(.medium))
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    trailingControl
                }

                if confirmingRemove {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Remove the wrapper? Claude Code goes back to the macOS Keychain, and Apply writes there again. ~/.claude/.credentials.json and the OAuth token stay.")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Spacer()
                            Button("Cancel") { confirmingRemove = false }
                                .buttonStyle(.plain)
                                .font(.caption)
                            Button("Remove") { remove() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }

                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
            }
        }
        .onAppear {
            status = ClaudeFileModeService.status()
        }
    }

    private var subtitle: String {
        switch status {
        case .applied:
            return "On. Claude Code on this Mac uses ~/.claude/.credentials.json (or the OAuth token, when one is applied) and never opens the Keychain, so no Keychain popups."
        case .notSetUp:
            return "Off. Claude Code keeps its login in the macOS Keychain. Setup adds a claude wrapper so it uses ~/.claude/.credentials.json instead, with no Keychain popups. Your Keychain login is copied there once; macOS may ask to allow that."
        case .blocked(let reason):
            return reason
        }
    }

    @ViewBuilder
    private var trailingControl: some View {
        if isWorking {
            ProgressView().controlSize(.small)
        } else {
            switch status {
            case .applied:
                VStack(alignment: .trailing, spacing: 6) {
                    Text("Applied ✓")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    if !confirmingRemove {
                        Button("Remove") {
                            message = nil
                            errorMessage = nil
                            confirmingRemove = true
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            case .notSetUp:
                Button("Setup") { setUp() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            case .blocked:
                EmptyView()
            }
        }
    }

    private func setUp() {
        isWorking = true
        message = nil
        errorMessage = nil

        Task { @MainActor in
            // After Setup, Claude Code stops reading the Keychain, so its login has to be in the file.
            let copyNote = await copyKeychainLoginToFile()
            do {
                try ClaudeFileModeService.install()
                applyDestinationRaw = ApplyDestination.credentialsFile.rawValue
                message = "\(copyNote) Restart open Claude Code sessions and the cmux Chief to use it."
            } catch {
                errorMessage = error.localizedDescription
            }
            status = ClaudeFileModeService.status()
            isWorking = false
        }
    }

    private func copyKeychainLoginToFile() async -> String {
        guard let keychain = try? await KeychainService.readCurrentClaudeCredentials() else {
            return "No Keychain login to copy, so ~/.claude/.credentials.json is used as it is."
        }
        if let file = try? ClaudeCredentialsFileService.readCredentials(), file.expiresAt >= keychain.expiresAt {
            return "~/.claude/.credentials.json already had the newer login."
        }
        do {
            try await ClaudeCredentialsFileService.writeCredentials(keychain)
            return "Copied your Keychain login to ~/.claude/.credentials.json."
        } catch {
            return "Couldn't copy the Keychain login (\(error.localizedDescription))."
        }
    }

    private func remove() {
        message = nil
        errorMessage = nil
        do {
            try ClaudeFileModeService.uninstall()
            applyDestinationRaw = ApplyDestination.keychain.rawValue
            message = "Removed. Restart open Claude Code sessions and the cmux Chief."
        } catch {
            errorMessage = error.localizedDescription
        }
        confirmingRemove = false
        status = ClaudeFileModeService.status()
    }
}

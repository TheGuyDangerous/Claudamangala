import AppKit
import SwiftUI

/// Copies the token applied on this Mac. Returns the feedback text for the button.
@MainActor
func copyMachineTokenToClipboard() -> String {
    guard let token = ClaudeMachineTokenService.readToken() else { return "Not found" }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(token, forType: .string)
    return "Copied ✓"
}

/// Main page line: what Claude Code on this Mac signs in with (the OAuth token, or
/// ~/.claude/.credentials.json when there is none), and a way to remove the token.
struct MachineTokenStatusRow: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if accountsViewModel.machineToken != nil {
                Image(systemName: "key.fill")
                    .foregroundStyle(.secondary)
                Text("Claude on this Mac: OAuth token")
                if let saved = accountsViewModel.machineTokenAccount {
                    Text("· \(saved.label)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("· not saved")
                        .foregroundStyle(.orange)
                        .help("This token isn't saved in Claudamangala. Add it with + → OAuth token to back it up.")
                }
                Spacer(minLength: 4)
                Button("Remove", action: onRemove)
                    .buttonStyle(.plain)
                    .help("Delete \(ClaudeMachineTokenService.displayPath); Claude goes back to ~/.claude/.credentials.json")
            } else {
                Image(systemName: "person.crop.circle")
                    .foregroundStyle(.secondary)
                Text("Claude on this Mac: credentials.json")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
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

/// Says whether the token on this Mac is backed up in Firebase, with a Copy Token button,
/// so it isn't lost when it gets deleted or replaced.
struct MachineTokenBackupRow: View {
    @Bindable var accountsViewModel: AccountsViewModel

    @State private var copyFeedback: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if let saved = accountsViewModel.machineTokenAccount {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("The token on this Mac is saved in Claudamangala as \"\(saved.label)\".")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("The token on this Mac isn't saved in Claudamangala. Copy it first, or you'll need a new one from `claude setup-token`.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(copyFeedback ?? "Copy Token") {
                let message = copyMachineTokenToClipboard()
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
}

/// Confirms deleting `~/.claude/oauth-token`.
struct RemoveMachineTokenPanel: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let onFinished: () -> Void

    @State private var removeError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelBackHeader(title: "Remove Token", onBack: onFinished)

            Text("Remove the OAuth token from this Mac?")
                .font(.body)

            Text("This deletes \(ClaudeMachineTokenService.displayPath). Claude Code goes back to ~/.claude/.credentials.json. Sessions already open keep the token until you restart them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            MachineTokenBackupRow(accountsViewModel: accountsViewModel)

            if let removeError {
                Text(removeError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { onFinished() }
                    .buttonStyle(.plain)
                Button("Remove Token") { remove() }
                    .themedButtonStyle()
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear {
            accountsViewModel.reloadMachineToken()
        }
    }

    private func remove() {
        do {
            try accountsViewModel.removeMachineToken()
            onFinished()
        } catch {
            removeError = error.localizedDescription
        }
    }
}

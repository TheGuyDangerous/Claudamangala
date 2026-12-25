import SwiftUI

struct MenuBarContentView: View {
    @Bindable var authViewModel: AuthViewModel
    @Bindable var accountsViewModel: AccountsViewModel
    @Bindable var updateViewModel: UpdateViewModel
    let localRefreshScheduler: LocalRefreshScheduler

    @AppStorage(ThemePreferences.themeKey) private var themeRaw = AppTheme.liquidGlass.rawValue

    var body: some View {
        VStack(spacing: 0) {
            if authViewModel.isRestoringSession {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Restoring session…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(width: 300)
            } else if authViewModel.isSignedIn {
                AccountListView(
                    accountsViewModel: accountsViewModel,
                    updateViewModel: updateViewModel,
                    localRefreshScheduler: localRefreshScheduler
                )
                    .padding(16)
                    .frame(width: 340)

                MinimalDivider()
                    .padding(.top, 2)

                MenuBarFooter(accountsViewModel: accountsViewModel) {
                    authViewModel.signOut()
                }
            } else {
                SignInView(authViewModel: authViewModel)
            }
        }
        .appThemeRoot(AppTheme(rawValue: themeRaw) ?? .liquidGlass)
        .onChange(of: authViewModel.isSignedIn) { _, signedIn in
            if signedIn, let session = authViewModel.session {
                accountsViewModel.startListening(session: session)
                accountsViewModel.menuDidOpen()
                localRefreshScheduler.start(accountsViewModel: accountsViewModel)
            } else {
                localRefreshScheduler.stop()
                accountsViewModel.stopListening()
            }
        }
        .onChange(of: authViewModel.isRestoringSession) { _, isRestoring in
            guard !isRestoring, authViewModel.isSignedIn, let session = authViewModel.session else { return }
            accountsViewModel.startListening(session: session)
            accountsViewModel.menuDidOpen()
            localRefreshScheduler.start(accountsViewModel: accountsViewModel)
        }
        .onMenuBarWindowLifecycle(
            onOpen: {
                guard authViewModel.isSignedIn, let session = authViewModel.session else { return }
                accountsViewModel.startListening(session: session)
                accountsViewModel.menuDidOpen()
            },
            onClose: {
                accountsViewModel.menuDidClose()
            }
        )
    }
}

/// The footer: Sign Out · Copy Key · Copy Token · Quit, all the same caption size.
struct MenuBarFooter: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let onSignOut: () -> Void

    @State private var copyKeyFeedback: String?
    @State private var copyTokenFeedback: String?

    var body: some View {
        HStack {
            Button {
                onSignOut()
            } label: {
                footerActionLabel("Sign Out", shortcut: "⌘S")
            }
            .buttonStyle(.plain)
            .keyboardShortcut("s", modifiers: .command)
            .help("Sign Out (⌘S)")

            Spacer()

            HStack(spacing: 14) {
                if accountsViewModel.codexEnabled {
                    // Two logins live on this Mac: ask which one to copy.
                    Menu {
                        Button("Claude · ~/.claude/.credentials.json") {
                            copyLocalCredentials()
                        }
                        Button("Codex · \(CodexAuthFileService.displayPath)") {
                            copyCodexLogin()
                        }
                    } label: {
                        Text(copyKeyFeedback ?? "Copy Key")
                            .font(.caption)
                    }
                    // .button + .plain draws the label like the plain buttons beside it
                    // (same font and color); .borderlessButton would use its own font.
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Copy this Mac's Claude or Codex login to the clipboard")
                } else {
                    Button {
                        copyLocalCredentials()
                    } label: {
                        Text(copyKeyFeedback ?? "Copy Key")
                    }
                    .buttonStyle(.plain)
                    .help("Copy the claudeAiOauth JSON from ~/.claude/.credentials.json to the clipboard")
                }

                Button {
                    copyMachineToken()
                } label: {
                    Text(copyTokenFeedback ?? "Copy Token")
                }
                .buttonStyle(.plain)
                .help("Copy the OAuth token applied on this Mac (\(ClaudeMachineTokenService.displayPath)) to the clipboard")
            }

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                footerActionLabel("Quit", shortcut: "⌘Q", shortcutFirst: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
            .help("Quit (⌘Q)")
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private func copyLocalCredentials() {
        let message: String
        do {
            let json = try ClaudeCredentialsFileService.claudeAiOauthClipboardJSON()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(json, forType: .string)
            message = "Copied ✓"
        } catch ClaudeCredentialsFileServiceError.fileNotFound {
            message = "Not found"
        } catch {
            message = "Failed"
        }

        copyKeyFeedback = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copyKeyFeedback == message {
                copyKeyFeedback = nil
            }
        }
    }

    private func copyCodexLogin() {
        let message = copyCodexMachineLoginToClipboard()
        copyKeyFeedback = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copyKeyFeedback == message {
                copyKeyFeedback = nil
            }
        }
    }

    private func copyMachineToken() {
        let message = copyMachineTokenToClipboard()
        copyTokenFeedback = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copyTokenFeedback == message {
                copyTokenFeedback = nil
            }
        }
    }

    private func footerActionLabel(_ title: String, shortcut: String, shortcutFirst: Bool = false) -> some View {
        HStack(spacing: 6) {
            if shortcutFirst {
                Text(shortcut)
                    .font(.caption.weight(.medium).monospaced())
                    .foregroundStyle(.tertiary)
                Text(title)
            } else {
                Text(title)
                Text(shortcut)
                    .font(.caption.weight(.medium).monospaced())
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

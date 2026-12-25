import SwiftUI

struct EditAccountSheet: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let account: ClaudeAccount
    let onFinished: () -> Void

    @State private var label: String
    @State private var jsonText: String
    @State private var tokenText: String
    @State private var codexJSONText: String
    @State private var isSaving = false
    @State private var saveError: String?

    init(
        accountsViewModel: AccountsViewModel,
        account: ClaudeAccount,
        onFinished: @escaping () -> Void
    ) {
        self.accountsViewModel = accountsViewModel
        self.account = account
        self.onFinished = onFinished
        _label = State(initialValue: account.label)
        _jsonText = State(
            initialValue: account.isOAuthToken ? "" : ((try? account.credentialsClipboardJSON()) ?? "")
        )
        _tokenText = State(initialValue: account.isOAuthToken ? account.accessToken : "")
        _codexJSONText = State(initialValue: account.codexAuthJson ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PanelBackHeader(title: "Edit Account", onBack: onFinished)

                TextField("Label", text: $label)
                    .textFieldStyle(.roundedBorder)

                if let accountId = account.id {
                    Text("Document id: \(accountId)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if account.isCodex {
                    codexEditor
                } else if account.isOAuthToken {
                    tokenEditor
                } else {
                    jsonEditor
                }

                if let saveError {
                    Text(saveError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Button("Cancel") { onFinished() }
                        .buttonStyle(.plain)
                    Button("Save") { save() }
                        .themedButtonStyle()
                        .disabled(!canSave)
                }
            }
            .padding(16)
        }
        .frame(width: 340)
        .frame(minHeight: 360, maxHeight: 460)
    }

    @ViewBuilder
    private var codexEditor: some View {
        Text("Codex login JSON")
            .font(.subheadline.weight(.semibold))

        CodexJSONField(
            accountsViewModel: accountsViewModel,
            jsonText: $codexJSONText,
            editingAccountId: account.id,
            caption: "Edit the saved auth.json or paste a fresh one from \(CodexAuthFileService.displayPath).",
            editorHeight: 160 ... 220
        )

        HStack(spacing: 8) {
            Button("Reset to saved") {
                saveError = nil
                codexJSONText = account.codexAuthJson ?? ""
            }
            .buttonStyle(.plain)
            .font(.caption)

            Button("Read current login") {
                saveError = nil
                switch CodexMachineLogin.current() {
                case .login(let auth): codexJSONText = auth.rawJSON
                case .none: saveError = "No login in \(CodexAuthFileService.displayPath)."
                case .unreadable(let message): saveError = message
                }
            }
            .buttonStyle(.plain)
            .font(.caption)
        }
    }

    @ViewBuilder
    private var tokenEditor: some View {
        Text("OAuth token")
            .font(.subheadline.weight(.semibold))

        OAuthTokenField(tokenText: $tokenText)

        Button("Reset to saved") {
            saveError = nil
            tokenText = account.accessToken
        }
        .buttonStyle(.plain)
        .font(.caption)
    }

    @ViewBuilder
    private var jsonEditor: some View {
        Text("Credentials JSON")
            .font(.subheadline.weight(.semibold))

        Text("Edit the saved OAuth tokens or paste a fresh export from Claude Code.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        TextEditor(text: $jsonText)
            .font(.system(.caption, design: .monospaced))
            .frame(minHeight: 160, maxHeight: 220)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
            )

        HStack(spacing: 8) {
            Button("Reset to saved") {
                resetJSONToSaved()
            }
            .buttonStyle(.plain)
            .font(.caption)

            Button("Read current session") {
                loadKeychainCredentials()
            }
            .buttonStyle(.plain)
            .font(.caption)
        }

        if parsedCredentials == nil, !jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("JSON must include accessToken, refreshToken, expiresAt, and scopes.")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private var parsedCredentials: ClaudeOAuthCredentials? {
        try? ClaudeOAuthCredentials.parse(importedJSON: jsonText)
    }

    private var canSave: Bool {
        guard !isSaving else { return false }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty else { return false }
        if account.isCodex {
            return (try? CodexAuth.parse(codexJSONText)) != nil
        }
        if account.isOAuthToken {
            return (try? OAuthTokenInput.normalize(tokenText)) != nil
        }
        return parsedCredentials != nil
    }

    private func resetJSONToSaved() {
        saveError = nil
        jsonText = (try? account.credentialsClipboardJSON()) ?? ""
    }

    private func loadKeychainCredentials() {
        saveError = nil
        Task {
            do {
                let credentials = try await KeychainService.readCurrentClaudeCredentials()
                let wrapper: [String: Any] = [
                    "claudeAiOauth": [
                        "accessToken": credentials.accessToken,
                        "refreshToken": credentials.refreshToken,
                        "expiresAt": credentials.expiresAt,
                        "scopes": credentials.scopes,
                    ],
                ]
                let data = try JSONSerialization.data(
                    withJSONObject: wrapper,
                    options: [.prettyPrinted, .sortedKeys]
                )
                guard let text = String(data: data, encoding: .utf8) else { return }
                await MainActor.run {
                    jsonText = text
                }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                }
            }
        }
    }

    private func save() {
        guard let accountId = account.id else {
            saveError = "This account has no document id."
            return
        }
        guard !isSaving else { return }

        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLabel.isEmpty else { return }

        if account.isCodex {
            saveCodex(accountId: accountId, label: trimmedLabel)
            return
        }

        if account.isOAuthToken {
            saveToken(accountId: accountId, label: trimmedLabel)
            return
        }

        let credentials: ClaudeOAuthCredentials
        do {
            credentials = try ClaudeOAuthCredentials.parse(importedJSON: jsonText)
        } catch {
            saveError = error.localizedDescription
            return
        }

        isSaving = true
        saveError = nil

        Task {
            do {
                try await accountsViewModel.updateAccount(
                    accountId: accountId,
                    label: trimmedLabel,
                    credentials: credentials
                )
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }

    private func saveCodex(accountId: String, label: String) {
        let auth: CodexAuth
        do {
            auth = try CodexAuth.parse(codexJSONText)
        } catch {
            saveError = error.localizedDescription
            return
        }

        isSaving = true
        saveError = nil

        Task {
            do {
                if auth.rawJSON == account.codexAuthJson?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    // Only the label changed: leave the login and its refresh history alone.
                    try await accountsViewModel.updateAccountLabel(accountId: accountId, label: label)
                } else {
                    try await accountsViewModel.updateCodexAccount(accountId: accountId, label: label, auth: auth)
                }
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }

    private func saveToken(accountId: String, label: String) {
        let token: String
        do {
            token = try OAuthTokenInput.normalize(tokenText)
        } catch {
            saveError = error.localizedDescription
            return
        }

        isSaving = true
        saveError = nil

        Task {
            do {
                try await accountsViewModel.updateTokenAccount(
                    accountId: accountId,
                    label: label,
                    token: token
                )
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }
}

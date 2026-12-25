import SwiftUI

private enum CredentialSource: String, CaseIterable, Identifiable {
    // Short labels: three segments must fit the 308pt-wide panel.
    case keychain = "Session"
    case json = "JSON"
    case oauthToken = "OAuth Token"

    var id: String { rawValue }
}

private enum CodexCredentialSource: String, CaseIterable, Identifiable {
    // Same names as Claude's sources: Session reads this Mac's login, JSON takes a paste.
    case session = "Session"
    case json = "JSON"

    var id: String { rawValue }
}

private enum KeychainLoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

struct AddAccountSheet: View {
    @Bindable var accountsViewModel: AccountsViewModel
    let onFinished: () -> Void

    @State private var provider: AccountProvider = .claude
    @State private var source: CredentialSource = .keychain
    @State private var label = ""
    @State private var jsonText = ""
    @State private var codexJSONText = ""
    @State private var codexSource: CodexCredentialSource = .session
    @State private var codexSessionAuth: CodexAuth?
    @State private var codexSessionState: KeychainLoadState = .idle
    @State private var tokenText = ""
    @State private var keychainCredentials: ClaudeOAuthCredentials?
    @State private var keychainLoadState: KeychainLoadState = .idle
    @State private var isSaving = false
    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelBackHeader(title: "Add Account", onBack: onFinished)

            if accountsViewModel.codexEnabled {
                Picker("Account type", selection: $provider) {
                    ForEach(AccountProvider.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            if isAddingCodex {
                FillSegmentedPicker(
                    selection: $codexSource,
                    options: CodexCredentialSource.allCases.map { (value: $0, title: $0.rawValue) }
                )
                .frame(maxWidth: .infinity)

                codexSourceSection
            } else {
                FillSegmentedPicker(
                    selection: $source,
                    options: CredentialSource.allCases.map { (value: $0, title: $0.rawValue) }
                )
                .frame(maxWidth: .infinity)

                credentialSourceSection
            }

            TextField("Label (e.g. Personal Account)", text: $label)
                .textFieldStyle(.roundedBorder)

            if !label.isEmpty {
                let slug = AccountDocumentId.slug(from: label)
                if !slug.isEmpty {
                    Text("Document id: \(slug)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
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
                Button("Add") { addAccount() }
                    .themedButtonStyle()
                    .disabled(!canAdd)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onChange(of: source) { _, newSource in
            if newSource != .keychain {
                keychainLoadState = .idle
                keychainCredentials = nil
            }
        }
    }

    @ViewBuilder
    private var codexSourceSection: some View {
        switch codexSource {
        case .session:
            switch codexSessionState {
            case .idle, .loading:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reads the ChatGPT app and Codex CLI login from \(CodexAuthFileService.displayPath) once.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Read current login") {
                        loadCodexSession()
                    }
                    .themedButtonStyle()
                }
            case .loaded:
                if let codexSessionAuth {
                    CodexLoginSummary(auth: codexSessionAuth)
                    CodexDuplicateWarning(accountsViewModel: accountsViewModel, auth: codexSessionAuth)
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try again") {
                        loadCodexSession()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                }
            }
        case .json:
            CodexJSONField(accountsViewModel: accountsViewModel, jsonText: $codexJSONText)
        }
    }

    /// The login the Add button saves: the one read from this Mac, or the pasted one.
    private var codexAuthToAdd: CodexAuth? {
        switch codexSource {
        case .session: return codexSessionState == .loaded ? codexSessionAuth : nil
        case .json: return try? CodexAuth.parse(codexJSONText)
        }
    }

    private func loadCodexSession() {
        saveError = nil
        switch CodexMachineLogin.current() {
        case .login(let auth):
            codexSessionAuth = auth
            codexSessionState = .loaded
        case .none:
            codexSessionAuth = nil
            codexSessionState = .failed("No login in \(CodexAuthFileService.displayPath). Sign in to the ChatGPT app or run `codex login` first.")
        case .unreadable(let message):
            codexSessionAuth = nil
            codexSessionState = .failed(message)
        }
    }

    @ViewBuilder
    private var credentialSourceSection: some View {
        switch source {
        case .keychain:
            switch keychainLoadState {
            case .idle:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reads the active Claude Code session from Keychain once.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Read current session") {
                        loadKeychainCredentials()
                    }
                    .themedButtonStyle()
                }
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Reading Keychain…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .loaded:
                if let credentials = keychainCredentials {
                    Text("Found current session, expires \(expiresDescription(credentials.expiresAt)).")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                    Button("Try again") {
                        loadKeychainCredentials()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                }
            }
        case .json:
            Text("Paste `~/.claude/.credentials.json` or the claudeAiOauth block.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $jsonText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 120, maxHeight: 160)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                )
        case .oauthToken:
            OAuthTokenField(tokenText: $tokenText)
        }
    }

    private var isAddingCodex: Bool {
        accountsViewModel.codexEnabled && provider == .codex
    }

    private var canAdd: Bool {
        guard !label.isEmpty, !isSaving, !AccountDocumentId.slug(from: label).isEmpty else {
            return false
        }
        if isAddingCodex {
            return codexAuthToAdd != nil
        }
        switch source {
        case .keychain:
            return keychainLoadState == .loaded && keychainCredentials != nil
        case .json:
            return parsedJSONCredentials != nil
        case .oauthToken:
            return (try? OAuthTokenInput.normalize(tokenText)) != nil
        }
    }

    private var parsedJSONCredentials: ClaudeOAuthCredentials? {
        try? ClaudeOAuthCredentials.parse(importedJSON: jsonText)
    }

    private func resolvedCredentials() throws -> ClaudeOAuthCredentials {
        switch source {
        case .keychain:
            guard let keychainCredentials else {
                throw KeychainServiceError.itemNotFound
            }
            return keychainCredentials
        case .json:
            return try ClaudeOAuthCredentials.parse(importedJSON: jsonText)
        case .oauthToken:
            // Token accounts are saved by addTokenAccount, not as credentials.
            throw OAuthTokenInputError.invalid
        }
    }

    private func loadKeychainCredentials() {
        guard keychainLoadState != .loading else { return }
        keychainLoadState = .loading
        saveError = nil

        Task {
            do {
                let credentials = try await KeychainService.readCurrentClaudeCredentials()
                await MainActor.run {
                    keychainCredentials = credentials
                    keychainLoadState = .loaded
                }
            } catch {
                await MainActor.run {
                    keychainCredentials = nil
                    keychainLoadState = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func addAccount() {
        guard !isSaving else { return }

        isSaving = true
        saveError = nil

        if isAddingCodex {
            addCodexAccount()
            return
        }

        if source == .oauthToken {
            addTokenAccount()
            return
        }

        let credentials: ClaudeOAuthCredentials
        do {
            credentials = try resolvedCredentials()
        } catch {
            saveError = error.localizedDescription
            isSaving = false
            return
        }

        Task {
            do {
                try await accountsViewModel.addAccount(label: label, credentials: credentials)
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }

    private func addCodexAccount() {
        guard let auth = codexAuthToAdd else {
            saveError = CodexAuthError.missingTokens.localizedDescription
            isSaving = false
            return
        }

        Task {
            do {
                try await accountsViewModel.addCodexAccount(label: label, auth: auth)
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }

    private func addTokenAccount() {
        let token: String
        do {
            token = try OAuthTokenInput.normalize(tokenText)
        } catch {
            saveError = error.localizedDescription
            isSaving = false
            return
        }

        Task {
            do {
                try await accountsViewModel.addTokenAccount(label: label, token: token)
                await MainActor.run { onFinished() }
            } catch {
                await MainActor.run {
                    saveError = error.localizedDescription
                    isSaving = false
                }
            }
        }
    }

    private func expiresDescription(_ expiresAt: Double) -> String {
        let remainingMs = expiresAt - Date().timeIntervalSince1970 * 1000
        if remainingMs <= 0 { return "already (expired)" }
        let minutes = Int(remainingMs / 60_000)
        if minutes < 60 { return "in \(minutes)m" }
        return "in \(minutes / 60)h \(minutes % 60)m"
    }
}

/// Paste box for a long-lived OAuth token, shared by the Add and Edit panels.
struct OAuthTokenField: View {
    @Binding var tokenText: String

    @State private var machineToken: String?

    private var trimmed: String {
        tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationMessage: String? {
        guard !trimmed.isEmpty else { return nil }
        do {
            _ = try OAuthTokenInput.normalize(tokenText)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Paste the token from `claude setup-token` (sk-ant-oat…). It's backed up in Firebase and never refreshed.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("sk-ant-oat01-…", text: $tokenText, axis: .vertical)
                .font(.system(.caption, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .lineLimit(2 ... 4)

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let machineToken, machineToken != trimmed {
                Button("Use the token applied on this Mac") {
                    tokenText = machineToken
                }
                .buttonStyle(.plain)
                .font(.caption)
            }
        }
        .onAppear {
            machineToken = ClaudeMachineTokenService.readToken()
        }
    }
}

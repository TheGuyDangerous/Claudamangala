import Foundation
import Observation

@MainActor
@Observable
final class AccountsViewModel {
    var accounts: [ClaudeAccount] = []
    var lastActionError: String?
    var permissionDenied = false
    var isLoadingAccounts = false

    var canUseCloudRefresh = false

    private var firestore: FirestoreRESTService?
    private var pipeline: PipelineTriggerService?
    var refreshingAccountIds: Set<String> = []
    var refreshingUsageAccountIds: Set<String> = []
    var usageByAccountId: [String: ClaudeAccountUsage] = [:]

    private var usageRefreshTask: Task<Void, Never>?
    private var menuFetchTask: Task<Void, Never>?
    private var menuIsOpen = false
    private(set) var menuDismissToken = 0
    var menuBarPinnedAccountId: String? = UsagePreferences.menuBarPinnedAccountId

    /// The token in `~/.claude/oauth-token`, which this Mac's Claude Code uses
    /// ahead of `~/.claude/.credentials.json`. Nil when there is no token.
    private(set) var machineToken: String? = ClaudeMachineTokenService.readToken()

    /// The saved token account whose token is applied on this Mac, if any.
    var machineTokenAccount: ClaudeAccount? {
        guard let machineToken else { return nil }
        return accounts.first { $0.isOAuthToken && $0.accessToken == machineToken }
    }

    func reloadMachineToken() {
        machineToken = ClaudeMachineTokenService.readToken()
    }

    // MARK: - Codex

    /// Preferences → Codex accounts. Off: Codex accounts are hidden and nothing touches ~/.codex.
    private(set) var codexEnabled = CodexPreferences.enabled

    /// What `~/.codex/auth.json` holds on this Mac.
    private(set) var codexMachine: CodexMachineLogin = .none

    private var codexSyncTask: Task<Void, Never>?
    private var codexAutoRefreshTask: Task<Void, Never>?
    private var isSyncingCodex = false
    /// How often the applied Codex login is compared with Firebase while the app runs.
    private static let codexSyncInterval: Duration = .seconds(10 * 60)

    var claudeAccounts: [ClaudeAccount] {
        accounts.filter { !$0.isCodex }
    }

    var codexAccounts: [ClaudeAccount] {
        codexEnabled ? accounts.filter(\.isCodex) : []
    }

    /// The saved account whose login is in this Mac's `~/.codex/auth.json`, if any.
    var codexMachineAccount: ClaudeAccount? {
        guard let local = codexMachine.auth else { return nil }
        return codexAccount(holding: local)
    }

    private func codexAccount(holding auth: CodexAuth) -> ClaudeAccount? {
        let matches = accounts.filter { $0.holdsCodexLogin(auth) }
        // Same refresh token first (an exact copy), then the most recently refreshed.
        return matches.first { $0.refreshToken == auth.refreshToken }
            ?? matches.max { ($0.codexAuth?.lastRefresh ?? .distantPast) < ($1.codexAuth?.lastRefresh ?? .distantPast) }
    }

    func setCodexEnabled(_ enabled: Bool) {
        codexEnabled = enabled
        CodexPreferences.enabled = enabled
        if enabled {
            reloadCodexMachine()
            startCodexSync()
            startCodexAutoRefresh()
        } else {
            stopCodexSync()
            stopCodexAutoRefresh()
        }
    }

    func reloadCodexMachine() {
        codexMachine = codexEnabled ? CodexMachineLogin.current() : .none
    }

    func addCodexAccount(label: String, auth: CodexAuth) async throws {
        guard let firestore else { return }
        let docId = try await uniqueDocumentId(forLabel: label)
        try await firestore.createCodexAccount(docId: docId, label: label, auth: auth)
        await refreshAccounts()
    }

    func updateCodexAccount(accountId: String, label: String, auth: CodexAuth) async throws {
        guard let firestore else { return }
        try await firestore.updateCodexAccount(accountId: accountId, label: label, auth: auth)
        usageByAccountId.removeValue(forKey: accountId)
        await refreshAccounts()
        await syncCodexMachineLogin()
    }

    /// Writes the account's login to `~/.codex/auth.json`. If this Mac already holds a newer
    /// copy of the same login (the ChatGPT app refreshed it), that copy is saved to Firebase
    /// instead of being overwritten, so its fresh refresh token isn't thrown away.
    func applyCodexAccount(_ account: ClaudeAccount) async throws {
        guard var saved = account.codexAuth else { throw CodexAuthError.missingTokens }
        if let id = account.id, let firestore, let fresh = try? await firestore.fetchAccount(id: id), let auth = fresh.codexAuth {
            saved = auth
        }

        reloadCodexMachine()
        if let local = codexMachine.auth, local.isSameLogin(as: saved), local.refreshToken != saved.refreshToken,
           (local.lastRefresh ?? .distantPast) > (saved.lastRefresh ?? .distantPast)
        {
            if let id = account.id {
                try await firestore?.updateCodexLoginRefreshed(accountId: id, auth: local, source: .mac)
                await refreshAccounts()
            }
            return
        }

        try CodexAuthFileService.write(saved)
        reloadCodexMachine()
    }

    /// Keeps the login on this Mac and its saved copy in step. Codex refresh tokens work
    /// once, so whichever copy was refreshed last is the only one that still works:
    /// - Firebase newer (the pipeline refreshed it): write it to `~/.codex/auth.json`.
    /// - This Mac newer (the ChatGPT app / Codex CLI refreshed it): save it to Firebase.
    /// Only ever touches the file when it already holds the same sign-in.
    func syncCodexMachineLogin(refetch: Bool = false) async {
        guard codexEnabled, let firestore, !isSyncingCodex else { return }
        isSyncingCodex = true
        defer { isSyncingCodex = false }

        reloadCodexMachine()
        guard let local = codexMachine.auth else { return }
        if accounts.isEmpty { await refreshAccounts() }
        guard var account = codexAccount(holding: local), let id = account.id else { return }
        if refetch, let fresh = try? await firestore.fetchAccount(id: id) { account = fresh }
        guard let saved = account.codexAuth, saved.refreshToken != local.refreshToken else { return }

        let localIsNewer = (local.lastRefresh ?? .distantPast) > (saved.lastRefresh ?? .distantPast)
        do {
            if localIsNewer {
                try await firestore.updateCodexLoginRefreshed(accountId: id, auth: local, source: .mac)
                await refreshAccounts()
            } else {
                try CodexAuthFileService.write(saved)
                reloadCodexMachine()
            }
        } catch {
            lastActionError = error.localizedDescription
        }
    }

    private func startCodexSync() {
        guard codexEnabled, firestore != nil, codexSyncTask == nil else { return }
        codexSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncCodexMachineLogin(refetch: true)
                try? await Task.sleep(for: Self.codexSyncInterval)
            }
        }
    }

    private func stopCodexSync() {
        codexSyncTask?.cancel()
        codexSyncTask = nil
    }

    /// Deletes `~/.claude/oauth-token`: this Mac goes back to `~/.claude/.credentials.json`.
    func removeMachineToken() throws {
        try ClaudeMachineTokenService.removeToken()
        reloadMachineToken()
    }

    var menuBarUsageCaption: String? {
        guard
            let pinnedId = menuBarPinnedAccountId,
            let account = accounts.first(where: { $0.id == pinnedId })
        else {
            return nil
        }
        let limits = usage(for: account)
        return "5h \(limits.fiveHourDisplay)  W \(limits.weeklyDisplay)"
    }

    func isPinnedToMenuBar(accountId: String?) -> Bool {
        guard let accountId else { return false }
        return menuBarPinnedAccountId == accountId
    }

    func toggleMenuBarLimits(accountId: String?) {
        guard let accountId else { return }
        if menuBarPinnedAccountId == accountId {
            menuBarPinnedAccountId = nil
        } else {
            menuBarPinnedAccountId = accountId
        }
        UsagePreferences.menuBarPinnedAccountId = menuBarPinnedAccountId
    }

    func startListening(session: FirebaseSession) {
        firestore = FirestoreRESTService(session: session, ownerUid: session.userId)
        pipeline = PipelineTriggerService(session: session, firestore: firestore!, ownerUid: session.userId)
        Task {
            try? await firestore?.ensureUserProfile(email: session.email)
            await refreshCloudRefreshAccess()
        }
        if menuIsOpen {
            scheduleMenuFetch()
        }
        startCodexSync()
        startCodexAutoRefresh()
    }

    func stopListening() {
        stopCodexSync()
        stopCodexAutoRefresh()
        menuFetchTask?.cancel()
        menuFetchTask = nil
        usageRefreshTask?.cancel()
        usageRefreshTask = nil
        canUseCloudRefresh = false
        firestore = nil
        pipeline = nil
        refreshingAccountIds = []
        refreshingUsageAccountIds = []
        accounts = []
        usageByAccountId = [:]
        permissionDenied = false
        lastActionError = nil
        isLoadingAccounts = false
        menuIsOpen = false
    }

    func refreshAccounts() async {
        guard let firestore else { return }
        isLoadingAccounts = true
        defer { isLoadingAccounts = false }

        do {
            let fetched = try await firestore.fetchAccounts()
            accounts = fetched.accounts
            permissionDenied = false
            if fetched.accounts.isEmpty, fetched.skippedDocumentCount > 0 {
                lastActionError = "Found Firebase accounts but could not read them — check document fields."
            } else {
                lastActionError = nil
            }
            if menuIsOpen {
                hydrateUsageFromAccounts()
            }
        } catch let error as FirestoreRESTError {
            if case .permissionDenied = error {
                permissionDenied = true
                lastActionError = nil
            } else {
                lastActionError = error.errorDescription
            }
        } catch {
            lastActionError = error.localizedDescription
        }
    }

    func rename(accountId: String, newLabel: String) async {
        guard let firestore else { return }
        do {
            try await firestore.updateLabel(accountId: accountId, newLabel: newLabel)
            await refreshAccounts()
        } catch {
            lastActionError = error.localizedDescription
        }
    }

    func updateAccountLabel(accountId: String, label: String) async throws {
        guard let firestore else { return }
        try await firestore.updateLabel(accountId: accountId, newLabel: label)
        await refreshAccounts()
    }

    func updateAccount(
        accountId: String,
        label: String,
        credentials: ClaudeOAuthCredentials
    ) async throws {
        guard let firestore else { return }
        try await firestore.updateAccount(accountId: accountId, label: label, credentials: credentials)
        usageByAccountId.removeValue(forKey: accountId)
        await refreshAccounts()
    }

    func deleteAccount(accountId: String) async throws {
        guard let firestore else { return }
        try await firestore.deleteAccount(accountId: accountId)
        usageByAccountId.removeValue(forKey: accountId)
        refreshingAccountIds.remove(accountId)
        refreshingUsageAccountIds.remove(accountId)
        if menuBarPinnedAccountId == accountId {
            toggleMenuBarLimits(accountId: accountId)
        }
        await refreshAccounts()
    }

    func addAccount(label: String, credentials: ClaudeOAuthCredentials) async throws {
        guard let firestore else { return }

        let docId = try await uniqueDocumentId(forLabel: label)
        try await firestore.createAccount(docId: docId, label: label, credentials: credentials)
        await refreshAccounts()
    }

    /// Saves a long-lived OAuth token as its own account. It is stored inactive and
    /// marked `oauthToken`, so neither the refresh pipeline nor local refresh touch it.
    func addTokenAccount(label: String, token: String) async throws {
        guard let firestore else { return }

        let docId = try await uniqueDocumentId(forLabel: label)
        try await firestore.createAccount(
            docId: docId,
            label: label,
            credentials: Self.tokenCredentials(token),
            kind: .oauthToken
        )
        await refreshAccounts()
    }

    func updateTokenAccount(accountId: String, label: String, token: String) async throws {
        guard let firestore else { return }
        try await firestore.updateAccount(
            accountId: accountId,
            label: label,
            credentials: Self.tokenCredentials(token),
            kind: .oauthToken
        )
        usageByAccountId.removeValue(forKey: accountId)
        await refreshAccounts()
    }

    private static func tokenCredentials(_ token: String) -> ClaudeOAuthCredentials {
        ClaudeOAuthCredentials(
            accessToken: token,
            refreshToken: "",
            expiresAt: 0,
            scopes: ["user:inference"],
            refreshTokenExpiresAt: nil,
            subscriptionType: nil,
            rateLimitTier: nil
        )
    }

    private func uniqueDocumentId(forLabel label: String) async throws -> String {
        guard let firestore else { return "account" }

        let base = AccountDocumentId.slug(from: label)
        guard !base.isEmpty else { throw AddAccountError.invalidLabel }

        var candidate = base
        var suffix = 2
        while try await firestore.documentExists(id: candidate) {
            candidate = "\(base)-\(suffix)"
            suffix += 1
        }
        return candidate
    }

    func triggerRefresh(accountId: String?) async throws {
        let account = accounts.first(where: { $0.id == accountId })
        // Token accounts have nothing to refresh.
        if account?.isOAuthToken == true { return }
        if account?.isCodex == true {
            // First save a newer copy from this Mac's ChatGPT app, if it refreshed: a Codex
            // refresh token works once, so the refresh must start from the newest one.
            await syncCodexMachineLogin(refetch: true)
            switch RefreshPreferences.codexRefreshMode(canUseCloudRefresh: canUseCloudRefresh) {
            case .cloud:
                try await triggerPipelineRefresh(accountId: accountId)
            case .local:
                try await triggerLocalRefresh(accountId: accountId)
            }
            await syncCodexMachineLogin()
            return
        }
        switch RefreshPreferences.oauthRefreshMode(canUseCloudRefresh: canUseCloudRefresh) {
        case .cloud:
            try await triggerPipelineRefresh(accountId: accountId)
        case .local:
            try await triggerLocalRefresh(accountId: accountId)
        }
    }

    func triggerPipelineRefresh(accountId: String?) async throws {
        guard let accountId else { throw PipelineTriggerError.invalidAccount }
        guard let pipeline else { return }

        refreshingAccountIds.insert(accountId)
        defer { refreshingAccountIds.remove(accountId) }

        try await pipeline.triggerRefresh(accountId: accountId)
        await refreshAccounts()
    }

    func triggerLocalRefresh(accountId: String?) async throws {
        guard let accountId else { throw PipelineTriggerError.invalidAccount }
        guard let firestore else { return }

        refreshingAccountIds.insert(accountId)
        defer { refreshingAccountIds.remove(accountId) }

        let account = try await firestore.fetchAccount(id: accountId)
        guard !account.isOAuthToken else { return }
        if account.isCodex {
            try await refreshCodexLocally(account, accountId: accountId, firestore: firestore)
            return
        }
        let oauthConfig = try await OAuthConfigLoader.load(firestore: firestore)

        do {
            let result = try await ClaudeOAuthRefreshService.refresh(
                refreshToken: account.refreshToken,
                config: oauthConfig
            )
            try await firestore.updateOAuthRefreshSuccess(
                accountId: accountId,
                accessToken: result.accessToken,
                refreshToken: result.refreshToken,
                expiresAt: result.expiresAt
            )
            await refreshAccounts()
        } catch {
            let failures = account.consecutiveFailures + 1
            let message = error.localizedDescription
            try? await firestore.updateOAuthRefreshFailure(
                accountId: accountId,
                error: message,
                consecutiveFailures: failures
            )
            await refreshAccounts()
            throw error
        }
    }

    /// Refreshes a Codex login on this Mac under the same lease the pipeline takes.
    private func refreshCodexLocally(_ account: ClaudeAccount, accountId: String, firestore: FirestoreRESTService) async throws {
        guard let leased = try await firestore.takeCodexRefreshLease(accountId: accountId) else {
            throw CodexRefreshError.busy
        }
        guard let saved = leased.codexAuth else { throw CodexAuthError.missingTokens }
        do {
            let refreshed = try await CodexOAuthRefreshService.refresh(saved)
            try await firestore.updateCodexLoginRefreshed(accountId: accountId, auth: refreshed, source: .local)
            await refreshAccounts()
        } catch {
            try? await firestore.updateCodexRefreshFailure(
                accountId: accountId,
                error: error.localizedDescription,
                consecutiveFailures: leased.consecutiveFailures + 1
            )
            await refreshAccounts()
            throw error
        }
    }

    /// Preferences → Codex → Automatic local refresh. Checks every hour; refreshes only the
    /// logins that are due (a week after their last refresh), and retries a failure after a day.
    func refreshDueCodexAccountsLocally() async {
        guard codexEnabled, CodexPreferences.autoLocalRefresh, let firestore else { return }
        if accounts.isEmpty { await refreshAccounts() }
        await syncCodexMachineLogin(refetch: true)

        for listed in codexAccounts {
            if Task.isCancelled { return }
            guard let id = listed.id, !refreshingAccountIds.contains(id) else { continue }
            guard let account = try? await firestore.fetchAccount(id: id), let auth = account.codexAuth else { continue }
            guard auth.isRefreshDue() else { continue }
            if account.lastRefreshStatus == "failed",
               let lastAttempt = account.lastAttemptAt, Date().timeIntervalSince(lastAttempt) < 86_400 { continue }
            try? await triggerLocalRefresh(accountId: id)
        }
        await syncCodexMachineLogin()
    }

    func setCodexAutoLocalRefresh(_ enabled: Bool) {
        CodexPreferences.autoLocalRefresh = enabled
        if enabled { startCodexAutoRefresh() } else { stopCodexAutoRefresh() }
    }

    private func startCodexAutoRefresh() {
        guard codexEnabled, CodexPreferences.autoLocalRefresh, firestore != nil, codexAutoRefreshTask == nil else { return }
        codexAutoRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshDueCodexAccountsLocally()
                try? await Task.sleep(for: .seconds(3_600))
            }
        }
    }

    private func stopCodexAutoRefresh() {
        codexAutoRefreshTask?.cancel()
        codexAutoRefreshTask = nil
    }

    func refreshAllAccountsLocally() async {
        guard firestore != nil else { return }

        if accounts.isEmpty {
            await refreshAccounts()
        }

        // Codex logins are refreshed weekly by the pipeline, never on this hourly schedule:
        // two refreshers would spend the same single-use refresh token.
        for account in accounts where !account.isOAuthToken && !account.isCodex {
            if Task.isCancelled { return }
            guard let accountId = account.id else { continue }
            guard !refreshingAccountIds.contains(accountId) else { continue }

            do {
                try await triggerLocalRefresh(accountId: accountId)
            } catch {
                continue
            }
        }
    }

    func isRefreshing(accountId: String?) -> Bool {
        guard let accountId else { return false }
        return refreshingAccountIds.contains(accountId)
    }

    /// Applies an account to this Mac.
    ///
    /// A token account writes `~/.claude/oauth-token` and leaves `~/.claude/.credentials.json` alone.
    /// A credentials account writes its login (Keychain or the credentials file); if a token is applied, it would keep
    /// winning, so the caller must pass `removingMachineToken: true` (after asking).
    func applyAccount(_ account: ClaudeAccount, removingMachineToken: Bool = false) async throws {
        if account.isOAuthToken {
            try ClaudeMachineTokenService.writeToken(account.accessToken)
            reloadMachineToken()
            ActiveAccountPreferences.lastAppliedClaudeAccountId = account.id
            return
        }

        reloadMachineToken()
        if machineToken != nil, !removingMachineToken {
            throw ApplyAccountError.machineTokenPresent
        }

        let credentials = ClaudeOAuthCredentials(
            accessToken: account.accessToken,
            refreshToken: account.refreshToken,
            expiresAt: account.expiresAt,
            scopes: account.scopes,
            refreshTokenExpiresAt: nil,
            subscriptionType: nil,
            rateLimitTier: nil
        )
        switch ApplyDestinationPreferences.destination {
        case .keychain:
            try await KeychainService.writeCredentials(credentials)
        case .credentialsFile:
            try await ClaudeCredentialsFileService.writeCredentials(credentials)
        }

        ActiveAccountPreferences.lastAppliedClaudeAccountId = account.id
        reloadClaudeCredentialsOnMac()

        // Only after the login is written, so a failed write never leaves this Mac with neither.
        if removingMachineToken {
            try removeMachineToken()
        }
    }

    // MARK: - Active on this Mac

    /// `~/.claude/.credentials.json`'s login, when Apply writes there (read without Keychain popups).
    private(set) var claudeCredentialsOnMac: ClaudeOAuthCredentials?

    func reloadClaudeCredentialsOnMac() {
        guard ApplyDestinationPreferences.destination == .credentialsFile else {
            claudeCredentialsOnMac = nil
            return
        }
        claudeCredentialsOnMac = try? ClaudeCredentialsFileService.readCredentials()
    }

    /// The Claude account Claude Code on this Mac signs in with: the applied OAuth token if
    /// there is one (it wins), else the login in the credentials file, else the last applied.
    var activeClaudeAccountId: String? {
        if machineToken != nil { return machineTokenAccount?.id }
        let credentialAccounts = claudeAccounts.filter { !$0.isOAuthToken }
        if let creds = claudeCredentialsOnMac,
           let match = credentialAccounts.first(where: { $0.refreshToken == creds.refreshToken || $0.accessToken == creds.accessToken })
        {
            return match.id
        }
        // Tokens rotate on refresh, so the saved copy and this Mac's drift apart.
        let last = ActiveAccountPreferences.lastAppliedClaudeAccountId
        return credentialAccounts.first { $0.id == last }?.id
    }

    /// Whether this account is the one this Mac uses (its row shows a badge).
    func isActiveOnThisMac(_ account: ClaudeAccount) -> Bool {
        guard let id = account.id else { return false }
        if account.isCodex { return codexMachineAccount?.id == id }
        return activeClaudeAccountId == id
    }

    private static func fetchUsage(for account: ClaudeAccount) async throws -> ClaudeAccountUsage {
        if account.isCodex {
            return try await CodexUsageService.fetch(accessToken: account.accessToken, accountId: account.codexAccountId)
        }
        return try await ClaudeUsageService.fetch(accessToken: account.accessToken)
    }

    func usage(for account: ClaudeAccount) -> ClaudeAccountUsage {
        guard let id = account.id else { return ClaudeAccountUsage() }
        if let cached = usageByAccountId[id] { return cached }
        return ClaudeAccountUsage.fromStored(account: account)
    }

    func isRefreshingUsage(accountId: String?) -> Bool {
        guard let accountId else { return false }
        return refreshingUsageAccountIds.contains(accountId)
    }

    func menuDidOpen() {
        menuIsOpen = true
        reloadMachineToken()
        reloadClaudeCredentialsOnMac()
        reloadCodexMachine()
        scheduleMenuFetch()
    }

    func menuDidClose() {
        menuIsOpen = false
        menuDismissToken += 1
        usageRefreshTask?.cancel()
        usageRefreshTask = nil
        usageByAccountId = [:]
        refreshingUsageAccountIds = []
    }

    private func scheduleMenuFetch() {
        menuFetchTask?.cancel()
        menuFetchTask = Task {
            guard firestore != nil else {
                lastActionError = "Firebase is not connected yet — try again in a moment."
                return
            }

            await refreshAccounts()
            if Task.isCancelled { return }
            await syncCodexMachineLogin()
            hydrateUsageFromAccounts()
            if UsagePreferences.fetchOnMenuOpen || (codexEnabled && CodexPreferences.fetchUsageOnMenuOpen) {
                refreshUsageFromAPIForAllAccounts()
            }
        }
    }

    func refreshUsage(for account: ClaudeAccount) {
        guard let id = account.id, let firestore else { return }
        usageRefreshTask?.cancel()

        Task {
            refreshingUsageAccountIds.insert(id)
            defer { refreshingUsageAccountIds.remove(id) }

            let fallback = usage(for: account)
            usageByAccountId[id] = .loading

            do {
                let usage = try await Self.fetchUsage(for: account)
                try await firestore.updateUsageSnapshot(
                    accountId: id,
                    fiveHourAvailable: usage.fiveHourAvailable,
                    weeklyAvailable: usage.weeklyAvailable,
                    fiveHourResetsAt: usage.fiveHourResetsAt,
                    weeklyResetsAt: usage.weeklyResetsAt
                )
                usageByAccountId[id] = usage
                await refreshAccounts()
            } catch {
                if fallback.hasData {
                    usageByAccountId[id] = fallback
                } else {
                    usageByAccountId[id] = ClaudeAccountUsage(
                        fiveHourAvailable: account.fiveHourAvailable,
                        weeklyAvailable: account.weeklyAvailable,
                        fiveHourResetsAt: account.fiveHourResetsAt,
                        weeklyResetsAt: account.weeklyResetsAt,
                        hasError: true,
                        isStored: account.hasStoredUsage
                    )
                }
            }
        }
    }

    private func refreshUsageFromAPIForAllAccounts() {
        usageRefreshTask?.cancel()
        // Each provider has its own "Refresh limits on menu open" setting.
        let snapshot = (UsagePreferences.fetchOnMenuOpen ? claudeAccounts : [])
            + (CodexPreferences.fetchUsageOnMenuOpen ? codexAccounts : [])
        guard !snapshot.isEmpty else { return }

        usageRefreshTask = Task {
            for account in snapshot {
                if Task.isCancelled { return }
                guard let id = account.id else { continue }
                refreshingUsageAccountIds.insert(id)
                let fallback = usage(for: account)
                usageByAccountId[id] = .loading

                do {
                    let usage = try await Self.fetchUsage(for: account)
                    try await firestore?.updateUsageSnapshot(
                        accountId: id,
                        fiveHourAvailable: usage.fiveHourAvailable,
                        weeklyAvailable: usage.weeklyAvailable,
                        fiveHourResetsAt: usage.fiveHourResetsAt,
                        weeklyResetsAt: usage.weeklyResetsAt
                    )
                    usageByAccountId[id] = usage
                } catch {
                    usageByAccountId[id] = fallback.hasData ? fallback : ClaudeAccountUsage.fromStored(account: account)
                }

                refreshingUsageAccountIds.remove(id)
            }
            await refreshAccounts()
        }
    }

    private func hydrateUsageFromAccounts() {
        for account in accounts {
            guard let id = account.id else { continue }
            if refreshingUsageAccountIds.contains(id) { continue }
            if usageByAccountId[id]?.isLoading == true { continue }
            usageByAccountId[id] = ClaudeAccountUsage.fromStored(account: account)
        }
    }

    func refreshCloudRefreshAccess() async {
        guard let firestore else {
            canUseCloudRefresh = false
            return
        }
        canUseCloudRefresh = await firestore.checkCloudRefreshAccess()
    }
}

enum CodexRefreshError: Error, LocalizedError {
    case busy

    var errorDescription: String? {
        switch self {
        case .busy:
            return "This Codex login is being refreshed somewhere else right now. Try again in a couple of minutes."
        }
    }
}

enum ApplyAccountError: Error, LocalizedError {
    case machineTokenPresent

    var errorDescription: String? {
        switch self {
        case .machineTokenPresent:
            return "An OAuth token is applied on this Mac and would override this login. Delete the token first."
        }
    }
}

enum AddAccountError: Error, LocalizedError {
    case duplicateId
    case invalidLabel

    var errorDescription: String? {
        switch self {
        case .duplicateId:
            return "An account with this ID already exists — choose a different label."
        case .invalidLabel:
            return "Enter a label with at least one letter or number."
        }
    }
}

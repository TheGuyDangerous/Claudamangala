import SwiftUI

private enum AccountListLayout {
    /// Cap when many accounts are present. One account should hug its card height.
    static let scrollHeight: CGFloat = 480
}

private struct AccountListContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum AccountPanel: Equatable {
    case list
    case preferences
    case add
    case edit(account: ClaudeAccount)
    case delete(account: ClaudeAccount)
    case apply(account: ClaudeAccount)
    case removeMachineToken
}

struct AccountListView: View {
    @Bindable var accountsViewModel: AccountsViewModel
    @Bindable var updateViewModel: UpdateViewModel
    let localRefreshScheduler: LocalRefreshScheduler

    @State private var panel: AccountPanel = .list
    @State private var lastAppliedAccountId: String?
    @State private var accountListContentHeight: CGFloat = 0

    var body: some View {
        Group {
            switch panel {
            case .list:
                accountList
            case .preferences:
                PreferencesPanel(
                    updateViewModel: updateViewModel,
                    accountsViewModel: accountsViewModel,
                    localRefreshScheduler: localRefreshScheduler
                ) {
                    panel = .list
                }
            case .add:
                AddAccountSheet(accountsViewModel: accountsViewModel) {
                    panel = .list
                }
            case .edit(let account):
                EditAccountSheet(
                    accountsViewModel: accountsViewModel,
                    account: account
                ) {
                    panel = .list
                }
            case .delete(let account):
                DeleteAccountPanel(
                    accountsViewModel: accountsViewModel,
                    account: account
                ) {
                    panel = .list
                }
            case .apply(let account):
                if account.isCodex {
                    CodexApplyPanel(
                        accountsViewModel: accountsViewModel,
                        account: account,
                        onFinished: { panel = .list },
                        onSuccess: flashApplied
                    )
                } else {
                    ApplyConfirmPanel(
                        accountsViewModel: accountsViewModel,
                        account: account,
                        onFinished: { panel = .list },
                        onSuccess: flashApplied
                    )
                }
            case .removeMachineToken:
                RemoveMachineTokenPanel(accountsViewModel: accountsViewModel) {
                    panel = .list
                }
            }
        }
        .onChange(of: accountsViewModel.menuDismissToken) { _, _ in
            panel = .list
        }
    }

    private var accountList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image("MenuBarIcon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.primary)
                Text("Claudamangala")
                    .font(.headline)
                Spacer()
                ToolbarIconCluster {
                    ToolbarIconButton(systemName: "slider.horizontal.3", help: "Preferences") {
                        panel = .preferences
                    }
                    ToolbarIconButton(systemName: "plus", help: "Add account") {
                        panel = .add
                    }
                }
            }

            // Which account this Mac uses is shown on its card ("Active"). The only line left up
            // here is a warning: a token on this Mac that isn't saved would be lost if removed.
            if accountsViewModel.machineToken != nil, accountsViewModel.machineTokenAccount == nil {
                MachineTokenStatusRow(accountsViewModel: accountsViewModel) {
                    panel = .removeMachineToken
                }
            }

            if visibleAccounts.isEmpty {
                accountListBody
            } else {
                ScrollView(.vertical, showsIndicators: accountListContentHeight > AccountListLayout.scrollHeight) {
                    accountListBody
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: AccountListContentHeightKey.self,
                                    value: proxy.size.height
                                )
                            }
                        }
                }
                .onPreferenceChange(AccountListContentHeightKey.self) { accountListContentHeight = $0 }
                .frame(height: min(max(accountListContentHeight, 1), AccountListLayout.scrollHeight))
            }

            if let error = accountsViewModel.lastActionError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var accountListBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if accountsViewModel.permissionDenied {
                Text("Firestore access denied — ask the project owner to publish the rules from firestore.rules.")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if accountsViewModel.isLoadingAccounts && visibleAccounts.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading accounts…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if visibleAccounts.isEmpty {
                Text("No accounts yet — click + to add one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else if accountsViewModel.codexAccounts.isEmpty {
                accountRows(accountsViewModel.claudeAccounts)
            } else {
                if !accountsViewModel.claudeAccounts.isEmpty {
                    sectionHeader("Claude")
                    accountRows(accountsViewModel.claudeAccounts)
                }
                sectionHeader("Codex")
                accountRows(accountsViewModel.codexAccounts)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var visibleAccounts: [ClaudeAccount] {
        accountsViewModel.claudeAccounts + accountsViewModel.codexAccounts
    }

    private func flashApplied(_ accountId: String) {
        lastAppliedAccountId = accountId
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if lastAppliedAccountId == accountId {
                lastAppliedAccountId = nil
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    @ViewBuilder
    private func accountRows(_ list: [ClaudeAccount]) -> some View {
        ForEach(list, id: \.listId) { account in
            AccountRowView(
                account: account,
                usage: accountsViewModel.usage(for: account),
                isRefreshing: accountsViewModel.isRefreshing(accountId: account.id),
                isRefreshingUsage: accountsViewModel.isRefreshingUsage(accountId: account.id),
                isJustApplied: lastAppliedAccountId == (account.id ?? account.label),
                isActiveOnThisMac: accountsViewModel.isActiveOnThisMac(account),
                onApply: {
                    panel = .apply(account: account)
                },
                onRemoveFromMac: {
                    panel = .removeMachineToken
                },
                onRefresh: {
                    triggerRefresh(for: account)
                },
                onRefreshUsage: {
                    accountsViewModel.refreshUsage(for: account)
                },
                onEdit: {
                    panel = .edit(account: account)
                },
                onDelete: {
                    panel = .delete(account: account)
                },
                isPinnedToMenuBar: accountsViewModel.isPinnedToMenuBar(accountId: account.id),
                onToggleMenuBarLimits: {
                    accountsViewModel.toggleMenuBarLimits(accountId: account.id)
                }
            )
            if account.listId != list.last?.listId {
                Divider()
            }
        }
    }

    private func triggerRefresh(for account: ClaudeAccount) {
        guard let id = account.id else { return }
        Task { @MainActor in
            do {
                accountsViewModel.lastActionError = nil
                try await accountsViewModel.triggerRefresh(accountId: id)
            } catch {
                accountsViewModel.lastActionError = error.localizedDescription
            }
        }
    }
}

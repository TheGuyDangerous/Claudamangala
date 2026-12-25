import AppKit
import SwiftUI

struct AccountRowView: View {
    let account: ClaudeAccount
    let usage: ClaudeAccountUsage
    let isRefreshing: Bool
    let isRefreshingUsage: Bool
    let isJustApplied: Bool
    /// This Mac uses this account (Claude Code, or the ChatGPT app / Codex CLI).
    let isActiveOnThisMac: Bool
    let onApply: () -> Void
    /// Removes an applied OAuth token from this Mac (shown in place of Apply).
    let onRemoveFromMac: () -> Void
    let onRefresh: () -> Void
    let onRefreshUsage: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let isPinnedToMenuBar: Bool
    let onToggleMenuBarLimits: () -> Void

    @AppStorage(UsagePreferences.showWindowRefreshTimesKey) private var showWindowRefreshTimes = false
    @State private var justCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(account.isExpiringSoon ? Color.orange : Color.green)
                    .frame(width: 7, height: 7)

                // Name and its badges sit tighter than the row, so long names keep their room.
                HStack(spacing: 4) {
                    Text(account.label)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .layoutPriority(1)

                    if account.isOAuthToken {
                        Image(systemName: "key.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("OAuth token account: never refreshed")
                            .fixedSize()
                    }

                    if isActiveOnThisMac {
                        // Small like the token key, so the account name keeps its room.
                        // Secondary like the key and the plan badge: on a card, green is only the
                        // status dot (is this login alive), so it never means two things.
                        Image(systemName: "laptopcomputer")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(account.isCodex
                                ? "The ChatGPT app and Codex CLI on this Mac use this account"
                                : "Claude Code on this Mac uses this account")
                            .fixedSize()
                    }

                    if account.isCodex, let plan = account.planType {
                        Text(plan.capitalized)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(.primary.opacity(0.08)))
                            .help(account.email.map { "ChatGPT \(plan) · \($0)" } ?? "ChatGPT \(plan)")
                            .fixedSize()
                    }
                }

                Spacer(minLength: 0)

                ToolbarIconCluster {
                    ToolbarIconButton(
                        systemName: isPinnedToMenuBar ? "eye.fill" : "eye",
                        help: isPinnedToMenuBar
                            ? "Hide limits from the menu bar"
                            : "Show this account's limits in the menu bar"
                    ) {
                        onToggleMenuBarLimits()
                    }
                    ToolbarIconButton(systemName: "square.and.pencil", help: "Edit label and credentials") {
                        onEdit()
                    }
                    ToolbarIconButton(systemName: "minus", help: "Delete account") {
                        onDelete()
                    }
                }
            }

            HStack(spacing: 12) {
                metricBlock(title: "Session", value: account.expiresInDescription)
                metricBlock(title: "Refresh", value: account.refreshStatusDescription)
            }
            .padding(.top, 6)

            if usage.isLoading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity)
            } else {
                HStack {
                    Text("Limits")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    if usage.isStored {
                        Text("saved")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    if isRefreshingUsage {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 24, height: 24)
                    } else {
                        ToolbarIconButton(systemName: "arrow.triangle.2.circlepath", help: "Refresh limits") {
                            onRefreshUsage()
                        }
                    }
                }

                UsageMeterBar(
                    label: "5-hour window",
                    value: usage.fiveHourAvailable,
                    resetsAt: usage.fiveHourResetsAt,
                    showRefreshTime: showWindowRefreshTimes
                )
                UsageMeterBar(
                    label: "Weekly window",
                    value: usage.weeklyAvailable,
                    resetsAt: usage.weeklyResetsAt,
                    showRefreshTime: showWindowRefreshTimes
                )
            }

            AccountActionButtons(
                showsRefresh: !account.isOAuthToken,
                copyHelp: account.isCodex
                    ? "Copy this login's auth.json to the clipboard"
                    : account.isOAuthToken
                        ? "Copy the OAuth token to the clipboard"
                        : "Copy credentials JSON to clipboard",
                isRefreshing: isRefreshing,
                isJustApplied: isJustApplied,
                justCopied: justCopied,
                onRefresh: onRefresh,
                onCopy: copyCredentials,
                onApply: removesTokenFromMac ? onRemoveFromMac : onApply,
                applyTitle: removesTokenFromMac ? "Remove" : "Apply",
                applyHelp: removesTokenFromMac
                    ? "Remove this token from this Mac; Claude Code goes back to ~/.claude/.credentials.json"
                    : "Use this account on this Mac"
            )
        }
        .padding(12)
        .themedCard()
        .padding(.vertical, 4)
    }

    /// An applied token always wins on this Mac, so its card offers to take it off instead.
    private var removesTokenFromMac: Bool {
        account.isOAuthToken && isActiveOnThisMac
    }

    private func metricBlock(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copyCredentials() {
        do {
            let text = try account.clipboardText()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            justCopied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                justCopied = false
            }
        } catch {}
    }
}

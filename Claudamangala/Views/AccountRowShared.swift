import SwiftUI

struct UsageMeterBar: View {
    let label: String
    let value: Double?
    let resetsAt: Date?
    let showRefreshTime: Bool

    private var used: Double? {
        value.map(ClaudeAccountUsage.usedValue(fromAvailable:))
    }

    private var refreshTime: String? {
        guard showRefreshTime else { return nil }
        return ClaudeAccountUsage.refreshTimeDisplay(resetsAt: resetsAt)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let refreshTime {
                        Text("· \(refreshTime)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let used {
                    Text("\(Int(used.rounded()))% used")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                } else {
                    Text("—")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.primary.opacity(0.1))
                    Capsule()
                        .fill(.primary.opacity(0.55))
                        .frame(width: geo.size.width * CGFloat((used ?? 0) / 100))
                }
            }
            .frame(height: 5)
        }
    }
}

struct AccountActionButtons: View {
    /// Token accounts have nothing to refresh, so they hide the button.
    let showsRefresh: Bool
    let copyHelp: String
    let isRefreshing: Bool
    let isJustApplied: Bool
    let justCopied: Bool
    let onRefresh: () -> Void
    let onCopy: () -> Void
    let onApply: () -> Void
    var applyTitle = "Apply"
    var applyHelp = "Use this account on this Mac"

    var body: some View {
        liquidGlassCluster {
            HStack(spacing: 8) {
                Spacer()

                if showsRefresh {
                    Button(action: onRefresh) {
                        if isRefreshing {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("Refreshing…")
                            }
                        } else {
                            Text("Refresh")
                        }
                    }
                    .themedButtonStyle()
                    .disabled(isRefreshing)
                }

                Button(action: onCopy) {
                    Text(justCopied ? "Copied ✓" : "Copy")
                }
                .themedButtonStyle()
                .disabled(isRefreshing)
                .help(copyHelp)

                Button(action: onApply) {
                    Text(isJustApplied ? "Applied ✓" : applyTitle)
                }
                .themedButtonStyle()
                .disabled(isRefreshing)
                .help(applyHelp)
            }
        }
    }
}

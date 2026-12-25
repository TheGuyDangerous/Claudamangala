import SwiftUI

struct PreferencesPanel: View {
    @AppStorage(UsagePreferences.fetchOnMenuOpenKey) private var fetchOnMenuOpen = false
    @AppStorage(UsagePreferences.showWindowRefreshTimesKey) private var showWindowRefreshTimes = false
    @AppStorage(ApplyDestinationPreferences.destinationKey) private var applyDestinationRaw = ApplyDestination.keychain.rawValue
    @AppStorage(RefreshPreferences.oauthRefreshModeKey) private var oauthRefreshModeRaw = OAuthRefreshMode.local.rawValue
    @AppStorage(LaunchPreferences.launchAtLoginKey) private var launchAtLogin = false
    @AppStorage(UpdatePreferences.checkAutomaticallyKey) private var checkForUpdatesAutomatically = true
    @AppStorage(UpdatePreferences.installAutomaticallyKey) private var installUpdatesAutomatically = true
    @AppStorage(LocalRefreshSchedulePreferences.scheduleKey) private var localRefreshScheduleRaw = LocalRefreshSchedule.off.rawValue
    @AppStorage(CodexPreferences.enabledKey) private var codexEnabled = false
    @AppStorage(RefreshPreferences.codexRefreshModeKey) private var codexRefreshModeRaw = OAuthRefreshMode.cloud.rawValue
    @AppStorage(CodexPreferences.autoLocalRefreshKey) private var codexAutoLocalRefresh = false
    @AppStorage(CodexPreferences.fetchUsageOnMenuOpenKey) private var codexFetchOnMenuOpen = false
    @AppStorage(ThemePreferences.themeKey) private var themeRaw = AppTheme.liquidGlass.rawValue
    @Bindable var updateViewModel: UpdateViewModel
    @Bindable var accountsViewModel: AccountsViewModel
    let localRefreshScheduler: LocalRefreshScheduler
    let onFinished: () -> Void

    @State private var launchAtLoginError: String?
    /// Which provider's settings are shown (only asked when Codex is on).
    @State private var settingsProvider: AccountProvider = .claude

    private var canUseCloudRefresh: Bool {
        accountsViewModel.canUseCloudRefresh
    }

    private var applyDestination: ApplyDestination {
        ApplyDestination(rawValue: applyDestinationRaw) ?? .keychain
    }

    private var localRefreshSchedule: LocalRefreshSchedule {
        LocalRefreshSchedule(rawValue: localRefreshScheduleRaw) ?? .off
    }

    private func localRefreshScheduleSubtitle(for schedule: LocalRefreshSchedule) -> String {
        switch schedule {
        case .off:
            return "Only refresh when you tap Refresh on an account."
        case .every1Hour, .every2Hours, .every4Hours, .every6Hours:
            return "Runs automatically while this Mac is awake and Claudamangala is open."
        }
    }

    private var showsCodexSettings: Bool {
        codexEnabled && settingsProvider == .codex
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PanelBackHeader(title: "Preferences", onBack: onFinished)

                generalSection
                appearanceSection
                updatesSection

                sectionTitle("Accounts")

                preferenceToggle(
                    title: "Codex accounts",
                    subtitle: "Also save Codex logins (the ChatGPT app and Codex CLI share ~/.codex/auth.json), with their limits, Copy and Apply.",
                    isOn: $codexEnabled
                )

                if codexEnabled {
                    Picker("Settings for", selection: $settingsProvider) {
                        ForEach(AccountProvider.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }

                if showsCodexSettings {
                    codexSettings
                } else {
                    claudeSettings
                }

            }
            .padding(16)
        }
        .frame(width: 340)
        .frame(minHeight: 480, maxHeight: 520)
        .onAppear {
            launchAtLogin = LaunchPreferences.isRegisteredWithSystem
            if !canUseCloudRefresh, oauthRefreshModeRaw == OAuthRefreshMode.cloud.rawValue {
                oauthRefreshModeRaw = OAuthRefreshMode.local.rawValue
            }
            Task { await accountsViewModel.refreshCloudRefreshAccess() }
        }
        .onChange(of: launchAtLogin) { _, enabled in
            launchAtLoginError = nil
            do {
                try LaunchPreferences.setLaunchAtLogin(enabled)
            } catch {
                launchAtLogin = LaunchPreferences.isRegisteredWithSystem
                launchAtLoginError = error.localizedDescription
            }
        }
        .onChange(of: checkForUpdatesAutomatically) { _, enabled in
            UpdatePreferences.checkAutomatically = enabled
        }
        .onChange(of: installUpdatesAutomatically) { _, enabled in
            UpdatePreferences.installAutomatically = enabled
        }
        .onChange(of: codexEnabled) { _, enabled in
            accountsViewModel.setCodexEnabled(enabled)
            if !enabled { settingsProvider = .claude }
        }
        .onChange(of: codexAutoLocalRefresh) { _, enabled in
            accountsViewModel.setCodexAutoLocalRefresh(enabled)
        }
        .onChange(of: localRefreshScheduleRaw) { _, _ in
            if localRefreshSchedule == .off {
                LocalRefreshSchedulePreferences.lastRunAt = nil
            }
            localRefreshScheduler.reschedule()
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var generalSection: some View {
        sectionTitle("General")

        preferenceToggle(
            title: "Launch at login",
            subtitle: "Open Claudamangala automatically when you sign in to this Mac.",
            isOn: $launchAtLogin
        )

        if let launchAtLoginError {
            Text(launchAtLoginError)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var appearanceSection: some View {
        sectionTitle("Appearance")

        VStack(alignment: .leading, spacing: 10) {
            ForEach(AppTheme.allCases) { theme in
                preferenceOption(
                    title: theme.title,
                    subtitle: theme.subtitle,
                    isSelected: (AppTheme(rawValue: themeRaw) ?? .liquidGlass) == theme
                ) {
                    themeRaw = theme.rawValue
                }
            }
        }

        preferenceToggle(
            title: "Show window refresh times",
            subtitle: "Next to each limit label, show when the 5-hour and weekly windows reset in your local time zone. Applies to Claude and Codex accounts.",
            isOn: $showWindowRefreshTimes
        )
    }

    @ViewBuilder
    private var updatesSection: some View {
        sectionTitle("Updates")

        Text(updateViewModel.statusMessage)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        HStack(spacing: 8) {
            Button("Check now") {
                Task { await updateViewModel.checkForUpdates() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isUpdateActionInProgress)

            if updateViewModel.pendingUpdate != nil {
                Button("Install update") {
                    Task { await updateViewModel.downloadAndInstall() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isUpdateActionInProgress)
            }
        }

        preferenceToggle(
            title: "Check for updates automatically",
            subtitle: "Look for a newer GitHub release when Claudamangala opens.",
            isOn: $checkForUpdatesAutomatically
        )

        preferenceToggle(
            title: "Install updates automatically",
            subtitle: "Download and replace the app in Applications, then relaunch. macOS may still ask you to approve the new build once.",
            isOn: $installUpdatesAutomatically
        )
    }

    // MARK: Claude

    @ViewBuilder
    private var claudeSettings: some View {
        FileModePreferenceSection()

        sectionTitle("Apply")

        Text("Choose where the Apply button writes the selected Claude Code session on this Mac.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 10) {
            preferenceOption(
                title: "macOS Keychain",
                subtitle: "Default. Replaces the Claude Code-credentials Keychain item Claude Code reads on this Mac.",
                isSelected: applyDestination == .keychain
            ) {
                applyDestinationRaw = ApplyDestination.keychain.rawValue
            }

            preferenceOption(
                title: ".claude folder",
                subtitle: "Write ~/.claude/.credentials.json. Creates the folder and file if they are missing; if the file already exists, Apply updates claudeAiOauth inside it and leaves other keys (like MCP tokens) alone.",
                isSelected: applyDestination == .credentialsFile
            ) {
                applyDestinationRaw = ApplyDestination.credentialsFile.rawValue
            }
        }

        sectionTitle("Token refresh")

        if canUseCloudRefresh {
            Text("Choose how manual Refresh updates Claude tokens in Firebase.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            refreshModePicker(selection: $oauthRefreshModeRaw, subtitle: claudeRefreshModeSubtitle)
        } else {
            Text("Claude tokens refresh locally on this Mac and save straight to Firebase.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        sectionTitle("Automatic local refresh")
            .padding(.top, 4)

        Text(automaticLocalRefreshDescription)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Interval")
                    .font(.body.weight(.medium))
                Text(localRefreshScheduleSubtitle(for: localRefreshSchedule))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Picker("Interval", selection: $localRefreshScheduleRaw) {
                ForEach(LocalRefreshSchedule.allCases) { schedule in
                    Text(schedule.title).tag(schedule.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
        .modifier(PreferenceCard())

        usageLimitsSection(
            provider: "Anthropic",
            fetchOnMenuOpen: $fetchOnMenuOpen
        )
    }

    private var claudeRefreshModeSubtitle: String {
        switch OAuthRefreshMode(rawValue: oauthRefreshModeRaw) ?? .local {
        case .local:
            return "Refresh tokens on this Mac and write straight to Firebase."
        case .cloud:
            return "Refresh on the cloud endpoint and wait for Firebase to update."
        }
    }

    private var automaticLocalRefreshDescription: String {
        if canUseCloudRefresh {
            return "While Claudamangala is running on this Mac, refresh every Claude account locally on a schedule. This is separate from the cloud cron and from the manual Refresh mode above."
        }
        return "While Claudamangala is running, refresh every Claude account on a schedule and write back to Firebase. Enable Launch at login to keep this going in the background."
    }

    // MARK: Codex

    @ViewBuilder
    private var codexSettings: some View {
        sectionTitle("Token refresh")

        if canUseCloudRefresh {
            Text("Choose how manual Refresh updates Codex logins in Firebase.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            refreshModePicker(selection: $codexRefreshModeRaw, subtitle: codexRefreshModeSubtitle)
        } else {
            Text("Codex logins refresh on this Mac and save straight to Firebase.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        sectionTitle("Automatic local refresh")
            .padding(.top, 4)

        Text(codexAutomaticRefreshDescription)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        preferenceToggle(
            title: "Refresh on this Mac",
            subtitle: "Checks every hour while this Mac is awake and Claudamangala is open. Each login refreshes a week after its last refresh; a failure is retried the next day.",
            isOn: $codexAutoLocalRefresh
        )

        usageLimitsSection(
            provider: "ChatGPT",
            fetchOnMenuOpen: $codexFetchOnMenuOpen
        )
    }

    private var codexRefreshModeSubtitle: String {
        switch OAuthRefreshMode(rawValue: codexRefreshModeRaw) ?? .cloud {
        case .local:
            return "Refresh on this Mac and write straight to Firebase."
        case .cloud:
            return "Refresh on the cloud endpoint and wait for Firebase to update."
        }
    }

    private var codexAutomaticRefreshDescription: String {
        if canUseCloudRefresh {
            return "The cloud pipeline already refreshes Codex logins every week. Turn this on only if you want this Mac to do it as well; the two take turns, so a login is never refreshed twice."
        }
        return "Keep Codex logins fresh from this Mac. A login that isn't refreshed eventually stops working and needs a new sign-in."
    }

    // MARK: Shared pieces

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
    }

    private func refreshModePicker(selection: Binding<String>, subtitle: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Manual refresh")
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Picker("Manual refresh", selection: selection) {
                ForEach(OAuthRefreshMode.allCases, id: \.rawValue) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
        .modifier(PreferenceCard())
    }

    @ViewBuilder
    private func usageLimitsSection(provider: String, fetchOnMenuOpen: Binding<Bool>) -> some View {
        sectionTitle("Usage limits")

        Text("Choose when Claudamangala calls the \(provider) usage API. Saved limits are always loaded from Firebase when you open the menu.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 10) {
            preferenceOption(
                title: "Show saved limits only",
                subtitle: "Load the last saved 5-hour and weekly values from Firebase. Tap ↻ on an account to fetch fresh limits and save them.",
                isSelected: !fetchOnMenuOpen.wrappedValue
            ) {
                fetchOnMenuOpen.wrappedValue = false
            }

            preferenceOption(
                title: "Refresh limits on menu open",
                subtitle: "Also call the usage API every time you open the menu bar popup, then save the result to Firebase.",
                isSelected: fetchOnMenuOpen.wrappedValue
            ) {
                fetchOnMenuOpen.wrappedValue = true
            }
        }
    }

    private var isUpdateActionInProgress: Bool {
        switch updateViewModel.status {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    private func preferenceToggle(
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .scaleEffect(0.88)
                .frame(width: 32, height: 18)
        }
        .modifier(PreferenceCard())
    }

    private func preferenceOption(
        title: String,
        subtitle: String,
        isSelected: Bool,
        onSelect: @escaping () -> Void
    ) -> some View {
        Button {
            onSelect()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .font(.body)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill((isSelected ? Color.primary.opacity(0.1) : Color.primary.opacity(0.04)))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.primary.opacity(0.2) : Color.primary.opacity(0.08),
                                lineWidth: 0.5
                            )
                    }
            }
        }
        .buttonStyle(.plain)
    }
}

/// The rounded card every preference row sits in.
private struct PreferenceCard: ViewModifier {
    func body(content: Content) -> some View {
        content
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
}

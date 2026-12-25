# Changelog

Everything that changed in Claudamangala, newest first. Each version ships as a DMG on
[GitHub Releases](https://github.com/TheGuyDangerous/Claudamangala/releases), and the app can
install updates itself (Preferences → Updates).

## 1.0.34 — One meaning for green
*25 Dec 2026*

**Improved**
- The laptop icon that marks the account this Mac uses is now the same quiet grey as the
  token key and the plan badge. On a card, green means one thing only: the status dot next
  to the name, which tells you whether the login is alive.

## 1.0.33 — Frosted, and settings for each account type
*25 Dec 2026*

**New**
- **Frosted theme.** Preferences → Appearance now offers *Frosted*: a soft, behind-window blur
  like the Wi-Fi and Control Center menus, with quiet filled buttons. Text stays easy to read
  over busy windows. *Liquid Glass* is still the default.
- **Separate settings for Claude and Codex.** With Codex on, Preferences has a Claude | Codex
  switch. Each gets its own Manual refresh (Local / Cloud), Automatic local refresh and Usage
  limits, so you can treat the two differently.
- **Automatic local refresh for Codex.** For anyone without the cloud pipeline: checks every
  hour while the app runs and refreshes each login a week after its last refresh.
- **See who refreshed it.** The Refresh line on each card now says *success · cloud*,
  *success · local* or *success · ChatGPT app*.
- **Active on this Mac.** A green laptop icon marks the account this Mac is using. On an
  applied OAuth token, the card's button becomes **Remove**.

**Improved**
- The two "… on this Mac" lines at the top are gone. Only a token that isn't saved in
  Claudamangala still shows a warning, because removing it would lose it.
- Adding a Codex account works exactly like adding a Claude one: *Session* (read this Mac's
  login) or *JSON* (paste), with a **Read current login** button. Source pickers span the
  whole panel.
- Local Codex refreshes take the same short lease as the pipeline, so one login is never
  refreshed from two places at once.

**Fixed**
- The footer's **Copy Key** was larger than **Copy Token**. They match again.
- Long account names no longer push the plan badge out of the card.

## 1.0.32 — Codex support
*25 Dec 2026*

**New**
- **Codex accounts** (opt in under Preferences). Save Codex logins (the ChatGPT desktop app
  and the Codex CLI share `~/.codex/auth.json`) right next to your Claude accounts.
- **Limits for Codex.** Each Codex card shows its 5-hour and weekly windows and the plan.
- **Copy and Apply.** Copy puts the login's `auth.json` on the clipboard. Apply writes
  `~/.codex/auth.json` (mode 600), then offers to restart the ChatGPT app, which only reads
  the file when it starts.
- **Kept fresh.** The cloud pipeline refreshes Codex logins a week after their last refresh.
  Codex refresh tokens work only once, so Claudamangala keeps this Mac's login and its saved
  copy in step every 10 minutes. Whichever was refreshed last wins.
- **Copy Key asks.** With Codex on, the footer's Copy Key lets you pick the Claude or the
  Codex login.

**Improved**
- Pipeline emails arrive only when an account *starts* failing: one email, then quiet until
  it recovers. Successful refreshes don't email any more.

## 1.0.31 — No more Keychain popups
*25 Dec 2026*

- **Credentials file mode.** Preferences → Claude Code login → **Setup** installs a small
  `claude` wrapper, so Claude Code keeps its login in `~/.claude/.credentials.json` and never
  opens the macOS Keychain. It copies your current Keychain login once, adds what's missing to
  `~/.zprofile`, and shows **Applied ✓** when it's already set up. **Remove** takes out only
  what Setup added.

## 1.0.30 — Tidier Add panel
*25 Dec 2026*

- The Add Account picker fits the panel again.
- Clearer wording: the main page says *credentials.json* instead of "saved login".

## 1.0.29 — OAuth token accounts
*25 Dec 2026*

- **Long-lived tokens.** Save a token from `claude setup-token` with **+ → OAuth Token**. It's
  backed up in Firebase and never refreshed. **Apply** writes it to `~/.claude/oauth-token`,
  which Claude Code then uses across the whole Mac.
- **Copy Token** in the footer, next to Copy Key.
- Applying a JSON login while a token is applied now asks first (Copy Token / Delete Token &
  Apply / Cancel), so you never lose a token by accident.
- License: added the No-Claude exclusion (MITNC-1.0).

## 1.0.28 — Cloud refresh on Vercel
*15 Dec 2026*

- Cloud Refresh now goes straight to the Vercel endpoint.

## 1.0.27 — Stay signed in
*15 Dec 2026*

- Your Claudamangala sign-in survives restarts (kept in the Keychain).
- New **Copy Key** button in the footer.

## 1.0.26
*26 Aug 2026*

- A toggle for window reset times, shown in your local time zone.

## 1.0.25
*26 Aug 2026*

- Shows when the 5-hour and weekly windows reset, next to each limit.

## 1.0.24 — Choose where Apply writes
*22 Aug 2026*

- Apply can write to the macOS Keychain or to `~/.claude/.credentials.json`.

## 1.0.23 — New icon
*17 Aug 2026*

- A black Liquid Glass plate with a white spark.

## 1.0.22
- Squircle corners are back on the app icon.

## 1.0.21
- The app icon fills edge to edge, so Finder no longer shows a dark frame.

## 1.0.20 — Limits in the menu bar
*17 Aug 2026*

- Pin one account's 5-hour and weekly limits to the menu bar.
- The popup and menu bar show the *used* percentage.
- The account list sizes itself to its cards.

## 1.0.19
- A cleaner DMG background and a white app icon.

## 1.0.18 — Keyboard shortcuts
*17 Aug 2026*

- ⌘S signs out and ⌘Q quits, with hints in the footer.
- The spark mark sits beside the popup title.
- Changing the refresh mode takes effect right away.
- The local refresh interval is a menu picker; an empty list makes a compact popup.

## 1.0.17
*17 Aug 2026*

- Minimal glass toolbar icons for settings and account actions.
- Fixed the account list's scroll height.

## 1.0.16
- Delete accounts and edit their credentials JSON.

## 1.0.15
- The account list scrolls.

## 1.0.14
- Preferences got a sensible minimum height.

## 1.0.13
- Fixed an empty account list even when Firestore had data.

## 1.0.12 — Keychain prompt fix
*17 Aug 2026*

- Fixed a loop of Keychain prompts and the popover collapsing (Keychain reads are cached
  since 1.0.11).

## 1.0.11
- Keychain reads are cached, so access prompts stop repeating.

## 1.0.10
- Adding an account makes its document id from the label, and accepts pasted JSON.

## 1.0.9
- Accounts live under each user (`users/{uid}/claude_accounts`).

## 1.0.8
- Your user profile is created automatically on sign-in.

## 1.0.7
- New users no longer see an empty account list.

## 1.0.6 — Your accounts are yours
*17 Aug 2026*

- Each user only sees their own accounts.

## 1.0.5
*17 Aug 2026*

- The OAuth refresh settings moved out of the app's source and into Firebase.
- Firestore rules for multiple users, with clearer permission errors.
- A personal-use license.

## 1.0.4
*17 Aug 2026*

- Scheduled local token refresh, for anyone without the cloud pipeline.

## 1.0.3
*17 Aug 2026*

- Compact toggle switches in Preferences.

## 1.0.2
*17 Aug 2026*

- Launch at login.
- Auto-update from GitHub Releases.

## 1.0.1
*17 Aug 2026*

- Choose local or cloud token refresh.
- Email sign-up on the welcome screen.
- Fixes for account sync on menu open, number parsing and a local refresh crash.

## 1.0.0 — Hello, Claudamangala
*17 Aug 2026*

- A menu-bar app for Claude Code accounts stored in Firebase: sign in, see token expiry,
  apply an account to this Mac, copy credentials and refresh tokens.

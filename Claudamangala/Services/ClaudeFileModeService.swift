import Foundation

/// Credentials file mode: a `claude` wrapper in `~/.local/bin` that puts a fake `security`
/// first on PATH. Claude Code then never opens the macOS Keychain (so no Keychain popups)
/// and keeps its login in `~/.claude/.credentials.json`. The wrapper also exports
/// `~/.claude/oauth-token` as `CLAUDE_CODE_OAUTH_TOKEN` when that file exists.
enum ClaudeFileModeService {
    enum Status: Equatable {
        case applied
        case notSetUp
        /// `~/.local/bin/claude` is something else, such as Claude Code's own native install.
        case blocked(String)
    }

    static let marker = "CLAUDE_FILE_CREDS_WRAPPER"
    static let zprofileBegin = "# >>> Claudamangala: credentials file mode >>>"
    static let zprofileEnd = "# <<< Claudamangala: credentials file mode <<<"

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static var wrapperURL: URL { home.appendingPathComponent(".local/bin/claude") }
    static var shimDirectory: URL { home.appendingPathComponent(".claude/security-shim", isDirectory: true) }
    static var shimURL: URL { shimDirectory.appendingPathComponent("security") }
    static var zprofileURL: URL { home.appendingPathComponent(".zprofile") }

    static func status() -> Status {
        let fm = FileManager.default
        let path = wrapperURL.path
        if let type = (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType {
            if type == .typeSymbolicLink {
                return .blocked("~/.local/bin/claude is a link to Claude Code itself (its native installer), so the wrapper can't go there.")
            }
            guard isWrapper(at: wrapperURL) else {
                return .blocked("~/.local/bin/claude is another program, not the Claudamangala wrapper. Move it away to set up.")
            }
            return fm.isExecutableFile(atPath: shimURL.path) && fm.isExecutableFile(atPath: path)
                ? .applied
                : .notSetUp
        }
        return .notSetUp
    }

    /// Writes the wrapper and the shim, and makes sure `~/.zprofile` puts `~/.local/bin`
    /// first on PATH and exports the OAuth token file. Safe to run again.
    static func install() throws {
        if case .blocked(let reason) = status() {
            throw ClaudeFileModeError.blocked(reason)
        }
        try writeExecutable(wrapperScript, to: wrapperURL)
        try writeExecutable(shimScript, to: shimURL)
        try addZprofileBlockIfNeeded()
    }

    /// Removes only what Setup added: the wrapper (if it is ours), the shim and the
    /// marked block in `~/.zprofile`. The credentials file and the token file stay.
    static func uninstall() throws {
        let fm = FileManager.default
        do {
            if isWrapper(at: wrapperURL) {
                try fm.removeItem(at: wrapperURL)
            }
            if fm.fileExists(atPath: shimURL.path) {
                try fm.removeItem(at: shimURL)
            }
            let debugLog = shimDirectory.appendingPathComponent("calls.log")
            if fm.fileExists(atPath: debugLog.path) {
                try fm.removeItem(at: debugLog)
            }
            if let left = try? fm.contentsOfDirectory(atPath: shimDirectory.path), left.isEmpty {
                try fm.removeItem(at: shimDirectory)
            }
        } catch {
            throw ClaudeFileModeError.writeFailed(error.localizedDescription)
        }
        try removeZprofileBlock()
    }

    private static func isWrapper(at url: URL) -> Bool {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return text.contains(marker)
    }

    private static func writeExecutable(_ text: String, to url: URL) throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o755]
            )
            // A multi-line literal drops its last newline; scripts end with one.
            let body = text.hasSuffix("\n") ? text : text + "\n"
            try Data(body.utf8).write(to: url, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        } catch {
            throw ClaudeFileModeError.writeFailed(error.localizedDescription)
        }
    }

    private static func readZprofile() -> String {
        (try? String(contentsOf: zprofileURL, encoding: .utf8)) ?? ""
    }

    private static func writeZprofile(_ text: String) throws {
        do {
            try Data(text.utf8).write(to: zprofileURL, options: [.atomic])
        } catch {
            throw ClaudeFileModeError.writeFailed(error.localizedDescription)
        }
    }

    /// Adds, at the end of `~/.zprofile` (after Homebrew's PATH setup), whatever is missing:
    /// `~/.local/bin` first on PATH so `claude` finds the wrapper, and the token export.
    private static func addZprofileBlockIfNeeded() throws {
        let existing = readZprofile()
        guard !existing.contains(zprofileBegin) else { return }

        var lines: [String] = []
        if !existing.contains(".local/bin:$PATH"), !existing.contains(".local/bin:${PATH}") {
            lines.append(#"export PATH="$HOME/.local/bin:$PATH""#)
        }
        if !existing.contains(".claude/oauth-token") {
            lines.append(contentsOf: tokenExportLines)
        }
        guard !lines.isEmpty else { return }

        var text = existing
        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
        if !text.isEmpty { text += "\n" }
        text += ([zprofileBegin] + lines + [zprofileEnd]).joined(separator: "\n") + "\n"
        try writeZprofile(text)
    }

    private static func removeZprofileBlock() throws {
        let existing = readZprofile()
        guard let begin = existing.range(of: zprofileBegin),
              let end = existing.range(of: zprofileEnd, range: begin.upperBound ..< existing.endIndex)
        else { return }

        var start = begin.lowerBound
        // Take the blank line Setup put before the block, and the newline after it.
        if existing[..<start].hasSuffix("\n\n") {
            start = existing.index(start, offsetBy: -1)
        }
        var stop = end.upperBound
        if stop < existing.endIndex, existing[stop] == "\n" {
            stop = existing.index(after: stop)
        }
        var text = existing
        text.removeSubrange(start ..< stop)
        try writeZprofile(text)
    }

    private static let tokenExportLines = [
        #"if [[ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" && -r "$HOME/.claude/oauth-token" ]]; then"#,
        #"  export CLAUDE_CODE_OAUTH_TOKEN="$(<"$HOME/.claude/oauth-token")""#,
        "fi",
    ]

    static let wrapperScript = #"""
#!/bin/bash
# CLAUDE_FILE_CREDS_WRAPPER
# Runs the real Claude Code binary with a fake `security` on PATH so Keychain
# is never touched. Install once; brew / claude updates keep working.

SHIM_DIR="${HOME}/.claude/security-shim"
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
SELF="${SELF_DIR}/$(basename "$0")"

is_our_wrapper() {
  local path="$1"
  [[ -f "$path" ]] || return 1
  grep -q "CLAUDE_FILE_CREDS_WRAPPER" "$path" 2>/dev/null
}

real_claude=""
for candidate in /opt/homebrew/bin/claude /usr/local/bin/claude; do
  if [[ -x "$candidate" ]] && ! is_our_wrapper "$candidate"; then
    real_claude="$candidate"
    break
  fi
done

if [[ -z "$real_claude" ]]; then
  old_ifs="$IFS"
  IFS=":"
  for dir in $PATH; do
    IFS="$old_ifs"
    [[ -n "$dir" ]] || continue
    candidate="${dir}/claude"
    [[ -x "$candidate" ]] || continue
    cand_dir="$(cd "$(dirname "$candidate")" && pwd)"
    [[ "$cand_dir" == "$SELF_DIR" ]] && continue
    is_our_wrapper "$candidate" && continue
    real_claude="$candidate"
    break
  done
  IFS="$old_ifs"
fi

if [[ -z "$real_claude" ]]; then
  echo "claude wrapper: real Claude Code binary not found" >&2
  exit 127
fi

if [[ ! -x "$SHIM_DIR/security" ]]; then
  echo "claude wrapper: missing $SHIM_DIR/security" >&2
  exit 127
fi

# Long-lived token from `claude setup-token`. Programs that do not start from
# your shell (the cmux Chief, its compactor and subagents) still get it here.
TOKEN_FILE="${HOME}/.claude/oauth-token"
if [[ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" && -z "${ANTHROPIC_API_KEY:-}" && -r "$TOKEN_FILE" ]]; then
  CLAUDE_CODE_OAUTH_TOKEN="$(<"$TOKEN_FILE")"
  export CLAUDE_CODE_OAUTH_TOKEN
fi

export PATH="${SHIM_DIR}:${PATH}"
exec "$real_claude" "$@"
"""#

    static let shimScript = #"""
#!/bin/bash
# Fake `security` for Claude Code only (this directory is prepended to PATH
# by ~/.local/bin/claude). Real Keychain is not opened, so the password
# popup never appears. Claude then falls back to ~/.claude/.credentials.json.
#
# find-generic-password exits 44 (item not found) so Claude treats Keychain
# as empty and reads the file. Writes fail immediately (not a timeout) so
# Claude writes the file instead of deleting it.

REAL="/usr/bin/security"

debug() {
  if [[ -n "${CLAUDE_SHIM_DEBUG:-}" ]]; then
    printf '%s\n' "$*" >>"${HOME}/.claude/security-shim/calls.log"
  fi
}

debug "security $*"

for arg in "$@"; do
  if [[ "$arg" == "verify-cert" ]]; then
    exec "$REAL" "$@"
  fi
done

is_find=0
is_blocked=0
for arg in "$@"; do
  case "$arg" in
    find-generic-password)
      is_find=1
      is_blocked=1
      ;;
    add-generic-password|delete-generic-password|show-keychain-info|-i)
      is_blocked=1
      ;;
  esac
done

if [[ "$is_blocked" -eq 1 ]]; then
  if [[ "$is_find" -eq 1 ]]; then
    exit 44
  fi
  if [[ " $* " == *" -i "* ]]; then
    cat >/dev/null
  fi
  exit 1
fi

exec "$REAL" "$@"
"""#
}

enum ClaudeFileModeError: Error, LocalizedError {
    case blocked(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .blocked(let reason):
            return reason
        case .writeFailed(let message):
            return "Could not set up credentials file mode: \(message)"
        }
    }
}

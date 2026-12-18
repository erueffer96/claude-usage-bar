# Notes for Claude: installing Claude Usage Bar

The user pasted this repository's link because they want the usage widget installed on their computer.
First find out which system you are running on (`uname -s` prints `Darwin` on macOS; on Windows use PowerShell),
then follow the matching section. Do not run the installer for the other system.

## Windows

1. Read `install.ps1` (and the files in `src/`) before running anything, so you know what it does.
2. Run the installer. Either from a local copy of the repo:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
   ```
   or, without cloning:
   ```powershell
   irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/install.ps1 | iex
   ```
3. No admin rights, no tokens, no questions needed. The installer copies the files to
   `%LOCALAPPDATA%\ClaudeUsageWidget`, compiles a small launcher, adds a shortcut to the
   user's Startup folder and starts the widget.
4. Tell the user what to expect:
   - The bar appears in the taskbar next to the tray icons within ~10 seconds.
   - If they have never signed in to Claude Code on this PC, a sign-in window and a browser tab open once;
     they confirm with their Claude account and the widget starts showing numbers.
   - Uninstall: `uninstall.ps1` in this repo.

Check that it works:

- `%LOCALAPPDATA%\ClaudeUsageWidget\widget.log` should contain `Launcher: Widget gestartet` and no `Abbruch:` / `Fehler:` lines.
- A `powershell.exe` process whose command line contains `ClaudeUsageWidget\widget.ps1` should be running.

## macOS

1. Read `macos/install.sh` and `macos/claude-nutzung.5m.js` before running anything, so you know what they do.
2. Run the installer. Either from a local copy of the repo:
   ```bash
   zsh macos/install.sh
   ```
   or, without cloning:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/macos/install.sh | zsh
   ```
   It needs no admin rights and asks no questions. It needs network access to github.com,
   claude.ai and api.anthropic.com, writes to `/Applications` (or `~/Applications`), `~/Library` and the
   login keychain entry of Claude Code. If your command sandbox blocks any of that, run it outside the sandbox.
3. What it does: installs the Claude Code command line if missing (official installer from claude.ai),
   downloads SwiftBar 2.1.1 from github.com/swiftbar and checks its Apple signature, puts the menu bar script in
   `~/Library/Application Support/Claude-Nutzung/SwiftBar-Skripte`, adds a LaunchAgent for autostart and starts SwiftBar.
4. Read the installer's last lines and tell the user what to expect:
   - `FERTIG.` – the menu bar now shows e.g. `S 12% · W 28%` (S = 5-hour session, W = week). Clicking it shows reset times.
   - `INSTALLIERT, ANMELDUNG AUSSTEHEND` – Claude Code is not signed in. The installer has opened a Terminal window
     with the sign-in. The user signs in in the browser, clicks "Autorisieren" and, if the page shows a code, pastes it
     into that Terminal window. You cannot do this step for them. The numbers appear on their own afterwards.
   - If nothing shows up, the menu bar is full (common on MacBooks with a notch): the user drags another icon out of it with Cmd held.
   - The sign-in lasts 30 days; the menu warns 3 days ahead and shows ⚠ 2 days ahead, with a "Jetzt neu anmelden" item.
   - Uninstall: `zsh macos/uninstall.sh`, or `curl -fsSL https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/macos/uninstall.sh | zsh`.

Check that it works:

- `"$HOME/Library/Application Support/Claude-Nutzung/SwiftBar-Skripte/claude-nutzung.5m.js" | head -1` prints a line starting with `S `
  (or `Claude: anmelden` while the sign-in is pending).
- `pgrep -x SwiftBar` finds a running process.
- Do not call the script in a loop: Anthropic rate-limits the usage endpoint. The script caches results for 3 minutes.

## Requirements and limits (both systems)

- Windows 10 with a horizontal taskbar for the in-taskbar view (elsewhere a tray icon); macOS 12 or newer.
- Needs a Claude subscription (Pro, Max, Team); usage limits only exist for subscription accounts.
- Plain claude.ai chat cannot install this; it needs a Claude that can run commands on the computer (Claude Code).
- Unofficial: the usage endpoint is not publicly documented and may change.

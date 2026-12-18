# Notes for Claude: installing Claude Usage Bar

The user pasted this repository's link because they want the widget installed on their Windows PC.

## Install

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

## Check that it works

- `%LOCALAPPDATA%\ClaudeUsageWidget\widget.log` should contain `Launcher: Widget gestartet` and no `Abbruch:` / `Fehler:` lines.
- A `powershell.exe` process whose command line contains `ClaudeUsageWidget\widget.ps1` should be running.

## Requirements and limits

- Windows 10 with a horizontal taskbar for the in-taskbar view; elsewhere it shows a tray icon instead.
- Needs Claude Code installed (standalone, npm, or the copy bundled with the Claude desktop app) and a Claude subscription.
- Plain claude.ai chat cannot install this; it needs a Claude that can run commands on the PC (Claude Code).

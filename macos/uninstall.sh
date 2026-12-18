#!/bin/zsh
# Claude Usage Bar - Deinstallation fuer macOS
#
# Lokal:    zsh macos/uninstall.sh
# Online:   curl -fsSL https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/macos/uninstall.sh | zsh
#
# Entfernt Skript, Autostart und Zwischenspeicher. SwiftBar wird nur geloescht, wenn der
# Installer es selbst installiert hat und dort keine anderen Skripte liegen.
# Die Anmeldung von Claude Code bleibt erhalten.

emulate -L zsh
set -u

SWIFTBAR_ID="com.ameba.SwiftBar"
APP_DIR="$HOME/Library/Application Support/Claude-Nutzung"
DEFAULT_PLUGIN_DIR="$APP_DIR/SwiftBar-Skripte"
AGENT_LABEL="claude-nutzung.swiftbar-autostart"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"

print "Claude Usage Bar entfernen"
print

PLUGIN_DIR=$(/usr/bin/defaults read "$SWIFTBAR_ID" PluginDirectory 2>/dev/null)
[[ -z "$PLUGIN_DIR" ]] && PLUGIN_DIR="$DEFAULT_PLUGIN_DIR"

rm -f "$PLUGIN_DIR"/claude-nutzung.*(N.)
print "   ✓ Skript entfernt."

/bin/launchctl bootout "gui/$UID/$AGENT_LABEL" 2>/dev/null
rm -f "$AGENT_PLIST"
print "   ✓ Autostart entfernt."

rm -rf "$HOME/Library/Caches/claude-nutzung"
print "   ✓ Zwischenspeicher entfernt."

others=("$PLUGIN_DIR"/*(N.))
if [[ -f "$APP_DIR/.swiftbar-von-uns" ]] && (( ${#others} == 0 )); then
  /usr/bin/osascript -e 'quit app "SwiftBar"' 2>/dev/null
  sleep 1
  rm -rf /Applications/SwiftBar.app "$HOME/Applications/SwiftBar.app"
  /usr/bin/defaults delete "$SWIFTBAR_ID" 2>/dev/null
  print "   ✓ SwiftBar entfernt (war vom Installer mitgebracht)."
elif (( ${#others} == 0 )); then
  /usr/bin/osascript -e 'quit app "SwiftBar"' 2>/dev/null
  print "   SwiftBar beendet, aber nicht geloescht (war schon vorher da oder Herkunft unbekannt)."
  print "   Wer es nicht mehr braucht, zieht /Applications/SwiftBar.app in den Papierkorb."
else
  /usr/bin/open -g "swiftbar://refreshallplugins" 2>/dev/null
  print "   SwiftBar bleibt, weil dort noch andere Skripte liegen."
fi

if [[ "$PLUGIN_DIR" == "$APP_DIR"/* ]] && (( ${#others} > 0 )); then
  # Fremde Skripte im Skript-Ordner nicht mitloeschen
  rm -f "$APP_DIR/Anmelden.command" "$APP_DIR/.swiftbar-von-uns"
  print "   ✓ Programmdateien entfernt (Skript-Ordner bleibt wegen anderer Skripte)."
else
  rm -rf "$APP_DIR"
  print "   ✓ Programmordner entfernt."
fi
print
print "Fertig. Die Anmeldung von Claude Code bleibt erhalten."

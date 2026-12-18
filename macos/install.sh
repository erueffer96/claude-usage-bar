#!/bin/zsh
# Claude Usage Bar - Installer fuer macOS
#
# Lokal:    zsh macos/install.sh
# Online:   curl -fsSL https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/macos/install.sh | zsh
#
# Zeigt Session- und Wochenlimit von Claude in der Menueleiste (ueber SwiftBar).
# Laeuft ohne Rueckfragen und ohne Admin-Rechte, kann beliebig oft ausgefuehrt werden
# (auch zum Aktualisieren oder Reparieren). Deinstallation: macos/uninstall.sh

emulate -L zsh
set -u

REPO_RAW="https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/macos"
PLUGIN_NAME="claude-nutzung.5m.js"
SWIFTBAR_URL="https://github.com/swiftbar/SwiftBar/releases/download/v2.1.1/SwiftBar.v2.1.1.b597.zip"
SWIFTBAR_TEAM="X93LWC49WV"   # Entwickler-Kennung von SwiftBar, wird nach dem Download geprueft
SWIFTBAR_ID="com.ameba.SwiftBar"
APP_DIR="$HOME/Library/Application Support/Claude-Nutzung"
DEFAULT_PLUGIN_DIR="$APP_DIR/SwiftBar-Skripte"
SWIFTBAR_DATA_DIR="$HOME/Library/Application Support/SwiftBar/Plugins"  # gehoert SwiftBar selbst
LOGIN_COMMAND="$APP_DIR/Anmelden.command"
AGENT_LABEL="claude-nutzung.swiftbar-autostart"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"

step() { print; print -r -- "$1"; }
ok()   { print -r -- "   ✓ $1"; }
info() { print -r -- "   $1"; }
fail() {
  print
  print -r -- "   ✗ $1"
  [[ -n "${2:-}" ]] && print -r -- "   $2"
  exit 1
}

find_claude() {
  local p
  for p in "${CLAUDE_BIN:-}" "$HOME/.local/bin/claude" "$HOME/.claude/local/claude" \
           /opt/homebrew/bin/claude /usr/local/bin/claude; do
    [[ -n "$p" && -x "$p" ]] && { print -r -- "$p"; return 0; }
  done
  p=$(/bin/zsh -lc 'command -v claude' 2>/dev/null)
  [[ -n "$p" && -x "$p" ]] && { print -r -- "$p"; return 0; }
  return 1
}

find_swiftbar() {
  local p
  for p in /Applications/SwiftBar.app "$HOME/Applications/SwiftBar.app"; do
    [[ -d "$p" ]] && { print -r -- "$p"; return 0; }
  done
  p=$(/usr/bin/mdfind "kMDItemCFBundleIdentifier == '$SWIFTBAR_ID'" 2>/dev/null | head -1)
  [[ -n "$p" && -d "$p" ]] && { print -r -- "$p"; return 0; }
  return 1
}

logged_in() { "$CLAUDE" auth status 2>/dev/null | /usr/bin/grep -q '"loggedIn": *true'; }

print "Claude Usage Bar fuer macOS"
print "Zeigt Session- und Wochenlimit von Claude in der Menueleiste."

# ---------------------------------------------------------------- 1. Pruefungen
step "1/6  Voraussetzungen pruefen"
[[ "$(uname -s)" == "Darwin" ]] || fail "Dieser Installer ist nur fuer macOS." "Fuer Windows: install.ps1 im Repository."
os_major=$(/usr/bin/sw_vers -productVersion | cut -d. -f1)
(( os_major >= 12 )) || fail "macOS ist zu alt (benoetigt wird macOS 12 oder neuer)."
ok "macOS $(/usr/bin/sw_vers -productVersion)"

TMP=$(/usr/bin/mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Skript neben diesem Installer (lokale Kopie des Repos) oder von GitHub laden
SELF="${(%):-%x}"
PLUGIN_SRC=""
if [[ -n "$SELF" && -f "${SELF:A:h}/$PLUGIN_NAME" ]]; then
  PLUGIN_SRC="${SELF:A:h}/$PLUGIN_NAME"
  ok "Skript aus der lokalen Kopie des Repositorys."
else
  /usr/bin/curl -fsSL -m 60 -o "$TMP/$PLUGIN_NAME" "$REPO_RAW/$PLUGIN_NAME" \
    || fail "Das Skript konnte nicht von GitHub geladen werden." "Besteht eine Internetverbindung?"
  PLUGIN_SRC="$TMP/$PLUGIN_NAME"
  ok "Skript von GitHub geladen."
fi

# ------------------------------------------------------------- 2. Claude Code
step "2/6  Claude Code (fuer die Anmeldung)"
if CLAUDE=$(find_claude); then
  ok "Claude Code gefunden: $CLAUDE"
else
  info "Claude Code (Kommandozeile) fehlt und wird von claude.ai installiert …"
  /usr/bin/curl -fsSL https://claude.ai/install.sh | /bin/bash >/dev/null 2>&1 \
    || fail "Die Installation von Claude Code ist fehlgeschlagen."
  CLAUDE=$(find_claude) || fail "Claude Code wurde nach der Installation nicht gefunden."
  ok "Claude Code installiert: $CLAUDE"
fi

# ---------------------------------------------------------------- 3. SwiftBar
step "3/6  SwiftBar (zeigt den Text in der Menueleiste an)"
if SWIFTBAR_APP=$(find_swiftbar); then
  ok "SwiftBar ist bereits installiert."
else
  info "SwiftBar wird von github.com/swiftbar geladen (ca. 3 MB) …"
  /usr/bin/curl -fsSL -m 180 -o "$TMP/SwiftBar.zip" "$SWIFTBAR_URL" \
    || fail "Der Download von SwiftBar ist fehlgeschlagen." "Besteht eine Internetverbindung?"
  /usr/bin/ditto -x -k "$TMP/SwiftBar.zip" "$TMP" || fail "SwiftBar konnte nicht entpackt werden."
  team=$(/usr/bin/codesign -dv "$TMP/SwiftBar.app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
  if [[ "$team" != "$SWIFTBAR_TEAM" ]] \
     || ! /usr/bin/codesign --verify --deep --strict "$TMP/SwiftBar.app" 2>/dev/null \
     || ! /usr/sbin/spctl --assess --type execute "$TMP/SwiftBar.app" 2>/dev/null; then
    fail "Die Signatur von SwiftBar stimmt nicht. Es wurde nichts installiert."
  fi
  if [[ -w /Applications ]]; then
    SWIFTBAR_APP="/Applications/SwiftBar.app"
  else
    mkdir -p "$HOME/Applications"
    SWIFTBAR_APP="$HOME/Applications/SwiftBar.app"
  fi
  /usr/bin/ditto "$TMP/SwiftBar.app" "$SWIFTBAR_APP" || fail "SwiftBar konnte nicht kopiert werden."
  mkdir -p "$APP_DIR" && : > "$APP_DIR/.swiftbar-von-uns"   # fuer die Deinstallation
  ok "SwiftBar installiert (Signatur geprueft): $SWIFTBAR_APP"
fi

# ------------------------------------------------------------------ 4. Skript
step "4/6  Anzeige einrichten"
mkdir -p "$APP_DIR"
DIR_CHANGED=0
PLUGIN_DIR=$(/usr/bin/defaults read "$SWIFTBAR_ID" PluginDirectory 2>/dev/null)
if [[ "$PLUGIN_DIR" == "$SWIFTBAR_DATA_DIR" ]]; then
  # Diesen Ordner nutzt SwiftBar fuer eigene Daten; umziehen, sofern dort keine fremden Skripte liegen
  foreign=("$PLUGIN_DIR"/*(N.))
  foreign=(${foreign:#*/claude-nutzung.*})
  if (( ${#foreign} == 0 )); then
    rm -f "$PLUGIN_DIR"/claude-nutzung.*(N.)
    PLUGIN_DIR=""
  fi
fi
if [[ -z "$PLUGIN_DIR" || ! -d "$PLUGIN_DIR" ]]; then
  PLUGIN_DIR="$DEFAULT_PLUGIN_DIR"
  mkdir -p "$PLUGIN_DIR"
  /usr/bin/defaults write "$SWIFTBAR_ID" PluginDirectory -string "$PLUGIN_DIR"
  DIR_CHANGED=1
fi
rm -f "$PLUGIN_DIR"/claude-nutzung.*(N.)     # aeltere Fassungen entfernen
cp "$PLUGIN_SRC" "$PLUGIN_DIR/$PLUGIN_NAME" || fail "Das Skript konnte nicht kopiert werden."
chmod +x "$PLUGIN_DIR/$PLUGIN_NAME"
/usr/bin/xattr -d com.apple.quarantine "$PLUGIN_DIR/$PLUGIN_NAME" 2>/dev/null
ok "Skript abgelegt: $PLUGIN_DIR/$PLUGIN_NAME"

# Anmelde-Fenster (wird auch vom Menuepunkt "Jetzt anmelden" geoeffnet)
cat > "$LOGIN_COMMAND" <<'EOF'
#!/bin/zsh
# Claude Usage Bar: Anmeldung bei Claude Code (gilt jeweils 30 Tage)
for p in "$HOME/.local/bin/claude" "$HOME/.claude/local/claude" /opt/homebrew/bin/claude /usr/local/bin/claude; do
  [[ -x "$p" ]] && { CLAUDE="$p"; break; }
done
: ${CLAUDE:=$(/bin/zsh -lc 'command -v claude' 2>/dev/null)}
clear
print "Anmeldung fuer die Claude-Anzeige in der Menueleiste"
print "Im Browser mit dem Claude-Konto anmelden und auf \"Autorisieren\" klicken."
print "Zeigt die Seite danach einen Code, diesen hier einfuegen und Enter druecken."
print
"$CLAUDE" auth login --claudeai
/usr/bin/open -g "swiftbar://refreshallplugins" 2>/dev/null
print
print "Fertig. Dieses Fenster kann geschlossen werden."
EOF
chmod +x "$LOGIN_COMMAND"

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/open</string>
    <string>-g</string>
    <string>-a</string>
    <string>$SWIFTBAR_APP</string>
  </array>
  <key>RunAtLoad</key><true/>
</dict>
</plist>
EOF
/bin/launchctl bootout "gui/$UID/$AGENT_LABEL" 2>/dev/null
/bin/launchctl bootstrap "gui/$UID" "$AGENT_PLIST" 2>/dev/null
ok "Autostart eingerichtet (startet nach jeder Anmeldung am Mac)."

# --------------------------------------------------------------- 5. Anmeldung
step "5/6  Anmeldung bei Claude Code"
LOGIN_PENDING=0
if logged_in; then
  ok "Bereits angemeldet."
elif [[ -t 0 && -t 1 ]]; then
  info "Gleich oeffnet sich der Browser. Dort mit dem Claude-Konto anmelden."
  "$CLAUDE" auth login --claudeai
  logged_in && ok "Angemeldet." || LOGIN_PENDING=1
else
  LOGIN_PENDING=1
fi
if (( LOGIN_PENDING )); then
  /usr/bin/open "$LOGIN_COMMAND" 2>/dev/null
  info "Noch nicht angemeldet: Ein Terminal-Fenster zur Anmeldung wurde geoeffnet."
  info "Darin den Schritten folgen (Browser, \"Autorisieren\", ggf. Code einfuegen)."
fi

# ------------------------------------------------------------- 6. Start + Test
step "6/6  Starten und testen"
if /usr/bin/pgrep -x SwiftBar >/dev/null && (( DIR_CHANGED )); then
  /usr/bin/pkill -x SwiftBar      # neu starten, damit der neue Skript-Ordner gilt
  sleep 2
fi
if /usr/bin/pgrep -x SwiftBar >/dev/null; then
  /usr/bin/open -g "swiftbar://refreshallplugins" 2>/dev/null
else
  /usr/bin/open -g -a "$SWIFTBAR_APP" || fail "SwiftBar konnte nicht gestartet werden."
fi

if (( LOGIN_PENDING )); then
  print
  print "INSTALLIERT, ANMELDUNG AUSSTEHEND"
  print "In der Menueleiste steht \"Claude: anmelden\", bis die Anmeldung im Terminal-Fenster"
  print "abgeschlossen ist. Danach erscheinen die Zahlen automatisch (S = Session, W = Woche)."
  exit 0
fi

first_line=$("$PLUGIN_DIR/$PLUGIN_NAME" 2>/dev/null | head -1)
shown=${first_line%% |*}
if [[ "$shown" == S\ * ]]; then
  ok "Abfrage funktioniert. In der Menueleiste steht jetzt:  $shown"
  print
  print "FERTIG.  S = Session-Limit (5 Stunden), W = Wochenlimit."
  print "Ein Klick auf die Anzeige zeigt Details und Reset-Zeiten."
  print "Ist nichts zu sehen, ist die Menueleiste zu voll: ein anderes Symbol"
  print "mit gedrueckter Cmd-Taste aus der Leiste ziehen."
  exit 0
fi
fail "Die Anzeige ist eingerichtet, aber die Abfrage liefert keine Zahlen (Anzeige: ${shown:-leer})." \
     "Hat das Claude-Konto ein Abo (Pro, Max, Team)? Details: Klick auf die Anzeige in der Menueleiste."

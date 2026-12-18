#!/usr/bin/osascript -l JavaScript
// <swiftbar.title>Claude-Nutzung</swiftbar.title>
// <swiftbar.desc>Zeigt Session- und Wochenlimit von Claude in der Menüleiste.</swiftbar.desc>
// Quelle: https://github.com/erueffer96/claude-usage-bar
// <swiftbar.hideAbout>true</swiftbar.hideAbout>
// <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
// <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
// <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
//
// Der Dateiname bestimmt den Takt: "5m" = alle 5 Minuten.
// Anthropic sperrt die Abfrage bei zu vielen Aufrufen (Fehler 429). Deshalb fragt
// das Skript höchstens alle 3 Minuten wirklich an und legt nach einer Sperre
// eine wachsende Pause ein. Dazwischen zeigt es den letzten Stand.
//
// Das Skript braucht nur macOS-Bordmittel (kein Python, kein Homebrew).
// Es liest das Anmelde-Token von Claude Code aus dem Schlüsselbund und fragt
// damit die Nutzung ab. Die Schnittstelle ist nicht offiziell dokumentiert und
// kann sich ändern. Das Token verlässt den Mac nur in Richtung api.anthropic.com.

ObjC.import('Foundation');

const KEYCHAIN_SERVICE = 'Claude Code-credentials';
const USAGE_URL = 'https://api.anthropic.com/api/oauth/usage';
const HOME = ObjC.unwrap($.NSHomeDirectory());
const CACHE_DIR = HOME + '/Library/Caches/claude-nutzung';
const CACHE_FILE = CACHE_DIR + '/letzter-stand.json';
const RENEW_STAMP = CACHE_DIR + '/letzte-erneuerung';
const STATE_FILE = CACHE_DIR + '/zustand.json';
const RENEW_PAUSE = 20 * 60; // frühestens alle 20 Minuten ein Erneuerungsversuch
const MIN_INTERVAL = 180;    // so viele Sekunden gilt ein Stand als frisch
const STALE_AFTER = 15 * 60; // erst ab diesem Alter erscheint ⚠ in der Leiste
const BACKOFF_START = 5 * 60;  // Pause nach der ersten Sperre
const BACKOFF_MAX = 30 * 60;   // längste Pause bei anhaltender Sperre
const CLAUDE_PATHS = [
  HOME + '/.local/bin/claude',
  HOME + '/.claude/local/claude',
  '/opt/homebrew/bin/claude',
  '/usr/local/bin/claude',
];

const WARN_AT = 70;  // ab hier orange
const ALARM_AT = 90; // ab hier rot
const ORANGE = '#C76A00,#FFB340'; // hell,dunkel
const RED = '#C4001A,#FF6B6B';
const WEEKDAYS = ['So.', 'Mo.', 'Di.', 'Mi.', 'Do.', 'Fr.', 'Sa.'];
const FOOTER = [
  'Jetzt aktualisieren | refresh=true',
  'Nutzung bei Claude öffnen | href=https://claude.ai/settings/usage',
];

const app = Application.currentApplication();
app.includeStandardAdditions = true;

function sh(cmd) {
  return app.doShellScript(cmd, { alteringLineEndings: false });
}

function q(s) {
  return "'" + String(s).replace(/'/g, "'\\''") + "'";
}

function now() {
  return Date.now() / 1000;
}

function readFile(path) {
  const s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  return s.isNil() ? null : ObjC.unwrap(s);
}

function writeFile(path, text) {
  $.NSFileManager.defaultManager.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(
    CACHE_DIR, true, $(), null);
  $(text).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
}

function exists(path) {
  return $.NSFileManager.defaultManager.fileExistsAtPath(path);
}

// Die Anmeldung von Claude Code gilt 30 Tage und lässt sich nicht automatisch
// verlängern. Hier steht, wann sie endet (0 = unbekannt).
let loginExpiry = 0;
const LOGIN_WARN = 3 * 86400; // so viele Sekunden vorher erscheint der Hinweis im Menü
const LOGIN_ALARM = 2 * 86400; // so viele Sekunden vorher erscheint ⚠ in der Leiste

// Menüpunkt, der die Anmeldung in einem Terminal-Fenster startet. Bevorzugt das
// vom Installer angelegte Anmelden.command, das die Anzeige danach neu lädt.
const LOGIN_COMMAND = HOME + '/Library/Application Support/Claude-Nutzung/Anmelden.command';
function loginItem(label) {
  if (exists(LOGIN_COMMAND)) {
    return [label + ' | bash=/usr/bin/open param1=' + JSON.stringify(LOGIN_COMMAND) + ' terminal=false'];
  }
  const claude = findClaude();
  if (!claude) return [];
  return [label + ' | bash=' + JSON.stringify(claude) +
          ' param1=auth param2=login param3=--claudeai terminal=true refresh=true'];
}

// Ablaufzeit des Tokens in Sekunden; null = keine gültige Anmeldung.
function tokenExpiry() {
  let raw;
  try {
    raw = sh('/usr/bin/security find-generic-password -s ' + q(KEYCHAIN_SERVICE) + ' -w 2>/dev/null');
  } catch (e) {
    return null;
  }
  try {
    const oauth = JSON.parse(raw).claudeAiOauth;
    if (!oauth || !oauth.accessToken) return null;
    loginExpiry = (oauth.refreshTokenExpiresAt || 0) / 1000;
    if (loginExpiry && loginExpiry < now()) return null; // Anmeldung abgelaufen
    return (oauth.expiresAt || 0) / 1000;
  } catch (e) {
    return null;
  }
}

// Fragt die Nutzung ab. Das Token bleibt in der Shell und taucht in keiner
// Befehlszeile auf (curl bekommt es über die Standardeingabe).
function fetchUsage() {
  const script = [
    'T=$(/usr/bin/security find-generic-password -s ' + q(KEYCHAIN_SERVICE) + ' -w 2>/dev/null' +
      ' | /usr/bin/plutil -extract claudeAiOauth.accessToken raw -o - - 2>/dev/null)',
    '[ -n "$T" ] || { printf "\\n001"; exit 0; }',
    'printf \'header = "Authorization: Bearer %s"\\n\' "$T" | /usr/bin/curl -sS -m 15 --config -' +
      " -H 'anthropic-beta: oauth-2025-04-20' -H 'Accept: application/json'" +
      " -A 'claude-nutzung-menubar/1.0' -w '\\n%{http_code}' " + q(USAGE_URL) +
      ' 2>/dev/null || printf "\\n000"',
  ].join('\n');
  let out;
  try {
    out = sh(script);
  } catch (e) {
    return { status: 0, data: null };
  }
  const cut = out.lastIndexOf('\n');
  const status = parseInt(out.slice(cut + 1), 10) || 0;
  let data = null;
  if (status === 200) {
    try { data = JSON.parse(out.slice(0, cut)); } catch (e) { data = null; }
  }
  return { status: status, data: data };
}

function findClaude() {
  for (const p of CLAUDE_PATHS) {
    if (exists(p)) return p;
  }
  try {
    const p = sh('/bin/zsh -lc ' + q('command -v claude') + ' 2>/dev/null').trim();
    if (p && p.charAt(0) === '/' && exists(p)) return p;
  } catch (e) { /* nicht gefunden */ }
  return null;
}

// Lässt Claude Code das Token erneuern. Das kostet eine winzige Anfrage an das
// kleinste Modell und läuft höchstens alle 20 Minuten.
function renewToken() {
  const last = parseFloat(readFile(RENEW_STAMP) || '0') || 0;
  if (now() - last < RENEW_PAUSE) return false;
  writeFile(RENEW_STAMP, String(Math.floor(now())));
  const claude = findClaude();
  if (!claude) return false;
  try {
    // Claude Code findet seine Anmeldung nur, wenn der Benutzername gesetzt ist.
    sh('export USER="${USER:-$(/usr/bin/id -un)}"; export LOGNAME="${LOGNAME:-$USER}"; ' +
       'cd ' + q(CACHE_DIR) + ' && /usr/bin/perl -e ' + q('alarm 90; exec @ARGV') + ' ' + q(claude) +
       ' -p ' + q('Antworte nur mit: ok') + ' --model haiku --no-session-persistence' +
       ' </dev/null >/dev/null 2>&1; true');
  } catch (e) {
    return false;
  }
  return true;
}

function parseLimits(data) {
  let session = null, week = null;
  const extra = [];
  for (const lim of (data.limits || [])) {
    const entry = { percent: lim.percent, resetsAt: lim.resets_at };
    if (lim.kind === 'session') {
      entry.label = 'Session (5 Std.)';
      session = entry;
    } else if (lim.kind === 'weekly_all') {
      entry.label = 'Woche (alle Modelle)';
      week = entry;
    } else {
      const scope = lim.scope || {};
      const name = (scope.model && scope.model.display_name) || scope.surface || lim.kind || 'weiteres Limit';
      entry.label = (lim.group === 'weekly' ? 'Woche' : 'Limit') + ' (nur ' + name + ')';
      extra.push(entry);
    }
  }
  // Rückfall auf die älteren Felder
  if (!session && data.five_hour) {
    session = { label: 'Session (5 Std.)', percent: data.five_hour.utilization, resetsAt: data.five_hour.resets_at };
  }
  if (!week && data.seven_day) {
    week = { label: 'Woche (alle Modelle)', percent: data.seven_day.utilization, resetsAt: data.seven_day.resets_at };
  }
  return [session, week].concat(extra);
}

function pct(entry) {
  if (!entry || entry.percent === null || entry.percent === undefined) return null;
  const p = Math.round(Number(entry.percent));
  return isNaN(p) ? null : p;
}

function pad(n) {
  return (n < 10 ? '0' : '') + n;
}

function fmtReset(iso) {
  if (!iso) return null;
  // Sekundenbruchteile auf drei Stellen kürzen, damit das Datum sicher lesbar ist
  const dt = new Date(String(iso).replace(/(\.\d{3})\d+/, '$1'));
  if (isNaN(dt.getTime())) return null;
  const today = new Date();
  const tomorrow = new Date(today.getTime() + 86400000);
  let day;
  if (dt.toDateString() === today.toDateString()) day = 'heute';
  else if (dt.toDateString() === tomorrow.toDateString()) day = 'morgen';
  else day = WEEKDAYS[dt.getDay()] + ' ' + pad(dt.getDate()) + '.' + pad(dt.getMonth() + 1) + '.';
  let text = day + ', ' + pad(dt.getHours()) + ':' + pad(dt.getMinutes()) + ' Uhr';
  const mins = Math.floor((dt.getTime() - today.getTime()) / 60000);
  if (mins > 0) {
    const d = Math.floor(mins / 1440), h = Math.floor((mins % 1440) / 60), m = mins % 60;
    if (d) text += ' (in ' + d + ' T. ' + h + ' Std.)';
    else if (h) text += ' (in ' + h + ' Std. ' + m + ' Min.)';
    else text += ' (in ' + m + ' Min.)';
  }
  return text;
}

function bar(p) {
  const width = 20;
  const filled = Math.max(0, Math.min(width, Math.round(p / 100 * width)));
  return '█'.repeat(filled) + '░'.repeat(width - filled);
}

function colorFor(p) {
  if (p === null) return '';
  if (p >= ALARM_AT) return ' color=' + RED;
  if (p >= WARN_AT) return ' color=' + ORANGE;
  return '';
}

function render(data, fetchedAt, problem) {
  const limits = parseLimits(data);
  const ps = pct(limits[0]), pw = pct(limits[1]);
  let title = 'S ' + (ps === null ? '–' : ps + '%') + ' · W ' + (pw === null ? '–' : pw + '%');
  const stale = now() - fetchedAt > STALE_AFTER;
  if (problem && stale) title += ' ⚠';
  const loginLeft = loginExpiry ? loginExpiry - now() : Infinity;
  if (loginLeft < LOGIN_ALARM && !(problem && stale)) title += ' ⚠';
  const worst = Math.max(ps === null ? 0 : ps, pw === null ? 0 : pw);
  const out = [title + ' |' + colorFor(worst), '---'];
  for (const entry of limits) {
    const p = pct(entry);
    if (p === null) continue;
    out.push(entry.label + ': ' + p + ' % |' + colorFor(p));
    out.push(bar(p) + ' | font=Menlo size=11' + colorFor(p));
    const reset = fmtReset(entry.resetsAt);
    if (reset) out.push('Reset ' + reset + ' | size=12');
    out.push('---');
  }
  const spend = data.extra_usage || {};
  if (spend.is_enabled && spend.used_credits !== null && spend.used_credits !== undefined) {
    const amount = Number(spend.used_credits).toFixed(spend.decimal_places || 2).replace('.', ',');
    out.push('Zusatznutzung: ' + amount + ' ' + (spend.currency || '') + ' | size=12');
    out.push('---');
  }
  if (problem) out.push((stale ? '⚠ ' : '') + problem + ' | size=12');
  out.push('Stand: ' + clock(fetchedAt) + ' Uhr | size=12');
  if (loginLeft < LOGIN_WARN) {
    const d = new Date(loginExpiry * 1000);
    out.push('---');
    out.push('Die Anmeldung endet am ' + pad(d.getDate()) + '.' + pad(d.getMonth() + 1) + '. um ' +
             clock(loginExpiry) + ' Uhr. | size=12');
    loginItem('Jetzt neu anmelden (gilt wieder 30 Tage)').forEach(function (l) { out.push(l); });
    out.push('---');
  }
  return out.concat(FOOTER).join('\n');
}

function renderFailure(lines, needsLogin) {
  const out = [needsLogin ? 'Claude: anmelden ⚠' : 'Claude ⚠', '---'];
  for (const line of lines) out.push(line + ' | size=12');
  if (needsLogin) loginItem('Jetzt anmelden').forEach(function (l) { out.push(l); });
  out.push('---');
  return out.concat(FOOTER).join('\n');
}

function readJson(path) {
  try { return JSON.parse(readFile(path)); } catch (e) { return null; }
}

function clock(ts) {
  const t = new Date(ts * 1000);
  return pad(t.getHours()) + ':' + pad(t.getMinutes());
}

function main() {
  const expiry = tokenExpiry();
  if (expiry === null) {
    return renderFailure([
      'Die Anmeldung von Claude Code fehlt oder ist abgelaufen.',
      'Sie gilt jeweils 30 Tage. Danach erscheinen die Zahlen von selbst.',
    ], true);
  }

  const cached = readJson(CACHE_FILE);
  const state = readJson(STATE_FILE) || {};
  const hasCache = !!(cached && cached.data);

  // Frischer Stand vorhanden: nicht erneut anfragen (schont das Abfrage-Limit).
  if (hasCache && now() - cached.fetchedAt < MIN_INTERVAL) {
    return render(cached.data, cached.fetchedAt, null);
  }

  let problem = null;
  let authFailed = false;
  if (state.blockedUntil && now() < state.blockedUntil) {
    problem = 'Anthropic begrenzt gerade die Abfragen. Nächster Versuch um ' + clock(state.blockedUntil) + ' Uhr.';
  } else {
    if (expiry && expiry < now() + 60) renewToken();
    let res = fetchUsage();
    // Direkt nach dem Aufwachen ist das Netz oft noch nicht da: bis zu drei
    // weitere Versuche über gut 20 Sekunden, bevor der letzte Stand gezeigt wird.
    for (const wait of [4, 8, 12]) {
      if (res.status !== 0) break;
      delay(wait);
      res = fetchUsage();
    }
    if (res.status === 401 || res.status === 403) {
      if (renewToken()) res = fetchUsage();
    }
    if (res.status === 200 && res.data) {
      writeFile(CACHE_FILE, JSON.stringify({ data: res.data, fetchedAt: now() }));
      if (state.backoff) writeFile(STATE_FILE, JSON.stringify({}));
      return render(res.data, now(), null);
    }
    if (res.status === 429) {
      const backoff = Math.min(Math.max((state.backoff || 0) * 2, BACKOFF_START), BACKOFF_MAX);
      const until = now() + backoff;
      writeFile(STATE_FILE, JSON.stringify({ backoff: backoff, blockedUntil: until }));
      problem = 'Anthropic begrenzt gerade die Abfragen. Nächster Versuch um ' + clock(until) + ' Uhr.';
    } else if (res.status === 401 || res.status === 403) {
      authFailed = true;
      problem = 'Die Anmeldung wurde abgelehnt. Bitte neu anmelden.';
    } else if (res.status === 0) {
      problem = 'Keine Verbindung. Angezeigt wird der letzte Stand.';
    } else {
      problem = 'Abfrage fehlgeschlagen (Code ' + res.status + '). Angezeigt wird der letzte Stand.';
    }
  }

  if (hasCache && !authFailed) return render(cached.data, cached.fetchedAt, problem);
  return renderFailure([problem], authFailed);
}

function run() {
  try {
    return main();
  } catch (e) { // nie ohne Ausgabe enden, sonst verschwindet der Eintrag
    return 'Claude ⚠\n---\nFehler im Skript: ' + String(e).slice(0, 80).replace(/\|/g, '/') + ' | size=12';
  }
}

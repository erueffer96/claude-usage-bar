# Claude Usage Bar

Zeigt dein Claude-Nutzungslimit direkt in der Windows-Taskleiste – an der Stelle des Wetter-Widgets.
*Shows your Claude usage limits right in the Windows taskbar (English summary below).*

![Claude Usage Bar in der Taskleiste](docs/screenshot.png)

- **Batterie** = noch übriges Wochenlimit (27 % genutzt → 73 % voll; gelb ab 70 %, rot ab 90 % Verbrauch)
- **Sitzung** = Verbrauch im aktuellen 5-Stunden-Fenster, **Woche** = Verbrauch im 7-Tage-Fenster
- **Klick** öffnet Details mit Reset-Zeiten, **Rechtsklick** das Menü (Aktualisieren, Neu anmelden, Beenden)
- Aktualisiert sich alle 5 Minuten, passt sich an Dark/Light Mode an, startet automatisch mit Windows
- **Keine Tokens eingeben:** nutzt die vorhandene Anmeldung von Claude Code und erneuert sie selbst

## Installation mit Claude (empfohlen)

Kopiere den Link zu diesem Repository in **Claude Code** (Terminal, Desktop-App „Code“ oder IDE) und schreib dazu:

> Installiere mir das: https://github.com/erueffer96/claude-usage-bar

Claude liest den Installer und führt ihn aus. Fertig.

> Hinweis: Der normale Claude-Chat im Browser kann nichts auf deinem PC installieren – dafür braucht es Claude Code.

## Installation von Hand

PowerShell öffnen und einfügen:

```powershell
irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/install.ps1 | iex
```

Oder Repository herunterladen und `install.ps1` ausführen:

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1
```

Beim ersten Start ohne vorhandene Claude-Code-Anmeldung öffnet sich einmal ein Anmeldefenster – im Browser mit dem Claude-Konto bestätigen, danach läuft alles automatisch.

## Deinstallation

```powershell
irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/uninstall.ps1 | iex
```

Entfernt Programm und Autostart und blendet das Wetter wieder ein. Deine Claude-Code-Anmeldung bleibt erhalten.

## Voraussetzungen

- Windows 10 (Taskleiste unten) – darauf entwickelt und getestet. Bei senkrechter Taskleiste erscheint das Widget als Symbol im Infobereich; Windows 11 ist ungetestet.
- [Claude Code](https://claude.com/claude-code) installiert (auch die in der Claude-Desktop-App enthaltene Version wird gefunden)
- Ein Claude-Abo (Pro/Max/Team) – die Limits gibt es nur für Abo-Konten
- Keine Admin-Rechte nötig

## So funktioniert es

| Datei | Zweck |
|---|---|
| `install.ps1` | kopiert nach `%LOCALAPPDATA%\ClaudeUsageWidget`, baut das Startprogramm, legt den Autostart an |
| `src/widget.ps1` | Abruf alle 5 Minuten, Token-Erneuerung, Detailfenster, Menü |
| `src/band.cs` | das transparente Element in der Taskleiste (Batterie und Zahlen) |
| `src/launcher.cs` | kleines Startprogramm: wartet auf die Taskleiste und startet das Widget unsichtbar |
| `uninstall.ps1` | entfernt alles wieder |

- Liest die Anmeldung aus `%USERPROFILE%\.claude\.credentials.json` (dieselbe Datei, die Claude Code nutzt).
- Fragt `https://api.anthropic.com/api/oauth/usage` ab – dieselben Werte, die `/usage` in Claude Code zeigt.
- Läuft das Zugangstoken ab, erneuert das Widget es und schreibt es in dieselbe Datei zurück.
- Daten gehen nur an Anthropic, nirgendwo sonst hin. Fehler landen in `%LOCALAPPDATA%\ClaudeUsageWidget\widget.log`.
- **Alle 30 Tage** verlangt Anthropic eine neue Anmeldung. Das Widget öffnet dann selbst das Anmeldefenster – ein Klick im Browser genügt.

## Bekannte Einschränkungen

- Inoffizielles Projekt, nicht von Anthropic. Der Nutzungs-Endpunkt ist nicht öffentlich dokumentiert und kann sich ändern.
- Das Windows-Wetter-Widget wird ausgeblendet, solange die Bar läuft.

---

## English summary

A tiny Windows taskbar widget that shows your Claude subscription limits (5-hour session and weekly) in place of the weather widget. It reuses Claude Code's existing login, refreshes the token on its own and updates every 5 minutes – no API keys to paste.

**Install with Claude:** paste this repo's link into Claude Code and say *"install this"*.
**Install manually:** `irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/install.ps1 | iex`
**Uninstall:** `irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/uninstall.ps1 | iex`

Windows 10 (horizontal taskbar); falls back to a tray icon elsewhere. Requires Claude Code and a Claude subscription. Unofficial, not affiliated with Anthropic.

## Lizenz

MIT – siehe [LICENSE](LICENSE).

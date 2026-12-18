# Claude Usage Bar - Installer
#
# Lokal:    powershell -ExecutionPolicy Bypass -File install.ps1
# Online:   irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/install.ps1 | iex
#
# Installiert nach %LOCALAPPDATA%\ClaudeUsageWidget, richtet den Autostart ein und startet das Widget.
# Keine Admin-Rechte noetig. Deinstallation: uninstall.ps1

$ErrorActionPreference = 'Stop'
$Repo   = 'erueffer96/claude-usage-bar'
$Branch = 'main'
$Dest   = Join-Path $env:LOCALAPPDATA 'ClaudeUsageWidget'
$Lnk    = Join-Path ([Environment]::GetFolderPath('Startup')) 'Claude Usage Widget.lnk'

function Say($msg, $color = 'Gray') { Write-Host $msg -ForegroundColor $color }

Say ''
Say 'Claude Usage Bar wird installiert ...' 'Cyan'

if ([Environment]::OSVersion.Platform -ne 'Win32NT') { throw 'Claude Usage Bar laeuft nur unter Windows.' }

# 1) Quelldateien finden (neben diesem Skript) oder von GitHub laden
$tmp = $null
$src = $null
if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'src\widget.ps1'))) {
  $src = Join-Path $PSScriptRoot 'src'
} else {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $tmp = Join-Path $env:TEMP ('claude-usage-bar-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Force $tmp | Out-Null
  $zip = Join-Path $tmp 'repo.zip'
  Say "Lade Dateien von github.com/$Repo ..."
  Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile $zip
  Expand-Archive -Path $zip -DestinationPath $tmp -Force
  $src = Get-ChildItem $tmp -Directory | ForEach-Object { Join-Path $_.FullName 'src' } | Where-Object { Test-Path (Join-Path $_ 'widget.ps1') } | Select-Object -First 1
  if (-not $src) { throw 'Download unvollstaendig: src\widget.ps1 nicht gefunden.' }
}

# 2) Laufende Instanz beenden
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -and $_.CommandLine -like "*$Dest*" } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500

# 3) Dateien kopieren
New-Item -ItemType Directory -Force $Dest | Out-Null
foreach ($f in 'widget.ps1', 'band.cs', 'launcher.cs') {
  $text = [IO.File]::ReadAllText((Join-Path $src $f), [Text.Encoding]::UTF8)
  # PowerShell 5.1 braucht UTF-8 mit BOM fuer Umlaute
  [IO.File]::WriteAllText((Join-Path $Dest $f), $text, (New-Object Text.UTF8Encoding $true))
}
Remove-Item (Join-Path $Dest 'start.vbs') -ErrorAction SilentlyContinue   # Altlast frueherer Versionen

# 4) Startprogramm bauen (kleines Windows-Programm ohne Konsolenfenster)
$exe = Join-Path $Dest 'ClaudeUsageWidget.exe'
Remove-Item $exe -Force -ErrorAction SilentlyContinue
Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $Dest 'launcher.cs'))) -OutputAssembly $exe -OutputType WindowsApplication

# 5) Autostart einrichten
$ws = New-Object -ComObject WScript.Shell
$sc = $ws.CreateShortcut($Lnk)
$sc.TargetPath = $exe
$sc.WorkingDirectory = $Dest
$sc.Description = 'Claude Usage Bar'
$sc.Save()

# 6) Voraussetzungen pruefen
$hasCreds = Test-Path (Join-Path $env:USERPROFILE '.claude\.credentials.json')
$hasClaude = [bool](Get-Command claude.exe, claude.cmd -ErrorAction SilentlyContinue) -or
             (Test-Path "$env:USERPROFILE\.local\bin\claude.exe") -or
             [bool](Get-ChildItem "$env:LOCALAPPDATA\Claude-Data\*\claude-code\*\*\claude.exe" -ErrorAction SilentlyContinue)

# 7) Starten
Start-Process $exe

if ($tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

Say ''
Say 'Fertig! Claude Usage Bar ist installiert.' 'Green'
Say "  Ordner:    $Dest"
Say '  Autostart: eingerichtet (startet bei jeder Windows-Anmeldung)'
Say '  Das Widget erscheint in wenigen Sekunden in der Taskleiste.'
if (-not $hasClaude) {
  Say ''
  Say 'Hinweis: Claude Code wurde nicht gefunden. Das Widget nutzt die Anmeldung von Claude Code.' 'Yellow'
  Say 'Bitte Claude Code installieren: https://claude.com/claude-code' 'Yellow'
} elseif (-not $hasCreds) {
  Say ''
  Say 'Einmalige Anmeldung: Gleich oeffnet sich ein Fenster und dein Browser.' 'Yellow'
  Say 'Bestaetige dort mit deinem Claude-Konto - danach laeuft alles automatisch.' 'Yellow'
}
Say ''

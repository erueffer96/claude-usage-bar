# Claude Usage Widget - zeigt das Claude-Nutzungslimit direkt in der Windows-Taskleiste
# (an der Stelle des Wetter-Widgets). Liest die Anmeldung von Claude Code
# (~/.claude/.credentials.json), erneuert das Token selbst und fragt alle 5 Minuten
# /api/oauth/usage ab. Faellt auf ein Infobereich-Icon zurueck, wenn das Einbetten nicht klappt.

$ErrorActionPreference = 'Stop'

# Jeder unerwartete Abbruch landet in widget.log (nie als Dialog)
trap {
  try { Add-Content -Path (Join-Path $PSScriptRoot 'widget.log') -Encoding UTF8 -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  Abbruch: ' + $_.Exception.Message + ' @ Zeile ' + $_.InvocationInfo.ScriptLineNumber) } catch {}
  break
}

# Saubere Umgebung (falls aus einer Claude-Sitzung gestartet)
Get-ChildItem env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { [Environment]::SetEnvironmentVariable($_.Name, $null, 'Process') }

# Nur eine Instanz
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\ClaudeUsageWidget', [ref]$created)
if (-not $created) { exit }

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class CuwNative {
  [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
[CuwNative]::SetProcessDPIAware() | Out-Null
Add-Type -TypeDefinition (Get-Content (Join-Path $PSScriptRoot 'band.cs') -Raw -Encoding UTF8) -ReferencedAssemblies System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
# Keine Fehlerdialoge: Ausnahmen in Ereignissen nur protokollieren
[System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
[System.Windows.Forms.Application]::add_ThreadException({ param($s, $e) Write-Log ("Ausnahme: " + $e.Exception.Message) })
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$CredPath    = Join-Path $env:USERPROFILE '.claude\.credentials.json'
$IntervalMs  = 5 * 60 * 1000
$de          = [Globalization.CultureInfo]::GetCultureInfo('de-DE')

$script:usage        = $null
$script:lastUpdate   = $null
$script:lastError    = $null
$script:needLogin    = $false
$script:loginStarted = $false
$script:job          = $null

# ---------- Hilfsfunktionen ----------
$LogPath = Join-Path $PSScriptRoot 'widget.log'
function Write-Log([string]$msg) {
  try {
    if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 200KB) { Remove-Item $LogPath -Force }
    Add-Content -Path $LogPath -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  ' + $msg) -Encoding UTF8
  } catch {}
}

function Find-ClaudeExe {
  $c = Get-Command claude.exe, claude.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return $c.Source }
  $cands = @()
  $cands += @(Get-ChildItem "$env:USERPROFILE\.local\bin\claude.exe" -ErrorAction SilentlyContinue)
  $cands += @(Get-ChildItem "$env:LOCALAPPDATA\Claude-Data\*\claude-code\*\*\claude.exe" -ErrorAction SilentlyContinue)
  $cands += @(Get-ChildItem "$env:APPDATA\Claude\claude-code\*\claude.exe" -ErrorAction SilentlyContinue)
  $hit = $cands | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($hit) { return $hit.FullName }
  return $null
}

function Start-Login {
  $exe = Find-ClaudeExe
  if (-not $exe) {
    [System.Windows.Forms.MessageBox]::Show("Claude Code wurde nicht gefunden.`nBitte Claude Code installieren (claude.ai/code) und das Widget neu starten.", 'Claude Usage') | Out-Null
    return
  }
  $script:loginStarted = $true
  Write-Log "Starte Anmeldung: $exe"
  try { Start-Process -FilePath $exe -ArgumentList 'auth', 'login', '--claudeai' -WindowStyle Normal } catch { Write-Log "Login-Start fehlgeschlagen: $_" }
  $timer.Interval = 5000   # schneller pruefen, bis die Anmeldung da ist
}

# Abruf laeuft in einem eigenen Runspace, damit die Taskleiste nie blockiert
$FetchScript = {
  param($CredPath)
  $TokenUrl = 'https://platform.claude.com/v1/oauth/token'
  $UsageUrl = 'https://api.anthropic.com/api/oauth/usage'
  $ClientId = '9d1c250a-e61b-44d9-88ed-5944d1962f5e'
  $ErrorActionPreference = 'Stop'

  function Update-Token($j) {
    $o = $j.claudeAiOauth
    $body = @{ grant_type = 'refresh_token'; refresh_token = $o.refreshToken; client_id = $ClientId } | ConvertTo-Json
    $r = Invoke-RestMethod -Method Post -Uri $TokenUrl -Body $body -ContentType 'application/json' -TimeoutSec 20 -UserAgent 'claude-usage-widget'
    $o.accessToken = $r.access_token
    if ($r.refresh_token) { $o.refreshToken = $r.refresh_token }
    $o.expiresAt = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() + [int64]$r.expires_in * 1000)
    if ($r.refresh_token_expires_in -and $o.PSObject.Properties['refreshTokenExpiresAt']) {
      $o.refreshTokenExpiresAt = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() + [int64]$r.refresh_token_expires_in * 1000)
    }
    $tmp = "$CredPath.tmp"
    [IO.File]::WriteAllText($tmp, ($j | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding $false))
    Move-Item -Force $tmp $CredPath
    return $j
  }

  try {
    if (-not (Test-Path $CredPath)) { throw 'LOGIN' }
    $j = Get-Content $CredPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $j.claudeAiOauth -or -not $j.claudeAiOauth.refreshToken) { throw 'LOGIN' }
    if ([int64]$j.claudeAiOauth.expiresAt -lt ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() + 120000)) {
      try { $j = Update-Token $j } catch { throw 'LOGIN' }
    }
    $headers = @{ Authorization = "Bearer $($j.claudeAiOauth.accessToken)"; 'anthropic-beta' = 'oauth-2025-04-20' }
    try {
      $u = Invoke-RestMethod -Uri $UsageUrl -Headers $headers -TimeoutSec 20 -UserAgent 'claude-usage-widget'
    } catch {
      $code = $null; try { $code = [int]$_.Exception.Response.StatusCode } catch {}
      if ($code -ne 401) { throw }
      try { $j = Update-Token $j } catch { throw 'LOGIN' }
      $headers.Authorization = "Bearer $($j.claudeAiOauth.accessToken)"
      $u = Invoke-RestMethod -Uri $UsageUrl -Headers $headers -TimeoutSec 20 -UserAgent 'claude-usage-widget'
    }
    @{ ok = $true; usage = $u }
  } catch {
    @{ ok = $false; err = $_.Exception.Message }
  }
}

function Get-LevelColor([double]$p) {
  if ($p -ge 90) { return [Drawing.Color]::FromArgb(220, 60, 50) }
  if ($p -ge 70) { return [Drawing.Color]::FromArgb(230, 150, 30) }
  return [Drawing.Color]::FromArgb(217, 119, 87)   # Claude-Orange
}

function New-TextIcon([string]$text, [Drawing.Color]$bg) {
  $s = [System.Windows.Forms.SystemInformation]::SmallIconSize.Width
  $bmp = New-Object Drawing.Bitmap $s, $s
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'
  $g.TextRenderingHint = 'AntiAliasGridFit'
  $g.Clear([Drawing.Color]::Transparent)
  $r = [int]($s / 4)
  $path = New-Object Drawing.Drawing2D.GraphicsPath
  $path.AddArc(0, 0, $r, $r, 180, 90); $path.AddArc($s - $r - 1, 0, $r, $r, 270, 90)
  $path.AddArc($s - $r - 1, $s - $r - 1, $r, $r, 0, 90); $path.AddArc(0, $s - $r - 1, $r, $r, 90, 90)
  $path.CloseFigure()
  $g.FillPath((New-Object Drawing.SolidBrush $bg), $path)
  $size = $s * 0.72
  do {
    $font = New-Object Drawing.Font('Segoe UI', [float]$size, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $m = $g.MeasureString($text, $font, 1000, [Drawing.StringFormat]::GenericTypographic)
    $size -= 0.5
  } while ($m.Width -gt ($s - 1) -and $size -gt 5)
  $fmt = New-Object Drawing.StringFormat
  $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
  $rect = New-Object Drawing.RectangleF(0, 0.5, $s, $s)
  $g.DrawString($text, $font, [Drawing.Brushes]::White, $rect, $fmt)
  $g.Dispose()
  $h = $bmp.GetHicon()
  $icon = [Drawing.Icon]::FromHandle($h).Clone()
  [CuwNative]::DestroyIcon($h) | Out-Null
  $bmp.Dispose()
  return $icon
}

function Format-Reset($iso) {
  if (-not $iso) { return '' }
  $t = ([DateTimeOffset]::Parse($iso, [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime
  $diff = $t - (Get-Date)
  if ($diff.TotalMinutes -lt 1) { return 'Reset gleich' }
  if ($diff.TotalHours -lt 24) {
    $rel = if ($diff.TotalHours -ge 1) { '{0} Std. {1} Min.' -f [int][math]::Floor($diff.TotalHours), $diff.Minutes } else { '{0} Min.' -f [int][math]::Ceiling($diff.TotalMinutes) }
    return 'Reset um {0} (in {1})' -f $t.ToString('HH:mm'), $rel
  }
  return 'Reset ' + $t.ToString('ddd dd.MM., HH:mm', $de)
}

function Set-TrayText([string]$t) {
  if ($t.Length -gt 127) { $t = $t.Substring(0, 127) }
  # .NET Framework begrenzt NotifyIcon.Text auf 63 Zeichen - per Reflection auf 127 erweitern
  $f = [System.Windows.Forms.NotifyIcon].GetField('text', [Reflection.BindingFlags]'NonPublic,Instance')
  $f.SetValue($tray, $t)
  if ($tray.Visible) {
    $m = [System.Windows.Forms.NotifyIcon].GetMethod('UpdateIcon', [Reflection.BindingFlags]'NonPublic,Instance')
    $m.Invoke($tray, @($true)) | Out-Null
  }
}

$script:oldIcon = $null
function Set-TrayIcon($icon) {
  $tray.Icon = $icon
  if ($script:oldIcon) { $script:oldIcon.Dispose() }
  $script:oldIcon = $icon
}

# ---------- Aktualisieren ----------
function Start-Fetch {
  if ($script:job) { return }
  $ps = [powershell]::Create()
  $ps.AddScript($FetchScript.ToString()).AddArgument($CredPath) | Out-Null
  $script:job = @{ ps = $ps; ar = $ps.BeginInvoke() }
}

function Complete-Fetch {
  if (-not $script:job -or -not $script:job.ar.IsCompleted) { return }
  $res = $null
  try { $res = $script:job.ps.EndInvoke($script:job.ar) | Select-Object -First 1 } catch { $res = @{ ok = $false; err = $_.Exception.Message } }
  $script:job.ps.Dispose()
  $script:job = $null
  if (-not $res) { $res = @{ ok = $false; err = 'Keine Antwort' } }

  if ($res.ok) {
    $u = $res.usage
    $script:usage = $u
    $script:lastUpdate = Get-Date
    $script:lastError = $null
    $script:needLogin = $false
    $timer.Interval = $IntervalMs
    $p5 = if ($u.five_hour) { [double]$u.five_hour.utilization } else { 0 }
    $p7 = if ($u.seven_day) { [double]$u.seven_day.utilization } else { 0 }
    $band.P5 = $p5; $band.P7 = $p7; $band.Mode = 'ok'
    Set-TrayIcon (New-TextIcon ([string][int][math]::Round($p5)) (Get-LevelColor ([math]::Max($p5, $p7))))
    $tip = "Claude  |  5 Std.: {0}%  |  Woche: {1}%" -f [int][math]::Round($p5), [int][math]::Round($p7)
    if ($u.five_hour.resets_at) { $tip += "`n5 Std. " + (Format-Reset $u.five_hour.resets_at) }
    Set-TrayText $tip
    $tooltip.SetToolTip($band, $tip)
  } elseif ($res.err -eq 'LOGIN') {
    $script:needLogin = $true
    $band.Mode = 'login'
    Set-TrayIcon (New-TextIcon '?' ([Drawing.Color]::FromArgb(110, 110, 110)))
    Set-TrayText 'Claude Usage: Anmeldung nötig - klicken zum Anmelden'
    if (-not $script:loginStarted) { Start-Login }
  } else {
    $script:lastError = $res.err
    Write-Log "Fehler: $($res.err)"
    if (-not $script:usage) { $band.Mode = 'error' }
    Set-TrayIcon (New-TextIcon '!' ([Drawing.Color]::FromArgb(110, 110, 110)))
    Set-TrayText ('Claude Usage: Fehler - ' + $res.err)
    $timer.Interval = 60000   # bei Netzwerkfehler nach 1 Minute erneut
  }
  $band.Redraw()
  if ($popup.Visible) { Build-Popup }
}

# ---------- Popup ----------
$bgCol   = [Drawing.Color]::FromArgb(32, 32, 32)
$fgCol   = [Drawing.Color]::FromArgb(240, 240, 240)
$subCol  = [Drawing.Color]::FromArgb(160, 160, 160)
$trackCol = [Drawing.Color]::FromArgb(60, 60, 60)

$popup = New-Object System.Windows.Forms.Form
$popup.FormBorderStyle = 'None'
$popup.ShowInTaskbar = $false
$popup.TopMost = $true
$popup.StartPosition = 'Manual'
$popup.BackColor = $bgCol
$popup.Width = 340
$popup.Font = New-Object Drawing.Font('Segoe UI', 9)
$popup.Add_Deactivate({ $popup.Hide() })
$popup.Add_Paint({ param($s, $e) $e.Graphics.DrawRectangle((New-Object Drawing.Pen ([Drawing.Color]::FromArgb(70, 70, 70))), 0, 0, $s.Width - 1, $s.Height - 1) })

function Add-Label($text, $y, $size, $color, $bold) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text; $l.AutoSize = $true; $l.ForeColor = $color; $l.BackColor = $bgCol
  $l.Font = New-Object Drawing.Font('Segoe UI', [float]$size, $(if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }))
  $l.Location = New-Object Drawing.Point(16, $y)
  $popup.Controls.Add($l)
  return $l
}

function Add-Row($title, $obj, [ref]$y) {
  $p = [double]$obj.utilization
  $pct = [int][math]::Round($p)
  Add-Label $title $y.Value 9.5 $fgCol $false | Out-Null
  $r = Add-Label "$pct %" $y.Value 9.5 $fgCol $true
  $r.AutoSize = $false; $r.TextAlign = 'TopRight'; $r.Width = 80; $r.Left = $popup.Width - 16 - 80
  $y.Value += 24
  $track = New-Object System.Windows.Forms.Panel
  $track.BackColor = $trackCol; $track.Location = New-Object Drawing.Point(16, $y.Value); $track.Size = New-Object Drawing.Size(($popup.Width - 32), 8)
  $fill = New-Object System.Windows.Forms.Panel
  $fill.BackColor = Get-LevelColor $p; $fill.Location = New-Object Drawing.Point(0, 0)
  $fill.Size = New-Object Drawing.Size([int]([math]::Min(100, [math]::Max(0, $p)) / 100 * $track.Width), 8)
  $track.Controls.Add($fill)
  $popup.Controls.Add($track)
  $y.Value += 14
  $rs = Format-Reset $obj.resets_at
  if ($rs) { Add-Label $rs $y.Value 8.5 $subCol $false | Out-Null; $y.Value += 20 }
  $y.Value += 10
}

function Build-Popup {
  $popup.SuspendLayout()
  $popup.Controls.Clear()
  $y = 14
  Add-Label 'Claude Nutzungslimits' $y 11 $fgCol $true | Out-Null
  $y += 34
  $u = $script:usage
  if ($script:needLogin) {
    Add-Label "Nicht angemeldet. Im Browser-Fenster einmal`nmit deinem Claude-Konto bestätigen." $y 9 $subCol $false | Out-Null
    $y += 44
    $b = New-Object System.Windows.Forms.Button
    $b.Text = 'Anmelden'; $b.FlatStyle = 'Flat'; $b.ForeColor = $fgCol; $b.BackColor = [Drawing.Color]::FromArgb(217, 119, 87)
    $b.Location = New-Object Drawing.Point(16, $y); $b.Size = New-Object Drawing.Size(100, 28)
    $b.Add_Click({ $popup.Hide(); Start-Login })
    $popup.Controls.Add($b); $y += 40
  } elseif ($u) {
    $rows = [ordered]@{
      five_hour        = 'Aktuelle Sitzung (5 Std.)'
      seven_day        = 'Woche - alle Modelle'
      seven_day_opus   = 'Woche - Opus'
      seven_day_sonnet = 'Woche - Sonnet'
    }
    foreach ($k in $rows.Keys) {
      $o = $u.$k
      if ($o -and $null -ne $o.utilization) { Add-Row $rows[$k] $o ([ref]$y) }
    }
  }
  $foot = if ($script:lastError) { 'Fehler: ' + $script:lastError } elseif ($script:lastUpdate) { 'Stand ' + $script:lastUpdate.ToString('HH:mm') + ' Uhr  -  aktualisiert alle 5 Min.' } else { 'Lade ...' }
  $fl = Add-Label $foot $y 8 $subCol $false
  $fl.MaximumSize = New-Object Drawing.Size(($popup.Width - 32), 0)
  $y += $fl.PreferredHeight + 14
  $popup.Height = $y
  $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  if ($band.Embedded) {
    $br = $band.ScreenBounds()
    $x = [math]::Min($br.Right - $popup.Width, $wa.Right - $popup.Width - 8)
    $popup.Location = New-Object Drawing.Point([int]$x, ($br.Top - $popup.Height - 8))
  } else {
    $popup.Location = New-Object Drawing.Point(($wa.Right - $popup.Width - 12), ($wa.Bottom - $popup.Height - 12))
  }
  $popup.ResumeLayout()
}

function Switch-Popup {
  if ($script:needLogin -and -not $script:usage) { Start-Login; return }
  if ($popup.Visible) { $popup.Hide() } else { Build-Popup; $popup.Show(); $popup.Activate() }
}

function Stop-Widget {
  $band.RestoreTaskbar()
  $tray.Visible = $false
  $tray.Dispose()
  [System.Windows.Forms.Application]::Exit()
}

# ---------- Menue ----------
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$menu.Items.Add('Jetzt aktualisieren', $null, { Start-Fetch }) | Out-Null
$menu.Items.Add('Nutzung auf claude.ai öffnen', $null, { Start-Process 'https://claude.ai/settings/usage' }) | Out-Null
$menu.Items.Add('Neu anmelden', $null, { Start-Login }) | Out-Null
$menu.Items.Add('-') | Out-Null
$menu.Items.Add('Beenden', $null, { Stop-Widget }) | Out-Null

# ---------- Taskleisten-Element ----------
$band = New-Object CuwBand
$band.ContextMenuStrip = $menu
$band.Add_MouseUp({ param($s, $e) if ($e.Button -eq 'Left') { Switch-Popup } })
$tooltip = New-Object System.Windows.Forms.ToolTip

# ---------- Infobereich-Icon (nur als Rueckfall) ----------
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = New-TextIcon '..' ([Drawing.Color]::FromArgb(110, 110, 110))
$tray.Text = 'Claude Usage'
$tray.ContextMenuStrip = $menu
$tray.Add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { Switch-Popup } })

# ---------- Timer ----------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $IntervalMs
$timer.Add_Tick({ Start-Fetch })
$timer.Start()

$poll = New-Object System.Windows.Forms.Timer
$poll.Interval = 300
$poll.Add_Tick({
  Complete-Fetch
  $wantTray = -not $band.Embedded
  if ($tray.Visible -ne $wantTray) { $tray.Visible = $wantTray }
})
$poll.Start()

$band.StartEmbedding()
Start-Fetch
try {
  [System.Windows.Forms.Application]::Run()
} finally {
  $band.RestoreTaskbar()
  $mutex.ReleaseMutex()
}

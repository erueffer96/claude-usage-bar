# Claude Usage Bar - Deinstallation
#
# Lokal:    powershell -ExecutionPolicy Bypass -File uninstall.ps1
# Online:   irm https://raw.githubusercontent.com/erueffer96/claude-usage-bar/main/uninstall.ps1 | iex
#
# Beendet das Widget, entfernt Autostart und Programmordner und blendet das Windows-Wetter wieder ein.
# Die Anmeldung von Claude Code (~/.claude/.credentials.json) bleibt unangetastet.

$ErrorActionPreference = 'Stop'
$Dest = Join-Path $env:LOCALAPPDATA 'ClaudeUsageWidget'
$Lnk  = Join-Path ([Environment]::GetFolderPath('Startup')) 'Claude Usage Widget.lnk'

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -and $_.CommandLine -like "*$Dest*" } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500

# Wetter/News-Widget der Taskleiste wieder einblenden
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public static class CuwUninstall {
  [DllImport("user32.dll")] static extern IntPtr FindWindow(string c, string n);
  [DllImport("user32.dll")] static extern IntPtr FindWindowEx(IntPtr p, IntPtr a, string c, string n);
  [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
  public static void ShowWeather() {
    IntPtr t = FindWindow("Shell_TrayWnd", null); if (t == IntPtr.Zero) return;
    IntPtr c = IntPtr.Zero;
    while ((c = FindWindowEx(t, c, null, null)) != IntPtr.Zero) {
      StringBuilder sb = new StringBuilder(64); GetClassName(c, sb, 64);
      if (sb.ToString() == "DynamicContent2") ShowWindow(c, 8);
    }
  }
}
'@
[CuwUninstall]::ShowWeather()

Remove-Item $Lnk -Force -ErrorAction SilentlyContinue
Remove-Item $Dest -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ''
Write-Host 'Claude Usage Bar wurde entfernt.' -ForegroundColor Green
Write-Host 'Falls die Taskleiste noch eine Luecke zeigt: einmal abmelden/anmelden oder den Explorer neu starten.'
Write-Host ''

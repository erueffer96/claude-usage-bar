using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

// Startprogramm fuer das Claude Usage Widget: wartet, bis die Taskleiste da ist, und startet
// widget.ps1 ohne sichtbares Fenster. Fehler landen in widget.log statt in einem Dialog.
public static class CuwLauncher
{
    [DllImport("user32.dll")] static extern IntPtr FindWindow(string c, string n);

    static void Log(string dir, string msg)
    {
        try { File.AppendAllText(Path.Combine(dir, "widget.log"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  Launcher: " + msg + Environment.NewLine); } catch { }
    }

    [STAThread]
    public static void Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        try
        {
            // bis zu 3 Minuten auf die Taskleiste warten, danach noch kurz Luft lassen
            for (int i = 0; i < 180 && FindWindow("Shell_TrayWnd", null) == IntPtr.Zero; i++) Thread.Sleep(1000);
            Thread.Sleep(5000);

            string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
            string script = Path.Combine(dir, "widget.ps1");
            ProcessStartInfo psi = new ProcessStartInfo(ps, "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = dir;
            Process.Start(psi);
            Log(dir, "Widget gestartet");
        }
        catch (Exception ex)
        {
            Log(dir, "Start fehlgeschlagen: " + ex.Message);
        }
    }
}

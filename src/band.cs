using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;
using Microsoft.Win32;

// Kleines, transparentes Element, das als Kind der Windows-Taskleiste an der Stelle des
// Wetter-Widgets sitzt. Gezeichnet wird per UpdateLayeredWindow mit echtem Alphakanal,
// damit der (transparente/unscharfe) Hintergrund der Taskleiste durchscheint.
public class CuwBand : Form
{
    [DllImport("user32.dll")] static extern IntPtr FindWindow(string c, string n);
    [DllImport("user32.dll")] static extern IntPtr FindWindowEx(IntPtr p, IntPtr a, string c, string n);
    [DllImport("user32.dll")] static extern IntPtr SetParent(IntPtr c, IntPtr p);
    [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool r);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, IntPtr pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int x, y; }
    [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLENDFUNCTION { public byte Op, Flags, Alpha, Format; }

    public double P5 = -1, P7 = -1;
    public string Mode = "loading";   // ok | loading | login | error
    public bool Embedded = false;
    public bool HideWeather = true;

    IntPtr tray = IntPtr.Zero;
    Timer timer;
    bool hover;
    bool dark = true;
    float scale = 1f;
    Rectangle last = Rectangle.Empty;
    List<IntPtr> hidden = new List<IntPtr>();

    public CuwBand()
    {
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        TopLevel = false;
        using (Graphics g = CreateGraphics()) { scale = g.DpiX / 96f; }
        Size = new Size((int)(150 * scale), (int)(40 * scale));
        timer = new Timer();
        timer.Interval = 1000;
        timer.Tick += delegate { Reposition(); };
        MouseEnter += delegate { hover = true; Redraw(); };
        MouseLeave += delegate { hover = false; Redraw(); };
        Cursor = Cursors.Hand;
    }

    protected override CreateParams CreateParams
    {
        get { CreateParams cp = base.CreateParams; cp.ExStyle |= 0x80 | 0x08000000; return cp; } // TOOLWINDOW | NOACTIVATE
    }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) { }

    public void StartEmbedding() { CreateControl(); Reposition(); timer.Start(); }

    public Rectangle ScreenBounds()
    {
        RECT r; GetWindowRect(Handle, out r);
        return new Rectangle(r.L, r.T, r.R - r.L, r.B - r.T);
    }

    public void RestoreTaskbar()
    {
        timer.Stop();
        foreach (IntPtr h in hidden) { if (IsWindow(h)) ShowWindow(h, 8); } // SW_SHOWNA
        hidden.Clear();
        if (IsWindow(tray)) { SetParent(Handle, IntPtr.Zero); }
    }

    static bool ReadDark()
    {
        try
        {
            object v = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0);
            return v == null || Convert.ToInt32(v) == 0;
        }
        catch { return true; }
    }

    bool Attach()
    {
        IntPtr tr = FindWindow("Shell_TrayWnd", null);
        if (tr == IntPtr.Zero) return false;
        SetParent(Handle, tr);
        SetWindowLong(Handle, -20, GetWindowLong(Handle, -20) | 0x80000); // WS_EX_LAYERED
        tray = tr;
        last = Rectangle.Empty;
        hidden.Clear();
        return true;
    }

    void Reposition()
    {
        try
        {
            if (tray == IntPtr.Zero || !IsWindow(tray) || GetParent(Handle) != tray)
            {
                Embedded = false;
                if (!Attach()) return;
            }
            RECT tr; GetWindowRect(tray, out tr);
            int tw = tr.R - tr.L, th = tr.B - tr.T;
            if (th > tw) { Embedded = false; if (Visible) Hide(); return; } // senkrechte Taskleiste: nicht unterstuetzt

            IntPtr notify = FindWindowEx(tray, IntPtr.Zero, "TrayNotifyWnd", null);
            if (notify == IntPtr.Zero) return;
            RECT nr; GetWindowRect(notify, out nr);

            if (HideWeather)
            {
                IntPtr c = IntPtr.Zero;
                while ((c = FindWindowEx(tray, c, null, null)) != IntPtr.Zero)
                {
                    StringBuilder sb = new StringBuilder(64);
                    GetClassName(c, sb, 64);
                    if (sb.ToString().StartsWith("DynamicContent") && IsWindowVisible(c))
                    {
                        ShowWindow(c, 0);
                        if (!hidden.Contains(c)) hidden.Add(c);
                    }
                }
            }

            int w = (int)(150 * scale);
            int gap = (int)(4 * scale);
            int right = nr.L - tr.L - gap;
            int left = right - w;
            Rectangle want = new Rectangle(left, 0, w, th);
            bool needDraw = false;
            if (want != last) { MoveWindow(Handle, left, 0, w, th, true); last = want; needDraw = true; }

            IntPtr rebar = FindWindowEx(tray, IntPtr.Zero, "ReBarWindow32", null);
            if (rebar != IntPtr.Zero)
            {
                RECT rr; GetWindowRect(rebar, out rr);
                int rl = rr.L - tr.L;
                int maxW = left - gap - rl;
                if (rr.R - tr.L > left - gap && maxW > 50)
                {
                    MoveWindow(rebar, rl, rr.T - tr.T, maxW, rr.B - rr.T, true);
                    IntPtr sw = FindWindowEx(rebar, IntPtr.Zero, "MSTaskSwWClass", null);
                    if (sw != IntPtr.Zero)
                    {
                        RECT sr; GetWindowRect(sw, out sr);
                        int sl = sr.L - rr.L;
                        if (sr.R > rr.L + maxW) MoveWindow(sw, sl, sr.T - rr.T, maxW - sl, sr.B - sr.T, true);
                    }
                }
            }

            bool d = ReadDark();
            if (d != dark) { dark = d; needDraw = true; }
            if (!Visible) { Show(); needDraw = true; }
            Embedded = true;
            if (needDraw) Redraw();
        }
        catch { }
    }

    static GraphicsPath RoundedRect(RectangleF r, float rad)
    {
        float d = Math.Min(rad * 2, Math.Min(r.Width, r.Height));
        GraphicsPath p = new GraphicsPath();
        if (d <= 0.5f) { p.AddRectangle(r); return p; }
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    static Color Level(double p)
    {
        if (p >= 90) return Color.FromArgb(240, 80, 68);
        if (p >= 70) return Color.FromArgb(245, 170, 50);
        return Color.FromArgb(222, 128, 96);
    }

    public void Redraw()
    {
        if (!IsHandleCreated || last.Width <= 0 || last.Height <= 0) return;
        int w = last.Width, h = last.Height;
        using (Bitmap bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb))
        {
            using (Graphics g = Graphics.FromImage(bmp))
            {
                // Alpha 1 statt 0: unsichtbar, aber weiterhin anklickbar
                g.Clear(Color.FromArgb(1, 0, 0, 0));
                Draw(g, w, h);
            }
            IntPtr screen = GetDC(IntPtr.Zero);
            IntPtr mem = CreateCompatibleDC(screen);
            IntPtr hb = bmp.GetHbitmap(Color.FromArgb(0));
            IntPtr old = SelectObject(mem, hb);
            SIZE sz; sz.cx = w; sz.cy = h;
            POINT src; src.x = 0; src.y = 0;
            BLENDFUNCTION bf; bf.Op = 0; bf.Flags = 0; bf.Alpha = 255; bf.Format = 1; // AC_SRC_ALPHA
            UpdateLayeredWindow(Handle, IntPtr.Zero, IntPtr.Zero, ref sz, mem, ref src, 0, ref bf, 2); // ULW_ALPHA
            SelectObject(mem, old);
            DeleteObject(hb);
            DeleteDC(mem);
            ReleaseDC(IntPtr.Zero, screen);
        }
    }

    void Draw(Graphics g, int W, int H)
    {
        Color fg = dark ? Color.FromArgb(255, 255, 255, 255) : Color.FromArgb(255, 20, 20, 20);
        Color sub = dark ? Color.FromArgb(255, 205, 205, 205) : Color.FromArgb(255, 70, 70, 70);
        if (hover)
        {
            using (SolidBrush hb = new SolidBrush(dark ? Color.FromArgb(40, 255, 255, 255) : Color.FromArgb(30, 0, 0, 0)))
                g.FillRectangle(hb, 0, 0, W, H);
        }
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;

        // Batterie: zeigt, wie viel vom 5-Stunden-Limit noch uebrig ist
        float x0 = 8 * scale;
        float bw = 26 * scale, bh = 14 * scale, sw = 1.5f * scale;
        float nubW = 2.5f * scale, nubH = 6 * scale;
        float by = (H - bh) / 2f;
        RectangleF body = new RectangleF(x0 + sw / 2, by + sw / 2, bw - sw, bh - sw);
        Color outline = dark ? Color.FromArgb(220, 255, 255, 255) : Color.FromArgb(200, 20, 20, 20);
        using (GraphicsPath bp = RoundedRect(body, 3.5f * scale))
        using (Pen op = new Pen(outline, sw))
            g.DrawPath(op, bp);
        using (GraphicsPath np = RoundedRect(new RectangleF(x0 + bw + 0.5f * scale, (H - nubH) / 2f, nubW, nubH), 1.2f * scale))
        using (SolidBrush nb = new SolidBrush(outline))
            g.FillPath(nb, np);
        if (Mode == "ok" && P7 >= 0)
        {
            // Fuellstand = noch uebriges Wochenlimit (z. B. 27 % genutzt -> 73 % voll)
            double left = Math.Min(100, Math.Max(0, 100 - P7));
            float pad = 2.5f * scale;
            float innerW = body.Width - 2 * pad + sw;
            float fw = (float)(innerW * left / 100.0);
            if (left > 0 && fw < 2 * scale) fw = 2 * scale;
            if (fw > 0)
            {
                RectangleF fill = new RectangleF(body.X + pad - sw / 2, body.Y + pad - sw / 2, fw, body.Height - 2 * pad + sw);
                using (GraphicsPath fp = RoundedRect(fill, 1.8f * scale))
                using (SolidBrush fb2 = new SolidBrush(Level(P7)))
                    g.FillPath(fb2, fp);
            }
        }

        float tx = x0 + bw + nubW + 9 * scale;
        float rx = W - 8 * scale;
        using (Font f = new Font("Segoe UI", 9f))
        using (Font fb = new Font("Segoe UI Semibold", 9f))
        using (SolidBrush bFg = new SolidBrush(fg))
        using (SolidBrush bSub = new SolidBrush(sub))
        using (StringFormat sl = new StringFormat())
        using (StringFormat sr = new StringFormat())
        {
            sr.Alignment = StringAlignment.Far;
            float lh = f.GetHeight(g);
            float y1 = H / 2f - lh + 1 * scale;
            float y2 = H / 2f - 1 * scale;
            RectangleF r1 = new RectangleF(tx, y1, rx - tx, lh + 2);
            RectangleF r2 = new RectangleF(tx, y2, rx - tx, lh + 2);
            if (Mode == "ok")
            {
                g.DrawString("Sitzung", f, bSub, r1, sl);
                g.DrawString(Math.Round(P5) + " %", fb, bFg, r1, sr);
                g.DrawString("Woche", f, bSub, r2, sl);
                g.DrawString(Math.Round(P7) + " %", fb, bFg, r2, sr);
            }
            else
            {
                string s = Mode == "login" ? "Anmelden …" : Mode == "error" ? "offline" : "lädt …";
                g.DrawString("Claude", fb, bFg, r1, sl);
                g.DrawString(s, f, bSub, r2, sl);
            }
        }
    }
}

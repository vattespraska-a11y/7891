using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace ShanheLauncher
{
    internal static class Program
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        private static void Main(string[] args)
        {
            try { SetProcessDPIAware(); } catch { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            string screenshotPath = null;
            bool quickLaunch = false;
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--screenshot" && i + 1 < args.Length)
                    screenshotPath = args[++i];
                else if (args[i] == "--quick")
                    quickLaunch = true;
            }

            if (quickLaunch)
            {
                string err;
                if (!LauncherRuntime.TryLaunch(false, out err))
                    MessageBox.Show(err, "山河剑行", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            Application.Run(new MinimalLauncherForm(screenshotPath));
        }
    }

    internal static class LauncherRuntime
    {
        public static string BaseDir
        {
            get { return AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\', '/'); }
        }

        public static string ReadVersion()
        {
            try
            {
                string pg = Path.Combine(BaseDir, "project.godot");
                if (File.Exists(pg))
                {
                    foreach (string line in File.ReadAllLines(pg))
                    {
                        if (line.StartsWith("config/version="))
                        {
                            int a = line.IndexOf('"');
                            int b = line.LastIndexOf('"');
                            if (a >= 0 && b > a) return "v" + line.Substring(a + 1, b - a - 1);
                        }
                    }
                }
            }
            catch { }
            return "v0.5.0";
        }

        private static string PreferGuiGodot(string path)
        {
            if (string.IsNullOrEmpty(path)) return null;
            if (path.EndsWith("_console.exe", StringComparison.OrdinalIgnoreCase))
            {
                string gui = path.Substring(0, path.Length - "_console.exe".Length) + ".exe";
                if (File.Exists(gui)) return gui;
            }
            return File.Exists(path) ? path : null;
        }

        private static string FindOnPath(string name)
        {
            string envPath = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (string dir in envPath.Split(';'))
            {
                if (string.IsNullOrWhiteSpace(dir)) continue;
                try
                {
                    string candidate = Path.Combine(dir.Trim(), name);
                    if (File.Exists(candidate)) return candidate;
                }
                catch { }
            }
            return null;
        }

        public static string ResolveGodotExe()
        {
            string env = PreferGuiGodot(Environment.GetEnvironmentVariable("GODOT"));
            if (env != null) return env;

            string[] known = new[]
            {
                @"G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64.exe",
                Path.Combine(BaseDir, "Godot_v4.7.2-stable_win64.exe")
            };
            foreach (string p in known)
            {
                if (File.Exists(p)) return p;
            }

            return FindOnPath("godot.exe") ?? FindOnPath("godot4.exe");
        }

        public static string ResolveStandaloneExe()
        {
            string p = Path.Combine(BaseDir, @"build\pc\山河剑行.exe");
            return File.Exists(p) ? p : null;
        }

        public static string GetStatusText()
        {
            bool hasProject = File.Exists(Path.Combine(BaseDir, "project.godot"));
            if (hasProject && ResolveGodotExe() != null)
                return "就绪 · Forward Mobile";
            if (ResolveStandaloneExe() != null)
                return "就绪 · 独立版";
            return "未检测到运行环境（请设置 GODOT 或先导出成品包）";
        }

        public static bool TryLaunch(bool fullscreen, out string error)
        {
            error = null;
            string extra = fullscreen ? " --fullscreen" : "";
            bool hasProject = File.Exists(Path.Combine(BaseDir, "project.godot"));
            string godot = hasProject ? ResolveGodotExe() : null;

            string exe = null;
            string args = null;
            string workDir = BaseDir;

            if (godot != null)
            {
                exe = godot;
                args = "--path \"" + BaseDir + "\"" + extra;
            }
            else
            {
                string standalone = ResolveStandaloneExe();
                if (standalone != null)
                {
                    exe = standalone;
                    args = extra.Trim();
                    workDir = Path.GetDirectoryName(standalone) ?? BaseDir;
                }
            }

            if (exe == null)
            {
                error = "未找到 Godot 4.7.2 或独立版程序 (build\\pc\\山河剑行.exe)。\n请设置环境变量 GODOT，或先运行打包生成电脑版。";
                return false;
            }

            try
            {
                var psi = new ProcessStartInfo
                {
                    FileName = exe,
                    Arguments = args,
                    WorkingDirectory = workDir,
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                Process.Start(psi);
                return true;
            }
            catch (Exception ex)
            {
                error = "启动失败：" + ex.Message;
                return false;
            }
        }
    }

    internal sealed class MinimalLauncherForm : Form
    {
        private bool _fullscreen;
        private bool _hoverPlay;
        private bool _hoverClose;
        private bool _hoverWin;
        private bool _hoverFull;
        private bool _dragging;
        private Point _dragStart;
        private readonly string _version;
        private readonly string _status;
        private readonly string _screenshotPath;
        private readonly Image _emblem;
        private readonly PrivateFontCollection _fonts = new PrivateFontCollection();
        private readonly FontFamily _titleFamily;
        private readonly FontFamily _uiFamily;

        private Rectangle _rectClose;
        private Rectangle _rectWin;
        private Rectangle _rectFull;
        private Rectangle _rectPlay;

        public MinimalLauncherForm(string screenshotPath)
        {
            _screenshotPath = screenshotPath;
            _version = LauncherRuntime.ReadVersion();
            _status = LauncherRuntime.GetStatusText();

            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(480, 248);
            DoubleBuffered = true;
            Text = "山河剑行";
            KeyPreview = true;
            BackColor = Color.FromArgb(14, 19, 24);

            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            _emblem = LoadEmblem();
            _uiFamily = new FontFamily("Microsoft YaHei UI");
            _titleFamily = LoadSerifFamily() ?? _uiFamily;

            LayoutRects();

            if (!string.IsNullOrEmpty(_screenshotPath))
            {
                var timer = new Timer { Interval = 200 };
                timer.Tick += (s, e) =>
                {
                    timer.Stop();
                    CaptureToFile(_screenshotPath);
                    Close();
                };
                Shown += (s, e) => timer.Start();
            }
        }

        private FontFamily LoadSerifFamily()
        {
            try
            {
                string otf = Path.Combine(LauncherRuntime.BaseDir, @"assets\fonts\shanhe_serif.otf");
                if (File.Exists(otf))
                {
                    _fonts.AddFontFile(otf);
                    if (_fonts.Families.Length > 0) return _fonts.Families[0];
                }
            }
            catch { }
            return null;
        }

        private Image LoadEmblem()
        {
            try
            {
                Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon_512.png");
                if (s != null) return Image.FromStream(s);
            }
            catch { }
            try
            {
                string p = Path.Combine(LauncherRuntime.BaseDir, @"assets\branding\icon_512.png");
                if (File.Exists(p)) return Image.FromFile(p);
            }
            catch { }
            return null;
        }

        private void LayoutRects()
        {
            _rectClose = new Rectangle(ClientSize.Width - 40, 10, 28, 28);
            _rectWin = new Rectangle(28, ClientSize.Height - 64, 72, 36);
            _rectFull = new Rectangle(106, ClientSize.Height - 64, 72, 36);
            _rectPlay = new Rectangle(ClientSize.Width - 186, ClientSize.Height - 66, 158, 40);
        }

        private void CaptureToFile(string path)
        {
            try
            {
                using (var bmp = new Bitmap(Width, Height))
                {
                    DrawToBitmap(bmp, new Rectangle(0, 0, Width, Height));
                    bmp.Save(path, System.Drawing.Imaging.ImageFormat.Png);
                }
            }
            catch { }
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            base.OnKeyDown(e);
            if (e.KeyCode == Keys.Escape) Close();
            else if (e.KeyCode == Keys.Enter) LaunchNow();
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;

            if (_rectClose.Contains(e.Location)) { Close(); return; }
            if (_rectWin.Contains(e.Location)) { _fullscreen = false; Invalidate(); return; }
            if (_rectFull.Contains(e.Location)) { _fullscreen = true; Invalidate(); return; }
            if (_rectPlay.Contains(e.Location)) { LaunchNow(); return; }

            _dragging = true;
            _dragStart = e.Location;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (_dragging)
            {
                Location = new Point(Location.X + e.X - _dragStart.X, Location.Y + e.Y - _dragStart.Y);
                return;
            }

            bool hp = _rectPlay.Contains(e.Location);
            bool hc = _rectClose.Contains(e.Location);
            bool hw = _rectWin.Contains(e.Location);
            bool hf = _rectFull.Contains(e.Location);
            Cursor = (hp || hc || hw || hf) ? Cursors.Hand : Cursors.Default;

            if (hp != _hoverPlay || hc != _hoverClose || hw != _hoverWin || hf != _hoverFull)
            {
                _hoverPlay = hp;
                _hoverClose = hc;
                _hoverWin = hw;
                _hoverFull = hf;
                Invalidate();
            }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            _dragging = false;
        }

        private void LaunchNow()
        {
            string err;
            if (LauncherRuntime.TryLaunch(_fullscreen, out err))
            {
                Close();
            }
            else
            {
                MessageBox.Show(this, err, "山河剑行", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }

        private static GraphicsPath RoundRect(Rectangle r, int radius)
        {
            int d = radius * 2;
            var path = new GraphicsPath();
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;

            Rectangle bounds = new Rectangle(0, 0, ClientSize.Width, ClientSize.Height);

            // Deep Xuan-indigo ink gradient backdrop
            using (var bg = new LinearGradientBrush(bounds,
                Color.FromArgb(20, 29, 36),
                Color.FromArgb(11, 15, 20),
                LinearGradientMode.Vertical))
            {
                g.FillRectangle(bg, bounds);
            }

            // Subtle jade-gold radial glow behind emblem
            using (var gp = new GraphicsPath())
            {
                gp.AddEllipse(new Rectangle(-10, -10, 210, 210));
                using (var pgb = new PathGradientBrush(gp))
                {
                    pgb.CenterColor = Color.FromArgb(40, 198, 162, 98);
                    pgb.SurroundColors = new[] { Color.FromArgb(0, 14, 19, 24) };
                    g.FillEllipse(pgb, new Rectangle(-10, -10, 210, 210));
                }
            }

            // Thin antique bronze outer border
            using (var pen = new Pen(Color.FromArgb(150, 176, 142, 84), 1.5f))
            {
                g.DrawRectangle(pen, 1, 1, ClientSize.Width - 3, ClientSize.Height - 3);
            }

            // Subtle divider line above action bar
            using (var div = new Pen(Color.FromArgb(45, 196, 164, 102), 1f))
            {
                g.DrawLine(div, 28, ClientSize.Height - 84, ClientSize.Width - 28, ClientSize.Height - 84);
            }

            // Close button (top-right)
            if (_hoverClose)
            {
                using (var br = new SolidBrush(Color.FromArgb(55, 210, 170, 100)))
                using (var p = RoundRect(_rectClose, 6))
                    g.FillPath(br, p);
            }
            using (var pen = new Pen(_hoverClose ? Color.FromArgb(245, 224, 180) : Color.FromArgb(148, 158, 162), 1.6f))
            {
                int cx = _rectClose.X + _rectClose.Width / 2;
                int cy = _rectClose.Y + _rectClose.Height / 2;
                g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5);
                g.DrawLine(pen, cx + 5, cy - 5, cx - 5, cy + 5);
            }

            // New Xianxia Game Icon
            Rectangle emblemRect = new Rectangle(28, 32, 104, 104);
            if (_emblem != null)
            {
                g.DrawImage(_emblem, emblemRect);
            }

            // Title & minimal subtitle
            using (var fTitle = new Font(_titleFamily, 26f, FontStyle.Bold, GraphicsUnit.Pixel))
            using (var bTitle = new SolidBrush(Color.FromArgb(244, 232, 204)))
            {
                g.DrawString("山河剑行", fTitle, bTitle, new PointF(152, 42));
            }

            using (var fSub = new Font(_uiFamily, 13f, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var bSub = new SolidBrush(Color.FromArgb(182, 160, 118)))
            {
                g.DrawString(_version + "  ·  古风武侠", fSub, bSub, new PointF(154, 82));
            }

            using (var fStat = new Font(_uiFamily, 12f, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var bStat = new SolidBrush(Color.FromArgb(136, 154, 156)))
            {
                g.DrawString(_status, fStat, bStat, new PointF(154, 110));
            }

            // Minimal mode toggle: 窗口 | 全屏
            DrawToggle(g, _rectWin, "窗口", !_fullscreen, _hoverWin);
            DrawToggle(g, _rectFull, "全屏", _fullscreen, _hoverFull);

            // Primary antique-gold Start button
            using (var path = RoundRect(_rectPlay, 8))
            {
                Color cTop = _hoverPlay ? Color.FromArgb(228, 192, 122) : Color.FromArgb(204, 166, 98);
                Color cBot = _hoverPlay ? Color.FromArgb(186, 144, 72) : Color.FromArgb(158, 120, 58);
                using (var br = new LinearGradientBrush(_rectPlay, cTop, cBot, LinearGradientMode.Vertical))
                    g.FillPath(br, path);
                using (var pen = new Pen(Color.FromArgb(245, 224, 174), 1f))
                    g.DrawPath(pen, path);
            }
            using (var fBtn = new Font(_uiFamily, 15f, FontStyle.Bold, GraphicsUnit.Pixel))
            using (var bBtn = new SolidBrush(Color.FromArgb(22, 18, 12)))
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                g.DrawString("开始游戏", fBtn, bBtn, _rectPlay, sf);
            }
        }

        private void DrawToggle(Graphics g, Rectangle rect, string label, bool active, bool hover)
        {
            using (var path = RoundRect(rect, 7))
            {
                Color fill = active
                    ? Color.FromArgb(52, 196, 162, 98)
                    : (hover ? Color.FromArgb(26, 255, 255, 255) : Color.FromArgb(14, 255, 255, 255));
                Color border = active
                    ? Color.FromArgb(190, 204, 168, 102)
                    : Color.FromArgb(55, 160, 170, 174);
                using (var br = new SolidBrush(fill)) g.FillPath(br, path);
                using (var pen = new Pen(border, 1f)) g.DrawPath(pen, path);
            }
            using (var f = new Font(_uiFamily, 13f, active ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel))
            using (var b = new SolidBrush(active ? Color.FromArgb(242, 226, 192) : Color.FromArgb(150, 162, 166)))
            using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            {
                g.DrawString(label, f, b, rect, sf);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_emblem != null) _emblem.Dispose();
                _fonts.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}

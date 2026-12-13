// ProfileUi.cs — PlaneChat Windows profile + AirDrop-style nearby
// controls. Apple Messages vibe in WinForms: iMessage blue/grey,
// Liquid Glass-style sheets (near-opaque white, big radius, hairline;
// WinForms has no real backdrop blur), SF-like type via Segoe UI
// (SF itself can't be bundled), minimal chrome. No HTML/WebView.
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace PlaneChat
{
    internal static class UiDraw
    {
        // Messages palette, following Windows app dark mode
        // (AppsUseLightTheme): blue #007AFF/#0A84FF, incoming
        // grey #E9E9EB/#26262A.
        public static readonly bool Dark = ReadDark();
        private static bool ReadDark()
        {
            try
            {
                using (var key = Microsoft.Win32.Registry.CurrentUser
                    .OpenSubKey(@"Software\Microsoft\Windows\" +
                        @"CurrentVersion\Themes\Personalize"))
                    return key?.GetValue("AppsUseLightTheme") is int v
                        && v == 0;
            }
            catch { return false; }
        }
        public static Color Blue => Dark
            ? Color.FromArgb(10, 132, 255) : Color.FromArgb(0, 122, 255);
        public static Color Ink => Dark ? Color.White : Color.Black;
        public static Color Muted => Dark
            ? Color.FromArgb(152, 152, 159)
            : Color.FromArgb(142, 142, 147);
        public static Color Grouped => Dark
            ? Color.FromArgb(28, 28, 30)
            : Color.FromArgb(242, 242, 247);
        public static Color Hairline => Dark
            ? Color.FromArgb(56, 56, 58)
            : Color.FromArgb(198, 198, 200);
        public static Color BubbleGrey => Dark
            ? Color.FromArgb(38, 38, 42)
            : Color.FromArgb(233, 233, 235);
        public static Color Bg => Dark ? Color.Black : Color.White;
        public static Color Card => Dark
            ? Color.FromArgb(28, 28, 30) : Color.White;
        public static readonly Color Red = Color.FromArgb(255, 59, 48);

        // Frosted-sheet entrance for onboarding dialogs: fade +
        // settle (WinForms has no spring physics or backdrop blur;
        // the card itself is the near-opaque glass approximation).
        public static void GlassFadeIn(Form form)
        {
            form.Opacity = 0;
            var timer = new Timer { Interval = 16 };
            double step = 0;
            timer.Tick += (s, e) =>
            {
                step += 0.09;
                // Ease-out with a hint of overshoot in the last frames.
                form.Opacity = Math.Min(1, 1 - Math.Pow(1 - step, 3));
                if (step >= 1) { form.Opacity = 1; timer.Stop();
                                 timer.Dispose(); }
            };
            form.Shown += (s, e) => timer.Start();
        }

        public static GraphicsPath Rounded(Rectangle r, int radius)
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

        public static void Avatar(Graphics g, Rectangle bounds, string name,
                                  int colorIndex, float fontSize)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var brush = new SolidBrush(
                       Color.FromArgb(Profile.ColorAt(colorIndex))))
                g.FillEllipse(brush, bounds);
            using (var font = new Font("Segoe UI", fontSize, FontStyle.Bold))
            using (var white = new SolidBrush(Color.White))
            using (var fmt = new StringFormat
                   { Alignment = StringAlignment.Center,
                     LineAlignment = StringAlignment.Center })
                g.DrawString(Profile.Initials(name), font, white, bounds, fmt);
        }
    }

    // Rounded white card (glass sheet approximation).
    internal sealed class RoundedPanel : Panel
    {
        public int Radius = 24;
        public Color Fill = UiDraw.Card;
        public RoundedPanel() { DoubleBuffered = true; }
        protected override void OnPaintBackground(PaintEventArgs e)
        {
            // Parent colour in the corners, card on top.
            e.Graphics.Clear(Parent?.BackColor ?? UiDraw.Grouped);
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var path = UiDraw.Rounded(
                       new Rectangle(0, 0, Width - 1, Height - 1), Radius))
            using (var brush = new SolidBrush(Fill))
            using (var pen = new Pen(UiDraw.Hairline))
            {
                e.Graphics.FillPath(brush, path);
                e.Graphics.DrawPath(pen, path);
            }
        }
    }

    // iMessage bubble: blue mine, grey theirs, rounded, wrapped text.
    internal sealed class BubbleLabel : Label
    {
        public bool Outgoing;
        public bool HasTail = true;
        public BubbleLabel() { DoubleBuffered = true; }
        protected override void OnPaintBackground(PaintEventArgs e) =>
            e.Graphics.Clear(Parent?.BackColor ?? UiDraw.Bg);
        protected override void OnPaint(PaintEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var path = UiDraw.Rounded(
                       new Rectangle(0, 0, Width - 1, Height - 1), 18))
            using (var brush = new SolidBrush(BackColor))
            {
                e.Graphics.FillPath(brush, path);
                if (HasTail)
                {
                    // Little tail swoosh on the sender side.
                    float w = Width - 1, h = Height - 1;
                    using (var tail = new GraphicsPath())
                    {
                        if (Outgoing)
                        {
                            tail.AddBezier(w - 24, h - 5, w - 11, h,
                                w - 7, h - 5, w - 15, h - 13);
                            tail.AddLine(w - 15, h - 13, w - 24, h - 5);
                        }
                        else
                        {
                            tail.AddBezier(24, h - 5, 11, h,
                                7, h - 5, 15, h - 13);
                            tail.AddLine(15, h - 13, 24, h - 5);
                        }
                        tail.CloseFigure();
                        e.Graphics.FillPath(brush, tail);
                    }
                }
            }
            var textBounds = new Rectangle(
                Padding.Left, Padding.Top,
                Width - Padding.Horizontal, Height - Padding.Vertical);
            TextRenderer.DrawText(e.Graphics, Text, Font, textBounds,
                ForeColor, TextFormatFlags.WordBreak |
                           TextFormatFlags.TextBoxControl);
        }
    }

    // Searching radar: still rings + expanding pulse, own avatar centre.
    internal sealed class RadarControl : Panel
    {
        private readonly Timer _timer = new Timer { Interval = 50 };
        public string MyName = "Passenger";
        public int MyColorIndex;
        public bool Searching = true;

        public RadarControl()
        {
            DoubleBuffered = true;
            BackColor = UiDraw.Bg;
            _timer.Tick += (s, e) => { if (Visible) Invalidate(); };
            _timer.Start();
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) _timer.Dispose();
            base.Dispose(disposing);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float cx = Width / 2f, cy = Height / 2f;
            float maxR = Math.Min(Width, Height) / 2f - 4;
            if (maxR <= 10) return;
            using (var pen = new Pen(UiDraw.Hairline))
                foreach (float f in new[] { 0.38f, 0.68f, 1f })
                    g.DrawEllipse(pen, cx - maxR * f, cy - maxR * f,
                                  maxR * 2 * f, maxR * 2 * f);
            if (Searching)
            {
                // Wall-clock phase: refresh rebuilds don't restart it.
                double phase = (DateTimeOffset.UtcNow
                    .ToUnixTimeMilliseconds() % 2400) / 2400.0;
                float r = (float)(maxR * (0.2 + 0.8 * phase));
                int alpha = (int)((1 - phase) * 160);
                using (var pen = new Pen(
                           Color.FromArgb(alpha, UiDraw.Blue), 2f))
                    g.DrawEllipse(pen, cx - r, cy - r, r * 2, r * 2);
            }
            UiDraw.Avatar(g, new Rectangle(
                (int)cx - 22, (int)cy - 22, 44, 44),
                MyName, MyColorIndex, 14f);
        }
    }

    // One nearby person: avatar circle (pops in), name, signal.
    internal sealed class AvatarCell : Panel
    {
        private readonly Passenger _p;
        private readonly Timer _pop;
        private float _scale = 1f;

        public AvatarCell(Passenger p, bool popIn, Action onClick)
        {
            _p = p;
            Size = new Size(104, 126);
            BackColor = UiDraw.Bg;
            Cursor = Cursors.Hand;
            DoubleBuffered = true;
            AccessibleName = "Message " + p.Label + ", " +
                Profile.SignalLabel(p.SignalDbm, true);
            var name = new Label
            {
                Text = p.Label + (p.PrivateRequired ? " 🔒" : ""),
                Font = new Font("Segoe UI", 10f, FontStyle.Bold),
                ForeColor = UiDraw.Ink, AutoEllipsis = true,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(2, 80), Size = new Size(100, 20)
            };
            var signal = new Label
            {
                Text = Profile.SignalLabel(p.SignalDbm, true),
                Font = new Font("Segoe UI", 8f), ForeColor = UiDraw.Muted,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(2, 100), Size = new Size(100, 18)
            };
            Controls.Add(name); Controls.Add(signal);
            Click += (s, e) => onClick();
            name.Click += (s, e) => onClick();
            signal.Click += (s, e) => onClick();
            if (popIn)
            {
                _scale = 0.6f;
                _pop = new Timer { Interval = 16 };
                _pop.Tick += (s, e) =>
                {
                    _scale += 0.08f;
                    if (_scale >= 1.08f) { _scale = 1f; _pop.Stop(); }
                    Invalidate();
                };
                _pop.Start();
            }
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing) _pop?.Dispose();
            base.Dispose(disposing);
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            int d = (int)(72 * Math.Min(_scale, 1.08f));
            UiDraw.Avatar(e.Graphics,
                new Rectangle((Width - d) / 2, 4 + (72 - d) / 2, d, d),
                _p.Label, Profile.DerivedIndex(_p.Id), 22f);
        }
    }

    // First-open / edit profile sheet: username, avatar initials +
    // colour, optional private mode with optional 10-character key
    // (blank = generate, or keep current when editing). Mutates
    // state/gate and
    // reports via onSaved(generatedKeyOrNull); caller persists.
    internal sealed class ProfileDialog : Form
    {
        private readonly AppState _state;
        private readonly PrivateKeyGate _gate;
        private readonly bool _firstOpen;
        private readonly Action<string> _onSaved;
        private int _chosenColor;
        private bool _saved;
        private readonly TextBox _name = new TextBox();
        private readonly TextBox _key = new TextBox();
        private readonly CheckBox _private = new CheckBox();
        private readonly Label _error = new Label();
        private readonly Panel _preview = new Panel();
        private readonly Panel[] _swatches = new Panel[8];

        public ProfileDialog(AppState state, PrivateKeyGate gate,
                             bool firstOpen, Action<string> onSaved)
        {
            _state = state; _gate = gate;
            _firstOpen = firstOpen; _onSaved = onSaved;
            _chosenColor = state.AvatarColorIndex;
            Text = "PlaneChat";
            ClientSize = new Size(420, 640);
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = UiDraw.Grouped;
            Font = new Font("Segoe UI", 10f);
            UiDraw.GlassFadeIn(this);

            var card = new RoundedPanel
            {
                Location = new Point(16, 16),
                Size = new Size(388, 608), Radius = 28,
                Fill = UiDraw.Dark ? Color.FromArgb(247, 28, 28, 30)
                    : Color.FromArgb(247, 255, 255, 255)
            };
            Controls.Add(card);

            if (firstOpen)
            {
                var step = new Label
                {
                    Text = "● ○   Step 1 of 2",
                    ForeColor = UiDraw.Muted,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Location = new Point(24, 2), Size = new Size(340, 18)
                };
                card.Controls.Add(step);
            }
            var title = new Label
            {
                Text = firstOpen ? "Welcome to PlaneChat" : "Your profile",
                Font = new Font("Segoe UI", 18f, FontStyle.Bold),
                ForeColor = UiDraw.Ink, TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(24, 20), Size = new Size(340, 32)
            };
            var sub = new Label
            {
                Text = "Pick the name people nearby will see. No account, " +
                       "nothing leaves this PC except your name.",
                ForeColor = UiDraw.Muted,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(34, 54), Size = new Size(320, 36)
            };
            _preview.Location = new Point(152, 96);
            _preview.Size = new Size(84, 84);
            _preview.Paint += (s, e) => UiDraw.Avatar(e.Graphics,
                new Rectangle(0, 0, 84, 84),
                string.IsNullOrWhiteSpace(_name.Text) ? "?" : _name.Text,
                _chosenColor, 28f);
            _name.Location = new Point(44, 196);
            _name.Size = new Size(300, 28);
            _name.MaxLength = 40;
            _name.Text = firstOpen && state.MyLabel == "Passenger"
                ? "" : state.MyLabel;
            _name.TextChanged += (s, e) => _preview.Invalidate();
            card.Controls.AddRange(new Control[]
                { title, sub, _preview, _name });

            for (int i = 0; i < 8; i++)
            {
                int index = i;
                var sw = new Panel
                {
                    Location = new Point(52 + (i % 4) * 76, 240 + (i / 4) * 60),
                    Size = new Size(48, 48), Cursor = Cursors.Hand,
                    AccessibleName = "Avatar colour " + Profile.ColorNames[i]
                };
                sw.Paint += (s, e) =>
                {
                    e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                    using (var brush = new SolidBrush(
                               Color.FromArgb(Profile.ColorAt(index))))
                        e.Graphics.FillEllipse(brush, 2, 2, 44, 44);
                    if (index == _chosenColor)
                    {
                        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                        using (var pen = new Pen(UiDraw.Ink, 3f))
                            e.Graphics.DrawEllipse(pen, 1, 1, 46, 46);
                        using (var font = new Font("Segoe UI", 14f,
                                                   FontStyle.Bold))
                        using (var white = new SolidBrush(Color.White))
                        using (var fmt = new StringFormat
                               { Alignment = StringAlignment.Center,
                                 LineAlignment = StringAlignment.Center })
                            e.Graphics.DrawString("✓", font, white,
                                new Rectangle(0, 0, 48, 48), fmt);
                    }
                };
                sw.Click += (s, e) =>
                {
                    _chosenColor = index;
                    _preview.Invalidate();
                    foreach (var x in _swatches) x.Invalidate();
                };
                _swatches[i] = sw;
                card.Controls.Add(sw);
            }

            _private.Text = "Private mode — require my key";
            _private.Checked = gate.Enabled;
            _private.Location = new Point(44, 372);
            _private.Size = new Size(300, 26);
            _key.Location = new Point(44, 404);
            _key.Size = new Size(300, 28);
            _key.MaxLength = 10;
            _key.UseSystemPasswordChar = true;
            _key.CharacterCasing = CharacterCasing.Upper;
            _key.PlaceholderText = "10 letters/numbers";
            _key.TextAlign = HorizontalAlignment.Center;
            _key.Font = new Font("Segoe UI", 14f);
            _key.KeyPress += (s, e) =>
            {
                char c = e.KeyChar;
                bool ok = (c >= 'A' && c <= 'Z') ||
                          (c >= 'a' && c <= 'z') ||
                          (c >= '0' && c <= '9') || char.IsControl(c);
                if (!ok) e.Handled = true;
            };
            var keyHint = new Label
            {
                Text = gate.Enabled
                    ? "10 letters/numbers above, case doesn't matter " +
                      "(blank keeps current). Off: anyone nearby can " +
                      "message you, no code."
                    : "10 letters/numbers above, case doesn't matter " +
                      "(optional — blank generates one). Off: anyone " +
                      "nearby can message you, no code.",
                ForeColor = UiDraw.Muted,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(34, 438), Size = new Size(320, 40)
            };
            _error.ForeColor = UiDraw.Red;
            _error.TextAlign = ContentAlignment.MiddleCenter;
            _error.Location = new Point(24, 482);
            _error.Size = new Size(340, 22);
            card.Controls.AddRange(new Control[]
                { _private, _key, keyHint, _error });
            _key.Enabled = _private.Checked;
            _private.CheckedChanged += (s, e) => _key.Enabled = _private.Checked;

            var save = new Button
            {
                Text = firstOpen ? "Continue" : "Save profile",
                FlatStyle = FlatStyle.Flat, BackColor = UiDraw.Blue,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                Location = new Point(44, 512), Size = new Size(300, 46)
            };
            save.FlatAppearance.BorderSize = 0;
            save.Click += (s, e) => SaveProfile();
            card.Controls.Add(save);
            AcceptButton = save;
            if (!firstOpen)
            {
                var cancel = new Button
                {
                    Text = "Cancel", DialogResult = DialogResult.Cancel,
                    FlatStyle = FlatStyle.Flat, ForeColor = UiDraw.Blue,
                    Location = new Point(144, 564), Size = new Size(100, 32)
                };
                cancel.FlatAppearance.BorderSize = 0;
                card.Controls.Add(cancel);
                CancelButton = cancel;
            }
            FormClosing += (s, e) =>
            {
                // First open must choose a profile (name at least).
                if (_firstOpen && !_saved) e.Cancel = true;
            };
        }

        private void SaveProfile()
        {
            string name = _name.Text.Trim();
            string key = _key.Text.Trim();
            if (name.Length == 0) { _error.Text = "Pick a name first."; return; }
            if (_private.Checked && key.Length > 0 &&
                !PrivateKeyGate.IsKeyFormat(key))
            { _error.Text = "Key must be exactly 10 letters/numbers " +
                  "— case doesn't matter, no symbols or spaces.";
              return; }
            _state.MyLabel = name;
            _state.AvatarColorIndex = _chosenColor;
            _state.ProfileChosen = true;
            string generated = null;
            if (_private.Checked)
            {
                if (key.Length > 0) _gate.SetMyKey(key);
                else if (!_gate.Enabled)
                {
                    generated = PrivateKeyGate.GenerateKey();
                    _gate.SetMyKey(generated);
                }
            }
            else if (_gate.Enabled) _gate.Disable();
            _saved = true;
            DialogResult = DialogResult.OK;
            Close();
            _onSaved?.Invoke(generated);
        }
    }

    // Onboarding step 2: pairing/Bluetooth connect. No pairing code
    // to type — nearby PlaneChat devices find and connect to each
    // other automatically over BLE. Windows has no per-app Bluetooth
    // permission prompt; if Bluetooth is off, the settings button
    // opens Windows Bluetooth settings. Private key (step 1) is a
    // separate message gate, not pairing.
    internal sealed class BluetoothDialog : Form
    {
        private readonly Action _onConnect;
        private readonly Action _onFinish;
        private readonly Label _status = new Label();
        private bool _finished;

        public BluetoothDialog(AppState state, PrivateKeyGate gate,
            string generatedKey, Action onConnect, Action onFinish)
        {
            _onConnect = onConnect; _onFinish = onFinish;
            Text = "PlaneChat";
            ClientSize = new Size(420, 640);
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = UiDraw.Grouped;
            Font = new Font("Segoe UI", 10f);
            UiDraw.GlassFadeIn(this);

            var card = new RoundedPanel
            {
                Location = new Point(16, 16),
                Size = new Size(388, 608), Radius = 28,
                Fill = UiDraw.Dark ? Color.FromArgb(247, 28, 28, 30)
                    : Color.FromArgb(247, 255, 255, 255)
            };
            Controls.Add(card);
            var step = new Label
            {
                Text = "○ ●   Step 2 of 2", ForeColor = UiDraw.Muted,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(24, 14), Size = new Size(340, 20)
            };
            var title = new Label
            {
                Text = "Connect over Bluetooth",
                Font = new Font("Segoe UI", 18f, FontStyle.Bold),
                ForeColor = UiDraw.Ink,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(24, 38), Size = new Size(340, 32)
            };
            var preview = new Panel
            {
                Location = new Point(152, 82), Size = new Size(84, 84)
            };
            preview.Paint += (s, e) => UiDraw.Avatar(e.Graphics,
                new Rectangle(0, 0, 84, 84), state.MyLabel,
                state.AvatarColorIndex, 28f);
            var body = new Label
            {
                Text = "You appear as " + state.MyLabel + ". PlaneChat " +
                    "finds people nearby and connects automatically — " +
                    "no pairing code, no account, no internet. " +
                    (gate.Enabled
                        ? "Private mode is on: people need your " +
                          "10-character key before they can message you."
                        : "Anyone nearby can click your name and " +
                          "message you, no code needed."),
                ForeColor = UiDraw.Muted,
                TextAlign = ContentAlignment.MiddleCenter,
                Location = new Point(34, 180), Size = new Size(320, 84)
            };
            card.Controls.AddRange(new Control[]
                { step, title, preview, body });
            int y = 272;
            if (generatedKey != null)
            {
                var keyNote = new Label
                {
                    Text = "Your private key is:  " +
                        PrivateKeyGate.Normalize(generatedKey) +
                        "\nShare code:  " + gate.ShareCode(generatedKey) +
                        "\nGive it face-to-face to people who may " +
                        "message you. Shown only this once; only a " +
                        "verifier is stored.",
                    ForeColor = UiDraw.Ink,
                    TextAlign = ContentAlignment.MiddleCenter,
                    BackColor = UiDraw.Grouped,
                    Location = new Point(34, y), Size = new Size(320, 76)
                };
                card.Controls.Add(keyNote);
                var copyCode = new Button
                {
                    Text = "Copy share code", FlatStyle = FlatStyle.Flat,
                    ForeColor = UiDraw.Blue,
                    Location = new Point(44, y + 80),
                    Size = new Size(300, 34)
                };
                copyCode.FlatAppearance.BorderSize = 0;
                string code = gate.ShareCode(generatedKey);
                copyCode.Click += (a, b) =>
                {
                    try { Clipboard.SetText(code); } catch { }
                    copyCode.Text = "Copied — share face-to-face only";
                };
                card.Controls.Add(copyCode);
                y += 122;
            }
            _status.Text = "Bluetooth hasn't started yet.";
            _status.ForeColor = UiDraw.Muted;
            _status.TextAlign = ContentAlignment.MiddleCenter;
            _status.Location = new Point(34, y);
            _status.Size = new Size(320, 40);
            card.Controls.Add(_status);
            y += 48;

            var finish = new Button
            {
                Text = "Not now", FlatStyle = FlatStyle.Flat,
                ForeColor = UiDraw.Blue,
                Font = new Font("Segoe UI", 11f, FontStyle.Bold),
                Location = new Point(44, y + 96), Size = new Size(300, 42)
            };
            finish.FlatAppearance.BorderSize = 0;
            finish.Click += (s, e) =>
            {
                _finished = true;
                DialogResult = DialogResult.OK;
                Close();
                _onFinish?.Invoke();
            };
            var connect = new Button
            {
                Text = "Turn on Bluetooth & connect",
                FlatStyle = FlatStyle.Flat, BackColor = UiDraw.Blue,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                Location = new Point(44, y), Size = new Size(300, 46)
            };
            connect.FlatAppearance.BorderSize = 0;
            connect.Click += (s, e) =>
            {
                connect.Text = "Try connecting again";
                finish.Text = "See who's nearby";
                _status.Text = "Starting Bluetooth… people nearby " +
                    "will pop into Nearby. If nobody appears, check " +
                    "Bluetooth is on (button below) and PlaneChat is " +
                    "open on the other device.";
                _onConnect?.Invoke();
            };
            var settings = new Button
            {
                Text = "Open Windows Bluetooth settings",
                FlatStyle = FlatStyle.Flat, ForeColor = UiDraw.Blue,
                Location = new Point(44, y + 52), Size = new Size(300, 36)
            };
            settings.FlatAppearance.BorderSize = 0;
            settings.Click += (s, e) =>
            {
                try
                {
                    System.Diagnostics.Process.Start(
                        new System.Diagnostics.ProcessStartInfo(
                            "ms-settings:bluetooth")
                        { UseShellExecute = true });
                }
                catch
                {
                    _status.Text = "Open Windows Settings > Bluetooth " +
                        "& devices to turn Bluetooth on.";
                }
            };
            card.Controls.AddRange(new Control[]
                { connect, settings, finish });
            AcceptButton = connect;
            FormClosing += (s, e) =>
            {
                // Must finish (connect or Not now) to reach Nearby.
                if (!_finished) e.Cancel = true;
            };
        }
    }
}

// MainForm.cs — PlaneChat Windows. Native WinForms, zero HTML/WebView.
// Apple Messages vibe: iMessage blue/grey bubbles, Liquid Glass-style
// sheets/segmented chrome, SF-like type (Segoe UI; SF can't be
// bundled), minimal chrome. AirDrop-style nearby left (avatar circles
// pop in over a searching radar, tap to message — no code unless they
// show a lock), conversation right, Outbox + Settings tabs.
// No sample people or chats: empty state until someone announces nearby.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;
using PlaneChat.Ble;
using PlaneChat.Protocol;
using PlaneChat.Storage;

namespace PlaneChat
{
    public sealed class MainForm : Form
    {
        // Apple system palette (see UiDraw in ProfileUi.cs).
        private static readonly Color Sky = UiDraw.Blue;
        private static readonly Color Ink = UiDraw.Ink;
        private static readonly Color Muted = UiDraw.Muted;
        private static readonly Color Hairline = UiDraw.Hairline;
        private static readonly Color BubbleIn = UiDraw.BubbleGrey;

        private readonly EncryptedStore _store = new EncryptedStore();
        private AppState _state;
        private MeshRouter _router;
        private NearbyBle _ble;
        private PrivateKeyGate _gate;

        private ListBox _passengerList, _outboxList;
        private FlowLayoutPanel _thread;
        private TextBox _composer;
        private Label _status, _threadTitle, _threadSub;
        private CheckBox _privateToggle;
        private Panel _chatPanel, _outboxPanel, _settingsPanel;
        private FlowLayoutPanel _nearbyFlow;
        private RadarControl _radar;
        private Label _nearbyHint, _settingsName, _settingsSub;
        private Panel _settingsAvatar;
        private readonly List<Button> _tabButtons = new List<Button>();
        private readonly HashSet<string> _seenNearby = new HashSet<string>();
        private bool _syncingToggle;
        private string _selectedId;
        private int _lastThreadWidth;
        private string _tab = "Nearby";

        public MainForm()
        {
            Text = "PlaneChat";
            // ClientSize (not Width/Height) so the usable area is the
            // same regardless of border/title-bar thickness at any DPI.
            ClientSize = new Size(960, 620);
            MinimumSize = new Size(720, 480);
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.White;
            Font = new Font("Segoe UI", 10f);
            Load += (s, e) =>
            {
                // Never open larger than the usable screen (small
                // laptop / split-screen): shrink to fit, min size wins
                // only if the screen itself is smaller than that.
                var area = Screen.FromControl(this).WorkingArea;
                if (Width > area.Width) Width = area.Width;
                if (Height > area.Height) Height = area.Height;
            };
            LoadState();
            BuildUi();
            // First open: two-step onboarding — (1) username/colour/
            // private key, (2) Bluetooth connect — before BLE starts,
            // so the first hello carries the saved profile. Existing
            // users are not nagged; an interruption between steps
            // resumes at step 2. Username/profile persist in the
            // encrypted on-device cache and survive restart.
            switch (OnboardingStepNow())
            {
                case OnboardingStep.Profile:
                    ShowProfileSheet(firstOpen: true);
                    break;
                case OnboardingStep.Bluetooth:
                    ShowBluetoothStep(generatedKey: null);
                    break;
                default:
                    StartBle();
                    break;
            }
            RefreshAll();
        }

        private void LoadState()
        {
            try { _state = _store.Load(); } catch { _state = null; }
            _state ??= new AppState();
            _state.PeerVerifiers ??= new Dictionary<string, string>();
            foreach (var p in _state.Passengers) p.Nearby = false;
            _gate = new PrivateKeyGate(_state);
            _router = new MeshRouter(_state.MyId, _state.MyLabel, _gate);
            _router.PassengerNearby += (id, label, priv) => Ui(() =>
            {
                var p = Find(id);
                if (p == null)
                {
                    p = new Passenger { Id = id, Label = label };
                    _state.Passengers.Add(p);
                }
                p.Label = label; p.Nearby = true;
                p.LastSeenMs = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
                p.PrivateRequired = priv != null && priv.Required;
                p.PrivateSalt = priv?.Salt;
                p.PrivateChallenge = priv?.Challenge;
                Save(); RefreshAll();
                _ = FlushOutboxAsync();
            });
            _router.DirectorySeen += entries => Ui(() =>
            {
                foreach (var e in entries)
                {
                    if (e.PeerId == _state.MyId) continue;
                    var p = Find(e.PeerId);
                    if (p == null)
                    {
                        p = new Passenger { Id = e.PeerId, Label = e.Name };
                        _state.Passengers.Add(p);
                    }
                    p.Label = e.Name; p.Nearby = true;
                    p.PrivateRequired = e.Private != null && e.Private.Required;
                    p.PrivateSalt = e.Private?.Salt;
                    p.PrivateChallenge = e.Private?.Challenge;
                }
                Save(); RefreshAll();
            });
            _router.PassengerLeft += id => Ui(() =>
            {
                var p = Find(id);
                if (p != null) { p.Nearby = false; p.SignalDbm = null; }
                _seenNearby.Remove(id);
                RefreshAll();
            });
            _router.PassengerSignal += (id, dbm) => Ui(() =>
            {
                var p = Find(id); if (p == null) return;
                bool bucketChanged = Profile.SignalBucket(p.SignalDbm) !=
                                     Profile.SignalBucket(dbm);
                p.SignalDbm = dbm;
                // Re-render only on closeness-bucket change (no flicker).
                if (bucketChanged && _tab == "Nearby") RefreshAll();
            });
            _router.TextReceived += incoming => Ui(() =>
            {
                var p = Find(incoming.FromId);
                if (p == null)
                {
                    p = new Passenger { Id = incoming.FromId,
                        Label = incoming.FromLabel, Nearby = true };
                    _state.Passengers.Add(p);
                }
                if (_state.Messages.Any(m => m.Mid == incoming.Mid)) return;
                _state.Messages.Add(new ChatMessage { Mid = incoming.Mid,
                    PassengerId = p.Id, Body = incoming.Body, Mine = false,
                    SentAt = incoming.SentAt ??
                        DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                    State = MessageState.Received });
                Save(); RefreshAll();
            });
            _router.Log += msg => Ui(() => _status.Text = msg);
            _ble = new NearbyBle(_router);
            _ble.Log += msg => Ui(() => _status.Text = msg);
            Save();
        }

        private void Save() { try { _store.Save(_state); } catch { } }
        private void Ui(Action a)
        {
            if (IsDisposed) return;
            if (InvokeRequired) BeginInvoke(a); else a();
        }
        private Passenger Find(string id) =>
            _state.Passengers.FirstOrDefault(p => p.Id == id);
        private OnboardingStep OnboardingStepNow() => Onboarding.Step(
            _state.ProfileChosen, _state.OnboardingDone,
            _state.MyLabel != "Passenger" || _state.Messages.Count > 0);

        private async void StartBle()
        {
            if (_state.HostForOthers) await _ble.StartHostingAsync();
            if (_state.LookForPassengers) _ble.StartLooking();
            Ui(() => _status.Text = _ble.HostStatus + "  ·  " + _ble.GuestStatus);
        }

        private void BuildUi()
        {
            var header = new TableLayoutPanel { Dock = DockStyle.Top,
                Height = 58, BackColor = Color.White, ColumnCount = 3,
                Padding = new Padding(16, 0, 16, 0) };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            var title = new Label { Text = "✈  PlaneChat",
                Font = new Font("Segoe UI", 16f, FontStyle.Bold), ForeColor = Ink,
                AutoSize = true, Anchor = AnchorStyles.Left,
                Margin = new Padding(0, 14, 0, 0) };
            // Flexible middle column: ellipsises at narrow widths
            // instead of running under the gear button.
            _status = new Label { ForeColor = Muted, AutoSize = false,
                AutoEllipsis = true, Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft,
                Margin = new Padding(16, 0, 12, 0) };
            // Main stays clean AirDrop-style Nearby: profile, pairing/
            // Bluetooth and private-key controls live behind this
            // gear (Settings), not cluttering the header.
            var gear = new Button { Text = "⚙  Settings", AutoSize = true,
                FlatStyle = FlatStyle.Flat, ForeColor = Muted,
                BackColor = UiDraw.Grouped, Anchor = AnchorStyles.Right,
                MinimumSize = new Size(0, 34),
                Margin = new Padding(0, 12, 0, 0),
                AccessibleName =
                    "Settings: profile, Bluetooth and private key" };
            gear.FlatAppearance.BorderColor = Hairline;
            gear.Click += (s, e) => { _tab = "Settings"; RefreshAll(); };
            header.Controls.Add(title, 0, 0);
            header.Controls.Add(_status, 1, 0);
            header.Controls.Add(gear, 2, 0);

            // Liquid Glass segmented control: grouped-grey track,
            // white selected pill (restyled in RefreshAll).
            var tabs = new Panel { Dock = DockStyle.Top, Height = 44,
                BackColor = UiDraw.Grouped };
            int x = 16;
            foreach (string name in new[] { "Nearby", "Outbox" })
            {
                var b = new Button { Text = name, FlatStyle = FlatStyle.Flat,
                    Location = new Point(x, 6), Size = new Size(96, 32),
                    BackColor = Color.White, ForeColor = Ink, Tag = name };
                b.FlatAppearance.BorderSize = 0;
                b.Click += (s, e) => { _tab = (string)((Button)s).Tag; RefreshAll(); };
                _tabButtons.Add(b);
                tabs.Controls.Add(b); x += 100;
            }

            _chatPanel = BuildChatPanel();
            _outboxPanel = BuildOutboxPanel();
            _settingsPanel = BuildSettingsPanel();
            foreach (var p in new[] { _chatPanel, _outboxPanel, _settingsPanel })
                p.Dock = DockStyle.Fill;
            Controls.Add(_settingsPanel); Controls.Add(_outboxPanel);
            Controls.Add(_chatPanel); Controls.Add(tabs); Controls.Add(header);
            FormClosing += (s, e) => { Save(); _ble.Dispose(); };
        }

        private Panel BuildChatPanel()
        {
            var panel = new Panel { BackColor = Color.White };
            _passengerList = new ListBox { Dock = DockStyle.Fill,
                BorderStyle = BorderStyle.None, Font = new Font("Segoe UI", 10.5f),
                ItemHeight = 52, DrawMode = DrawMode.OwnerDrawFixed,
                IntegralHeight = false, HorizontalScrollbar = false };
            _passengerList.DrawItem += DrawPassenger;
            _passengerList.SelectedIndexChanged += (s, e) =>
            {
                if (_passengerList.SelectedItem is Passenger p)
                    SelectPassenger(p.Id, askKey: true);
            };
            var right = new Panel { Dock = DockStyle.Fill, BackColor = Color.White };
            _threadTitle = new Label { Dock = DockStyle.Top, Height = 30,
                Font = new Font("Segoe UI", 13f, FontStyle.Bold), ForeColor = Ink,
                AutoEllipsis = true, Padding = new Padding(16, 8, 16, 0) };
            _threadSub = new Label { Dock = DockStyle.Top, Height = 22,
                ForeColor = Muted, AutoEllipsis = true,
                Padding = new Padding(16, 0, 16, 0) };
            _thread = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoScroll = true,
                FlowDirection = FlowDirection.TopDown, WrapContents = false,
                Padding = new Padding(16), BackColor = Color.White };
            var bar = new Panel { Dock = DockStyle.Bottom, Height = 60,
                BackColor = Color.White, Padding = new Padding(16, 10, 16, 10) };
            _composer = new TextBox { Dock = DockStyle.Fill,
                Font = new Font("Segoe UI", 11f),
                BorderStyle = BorderStyle.FixedSingle,
                MaxLength = PlaneChatProtocol.MaxTextChars };
            _composer.KeyDown += (s, e) =>
            { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; _ = SendAsync(); } };
            var send = new Button { Text = "Send", Dock = DockStyle.Right, Width = 88,
                FlatStyle = FlatStyle.Flat, BackColor = Sky, ForeColor = Color.White };
            send.FlatAppearance.BorderSize = 0;
            send.Click += (s, e) => _ = SendAsync();
            var attach = new Button { Text = "Attach", Dock = DockStyle.Left,
                Width = 76, FlatStyle = FlatStyle.Flat, BackColor = Color.White,
                ForeColor = Sky, AccessibleName =
                    "Attach photo or video for Windows Share / nearby sharing (not AirDrop)" };
            attach.FlatAppearance.BorderColor = Hairline;
            attach.Click += (s, e) => AttachMedia();
            // Docking is processed in reverse add order: attach (left)
            // and send (right) claim their edges, composer fills.
            bar.Controls.Add(_composer); bar.Controls.Add(send);
            bar.Controls.Add(attach);
            right.Controls.Add(_thread); right.Controls.Add(bar);
            right.Controls.Add(_threadSub); right.Controls.Add(_threadTitle);
            // Resizable split: list 220-320px, thread keeps >=340px,
            // so the 720px minimum window never squeezes either side
            // into horizontal scrolling. FixedPanel.None lets both
            // panes share extra width proportionally on resize.
            var split = new SplitContainer { Dock = DockStyle.Fill,
                Size = new Size(960, 500),
                Orientation = Orientation.Vertical, SplitterWidth = 1,
                BackColor = Hairline, FixedPanel = FixedPanel.None };
            split.Panel1.BackColor = Color.White;
            split.Panel2.BackColor = Color.White;
            // Left pane: AirDrop-style Nearby (radar + avatar circles)
            // over Recent chats.
            var left = new TableLayoutPanel { Dock = DockStyle.Fill,
                ColumnCount = 1, RowCount = 2, BackColor = Color.White };
            left.RowStyles.Add(new RowStyle(SizeType.Percent, 62f));
            left.RowStyles.Add(new RowStyle(SizeType.Percent, 38f));
            var nearbyPanel = new Panel { Dock = DockStyle.Fill,
                BackColor = Color.White };
            var nearbyTitle = new Label { Text = "Nearby",
                Font = new Font("Segoe UI", 20f, FontStyle.Bold),
                ForeColor = Ink, Dock = DockStyle.Top, Height = 38,
                Padding = new Padding(16, 8, 16, 0) };
            _nearbyHint = new Label { ForeColor = Muted,
                Dock = DockStyle.Top, Height = 34, AutoEllipsis = true,
                Padding = new Padding(16, 0, 16, 0) };
            _radar = new RadarControl { Dock = DockStyle.Top, Height = 132 };
            _nearbyFlow = new FlowLayoutPanel { Dock = DockStyle.Fill,
                AutoScroll = true, WrapContents = true,
                Padding = new Padding(8), BackColor = Color.White };
            nearbyPanel.Controls.Add(_nearbyFlow);
            nearbyPanel.Controls.Add(_radar);
            nearbyPanel.Controls.Add(_nearbyHint);
            nearbyPanel.Controls.Add(nearbyTitle);
            var recentPanel = new Panel { Dock = DockStyle.Fill,
                BackColor = Color.White };
            var recentTitle = new Label { Text = "Recent",
                Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                ForeColor = Ink, Dock = DockStyle.Top, Height = 30,
                Padding = new Padding(16, 6, 16, 0) };
            recentPanel.Controls.Add(_passengerList);
            recentPanel.Controls.Add(recentTitle);
            left.Controls.Add(nearbyPanel, 0, 0);
            left.Controls.Add(recentPanel, 0, 1);
            split.Panel1.Controls.Add(left);
            split.Panel2.Controls.Add(right);
            split.Panel1MinSize = 220;
            split.Panel2MinSize = 340;
            // SplitterDistance must be set after min sizes and only
            // once the control has a plausible width.
            split.HandleCreated += (s, e) =>
            {
                try { split.SplitterDistance = 264; } catch { }
            };
            panel.Controls.Add(split);
            // Re-wrap bubbles when the thread pane changes width
            // materially (window resize / splitter drag).
            _thread.SizeChanged += (s, e) =>
            {
                if (Math.Abs(_thread.ClientSize.Width - _lastThreadWidth) > 24
                    && _thread.ClientSize.Width > 0)
                    RefreshThread();
            };
            return panel;
        }

        private Panel BuildOutboxPanel()
        {
            var panel = new Panel { BackColor = Color.White, Padding = new Padding(16) };
            _outboxList = new ListBox { Dock = DockStyle.Fill,
                BorderStyle = BorderStyle.None, Font = new Font("Segoe UI", 10.5f),
                ItemHeight = 34 };
            panel.Controls.Add(_outboxList);
            return panel;
        }

        private Panel BuildSettingsPanel()
        {
            var panel = new Panel { BackColor = Color.White,
                Padding = new Padding(24), AutoScroll = true };
            var flow = new FlowLayoutPanel { Dock = DockStyle.Fill,
                FlowDirection = FlowDirection.TopDown, WrapContents = false };
            var back = FlatButton("‹ Nearby");
            back.Click += (s, e) => { _tab = "Nearby"; RefreshAll(); };
            flow.Controls.Add(back);
            flow.Controls.Add(Heading("Settings"));
            flow.Controls.Add(Heading("You"));
            var card = new RoundedPanel { Size = new Size(420, 84),
                Radius = 16, Fill = UiDraw.Grouped,
                Margin = new Padding(0, 4, 0, 4) };
            _settingsAvatar = new Panel { Location = new Point(16, 16),
                Size = new Size(52, 52), BackColor = UiDraw.Grouped };
            _settingsAvatar.Paint += (s, e) => UiDraw.Avatar(e.Graphics,
                new Rectangle(0, 0, 52, 52), _state.MyLabel,
                _state.AvatarColorIndex, 18f);
            _settingsName = new Label { Location = new Point(82, 16),
                Size = new Size(320, 26), AutoEllipsis = true,
                Font = new Font("Segoe UI", 14f, FontStyle.Bold),
                ForeColor = Ink };
            _settingsSub = new Label { Location = new Point(82, 44),
                Size = new Size(320, 22), ForeColor = Muted };
            card.Controls.AddRange(new Control[]
                { _settingsAvatar, _settingsName, _settingsSub });
            flow.Controls.Add(card);
            var editProfile = FlatButton("Edit profile…");
            editProfile.Click += (s, e) => ShowProfileSheet(firstOpen: false);
            flow.Controls.Add(editProfile);
            flow.Controls.Add(Note("Your id is " + _state.MyId + ". Your " +
                "username is saved in the encrypted cache on this PC, " +
                "survives restart, and is what people nearby see — " +
                "edit it any time above and the new name is broadcast " +
                "to nearby devices straight away. Your avatar colour " +
                "is saved on this PC (other devices show a colour " +
                "from your id)."));

            flow.Controls.Add(Heading("Bluetooth & pairing"));
            flow.Controls.Add(Note("No pairing code: nearby PlaneChat " +
                "devices find and connect to each other automatically " +
                "over Bluetooth LE."));
            var connect = FlatButton("Connect / restart Bluetooth");
            connect.Click += (s, e) => StartBle();
            var btSettings = FlatButton("Open Windows Bluetooth settings");
            btSettings.Click += (s, e) =>
            {
                try
                {
                    Process.Start(new ProcessStartInfo(
                        "ms-settings:bluetooth") { UseShellExecute = true });
                }
                catch
                {
                    _status.Text = "Open Windows Settings > Bluetooth " +
                        "& devices to turn Bluetooth on.";
                }
            };
            var btRow = new FlowLayoutPanel { AutoSize = true };
            btRow.Controls.AddRange(new Control[] { connect, btSettings });
            flow.Controls.Add(btRow);
            var host = new CheckBox { Text = "Be visible + pass messages on (host)",
                Checked = _state.HostForOthers, AutoSize = true };
            host.CheckedChanged += async (s, e) =>
            {
                _state.HostForOthers = host.Checked; Save();
                if (host.Checked) await _ble.StartHostingAsync(); else _ble.StopHosting();
                _status.Text = _ble.HostStatus;
            };
            var look = new CheckBox { Text = "Look for nearby passengers",
                Checked = _state.LookForPassengers, AutoSize = true };
            look.CheckedChanged += (s, e) =>
            {
                _state.LookForPassengers = look.Checked; Save();
                if (look.Checked) _ble.StartLooking(); else _ble.StopLooking();
                _status.Text = _ble.GuestStatus;
            };
            flow.Controls.Add(host); flow.Controls.Add(look);
            flow.Controls.Add(Note("Chats, outbox and key hashes are encrypted on " +
                "this PC (AES-256-GCM, key wrapped by Windows DPAPI). Bluetooth " +
                "traffic itself is not encrypted."));

            flow.Controls.Add(Heading("Private mode"));
            _privateToggle = new CheckBox { Text = "Require my key",
                AutoSize = true, Checked = _gate.Enabled, ForeColor = Ink,
                MinimumSize = new Size(0, 32) };
            _privateToggle.CheckedChanged += (s, e) =>
            {
                if (_syncingToggle) return;
                if (_privateToggle.Checked &&
                    _state.MyPrivateVerifier == null)
                {
                    SetMyKeyDialog();
                    _syncingToggle = true;
                    _privateToggle.Checked = _gate.Enabled;
                    _syncingToggle = false;
                }
                else if (!_privateToggle.Checked && _gate.Enabled)
                {
                    _gate.Disable();
                    _router.ReHelloAll();
                }
                Save(); RefreshAll();
            };
            flow.Controls.Add(_privateToggle);
            flow.Controls.Add(Note("Require my key: other passengers need " +
                "your 5-digit key to message you. They prove it without " +
                "sending the key; only a verifier is stored here. Share " +
                "the code face-to-face. Rotate any time — old proofs die. " +
                "A convenience gate, not strong crypto (5 digits)."));
            var myRow = new FlowLayoutPanel { AutoSize = true };
            var setMine = FlatButton("Set / rotate my key…");
            setMine.Click += (s, e) => SetMyKeyDialog();
            var genMine = FlatButton("Generate my key");
            genMine.Click += (s, e) => ApplyMyKey(PrivateKeyGate.GenerateKey());
            myRow.Controls.AddRange(new Control[] { setMine, genMine });
            flow.Controls.Add(myRow);
            flow.Controls.Add(Note(_gate.Enabled
                ? "Private mode is ON. People need your key to message you."
                : "Private mode is off. Anyone nearby can message you."));
            flow.Controls.Add(Heading("Keys people shared with me"));
            flow.Controls.Add(Note("Enter a share code (PLANECHAT1:…) or " +
                "select a private passenger and enter their 5-digit key. " +
                "PlaneChat caches only a verifier, never the key."));
            var shareBox = new TextBox { Width = 360 };
            flow.Controls.Add(shareBox);
            var shareBtn = FlatButton("Save share code");
            shareBtn.Click += (s, e) =>
            {
                if (PrivateKeyGate.TryParseShareCode(shareBox.Text,
                        out string peerId, out string key))
                {
                    var peer = Find(peerId);
                    if (peer != null && _gate.RememberPeerKey(peer, key))
                    { Save(); _status.Text = "Key saved for " + peer.Label; }
                    else _status.Text = "That passenger isn't known/nearby yet";
                }
                else _status.Text = "Share code looks wrong";
            };
            flow.Controls.Add(shareBtn);
            var who = new ComboBox { Width = 320,
                DropDownStyle = ComboBoxStyle.DropDownList };
            foreach (var p in _state.Passengers) who.Items.Add(p);
            if (who.Items.Count > 0) who.SelectedIndex = 0;
            flow.Controls.Add(who);
            var row = new FlowLayoutPanel { AutoSize = true };
            var enterBtn = FlatButton("Enter their key…");
            enterBtn.Click += (s, e) =>
            { if (who.SelectedItem is Passenger p) EnterPeerKeyDialog(p); };
            var forgetBtn = FlatButton("Forget their key");
            forgetBtn.Click += (s, e) =>
            { if (who.SelectedItem is Passenger p)
              { _gate.ForgetPeerVerifier(p.Id); Save(); RefreshAll(); } };
            row.Controls.AddRange(new Control[] { enterBtn, forgetBtn });
            flow.Controls.Add(row);
            panel.Controls.Add(flow);
            return panel;
        }

        private static Label Heading(string text) => new Label { Text = text,
            AutoSize = true, Font = new Font("Segoe UI", 13f, FontStyle.Bold),
            ForeColor = Ink, Margin = new Padding(0, 14, 0, 6) };
        // AutoSize + MaximumSize wraps to the column and grows
        // vertically instead of clipping at a fixed 42px height
        // (long notes / larger DPI / bigger fonts).
        private static Label Note(string text) => new Label { Text = text,
            AutoSize = true, MaximumSize = new Size(640, 0),
            Margin = new Padding(0, 4, 0, 8), ForeColor = Muted };
        private static Button FlatButton(string text)
        {
            var b = new Button { Text = text, FlatStyle = FlatStyle.Flat,
                AutoSize = true, MinimumSize = new Size(0, 34),
                Padding = new Padding(10, 4, 10, 4),
                BackColor = Color.White, ForeColor = Sky,
                Margin = new Padding(0, 4, 8, 4) };
            b.FlatAppearance.BorderColor = Hairline;
            return b;
        }

        private void DrawPassenger(object sender, DrawItemEventArgs e)
        {
            if (e.Index < 0) return;
            if (!(_passengerList.Items[e.Index] is Passenger p))
            {
                using (var bg0 = new SolidBrush(Color.White))
                using (var muted0 = new SolidBrush(Muted))
                {
                    e.Graphics.FillRectangle(bg0, e.Bounds);
                    e.Graphics.DrawString(
                        _passengerList.Items[e.Index].ToString(), Font,
                        muted0, e.Bounds.X + 16, e.Bounds.Y + 16);
                }
                return;
            }
            bool selected = (e.State & DrawItemState.Selected) != 0;
            using (var bg = new SolidBrush(selected
                       ? Color.FromArgb(240, 249, 255) : Color.White))
                e.Graphics.FillRectangle(bg, e.Bounds);
            string preview = _state.Messages
                .LastOrDefault(m => m.PassengerId == p.Id)?.Body ?? p.StatusText;
            using (var nameFont = new Font("Segoe UI", 10.5f, FontStyle.Bold))
            using (var ink = new SolidBrush(Ink))
            using (var muted = new SolidBrush(Muted))
            using (var sky = new SolidBrush(Sky))
            using (var fmt = new StringFormat
                   { Trimming = StringTrimming.EllipsisCharacter,
                     FormatFlags = StringFormatFlags.NoWrap })
            {
                // Ellipsise to the row's real width (220-320px pane),
                // reserving room for the nearby dot.
                UiDraw.Avatar(e.Graphics, new Rectangle(
                    e.Bounds.X + 12, e.Bounds.Y + 6, 40, 40),
                    p.Label, Profile.DerivedIndex(p.Id), 14f);
                int textWidth = Math.Max(40, e.Bounds.Width - 64 - 26);
                e.Graphics.DrawString(p.Label + (p.PrivateRequired ? "  🔒" : ""),
                    nameFont, ink,
                    new RectangleF(e.Bounds.X + 64, e.Bounds.Y + 6, textWidth, 20), fmt);
                e.Graphics.DrawString(preview, Font, muted,
                    new RectangleF(e.Bounds.X + 64, e.Bounds.Y + 28, textWidth, 18), fmt);
                if (p.Nearby)
                    e.Graphics.FillEllipse(sky, e.Bounds.Right - 22, e.Bounds.Y + 10, 8, 8);
            }
        }

        // ---- private gate ----
        // True when we can prove their key (or they don't require one).
        private bool EnsureProof(Passenger p)
        {
            if (!p.PrivateRequired || _gate.HasPeerVerifier(p.Id)) return true;
            return EnterPeerKeyDialog(p);
        }
        private bool EnterPeerKeyDialog(Passenger p)
        {
            bool saved = false;
            using (var dlg = new PinDialog(p.Label, pin =>
            {
                if (!PrivateKeyGate.IsKeyFormat(pin))
                    return "Key must be exactly 5 digits.";
                if (!_gate.RememberPeerKey(p, pin))
                    return "No salt from " + p.Label + " yet — wait until nearby.";
                saved = true; Save();
                return null;
            }, "Enter " + p.Label + "'s 5-digit key:"))
                dlg.ShowDialog(this);
            return saved;
        }
        private void SetMyKeyDialog()
        {
            using (var dlg = new PinDialog("me", null, "Your new 5-digit key:"))
            {
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                if (!PrivateKeyGate.IsKeyFormat(dlg.Pin))
                { MessageBox.Show(this, "Key must be exactly 5 digits.", "PlaneChat"); return; }
                ApplyMyKey(dlg.Pin);
            }
        }
        private void ApplyMyKey(string key)
        {
            if (!_gate.SetMyKey(key)) return;
            if (_privateToggle != null)
            {
                _syncingToggle = true;
                _privateToggle.Checked = true;
                _syncingToggle = false;
            }
            Save(); _router.ReHelloAll(); RefreshAll();
            MessageBox.Show(this,
                "Your key is now:  " + key + "\nShare code:  " +
                _gate.ShareCode(key) +
                "\n\nShare face-to-face. Shown only this once; only a " +
                "verifier is stored. Old key/proofs no longer work.",
                "PlaneChat — share this key");
        }

        // ---- onboarding / profile sheet (step 1 + Settings edit) ----
        private void ShowProfileSheet(bool firstOpen)
        {
            string generatedKey = null;
            using (var dlg = new ProfileDialog(_state, _gate, firstOpen,
                       generated =>
            {
                generatedKey = generated;
                // Username/colour/key persist in the encrypted
                // on-device cache (survives restart); broadcasting
                // the updated name is the re-hello below (and every
                // later hello carries router.MyLabel).
                _router.MyLabel = _state.MyLabel;
                if (_privateToggle != null)
                {
                    _syncingToggle = true;
                    _privateToggle.Checked = _gate.Enabled;
                    _syncingToggle = false;
                }
                if (firstOpen) _state.OnboardingDone = false;
                Save(); _router.ReHelloAll(); RefreshAll();
                _status.Text = "You are now " + _state.MyLabel;
            }))
                dlg.ShowDialog(this);
            if (firstOpen)
            {
                // Step 2 next; a generated key is shown there once.
                ShowBluetoothStep(generatedKey);
            }
            else if (generatedKey != null)
            {
                MessageBox.Show(this,
                    "Your key is:  " + generatedKey + "\nShare code:  " +
                    _gate.ShareCode(generatedKey) +
                    "\n\nGive it face-to-face to people who may " +
                    "message you. Shown only this once; only a " +
                    "verifier is stored.",
                    "PlaneChat — your private key");
            }
        }

        // Onboarding step 2 (see BluetoothDialog). Finishing lands on
        // clean Nearby; skipping leaves Bluetooth off this session
        // (Settings gear or next launch can start it).
        private void ShowBluetoothStep(string generatedKey)
        {
            using (var dlg = new BluetoothDialog(_state, _gate,
                       generatedKey,
                       onConnect: () => StartBle(),
                       onFinish: () =>
                       {
                           _state.OnboardingDone = true;
                           Save();
                           _tab = "Nearby";
                           RefreshAll();
                       }))
                dlg.ShowDialog(this);
        }

        // ---- chatting ----
        private void SelectPassenger(string id, bool askKey)
        {
            var p = Find(id); if (p == null) return;
            _selectedId = id;
            RefreshThread();
            // Private people stay gated: ask up front (thread stays
            // open if cancelled; sending re-checks). Everyone else:
            // tap and message, no code.
            if (askKey) EnsureProof(p);
        }

        private async Task SendAsync()
        {
            var p = Find(_selectedId);
            string body = _composer.Text.Trim();
            if (p == null || body.Length == 0) return;
            if (!EnsureProof(p)) return;
            _composer.Clear();
            var msg = new ChatMessage { Mid = Identity.NewMessageId(),
                PassengerId = p.Id, Body = body, Mine = true,
                SentAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                State = MessageState.Waiting };
            _state.Messages.Add(msg);
            msg.State = MessageState.Sending; RefreshThread();
            AckStatus? receipt = await _router.SendTextAsync(p.Id, body, msg.Mid,
                _gate.ProofForChat(p, msg.Mid));
            if (receipt == null)
            { msg.State = MessageState.Waiting; QueueIt(msg, "Nobody in range to carry it"); }
            else if (receipt == AckStatus.Accepted) msg.State = MessageState.Delivered;
            else if (receipt == AckStatus.StoredAtRelay) msg.State = MessageState.HeldByHost;
            else if (receipt == AckStatus.PrivateRejected)
            { msg.State = MessageState.Failed; _gate.ForgetPeerVerifier(p.Id);
              QueueIt(msg, "Private key rejected — re-enter their key"); }
            else { msg.State = MessageState.Failed; QueueIt(msg, "Unconfirmed — will retry"); }
            Save(); RefreshAll();
        }

        // ---- photo/video handoff (Windows Share / nearby sharing) ----
        // Windows has no AirDrop, and DataTransferManager from WinForms
        // needs HWND COM interop (IDataTransferManagerInterop) that is
        // unverified here. Honest fallback: pick the file, then open
        // Explorer with it selected so the user can right-click >
        // Share (Windows 11: the Share button) > Nearby sharing.
        // The placeholder is a local note, never sent to the peer and
        // never a delivery claim.
        private void AttachMedia()
        {
            var p = Find(_selectedId);
            if (p == null)
            {
                _status.Text = "Pick a passenger first";
                return;
            }
            string path;
            using (var dialog = new OpenFileDialog
            {
                Title = "Choose a photo or video — " + MediaHandoff.ShareLabel,
                Filter = MediaHandoff.FileDialogFilter,
                Multiselect = false,
                CheckFileExists = true
            })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                path = dialog.FileName;
            }
            if (!MediaHandoff.IsPhotoOrVideo(path))
            {
                MessageBox.Show(this, "Pick a photo or video.", "PlaneChat");
                return;
            }
            var choice = MessageBox.Show(this,
                "PlaneChat chat is text-only over Bluetooth, and Windows " +
                "has no AirDrop.\n\nOpen Explorer with this file selected? " +
                "Then right-click it (Windows 11: use the Share button) " +
                "and choose Share > Nearby sharing, and pick the person. " +
                "Nearby sharing must be on in Settings > System > " +
                "Nearby sharing.\n\nPlaneChat can't confirm they " +
                "received it.",
                MediaHandoff.ShareLabel,
                MessageBoxButtons.OKCancel, MessageBoxIcon.Information);
            if (choice != DialogResult.OK) return;
            try
            {
                Process.Start(new ProcessStartInfo("explorer.exe",
                    MediaHandoff.ExplorerSelectArguments(path))
                    { UseShellExecute = true });
            }
            catch (Exception ex)
            {
                _status.Text = "Couldn't open Explorer: " + ex.Message;
                return;
            }
            _state.Messages.Add(new ChatMessage
            {
                Mid = Identity.NewMessageId(), PassengerId = p.Id,
                Body = MediaHandoff.PlaceholderText(path), Mine = true,
                SentAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                State = MessageState.HandedOff,
                Handoff = MediaHandoff.HandoffKind
            });
            Save(); RefreshAll();
        }

        private void QueueIt(ChatMessage msg, string reason)
        {
            if (_state.Outbox.Any(o => o.Mid == msg.Mid)) return;
            _state.Outbox.Add(new OutboxItem { Mid = msg.Mid, ToId = msg.PassengerId,
                Body = msg.Body, SentAt = msg.SentAt, Reason = reason });
        }

        private async Task FlushOutboxAsync()
        {
            foreach (var item in _state.Outbox.ToList())
            {
                item.Attempts++;
                var peer = Find(item.ToId);
                AckStatus? receipt = await _router.SendTextAsync(
                    item.ToId, item.Body, item.Mid,
                    peer == null ? null : _gate.ProofForChat(peer, item.Mid));
                var msg = _state.Messages.FirstOrDefault(m => m.Mid == item.Mid);
                if (receipt == AckStatus.Accepted ||
                    receipt == AckStatus.StoredAtRelay)
                {
                    _state.Outbox.Remove(item);
                    if (msg != null) msg.State = receipt == AckStatus.Accepted
                        ? MessageState.Delivered : MessageState.HeldByHost;
                }
            }
            Save(); Ui(RefreshAll);
        }

        private void RefreshAll()
        {
            _chatPanel.Visible = _tab == "Nearby";
            _outboxPanel.Visible = _tab == "Outbox";
            _settingsPanel.Visible = _tab == "Settings";
            foreach (var b in _tabButtons)
            {
                bool selected = (string)b.Tag == _tab;
                b.BackColor = selected ? Color.White : UiDraw.Grouped;
                var want = selected ? FontStyle.Bold : FontStyle.Regular;
                if (b.Font.Style != want)
                    b.Font = new Font("Segoe UI", 10f, want);
            }
            // AirDrop-style nearby grid (pop-in once per arrival).
            var nearby = _state.Passengers.Where(p => p.Nearby)
                .OrderBy(p => p.Label).ToList();
            _nearbyHint.Text = nearby.Count == 0
                ? "Searching for people nearby… keep PlaneChat open " +
                  "with Bluetooth on."
                : "Click a person to message — no code needed" +
                  (nearby.Any(p => p.PrivateRequired)
                      ? ", unless they show 🔒." : ".");
            _radar.MyName = _state.MyLabel;
            _radar.MyColorIndex = _state.AvatarColorIndex;
            _radar.Searching = _state.LookForPassengers;
            _radar.Invalidate();
            foreach (Control c in _nearbyFlow.Controls.Cast<Control>().ToList())
                c.Dispose();
            _nearbyFlow.Controls.Clear();
            foreach (var p in nearby)
            {
                var cell = new AvatarCell(p, _seenNearby.Add(p.Id),
                    () => SelectPassenger(p.Id, askKey: true));
                _nearbyFlow.Controls.Add(cell);
            }
            if (_settingsName != null)
            {
                _settingsName.Text = _state.MyLabel;
                _settingsSub.Text = _gate.Enabled
                    ? "🔒 Private — key required to message you"
                    : "Anyone nearby can message you";
                _settingsAvatar.Invalidate();
            }
            _passengerList.Items.Clear();
            foreach (var p in _state.Passengers.Where(p => !p.Nearby)
                         .OrderByDescending(p => p.LastSeenMs))
                _passengerList.Items.Add(p);
            if (_passengerList.Items.Count == 0)
                _passengerList.Items.Add("No recent chats yet");
            if (_selectedId == null && _state.Passengers.Count > 0)
                _selectedId = _state.Passengers[0].Id;
            _outboxList.Items.Clear();
            if (_state.Outbox.Count == 0)
                _outboxList.Items.Add("Outbox is empty — everything has been carried.");
            foreach (var o in _state.Outbox)
                _outboxList.Items.Add("To " + (Find(o.ToId)?.Label ?? o.ToId) +
                    "  ·  " + o.Reason + "  ·  tries " + o.Attempts);
            _outboxList.Items.Add("Stored here for absent passengers: " + _router.StoredCount);
            RefreshThread();
        }

        private void RefreshThread()
        {
            _lastThreadWidth = _thread.ClientSize.Width;
            var p = Find(_selectedId);
            _thread.Controls.Clear();
            if (p == null)
            {
                _threadTitle.Text = "No one nearby yet";
                _threadSub.Text = "Keep PlaneChat open — passengers appear here " +
                                  "when they come in Bluetooth range.";
                return;
            }
            _threadTitle.Text = p.Label;
            _threadSub.Text = Profile.SignalLabel(p.SignalDbm, p.Nearby) +
                (p.PrivateRequired ? "  ·  🔒 needs their key" : "");
            int avail = Math.Max(240,
                _thread.ClientSize.Width - _thread.Padding.Horizontal - 24);
            int bubbleWidth = Math.Min(560, Math.Max(200, (int)(avail * 0.74)));
            foreach (var m in _state.Messages.Where(m => m.PassengerId == p.Id)
                                             .OrderBy(m => m.SentAt))
            {
                string text = m.Body + (m.Mine && m.StateText.Length > 0
                    ? "\n" + m.StateText : "");
                // Measure wrapped height at the real bubble width
                // instead of guessing from character count.
                var measured = TextRenderer.MeasureText(text, Font,
                    new Size(bubbleWidth - 28, int.MaxValue),
                    TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
                _thread.Controls.Add(new BubbleLabel
                {
                    Text = text,
                    AutoSize = false, Width = bubbleWidth,
                    Height = measured.Height + 16,
                    BackColor = m.Mine ? Sky : BubbleIn,
                    ForeColor = m.Mine ? Color.White : Ink,
                    Padding = new Padding(14, 8, 14, 8),
                    Margin = new Padding(
                        m.Mine ? Math.Max(0, avail - bubbleWidth) : 0, 4, 0, 4)
                });
            }
        }
    }

    internal sealed class PinDialog : Form
    {
        private readonly TextBox _pin = new TextBox();
        private readonly Label _error = new Label();
        public string Pin => _pin.Text.Trim();

        // validator: error string to stay open, null to accept.
        public PinDialog(string label, Func<string, string> validator,
                         string prompt = null)
        {
            Text = "PlaneChat";
            ClientSize = new Size(340, 214);
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = Color.White;
            Font = new Font("Segoe UI", 10f);
            var heading = new Label {
                Text = prompt ?? ("Enter 5-digit key for " + label),
                AutoSize = false, Size = new Size(292, 24),
                AutoEllipsis = true, Location = new Point(24, 16) };
            _pin.Location = new Point(24, 52); _pin.Width = 280;
            _pin.MaxLength = 5; _pin.UseSystemPasswordChar = true;
            _pin.Font = new Font("Segoe UI", 16f);
            _pin.TextAlign = HorizontalAlignment.Center;
            _pin.KeyPress += (s, e) =>
            { if (!char.IsDigit(e.KeyChar) && !char.IsControl(e.KeyChar)) e.Handled = true; };
            _error.Location = new Point(24, 94);
            _error.AutoSize = false; _error.Size = new Size(292, 32);
            _error.ForeColor = Color.FromArgb(220, 38, 38);
            var ok = new Button { Text = prompt == null ? "Unlock" : "Set key",
                Location = new Point(140, 138), Size = new Size(80, 36),
                FlatStyle = FlatStyle.Flat,
                BackColor = UiDraw.Blue, ForeColor = Color.White };
            ok.FlatAppearance.BorderSize = 0;
            ok.Click += (s, e) =>
            {
                string error = validator?.Invoke(Pin);
                if (error == null) { DialogResult = DialogResult.OK; Close(); }
                else { _error.Text = error; _pin.Clear(); _pin.Focus(); }
            };
            var cancel = new Button { Text = "Cancel",
                DialogResult = DialogResult.Cancel,
                Location = new Point(228, 138), Size = new Size(88, 36),
                FlatStyle = FlatStyle.Flat };
            Controls.AddRange(new Control[] { heading, _pin, _error, ok, cancel });
            AcceptButton = ok; CancelButton = cancel;
        }
    }
}

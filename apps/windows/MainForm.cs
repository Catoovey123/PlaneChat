// MainForm.cs — PlaneChat Windows. Native WinForms, zero HTML/WebView.
// Sleek minimal: white, sky-blue accent, flat, lots of air. Nearby
// passengers left, conversation right, Outbox + Settings tabs.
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
        private static readonly Color Sky = Color.FromArgb(2, 132, 199);
        private static readonly Color Ink = Color.FromArgb(15, 23, 42);
        private static readonly Color Muted = Color.FromArgb(100, 116, 139);
        private static readonly Color Hairline = Color.FromArgb(226, 232, 240);
        private static readonly Color BubbleIn = Color.FromArgb(241, 245, 249);

        private readonly EncryptedStore _store = new EncryptedStore();
        private AppState _state;
        private MeshRouter _router;
        private NearbyBle _ble;
        private PrivateKeyGate _gate;

        private ListBox _passengerList, _outboxList;
        private FlowLayoutPanel _thread;
        private TextBox _composer, _labelBox;
        private Label _status, _threadTitle, _threadSub;
        private CheckBox _privateToggle;
        private Panel _chatPanel, _outboxPanel, _settingsPanel;
        private string _selectedId;
        private int _lastThreadWidth;
        private string _tab = "Chats";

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
            StartBle();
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
                var p = Find(id); if (p != null) p.Nearby = false;
                RefreshAll();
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
            // instead of running under the toggle.
            _status = new Label { ForeColor = Muted, AutoSize = false,
                AutoEllipsis = true, Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft,
                Margin = new Padding(16, 0, 12, 0) };
            _privateToggle = new CheckBox { Text = "Require my key", AutoSize = true,
                Checked = _state.PrivateModeEnabled, ForeColor = Ink,
                Anchor = AnchorStyles.Right, MinimumSize = new Size(0, 32),
                Margin = new Padding(0, 13, 0, 0) };
            _privateToggle.CheckedChanged += (s, e) =>
            {
                if (_privateToggle.Checked && _state.MyPrivateVerifier == null)
                {
                    SetMyKeyDialog();
                    _privateToggle.Checked = _gate.Enabled;
                }
                else if (!_privateToggle.Checked)
                {
                    _gate.Disable();
                    _router.ReHelloAll();
                }
                Save(); RefreshAll();
            };
            header.Controls.Add(title, 0, 0);
            header.Controls.Add(_status, 1, 0);
            header.Controls.Add(_privateToggle, 2, 0);

            var tabs = new Panel { Dock = DockStyle.Top, Height = 40, BackColor = Color.White };
            int x = 16;
            foreach (string name in new[] { "Chats", "Outbox", "Settings" })
            {
                var b = new Button { Text = name, FlatStyle = FlatStyle.Flat,
                    Location = new Point(x, 4), Size = new Size(96, 32),
                    BackColor = Color.White, ForeColor = Ink, Tag = name };
                b.FlatAppearance.BorderColor = Hairline;
                b.Click += (s, e) => { _tab = (string)((Button)s).Tag; RefreshAll(); };
                tabs.Controls.Add(b); x += 104;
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
            split.Panel1.Controls.Add(_passengerList);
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
            flow.Controls.Add(Heading("You"));
            flow.Controls.Add(Note("Your name nearby (your id is " + _state.MyId + "):"));
            _labelBox = new TextBox { Text = _state.MyLabel, Width = 280 };
            var saveLabel = FlatButton("Save name");
            saveLabel.Click += (s, e) =>
            {
                _state.MyLabel = string.IsNullOrWhiteSpace(_labelBox.Text)
                    ? "Passenger" : _labelBox.Text.Trim();
                _router.MyLabel = _state.MyLabel;
                Save(); _status.Text = "You are now " + _state.MyLabel;
            };
            flow.Controls.Add(_labelBox); flow.Controls.Add(saveLabel);

            flow.Controls.Add(Heading("Nearby"));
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
            var p = (Passenger)_passengerList.Items[e.Index];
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
                int textWidth = Math.Max(40, e.Bounds.Width - 14 - 26);
                e.Graphics.DrawString(p.Label + (p.PrivateRequired ? "  🔒" : ""),
                    nameFont, ink,
                    new RectangleF(e.Bounds.X + 14, e.Bounds.Y + 6, textWidth, 20), fmt);
                e.Graphics.DrawString(preview, Font, muted,
                    new RectangleF(e.Bounds.X + 14, e.Bounds.Y + 28, textWidth, 18), fmt);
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
            _privateToggle.Checked = true;
            Save(); _router.ReHelloAll(); RefreshAll();
            MessageBox.Show(this,
                "Your key is now:  " + key + "\nShare code:  " +
                _gate.ShareCode(key) +
                "\n\nShare face-to-face. Shown only this once; only a " +
                "verifier is stored. Old key/proofs no longer work.",
                "PlaneChat — share this key");
        }

        // ---- chatting ----
        private void SelectPassenger(string id, bool askKey)
        {
            var p = Find(id); if (p == null) return;
            _selectedId = id;
            RefreshThread();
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
            _chatPanel.Visible = _tab == "Chats";
            _outboxPanel.Visible = _tab == "Outbox";
            _settingsPanel.Visible = _tab == "Settings";
            _passengerList.Items.Clear();
            foreach (var p in _state.Passengers
                         .OrderByDescending(p => p.Nearby).ThenBy(p => p.Label))
                _passengerList.Items.Add(p);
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
            _threadSub.Text = p.StatusText +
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
                    new Size(bubbleWidth - 24, int.MaxValue),
                    TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
                _thread.Controls.Add(new Label
                {
                    Text = text,
                    AutoSize = false, Width = bubbleWidth,
                    Height = measured.Height + 16,
                    BackColor = m.Mine ? Sky : BubbleIn,
                    ForeColor = m.Mine ? Color.White : Ink,
                    Padding = new Padding(12, 8, 12, 8),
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
                BackColor = Color.FromArgb(2, 132, 199), ForeColor = Color.White };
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

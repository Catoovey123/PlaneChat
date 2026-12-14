// MainForm.cs — PlaneChat Windows. Native WinForms, zero HTML/WebView.
// Main UI is pure Messages: conversation list (search, unread dots,
// previews, times) + thread (grouped bubbles, timestamps, Delivered,
// typing). Everything else — Nearby radar/pairing, account/profile,
// private key/privacy, outbox — lives behind the avatar menu /
// Settings. Compose opens Nearby as the New Message picker.
// No sample people or chats.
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
        private TextBox _composer, _searchBox;
        private Label _status, _threadTitle, _threadSub;
        private CheckBox _privateToggle;
        private Panel _chatPanel, _nearbyPanel, _outboxPanel,
            _settingsPanel, _headerPanel;
        private FlowLayoutPanel _nearbyFlow;
        private RadarControl _radar;
        private Label _nearbyHint, _settingsName, _settingsSub;
        private Label _relayStatusLabel;
        private Label _messagesTitle, _chatStatus, _settingsStatus;
        private string _relayStatusText = "Not connected to a relay";
        private Panel _settingsAvatar, _headerAvatar;
        private readonly HashSet<string> _seenNearby = new HashSet<string>();
        private readonly HashSet<string> _typingIds = new HashSet<string>();
        private readonly Timer _typingTimer = new Timer { Interval = 6000 };
        private long _lastTypingSentAt;
        private bool _syncingToggle;
        private bool _syncingListSelection;
        private string _selectedId;
        private int _lastThreadWidth;
        private string _tab = "Messages";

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
            BackColor = UiDraw.Bg;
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
            _state.UnreadIds ??= new List<string>();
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
                    SentAt = incoming.Ts ??
                        DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                    State = MessageState.Received });
                _typingIds.Remove(p.Id);
                if (_selectedId != p.Id && !_state.UnreadIds.Contains(p.Id))
                    _state.UnreadIds.Add(p.Id);
                Save(); RefreshAll();
            });
            _router.TypingReceived += (fromId, isTyping) => Ui(() =>
            {
                if (isTyping)
                {
                    _typingIds.Add(fromId);
                    _typingTimer.Stop(); _typingTimer.Start();
                }
                else _typingIds.Remove(fromId);
                if (_selectedId == fromId) RefreshThread();
            });
            _typingTimer.Tick += (s, e) =>
            {
                _typingTimer.Stop();
                if (_typingIds.Count > 0)
                { _typingIds.Clear(); RefreshThread(); }
            };
            _router.RelayStatus += (relayPeerId, people) => Ui(() =>
            {
                _relayStatusText = relayPeerId == null
                    ? "Relay disconnected — searching…"
                    : "Connected to PlaneChat Relay (" + relayPeerId +
                      ") · " + (people == 1 ? "1 person via relay"
                                             : people + " people via relay");
                if (_relayStatusLabel != null)
                    _relayStatusLabel.Text = _relayStatusText;
            });
            _router.Log += msg => Ui(() => _status.Text = msg);
            _ble = new NearbyBle(_router);
            _ble.Log += msg => Ui(() => _status.Text = msg);
            Save();
        }

        private void Save() { try { _store.Save(_state); } catch { } }

        private static string PresenceLabel(Passenger p)
        {
            if (p.Nearby) return "Nearby now";
            if (p.LastSeenMs <= 0) return "Not in range";
            long mins = (DateTimeOffset.UtcNow
                .ToUnixTimeMilliseconds() - p.LastSeenMs) / 60000;
            if (mins < 1) return "Last seen just now";
            if (mins < 60) return "Last seen " + mins + "m ago";
            if (mins < 1440) return "Last seen " + (mins / 60) + "h ago";
            return "Last seen " + ListTimeLabel(p.LastSeenMs);
        }

        // Share-code dialog with a Copy button (the code is shown
        // once; Settings stores only a verifier).
        private void ShowShareCode(string title, string message,
                                   string code)
        {
            using (var dlg = new Form
            {
                Text = title, ClientSize = new Size(420, 210),
                FormBorderStyle = FormBorderStyle.FixedDialog,
                MaximizeBox = false, MinimizeBox = false,
                StartPosition = FormStartPosition.CenterParent,
                BackColor = UiDraw.Bg, Font = new Font("Segoe UI", 10f)
            })
            {
                var label = new Label { Text = message, AutoSize = false,
                    Location = new Point(24, 18),
                    Size = new Size(372, 104), ForeColor = Ink };
                var copy = FlatButton("Copy share code");
                copy.Location = new Point(24, 140);
                copy.Click += (a, b) =>
                {
                    try { Clipboard.SetText(code); } catch { }
                    copy.Text = "Copied — share face-to-face only";
                };
                var done = FlatButton("Done");
                done.Location = new Point(320, 140);
                done.Click += (a, b) => dlg.Close();
                dlg.Controls.AddRange(
                    new Control[] { label, copy, done });
                dlg.AcceptButton = done;
                dlg.ShowDialog(this);
            }
        }

        // Desktop shortcuts: Ctrl+N Nearby/new message, Ctrl+F
        // search, Ctrl+, Settings, Ctrl+R retry queued, Esc clears
        // search / returns to Messages.
        protected override bool ProcessCmdKey(ref Message msg,
                                              Keys keyData)
        {
            if (keyData == (Keys.Control | Keys.N))
            { _tab = "Nearby"; RefreshAll(); return true; }
            if (keyData == (Keys.Control | Keys.F))
            {
                _tab = "Messages"; RefreshAll();
                _searchBox?.Focus(); _searchBox?.SelectAll();
                return true;
            }
            if (keyData == (Keys.Control | Keys.Oemcomma))
            { _tab = "Settings"; RefreshAll(); return true; }
            if (keyData == (Keys.Control | Keys.R))
            { _ = FlushOutboxAsync(); return true; }
            if (keyData == Keys.Escape)
            {
                if (_searchBox != null && _searchBox.Focused &&
                    _searchBox.Text.Length > 0)
                { _searchBox.Clear(); return true; }
                if (_tab != "Messages")
                { _tab = "Messages"; RefreshAll(); return true; }
            }
            return base.ProcessCmdKey(ref msg, keyData);
        }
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
            // Pure Messages chrome: your avatar (account / pairing /
            // privacy menu) left, compose right. No app title, no
            // tabs, no status line on the main screen.
            _status = new Label { ForeColor = Muted, AutoSize = false,
                AutoEllipsis = true, Dock = DockStyle.Top, Height = 22,
                Padding = new Padding(16, 0, 16, 0) };
            _headerPanel = new Panel { Dock = DockStyle.Top, Height = 52,
                BackColor = UiDraw.Bg, Padding = new Padding(16, 8, 16, 0) };
            _headerAvatar = new Panel { Size = new Size(36, 36),
                Dock = DockStyle.Left, Cursor = Cursors.Hand,
                AccessibleName =
                    "Account menu: Nearby, pairing, profile, private key and settings" };
            _headerAvatar.Paint += (s, e) => UiDraw.Avatar(e.Graphics,
                new Rectangle(0, 0, 36, 36), _state.MyLabel,
                _state.AvatarColorIndex, 13f);
            _headerAvatar.Click += (s, e) =>
            {
                var menu = new ContextMenuStrip();
                menu.Items.Add("Nearby people", null,
                    (a, b) => { _tab = "Nearby"; RefreshAll(); });
                menu.Items.Add("Settings", null,
                    (a, b) => { _tab = "Settings"; RefreshAll(); });
                menu.Items.Add("Outbox", null,
                    (a, b) => { _tab = "Outbox"; RefreshAll(); });
                menu.Show(_headerAvatar, new Point(0, 40));
            };
            var compose = new Button { Text = "✎", Dock = DockStyle.Right,
                Width = 48, FlatStyle = FlatStyle.Flat,
                Font = new Font("Segoe UI", 14f),
                BackColor = UiDraw.Bg, ForeColor = Sky,
                AccessibleName = "New message" };
            compose.FlatAppearance.BorderSize = 0;
            compose.Click += (s, e) => { _tab = "Nearby"; RefreshAll(); };
            _headerPanel.Controls.Add(compose);
            _headerPanel.Controls.Add(_headerAvatar);

            _chatPanel = BuildChatPanel();
            _nearbyPanel = BuildNearbyPanel();
            _outboxPanel = BuildOutboxPanel();
            _settingsPanel = BuildSettingsPanel();
            foreach (var p in new[] { _chatPanel, _nearbyPanel,
                                      _outboxPanel, _settingsPanel })
                p.Dock = DockStyle.Fill;
            Controls.Add(_settingsPanel); Controls.Add(_outboxPanel);
            Controls.Add(_nearbyPanel); Controls.Add(_chatPanel);
            Controls.Add(_headerPanel);
            FormClosing += (s, e) => { Save(); _ble.Dispose(); };
        }

        private Button BackButton(string label, string toTab)
        {
            var back = new Button { Text = "‹ " + label,
                Dock = DockStyle.Top, Height = 36,
                FlatStyle = FlatStyle.Flat, BackColor = UiDraw.Bg,
                ForeColor = Sky, TextAlign = ContentAlignment.MiddleLeft,
                Padding = new Padding(12, 0, 0, 0) };
            back.FlatAppearance.BorderSize = 0;
            back.Click += (s, e) => { _tab = toTab; RefreshAll(); };
            return back;
        }

        // AirDrop-style Nearby, behind the avatar menu / compose:
        // searching radar, avatar circles pop in, click to message.
        private Panel BuildNearbyPanel()
        {
            var panel = new Panel { BackColor = UiDraw.Bg };
            var title = new Label { Text = "Nearby",
                Font = new Font("Segoe UI", 20f, FontStyle.Bold),
                ForeColor = Ink, Dock = DockStyle.Top, Height = 40,
                Padding = new Padding(16, 8, 16, 0) };
            _nearbyHint = new Label { ForeColor = Muted,
                Dock = DockStyle.Top, Height = 30, AutoEllipsis = true,
                Padding = new Padding(16, 0, 16, 0) };
            _radar = new RadarControl { Dock = DockStyle.Top,
                Height = 170, BackColor = UiDraw.Bg };
            _nearbyFlow = new FlowLayoutPanel { Dock = DockStyle.Fill,
                AutoScroll = true, WrapContents = true,
                Padding = new Padding(16), BackColor = UiDraw.Bg };
            UiDraw.SmoothWheel(_nearbyFlow);
            panel.Controls.Add(_nearbyFlow);
            panel.Controls.Add(_radar);
            panel.Controls.Add(_nearbyHint);
            panel.Controls.Add(_status);
            panel.Controls.Add(title);
            panel.Controls.Add(BackButton("Messages", "Messages"));
            return panel;
        }

        private Panel BuildChatPanel()
        {
            var panel = new Panel { BackColor = UiDraw.Bg };
            _passengerList = new ListBox { Dock = DockStyle.Fill,
                BorderStyle = BorderStyle.None,
                Font = new Font("Segoe UI", 10.5f),
                BackColor = UiDraw.Bg, ForeColor = Ink,
                ItemHeight = 72, DrawMode = DrawMode.OwnerDrawFixed,
                IntegralHeight = false, HorizontalScrollbar = false };
            _passengerList.DrawItem += DrawPassenger;
            _passengerList.SelectedIndexChanged += (s, e) =>
            {
                if (_syncingListSelection) return;
                if (_passengerList.SelectedItem is Passenger p)
                    SelectPassenger(p.Id, askKey: true);
            };
            _passengerList.MouseUp += (s, e) =>
            {
                if (e.Button != MouseButtons.Right) return;
                int index = _passengerList.IndexFromPoint(e.Location);
                if (index < 0 ||
                    !(_passengerList.Items[index] is Passenger p)) return;
                _passengerList.SelectedIndex = index;
                var menu = new ContextMenuStrip();
                bool unread = _state.UnreadIds.Contains(p.Id);
                menu.Items.Add(unread ? "Mark as Read" : "Mark as Unread",
                    null, (a, b) =>
                    {
                        if (unread) _state.UnreadIds.Remove(p.Id);
                        else _state.UnreadIds.Add(p.Id);
                        Save(); RefreshAll();
                    });
                menu.Items.Add("Delete Conversation", null, (a, b) =>
                {
                    _state.Messages.RemoveAll(m => m.PassengerId == p.Id);
                    _state.Outbox.RemoveAll(o => o.ToId == p.Id);
                    _state.UnreadIds.Remove(p.Id);
                    Save(); RefreshAll();
                });
                menu.Show(_passengerList, e.Location);
            };
            var right = new Panel { Dock = DockStyle.Fill,
                BackColor = UiDraw.Bg };
            // Centred name header; status/signal/privacy behind
            // clicking it (details dialog), not on the thread.
            _threadTitle = new Label { Dock = DockStyle.Top, Height = 34,
                Font = new Font("Segoe UI", 12f, FontStyle.Bold),
                ForeColor = Ink, AutoEllipsis = true,
                TextAlign = ContentAlignment.MiddleCenter,
                Cursor = Cursors.Hand };
            _threadTitle.Click += (s, e) =>
            {
                var p = Find(_selectedId);
                if (p == null) return;
                MessageBox.Show(this,
                    Profile.SignalLabel(p.SignalDbm, p.Nearby) + "\n" +
                    PresenceLabel(p) + "\n" +
                    (p.PrivateRequired
                        ? "Private · code needed to message"
                        : "Open · no code needed"),
                    p.Label, MessageBoxButtons.OK);
            };
            _threadSub = new Label { Visible = false };
            _thread = new FlowLayoutPanel { Dock = DockStyle.Fill,
                AutoScroll = true, FlowDirection = FlowDirection.TopDown,
                WrapContents = false, Padding = new Padding(16),
                BackColor = UiDraw.Bg };
            UiDraw.SmoothWheel(_thread);
            var bar = new Panel { Dock = DockStyle.Bottom, Height = 60,
                BackColor = UiDraw.Bg, Padding = new Padding(12, 10, 12, 10) };
            _composer = new TextBox { Dock = DockStyle.Fill,
                Font = new Font("Segoe UI", 11f), ForeColor = Ink,
                BackColor = UiDraw.Bg, PlaceholderText = "Text Message",
                BorderStyle = BorderStyle.FixedSingle,
                MaxLength = PlaneChatProtocol.MaxTextChars };
            _composer.KeyDown += (s, e) =>
            { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; _ = SendAsync(); } };
            _composer.TextChanged += (s, e) =>
                SendTypingSignal(_composer.Text.Trim().Length > 0);
            var send = new Button { Text = "↑", Dock = DockStyle.Right,
                Width = 44, FlatStyle = FlatStyle.Flat,
                Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                BackColor = Sky, ForeColor = Color.White,
                AccessibleName = "Send message" };
            send.FlatAppearance.BorderSize = 0;
            send.Click += (s, e) => _ = SendAsync();
            var attach = new Button { Text = "+", Dock = DockStyle.Left,
                Width = 44, FlatStyle = FlatStyle.Flat,
                Font = new Font("Segoe UI", 14f),
                BackColor = UiDraw.Grouped, ForeColor = Muted,
                AccessibleName =
                    "Attach photo or video for Windows Share / nearby sharing (not AirDrop)" };
            attach.FlatAppearance.BorderSize = 0;
            attach.Click += (s, e) => AttachMedia();
            // Docking is processed in reverse add order: attach (left)
            // and send (right) claim their edges, composer fills.
            bar.Controls.Add(_composer); bar.Controls.Add(send);
            bar.Controls.Add(attach);
            right.Controls.Add(_thread); right.Controls.Add(bar);
            right.Controls.Add(_threadTitle);
            var split = new SplitContainer { Dock = DockStyle.Fill,
                Size = new Size(960, 500),
                Orientation = Orientation.Vertical, SplitterWidth = 1,
                BackColor = Hairline, FixedPanel = FixedPanel.None };
            split.Panel1.BackColor = UiDraw.Bg;
            split.Panel2.BackColor = UiDraw.Bg;
            // Left pane: pure Messages list — title, search, rows.
            var left = new Panel { Dock = DockStyle.Fill,
                BackColor = UiDraw.Bg };
            _messagesTitle = new Label { Text = "Messages",
                Font = new Font("Segoe UI", 20f, FontStyle.Bold),
                ForeColor = Ink, Dock = DockStyle.Top, Height = 42,
                Padding = new Padding(16, 8, 16, 0) };
            var messagesTitle = _messagesTitle;
            _searchBox = new TextBox { Dock = DockStyle.Top, Height = 36,
                Font = new Font("Segoe UI", 11f), ForeColor = Ink,
                BackColor = UiDraw.Grouped,
                PlaceholderText = "Search",
                BorderStyle = BorderStyle.None,
                Margin = new Padding(16, 4, 16, 8) };
            var searchWrap = new Panel { Dock = DockStyle.Top, Height = 48,
                BackColor = UiDraw.Bg, Padding = new Padding(16, 4, 16, 8) };
            _searchBox.Dock = DockStyle.Fill;
            var clearSearch = new Button { Text = "✕",
                Dock = DockStyle.Right, Width = 36,
                FlatStyle = FlatStyle.Flat, BackColor = UiDraw.Bg,
                ForeColor = Muted, Visible = false,
                AccessibleName = "Clear search" };
            clearSearch.FlatAppearance.BorderSize = 0;
            clearSearch.Click += (s, e) =>
            { _searchBox.Clear(); _searchBox.Focus(); };
            searchWrap.Controls.Add(_searchBox);
            searchWrap.Controls.Add(clearSearch);
            _searchBox.TextChanged += (s, e) =>
            {
                clearSearch.Visible = _searchBox.Text.Length > 0;
                RefreshConversationList();
            };
            _chatStatus = new Label { Dock = DockStyle.Bottom,
                Height = 24, ForeColor = Muted, AutoEllipsis = true,
                Padding = new Padding(16, 2, 16, 4),
                AccessibleName = "Connection status" };
            left.Controls.Add(_passengerList);
            left.Controls.Add(_chatStatus);
            left.Controls.Add(searchWrap);
            left.Controls.Add(messagesTitle);
            split.Panel1.Controls.Add(left);
            split.Panel2.Controls.Add(right);
            split.Panel1MinSize = 260;
            split.Panel2MinSize = 340;
            split.HandleCreated += (s, e) =>
            {
                try { split.SplitterDistance = 320; } catch { }
            };
            panel.Controls.Add(split);
            _thread.SizeChanged += (s, e) =>
            {
                if (Math.Abs(_thread.ClientSize.Width - _lastThreadWidth) > 24
                    && _thread.ClientSize.Width > 0)
                    RefreshThread();
            };
            return panel;
        }

        private void SendTypingSignal(bool isTyping)
        {
            var p = Find(_selectedId);
            if (p == null) return;
            long now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            if (isTyping && now - _lastTypingSentAt < 3000) return;
            _lastTypingSentAt = isTyping ? now : 0;
            string proof = p.PrivateRequired
                ? _gate.ProofForChat(p,
                    PlaneChatProtocol.TypingProofChatId(now)) : null;
            if (p.PrivateRequired && proof == null) return;
            _router.SendTyping(p.Id, isTyping, proof);
        }

        // Conversations only, newest first, filtered by search.
        private void RefreshConversationList()
        {
            if (_passengerList == null) return;
            string query = _searchBox?.Text.Trim() ?? "";
            var conversations = _state.Passengers
                .Select(p => new
                {
                    Peer = p,
                    Last = _state.Messages
                        .Where(m => m.PassengerId == p.Id)
                        .OrderByDescending(m => m.SentAt)
                        .FirstOrDefault()
                })
                .Where(x => x.Last != null)
                .Where(x => query.Length == 0 ||
                    x.Peer.Label.IndexOf(query,
                        StringComparison.OrdinalIgnoreCase) >= 0 ||
                    x.Last.Body.IndexOf(query,
                        StringComparison.OrdinalIgnoreCase) >= 0)
                .OrderByDescending(x => x.Last.SentAt)
                .ToList();
            _passengerList.Items.Clear();
            foreach (var x in conversations)
                _passengerList.Items.Add(x.Peer);
            if (_passengerList.Items.Count == 0)
                _passengerList.Items.Add(query.Length == 0
                    ? "No Messages"
                    : "No Results for \"" + query + "\"");
            if (_selectedId != null)
                for (int i = 0; i < _passengerList.Items.Count; i++)
                    if (_passengerList.Items[i] is Passenger p &&
                        p.Id == _selectedId &&
                        _passengerList.SelectedIndex != i)
                    {
                        _syncingListSelection = true;
                        _passengerList.SelectedIndex = i;
                        _syncingListSelection = false;
                    }
        }

        private static string ListTimeLabel(long ms)
        {
            var date = DateTimeOffset.FromUnixTimeMilliseconds(ms)
                .LocalDateTime;
            var now = DateTime.Now;
            if (date.Date == now.Date) return date.ToString("h:mm tt");
            if (date.Date == now.Date.AddDays(-1)) return "Yesterday";
            if ((now.Date - date.Date).TotalDays < 7)
                return date.ToString("dddd");
            return date.ToString("M/d/yy");
        }

        private static string TimestampLabel(long ms)
        {
            var date = DateTimeOffset.FromUnixTimeMilliseconds(ms)
                .LocalDateTime;
            var now = DateTime.Now;
            string time = date.ToString("h:mm tt");
            if (date.Date == now.Date) return "Today " + time;
            if (date.Date == now.Date.AddDays(-1))
                return "Yesterday " + time;
            if ((now.Date - date.Date).TotalDays < 7)
                return date.ToString("dddd") + " " + time;
            return date.ToString("MMM d, yyyy") + ", " + time;
        }

        private Panel BuildOutboxPanel()
        {
            var panel = new Panel { BackColor = UiDraw.Bg,
                Padding = new Padding(16) };
            _outboxList = new ListBox { Dock = DockStyle.Fill,
                BorderStyle = BorderStyle.None, Font = new Font("Segoe UI", 10.5f),
                ItemHeight = 34 };
            var retry = FlatButton("Retry now");
            retry.Dock = DockStyle.Bottom;
            retry.Click += (s, e) => _ = FlushOutboxAsync();
            panel.Controls.Add(_outboxList);
            panel.Controls.Add(retry);
            panel.Controls.Add(BackButton("Messages", "Messages"));
            return panel;
        }

        // Existing relay connect action, shared by Settings and
        // the relay setup guide (ProfileUi.cs).
        private void ConnectRelay()
        {
            _relayStatusText = "Searching for PlaneChat Relay…";
            if (_relayStatusLabel != null)
                _relayStatusLabel.Text = _relayStatusText;
            StartBle();
            _router.ReHelloAll();
        }

        private Panel BuildSettingsPanel()
        {
            var panel = new Panel { BackColor = UiDraw.Bg,
                Padding = new Padding(24), AutoScroll = true };
            var flow = new FlowLayoutPanel { Dock = DockStyle.Fill,
                FlowDirection = FlowDirection.TopDown, WrapContents = false };
            var back = FlatButton("‹ Messages");
            back.Click += (s, e) => { _tab = "Messages"; RefreshAll(); };
            flow.Controls.Add(back);
            flow.Controls.Add(Heading("Settings"));
            flow.Controls.Add(Heading("Pairing & Nearby"));
            var nearbyBtn = FlatButton("Nearby people…");
            nearbyBtn.Click += (s, e) => { _tab = "Nearby"; RefreshAll(); };
            var outboxBtn = FlatButton("Outbox…");
            outboxBtn.Click += (s, e) => { _tab = "Outbox"; RefreshAll(); };
            flow.Controls.Add(nearbyBtn);
            flow.Controls.Add(outboxBtn);
            flow.Controls.Add(Heading("Account"));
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

            flow.Controls.Add(Heading("Bluetooth"));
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

            _settingsStatus = Note("");
            flow.Controls.Add(_settingsStatus);
            flow.Controls.Add(Heading("Keyboard shortcuts"));
            flow.Controls.Add(Note("Ctrl+N Nearby / new message · " +
                "Ctrl+F search (Esc clears) · Ctrl+, Settings · " +
                "Ctrl+R retry queued messages · Enter sends."));
            flow.Controls.Add(Heading("Bluetooth relay"));
            flow.Controls.Add(Note("Optional ESP32 / Raspberry Pi relay, " +
                "so web users can reach each other without a native " +
                "app nearby."));
            _relayStatusLabel = Note(_relayStatusText);
            _relayStatusLabel.Font = new Font("Segoe UI", 10f,
                FontStyle.Bold);
            _relayStatusLabel.ForeColor = Ink;
            flow.Controls.Add(_relayStatusLabel);
            var relayConnect = FlatButton("Connect to relay");
            relayConnect.Click += (s, e) => ConnectRelay();
            flow.Controls.Add(relayConnect);
            var relayGuide = FlatButton("Relay setup guide…");
            relayGuide.Click += (s, e) =>
            {
                using (var dlg = new RelayGuideDialog(ConnectRelay,
                    () => _relayStatusText))
                    dlg.ShowDialog(this);
            };
            flow.Controls.Add(relayGuide);
            flow.Controls.Add(Note("Power the ESP32 or Pi — it " +
                "advertises as PlaneChat Relay — then click Connect " +
                "to relay. This app connects automatically and people " +
                "on the relay appear in Nearby; click a person, not " +
                "the relay. Everyone who wants to chat connects to " +
                "the same relay. \u201CStored at relay\u201D means " +
                "the relay is holding the message; it is not on " +
                "their phone yet. Private people still need their " +
                "key. Messages are plaintext inside the " +
                "relay. Follow airline and crew instructions on " +
                "Bluetooth."));

            flow.Controls.Add(Heading("Privacy"));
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
                "your 10-character key (letters/numbers, case doesn't " +
                "matter) to message you. They prove it without " +
                "sending the key; only a verifier is stored here. Share " +
                "the code face-to-face. Rotate any time — old proofs die. " +
                "A convenience gate, not strong crypto."));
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
                "select a private passenger and enter their key " +
                "(10 letters/numbers, or an old 5-digit key). " +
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
                BackColor = UiDraw.Bg, ForeColor = Sky,
                Margin = new Padding(0, 4, 8, 4) };
            b.FlatAppearance.BorderColor = Hairline;
            return b;
        }

        private void DrawPassenger(object sender, DrawItemEventArgs e)
        {
            if (e.Index < 0) return;
            if (!(_passengerList.Items[e.Index] is Passenger p))
            {
                using (var bg0 = new SolidBrush(UiDraw.Bg))
                using (var muted0 = new SolidBrush(Muted))
                {
                    e.Graphics.FillRectangle(bg0, e.Bounds);
                    e.Graphics.DrawString(
                        _passengerList.Items[e.Index].ToString(),
                        new Font("Segoe UI", 11f, FontStyle.Bold),
                        muted0, e.Bounds.X + 16, e.Bounds.Y + 24);
                }
                return;
            }
            bool selected = (e.State & DrawItemState.Selected) != 0;
            using (var bg = new SolidBrush(selected
                       ? (UiDraw.Dark ? Color.FromArgb(28, 48, 72)
                                      : Color.FromArgb(232, 243, 255))
                       : UiDraw.Bg))
                e.Graphics.FillRectangle(bg, e.Bounds);
            var last = _state.Messages
                .Where(m => m.PassengerId == p.Id)
                .OrderByDescending(m => m.SentAt).FirstOrDefault();
            string preview = last == null ? p.StatusText
                : (last.Mine &&
                   last.State != MessageState.HandedOff ? "You: " : "") +
                  last.Body;
            bool unread = _state.UnreadIds.Contains(p.Id);
            using (var nameFont = new Font("Segoe UI", 11f, FontStyle.Bold))
            using (var ink = new SolidBrush(Ink))
            using (var muted = new SolidBrush(Muted))
            using (var sky = new SolidBrush(Sky))
            using (var fmt = new StringFormat
                   { Trimming = StringTrimming.EllipsisCharacter,
                     FormatFlags = StringFormatFlags.NoWrap })
            {
                if (unread)
                    e.Graphics.FillEllipse(sky, e.Bounds.X + 8,
                        e.Bounds.Y + 30, 12, 12);
                UiDraw.Avatar(e.Graphics, new Rectangle(
                    e.Bounds.X + 28, e.Bounds.Y + 11, 50, 50),
                    p.Label, Profile.DerivedIndex(p.Id), 17f);
                int textX = e.Bounds.X + 90;
                int textWidth = Math.Max(40,
                    e.Bounds.Width - 90 - 86);
                e.Graphics.DrawString(p.Label, nameFont, ink,
                    new RectangleF(textX, e.Bounds.Y + 12, textWidth, 22),
                    fmt);
                e.Graphics.DrawString(preview, Font, muted,
                    new RectangleF(textX, e.Bounds.Y + 36,
                        e.Bounds.Width - 90 - 16, 20), fmt);
                if (last != null)
                {
                    string time = ListTimeLabel(last.SentAt) + "  ›";
                    var size = e.Graphics.MeasureString(time, Font);
                    e.Graphics.DrawString(time, Font, muted,
                        e.Bounds.Right - size.Width - 12,
                        e.Bounds.Y + 13);
                }
                using (var pen = new Pen(Hairline))
                    e.Graphics.DrawLine(pen, textX, e.Bounds.Bottom - 1,
                        e.Bounds.Right, e.Bounds.Bottom - 1);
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
                if (!PrivateKeyGate.IsAccepted(pin))
                    return "Key must be 10 letters/numbers (case " +
                           "doesn't matter), or an old 5-digit key.";
                if (!_gate.RememberPeerKey(p, pin))
                    return "No salt from " + p.Label + " yet — wait until nearby.";
                saved = true; Save();
                return null;
            }, "Enter " + p.Label + "'s key:",
               "10 letters/numbers, or old 5-digit key"))
                dlg.ShowDialog(this);
            return saved;
        }
        private void SetMyKeyDialog()
        {
            using (var dlg = new PinDialog("me", null, "Your new key:",
                       "10 letters/numbers — case doesn't matter"))
            {
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                if (!PrivateKeyGate.IsKeyFormat(dlg.Pin))
                { MessageBox.Show(this, "Key must be exactly 10 " +
                      "letters/numbers — case doesn't matter, no " +
                      "symbols or spaces.", "PlaneChat"); return; }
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
            ShowShareCode("PlaneChat — share this key",
                "Your key is now:  " + PrivateKeyGate.Normalize(key) +
                "\nShare code:  " + _gate.ShareCode(key) +
                "\n\nShare face-to-face. Shown only this once; only a " +
                "verifier is stored. Old key/proofs no longer work.",
                _gate.ShareCode(key));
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
                ShowShareCode("PlaneChat — your private key",
                    "Your key is:  " +
                    PrivateKeyGate.Normalize(generatedKey) +
                    "\nShare code:  " +
                    _gate.ShareCode(generatedKey) +
                    "\n\nGive it face-to-face to people who may " +
                    "message you. Shown only this once; only a " +
                    "verifier is stored.",
                    _gate.ShareCode(generatedKey));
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
                           _tab = "Messages";
                           RefreshAll();
                       }))
                dlg.ShowDialog(this);
        }

        // ---- chatting ----
        private void SelectPassenger(string id, bool askKey)
        {
            var p = Find(id); if (p == null) return;
            _selectedId = id;
            _tab = "Messages";
            if (_state.UnreadIds.Remove(id)) Save();
            RefreshAll();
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
            SendTypingSignal(false);
            var msg = new ChatMessage { Mid = Identity.NewMessageId(),
                PassengerId = p.Id, Body = body, Mine = true,
                SentAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                State = MessageState.Waiting };
            _state.Messages.Add(msg);
            await DeliverAsync(p, msg);
        }

        // Manual retry: same message id (receivers dedupe), the
        // outbox entry is replaced rather than duplicated.
        private async Task RetryMessageAsync(ChatMessage msg)
        {
            var p = Find(msg.PassengerId);
            if (p == null || !EnsureProof(p)) return;
            _state.Outbox.RemoveAll(o => o.Mid == msg.Mid);
            await DeliverAsync(p, msg);
        }

        private async Task DeliverAsync(Passenger p, ChatMessage msg)
        {
            string body = msg.Body;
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
            _headerPanel.Visible = _tab == "Messages";
            _chatPanel.Visible = _tab == "Messages";
            _nearbyPanel.Visible = _tab == "Nearby";
            _outboxPanel.Visible = _tab == "Outbox";
            _settingsPanel.Visible = _tab == "Settings";
            _headerAvatar.Invalidate();
            // AirDrop-style nearby grid (pop-in once per arrival),
            // behind the avatar menu only.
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
            // Recent peers (not in range), most recently seen first.
            var recent = _state.Passengers.Where(p => !p.Nearby)
                .OrderByDescending(p => p.LastSeenMs).ToList();
            if (recent.Count > 0)
            {
                _nearbyFlow.Controls.Add(new Label { Text = "Recent",
                    Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                    ForeColor = Ink, AutoSize = false,
                    Width = 520, Height = 28,
                    Margin = new Padding(4, 16, 0, 4) });
                foreach (var p in recent)
                {
                    var peer = p;
                    var row = FlatButton("○ " + peer.Label +
                        (peer.PrivateRequired ? "  🔒" : "") +
                        " — " + PresenceLabel(peer));
                    row.Margin = new Padding(4, 2, 4, 2);
                    row.Click += (a, b) =>
                        SelectPassenger(peer.Id, askKey: true);
                    _nearbyFlow.Controls.Add(row);
                }
            }
            int unread = _state.UnreadIds.Count;
            string badge = unread == 0 ? ""
                : unread > 99 ? " (99+)" : " (" + unread + ")";
            Text = "PlaneChat" + badge;
            if (_messagesTitle != null)
                _messagesTitle.Text = "Messages" + badge;
            string conn = _ble.HostStatus + "  ·  " + _ble.GuestStatus;
            if (_chatStatus != null) _chatStatus.Text = conn;
            if (_settingsStatus != null)
                _settingsStatus.Text = conn + "\n" + unread +
                    " unread conversation(s) · " + _state.Outbox.Count +
                    " queued message(s) · " + nearby.Count +
                    " people nearby";
            if (_relayStatusLabel != null)
                _relayStatusLabel.Text = _relayStatusText;
            if (_settingsName != null)
            {
                _settingsName.Text = _state.MyLabel;
                _settingsSub.Text = _gate.Enabled
                    ? "🔒 Private — key required to message you"
                    : "Anyone nearby can message you";
                _settingsAvatar.Invalidate();
            }
            RefreshConversationList();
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
            foreach (Control c in _thread.Controls.Cast<Control>().ToList())
                c.Dispose();
            _thread.Controls.Clear();
            if (p == null)
            {
                _threadTitle.Text = "";
                var empty = new Label
                {
                    Text = "No Conversation Selected",
                    Font = new Font("Segoe UI", 13f, FontStyle.Bold),
                    ForeColor = Muted, AutoSize = true,
                    Margin = new Padding(16, 48, 16, 0)
                };
                _thread.Controls.Add(empty);
                return;
            }
            _threadTitle.Text = p.Label + "  ›";
            int avail = Math.Max(240,
                _thread.ClientSize.Width - _thread.Padding.Horizontal - 24);
            int bubbleWidth = Math.Min(560, Math.Max(200, (int)(avail * 0.74)));
            var thread = _state.Messages
                .Where(m => m.PassengerId == p.Id)
                .OrderBy(m => m.SentAt).ToList();
            if (thread.Count == 0)
            {
                _thread.Controls.Add(new Label
                {
                    Text = p.Label + "\n" + (p.PrivateRequired
                        ? "Private mode is on. Their code is needed to chat."
                        : "Say hello — messages travel straight over Bluetooth."),
                    Font = new Font("Segoe UI", 11f),
                    ForeColor = Muted, AutoSize = false,
                    Width = avail, Height = 64,
                    TextAlign = ContentAlignment.MiddleCenter,
                    Margin = new Padding(0, 48, 0, 0)
                });
            }
            var lastOutgoing = thread.LastOrDefault(m => m.Mine);
            ChatMessage previous = null;
            for (int i = 0; i < thread.Count; i++)
            {
                var m = thread[i];
                var next = i + 1 < thread.Count ? thread[i + 1] : null;
                bool sameDay = previous != null &&
                    DateTimeOffset.FromUnixTimeMilliseconds(previous.SentAt)
                        .LocalDateTime.Date ==
                    DateTimeOffset.FromUnixTimeMilliseconds(m.SentAt)
                        .LocalDateTime.Date;
                if (previous == null || !sameDay ||
                    m.SentAt - previous.SentAt >= 3600000)
                {
                    _thread.Controls.Add(new Label
                    {
                        Text = TimestampLabel(m.SentAt),
                        Font = new Font("Segoe UI", 8.5f, FontStyle.Bold),
                        ForeColor = Muted, AutoSize = false,
                        Width = avail, Height = 22,
                        TextAlign = ContentAlignment.MiddleCenter,
                        Margin = new Padding(0, previous == null ? 4 : 18,
                            0, 8)
                    });
                }
                bool sameGroup = previous != null &&
                    previous.Mine == m.Mine && sameDay &&
                    m.SentAt - previous.SentAt >= 0 &&
                    m.SentAt - previous.SentAt < 120000;
                bool lastInGroup = next == null || next.Mine != m.Mine ||
                    next.SentAt - m.SentAt >= 120000;
                bool emojiOnly = m.Body.Trim().Length <= 6 &&
                    m.Body.Trim().All(c => c > 0x2190 || char.IsSurrogate(c));
                var measured = TextRenderer.MeasureText(m.Body,
                    emojiOnly ? new Font("Segoe UI", 28f) : Font,
                    new Size(bubbleWidth - 28, int.MaxValue),
                    TextFormatFlags.WordBreak | TextFormatFlags.TextBoxControl);
                int width = emojiOnly
                    ? Math.Min(bubbleWidth, measured.Width + 8)
                    : bubbleWidth;
                var bubble = new BubbleLabel
                {
                    Text = m.Body,
                    Font = emojiOnly
                        ? new Font("Segoe UI", 28f) : Font,
                    Outgoing = m.Mine,
                    HasTail = lastInGroup && !emojiOnly,
                    AutoSize = false, Width = width,
                    Height = measured.Height + 16,
                    BackColor = emojiOnly ? UiDraw.Bg
                        : m.Mine ? Sky : BubbleIn,
                    ForeColor = m.Mine && !emojiOnly
                        ? Color.White : Ink,
                    Padding = new Padding(14, 8, 14, 8),
                    Margin = new Padding(
                        m.Mine ? Math.Max(0, avail - width) : 0,
                        sameGroup ? 2 : 10, 0, 0)
                };
                if (m.Mine && (m.State == MessageState.Failed ||
                        m.State == MessageState.Waiting))
                {
                    var failed = m;
                    bubble.Cursor = Cursors.Hand;
                    bubble.AccessibleName =
                        "Not delivered. Click to retry sending.";
                    bubble.Click += (a, b) =>
                        _ = RetryMessageAsync(failed);
                }
                _thread.Controls.Add(bubble);
                if (m.Mine && m == lastOutgoing &&
                    m.StateText.Length > 0)
                {
                    bool retryable =
                        m.State == MessageState.Failed ||
                        m.State == MessageState.Waiting;
                    var stateLabel = new Label
                    {
                        Text = m.State == MessageState.Failed
                            ? "Not Delivered · Click to retry"
                            : retryable
                                ? m.StateText + " · Click to retry"
                                : m.StateText,
                        Font = new Font("Segoe UI", 8f),
                        ForeColor = m.State == MessageState.Failed
                            ? UiDraw.Red : Muted,
                        AutoSize = false, Width = avail, Height = 18,
                        TextAlign = ContentAlignment.MiddleRight,
                        Margin = new Padding(0, 2, 4, 0),
                        Cursor = retryable ? Cursors.Hand
                                           : Cursors.Default,
                        AccessibleName = retryable
                            ? "Not delivered. Click to retry sending."
                            : m.StateText
                    };
                    if (retryable)
                    {
                        var failed = m;
                        stateLabel.Click += (a, b) =>
                            _ = RetryMessageAsync(failed);
                    }
                    _thread.Controls.Add(stateLabel);
                }
                previous = m;
            }
            if (_typingIds.Contains(p.Id))
            {
                _thread.Controls.Add(new BubbleLabel
                {
                    Text = "● ● ●",
                    Font = new Font("Segoe UI", 8f),
                    Outgoing = false, HasTail = true,
                    AutoSize = false, Width = 72, Height = 36,
                    BackColor = BubbleIn, ForeColor = Muted,
                    Padding = new Padding(14, 10, 14, 10),
                    Margin = new Padding(0, 10, 0, 0),
                    AccessibleName = p.Label + " is typing"
                });
            }
            if (_thread.Controls.Count > 0)
                _thread.ScrollControlIntoView(
                    _thread.Controls[_thread.Controls.Count - 1]);
        }
    }

    internal sealed class PinDialog : Form
    {
        private readonly TextBox _pin = new TextBox();
        private readonly Label _error = new Label();
        public string Pin => _pin.Text.Trim();

        // validator: error string to stay open, null to accept.
        public PinDialog(string label, Func<string, string> validator,
                         string prompt = null, string placeholder = null)
        {
            Text = "PlaneChat";
            ClientSize = new Size(340, 214);
            AutoScaleDimensions = new SizeF(96f, 96f);
            AutoScaleMode = AutoScaleMode.Dpi;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false; MinimizeBox = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = UiDraw.Bg;
            Font = new Font("Segoe UI", 10f);
            var heading = new Label {
                Text = prompt ?? ("Enter key for " + label),
                AutoSize = false, Size = new Size(292, 24),
                AutoEllipsis = true, Location = new Point(24, 16) };
            _pin.Location = new Point(24, 52); _pin.Width = 280;
            _pin.MaxLength = 10; _pin.UseSystemPasswordChar = true;
            _pin.CharacterCasing = CharacterCasing.Upper;
            _pin.PlaceholderText = placeholder ??
                "10 letters/numbers, or old 5-digit key";
            _pin.Font = new Font("Segoe UI", 16f);
            _pin.TextAlign = HorizontalAlignment.Center;
            _pin.KeyPress += (s, e) =>
            {
                char c = e.KeyChar;
                bool ok = (c >= 'A' && c <= 'Z') ||
                          (c >= 'a' && c <= 'z') ||
                          (c >= '0' && c <= '9') || char.IsControl(c);
                if (!ok) e.Handled = true;
            };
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

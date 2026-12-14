"""PlaneChat Linux GUI — Apple Messages look, Tkinter (stdlib).

Main window is pure Messages: chat list + thread. Onboarding,
Nearby, profile/private-key and the ESP32/Pi Bluetooth relay section
live behind the avatar/Settings menu, same as the other apps.
Tkinter is the one GUI toolkit that ships with Python on every
distro (python3-tk); GTK via PyGObject is only needed for BlueZ.
"""
from __future__ import annotations

import time
import tkinter as tk
from tkinter import messagebox, simpledialog, ttk

from ._protocol import P
from .ble_bluez import BluezTransport, BluezUnavailable, bluez_status
from .model import (AVATAR_COLOURS, AppState, ProfileError, initials,
                    last_seen_label, unread_badge_label,
                    validate_username)
from .store import EncryptedStore

BLUE = "#007AFF"
GREY_BUBBLE = "#E9E9EB"
BG = "#FFFFFF"
SIDEBAR_BG = "#F5F5F7"
MUTED = "#8E8E93"
FONT = ("DejaVu Sans", 11)
FONT_BIG = ("DejaVu Sans", 20, "bold")
FONT_SMALL = ("DejaVu Sans", 9)


def ease_out_cubic(t: float) -> float:
    """Messages-style settle: fast start, soft landing. t in [0, 1]."""
    t = min(1.0, max(0.0, t))
    return 1.0 - (1.0 - t) ** 3


def glass_fade_in(win, steps=12, interval_ms=16):
    """Liquid Glass sheet entrance approximation for Tk (no backdrop
    blur in Tk): fade the toplevel in with an eased alpha ramp.
    No-op where the window manager ignores -alpha."""
    try:
        win.attributes("-alpha", 0.0)
    except Exception:
        return
    def tick(step=1):
        try:
            win.attributes("-alpha", ease_out_cubic(step / steps))
        except Exception:
            return
        if step < steps:
            win.after(interval_ms, tick, step + 1)
    win.after(interval_ms, tick)


def bind_smooth_scroll(widget):
    """Eased wheel scrolling + drag-to-scroll gesture for a Tk
    Text/Listbox (Messages feel; Tk scrolls in coarse jumps natively).
    Animates yview in small eased steps toward the wheel target."""
    state = {"target": None, "job": None, "drag_y": None}
    def animate():
        state["job"] = None
        if state["target"] is None:
            return
        top = widget.yview()[0]
        delta = state["target"] - top
        if abs(delta) < 0.002:
            widget.yview_moveto(state["target"]); state["target"] = None; return
        widget.yview_moveto(top + delta * 0.35)  # ease-out approach
        state["job"] = widget.after(16, animate)
    def queue(fraction_delta):
        base = state["target"] if state["target"] is not None else widget.yview()[0]
        state["target"] = min(1.0, max(0.0, base + fraction_delta))
        if state["job"] is None:
            animate()
    def wheel(event):
        delta = getattr(event, "delta", 0)
        if delta:  # Windows/macOS-style wheel units
            queue(-0.06 if delta > 0 else 0.06)
        elif getattr(event, "num", None) == 4:  # X11 wheel up
            queue(-0.06)
        elif getattr(event, "num", None) == 5:  # X11 wheel down
            queue(0.06)
        return "break"
    widget.bind("<MouseWheel>", wheel)
    widget.bind("<Button-4>", wheel)
    widget.bind("<Button-5>", wheel)
    # Drag gesture: middle/right-drag pans the thread like a swipe,
    # leaving left-drag for text selection / list picking.
    def drag_start(event):
        state["drag_y"] = event.y; return "break"
    def drag_move(event):
        if state["drag_y"] is not None:
            queue((state["drag_y"] - event.y) / 600.0)
            state["drag_y"] = event.y
        return "break"
    for btn in ("2", "3"):
        widget.bind(f"<ButtonPress-{btn}>", drag_start)
        widget.bind(f"<B{btn}-Motion>", drag_move)


def _time_label(ts_ms) -> str:
    try:
        return time.strftime("%I:%M %p", time.localtime(ts_ms / 1000))
    except Exception:
        return ""


# Interactive ESP32 / Raspberry Pi relay setup guide (Settings →
# Bluetooth relay). Optional on Linux/native: Skip/Close leaves at
# once with no warning — native apps talk directly and never need a
# relay (the no-relay warning is web-only). Checklist + progress
# live only while the guide is open; nothing is persisted, so
# skipping never nags on a later launch. Steps mirror
# hardware/esp32/relay/README.md and
# hardware/raspberry-pi/relay/README.md.
_RELAY_CONNECT_STAGE = ("4 · Connect", [
    "Click Connect to relay below — the relay advertises as "
    "PlaneChat Relay and this app connects automatically",
])
_RELAY_TEST_STAGE = ("5 · Test it", [
    "Connect a second device to the same relay "
    "(web/Bluefy or a native app)",
    "Check that person appears in Nearby — click the person, "
    "not the relay",
    "Send a test message. “Stored at relay” means the relay is "
    "holding it; it is not on their phone yet",
])
RELAY_GUIDE_STAGES = {
    "ESP32": [
        ("1 · Choose your relay", [
            "ESP32 development board",
            "USB cable and a USB power source",
            "Computer with Arduino IDE (or Arduino CLI)",
        ]),
        ("2 · Flash the relay", [
            "Install the ESP32 Arduino core",
            "Install NimBLE-Arduino 2.x "
            "(Arduino IDE → Library Manager)",
            "Open hardware/esp32/relay/planechat_esp32_relay.ino, "
            "keeping planechat_relay_core.h in the same folder",
            "Select your board (e.g. ESP32 Dev Module) "
            "and serial port",
            "Compile and upload",
        ]),
        ("3 · Power it", [
            "Power the board over USB",
            "Optional check: serial monitor at 115200 shows "
            "“PlaneChat Relay up: esp32-relay-…”",
        ]),
        _RELAY_CONNECT_STAGE,
        _RELAY_TEST_STAGE,
    ],
    "Raspberry Pi": [
        ("1 · Choose your relay", [
            "Raspberry Pi with Bluetooth LE (Pi 3/4/5, Zero 2 W, …)",
            "Raspberry Pi OS (Bookworm or later)",
            "USB power source",
        ]),
        ("2 · Install the relay", [
            "sudo apt update",
            "sudo apt install bluez python3-dbus python3-gi",
            "Get the relay: a repo checkout, or copy "
            "planechat_pi_relay.py and shared/protocol.py "
            "into one folder on the Pi",
            "Optional: require a private relay key with the "
            "PLANECHAT_RELAY_KEY environment variable "
            "(10 letters/numbers, never on the command line)",
            "Optional: install the systemd service "
            "(planechat-pi-relay.service) to run at boot",
        ]),
        ("3 · Power it", [
            "Power the Pi",
            "Run python3 hardware/raspberry-pi/relay/"
            "planechat_pi_relay.py, or start the service",
            "It advertises as PlaneChat Relay",
        ]),
        _RELAY_CONNECT_STAGE,
        _RELAY_TEST_STAGE,
    ],
}


def relay_guide_progress(device, checked):
    """(done, total) checklist counts for one guide device.

    ``checked`` holds "device-item" keys, so progress is kept per
    device while the guide is open.
    """
    stages = RELAY_GUIDE_STAGES[device]
    total = sum(len(items) for _title, items in stages)
    done = sum(1 for _title, items in stages for item in items
               if f"{device}-{item}" in checked)
    return done, total


class PlaneChatApp:
    def __init__(self, root: tk.Tk, store: EncryptedStore | None = None):
        self.root = root
        self.store = store or EncryptedStore()
        try:
            saved = self.store.load()
        except ValueError as exc:
            messagebox.showerror("PlaneChat", str(exc))
            saved = None
        self.state = AppState(saved)
        self.transport: BluezTransport | None = None
        self.current_peer: str | None = None
        self.discovered: dict[str, dict] = {}
        self.typing_peer: str | None = None
        root.title("PlaneChat")
        root.geometry("920x640")
        root.minsize(640, 440)
        root.configure(bg=BG)
        self._build_main()
        self._bind_shortcuts()
        self.refresh_chat_list()
        if not self.state.onboarded:
            root.after(150, self.show_onboarding)
        else:
            root.after(300, self.start_bluetooth)
        root.after(200, self._pump)

    # -- persistence ---------------------------------------------------
    def save(self):
        try:
            self.store.save(self.state.to_dict())
        except OSError as exc:
            self.status(f"Could not save: {exc}")

    def status(self, text):
        self.status_var.set(text)

    def copy_text(self, text, what="Share code"):
        """Copy to the clipboard with visible feedback."""
        if not text:
            return
        self.root.clipboard_clear()
        self.root.clipboard_append(text)
        self.root.update()  # own the selection before it can be lost
        self.status(f"{what} copied — share it face-to-face only.")

    def _bind_shortcuts(self):
        # Desktop shortcuts (also listed in Settings):
        # Ctrl+N Nearby/new message, Ctrl+F search, Ctrl+, settings,
        # Ctrl+R retry queued messages, Esc clears search.
        self.root.bind_all("<Control-n>", lambda _e: self.show_nearby())
        self.root.bind_all("<Control-f>", lambda _e: (
            self.search_entry.focus_set(),
            self.search_entry.select_range(0, "end")))
        self.root.bind_all("<Control-comma>",
                           lambda _e: self.show_settings())
        self.root.bind_all("<Control-r>", lambda _e: self.retry_queued())
        self.root.bind_all("<Escape>", self._on_escape)

    def _on_escape(self, event):
        if event.widget is self.search_entry and self.search_var.get():
            self.search_var.set("")
            return "break"
        return None

    def retry_queued(self, peer_id=None):
        """Manual retry: try to flush the outbox right now."""
        pending = (self.state.queued_for(peer_id) if peer_id
                   else list(self.state.outbox))
        if not pending:
            self.status("Nothing queued — everything has been sent.")
            return
        self.status(f"Retrying {len(pending)} queued message(s)…")
        self._flush_outbox()
        self._render_thread()
        self.refresh_chat_list()
        left = len(self.state.outbox)
        self.status("All queued messages sent." if not left else
                    f"{left} still queued — will send when in range.")

    # -- main Messages layout -------------------------------------------
    def _build_main(self):
        left = tk.Frame(self.root, bg=SIDEBAR_BG, width=300)
        left.pack(side="left", fill="y")
        left.pack_propagate(False)
        head = tk.Frame(left, bg=SIDEBAR_BG)
        head.pack(fill="x", padx=14, pady=(14, 4))
        self.title_label = tk.Label(head, text="Messages",
                                    font=FONT_BIG, bg=SIDEBAR_BG)
        self.title_label.pack(side="left")
        tk.Button(head, text="✎", font=FONT, relief="flat", bg=SIDEBAR_BG,
                  fg=BLUE, command=self.show_nearby).pack(side="right")
        self.avatar_btn = tk.Button(
            head, text="⚙", font=FONT, relief="flat", bg=SIDEBAR_BG,
            command=self.show_settings)
        self.avatar_btn.pack(side="right")
        self.search_var = tk.StringVar()
        self.search_var.trace_add("write", lambda *_: self.refresh_chat_list())
        search_row = tk.Frame(left, bg=SIDEBAR_BG)
        search_row.pack(fill="x", padx=14, pady=6)
        self.search_entry = tk.Entry(
            search_row, textvariable=self.search_var, font=FONT,
            relief="flat", bg="#E3E3E8")
        self.search_entry.pack(side="left", fill="x", expand=True)
        self.search_clear = tk.Button(
            search_row, text="✕", font=FONT_SMALL, relief="flat",
            bg=SIDEBAR_BG, fg=MUTED,
            command=lambda: self.search_var.set(""))
        self.chat_list = tk.Listbox(left, font=FONT, relief="flat",
                                    bg=SIDEBAR_BG, activestyle="none",
                                    selectbackground="#D6E4F7")
        self.chat_list.pack(fill="both", expand=True, padx=6)
        self.chat_list.bind("<<ListboxSelect>>", self._on_pick_chat)
        bind_smooth_scroll(self.chat_list)
        self._list_peer_ids: list[str] = []
        # Persistent connection status (Bluetooth + relay), so it is
        # visible without opening Nearby/Settings.
        self.conn_var = tk.StringVar(value="Bluetooth not started yet")
        tk.Label(left, textvariable=self.conn_var, font=FONT_SMALL,
                 fg=MUTED, bg=SIDEBAR_BG, wraplength=270,
                 justify="left").pack(fill="x", padx=14, pady=(4, 10))

        right = tk.Frame(self.root, bg=BG)
        right.pack(side="left", fill="both", expand=True)
        self.thread_title = tk.Label(right, text="PlaneChat",
                                     font=("DejaVu Sans", 13, "bold"),
                                     bg=BG)
        self.thread_title.pack(pady=(12, 2))
        self.thread_sub = tk.Label(right, text="", font=FONT_SMALL,
                                   fg=MUTED, bg=BG)
        self.thread_sub.pack()
        self.thread = tk.Text(right, font=FONT, relief="flat", bg=BG,
                              wrap="word", state="disabled",
                              padx=18, pady=10)
        self.thread.pack(fill="both", expand=True)
        bind_smooth_scroll(self.thread)
        self.thread.tag_configure("mine", justify="right",
                                  foreground="#FFFFFF",
                                  background=BLUE, spacing3=6,
                                  lmargin1=180, lmargin2=180, rmargin=8)
        self.thread.tag_configure("theirs", justify="left",
                                  background=GREY_BUBBLE, spacing3=6,
                                  lmargin1=8, lmargin2=8, rmargin=180)
        self.thread.tag_configure("meta", justify="center", foreground=MUTED,
                                  font=FONT_SMALL, spacing3=8)
        composer = tk.Frame(right, bg=BG)
        composer.pack(fill="x", padx=12, pady=10)
        self.composer = tk.Entry(composer, font=FONT, relief="solid",
                                 bd=1)
        self.composer.pack(side="left", fill="x", expand=True, ipady=6)
        self.composer.bind("<Return>", lambda _e: self.send_current())
        self.composer.bind("<KeyRelease>", self._on_typing_key)
        tk.Button(composer, text="↑", font=("DejaVu Sans", 13, "bold"),
                  bg=BLUE, fg="#FFFFFF", relief="flat", width=3,
                  command=self.send_current).pack(side="left", padx=(8, 0))
        self.retry_btn = tk.Button(
            composer, text="↻ Retry", font=FONT_SMALL, relief="flat",
            fg=BLUE, command=lambda: self.retry_queued(self.current_peer))
        self.status_var = tk.StringVar(value="")
        tk.Label(right, textvariable=self.status_var, font=FONT_SMALL,
                 fg=MUTED, bg=BG).pack(pady=(0, 6))

    def refresh_chat_list(self):
        query = self.search_var.get().strip()
        if query:
            self.search_clear.pack(side="left", padx=(4, 0))
        else:
            self.search_clear.pack_forget()
        badge = unread_badge_label(self.state.unread_count)
        self.title_label.config(
            text=f"Messages ({badge})" if badge else "Messages")
        self.root.title(f"PlaneChat ({badge})" if badge else "PlaneChat")
        self.chat_list.delete(0, "end")
        self._list_peer_ids = []
        for row in self.state.chat_list(query):
            lock = " 🔒" if row["private"] else ""
            dot = "● " if row["unread"] else ""
            self.chat_list.insert(
                "end",
                f"{dot}{row['name']}{lock}\n  {row['preview'][:42]}")
            if row["unread"]:
                self.chat_list.itemconfig(
                    "end", font=("DejaVu Sans", 11, "bold"))
            self._list_peer_ids.append(row["peerId"])
        if not self._list_peer_ids:
            if query:
                self.chat_list.insert(
                    "end", f"No results for “{query}”\n"
                           "  Try a name or a word from a message")
            else:
                self.chat_list.insert(
                    "end", "No conversations yet\n"
                           "  Tap ✎ (Ctrl+N) for Nearby")

    def _on_pick_chat(self, _event=None):
        sel = self.chat_list.curselection()
        if sel and sel[0] < len(self._list_peer_ids):
            self.open_chat(self._list_peer_ids[sel[0]])

    def _peer_presence(self, peer_id) -> str:
        """'Nearby now' if reachable, else last-seen, else generic."""
        if self.transport:
            if self.transport.host and any(
                    p["peerId"] == peer_id
                    for p in self.transport.host.nearby()):
                return "Nearby now"
            for session in self.transport.sessions.values():
                if (session.peer
                        and session.peer.get("peerId") == peer_id) \
                        or any(e.get("peerId") == peer_id
                               for e in session.directory):
                    return "Nearby now"
        seen = last_seen_label(
            (self.state.peers.get(peer_id) or {}).get("lastSeen"))
        return seen or "Bluetooth — messages queue until in range"

    def open_chat(self, peer_id):
        self.current_peer = peer_id
        if self.state.mark_read(peer_id):
            self.save()
            self.refresh_chat_list()
        name = self.state.peer_name(peer_id)
        lock = " 🔒 private" if self.state.peer_is_private(peer_id) else ""
        self.thread_title.config(text=name)
        self.thread_sub.config(
            text=f"{self._peer_presence(peer_id)}{lock}")
        self._render_thread()

    def _render_thread(self):
        queued = (self.state.queued_for(self.current_peer)
                  if self.current_peer else [])
        if queued:
            self.retry_btn.config(text=f"↻ Retry ({len(queued)})")
            self.retry_btn.pack(side="left", padx=(8, 0))
        else:
            self.retry_btn.pack_forget()
        self.thread.config(state="normal")
        self.thread.delete("1.0", "end")
        if self.current_peer and \
                not self.state.chats.get(self.current_peer):
            name = self.state.peer_name(self.current_peer)
            hint = ("Private mode is on. Their key is needed to chat."
                    if self.state.peer_is_private(self.current_peer)
                    else "Say hello — messages travel straight "
                         "over Bluetooth.")
            self.thread.insert("end", f"{name}\n{hint}\n", "meta")
        for msg in self.state.chats.get(self.current_peer, []):
            tag = "mine" if msg.get("mine") else "theirs"
            self.thread.insert("end", f" {msg.get('text', '')} \n", tag)
            meta = _time_label(msg.get("ts", 0))
            if msg.get("mine") and msg.get("status"):
                meta += f" · {msg['status']}"
            self.thread.insert("end", meta + "\n", "meta")
        if self.typing_peer == self.current_peer:
            self.thread.insert("end", "•••\n", "theirs")
        self.thread.config(state="disabled")
        self.thread.see("end")

    # -- sending ---------------------------------------------------------
    def send_current(self):
        text = self.composer.get().strip()
        if not text or not self.current_peer:
            if not self.current_peer:
                self.status("Pick someone in Nearby first (✎).")
            return
        self.composer.delete(0, "end")
        peer_id = self.current_peer
        msg = self.state.add_message(peer_id, text, mine=True,
                                     status="Sending…")
        self._render_thread()
        self.refresh_chat_list()

        def on_ack(status):
            label = {P.ACK_OK: "Delivered",
                     P.ACK_STORED_AT_RELAY: "Held by relay — not "
                                            "delivered yet",
                     P.ACK_PRIVATE_REJECTED: "Private — key needed",
                     P.ACK_MALFORMED: "Could not send"}.get(
                         status, "Queued — will send when in range")
            self.state.set_message_status(peer_id, msg["id"], label)
            if status in (None, P.ACK_PRIVATE_REJECTED):
                self.state.queue_outbox(peer_id, text, msg_id=msg["id"])
            self.save()
            self._render_thread()
            if status == P.ACK_PRIVATE_REJECTED:
                self.ask_peer_key(peer_id)

        if self._route_chat(peer_id, text, msg["id"], on_ack):
            return
        on_ack(None)

    def _route_chat(self, peer_id, text, msg_id, on_ack) -> bool:
        """Try central sessions first, then host routing."""
        if self.transport:
            for session in self.transport.sessions.values():
                known = {session.peer["peerId"]} if session.peer else set()
                known |= {e["peerId"] for e in session.directory}
                if peer_id in known or session.is_relay:
                    session.send_chat(peer_id, text, msg_id=msg_id,
                                      on_ack=on_ack)
                    return True
            if self.transport.host:
                status = self.transport.host.send_chat(peer_id, text)
                on_ack(status)
                return True
        return False

    def _flush_outbox(self):
        # Remove each item only when its ACK lands (ACKs may arrive
        # asynchronously), so a retry can never drop or duplicate it.
        for item in list(self.state.outbox):
            def on_ack(status, item=item):
                if status in (P.ACK_OK, P.ACK_STORED_AT_RELAY):
                    if item in self.state.outbox:
                        self.state.outbox.remove(item)
                    self.state.set_message_status(
                        item["to"], item["id"],
                        "Delivered" if status == P.ACK_OK
                        else "Held by relay — not delivered yet")
                    self.save()
                    self._render_thread()
                    self.refresh_chat_list()

            self._route_chat(item["to"], item["text"], item["id"], on_ack)
        self.save()

    def _on_typing_key(self, _event=None):
        if self.transport and self.current_peer:
            for session in self.transport.sessions.values():
                session.send_typing(self.current_peer)

    def ask_peer_key(self, peer_id):
        name = self.state.peer_name(peer_id)
        entered = simpledialog.askstring(
            "Private mode",
            f"{name} requires their 10-character key "
            "(letters/numbers, case doesn't matter), or paste their "
            "PLANECHAT1 share code. An old 5-digit key still works.",
            parent=self.root)
        if not entered:
            return
        proved = False
        if self.transport:
            for session in self.transport.sessions.values():
                proved = session.prove_key(peer_id, entered) or proved
        if proved:
            self.save()
            self.status("Key sent — try sending again.")
            self._flush_outbox()
        else:
            messagebox.showwarning(
                "Private mode",
                "That key/code didn't parse, or we are not connected "
                "to them or a relay right now.")

    # -- Bluetooth ---------------------------------------------------------
    def start_bluetooth(self):
        if self.transport:
            return
        try:
            self.transport = BluezTransport(
                self.state, self._on_ble_event,
                log=lambda line: self.status(line))
            self.transport.start()
            self.transport.start_discovery()
            self.status("Bluetooth on — looking for people nearby…")
            self.conn_var.set("● Bluetooth on — looking nearby")
        except BluezUnavailable as exc:
            self.transport = None
            self.status(str(exc))
            self.conn_var.set(f"○ {exc}")

    def _pump(self):
        if self.transport:
            self.transport.poll()
        self.root.after(200, self._pump)

    def _on_ble_event(self, event):
        kind = event.get("kind")
        if kind == "message":
            if event["peerId"] != self.current_peer:
                self.state.mark_unread(event["peerId"])
            self.save()
            self.refresh_chat_list()
            if event["peerId"] == self.current_peer:
                self._render_thread()
            else:
                self.status(f"New message from "
                            f"{self.state.peer_name(event['peerId'])}")
        elif kind == "hello":
            self.save()
            self.refresh_chat_list()
            self._flush_outbox()
            if event.get("isRelay"):
                self.status(f"Connected to relay "
                            f"{event['peer']['name']} — people behind "
                            "it appear in Nearby.")
                self.conn_var.set(
                    f"● Bluetooth on · relay {event['peer']['name']}")
        elif kind == "discovered":
            self.discovered[event["path"]] = event
            label = "relay" if event.get("isRelayName") else "device"
            self.status(f"Found PlaneChat {label}: {event['name']} "
                        "— open Nearby (✎) to connect.")
        elif kind == "typing":
            self.typing_peer = event["peerId"]
            if event["peerId"] == self.current_peer:
                self._render_thread()
            self.root.after(3000, self._clear_typing)
        elif kind == "auth-result":
            self.status("Key accepted." if event.get("ok")
                        else f"Key rejected ({event.get('reason')}).")
            if event.get("ok"):
                self._flush_outbox()
        elif kind == "ble-error":
            self.status(event.get("detail", "Bluetooth error"))

    def _clear_typing(self):
        self.typing_peer = None
        self._render_thread()

    # -- onboarding ---------------------------------------------------------
    def show_onboarding(self):
        win = tk.Toplevel(self.root)
        glass_fade_in(win)
        win.title("Welcome to PlaneChat")
        win.geometry("420x520")
        win.transient(self.root)
        win.grab_set()
        if self.state.onboarding_step == 2 and self.state.username:
            self._onboarding_step2(win)
            return
        tk.Label(win, text="PlaneChat", font=FONT_BIG).pack(pady=(24, 2))
        tk.Label(win, text="Chat with people nearby over Bluetooth.\n"
                           "No internet, no account.",
                 font=FONT, fg=MUTED, justify="center").pack()
        tk.Label(win, text="Username", font=FONT).pack(
            anchor="w", padx=32, pady=(20, 2))
        name_var = tk.StringVar(value=self.state.username)
        tk.Entry(win, textvariable=name_var, font=FONT).pack(
            fill="x", padx=32, ipady=5)
        colour_var = tk.StringVar(value=self.state.colour)
        swatches = tk.Frame(win)
        swatches.pack(pady=12)
        for colour in AVATAR_COLOURS:
            tk.Radiobutton(swatches, variable=colour_var, value=colour,
                           bg=colour, indicatoron=False, width=3,
                           height=1).pack(side="left", padx=2)
        private_var = tk.BooleanVar(value=False)
        tk.Checkbutton(
            win, variable=private_var, font=FONT,
            text="Private mode — people need my key to message me"
        ).pack(anchor="w", padx=32, pady=(8, 2))
        key_var = tk.StringVar()
        tk.Entry(win, textvariable=key_var, font=FONT).pack(
            fill="x", padx=32, ipady=5)
        tk.Label(win, text="10 letters/numbers, case doesn't matter. "
                           "Leave blank to generate one.",
                 font=FONT_SMALL, fg=MUTED).pack(padx=32, anchor="w")
        error = tk.Label(win, text="", font=FONT_SMALL, fg="#FF3B30")
        error.pack(pady=6)

        def next_step():
            try:
                shown = self.state.complete_onboarding_step1(
                    name_var.get(), colour_var.get(),
                    private=private_var.get(),
                    key=key_var.get().strip().upper())
            except ProfileError as exc:
                error.config(text=str(exc))
                return
            self.save()
            for child in win.winfo_children():
                child.destroy()
            self._onboarding_step2(win, shown_key=shown)

        tk.Button(win, text="Continue", font=FONT, bg=BLUE, fg="#FFFFFF",
                  relief="flat", command=next_step).pack(
                      fill="x", padx=32, pady=14, ipady=7)

    def _onboarding_step2(self, win, shown_key=None):
        tk.Label(win, text="Pairing", font=FONT_BIG).pack(pady=(24, 6))
        lines = ["No pairing code. Nearby PlaneChat devices connect",
                 "automatically over Bluetooth LE."]
        if shown_key:
            code = self.state.share_code(shown_key)
            lines += ["", f"Your private key: {shown_key}",
                      f"Share code: {code}",
                      "Shown once — share it face-to-face only."]
        tk.Label(win, text="\n".join(lines), font=FONT, fg=MUTED,
                 justify="center").pack(padx=24)
        if shown_key:
            code = self.state.share_code(shown_key)
            tk.Button(win, text="Copy share code", font=FONT,
                      relief="flat", fg=BLUE,
                      command=lambda: self.copy_text(code)).pack(pady=6)
        status = bluez_status()
        tk.Label(win, text=status["detail"], font=FONT_SMALL,
                 fg=MUTED, wraplength=360).pack(pady=14)

        def finish():
            self.state.finish_onboarding()
            self.save()
            win.destroy()
            self.start_bluetooth()
            self.refresh_chat_list()

        tk.Button(win, text="Turn on Bluetooth & connect", font=FONT,
                  bg=BLUE, fg="#FFFFFF", relief="flat",
                  command=finish).pack(fill="x", padx=32, pady=8, ipady=7)
        tk.Button(win, text="Later", font=FONT, relief="flat",
                  command=finish).pack()

    # -- Nearby -------------------------------------------------------------
    def show_nearby(self):
        win = tk.Toplevel(self.root)
        glass_fade_in(win)
        win.title("Nearby")
        win.geometry("420x480")
        win.transient(self.root)
        tk.Label(win, text="Nearby", font=FONT_BIG).pack(pady=(16, 2))
        tk.Label(win, text="People appear here like AirDrop. "
                           "No code unless they show 🔒.",
                 font=FONT_SMALL, fg=MUTED).pack()
        listing = tk.Listbox(win, font=FONT, relief="flat",
                             activestyle="none")
        listing.pack(fill="both", expand=True, padx=16, pady=12)
        entries = []  # (action, value)

        def rebuild():
            listing.delete(0, "end")
            entries.clear()
            if self.transport and self.transport.host:
                for peer in self.transport.host.nearby():
                    lock = " 🔒" if peer["private"] else ""
                    listing.insert("end", f"● {peer['name']}{lock} — nearby")
                    entries.append(("chat", peer["peerId"]))
            for session in (self.transport.sessions.values()
                            if self.transport else []):
                for entry in session.directory:
                    lock = " 🔒" if entry.get("private") else ""
                    listing.insert(
                        "end", f"● {entry['name']}{lock} — via relay")
                    entries.append(("chat", entry["peerId"]))
            for path, found in self.discovered.items():
                tag = " (ESP32/Pi relay)" if found.get("isRelayName") \
                    else ""
                rssi = f" · {found['rssi']} dBm" if found.get("rssi") \
                    else ""
                listing.insert(
                    "end", f"◎ {found['name']}{tag}{rssi} — connect")
                entries.append(("connect", path))
            for peer in self.state.recent_peers():
                peer_id = peer["peerId"]
                if ("chat", peer_id) not in entries:
                    lock = " 🔒" if peer["private"] else ""
                    seen = last_seen_label(peer["lastSeen"])
                    suffix = f" — {seen.lower()}" if seen else " — recent"
                    listing.insert(
                        "end", f"○ {peer['name']}{lock}{suffix}")
                    entries.append(("chat", peer_id))
            if not entries:
                listing.insert("end", "Searching… nobody in range yet.")

        def pick(_event=None):
            sel = listing.curselection()
            if not sel or sel[0] >= len(entries):
                return
            action, value = entries[sel[0]]
            if action == "connect":
                if self.transport:
                    self.transport.connect_device(value)
                win.destroy()
            else:
                win.destroy()
                if value not in self.state.chats:
                    self.state.chats[value] = []
                self.open_chat(value)
                if self.state.peer_is_private(value) and \
                        value not in self.state.peer_verifiers:
                    self.ask_peer_key(value)

        listing.bind("<Double-Button-1>", pick)
        tk.Button(win, text="Message / Connect", font=FONT, bg=BLUE,
                  fg="#FFFFFF", relief="flat", command=pick).pack(
                      fill="x", padx=16, pady=(0, 8), ipady=6)
        tk.Button(win, text="Refresh", font=FONT, relief="flat",
                  command=lambda: (self.start_bluetooth(), rebuild())
                  ).pack(pady=(0, 12))
        rebuild()
        win.after(2000, lambda: win.winfo_exists() and rebuild())

    # -- Settings -------------------------------------------------------------
    def show_settings(self):
        win = tk.Toplevel(self.root)
        glass_fade_in(win)
        win.title("Settings")
        win.geometry("460x620")
        win.transient(self.root)
        canvas = tk.Canvas(win, highlightthickness=0)
        scroll = ttk.Scrollbar(win, orient="vertical",
                               command=canvas.yview)
        body = tk.Frame(canvas)
        body.bind("<Configure>", lambda _e: canvas.configure(
            scrollregion=canvas.bbox("all")))
        canvas.create_window((0, 0), window=body, anchor="nw", width=430)
        canvas.configure(yscrollcommand=scroll.set)
        canvas.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")

        def heading(text):
            tk.Label(body, text=text, font=("DejaVu Sans", 13, "bold")
                     ).pack(anchor="w", padx=20, pady=(18, 4))

        def note(text):
            tk.Label(body, text=text, font=FONT_SMALL, fg=MUTED,
                     wraplength=390, justify="left").pack(
                         anchor="w", padx=20)

        def button(text, command):
            tk.Button(body, text=text, font=FONT, relief="flat",
                      bg=SIDEBAR_BG, command=command).pack(
                          fill="x", padx=20, pady=3, ipady=5)

        heading("Profile")
        note(f"{initials(self.state.username)} · {self.state.username}\n"
             f"Peer ID {self.state.peer_id}")
        button("Edit profile…", lambda: self._edit_profile(win))

        heading("Private mode")
        if self.state.private_required:
            note("On — people need your 10-character key to message you.")
            button("Rotate key…", lambda: self._rotate_key(win))
            button("Turn private mode off", lambda: (
                self.state.disable_private(), self._after_private_change(),
                win.destroy(), self.show_settings()))
        else:
            note("Off — anyone nearby can message you.")
            button("Turn private mode on…", lambda: self._rotate_key(win))

        heading("Bluetooth relay (ESP32 / Raspberry Pi)")
        status = bluez_status()
        relay = self.state.relay_name or "none connected"
        note(f"Bluetooth: {status['detail']}\nRelay: {relay}\n"
             "Optional: one ESP32 or Pi relay lets web/Bluefy users "
             "join and holds messages for people out of range. Native "
             "apps talk directly with no relay. The relay is "
             "infrastructure — it never appears as a person or chat; "
             "people behind it appear in Nearby.")
        button("Connect to relay", self._connect_relay)
        button("Relay setup guide…",
               lambda: self.show_relay_guide(parent=win))

        heading("Pairing & Bluetooth")
        note("No pairing code. This computer advertises PlaneChat and "
             "scans at the same time. Follow airline/crew Bluetooth "
             "instructions.")
        button("Start Bluetooth", self.start_bluetooth)
        button("Nearby", lambda: (win.destroy(), self.show_nearby()))

        heading("Status")
        unread = self.state.unread_count
        note(f"{self.conn_var.get()}\n"
             f"{unread} unread conversation(s) · "
             f"{len(self.state.outbox)} queued message(s)")
        if self.state.outbox:
            button("Retry queued messages now",
                   lambda: self.retry_queued())
        if self.state.own_key_once:
            code = self.state.share_code(self.state.own_key_once)
            button("Copy share code", lambda: self.copy_text(code))

        heading("Keyboard shortcuts")
        note("Ctrl+N  Nearby / new message\n"
             "Ctrl+F  Search conversations (Esc clears)\n"
             "Ctrl+,  Settings\n"
             "Ctrl+R  Retry queued messages\n"
             "Enter   Send message")

        heading("Storage")
        note("Chats, profile and key verifiers are encrypted on this "
             "computer (ChaCha20-Poly1305). Bluetooth traffic itself "
             "is plaintext and identity is self-asserted — private "
             "mode is a convenience gate, not encryption.")

    def _after_private_change(self):
        self.save()
        if self.transport and self.transport.host:
            self.transport.host.refresh_private()

    def _edit_profile(self, parent):
        name = simpledialog.askstring(
            "Edit profile", "Username:",
            initialvalue=self.state.username, parent=parent)
        if name is None:
            return
        try:
            self.state.username = validate_username(name)
        except ProfileError as exc:
            messagebox.showwarning("Profile", str(exc), parent=parent)
            return
        self.save()
        if self.transport:
            for session in self.transport.sessions.values():
                session.start()  # re-hello with the new name
        self.status("Profile saved — nearby devices see the new name.")

    def _rotate_key(self, parent):
        entered = simpledialog.askstring(
            "Private key",
            "New 10-character key (letters/numbers, case doesn't "
            "matter). Leave blank to generate one.",
            parent=parent)
        if entered is None:
            return
        try:
            key = self.state.rotate_own_key(entered.strip().upper())
        except ProfileError as exc:
            messagebox.showwarning("Private key", str(exc), parent=parent)
            return
        self._after_private_change()
        code = self.state.share_code(key)
        win = tk.Toplevel(parent)
        glass_fade_in(win)
        win.title("Private key")
        win.transient(parent)
        tk.Label(win, font=FONT, justify="center", wraplength=380,
                 text=f"Your key: {key}\nShare code: {code}\n"
                      "Shown once — share face-to-face only. "
                      "Old key no longer works.").pack(padx=24, pady=16)
        tk.Button(win, text="Copy share code", font=FONT, relief="flat",
                  bg=BLUE, fg="#FFFFFF",
                  command=lambda: self.copy_text(code)).pack(
                      fill="x", padx=24, pady=4, ipady=6)
        tk.Button(win, text="Done", font=FONT, relief="flat",
                  command=win.destroy).pack(pady=(4, 14))

    def show_relay_guide(self, parent=None):
        """Optional ESP32/Pi setup checklist. Skip/Close leaves at
        once with no warning (see RELAY_GUIDE_STAGES note)."""
        win = tk.Toplevel(parent or self.root)
        glass_fade_in(win)
        win.title("Relay setup")
        win.geometry("480x660")
        win.transient(parent or self.root)
        device_var = tk.StringVar(value="ESP32")
        checked = set()
        item_vars = {}

        tk.Label(win, text="Relay setup", font=FONT_BIG).pack(
            anchor="w", padx=20, pady=(16, 4))
        tk.Label(
            win, font=FONT_SMALL, fg=MUTED, wraplength=440,
            justify="left",
            text="Optional. This app talks to nearby devices "
                 "directly — a relay mainly lets web/Bluefy users "
                 "join and holds messages for people out of range. "
                 "Skip any time; nothing changes if you never set "
                 "one up. Messages are plaintext inside the relay. "
                 "Follow airline and crew instructions on "
                 "Bluetooth.").pack(anchor="w", padx=20)
        chooser = tk.Frame(win)
        chooser.pack(anchor="w", padx=20, pady=(10, 2))
        progress_label = tk.Label(win, font=FONT_SMALL, fg=MUTED)
        progress_label.pack(anchor="w", padx=20)
        progress = ttk.Progressbar(win, mode="determinate")
        progress.pack(fill="x", padx=20, pady=(2, 8))

        canvas = tk.Canvas(win, highlightthickness=0)
        scroll = ttk.Scrollbar(win, orient="vertical",
                               command=canvas.yview)
        body = tk.Frame(canvas)
        body.bind("<Configure>", lambda _e: canvas.configure(
            scrollregion=canvas.bbox("all")))
        canvas.create_window((0, 0), window=body, anchor="nw",
                             width=430)
        canvas.configure(yscrollcommand=scroll.set)
        canvas.pack(side="left", fill="both", expand=True)
        scroll.pack(side="right", fill="y")

        footer = tk.Frame(win)
        footer.pack(side="bottom", fill="x", padx=20, pady=12)
        tk.Button(footer, text="Skip for now", font=FONT,
                  relief="flat", fg=BLUE,
                  command=win.destroy).pack(side="left")
        tk.Button(footer, text="Done", font=FONT, relief="flat",
                  bg=BLUE, fg="#FFFFFF",
                  command=win.destroy).pack(side="right")

        def render_steps():
            for child in body.winfo_children():
                child.destroy()
            device = device_var.get()
            done, total = relay_guide_progress(device, checked)
            progress.config(maximum=max(total, 1), value=done)
            progress_label.config(
                text="All steps done — relay ready"
                if done == total else
                f"Step {min(done + 1, total)} of {total} · "
                f"{done} ticked off")
            for title, items in RELAY_GUIDE_STAGES[device]:
                tk.Label(body, text=title,
                         font=("DejaVu Sans", 13, "bold")).pack(
                             anchor="w", padx=20, pady=(14, 4))
                for item in items:
                    key = f"{device}-{item}"
                    var = item_vars.setdefault(
                        key, tk.BooleanVar(value=key in checked))

                    def toggled(key=key, var=var):
                        if var.get():
                            checked.add(key)
                        else:
                            checked.discard(key)
                        render_steps()

                    tk.Checkbutton(
                        body, text=item, variable=var, font=FONT,
                        wraplength=380, justify="left", anchor="w",
                        command=toggled).pack(
                            anchor="w", padx=20, fill="x")
                if title.startswith("4"):
                    status = tk.Label(
                        body, font=FONT_SMALL, fg=MUTED,
                        text="Status: "
                             f"{self.state.relay_name or 'none connected'}")
                    status.pack(anchor="w", padx=20, pady=(4, 2))

                    def connect(status=status):
                        self._connect_relay()
                        status.config(
                            text="Status: "
                                 f"{self.state.relay_name or 'searching…'}")

                    tk.Button(body, text="Connect to relay",
                              font=FONT, relief="flat", bg=SIDEBAR_BG,
                              fg=BLUE, command=connect).pack(
                                  fill="x", padx=20, pady=3, ipady=5)

        for name in RELAY_GUIDE_STAGES:
            tk.Radiobutton(chooser, text=name, value=name,
                           variable=device_var, font=FONT,
                           command=render_steps).pack(side="left")
        render_steps()
        return win

    def _connect_relay(self):
        self.start_bluetooth()
        for path, found in self.discovered.items():
            if found.get("isRelayName") and self.transport:
                self.transport.connect_device(path)
                self.status("Connecting to relay…")
                return
        self.status("No relay found yet — power the ESP32/Pi relay, "
                    "then check Nearby.")


def main():
    root = tk.Tk()
    PlaneChatApp(root)
    root.mainloop()


if __name__ == "__main__":
    main()

package com.caspar.planechat

// MainActivity.kt — PlaneChat Android. Native Kotlin views built in code,
// zero HTML/WebView, no Compose/AppCompat dependencies. Sleek minimal:
// white, sky-blue accent, flat. Nearby passengers, conversation, outbox,
// settings. No sample people/chats — empty state until someone is nearby.
import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.text.InputFilter
import android.text.InputType
import android.text.TextUtils
import android.view.Gravity
import android.view.WindowInsets
import android.view.View
import android.view.inputmethod.EditorInfo
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.Switch
import android.widget.TextView
import com.caspar.planechat.ble.NearbyBle
import com.caspar.planechat.media.MediaHandoff
import com.caspar.planechat.model.AppState
import com.caspar.planechat.model.ChatMessage
import com.caspar.planechat.model.Identity
import com.caspar.planechat.model.MessageState
import com.caspar.planechat.model.OutboxItem
import com.caspar.planechat.model.Passenger
import com.caspar.planechat.protocol.MeshRouter
import com.caspar.planechat.protocol.PlaneChatProtocol
import com.caspar.planechat.protocol.AckStatus
import com.caspar.planechat.storage.EncryptedStore
import java.util.concurrent.Executors

class MainActivity : Activity() {
    private val sky = Color.rgb(2, 132, 199)
    private val ink = Color.rgb(15, 23, 42)
    private val muted = Color.rgb(100, 116, 139)
    private val bubbleIn = Color.rgb(241, 245, 249)

    private lateinit var store: EncryptedStore
    private lateinit var state: AppState
    private lateinit var router: MeshRouter
    private lateinit var ble: NearbyBle
    private lateinit var gate: PrivateKeyGate
    private val io = Executors.newSingleThreadExecutor()

    private lateinit var statusView: TextView
    private lateinit var content: LinearLayout
    private var tab = "Chats"
    private var selectedId: String? = null
    private var inThread = false
    private var pendingSharePassengerId: String? = null
    private val tabButtons = mutableListOf<Button>()

    private companion object { const val PICK_MEDIA_REQUEST = 41 }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = EncryptedStore(this)
        state = try { store.load() } catch (e: Exception) { null } ?: AppState()
        state.passengers.forEach { it.nearby = false }
        gate = PrivateKeyGate(state)
        router = MeshRouter(state.myId, state.myLabel, gate)
        ble = NearbyBle(this, router)
        wireRouter()
        buildShell()
        requestBlePermissions()
        startBle()
        save()
        refresh()
    }

    override fun onDestroy() {
        save(); ble.shutdown()
        super.onDestroy()
    }

    private fun save() { try { store.save(state) } catch (e: Exception) { } }
    private fun find(id: String?): Passenger? =
        state.passengers.firstOrNull { it.id == id }

    private fun wireRouter() {
        router.onPassengerNearby = { id, label, priv ->
            runOnUiThread {
                val p = find(id) ?: Passenger(id, label).also { state.passengers.add(it) }
                p.label = label; p.nearby = true
                p.lastSeenMs = System.currentTimeMillis()
                p.privateRequired = priv?.required == true
                p.privateSalt = priv?.salt
                p.privateChallenge = priv?.challenge
                save(); refresh(); flushOutbox()
            }
        }
        router.onDirectorySeen = { entries ->
            runOnUiThread {
                for (e in entries) {
                    if (e.peerId == state.myId) continue
                    val p = find(e.peerId)
                        ?: Passenger(e.peerId, e.name).also { state.passengers.add(it) }
                    p.label = e.name; p.nearby = true
                    p.privateRequired = e.priv?.required == true
                    p.privateSalt = e.priv?.salt
                    p.privateChallenge = e.priv?.challenge
                }
                save(); refresh()
            }
        }
        router.onPassengerLeft = { id ->
            runOnUiThread { find(id)?.nearby = false; refresh() }
        }
        router.onTextReceived = { incoming ->
            runOnUiThread {
                val p = find(incoming.fromId) ?: Passenger(
                    incoming.fromId, incoming.fromLabel, nearby = true
                ).also { state.passengers.add(it) }
                if (state.messages.none { it.mid == incoming.mid }) {
                    state.messages.add(ChatMessage(incoming.mid, p.id, incoming.body,
                        false, incoming.sentAt ?: System.currentTimeMillis(),
                        MessageState.RECEIVED))
                    save(); refresh()
                }
            }
        }
        router.onLog = { msg -> runOnUiThread { statusView.text = msg } }
        ble.onLog = { msg -> runOnUiThread { statusView.text = msg } }
    }

    private fun startBle() {
        if (state.hostForOthers) ble.startHosting()
        if (state.lookForPassengers) ble.startLooking()
        statusView.text = "${ble.hostStatus}  ·  ${ble.guestStatus}"
    }

    private fun requestBlePermissions() {
        val wanted = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 31) {
            wanted += Manifest.permission.BLUETOOTH_SCAN
            wanted += Manifest.permission.BLUETOOTH_ADVERTISE
            wanted += Manifest.permission.BLUETOOTH_CONNECT
        } else {
            wanted += Manifest.permission.ACCESS_FINE_LOCATION
        }
        if (Build.VERSION.SDK_INT >= 33)
            wanted += Manifest.permission.POST_NOTIFICATIONS
        val missing = wanted.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isNotEmpty()) requestPermissions(missing.toTypedArray(), 7)
    }

    override fun onRequestPermissionsResult(requestCode: Int,
                                            permissions: Array<out String>,
                                            grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        startBle(); refresh()
    }

    // ---------- shell ----------
    private fun dp(v: Int): Int =
        (v * resources.displayMetrics.density + 0.5f).toInt()

    /** 48dp minimum touch target (Material), whatever the glyph size. */
    private fun <T : View> T.touchTarget(): T =
        apply { minimumHeight = dp(48); minimumWidth = dp(48) }

    /** Full-width settings control with side margins + touch target. */
    private fun <T : View> T.settingsRow(): T = apply {
        touchTarget()
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            setMargins(dp(16), dp(4), dp(16), dp(4))
        }
    }

    private fun buildShell() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
        }
        // Keep clear of status/navigation bars if the window ever goes
        // edge-to-edge (targetSdk 35+ enforces it); zero insets today.
        // System bars only — the IME is handled by adjustResize, so the
        // composer is lifted once, not double-counted.
        root.setOnApplyWindowInsetsListener { v, insets ->
            val top: Int; val bottom: Int
            if (Build.VERSION.SDK_INT >= 30) {
                val bars = insets.getInsets(WindowInsets.Type.systemBars())
                top = bars.top; bottom = bars.bottom
            } else {
                // Pre-API-30 fallback (deprecated but functional).
                @Suppress("DEPRECATION")
                val t = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                val b = insets.systemWindowInsetBottom
                top = t; bottom = b
            }
            v.setPadding(0, top, 0, bottom)
            insets
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(4))
        }
        header.addView(TextView(this).apply {
            text = "✈  PlaneChat"; textSize = 20f
            setTextColor(ink); typeface = Typeface.DEFAULT_BOLD
            maxLines = 1; ellipsize = TextUtils.TruncateAt.END
        })
        statusView = TextView(this).apply {
            textSize = 12f; setTextColor(muted)
            // Flexible middle: truncates instead of pushing the switch
            // off a narrow phone.
            maxLines = 1; ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setPadding(dp(12), 0, dp(8), 0)
        }
        header.addView(statusView)
        header.addView(Switch(this).apply {
            // Short label so title + status + switch fit ~360dp wide;
            // full meaning kept for accessibility.
            text = "Key"; contentDescription = "Require my key"
            isChecked = gate.enabled; touchTarget()
            setOnCheckedChangeListener { _, on ->
                if (on && state.myPrivateVerifier == null) setMyKeyDialog()
                else if (!on) { gate.disable(); router.reHelloAll() }
                save(); refresh()
            }
        })
        root.addView(header)

        val tabs = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        tabButtons.clear()
        for (name in listOf("Chats", "Outbox", "Settings")) {
            val b = Button(this).apply {
                text = name; isAllCaps = false; touchTarget()
                setTextColor(if (name == tab) sky else ink)
                setBackgroundColor(Color.WHITE)
                // Equal thirds at any width; never overflow the row.
                layoutParams = LinearLayout.LayoutParams(0,
                    LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                setOnClickListener { tab = name; inThread = false; refresh() }
            }
            tabButtons.add(b); tabs.addView(b)
        }
        root.addView(tabs)
        content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        root.addView(content)
        setContentView(root)
        // Responsive column: on tablet/landscape (>720dp) centre the
        // content at 720dp instead of stretching bubbles edge-to-edge.
        // Padding-only, so rotation/fold changes need no rebuild and
        // an in-progress draft survives.
        var appliedSide = -1
        root.addOnLayoutChangeListener { _, left, _, right, _, _, _, _, _ ->
            val side = maxOf(0, (right - left - dp(720)) / 2)
            if (side != appliedSide) {
                appliedSide = side
                header.setPadding(side + dp(16), dp(12), side + dp(16), dp(4))
                tabs.setPadding(side + dp(12), dp(4), side + dp(12), dp(4))
                content.setPadding(side, 0, side, 0)
            }
        }
    }

    private fun refresh() {
        for (b in tabButtons)
            b.setTextColor(if (b.text.toString() == tab) sky else ink)
        content.removeAllViews()
        when {
            inThread && selectedId != null -> buildThread()
            tab == "Outbox" -> buildOutbox()
            tab == "Settings" -> buildSettings()
            else -> buildPassengerList()
        }
    }

    private fun note(text: String): TextView = TextView(this).apply {
        this.text = text; textSize = 13f; setTextColor(muted)
        setPadding(dp(16), dp(6), dp(16), dp(6))
    }
    private fun heading(text: String): TextView = TextView(this).apply {
        this.text = text; textSize = 16f; setTextColor(ink)
        typeface = Typeface.DEFAULT_BOLD
        setPadding(dp(16), dp(16), dp(16), dp(4))
    }

    private fun buildPassengerList() {
        if (state.passengers.isEmpty()) {
            content.addView(heading("No one nearby yet"))
            content.addView(note("Keep PlaneChat open with Bluetooth on. " +
                "Passengers appear here when they come in range — no " +
                "internet, no account."))
            content.addView(note("${ble.hostStatus}\n${ble.guestStatus}"))
            return
        }
        val sorted = state.passengers.sortedWith(
            compareByDescending<Passenger> { it.nearby }.thenBy { it.label })
        val labels = sorted.map { p ->
            val preview = state.messages.lastOrNull { it.passengerId == p.id }?.body
                ?: p.statusText
            "${if (p.nearby) "● " else "○ "}${p.label}${if (p.privateRequired) "  🔒" else ""}\n$preview"
        }
        val list = ListView(this).apply {
            adapter = ArrayAdapter(this@MainActivity,
                android.R.layout.simple_list_item_1, labels)
            divider = null
            setOnItemClickListener { _, _, pos, _ ->
                val p = sorted[pos]
                selectedId = p.id; inThread = true; refresh()
            }
        }
        list.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        list.setPadding(dp(8), dp(4), dp(8), dp(16))
        list.clipToPadding = false
        content.addView(list)
    }

    private fun buildThread() {
        val p = find(selectedId) ?: run { inThread = false; refresh(); return }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(4), dp(16), dp(4))
        }
        top.addView(Button(this).apply {
            text = "‹"; textSize = 20f; setBackgroundColor(Color.WHITE)
            setTextColor(sky); touchTarget()
            contentDescription = "Back to chats"
            setOnClickListener { inThread = false; refresh() }
        })
        top.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            addView(TextView(this@MainActivity).apply {
                text = p.label; textSize = 17f; setTextColor(ink)
                typeface = Typeface.DEFAULT_BOLD
                maxLines = 1; ellipsize = TextUtils.TruncateAt.END
            })
            addView(TextView(this@MainActivity).apply {
                text = p.statusText + if (p.privateRequired) "  ·  🔒 needs their key" else ""
                textSize = 12f; setTextColor(muted)
                maxLines = 1; ellipsize = TextUtils.TruncateAt.END
            })
        })
        content.addView(top)

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        val bubbles = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(8))
        }
        for (m in state.messages.filter { it.passengerId == p.id }
                                .sortedBy { it.sentAt }) {
            val bubble = TextView(this).apply {
                text = m.body + if (m.mine && m.stateText.isNotEmpty())
                    "\n${m.stateText}" else ""
                textSize = 15f
                setTextColor(if (m.mine) Color.WHITE else ink)
                setBackgroundColor(if (m.mine) sky else bubbleIn)
                setPadding(dp(12), dp(8), dp(12), dp(8))
            }
            bubble.maxWidth = minOf(dp(560),
                (resources.displayMetrics.widthPixels * 0.78f).toInt())
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.gravity = if (m.mine) Gravity.END else Gravity.START
            lp.setMargins(0, dp(4), 0, dp(4))
            bubble.layoutParams = lp
            bubbles.addView(bubble)
        }
        scroll.addView(bubbles)
        scroll.post { scroll.fullScroll(View.FOCUS_DOWN) }
        content.addView(scroll)

        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(8), dp(8), dp(8))
        }
        bar.addView(Button(this).apply {
            text = "📎"; isAllCaps = false; touchTarget()
            contentDescription =
                "Attach photo or video for Nearby Share / share sheet (not AirDrop)"
            setBackgroundColor(Color.WHITE); setTextColor(sky)
            setOnClickListener { pickMedia(p) }
        })
        val composer = EditText(this).apply {
            hint = "Message ${p.label}"
            filters = arrayOf(InputFilter.LengthFilter(PlaneChatProtocol.MAX_TEXT_CHARS))
            // Grow to 4 lines, then scroll internally — never push
            // the thread off-screen or under the keyboard.
            maxLines = 4; minimumHeight = dp(48)
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_SEND
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        bar.addView(composer)
        val sendButton = Button(this).apply {
            text = "Send"; isAllCaps = false; touchTarget()
            minimumWidth = dp(72)
            setBackgroundColor(sky); setTextColor(Color.WHITE)
            setOnClickListener {
                val body = composer.text.toString().trim()
                if (body.isNotEmpty()) { composer.text.clear(); send(p, body) }
            }
        }
        composer.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEND) {
                sendButton.performClick(); true
            } else false
        }
        bar.addView(sendButton)
        content.addView(bar)
    }

    private fun buildOutbox() {
        content.addView(heading("Outbox"))
        if (state.outbox.isEmpty())
            content.addView(note("Empty — everything has been carried."))
        val lines = state.outbox.map { o ->
            "To ${find(o.toId)?.label ?: o.toId}  ·  ${o.reason}  ·  tries ${o.attempts}"
        } + "Stored here for absent passengers: ${router.storedCount}"
        content.addView(ListView(this).apply {
            adapter = ArrayAdapter(this@MainActivity,
                android.R.layout.simple_list_item_1, lines)
            divider = null
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
            setPadding(dp(8), dp(4), dp(8), dp(16)); clipToPadding = false
        })
    }

    private fun buildSettings() {
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
            isFillViewport = true
        }
        val flow = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 0, 0, dp(24))
        }
        flow.addView(heading("You"))
        flow.addView(note("Your name nearby (id ${state.myId}):"))
        val labelBox = EditText(this).apply { setText(state.myLabel); settingsRow() }
        flow.addView(labelBox)
        flow.addView(Button(this).apply {
            text = "Save name"; isAllCaps = false; settingsRow()
            setOnClickListener {
                state.myLabel = labelBox.text.toString().trim()
                    .ifEmpty { "Passenger" }
                router.myLabel = state.myLabel
                save(); statusView.text = "You are now ${state.myLabel}"
            }
        })
        flow.addView(heading("Nearby"))
        flow.addView(CheckBox(this).apply {
            text = "Be visible + pass messages on (host)"; settingsRow()
            isChecked = state.hostForOthers
            setOnCheckedChangeListener { _, on ->
                state.hostForOthers = on; save()
                if (on) ble.startHosting() else ble.stopHosting()
                statusView.text = ble.hostStatus
            }
        })
        flow.addView(CheckBox(this).apply {
            text = "Look for nearby passengers"; settingsRow()
            isChecked = state.lookForPassengers
            setOnCheckedChangeListener { _, on ->
                state.lookForPassengers = on; save()
                if (on) ble.startLooking() else ble.stopLooking()
                statusView.text = ble.guestStatus
            }
        })
        flow.addView(note("Chats, outbox and key hashes are encrypted on " +
            "this phone (AES-256-GCM, Android Keystore). Bluetooth " +
            "traffic itself is not encrypted."))
        flow.addView(heading("Private mode"))
        flow.addView(note("Require my key: others need your 5-digit key " +
            "to message you. They prove it without sending the key; " +
            "only a verifier is stored. Share face-to-face, rotate any " +
            "time. Convenience gate, not strong crypto."))
        flow.addView(Button(this).apply {
            text = "Set / rotate my key…"; isAllCaps = false; settingsRow()
            setOnClickListener { setMyKeyDialog() }
        })
        flow.addView(Button(this).apply {
            text = "Generate my key"; isAllCaps = false; settingsRow()
            setOnClickListener { applyMyKey(PrivateKeyGate.generateKey()) }
        })
        flow.addView(note(if (gate.enabled)
            "Private mode is ON — people need your key to message you."
            else "Private mode is off — anyone nearby can message you."))
        flow.addView(heading("Keys people shared with me"))
        val shareBox = EditText(this).apply { hint = "PLANECHAT1:…"; settingsRow() }
        flow.addView(shareBox)
        flow.addView(Button(this).apply {
            text = "Save share code"; isAllCaps = false; settingsRow()
            setOnClickListener {
                val parsed = PrivateKeyGate.tryParseShareCode(
                    shareBox.text.toString())
                val peer = parsed?.let { find(it.first) }
                statusView.text = when {
                    parsed == null -> "Share code looks wrong"
                    peer == null -> "That passenger isn't known/nearby yet"
                    gate.rememberPeerKey(peer, parsed.second) -> {
                        save(); "Key saved for ${peer.label}"
                    }
                    else -> "No salt from ${peer.label} yet"
                }
            }
        })
        if (state.passengers.isNotEmpty()) {
            val spinner = Spinner(this).apply {
                settingsRow()
                adapter = ArrayAdapter(this@MainActivity,
                    android.R.layout.simple_spinner_dropdown_item,
                    state.passengers.map { it.label })
            }
            flow.addView(spinner)
            fun chosen(): Passenger = state.passengers[spinner.selectedItemPosition]
            flow.addView(Button(this).apply {
                text = "Enter their key…"; isAllCaps = false; settingsRow()
                setOnClickListener { enterPeerKeyDialog(chosen()) { } }
            })
            flow.addView(Button(this).apply {
                text = "Forget their key"; isAllCaps = false; settingsRow()
                setOnClickListener {
                    gate.forgetPeerVerifier(chosen().id); save(); refresh()
                }
            })
        }
        scroll.addView(flow)
        content.addView(scroll)
    }

    // ---------- private gate ----------
    private fun ensureProof(p: Passenger, then: () -> Unit) {
        if (!p.privateRequired || gate.hasPeerVerifier(p.id)) then()
        else enterPeerKeyDialog(p) { ok -> if (ok) then() }
    }
    private fun enterPeerKeyDialog(p: Passenger, done: (Boolean) -> Unit) {
        pinDialog("Enter ${p.label}'s 5-digit key") { pin, error ->
            when {
                !PrivateKeyGate.isKeyFormat(pin) -> {
                    error.text = "Key must be exactly 5 digits."; false
                }
                !gate.rememberPeerKey(p, pin) -> {
                    error.text = "No salt from ${p.label} yet — wait until nearby."
                    false
                }
                else -> { save(); done(true); true }
            }
        }
    }
    private fun setMyKeyDialog() {
        pinDialog("Your new 5-digit key") { pin, error ->
            if (!PrivateKeyGate.isKeyFormat(pin)) {
                error.text = "Key must be exactly 5 digits."; false
            } else { applyMyKey(pin); true }
        }
    }
    private fun applyMyKey(key: String) {
        if (!gate.setMyKey(key)) return
        save(); router.reHelloAll(); refresh()
        AlertDialog.Builder(this)
            .setTitle("Share this key")
            .setMessage("Your key is now:  $key\nShare code:  " +
                "${gate.shareCode(key)}\n\nShare face-to-face. Shown " +
                "only this once; only a verifier is stored. Old " +
                "key/proofs no longer work.")
            .setPositiveButton("Done", null).show()
    }

    // onSubmit returns true to close, false to stay open with error set.
    private fun pinDialog(title: String,
                          onSubmit: (String, TextView) -> Boolean) {
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(12), dp(24), dp(4))
        }
        val pin = EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER or
                InputType.TYPE_NUMBER_VARIATION_PASSWORD
            filters = arrayOf(InputFilter.LengthFilter(5))
            gravity = Gravity.CENTER; textSize = 22f; minimumHeight = dp(56)
        }
        val error = TextView(this).apply {
            setTextColor(Color.rgb(220, 38, 38)); minimumHeight = dp(20)
        }
        layout.addView(pin); layout.addView(error)
        val dialog = AlertDialog.Builder(this)
            .setTitle(title).setView(layout)
            .setPositiveButton("Unlock", null)
            .setNegativeButton("Cancel", null)
            .create()
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
                if (onSubmit(pin.text.toString().trim(), error)) dialog.dismiss()
                else pin.text.clear()
            }
        }
        dialog.show()
    }

    // ---------- chatting ----------
    private fun send(p: Passenger, body: String) {
        ensureProof(p) { sendNow(p, body) }
    }
    private fun sendNow(p: Passenger, body: String) {
        val msg = ChatMessage(Identity.newMessageId(), p.id, body, true,
            System.currentTimeMillis(), MessageState.SENDING)
        state.messages.add(msg); save(); refresh()
        io.execute {
            val receipt = router.sendText(p.id, body, msg.mid,
                gate.proofForChat(p, msg.mid))
            runOnUiThread {
                when (receipt) {
                    null -> { msg.state = MessageState.WAITING
                              queueIt(msg, "Nobody in range to carry it") }
                    AckStatus.ACCEPTED -> msg.state = MessageState.DELIVERED
                    AckStatus.STORED_AT_RELAY -> msg.state = MessageState.HELD_BY_HOST
                    AckStatus.PRIVATE_REJECTED -> {
                        msg.state = MessageState.FAILED
                        gate.forgetPeerVerifier(p.id)
                        queueIt(msg, "Private key rejected — re-enter their key")
                    }
                    AckStatus.MALFORMED -> { msg.state = MessageState.FAILED
                              queueIt(msg, "Unconfirmed — will retry") }
                }
                save(); refresh()
            }
        }
    }

    private fun queueIt(msg: ChatMessage, reason: String) {
        if (state.outbox.any { it.mid == msg.mid }) return
        state.outbox.add(OutboxItem(msg.mid, msg.passengerId, msg.body,
                                    msg.sentAt, 0, reason))
    }

    // ---------- photo/video handoff (Nearby Share / share sheet) ----------
    // Android has no AirDrop. The file goes to the system share sheet
    // (Nearby Share / Quick Share may appear there); PlaneChat chat
    // stays text-only over native phone-to-phone BLE. The placeholder
    // is a local note, never sent to the peer, never a delivery claim.
    private fun pickMedia(p: Passenger) {
        pendingSharePassengerId = p.id
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
        }
        try {
            startActivityForResult(intent, PICK_MEDIA_REQUEST)
        } catch (e: ActivityNotFoundException) {
            statusView.text = "No file picker available on this device"
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int,
                                  data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_MEDIA_REQUEST || resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        val passenger = find(pendingSharePassengerId) ?: return
        val mime = contentResolver.getType(uri)
        if (!MediaHandoff.isPhotoOrVideo(mime)) {
            statusView.text = "Pick a photo or video"
            return
        }
        val name = displayName(uri)
        AlertDialog.Builder(this)
            .setTitle(name ?: "Photo/video")
            .setMessage("PlaneChat chat is text-only over Bluetooth, and " +
                "Android has no AirDrop. This hands the actual file to " +
                "Nearby Share / the share sheet (not AirDrop) — pick the " +
                "person there. PlaneChat can't confirm they received it.")
            .setPositiveButton(MediaHandoff.CHOOSER_TITLE) { _, _ ->
                shareMedia(passenger, uri, mime, name)
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun displayName(uri: Uri): String? {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME),
                              null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) return cursor.getString(index)
            }
        }
        return uri.lastPathSegment
    }

    private fun shareMedia(p: Passenger, uri: Uri, mime: String?,
                           name: String?) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime ?: "*/*"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // ClipData helps the read grant reach the chosen app.
            clipData = ClipData.newUri(contentResolver, name ?: "media", uri)
        }
        try {
            startActivity(Intent.createChooser(send, MediaHandoff.CHOOSER_TITLE))
        } catch (e: ActivityNotFoundException) {
            statusView.text = "No share sheet available on this device"
            return
        }
        // Recorded when the share sheet opens: handed off is all we
        // know (cancelling the sheet still leaves this local note).
        state.messages.add(ChatMessage(
            Identity.newMessageId(), p.id,
            MediaHandoff.placeholderText(name, mime), true,
            System.currentTimeMillis(), MessageState.HANDED_OFF,
            MediaHandoff.HANDOFF_KIND))
        save(); refresh()
    }

    private fun flushOutbox() {
        if (state.outbox.isEmpty()) return
        io.execute {
            for (item in state.outbox.toList()) {
                item.attempts++
                val peer = find(item.toId)
                val receipt = router.sendText(item.toId, item.body, item.mid,
                    peer?.let { gate.proofForChat(it, item.mid) })
                if (receipt == AckStatus.ACCEPTED ||
                    receipt == AckStatus.STORED_AT_RELAY) {
                    state.outbox.remove(item)
                    state.messages.firstOrNull { it.mid == item.mid }?.state =
                        if (receipt == AckStatus.ACCEPTED)
                            MessageState.DELIVERED else MessageState.HELD_BY_HOST
                }
            }
            runOnUiThread { save(); refresh() }
        }
    }
}

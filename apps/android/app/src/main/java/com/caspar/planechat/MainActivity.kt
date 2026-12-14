package com.caspar.planechat

// MainActivity.kt — PlaneChat Android. Native Kotlin views built in code,
// zero HTML/WebView, no Compose/AppCompat dependencies. Apple Messages
// vibe: iMessage blue/grey bubbles, Liquid Glass sheets + segmented
// chrome, SF-like type (system sans; SF itself can't be bundled),
// minimal chrome, generous spacing. AirDrop-style nearby: avatar
// circles pop in over a searching radar, tap to message (no code
// unless they show a lock). No sample people/chats.
import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.OpenableColumns
import android.provider.Settings
import android.bluetooth.BluetoothManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.TextWatcher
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
import android.widget.ProgressBar
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import com.caspar.planechat.ble.NearbyBle
import com.caspar.planechat.media.MediaHandoff
import com.caspar.planechat.model.AppState
import com.caspar.planechat.model.ChatMessage
import com.caspar.planechat.model.Identity
import com.caspar.planechat.model.MessageState
import com.caspar.planechat.model.Onboarding
import com.caspar.planechat.model.OnboardingStep
import com.caspar.planechat.model.OutboxItem
import com.caspar.planechat.model.Passenger
import com.caspar.planechat.model.Profile
import com.caspar.planechat.protocol.MeshRouter
import com.caspar.planechat.protocol.PlaneChatProtocol
import com.caspar.planechat.protocol.AckStatus
import com.caspar.planechat.storage.EncryptedStore
import java.util.concurrent.Executors
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper

class MainActivity : Activity() {
    // Messages palette, light + dark (system night mode decides):
    // blue #007AFF/#0A84FF, incoming grey #E9E9EB/#26262A.
    private var dark = false
    private var sky = Color.rgb(0, 122, 255)
    private var ink = Color.BLACK
    private var muted = Color.rgb(142, 142, 147)
    private var bubbleIn = Color.rgb(233, 233, 235)
    private var groupedBg = Color.rgb(242, 242, 247)
    private var hairline = Color.rgb(198, 198, 200)
    private var bg = Color.WHITE
    private var card = Color.WHITE
    private fun applyPalette() {
        dark = (resources.configuration.uiMode and
            Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        if (dark) {
            sky = Color.rgb(10, 132, 255); ink = Color.WHITE
            muted = Color.rgb(152, 152, 159)
            bubbleIn = Color.rgb(38, 38, 42)
            groupedBg = Color.rgb(28, 28, 30)
            hairline = Color.rgb(56, 56, 58)
            bg = Color.BLACK; card = Color.rgb(28, 28, 30)
        }
    }

    private lateinit var store: EncryptedStore
    private lateinit var state: AppState
    private lateinit var router: MeshRouter
    private lateinit var ble: NearbyBle
    private lateinit var gate: PrivateKeyGate
    private val io = Executors.newSingleThreadExecutor()

    private lateinit var statusView: TextView
    private lateinit var content: LinearLayout
    private lateinit var headerView: LinearLayout
    // Main UI is pure Messages (list + thread). Nearby, Outbox,
    // Settings and New Message are screens behind the avatar /
    // compose buttons, never tabs on the main screen.
    private var tab = "Messages"
    private var threadReturnTab = "Messages"
    private var selectedId: String? = null
    private var inThread = false
    private var searchQuery = ""
    private var newMessageQuery = ""
    private val typingIds = mutableSetOf<String>()
    private val typingHandler = Handler(Looper.getMainLooper())
    private var lastTypingSentAt = 0L
    private var pendingSharePassengerId: String? = null
    private var bleStarted = false
    // Hardware relay (ESP32/Pi) status for Settings; the relay is
    // infrastructure and never appears as a passenger/chat.
    private var relayStatus = "Not connected to a relay"
    // Onboarding step 2 dialog state (permission result updates it).
    private var bluetoothStepStatus: TextView? = null
    private var bluetoothStepAttempted = false
    // Avatar pop-in plays once per newly-nearby peer, not per refresh.
    private val seenNearbyIds = mutableSetOf<String>()

    private companion object { const val PICK_MEDIA_REQUEST = 41 }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyPalette()
        store = EncryptedStore(this)
        state = try { store.load() } catch (e: Exception) { null } ?: AppState()
        state.passengers.forEach { it.nearby = false }
        gate = PrivateKeyGate(state)
        router = MeshRouter(state.myId, state.myLabel, gate)
        ble = NearbyBle(this, router)
        wireRouter()
        buildShell()
        save()
        refresh()
        // First open: two-step onboarding — (1) username/colour/
        // private key, (2) Bluetooth permission/connect — before we
        // start advertising, so the first hello already carries the
        // saved profile and the permission prompt appears in context.
        // Existing users are not nagged; an interruption between
        // steps resumes at step 2. Username/profile persist in the
        // encrypted on-device store and survive restart.
        when (onboardingStep()) {
            OnboardingStep.PROFILE -> showProfileSheet(firstOpen = true)
            OnboardingStep.BLUETOOTH -> showBluetoothStep(generatedKey = null)
            OnboardingStep.DONE -> {
                requestBlePermissions(); startBleOnce()
            }
        }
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
            runOnUiThread {
                find(id)?.let { it.nearby = false; it.signalDbm = null }
                seenNearbyIds.remove(id); refresh()
            }
        }
        router.onPassengerSignal = { id, dbm ->
            runOnUiThread {
                val p = find(id) ?: return@runOnUiThread
                val bucketChanged =
                    Profile.signalBucket(p.signalDbm) != Profile.signalBucket(dbm)
                p.signalDbm = dbm
                // Only re-render when the closeness bucket changes, so
                // live RSSI doesn't flicker the grid/radar.
                if (bucketChanged && (tab == "Nearby" || tab == "NewMessage") && !inThread) refresh()
            }
        }
        router.onTextReceived = { incoming ->
            runOnUiThread {
                val p = find(incoming.fromId) ?: Passenger(
                    incoming.fromId, incoming.fromLabel, nearby = true
                ).also { state.passengers.add(it) }
                if (state.messages.none { it.mid == incoming.mid }) {
                    state.messages.add(ChatMessage(incoming.mid, p.id, incoming.body,
                        false, incoming.ts ?: System.currentTimeMillis(),
                        MessageState.RECEIVED))
                    typingIds.remove(p.id)
                    if (!inThread || selectedId != p.id)
                        state.unreadIds.add(p.id)
                    save(); refresh()
                }
            }
        }
        router.onTyping = { fromId, isTyping ->
            runOnUiThread {
                if (isTyping) {
                    typingIds.add(fromId)
                    typingHandler.postDelayed({
                        if (typingIds.remove(fromId) && inThread &&
                            selectedId == fromId) refresh()
                    }, 6_000)
                } else typingIds.remove(fromId)
                if (inThread && selectedId == fromId) refresh()
            }
        }
        router.onRelayStatus = { relayPeerId, people ->
            runOnUiThread {
                relayStatus = if (relayPeerId == null)
                    "Relay disconnected — searching…"
                else "Connected to PlaneChat Relay ($relayPeerId) · " +
                    if (people == 1) "1 person via relay"
                    else "$people people via relay"
                if (tab == "Settings") refresh()
            }
        }
        router.onLog = { msg -> runOnUiThread { statusView.text = msg } }
        ble.onLog = { msg -> runOnUiThread { statusView.text = msg } }
    }

    private fun onboardingStep(): OnboardingStep = Onboarding.step(
        profileChosen = state.profileChosen,
        onboardingDone = state.onboardingDone,
        hasLegacyIdentity = state.myLabel != "Passenger" ||
            state.messages.isNotEmpty())
    private fun bluetoothEnabled(): Boolean = try {
        (getSystemService(BluetoothManager::class.java))?.adapter
            ?.isEnabled == true
    } catch (e: Exception) { false }
    private fun missingBlePermissions(): List<String> {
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
        return wanted.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
    }
    private fun startBleOnce() {
        if (bleStarted) return
        bleStarted = true
        startBle()
    }
    private fun startBle() {
        if (state.hostForOthers) ble.startHosting()
        if (state.lookForPassengers) ble.startLooking()
        statusView.text = "${ble.hostStatus}  ·  ${ble.guestStatus}"
    }

    private fun requestBlePermissions() {
        val missing = missingBlePermissions()
        if (missing.isNotEmpty()) requestPermissions(missing.toTypedArray(), 7)
    }

    override fun onRequestPermissionsResult(requestCode: Int,
                                            permissions: Array<out String>,
                                            grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        // Only (re)start Bluetooth if onboarding is done or the user
        // tapped connect in step 2 — never behind the profile sheet.
        if (onboardingStep() == OnboardingStep.DONE ||
            bluetoothStepAttempted) {
            bleStarted = true
            startBle()
            bluetoothStepStatus?.text = bluetoothStepStatusText()
        }
        refresh()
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
        if (this is Button) {
            background = rounded(groupedBg, 12); setTextColor(sky)
        }
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            setMargins(dp(16), dp(4), dp(16), dp(4))
        }
    }

    private fun buildShell() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bg)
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
        // Pure Messages chrome: your avatar (account/pairing/privacy
        // menu) on the left, compose on the right. No app title, no
        // tabs, no status line on the main screen — status lives in
        // Nearby/Settings behind the avatar.
        statusView = TextView(this).apply {
            textSize = 12f; setTextColor(muted)
            maxLines = 2; ellipsize = TextUtils.TruncateAt.END
            setPadding(dp(20), dp(4), dp(20), dp(4))
        }
        headerView = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(0))
        }
        val avatarButton = avatarView(state.myLabel,
            state.avatarColorIndex, 34, 14f).apply {
            isClickable = true; isFocusable = true
            contentDescription =
                "Account menu: Nearby, pairing, profile, private key and settings"
            touchTarget()
            setOnClickListener { showAccountMenu() }
        }
        headerView.addView(avatarButton)
        headerView.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        headerView.addView(Button(this).apply {
            text = "✎"; textSize = 20f; isAllCaps = false
            contentDescription = "New message"
            setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            touchTarget()
            setOnClickListener {
                tab = "NewMessage"; inThread = false; refresh()
            }
        })
        root.addView(headerView)
        content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        root.addView(content)
        setContentView(root)
        // Responsive column: on tablet/landscape (>720dp) centre the
        // content at 720dp instead of stretching bubbles edge-to-edge.
        var appliedSide = -1
        root.addOnLayoutChangeListener { _, left, _, right, _, _, _, _, _ ->
            val side = maxOf(0, (right - left - dp(720)) / 2)
            if (side != appliedSide) {
                appliedSide = side
                headerView.setPadding(side + dp(16), dp(8),
                    side + dp(16), 0)
                content.setPadding(side, 0, side, 0)
            }
        }
    }

    /** Everything that is not the chat list/thread, behind the
     *  avatar: Nearby discovery, pairing/Bluetooth, account,
     *  private key and privacy (in Settings), plus the outbox. */
    /** Copy the share code with visible feedback. Only offered
     *  where the key is shown once — Settings stores a verifier
     *  only, so there is no code to copy from there. */
    private fun copyShareCode(code: String) {
        val cm = getSystemService(
            android.content.ClipboardManager::class.java)
        cm?.setPrimaryClip(ClipData.newPlainText("share code", code))
        Toast.makeText(this,
            "Share code copied — share face-to-face only",
            Toast.LENGTH_SHORT).show()
    }

    private fun presenceLabel(p: Passenger): String {
        if (p.nearby) return "Nearby now"
        if (p.lastSeenMs <= 0) return "Not in range"
        val mins = (System.currentTimeMillis() - p.lastSeenMs) / 60_000
        return when {
            mins < 1 -> "Last seen just now"
            mins < 60 -> "Last seen ${mins}m ago"
            mins < 1_440 -> "Last seen ${mins / 60}h ago"
            else -> "Last seen " + listTimeLabel(p.lastSeenMs)
        }
    }

    private fun showAccountMenu() {
        val items = arrayOf("Nearby people", "Settings", "Outbox")
        AlertDialog.Builder(this)
            .setTitle(state.myLabel)
            .setItems(items) { _, which ->
                tab = when (which) {
                    0 -> "Nearby"
                    1 -> "Settings"
                    else -> "Outbox"
                }
                inThread = false; refresh()
            }
            .setNegativeButton("Cancel", null)
            .show()
    }

    private fun backRow(label: String, toTab: String): Button =
        Button(this).apply {
            text = "‹ $label"; isAllCaps = false; touchTarget()
            textSize = 16f; setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            gravity = Gravity.START
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(8), dp(4), 0, 0); layoutParams = lp
            setOnClickListener { tab = toTab; inThread = false; refresh() }
        }

    private fun refresh() {
        if (::headerView.isInitialized)
            headerView.visibility =
                if (!inThread && tab == "Messages") View.VISIBLE
                else View.GONE
        content.removeAllViews()
        when {
            inThread && selectedId != null -> buildThread()
            tab == "Nearby" -> buildPassengerList()
            tab == "NewMessage" -> buildNewMessage()
            tab == "Outbox" -> buildOutbox()
            tab == "Settings" -> buildSettings()
            else -> buildMessagesList()
        }
    }

    // ---- Messages time labels (list row + centred separator) ----
    private fun isSameDay(a: Long, b: Long): Boolean {
        val ca = Calendar.getInstance().apply { timeInMillis = a }
        val cb = Calendar.getInstance().apply { timeInMillis = b }
        return ca.get(Calendar.YEAR) == cb.get(Calendar.YEAR) &&
            ca.get(Calendar.DAY_OF_YEAR) == cb.get(Calendar.DAY_OF_YEAR)
    }
    private fun listTimeLabel(ms: Long): String {
        val now = System.currentTimeMillis()
        return when {
            isSameDay(ms, now) ->
                SimpleDateFormat("h:mm a", Locale.getDefault())
                    .format(ms)
            isSameDay(ms, now - 86_400_000) -> "Yesterday"
            now - ms < 7 * 86_400_000L ->
                SimpleDateFormat("EEEE", Locale.getDefault()).format(ms)
            else -> SimpleDateFormat("M/d/yy", Locale.getDefault())
                .format(ms)
        }
    }
    private fun timestampLabel(ms: Long): String {
        val now = System.currentTimeMillis()
        val time = SimpleDateFormat("h:mm a", Locale.getDefault())
            .format(ms)
        return when {
            isSameDay(ms, now) -> "Today $time"
            isSameDay(ms, now - 86_400_000) -> "Yesterday $time"
            now - ms < 7 * 86_400_000L ->
                SimpleDateFormat("EEEE", Locale.getDefault())
                    .format(ms) + " " + time
            else -> SimpleDateFormat("MMM d, yyyy", Locale.getDefault())
                .format(ms) + ", " + time
        }
    }
    private fun emojiOnlyCount(text: String): Int? {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return null
        val count = trimmed.codePointCount(0, trimmed.length)
        // Rough grapheme check: 1-3 code points, all pictographic.
        if (count > 3) return null
        var i = 0
        while (i < trimmed.length) {
            val cp = trimmed.codePointAt(i)
            val type = Character.getType(cp)
            if (cp < 0x2190 || type == Character.DECIMAL_DIGIT_NUMBER
                    .toInt()) return null
            i += Character.charCount(cp)
        }
        return count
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


    /** Rounded-rect drawable (bubbles, pills, glass sheets). */
    private fun rounded(color: Int, radiusDp: Int,
                        strokeColor: Int? = null): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(color)
            if (strokeColor != null) setStroke(dp(1), strokeColor)
        }
    private fun circle(color: Int, strokeColor: Int? = null,
                       strokeDp: Int = 2): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(color)
            if (strokeColor != null) setStroke(dp(strokeDp), strokeColor)
        }

    /** Avatar circle: initials on colour (own choice, or derived). */
    private fun avatarView(name: String, colorIndex: Int, sizeDp: Int,
                           textSp: Float): TextView = TextView(this).apply {
        text = Profile.initials(name); textSize = textSp
        setTextColor(Color.WHITE); typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        background = circle(Profile.colorAt(colorIndex))
        layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
        contentDescription = name
    }

    /** Searching radar: still rings + one expanding pulse, own avatar
     *  sits in the middle (added by caller as overlay sibling). */
    private inner class RadarView : View(this@MainActivity) {
        private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = dp(1).toFloat()
            color = hairline
        }
        private val pulse = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; strokeWidth = dp(2).toFloat()
            color = sky
        }
        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f; val cy = height / 2f
            val maxR = minOf(width, height) / 2f - dp(4)
            for (f in listOf(0.38f, 0.68f, 1f))
                canvas.drawCircle(cx, cy, maxR * f, ring)
            if (state.lookForPassengers && isAttachedToWindow) {
                // 2.4 s pulse, phase from wall clock so a refresh
                // rebuild doesn't restart the animation visibly.
                val phase = (System.currentTimeMillis() % 2400) / 2400f
                pulse.alpha = ((1f - phase) * 160).toInt()
                canvas.drawCircle(cx, cy, maxR * (0.2f + 0.8f * phase), pulse)
                postInvalidateDelayed(50)
            }
        }
    }

    private fun radarBlock(sizeDp: Int): LinearLayout {
        val frame = android.widget.FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(sizeDp), dp(sizeDp))
                .apply { gravity = Gravity.CENTER_HORIZONTAL }
        }
        frame.addView(RadarView().apply {
            layoutParams = android.widget.FrameLayout.LayoutParams(
                android.widget.FrameLayout.LayoutParams.MATCH_PARENT,
                android.widget.FrameLayout.LayoutParams.MATCH_PARENT)
        })
        frame.addView(avatarView(state.myLabel, state.avatarColorIndex,
            44, 16f).apply {
            layoutParams = android.widget.FrameLayout.LayoutParams(
                dp(44), dp(44), Gravity.CENTER)
        })
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            addView(frame)
        }
    }

    // Pure Messages conversation list: large title, search, rows
    // with unread dot / avatar / preview / time + chevron.
    // Conversations only — nearby-but-never-messaged people are in
    // New Message (compose), not cluttering the list.
    private fun buildMessagesList() {
        content.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(20), dp(4), dp(20), dp(6))
            addView(TextView(this@MainActivity).apply {
                text = "Messages"; textSize = 34f; setTextColor(ink)
                typeface = Typeface.DEFAULT_BOLD
            })
            val unread = state.unreadIds.size
            if (unread > 0) addView(TextView(this@MainActivity).apply {
                text = if (unread > 99) "99+" else unread.toString()
                textSize = 13f; setTextColor(Color.WHITE)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                background = rounded(Color.rgb(255, 59, 48), 99)
                setPadding(dp(8), dp(2), dp(8), dp(2))
                contentDescription = "$unread unread conversation(s)"
                val lp = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT)
                lp.setMargins(dp(10), 0, 0, 0); layoutParams = lp
            })
        })
        val rowsBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        fun renderRows() {
            rowsBox.removeAllViews()
            val conversations = state.passengers.mapNotNull { p ->
                state.messages.filter { it.passengerId == p.id }
                    .maxByOrNull { it.sentAt }?.let { p to it }
            }.sortedByDescending { it.second.sentAt }
                .filter { (p, last) ->
                    searchQuery.isBlank() ||
                        p.label.contains(searchQuery, ignoreCase = true) ||
                        last.body.contains(searchQuery, ignoreCase = true)
                }
            if (conversations.isEmpty()) {
                rowsBox.addView(TextView(this@MainActivity).apply {
                    text = if (searchQuery.isBlank()) "No Messages"
                        else "No Results for “$searchQuery”"
                    textSize = 17f; setTextColor(ink)
                    typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                    setPadding(dp(32), dp(48), dp(32), dp(4))
                })
                if (searchQuery.isBlank())
                    rowsBox.addView(TextView(this@MainActivity).apply {
                        text = "Tap the compose button to message " +
                            "someone nearby."
                        textSize = 14f; setTextColor(muted)
                        gravity = Gravity.CENTER
                        setPadding(dp(32), 0, dp(32), dp(24))
                    })
                return
            }
            for ((p, last) in conversations) {
                rowsBox.addView(conversationRow(p, last))
                rowsBox.addView(View(this@MainActivity).apply {
                    setBackgroundColor(hairline)
                    val lp = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, dp(1))
                    lp.setMargins(dp(102), 0, 0, 0); layoutParams = lp
                })
            }
        }
        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(16), dp(2), dp(16), dp(8))
            layoutParams = lp
        }
        val clearSearch = Button(this).apply {
            text = "✕"; isAllCaps = false; textSize = 15f
            setTextColor(muted)
            background = ColorDrawable(Color.TRANSPARENT)
            contentDescription = "Clear search"
            visibility = if (searchQuery.isEmpty()) View.GONE
                else View.VISIBLE
            touchTarget()
        }
        searchRow.addView(EditText(this).apply {
            hint = "Search"; textSize = 16f; setTextColor(ink)
            setHintTextColor(muted)
            background = rounded(groupedBg, 10)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            minimumHeight = dp(48)
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setText(searchQuery)
            setSelection(text.length)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?,
                    a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?,
                    a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    searchQuery = s?.toString() ?: ""
                    clearSearch.visibility =
                        if (searchQuery.isEmpty()) View.GONE
                        else View.VISIBLE
                    renderRows()
                }
            })
            clearSearch.setOnClickListener { setText("") }
        })
        searchRow.addView(clearSearch)
        content.addView(searchRow)
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        scroll.addView(rowsBox)
        content.addView(scroll)
        (statusView.parent as? LinearLayout)?.removeView(statusView)
        if (statusView.text.isNullOrBlank())
            statusView.text = "${ble.hostStatus}  ·  ${ble.guestStatus}"
        content.addView(statusView)
        renderRows()
    }

    private fun conversationRow(p: Passenger, last: ChatMessage):
            LinearLayout {
        val unread = state.unreadIds.contains(p.id)
        val preview = (if (last.mine &&
            last.state != MessageState.HANDED_OFF) "You: " else "") +
            last.body
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(8))
            minimumHeight = dp(72)
            isClickable = true; isFocusable = true
            contentDescription = "${p.label}" +
                (if (unread) ", unread" else "") + ", $preview"
            addView(View(this@MainActivity).apply {
                background = if (unread) circle(sky)
                    else ColorDrawable(Color.TRANSPARENT)
                layoutParams = LinearLayout.LayoutParams(dp(12), dp(12))
                    .apply { setMargins(0, 0, dp(12), 0) }
            })
            addView(avatarView(p.label, Profile.derivedIndex(p.id),
                50, 19f))
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(12), 0, dp(8), 0)
                layoutParams = LinearLayout.LayoutParams(0,
                    LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                addView(TextView(this@MainActivity).apply {
                    text = p.label; textSize = 17f; setTextColor(ink)
                    typeface = Typeface.DEFAULT_BOLD
                    maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                })
                addView(TextView(this@MainActivity).apply {
                    text = preview; textSize = 15f
                    setTextColor(muted); maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                })
            })
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                addView(TextView(this@MainActivity).apply {
                    text = listTimeLabel(last.sentAt); textSize = 15f
                    setTextColor(muted); maxLines = 1
                })
                addView(TextView(this@MainActivity).apply {
                    text = "  ›"; textSize = 15f; setTextColor(muted)
                })
            })
            setOnClickListener { openThread(p) }
            setOnLongClickListener {
                val items = arrayOf(
                    if (unread) "Mark as Read" else "Mark as Unread",
                    "Delete Conversation")
                AlertDialog.Builder(this@MainActivity)
                    .setTitle(p.label)
                    .setItems(items) { _, which ->
                        if (which == 0) {
                            if (unread) state.unreadIds.remove(p.id)
                            else state.unreadIds.add(p.id)
                        } else {
                            state.messages.removeAll {
                                it.passengerId == p.id }
                            state.outbox.removeAll { it.toId == p.id }
                            state.unreadIds.remove(p.id)
                        }
                        save(); refresh()
                    }
                    .setNegativeButton("Cancel", null).show()
                true
            }
        }
    }

    // Compose: Messages' New Message screen — "To:" filter, nearby
    // people below. Radar/pairing detail stays behind the avatar.
    private fun buildNewMessage() {
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(4), dp(16), dp(4))
        }
        top.addView(Button(this).apply {
            text = "Cancel"; isAllCaps = false; touchTarget()
            textSize = 16f; setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            setOnClickListener { tab = "Messages"; refresh() }
        })
        top.addView(TextView(this).apply {
            text = "New Message"; textSize = 17f; setTextColor(ink)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        })
        top.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(72),
                LinearLayout.LayoutParams.WRAP_CONTENT)
        })
        content.addView(top)
        val rowsBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        fun renderRows() {
            rowsBox.removeAllViews()
            val people = state.passengers
                .sortedWith(compareByDescending<Passenger> { it.nearby }
                    .thenByDescending { it.lastSeenMs })
                .filter {
                    newMessageQuery.isBlank() || it.label.contains(
                        newMessageQuery, ignoreCase = true)
                }
            if (people.isEmpty()) {
                rowsBox.addView(note(
                    if (newMessageQuery.isBlank())
                        "Searching for people nearby… open PlaneChat " +
                            "on another device in Bluetooth range."
                    else "No one nearby matches “$newMessageQuery”."))
                return
            }
            for (p in people) {
                rowsBox.addView(LinearLayout(this@MainActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(16), dp(8), dp(16), dp(8))
                    minimumHeight = dp(60)
                    isClickable = true; isFocusable = true
                    contentDescription = "Message ${p.label}"
                    addView(avatarView(p.label,
                        Profile.derivedIndex(p.id), 40, 16f))
                    addView(LinearLayout(this@MainActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(dp(12), 0, 0, 0)
                        layoutParams = LinearLayout.LayoutParams(0,
                            LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                        addView(TextView(this@MainActivity).apply {
                            text = p.label; textSize = 16f
                            setTextColor(ink)
                            typeface = Typeface.DEFAULT_BOLD
                            maxLines = 1
                            ellipsize = TextUtils.TruncateAt.END
                        })
                        addView(TextView(this@MainActivity).apply {
                            text = when {
                                p.privateRequired ->
                                    "Private · code needed"
                                p.nearby -> "Nearby"
                                else -> "Last seen " +
                                    listTimeLabel(p.lastSeenMs)
                            }
                            textSize = 13f; setTextColor(muted)
                            maxLines = 1
                        })
                    })
                    if (p.nearby) addView(View(this@MainActivity).apply {
                        background = circle(Color.rgb(52, 199, 89))
                        layoutParams =
                            LinearLayout.LayoutParams(dp(9), dp(9))
                    })
                    setOnClickListener { openThread(p) }
                })
            }
        }
        val toRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(2), dp(16), dp(2))
        }
        toRow.addView(TextView(this).apply {
            text = "To:"; textSize = 16f; setTextColor(muted)
        })
        toRow.addView(EditText(this).apply {
            textSize = 16f; setTextColor(ink)
            background = ColorDrawable(Color.TRANSPARENT)
            minimumHeight = dp(48)
            setPadding(dp(10), dp(8), dp(8), dp(8))
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setText(newMessageQuery)
            setSelection(text.length)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?,
                    a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?,
                    a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    newMessageQuery = s?.toString() ?: ""
                    renderRows()
                }
            })
        })
        content.addView(toRow)
        content.addView(View(this).apply {
            setBackgroundColor(hairline)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(1))
        })
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        scroll.addView(rowsBox)
        content.addView(scroll)
        renderRows()
    }

    // AirDrop-style nearby (behind the avatar menu only): radar
    // while searching, avatar circles pop
    // in, tap to message. No code needed unless they show a lock.
    private fun buildPassengerList() {
        val nearby = state.passengers.filter { it.nearby }
            .sortedBy { it.label }
        val recent = state.passengers.filter { !it.nearby }
            .sortedByDescending { it.lastSeenMs }
        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        val flow = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 0, 0, dp(24))
        }
        flow.addView(backRow("Messages", "Messages"))
        (statusView.parent as? LinearLayout)?.removeView(statusView)
        flow.addView(statusView)
        flow.addView(TextView(this).apply {
            text = "Nearby"; textSize = 28f; setTextColor(ink)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(20), dp(12), dp(20), dp(2))
        })
        flow.addView(note(if (nearby.isEmpty())
            "Searching for people nearby… keep PlaneChat open with " +
                "Bluetooth on. No internet, no account."
            else "Tap a person to message — no code needed" +
                if (nearby.any { it.privateRequired })
                    ", unless they show 🔒." else "."))
        flow.addView(radarBlock(if (nearby.isEmpty()) 200 else 132))
        if (!state.lookForPassengers)
            flow.addView(note("Looking is off in Settings — turn on " +
                "\"Look for nearby passengers\" to find people."))
        if (nearby.isNotEmpty()) {
            // Avatar grid: 3 across on a phone, more on wide screens.
            val cols = maxOf(3, resources.displayMetrics.widthPixels / dp(112))
            for (row in nearby.chunked(cols)) {
                val rowView = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_HORIZONTAL
                    setPadding(dp(12), dp(8), dp(12), dp(0))
                }
                for (p in row) rowView.addView(nearbyCell(p))
                flow.addView(rowView)
            }
        }
        if (recent.isNotEmpty()) {
            flow.addView(heading("Recent"))
            for (p in recent) {
                val preview = state.messages
                    .lastOrNull { it.passengerId == p.id }?.body
                    ?: p.statusText
                flow.addView(LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(20), dp(8), dp(20), dp(8))
                    isClickable = true; isFocusable = true
                    contentDescription = "Message ${p.label}"
                    addView(avatarView(p.label,
                        Profile.derivedIndex(p.id), 50, 19f))
                    addView(LinearLayout(this@MainActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        setPadding(dp(12), 0, 0, 0)
                        addView(TextView(this@MainActivity).apply {
                            text = p.label +
                                if (p.privateRequired) "  🔒" else ""
                            textSize = 16f; setTextColor(ink)
                            typeface = Typeface.DEFAULT_BOLD
                            maxLines = 1
                            ellipsize = TextUtils.TruncateAt.END
                        })
                        addView(TextView(this@MainActivity).apply {
                            text = presenceLabel(p) +
                                if (preview.isNotBlank())
                                    " · $preview" else ""
                            textSize = 13f
                            setTextColor(muted); maxLines = 1
                            ellipsize = TextUtils.TruncateAt.END
                        })
                    })
                    setOnClickListener { openThread(p) }
                })
            }
        }
        scroll.addView(flow)
        content.addView(scroll)
    }

    private fun nearbyCell(p: Passenger): LinearLayout {
        val cell = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(dp(104),
                LinearLayout.LayoutParams.WRAP_CONTENT)
            setPadding(dp(4), dp(6), dp(4), dp(6))
            isClickable = true; isFocusable = true
            contentDescription = "Message ${p.label}, " +
                Profile.signalLabel(p.signalDbm, true)
            setOnClickListener { openThread(p) }
        }
        cell.addView(avatarView(p.label, Profile.derivedIndex(p.id),
            72, 26f))
        cell.addView(TextView(this).apply {
            text = p.label + if (p.privateRequired) " 🔒" else ""
            textSize = 14f; setTextColor(ink)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER; maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(6), 0, 0)
        })
        cell.addView(TextView(this).apply {
            text = Profile.signalLabel(p.signalDbm, true)
            textSize = 11f; setTextColor(muted)
            gravity = Gravity.CENTER; maxLines = 1
        })
        if (seenNearbyIds.add(p.id)) {
            // AirDrop pop-in: springy scale + fade, once per arrival.
            cell.alpha = 0f; cell.scaleX = 0.6f; cell.scaleY = 0.6f
            cell.animate().alpha(1f).scaleX(1f).scaleY(1f)
                .setDuration(380)
                .setInterpolator(
                    android.view.animation.OvershootInterpolator(1.6f))
                .start()
        }
        return cell
    }

    private fun openThread(p: Passenger) {
        threadReturnTab = tab
        selectedId = p.id; inThread = true
        if (state.unreadIds.remove(p.id)) save()
        refresh()
        // Private people stay gated: ask for their key up front (the
        // thread still opens if cancelled; sending re-checks).
        if (p.privateRequired && !gate.hasPeerVerifier(p.id))
            ensureProof(p) { }
    }

    private fun sendTypingSignal(p: Passenger, isTyping: Boolean) {
        val now = System.currentTimeMillis()
        if (isTyping && now - lastTypingSentAt < 3_000) return
        lastTypingSentAt = if (isTyping) now else 0L
        val proof = if (p.privateRequired)
            gate.proofForChat(p,
                PlaneChatProtocol.typingProofChatId(now)) else null
        if (p.privateRequired && proof == null) return
        router.sendTyping(p.id, isTyping, proof)
    }

    // Pure Messages thread: back chevron, centred avatar + name,
    // grouped bubbles with centred timestamps, Delivered under
    // your newest message, typing dots, capsule composer.
    // Status/signal/privacy live behind tapping the header.
    private fun buildThread() {
        val p = find(selectedId) ?: run { inThread = false; refresh(); return }
        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(4))
        }
        top.addView(Button(this).apply {
            text = "‹"; textSize = 28f
            background = ColorDrawable(Color.TRANSPARENT)
            setTextColor(sky); touchTarget()
            contentDescription = "Back"
            setOnClickListener {
                sendTypingSignal(p, false)
                inThread = false; tab = threadReturnTab; refresh()
            }
        })
        top.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            isClickable = true; isFocusable = true
            contentDescription = "${p.label}, conversation details"
            addView(avatarView(p.label, Profile.derivedIndex(p.id),
                40, 16f).apply {
                layoutParams = LinearLayout.LayoutParams(dp(40), dp(40))
                    .apply { gravity = Gravity.CENTER_HORIZONTAL }
            })
            addView(TextView(this@MainActivity).apply {
                text = p.label + "  ›"; textSize = 12f
                setTextColor(ink); typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER; maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
            setOnClickListener {
                AlertDialog.Builder(this@MainActivity)
                    .setTitle(p.label)
                    .setMessage(
                        Profile.signalLabel(p.signalDbm, p.nearby) +
                        "\n" + presenceLabel(p) +
                        "\n" + if (p.privateRequired)
                            "Private · code needed to message"
                        else "Open · no code needed")
                    .setPositiveButton("Done", null)
                    .setNeutralButton(
                        if (state.unreadIds.contains(p.id))
                            "Mark as Read" else "Mark as Unread") { _, _ ->
                        if (!state.unreadIds.remove(p.id))
                            state.unreadIds.add(p.id)
                        save()
                    }
                    .show()
            }
        })
        top.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(48),
                LinearLayout.LayoutParams.WRAP_CONTENT)
        })
        content.addView(top)
        content.addView(View(this).apply {
            setBackgroundColor(hairline)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(1))
        })

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f)
        }
        val bubbles = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(8))
        }
        val thread = state.messages.filter { it.passengerId == p.id }
            .sortedBy { it.sentAt }
        if (thread.isEmpty()) {
            bubbles.addView(avatarView(p.label,
                Profile.derivedIndex(p.id), 72, 28f).apply {
                val lp = LinearLayout.LayoutParams(dp(72), dp(72))
                lp.gravity = Gravity.CENTER_HORIZONTAL
                lp.setMargins(0, dp(36), 0, dp(10)); layoutParams = lp
            })
            bubbles.addView(TextView(this).apply {
                text = p.label; textSize = 17f; setTextColor(ink)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
            })
            bubbles.addView(TextView(this).apply {
                text = if (p.privateRequired)
                    "Private mode is on. Their code is needed to chat."
                else "Say hello — messages travel straight over Bluetooth."
                textSize = 14f; setTextColor(muted)
                gravity = Gravity.CENTER
                setPadding(dp(32), dp(4), dp(32), dp(24))
            })
        }
        val lastOutgoing = thread.lastOrNull { it.mine }
        var previous: ChatMessage? = null
        for (m in thread) {
            val prev = previous
            if (prev == null || !isSameDay(prev.sentAt, m.sentAt) ||
                m.sentAt - prev.sentAt >= 3_600_000) {
                bubbles.addView(TextView(this).apply {
                    text = timestampLabel(m.sentAt); textSize = 12f
                    setTextColor(muted); typeface = Typeface.DEFAULT_BOLD
                    gravity = Gravity.CENTER
                    setPadding(0, dp(if (prev == null) 4 else 18),
                        0, dp(8))
                })
            }
            val sameGroup = prev != null && prev.mine == m.mine &&
                isSameDay(prev.sentAt, m.sentAt) &&
                m.sentAt - prev.sentAt in 0 until 120_000
            val column = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = if (m.mine) Gravity.END else Gravity.START
            }
            val emojiCount = emojiOnlyCount(m.body)
            val bubble = TextView(this).apply {
                text = m.body
                textSize = when (emojiCount) {
                    1 -> 56f; 2 -> 48f; 3 -> 40f; else -> 17f
                }
                setTextColor(if (m.mine && emojiCount == null)
                    Color.WHITE else ink)
                if (emojiCount == null) {
                    background = rounded(
                        if (m.mine) sky else bubbleIn, 18)
                    setPadding(dp(14), dp(8), dp(14), dp(8))
                }
                setOnLongClickListener {
                    val cm = getSystemService(
                        android.content.ClipboardManager::class.java)
                    cm?.setPrimaryClip(ClipData.newPlainText(
                        "message", m.body))
                    true
                }
            }
            bubble.maxWidth = minOf(dp(560),
                (resources.displayMetrics.widthPixels * 0.78f).toInt())
            column.addView(bubble)
            if (m.mine && (m.state == MessageState.FAILED ||
                    m.state == MessageState.WAITING)) {
                bubble.isClickable = true
                bubble.contentDescription =
                    "Not delivered. Tap to retry sending."
                bubble.setOnClickListener { retryMessage(p, m) }
            }
            if (m.mine && m === lastOutgoing &&
                m.stateText.isNotEmpty()) {
                val retryable = m.state == MessageState.FAILED ||
                    m.state == MessageState.WAITING
                column.addView(TextView(this).apply {
                    text = when {
                        m.state == MessageState.FAILED ->
                            "Not Delivered · Tap to retry"
                        retryable -> m.stateText + " · Tap to retry"
                        else -> m.stateText
                    }
                    textSize = 11f
                    setTextColor(if (m.state == MessageState.FAILED)
                        Color.rgb(255, 59, 48) else muted)
                    setPadding(0, dp(2), dp(4), 0)
                    if (retryable) {
                        isClickable = true; touchTarget()
                        setOnClickListener { retryMessage(p, m) }
                    }
                })
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.gravity = if (m.mine) Gravity.END else Gravity.START
            lp.setMargins(0, dp(if (sameGroup) 2 else 10), 0, 0)
            column.layoutParams = lp
            bubbles.addView(column)
            previous = m
        }
        if (typingIds.contains(p.id)) {
            val dots = TextView(this).apply {
                text = "● ● ●"; textSize = 10f; setTextColor(muted)
                background = rounded(bubbleIn, 18)
                setPadding(dp(14), dp(12), dp(14), dp(12))
                contentDescription = "${p.label} is typing"
            }
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.gravity = Gravity.START
            lp.setMargins(0, dp(10), 0, 0)
            dots.layoutParams = lp
            bubbles.addView(dots)
            // Pulse the dots while the bubble is on screen.
            dots.animate().alpha(0.35f).setDuration(550)
                .withEndAction {
                    if (dots.isAttachedToWindow)
                        dots.animate().alpha(1f).setDuration(550)
                            .start()
                }.start()
        }
        scroll.addView(bubbles)
        scroll.post { scroll.smoothScrollTo(0, scroll.getChildAt(0)?.bottom ?: 0) }
        content.addView(scroll)

        content.addView(View(this).apply {
            setBackgroundColor(hairline)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(1))
        })
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(6), dp(12), dp(6))
        }
        bar.addView(Button(this).apply {
            text = "+"; textSize = 20f; isAllCaps = false
            contentDescription =
                "Attach photo or video for Nearby Share / share sheet (not AirDrop)"
            setTextColor(muted)
            background = circle(groupedBg)
            touchTarget()
            val lp = LinearLayout.LayoutParams(dp(48), dp(48))
            lp.setMargins(0, 0, dp(8), 0); layoutParams = lp
            setOnClickListener { pickMedia(p) }
        })
        val composer = EditText(this).apply {
            hint = "Text Message"; textSize = 17f; setTextColor(ink)
            setHintTextColor(muted)
            filters = arrayOf(InputFilter.LengthFilter(
                PlaneChatProtocol.MAX_TEXT_CHARS))
            maxLines = 5; minimumHeight = dp(48)
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_SEND
            background = rounded(bg, 20, hairline)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        bar.addView(composer)
        val sendButton = Button(this).apply {
            text = "↑"; textSize = 17f; isAllCaps = false
            contentDescription = "Send message"
            background = circle(sky); setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            touchTarget()
            val lp = LinearLayout.LayoutParams(dp(48), dp(48))
            lp.setMargins(dp(8), 0, 0, 0); layoutParams = lp
            setOnClickListener {
                val body = composer.text.toString().trim()
                if (body.isNotEmpty()) {
                    composer.text.clear()
                    sendTypingSignal(p, false)
                    send(p, body)
                }
            }
        }
        composer.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?,
                a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?,
                a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: Editable?) {
                sendTypingSignal(p,
                    !s.isNullOrBlank())
            }
        })
        composer.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEND) {
                sendButton.performClick(); true
            } else false
        }
        bar.addView(sendButton)
        content.addView(bar)
    }

    private fun buildOutbox() {
        content.addView(backRow("Messages", "Messages"))
        content.addView(heading("Outbox"))
        if (state.outbox.isEmpty())
            content.addView(note("Empty — everything has been carried."))
        val lines = state.outbox.map { o ->
            "To ${find(o.toId)?.label ?: o.toId}  ·  ${o.reason}  ·  tries ${o.attempts}"
        } + "Stored here for absent passengers: ${router.storedCount}"
        if (state.outbox.isNotEmpty())
            content.addView(Button(this).apply {
                text = "Retry now"; isAllCaps = false; settingsRow()
                setTextColor(sky)
                setOnClickListener {
                    flushOutbox()
                    Toast.makeText(this@MainActivity,
                        "Retrying queued messages…",
                        Toast.LENGTH_SHORT).show()
                }
            })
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
        flow.addView(Button(this).apply {
            text = "‹ Messages"; isAllCaps = false; touchTarget()
            textSize = 16f; setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            gravity = Gravity.START
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(8), dp(4), 0, 0); layoutParams = lp
            setOnClickListener { tab = "Messages"; refresh() }
        })
        flow.addView(heading("Settings"))
        flow.addView(heading("Pairing & Nearby"))
        flow.addView(Button(this).apply {
            text = "Nearby people…"; isAllCaps = false; settingsRow()
            setOnClickListener { tab = "Nearby"; refresh() }
        })
        flow.addView(Button(this).apply {
            text = "Outbox…"; isAllCaps = false; settingsRow()
            setOnClickListener { tab = "Outbox"; refresh() }
        })
        flow.addView(note("${state.unreadIds.size} unread " +
            "conversation(s) · ${state.outbox.size} queued " +
            "message(s) · ${state.passengers.count { it.nearby }} " +
            "people nearby"))
        flow.addView(heading("Account"))
        flow.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(groupedBg, 16)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(16), dp(4), dp(16), dp(4))
            layoutParams = lp
            setPadding(dp(16), dp(12), dp(16), dp(12))
            addView(avatarView(state.myLabel, state.avatarColorIndex,
                52, 20f))
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(14), 0, 0, 0)
                addView(TextView(this@MainActivity).apply {
                    text = state.myLabel; textSize = 18f
                    setTextColor(ink); typeface = Typeface.DEFAULT_BOLD
                    maxLines = 1; ellipsize = TextUtils.TruncateAt.END
                })
                addView(TextView(this@MainActivity).apply {
                    text = if (gate.enabled)
                        "🔒 Private — key required to message you"
                        else "Anyone nearby can message you"
                    textSize = 13f; setTextColor(muted)
                })
            })
        })
        flow.addView(Button(this).apply {
            text = "Edit profile…"; isAllCaps = false; settingsRow()
            setTextColor(sky)
            setOnClickListener { showProfileSheet(firstOpen = false) }
        })
        flow.addView(note("Your id is ${state.myId}. Your username is " +
            "saved in the encrypted cache on this phone, survives " +
            "restart, and is what people nearby see — edit it any " +
            "time above and the new name is broadcast to nearby " +
            "devices straight away. Your avatar colour is saved on " +
            "this phone (other phones show a colour from your id)."))
        flow.addView(heading("Bluetooth & pairing"))
        flow.addView(note("No pairing code: nearby PlaneChat devices " +
            "find and connect to each other automatically over " +
            "Bluetooth LE. Status: ${ble.hostStatus} · ${ble.guestStatus}"))
        flow.addView(Button(this).apply {
            text = "Connect / restart Bluetooth"; isAllCaps = false
            settingsRow()
            setOnClickListener {
                requestBlePermissions(); bleStarted = true; startBle()
                refresh()
            }
        })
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
        flow.addView(heading("Bluetooth relay"))
        flow.addView(note("Optional ESP32 / Raspberry Pi relay, so web " +
            "users can reach each other without a native app nearby. " +
            "Status: $relayStatus"))
        flow.addView(Button(this).apply {
            text = "Connect to relay"; isAllCaps = false
            settingsRow()
            setOnClickListener { connectRelay(); refresh() }
        })
        flow.addView(Button(this).apply {
            text = "Relay setup guide…"; isAllCaps = false
            settingsRow()
            setOnClickListener { showRelayGuide() }
        })
        flow.addView(note("Power the ESP32 or Pi — it advertises as " +
            "PlaneChat Relay — then tap Connect to relay. This app " +
            "connects automatically and people on the relay appear " +
            "in Nearby; tap a person, not the relay. Everyone who " +
            "wants to chat connects to the same relay. " +
            "\u201CStored at relay\u201D means the relay is holding " +
            "the message; it is not on their phone yet. Private " +
            "people still need their key. Messages are " +
            "plaintext inside the relay. Follow airline and crew " +
            "instructions on Bluetooth."))
        flow.addView(heading("Private mode"))
        flow.addView(Switch(this).apply {
            text = "Require my key"; settingsRow()
            contentDescription = "Require my key"
            isChecked = gate.enabled
            setOnCheckedChangeListener { _, on ->
                when {
                    on && state.myPrivateVerifier == null ->
                        setMyKeyDialog()
                    !on && gate.enabled -> {
                        gate.disable(); router.reHelloAll()
                    }
                }
                save(); refresh()
            }
        })
        flow.addView(note("Require my key: others need your " +
            "10-character key (letters/numbers, case doesn't " +
            "matter) to message you. They prove it without " +
            "sending the key; " +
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


    /** Existing relay connect action, shared by Settings + guide. */
    private fun connectRelay() {
        relayStatus = "Searching for PlaneChat Relay…"
        requestBlePermissions(); bleStarted = true; startBle()
        router.reHelloAll()
    }

    /**
     * Interactive ESP32 / Raspberry Pi relay setup guide (Settings →
     * Bluetooth relay). Optional on native: Skip/Close leaves at
     * once with no warning — native apps talk directly and never
     * need a relay (the no-relay warning is web-only). Checklist +
     * progress live only while the guide is open; nothing is
     * persisted, so skipping never nags on a later launch.
     */
    private fun showRelayGuide() {
        var device = "ESP32"
        val checked = mutableSetOf<String>()
        fun stages(): List<Pair<String, List<String>>> {
            val connect = "4 · Connect" to listOf(
                "Tap Connect to relay below — the relay advertises " +
                    "as PlaneChat Relay and this app connects " +
                    "automatically")
            val test = "5 · Test it" to listOf(
                "Connect a second device to the same relay " +
                    "(web/Bluefy or a native app)",
                "Check that person appears in Nearby — tap the " +
                    "person, not the relay",
                "Send a test message. \u201CStored at relay\u201D " +
                    "means the relay is holding it; it is not on " +
                    "their phone yet")
            return if (device == "ESP32") listOf(
                "1 · Choose your relay" to listOf(
                    "ESP32 development board",
                    "USB cable and a USB power source",
                    "Computer with Arduino IDE (or Arduino CLI)"),
                "2 · Flash the relay" to listOf(
                    "Install the ESP32 Arduino core",
                    "Install NimBLE-Arduino 2.x " +
                        "(Arduino IDE → Library Manager)",
                    "Open hardware/esp32/relay/" +
                        "planechat_esp32_relay.ino, keeping " +
                        "planechat_relay_core.h in the same folder",
                    "Select your board (e.g. ESP32 Dev Module) " +
                        "and serial port",
                    "Compile and upload"),
                "3 · Power it" to listOf(
                    "Power the board over USB",
                    "Optional check: serial monitor at 115200 " +
                        "shows \u201CPlaneChat Relay up: " +
                        "esp32-relay-\u2026\u201D"),
                connect, test)
            else listOf(
                "1 · Choose your relay" to listOf(
                    "Raspberry Pi with Bluetooth LE " +
                        "(Pi 3/4/5, Zero 2 W, \u2026)",
                    "Raspberry Pi OS (Bookworm or later)",
                    "USB power source"),
                "2 · Install the relay" to listOf(
                    "sudo apt update",
                    "sudo apt install bluez python3-dbus python3-gi",
                    "Get the relay: a repo checkout, or copy " +
                        "planechat_pi_relay.py and " +
                        "shared/protocol.py into one folder on the Pi",
                    "Optional: require a private relay key with " +
                        "the PLANECHAT_RELAY_KEY environment " +
                        "variable (10 letters/numbers, never on " +
                        "the command line)",
                    "Optional: install the systemd service " +
                        "(planechat-pi-relay.service) to run at boot"),
                "3 · Power it" to listOf(
                    "Power the Pi",
                    "Run python3 hardware/raspberry-pi/relay/" +
                        "planechat_pi_relay.py, or start the service",
                    "It advertises as PlaneChat Relay"),
                connect, test)
        }

        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(16))
        }
        body.addView(note("Optional. This app talks to nearby " +
            "devices directly — a relay mainly lets web/Bluefy " +
            "users join and holds messages for people out of " +
            "range. Skip any time; nothing changes if you never " +
            "set one up. Messages are plaintext inside the relay. " +
            "Follow airline and crew instructions on Bluetooth."))
        val progressLabel = note("")
        val progress = ProgressBar(this, null,
            android.R.attr.progressBarStyleHorizontal).apply {
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(16), 0, dp(16), dp(4)); layoutParams = lp
        }
        val stepsBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        fun renderSteps() {
            stepsBox.removeAllViews()
            val all = stages()
            val total = all.sumOf { it.second.size }
            val done = checked.count { it.startsWith("$device-") }
            progress.max = total; progress.progress = done
            progressLabel.text = if (done == total)
                "All steps done — relay ready"
                else "Step ${minOf(done + 1, total)} of $total · " +
                    "$done ticked off"
            progress.contentDescription =
                "Setup progress: $done of $total steps done"
            for ((title, items) in all) {
                stepsBox.addView(heading(title))
                for (item in items) {
                    val key = "$device-$item"
                    stepsBox.addView(CheckBox(this).apply {
                        text = item; settingsRow()
                        isChecked = key in checked
                        setOnCheckedChangeListener { _, on ->
                            if (on) checked.add(key)
                            else checked.remove(key)
                            renderSteps()
                        }
                    })
                }
                if (title.startsWith("4")) {
                    val status = note("Status: $relayStatus")
                    stepsBox.addView(status)
                    stepsBox.addView(Button(this).apply {
                        text = "Connect to relay"; isAllCaps = false
                        settingsRow()
                        setOnClickListener {
                            connectRelay()
                            status.text = "Status: $relayStatus"
                        }
                    })
                }
            }
        }
        val chooser = RadioGroup(this).apply {
            orientation = RadioGroup.HORIZONTAL
            setPadding(dp(16), dp(8), dp(16), 0)
            addView(RadioButton(this@MainActivity).apply {
                text = "ESP32"; isChecked = true
                setOnClickListener { device = "ESP32"; renderSteps() }
            })
            addView(RadioButton(this@MainActivity).apply {
                text = "Raspberry Pi"
                setOnClickListener {
                    device = "Raspberry Pi"; renderSteps()
                }
            })
        }
        body.addView(chooser)
        body.addView(progressLabel)
        body.addView(progress)
        body.addView(stepsBox)
        renderSteps()
        AlertDialog.Builder(this)
            .setTitle("Relay setup")
            .setView(ScrollView(this).apply { addView(body) })
            .setPositiveButton("Done", null)
            .setNegativeButton("Skip for now", null)
            .show()
    }

    /** Frosted-sheet spring entrance: rise + settle with overshoot. */
    private fun springIn(sheet: View) {
        sheet.alpha = 0f
        sheet.translationY = dp(48).toFloat()
        sheet.scaleX = 0.96f; sheet.scaleY = 0.96f
        sheet.animate().alpha(1f).translationY(0f)
            .scaleX(1f).scaleY(1f).setDuration(460)
            .setInterpolator(
                android.view.animation.OvershootInterpolator(1.15f))
            .start()
    }

    // ---------- first-open / edit profile (Liquid Glass sheet) ----------
    // Username, avatar initials+colour, optional private mode with an
    // optional 10-character key (blank = generate, or keep current when
    // editing). Persisted in encrypted state; edit later in Settings.
    private fun showProfileSheet(firstOpen: Boolean) {
        var chosenColor = state.avatarColorIndex
        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            // Liquid Glass: near-opaque white, big radius, hairline.
            background = rounded(if (dark) Color.argb(242, 28, 28, 30)
                else Color.argb(242, 255, 255, 255), 28,
                hairline)
            setPadding(dp(24), dp(20), dp(24), dp(16))
        }
        if (firstOpen) sheet.addView(TextView(this).apply {
            text = "● ○   Step 1 of 2"; textSize = 12f
            setTextColor(muted); gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(8))
        })
        sheet.addView(TextView(this).apply {
            text = if (firstOpen) "Welcome to PlaneChat" else "Your profile"
            textSize = 22f; setTextColor(ink)
            typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER
        })
        sheet.addView(TextView(this).apply {
            text = "Pick the name people nearby will see. " +
                "No account, nothing leaves this phone except your name."
            textSize = 13f; setTextColor(muted); gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, dp(16))
        })
        val preview = avatarView(state.myLabel, chosenColor, 84, 32f)
        sheet.addView(preview)
        val nameBox = EditText(this).apply {
            hint = "Your name (e.g. Caspar · 14A)"
            setText(if (firstOpen && state.myLabel == "Passenger") ""
                else state.myLabel)
            filters = arrayOf(InputFilter.LengthFilter(40))
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_CAP_WORDS
            background = rounded(groupedBg, 12)
            setPadding(dp(14), dp(10), dp(14), dp(10))
            minimumHeight = dp(52)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(0, dp(16), 0, dp(12)); layoutParams = lp
        }
        sheet.addView(nameBox)
        fun refreshPreview() {
            preview.text = Profile.initials(
                nameBox.text.toString().ifBlank { "?" })
            preview.background = circle(Profile.colorAt(chosenColor))
        }
        nameBox.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(s: Editable?) = refreshPreview()
            override fun beforeTextChanged(s: CharSequence?, a: Int,
                                           b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int,
                                       b: Int, c: Int) {}
        })
        // Colour swatches (two rows of four).
        val swatches = mutableListOf<TextView>()
        fun refreshSwatches() {
            swatches.forEachIndexed { i, v ->
                v.background = circle(Profile.colorAt(i),
                    if (i == chosenColor) ink else null, 3)
                v.text = if (i == chosenColor) "✓" else ""
            }
        }
        for (rowStart in listOf(0, 4)) {
            val rowView = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
            }
            for (i in rowStart until rowStart + 4) {
                val sw = TextView(this).apply {
                    gravity = Gravity.CENTER; setTextColor(Color.WHITE)
                    typeface = Typeface.DEFAULT_BOLD; textSize = 16f
                    contentDescription =
                        "Avatar colour ${Profile.colorNames[i]}"
                    layoutParams = LinearLayout.LayoutParams(dp(44), dp(44))
                        .apply { setMargins(dp(6), dp(4), dp(6), dp(4)) }
                    setOnClickListener {
                        chosenColor = i; refreshPreview(); refreshSwatches()
                    }
                }
                swatches.add(sw); rowView.addView(sw)
            }
            sheet.addView(rowView)
        }
        refreshSwatches(); refreshPreview()
        val privateSwitch = Switch(this).apply {
            text = "Private mode — require my key"
            isChecked = gate.enabled; touchTarget()
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(0, dp(12), 0, 0); layoutParams = lp
        }
        sheet.addView(privateSwitch)
        val keyBox = EditText(this).apply {
            hint = if (gate.enabled)
                "10 letters/numbers (blank keeps current)"
                else "10 letters/numbers (optional — blank generates one)"
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_VARIATION_PASSWORD or
                InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS
            filters = arrayOf(InputFilter.LengthFilter(10))
            gravity = Gravity.CENTER; textSize = 18f
            background = rounded(groupedBg, 12)
            setPadding(dp(14), dp(10), dp(14), dp(10))
            minimumHeight = dp(52)
            isEnabled = privateSwitch.isChecked
            alpha = if (isEnabled) 1f else 0.4f
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(0, dp(8), 0, 0); layoutParams = lp
        }
        sheet.addView(keyBox)
        privateSwitch.setOnCheckedChangeListener { _, on ->
            keyBox.isEnabled = on; keyBox.alpha = if (on) 1f else 0.4f
        }
        sheet.addView(TextView(this).apply {
            text = "Off: anyone nearby can message you, no code. " +
                "On: only people you give the key to. Key: exactly " +
                "10 letters/numbers, case doesn't matter, no " +
                "symbols or spaces."
            textSize = 12f; setTextColor(muted); gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, dp(4))
        })
        val error = TextView(this).apply {
            setTextColor(Color.rgb(255, 59, 48)); gravity = Gravity.CENTER
            minimumHeight = dp(20)
        }
        sheet.addView(error)
        val dialog = AlertDialog.Builder(this).setView(sheet).create()
        dialog.setCancelable(!firstOpen)
        dialog.setCanceledOnTouchOutside(!firstOpen)
        val saveButton = Button(this).apply {
            text = if (firstOpen) "Continue" else "Save profile"
            isAllCaps = false; touchTarget(); textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            background = rounded(sky, 14); setTextColor(Color.WHITE)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(52))
            lp.setMargins(0, dp(8), 0, 0); layoutParams = lp
            setOnClickListener {
                val name = nameBox.text.toString().trim()
                val key = keyBox.text.toString().trim()
                when {
                    name.isEmpty() ->
                        error.text = "Pick a name first."
                    privateSwitch.isChecked && key.isNotEmpty() &&
                        !PrivateKeyGate.isKeyFormat(key) ->
                        error.text = "Key must be exactly 10 " +
                            "letters/numbers — case doesn't matter, " +
                            "no symbols or spaces."
                    else -> {
                        state.myLabel = name
                        state.avatarColorIndex = chosenColor
                        state.profileChosen = true
                        router.myLabel = name
                        var generated: String? = null
                        if (privateSwitch.isChecked) {
                            when {
                                key.isNotEmpty() -> gate.setMyKey(key)
                                !gate.enabled -> {
                                    generated = PrivateKeyGate.generateKey()
                                    gate.setMyKey(generated!!)
                                }
                            }
                        } else if (gate.enabled) gate.disable()
                        // Username/colour/key persist in the encrypted
                        // on-device cache (survives restart); the new
                        // name is broadcast via re-hello below (and in
                        // every later hello) after a Settings edit.
                        if (firstOpen) state.onboardingDone = false
                        save(); dialog.dismiss()
                        router.reHelloAll(); refresh()
                        statusView.text = "You are now $name"
                        if (firstOpen) {
                            // Step 2 next; a generated key is shown
                            // there once (share code too).
                            showBluetoothStep(generated)
                        } else {
                            generated?.let { showGeneratedKey(it) }
                        }
                    }
                }
            }
        }
        sheet.addView(saveButton)
        if (!firstOpen) sheet.addView(Button(this).apply {
            text = "Cancel"; isAllCaps = false; touchTarget()
            setTextColor(sky); background = ColorDrawable(Color.TRANSPARENT)
            setOnClickListener { dialog.dismiss() }
        })
        dialog.window?.setBackgroundDrawable(
            ColorDrawable(Color.TRANSPARENT))
        dialog.show()
        springIn(sheet)
    }

    private fun bluetoothStepStatusText(): String = when {
        missingBlePermissions().isNotEmpty() ->
            "Bluetooth permission not allowed yet — tap connect and " +
                "allow it, or allow it later in Settings."
        !bluetoothEnabled() ->
            "Bluetooth is off — turn it on, then tap connect again."
        else -> "${ble.hostStatus}  ·  ${ble.guestStatus}"
    }

    // Onboarding step 2: pairing/Bluetooth permission/connect. No
    // pairing code to type — nearby devices connect automatically
    // over BLE once permission is allowed. Private key (step 1) is a
    // separate message gate, not pairing.
    private fun showBluetoothStep(generatedKey: String?) {
        bluetoothStepAttempted = false
        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            background = rounded(if (dark) Color.argb(242, 28, 28, 30)
                else Color.argb(242, 255, 255, 255), 28,
                hairline)
            setPadding(dp(24), dp(20), dp(24), dp(16))
        }
        sheet.addView(TextView(this).apply {
            text = "○ ●   Step 2 of 2"; textSize = 12f
            setTextColor(muted); gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(8))
        })
        sheet.addView(TextView(this).apply {
            text = "Connect over Bluetooth"; textSize = 22f
            setTextColor(ink); typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        })
        sheet.addView(radarBlock(132))
        sheet.addView(TextView(this).apply {
            text = "You appear as ${state.myLabel}. PlaneChat finds " +
                "people nearby and connects automatically — no " +
                "pairing code, no account, no internet. " +
                if (gate.enabled)
                    "Private mode is on: people need your " +
                        "10-character key before they can message you."
                else "Anyone nearby can tap your name and message " +
                    "you, no code needed."
            textSize = 13f; setTextColor(muted)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, dp(10))
        })
        if (generatedKey != null) sheet.addView(TextView(this).apply {
            text = "Your private key is:  " +
                "${PrivateKeyGate.normalize(generatedKey)}\nShare code:  " +
                "${gate.shareCode(generatedKey)}\nGive it face-to-face " +
                "to people who may message you. Shown only this once; " +
                "only a verifier is stored. Tap to copy the share code."
            isClickable = true; isFocusable = true
            contentDescription = "Copy share code"
            setOnClickListener {
                copyShareCode(gate.shareCode(generatedKey))
            }
            textSize = 13f; setTextColor(ink); gravity = Gravity.CENTER
            background = rounded(groupedBg, 16)
            setPadding(dp(16), dp(12), dp(16), dp(12))
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(0, dp(4), 0, dp(8)); layoutParams = lp
        })
        val status = TextView(this).apply {
            text = bluetoothStepStatusText()
            textSize = 13f; setTextColor(muted)
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(8), dp(12), dp(8))
            background = rounded(groupedBg, 16)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(0, dp(4), 0, dp(8)); layoutParams = lp
        }
        bluetoothStepStatus = status
        sheet.addView(status)
        val dialog = AlertDialog.Builder(this).setView(sheet).create()
        dialog.setCancelable(false)
        dialog.setCanceledOnTouchOutside(false)
        lateinit var finishButton: Button
        sheet.addView(Button(this).apply {
            text = "Allow Bluetooth & connect"; isAllCaps = false
            touchTarget(); textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            background = rounded(sky, 14); setTextColor(Color.WHITE)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(52))
            lp.setMargins(0, dp(8), 0, 0); layoutParams = lp
            setOnClickListener {
                bluetoothStepAttempted = true
                text = "Try connecting again"
                finishButton.text = "See who's nearby"
                requestBlePermissions()
                bleStarted = true
                startBle()
                status.text = bluetoothStepStatusText()
            }
        })
        sheet.addView(Button(this).apply {
            text = "Open Bluetooth settings"; isAllCaps = false
            touchTarget(); setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            setOnClickListener {
                try {
                    startActivity(Intent(
                        Settings.ACTION_BLUETOOTH_SETTINGS))
                } catch (e: ActivityNotFoundException) {
                    status.text = "Open Android Settings > Bluetooth " +
                        "to turn Bluetooth on."
                }
            }
        })
        finishButton = Button(this).apply {
            text = "Not now"; isAllCaps = false; touchTarget()
            textSize = 16f; setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            setOnClickListener {
                // Land on the pure Messages list. If they skipped
                // connecting, Bluetooth stays off this session;
                // Settings (behind the avatar) or next launch
                // can start it.
                state.onboardingDone = true
                save()
                bluetoothStepStatus = null
                dialog.dismiss()
                tab = "Messages"; inThread = false; refresh()
            }
        }
        sheet.addView(finishButton)
        dialog.window?.setBackgroundDrawable(
            ColorDrawable(Color.TRANSPARENT))
        dialog.show()
        springIn(sheet)
    }

    private fun showKeyDialog(title: String, message: String,
                              code: String) {
        val dialog = AlertDialog.Builder(this)
            .setTitle(title)
            .setMessage(message)
            .setNeutralButton("Copy share code", null)
            .setPositiveButton("Done", null)
            .create()
        dialog.setOnShowListener {
            dialog.getButton(AlertDialog.BUTTON_NEUTRAL)
                .setOnClickListener { copyShareCode(code) }
        }
        dialog.show()
    }

    private fun showGeneratedKey(key: String) {
        showKeyDialog("Your private key",
            "Your key is:  ${PrivateKeyGate.normalize(key)}\nShare code:  " +
                "${gate.shareCode(key)}\n\nGive it face-to-face to " +
                "people who may message you. Shown only this once; " +
                "only a verifier is stored.",
            gate.shareCode(key))
    }

    // ---------- private gate ----------
    private fun ensureProof(p: Passenger, then: () -> Unit) {
        if (!p.privateRequired || gate.hasPeerVerifier(p.id)) then()
        else enterPeerKeyDialog(p) { ok -> if (ok) then() }
    }
    private fun enterPeerKeyDialog(p: Passenger, done: (Boolean) -> Unit) {
        pinDialog("Enter ${p.label}'s key",
                  "10 letters/numbers, or old 5-digit key") { pin, error ->
            when {
                !PrivateKeyGate.isAccepted(pin) -> {
                    error.text = "Key must be 10 letters/numbers " +
                        "(case doesn't matter), or an old 5-digit key."
                    false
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
        pinDialog("Your new key",
                  "10 letters/numbers — case doesn't matter") { pin, error ->
            if (!PrivateKeyGate.isKeyFormat(pin)) {
                error.text = "Key must be exactly 10 letters/numbers " +
                    "— case doesn't matter, no symbols or spaces."
                false
            } else { applyMyKey(pin); true }
        }
    }
    private fun applyMyKey(key: String) {
        if (!gate.setMyKey(key)) return
        save(); router.reHelloAll(); refresh()
        showKeyDialog("Share this key",
            "Your key is now:  " +
                "${PrivateKeyGate.normalize(key)}\nShare code:  " +
                "${gate.shareCode(key)}\n\nShare face-to-face. Shown " +
                "only this once; only a verifier is stored. Old " +
                "key/proofs no longer work.",
            gate.shareCode(key))
    }

    // onSubmit returns true to close, false to stay open with error set.
    private fun pinDialog(title: String, hint: String,
                          onSubmit: (String, TextView) -> Boolean) {
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(24), dp(12), dp(24), dp(4))
        }
        val pin = EditText(this).apply {
            this.hint = hint
            inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_VARIATION_PASSWORD or
                InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS
            filters = arrayOf(InputFilter.LengthFilter(10))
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

    /** Manual retry of a failed/queued message: same message id
     *  (receivers dedupe), outbox entry replaced, not duplicated. */
    private fun retryMessage(p: Passenger, msg: ChatMessage) {
        ensureProof(p) {
            state.outbox.removeAll { it.mid == msg.mid }
            msg.state = MessageState.SENDING
            save(); refresh()
            io.execute {
                val receipt = router.sendText(p.id, msg.body, msg.mid,
                    gate.proofForChat(p, msg.mid))
                runOnUiThread {
                    when (receipt) {
                        null -> { msg.state = MessageState.WAITING
                                  queueIt(msg, "Nobody in range to carry it") }
                        AckStatus.ACCEPTED ->
                            msg.state = MessageState.DELIVERED
                        AckStatus.STORED_AT_RELAY ->
                            msg.state = MessageState.HELD_BY_HOST
                        AckStatus.PRIVATE_REJECTED -> {
                            msg.state = MessageState.FAILED
                            gate.forgetPeerVerifier(p.id)
                            queueIt(msg, "Private key rejected — re-enter their key")
                        }
                        AckStatus.MALFORMED -> {
                            msg.state = MessageState.FAILED
                            queueIt(msg, "Unconfirmed — will retry")
                        }
                    }
                    save(); refresh()
                }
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

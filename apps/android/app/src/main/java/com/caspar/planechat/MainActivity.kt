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

class MainActivity : Activity() {
    // Apple system palette: iMessage blue, grey bubble, grouped bg,
    // secondary label, separator hairline.
    private val sky = Color.rgb(0, 122, 255)
    private val ink = Color.BLACK
    private val muted = Color.rgb(142, 142, 147)
    private val bubbleIn = Color.rgb(233, 233, 235)
    private val groupedBg = Color.rgb(242, 242, 247)
    private val hairline = Color.rgb(198, 198, 200)

    private lateinit var store: EncryptedStore
    private lateinit var state: AppState
    private lateinit var router: MeshRouter
    private lateinit var ble: NearbyBle
    private lateinit var gate: PrivateKeyGate
    private val io = Executors.newSingleThreadExecutor()

    private lateinit var statusView: TextView
    private lateinit var content: LinearLayout
    private var tab = "Nearby"
    private var selectedId: String? = null
    private var inThread = false
    private var pendingSharePassengerId: String? = null
    private val tabButtons = mutableListOf<Button>()
    private var bleStarted = false
    // Onboarding step 2 dialog state (permission result updates it).
    private var bluetoothStepStatus: TextView? = null
    private var bluetoothStepAttempted = false
    // Avatar pop-in plays once per newly-nearby peer, not per refresh.
    private val seenNearbyIds = mutableSetOf<String>()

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
                if (bucketChanged && tab == "Nearby" && !inThread) refresh()
            }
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
            // Flexible middle: truncates instead of pushing the gear
            // off a narrow phone.
            maxLines = 1; ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            setPadding(dp(12), 0, dp(8), 0)
        }
        header.addView(statusView)
        // Main stays clean AirDrop-style Nearby: profile, pairing/
        // Bluetooth and private-key controls live behind this gear
        // (Settings), not cluttering the header.
        header.addView(Button(this).apply {
            text = "⚙"; textSize = 20f; isAllCaps = false
            contentDescription =
                "Settings: profile, Bluetooth and private key"
            setTextColor(muted)
            background = rounded(groupedBg, 20, hairline)
            touchTarget()
            setOnClickListener { tab = "Settings"; inThread = false; refresh() }
        })
        root.addView(header)

        val tabs = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            // Liquid Glass segmented control: translucent grey track,
            // white selected pill (see refresh()).
            background = rounded(groupedBg, 10, hairline)
            setPadding(dp(2), dp(2), dp(2), dp(2))
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(16), dp(6), dp(16), dp(6))
            layoutParams = lp
        }
        tabButtons.clear()
        for (name in listOf("Nearby", "Outbox")) {
            val b = Button(this).apply {
                text = name; isAllCaps = false; touchTarget(); textSize = 14f
                setTextColor(ink)
                background = rounded(Color.WHITE, 8)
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
                (tabs.layoutParams as LinearLayout.LayoutParams)
                    .setMargins(side + dp(16), dp(6), side + dp(16), dp(6))
                tabs.requestLayout()
                content.setPadding(side, 0, side, 0)
            }
        }
    }

    private fun refresh() {
        for (b in tabButtons) {
            val selected = b.text.toString() == tab
            b.background = if (selected) rounded(Color.WHITE, 8)
                else ColorDrawable(Color.TRANSPARENT)
            b.typeface = if (selected) Typeface.DEFAULT_BOLD
                else Typeface.DEFAULT
            b.setTextColor(ink)
        }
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

    // AirDrop-style nearby: radar while searching, avatar circles pop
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
                        Profile.derivedIndex(p.id), 44, 16f))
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
                            text = preview; textSize = 13f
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
        selectedId = p.id; inThread = true; refresh()
        // Private people stay gated: ask for their key up front (the
        // thread still opens if cancelled; sending re-checks).
        if (p.privateRequired && !gate.hasPeerVerifier(p.id))
            ensureProof(p) { }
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
        top.addView(avatarView(p.label, Profile.derivedIndex(p.id),
            36, 14f))
        top.addView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, 0, 0)
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            addView(TextView(this@MainActivity).apply {
                text = p.label; textSize = 17f; setTextColor(ink)
                typeface = Typeface.DEFAULT_BOLD
                maxLines = 1; ellipsize = TextUtils.TruncateAt.END
            })
            addView(TextView(this@MainActivity).apply {
                text = Profile.signalLabel(p.signalDbm, p.nearby) +
                    if (p.privateRequired) "  ·  🔒 needs their key" else ""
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
                // iMessage bubble: blue mine, grey theirs, 18dp round.
                background = rounded(if (m.mine) sky else bubbleIn, 18)
                setPadding(dp(14), dp(8), dp(14), dp(8))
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
            background = rounded(Color.WHITE, 20, hairline)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            layoutParams = LinearLayout.LayoutParams(0,
                LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        bar.addView(composer)
        val sendButton = Button(this).apply {
            text = "Send"; isAllCaps = false; touchTarget()
            minimumWidth = dp(72)
            background = rounded(sky, 20); setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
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
        flow.addView(Button(this).apply {
            text = "‹ Nearby"; isAllCaps = false; touchTarget()
            textSize = 16f; setTextColor(sky)
            background = ColorDrawable(Color.TRANSPARENT)
            gravity = Gravity.START
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT)
            lp.setMargins(dp(8), dp(4), 0, 0); layoutParams = lp
            setOnClickListener { tab = "Nearby"; refresh() }
        })
        flow.addView(heading("Settings"))
        flow.addView(heading("You"))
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


    // ---------- first-open / edit profile (Liquid Glass sheet) ----------
    // Username, avatar initials+colour, optional private mode with an
    // optional 5-digit key (blank = generate, or keep current when
    // editing). Persisted in encrypted state; edit later in Settings.
    private fun showProfileSheet(firstOpen: Boolean) {
        var chosenColor = state.avatarColorIndex
        val sheet = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            // Liquid Glass: near-opaque white, big radius, hairline.
            background = rounded(Color.argb(242, 255, 255, 255), 28,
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
                "5-digit key (blank keeps current)"
                else "5-digit key (optional — blank generates one)"
            inputType = InputType.TYPE_CLASS_NUMBER or
                InputType.TYPE_NUMBER_VARIATION_PASSWORD
            filters = arrayOf(InputFilter.LengthFilter(5))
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
                "On: only people you give the key to."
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
                        error.text = "Key must be exactly 5 digits."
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
        // Sheet springs up like a Liquid Glass card.
        sheet.alpha = 0f; sheet.translationY = dp(40).toFloat()
        sheet.animate().alpha(1f).translationY(0f).setDuration(320)
            .setInterpolator(
                android.view.animation.DecelerateInterpolator())
            .start()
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
            background = rounded(Color.argb(242, 255, 255, 255), 28,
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
                    "Private mode is on: people need your 5-digit " +
                        "key before they can message you."
                else "Anyone nearby can tap your name and message " +
                    "you, no code needed."
            textSize = 13f; setTextColor(muted)
            gravity = Gravity.CENTER
            setPadding(0, dp(6), 0, dp(10))
        })
        if (generatedKey != null) sheet.addView(TextView(this).apply {
            text = "Your private key is:  $generatedKey\nShare code:  " +
                "${gate.shareCode(generatedKey)}\nGive it face-to-face " +
                "to people who may message you. Shown only this once; " +
                "only a verifier is stored."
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
                // Land on clean Nearby. If they skipped connecting,
                // Bluetooth stays off this session; Settings (gear)
                // or the next launch can start it.
                state.onboardingDone = true
                save()
                bluetoothStepStatus = null
                dialog.dismiss()
                tab = "Nearby"; inThread = false; refresh()
            }
        }
        sheet.addView(finishButton)
        dialog.window?.setBackgroundDrawable(
            ColorDrawable(Color.TRANSPARENT))
        dialog.show()
        sheet.alpha = 0f; sheet.translationY = dp(40).toFloat()
        sheet.animate().alpha(1f).translationY(0f).setDuration(320)
            .setInterpolator(
                android.view.animation.DecelerateInterpolator())
            .start()
    }

    private fun showGeneratedKey(key: String) {
        AlertDialog.Builder(this)
            .setTitle("Your private key")
            .setMessage("Your key is:  $key\nShare code:  " +
                "${gate.shareCode(key)}\n\nGive it face-to-face to " +
                "people who may message you. Shown only this once; " +
                "only a verifier is stored.")
            .setPositiveButton("Done", null).show()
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

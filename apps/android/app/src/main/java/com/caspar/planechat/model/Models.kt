package com.caspar.planechat.model

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

// A passenger announced nearby. No sample/demo people: only real peers
// (kept after they leave range for history, marked not nearby).
class Passenger(
    var id: String, var label: String,
    var nearby: Boolean = false, var lastSeenMs: Long = 0,
    var privateRequired: Boolean = false,
    var privateSalt: String? = null,
    var privateChallenge: String? = null,
    // Transient BLE signal (dBm) from scanning; never persisted, and
    // only known for peers we discovered ourselves (not via relay).
    var signalDbm: Int? = null
) {
    val statusText: String get() = if (nearby) "Nearby now"
        else "Not in range — messages wait in your outbox"
    fun toJson(): JSONObject = JSONObject().put("id", id).put("label", label)
        .put("lastSeenMs", lastSeenMs)
    companion object {
        fun fromJson(o: JSONObject): Passenger = Passenger(
            o.optString("id"), o.optString("label", "Passenger"),
            false, o.optLong("lastSeenMs"))
    }
}

// HANDED_OFF: local note for a photo/video handed to Nearby Share /
// the share sheet (not AirDrop). Not sent over Bluetooth; receipt is
// never confirmed. Appended last so existing state names are stable.
enum class MessageState { WAITING, SENDING, DELIVERED, HELD_BY_HOST, RECEIVED, FAILED, HANDED_OFF }

class ChatMessage(
    var mid: String, var passengerId: String, var body: String,
    var mine: Boolean, var sentAt: Long, var state: MessageState,
    // Handoff kind for HANDED_OFF notes (e.g. "nearby-share").
    // Optional/backward compatible: absent in older stores -> null.
    var handoff: String? = null
) {
    val stateText: String get() = when (state) {
        MessageState.WAITING -> "Waiting for someone in range"
        MessageState.SENDING -> "Sending…"
        MessageState.DELIVERED -> "Delivered"
        MessageState.HELD_BY_HOST -> "Stored at relay — not delivered yet"
        MessageState.RECEIVED -> ""
        MessageState.FAILED -> "Couldn't send — will retry"
        MessageState.HANDED_OFF -> "Handed off — PlaneChat can't confirm receipt"
    }
    fun toJson(): JSONObject = JSONObject().put("mid", mid)
        .put("passengerId", passengerId).put("body", body).put("mine", mine)
        .put("sentAt", sentAt).put("state", state.name)
        .also { if (handoff != null) it.put("handoff", handoff) }
    companion object {
        fun fromJson(o: JSONObject): ChatMessage = ChatMessage(
            o.optString("mid"), o.optString("passengerId"), o.optString("body"),
            o.optBoolean("mine"), o.optLong("sentAt"),
            try { MessageState.valueOf(o.optString("state", "RECEIVED")) }
            catch (e: Exception) { MessageState.RECEIVED },
            o.optString("handoff").ifEmpty { null })
    }
}

class OutboxItem(
    var mid: String, var toId: String, var body: String,
    var sentAt: Long, var attempts: Int = 0, var reason: String = ""
) {
    fun toJson(): JSONObject = JSONObject().put("mid", mid).put("toId", toId)
        .put("body", body).put("sentAt", sentAt)
        .put("attempts", attempts).put("reason", reason)
    companion object {
        fun fromJson(o: JSONObject): OutboxItem = OutboxItem(
            o.optString("mid"), o.optString("toId"), o.optString("body"),
            o.optLong("sentAt"), o.optInt("attempts"), o.optString("reason"))
    }
}

// Profile/avatar helpers, mirrored in Windows Models.cs (same palette,
// initials and derived colour so a peer looks the same on both). The
// wire protocol carries only the name, so a peer's circle colour is
// derived deterministically from their peer id; your own chosen colour
// is stored locally and shown in your profile/settings preview.
object Profile {
    val colorNames = listOf("Sky", "Violet", "Pink", "Orange",
        "Green", "Teal", "Indigo", "Rose")
    // ARGB ints (pure Kotlin, no android.graphics dependency).
    val colors = listOf(0xFF0284C7.toInt(), 0xFF7C3AED.toInt(),
        0xFFDB2777.toInt(), 0xFFEA580C.toInt(), 0xFF16A34A.toInt(),
        0xFF0D9488.toInt(), 0xFF4F46E5.toInt(), 0xFFE11D48.toInt())
    fun colorAt(index: Int): Int =
        colors[((index % colors.size) + colors.size) % colors.size]
    fun derivedIndex(peerId: String): Int {
        var h = 0
        for (c in peerId) h = h * 31 + c.code
        return ((h % colors.size) + colors.size) % colors.size
    }
    fun initials(name: String): String {
        val parts = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (parts.isEmpty()) return "?"
        val first = parts[0].first().uppercaseChar()
        return if (parts.size > 1)
            "$first${parts[1].first().uppercaseChar()}" else "$first"
    }
    // RSSI -> rough closeness. Distance is a log-distance estimate
    // (txPower -59 dBm at 1 m, exponent 2); bodies/seats skew it a
    // lot, so it is always shown with "~" and a word, never as fact.
    fun signalLabel(dbm: Int?, nearby: Boolean): String {
        if (!nearby) return "Not in range"
        if (dbm == null) return "Nearby"
        val metres = Math.pow(10.0, (-59.0 - dbm) / 20.0)
        val dist = if (metres < 1.5) "~1 m"
            else if (metres < 10) "~${Math.round(metres)} m" else "10 m+"
        val word = when {
            dbm >= -55 -> "Very close"; dbm >= -67 -> "Close"
            dbm >= -78 -> "Nearby"; else -> "Far"
        }
        val bars = when {
            dbm >= -55 -> "●●●●"; dbm >= -67 -> "●●●○"
            dbm >= -78 -> "●●○○"; else -> "●○○○"
        }
        return "$bars $word · $dist"
    }
    fun signalBucket(dbm: Int?): Int = when {
        dbm == null -> -1; dbm >= -55 -> 3; dbm >= -67 -> 2
        dbm >= -78 -> 1; else -> 0
    }
}

// First-open onboarding: step 1 username/colour/private key, step 2
// Bluetooth permission/connect, then clean AirDrop-style Nearby
// (profile/pairing/key controls behind Settings from then on).
enum class OnboardingStep { PROFILE, BLUETOOTH, DONE }

object Onboarding {
    // onboardingDone is tri-state: null = state written before
    // onboarding existed (existing profile/identity = never nag),
    // false = started but not finished (resume at Bluetooth step),
    // true = done.
    fun step(profileChosen: Boolean, onboardingDone: Boolean?,
             hasLegacyIdentity: Boolean): OnboardingStep = when {
        onboardingDone == true -> OnboardingStep.DONE
        onboardingDone == false ->
            if (profileChosen) OnboardingStep.BLUETOOTH
            else OnboardingStep.PROFILE
        profileChosen || hasLegacyIdentity -> OnboardingStep.DONE
        else -> OnboardingStep.PROFILE
    }
}

class AppState {
    var myId: String = Identity.newPassengerId()
    var myLabel: String = "Passenger"
    // First-open profile sheet completed (name/avatar chosen).
    var profileChosen: Boolean = false
    // Two-step onboarding finished; null in pre-onboarding state.
    var onboardingDone: Boolean? = null
    var avatarColorIndex: Int = 0
    val passengers = mutableListOf<Passenger>()
    val messages = mutableListOf<ChatMessage>()
    val outbox = mutableListOf<OutboxItem>()
    // Private mode: others need my key; only verifier stored.
    var privateModeEnabled: Boolean = false
    var myPrivateSalt: String? = null
    var myPrivateVerifier: String? = null
    var myPrivateChallenge: String? = null
    var privateFailures: Int = 0
    var privateCooldownUntilMs: Long = 0
    val peerVerifiers = mutableMapOf<String, String>()
    // Conversations with unread incoming messages (blue dot).
    val unreadIds = mutableSetOf<String>()
    var hostForOthers: Boolean = true
    var lookForPassengers: Boolean = true

    fun toJson(): JSONObject {
        val o = JSONObject().put("myId", myId).put("myLabel", myLabel)
            .put("profileChosen", profileChosen)
            .put("onboardingDone", onboardingDone ?: JSONObject.NULL)
            .put("avatarColorIndex", avatarColorIndex)
            .put("privateModeEnabled", privateModeEnabled)
            .put("myPrivateSalt", myPrivateSalt ?: JSONObject.NULL)
            .put("myPrivateVerifier", myPrivateVerifier ?: JSONObject.NULL)
            .put("myPrivateChallenge", myPrivateChallenge ?: JSONObject.NULL)
            .put("privateFailures", privateFailures)
            .put("privateCooldownUntilMs", privateCooldownUntilMs)
            .put("hostForOthers", hostForOthers)
            .put("lookForPassengers", lookForPassengers)
        o.put("passengers", JSONArray().also { a -> passengers.forEach { a.put(it.toJson()) } })
        o.put("messages", JSONArray().also { a -> messages.forEach { a.put(it.toJson()) } })
        o.put("outbox", JSONArray().also { a -> outbox.forEach { a.put(it.toJson()) } })
        val keys = JSONObject()
        peerVerifiers.forEach { (k, v) -> keys.put(k, v) }
        o.put("peerVerifiers", keys)
        o.put("unreadIds", JSONArray(unreadIds.toList()))
        return o
    }
    companion object {
        fun fromJson(o: JSONObject): AppState {
            val s = AppState()
            s.myId = o.optString("myId", s.myId)
            s.myLabel = o.optString("myLabel", s.myLabel)
            s.profileChosen = o.optBoolean("profileChosen")
            s.onboardingDone =
                if (o.has("onboardingDone") && !o.isNull("onboardingDone"))
                    o.optBoolean("onboardingDone") else null
            s.avatarColorIndex = o.optInt("avatarColorIndex")
            s.privateModeEnabled = o.optBoolean("privateModeEnabled")
            s.myPrivateSalt = o.optString("myPrivateSalt").ifEmpty { null }
            s.myPrivateVerifier = o.optString("myPrivateVerifier").ifEmpty { null }
            s.myPrivateChallenge = o.optString("myPrivateChallenge").ifEmpty { null }
            s.privateFailures = o.optInt("privateFailures")
            s.privateCooldownUntilMs = o.optLong("privateCooldownUntilMs")
            s.hostForOthers = o.optBoolean("hostForOthers", true)
            s.lookForPassengers = o.optBoolean("lookForPassengers", true)
            o.optJSONArray("passengers")?.let { a ->
                for (i in 0 until a.length())
                    s.passengers.add(Passenger.fromJson(a.getJSONObject(i))) }
            o.optJSONArray("messages")?.let { a ->
                for (i in 0 until a.length())
                    s.messages.add(ChatMessage.fromJson(a.getJSONObject(i))) }
            o.optJSONArray("outbox")?.let { a ->
                for (i in 0 until a.length())
                    s.outbox.add(OutboxItem.fromJson(a.getJSONObject(i))) }
            o.optJSONObject("peerVerifiers")?.let { keys ->
                keys.keys().forEach { k -> s.peerVerifiers[k] = keys.optString(k) } }
            o.optJSONArray("unreadIds")?.let { a ->
                for (i in 0 until a.length()) s.unreadIds.add(a.optString(i)) }
            return s
        }
    }
}

object Identity {
    fun newPassengerId(): String =
        "pc-" + UUID.randomUUID().toString().replace("-", "").take(12)
    fun newMessageId(): String =
        "t-" + UUID.randomUUID().toString().replace("-", "").take(20)
}

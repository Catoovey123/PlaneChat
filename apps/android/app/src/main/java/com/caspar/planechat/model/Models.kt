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
    var privateChallenge: String? = null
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

class AppState {
    var myId: String = Identity.newPassengerId()
    var myLabel: String = "Passenger"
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
    var hostForOthers: Boolean = true
    var lookForPassengers: Boolean = true

    fun toJson(): JSONObject {
        val o = JSONObject().put("myId", myId).put("myLabel", myLabel)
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
        return o
    }
    companion object {
        fun fromJson(o: JSONObject): AppState {
            val s = AppState()
            s.myId = o.optString("myId", s.myId)
            s.myLabel = o.optString("myLabel", s.myLabel)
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

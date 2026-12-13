package com.caspar.planechat.protocol

// PlaneChatProtocol.kt — Android implementation of docs/PROTOCOL.md
// (PlaneChat Protocol v1; vectors shared/test_vectors.json). Single
// alignment point: constants + codec + envelopes. Windows mirror:
// apps/windows/Protocol/PlaneChatProtocol.cs.
// GATT service 706c616e-6563-4841-5400-000000000001, Inbox …0002
// write (central->peripheral), Outbox …0003 notify.
// Frame 12-byte header [magic 0x50][ver<<4|type][flags][reserved]
// [messageId u32][seq u16][total u16], payload, CRC-32 IEEE trailer
// big-endian ("123456789" -> 0xCBF43926). Bad magic/version/CRC:
// drop whole, no NACK. Types hello/welcome/chat/ack/nack/ping/pong/
// bye/auth/auth-result. ACK 0 accepted, 1 malformed, 2 stored at
// relay (not delivered), 3 private rejected. Start 20-byte frames,
// hello maxFrame negotiates up. Envelopes <=64KiB, text <=4000.
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.zip.CRC32

object PlaneChatProtocol {
    val SERVICE_UUID: UUID = UUID.fromString("706c616e-6563-4841-5400-000000000001")
    val INBOX_UUID: UUID = UUID.fromString("706c616e-6563-4841-5400-000000000002")
    val OUTBOX_UUID: UUID = UUID.fromString("706c616e-6563-4841-5400-000000000003")
    val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    const val MAGIC = 0x50
    const val VERSION = 1
    const val HEADER_BYTES = 12
    const val TRAILER_BYTES = 4
    const val MIN_FRAME_BYTES = 20
    const val MAX_FRAME_BYTES = 1024
    const val MAX_NEGOTIATED_FRAME = 512
    const val MAX_ENVELOPE_BYTES = 64 * 1024
    const val MAX_CHUNKS = 8192
    const val MAX_TEXT_CHARS = 4000
    const val MAX_HOPS = 4
    const val APP_TAG = "planechat-android"
    // Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md):
    // advertised local name + hello app ids. Infrastructure, not a
    // person: never listed in Nearby/conversations.
    const val RELAY_DEVICE_NAME = "PlaneChat Relay"
    val HARDWARE_RELAY_APPS = listOf(
        "planechat-esp32-relay", "planechat-pi-relay")
    fun isHardwareRelay(app: String?, peerId: String?): Boolean =
        app in HARDWARE_RELAY_APPS ||
            (peerId != null && (peerId.startsWith("esp32-relay-") ||
                peerId.startsWith("pi-relay-")))
    val CAPS = listOf("chat", "ack", "nack", "crc32", "relay", "private", "directory", "typing")

    fun clampFrameBytes(n: Int): Int =
        maxOf(MIN_FRAME_BYTES, minOf(MAX_NEGOTIATED_FRAME, n))
    fun payloadPerFrame(frameBytes: Int): Int =
        clampFrameBytes(frameBytes) - HEADER_BYTES - TRAILER_BYTES

    fun crc32(data: ByteArray, length: Int = data.size): Long {
        val crc = CRC32()
        crc.update(data, 0, length)
        return crc.value
    }

    fun encodeFrame(type: FrameType, messageId: Long, payload: ByteArray,
                    seq: Int = 0, total: Int = 1, relayed: Boolean = false): ByteArray {
        require(messageId in 1..0xFFFFFFFFL) { "messageId must be non-zero" }
        require(total in 1..MAX_CHUNKS) { "total out of range" }
        require(seq in 0 until total) { "seq out of range" }
        val len = HEADER_BYTES + payload.size + TRAILER_BYTES
        require(len <= MAX_FRAME_BYTES) { "frame too large" }
        val f = ByteArray(len)
        f[0] = MAGIC.toByte()
        f[1] = ((VERSION shl 4) or type.code).toByte()
        f[2] = if (relayed) 1 else 0
        f[3] = 0
        writeU32(f, 4, messageId); writeU16(f, 8, seq); writeU16(f, 10, total)
        payload.copyInto(f, HEADER_BYTES)
        writeU32(f, len - 4, crc32(f, len - 4))
        return f
    }

    fun decodeFrame(bytes: ByteArray): Frame {
        if (bytes.size < HEADER_BYTES + TRAILER_BYTES)
            throw IllegalArgumentException("frame too short")
        if (bytes.size > MAX_FRAME_BYTES)
            throw IllegalArgumentException("frame too large")
        if ((bytes[0].toInt() and 0xFF) != MAGIC)
            throw IllegalArgumentException("bad magic")
        val version = (bytes[1].toInt() and 0xFF) shr 4
        val typeCode = bytes[1].toInt() and 0x0F
        if (version != VERSION) throw IllegalArgumentException("bad version $version")
        if (crc32(bytes, bytes.size - 4) != readU32(bytes, bytes.size - 4))
            throw IllegalArgumentException("bad CRC")
        val type = FrameType.fromCode(typeCode)
            ?: throw IllegalArgumentException("unknown type $typeCode")
        val id = readU32(bytes, 4); val seq = readU16(bytes, 8)
        val total = readU16(bytes, 10)
        if (id == 0L) throw IllegalArgumentException("messageId must be non-zero")
        if (total !in 1..MAX_CHUNKS) throw IllegalArgumentException("total out of range")
        if (seq >= total) throw IllegalArgumentException("seq out of range")
        return Frame(type, id, seq, total, (bytes[2].toInt() and 1) != 0,
                     bytes.copyOfRange(HEADER_BYTES, bytes.size - TRAILER_BYTES))
    }

    fun splitEnvelope(type: FrameType, messageId: Long, payload: ByteArray,
                      frameBytes: Int, relayed: Boolean = false): List<ByteArray> {
        require(payload.size <= MAX_ENVELOPE_BYTES) { "envelope too large" }
        val per = payloadPerFrame(frameBytes)
        val total = maxOf(1, (payload.size + per - 1) / per)
        require(total <= MAX_CHUNKS) { "too many chunks" }
        return (0 until total).map { seq ->
            val start = seq * per
            val end = minOf(payload.size, start + per)
            encodeFrame(type, messageId,
                if (end > start) payload.copyOfRange(start, end) else ByteArray(0),
                seq, total, relayed)
        }
    }

    fun ackPayload(s: AckStatus): ByteArray = byteArrayOf(s.code.toByte())
    fun readAck(p: ByteArray): AckStatus =
        if (p.isNotEmpty()) AckStatus.fromCode(p[0].toInt() and 0xFF)
        else AckStatus.ACCEPTED
    fun nackPayload(missing: List<Int>, maxSeqs: Int): ByteArray {
        val n = minOf(missing.size, maxOf(1, maxSeqs))
        val out = ByteArray(n * 2)
        for (i in 0 until n) writeU16(out, i * 2, missing[i])
        return out
    }
    fun readNack(p: ByteArray): List<Int> {
        if (p.size % 2 != 0) return emptyList()
        return (0 until p.size / 2).map { readU16(p, it * 2) }
    }
    fun maxNackSeqsPerFrame(frameBytes: Int): Int =
        maxOf(1, payloadPerFrame(frameBytes) / 2)

    fun encodeEnvelope(o: JSONObject): ByteArray =
        o.toString().toByteArray(Charsets.UTF_8)
    fun decodeEnvelope(bytes: ByteArray): JSONObject =
        JSONObject(String(bytes, Charsets.UTF_8))

    fun cleanPeerId(v: String?): String? {
        if (v.isNullOrEmpty()) return null
        val clean = v.filter { it.isLetterOrDigit() || it == '.' || it == '_' || it == '-' }
                     .take(64)
        return if (clean.length >= 4) clean else null
    }
    private fun str(o: JSONObject, key: String, max: Int): String? {
        val s = o.optString(key, "")
        return if (s.isNotEmpty() && s.length <= max) s else null
    }

    class PrivateInfo(val required: Boolean, val salt: String?,
                      val challenge: String?)
    class DirectoryEntry(val peerId: String, val name: String,
                         val priv: PrivateInfo?)
    class HelloInfo(val peerId: String, val name: String, val app: String,
                    val maxFrame: Int, val caps: List<String>,
                    val priv: PrivateInfo?,
                    val directory: List<DirectoryEntry>)

    private fun readPrivate(o: JSONObject?): PrivateInfo? {
        if (o == null) return null
        return PrivateInfo(o.optBoolean("required", false),
                           str(o, "salt", 64), str(o, "challenge", 64))
    }
    private fun privateJson(p: PrivateInfo): JSONObject = JSONObject()
        .put("required", p.required).put("salt", p.salt)
        .put("challenge", p.challenge)

    fun readHello(env: JSONObject): HelloInfo? {
        val kind = str(env, "kind", 16)
        if (kind != "hello" && kind != "welcome") return null
        val id = cleanPeerId(str(env, "peerId", 128)) ?: return null
        val caps = mutableListOf<String>()
        env.optJSONArray("caps")?.let { arr ->
            for (i in 0 until minOf(arr.length(), 16)) {
                val s = arr.optString(i, "")
                if (s.isNotEmpty() && s.length <= 32) caps.add(s)
            }
        }
        val directory = mutableListOf<DirectoryEntry>()
        env.optJSONArray("directory")?.let { arr ->
            for (i in 0 until arr.length()) {
                val e = arr.optJSONObject(i) ?: continue
                val pid = cleanPeerId(str(e, "peerId", 128)) ?: continue
                directory.add(DirectoryEntry(pid,
                    str(e, "name", 64) ?: "Passenger",
                    readPrivate(e.optJSONObject("private"))))
            }
        }
        return HelloInfo(id, str(env, "name", 64) ?: "Passenger",
            str(env, "app", 64) ?: "",
            clampFrameBytes(env.optInt("maxFrame", MIN_FRAME_BYTES)),
            caps, readPrivate(env.optJSONObject("private")), directory)
    }

    fun makeHello(welcome: Boolean, peerId: String, name: String,
                  maxFrame: Int, priv: PrivateInfo?,
                  directory: List<DirectoryEntry> = emptyList()): JSONObject {
        val env = JSONObject()
            .put("kind", if (welcome) "welcome" else "hello")
            .put("v", VERSION).put("peerId", peerId)
            .put("name", name.take(64)).put("app", APP_TAG)
            .put("maxFrame", clampFrameBytes(maxFrame))
            .put("caps", JSONArray(CAPS))
        if (priv != null && priv.required) env.put("private", privateJson(priv))
        if (directory.isNotEmpty()) {
            val arr = JSONArray()
            for (d in directory) {
                val e = JSONObject().put("peerId", d.peerId)
                    .put("name", d.name.take(64))
                if (d.priv != null && d.priv.required)
                    e.put("private", privateJson(d.priv))
                arr.put(e)
            }
            env.put("directory", arr)
        }
        return env
    }

    class ChatInfo(val id: String, val text: String, val ts: Long?,
                   val fromId: String?, val fromName: String?,
                   val to: String?, val hops: Int, val auth: String?)
    fun readChat(env: JSONObject): ChatInfo? {
        if (str(env, "kind", 16) != "chat") return null
        val id = str(env, "id", 128) ?: return null
        val text = env.optString("text", "")
        if (text.isEmpty() || text.length > MAX_TEXT_CHARS) return null
        var fromId: String? = null; var fromName: String? = null
        env.optJSONObject("from")?.let { from ->
            fromId = cleanPeerId(str(from, "peerId", 128))
            if (fromId != null) fromName = str(from, "name", 64) ?: "Passenger"
        }
        val toRaw = str(env, "to", 128)
        val to = when { toRaw == "*" -> "*"; toRaw == null -> null
                        else -> cleanPeerId(toRaw) }
        return ChatInfo(id, text,
            if (env.has("ts")) env.optLong("ts") else null,
            fromId, fromName, to,
            minOf(maxOf(env.optInt("hops", 0), 0), 255),
            str(env, "auth", 128))
    }
    fun makeChat(id: String, text: String, ts: Long, fromId: String?,
                 fromName: String?, to: String?, hops: Int,
                 auth: String? = null): JSONObject {
        val env = JSONObject().put("kind", "chat").put("v", VERSION)
            .put("id", id).put("text", text).put("ts", ts)
        cleanPeerId(fromId)?.let { from ->
            env.put("from", JSONObject().put("peerId", from)
                .put("name", (fromName ?: "Passenger").take(64)))
        }
        if (to == "*") env.put("to", "*")
        else cleanPeerId(to)?.let { env.put("to", it) }
        if (hops > 0) env.put("hops", minOf(hops, 255))
        if (!auth.isNullOrEmpty()) env.put("auth", auth)
        return env
    }

    fun makeAuth(forPeerId: String, fromPeerId: String, proof: String): JSONObject =
        JSONObject().put("kind", "auth").put("v", VERSION)
            .put("for", forPeerId).put("from", fromPeerId).put("proof", proof)
    // Typing indicator (frame 11, no ACK, never stored). Proof uses
    // chatId "typing:<30s window>" so a captured proof goes stale.
    fun typingProofChatId(ts: Long): String = "typing:${ts / 30_000}"
    class TypingInfo(val ts: Long, val fromId: String?,
                     val to: String?, val typing: Boolean,
                     val auth: String?)
    fun readTyping(env: JSONObject): TypingInfo? {
        if (str(env, "kind", 16) != "typing") return null
        var fromId: String? = null
        env.optJSONObject("from")?.let { from ->
            fromId = cleanPeerId(str(from, "peerId", 128))
        }
        return TypingInfo(env.optLong("ts"), fromId,
            cleanPeerId(str(env, "to", 128)),
            env.optBoolean("typing"), str(env, "auth", 128))
    }
    fun makeTyping(ts: Long, fromId: String, fromName: String,
                   to: String, typing: Boolean,
                   auth: String? = null): JSONObject {
        val env = JSONObject().put("kind", "typing").put("v", VERSION)
            .put("ts", ts).put("typing", typing)
            .put("from", JSONObject().put("peerId", fromId)
                .put("name", fromName.take(64)))
        cleanPeerId(to)?.let { env.put("to", it) }
        if (!auth.isNullOrEmpty()) env.put("auth", auth)
        return env
    }

    fun makeAuthResult(ok: Boolean, reason: String?,
                       retryAfterMs: Long?): JSONObject =
        JSONObject().put("kind", "auth-result").put("v", VERSION)
            .put("ok", ok)
            .put("reason", reason ?: JSONObject.NULL)
            .put("retryAfterMs", retryAfterMs ?: JSONObject.NULL)

    private fun writeU16(b: ByteArray, o: Int, v: Int) {
        b[o] = (v shr 8).toByte(); b[o + 1] = v.toByte()
    }
    private fun writeU32(b: ByteArray, o: Int, v: Long) {
        b[o] = (v shr 24).toByte(); b[o + 1] = (v shr 16).toByte()
        b[o + 2] = (v shr 8).toByte(); b[o + 3] = v.toByte()
    }
    private fun readU16(b: ByteArray, o: Int): Int =
        ((b[o].toInt() and 0xFF) shl 8) or (b[o + 1].toInt() and 0xFF)
    private fun readU32(b: ByteArray, o: Int): Long =
        ((b[o].toLong() and 0xFF) shl 24) or ((b[o + 1].toLong() and 0xFF) shl 16) or
        ((b[o + 2].toLong() and 0xFF) shl 8) or (b[o + 3].toLong() and 0xFF)
}

enum class FrameType(val code: Int) {
    HELLO(1), WELCOME(2), CHAT(3), ACK(4), NACK(5),
    PING(6), PONG(7), BYE(8), AUTH(9), AUTH_RESULT(10), TYPING(11);
    companion object {
        fun fromCode(c: Int): FrameType? = values().firstOrNull { it.code == c }
    }
}
enum class AckStatus(val code: Int) {
    ACCEPTED(0), MALFORMED(1), STORED_AT_RELAY(2), PRIVATE_REJECTED(3);
    companion object {
        fun fromCode(c: Int): AckStatus =
            values().firstOrNull { it.code == c } ?: ACCEPTED
    }
}

class Frame(val type: FrameType, val messageId: Long, val seq: Int,
            val total: Int, val relayed: Boolean, val payload: ByteArray)

enum class AssemblyStatus { WAITING, COMPLETE, DUPLICATE, DROPPED }
class AssemblyResult(
    val status: AssemblyStatus, val messageId: Long, val type: FrameType,
    val payload: ByteArray? = null, val missing: List<Int> = emptyList(),
    val sawLastChunk: Boolean = false
)

class PacketAssembler {
    private class Partial(val type: FrameType, val total: Int) {
        val chunks = mutableMapOf<Int, ByteArray>()
        var bytes = 0; var at = System.currentTimeMillis()
    }
    private val partials = mutableMapOf<Long, Partial>()
    private val doneOrder = ArrayDeque<Long>()
    private val done = mutableSetOf<Long>()

    @Synchronized
    fun push(frame: Frame): AssemblyResult {
        prune()
        val id = frame.messageId
        if (id in done)
            return AssemblyResult(AssemblyStatus.DUPLICATE, id, frame.type)
        var p = partials[id]
        if (p == null) {
            while (partials.size >= 32) {
                val oldest = partials.minByOrNull { it.value.at }?.key ?: break
                partials.remove(oldest)
            }
            p = Partial(frame.type, frame.total)
            partials[id] = p
        }
        if (p.type != frame.type || p.total != frame.total) {
            partials.remove(id)
            return AssemblyResult(AssemblyStatus.DROPPED, id, frame.type)
        }
        val existing = p.chunks[frame.seq]
        if (existing != null) {
            if (!existing.contentEquals(frame.payload)) {
                partials.remove(id)
                return AssemblyResult(AssemblyStatus.DROPPED, id, frame.type)
            }
        } else {
            p.bytes += frame.payload.size
            if (p.bytes > PlaneChatProtocol.MAX_ENVELOPE_BYTES) {
                partials.remove(id)
                return AssemblyResult(AssemblyStatus.DROPPED, id, frame.type)
            }
            p.chunks[frame.seq] = frame.payload
            p.at = System.currentTimeMillis()
        }
        if (p.chunks.size < p.total) {
            val missing = (0 until p.total).filter { it !in p.chunks }
            return AssemblyResult(AssemblyStatus.WAITING, id, frame.type,
                missing = missing, sawLastChunk = frame.seq == p.total - 1)
        }
        val all = ByteArray(p.bytes); var off = 0
        for (i in 0 until p.total) {
            p.chunks[i]!!.copyInto(all, off); off += p.chunks[i]!!.size
        }
        partials.remove(id)
        done.add(id); doneOrder.addLast(id)
        while (doneOrder.size > 256) done.remove(doneOrder.removeFirst())
        return AssemblyResult(AssemblyStatus.COMPLETE, id, frame.type, payload = all)
    }
    private fun prune() {
        val cutoff = System.currentTimeMillis() - 30_000
        partials.entries.removeAll { it.value.at < cutoff }
    }
}

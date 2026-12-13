package com.caspar.planechat.protocol

// MeshRouter.kt — PlaneChat routing per docs/PROTOCOL.md (Android).
// Hello/welcome + directory, chat dedupe, hops<=4 relay preserving
// id+auth, store-and-forward 100/peer 1h, ACK 0/1/2/3, stop-and-wait
// 4s/3 retries, NACK. Private verified via PrivateKeyGate; known-
// private dst without auth -> early ACK 3. sendText blocks: call off
// UI thread. Never logs bodies.
import com.caspar.planechat.PrivateKeyGate
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

class IncomingText(val fromId: String, val fromLabel: String,
                   val body: String, val mid: String, val ts: Long?)

class MeshRouter(val myId: String, var myLabel: String,
                 private val gate: PrivateKeyGate) {
    companion object {
        const val STORED_CAP = 100
        const val STORED_TTL_MS = 60 * 60 * 1000L
        const val ACK_TIMEOUT_MS = 4_000L
        const val MAX_RETRIES = 3
    }
    private class Link(val linkId: String, var ourMaxFrame: Int) {
        var peerId: String? = null
        var label: String? = null
        var app: String? = null
        val isHardwareRelay: Boolean
            get() = PlaneChatProtocol.isHardwareRelay(app, peerId)
        var peerMaxFrame: Int = PlaneChatProtocol.MIN_FRAME_BYTES
        var priv: PlaneChatProtocol.PrivateInfo? = null
        var signalDbm: Int? = null // BLE RSSI, guest links only
        val assembler = PacketAssembler()
        val sendLock = Object()
        val waiting = mutableMapOf<Long, AckWait>()
        val inFlight = mutableMapOf<Long, List<ByteArray>>()
    }
    private class AckWait {
        val latch = CountDownLatch(1)
        @Volatile var status: AckStatus = AckStatus.ACCEPTED
    }
    private class Stored(val envelope: JSONObject, val at: Long)

    private val lock = Object()
    private val links = mutableMapOf<String, Link>()
    private val stored = mutableMapOf<String, MutableList<Stored>>()
    private val seen = mutableSetOf<String>()
    private val seenOrder = ArrayDeque<String>()
    private val nextMessageId = AtomicLong(1)
    private val worker = Executors.newCachedThreadPool()

    var sendPacket: ((String, ByteArray) -> Unit)? = null
    var onPassengerNearby: ((id: String, label: String,
                             priv: PlaneChatProtocol.PrivateInfo?) -> Unit)? = null
    var onDirectorySeen: ((List<PlaneChatProtocol.DirectoryEntry>) -> Unit)? = null
    var onPassengerLeft: ((String) -> Unit)? = null
    // peerId, dBm — fired when scan RSSI maps to an identified peer.
    var onPassengerSignal: ((String, Int) -> Unit)? = null

    /** BLE layer reports advertisement RSSI per link; before hello the
     *  peer is unknown, so it is held on the link and surfaced then. */
    fun noteLinkSignal(linkId: String, dbm: Int) {
        val peerId = synchronized(lock) {
            links[linkId]?.also { it.signalDbm = dbm }?.peerId
        }
        if (peerId != null) onPassengerSignal?.invoke(peerId, dbm)
    }
    var onTextReceived: ((IncomingText) -> Unit)? = null
    var onTyping: ((fromId: String, typing: Boolean) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null
    // Hardware relay status for Settings: (relay peerId or null,
    // people in its directory). Relay is never a passenger.
    var onRelayStatus: ((relayPeerId: String?, people: Int) -> Unit)? = null

    fun isNearby(peerId: String): Boolean = synchronized(lock) {
        links.values.any { it.peerId == peerId }
    }
    val storedCount: Int get() = synchronized(lock) { stored.values.sumOf { it.size } }

    fun reHelloAll() {
        val snapshot = synchronized(lock) { links.values.toList() }
        for (link in snapshot) worker.execute {
            sendEnvelope(link.linkId, FrameType.HELLO,
                         helloEnvelope(false, link), false)
        }
    }
    private fun helloEnvelope(welcome: Boolean, forLink: Link?): JSONObject {
        val directory = synchronized(lock) {
            links.values
                .filter { it.peerId != null && it.linkId != forLink?.linkId &&
                    !it.isHardwareRelay }
                .map { PlaneChatProtocol.DirectoryEntry(
                    it.peerId!!, it.label ?: "Passenger", it.priv) }
        }
        return PlaneChatProtocol.makeHello(welcome, myId, myLabel,
            forLink?.ourMaxFrame ?: PlaneChatProtocol.MIN_FRAME_BYTES,
            gate.myPrivateInfo, directory)
    }

    fun linkUp(linkId: String, ourMaxFrame: Int) {
        val link = Link(linkId, PlaneChatProtocol.clampFrameBytes(ourMaxFrame))
        synchronized(lock) { links[linkId] = link }
        worker.execute {
            sendEnvelope(linkId, FrameType.HELLO, helloEnvelope(false, link), false)
        }
    }
    fun linkMtuChanged(linkId: String, ourMaxFrame: Int) {
        val link = synchronized(lock) {
            links[linkId]?.also {
                it.ourMaxFrame = PlaneChatProtocol.clampFrameBytes(ourMaxFrame)
            }
        } ?: return
        worker.execute {
            sendEnvelope(linkId, FrameType.HELLO, helloEnvelope(false, link), false)
        }
    }
    fun linkDown(linkId: String) {
        var peerId: String? = null
        var wasRelay = false
        synchronized(lock) {
            links.remove(linkId)?.let { link ->
                peerId = link.peerId
                wasRelay = link.isHardwareRelay
                link.waiting.values.forEach { it.latch.countDown() }
            }
        }
        if (wasRelay) onRelayStatus?.invoke(null, 0)
        val gone = peerId
        if (gone != null && !wasRelay && !isNearby(gone))
            onPassengerLeft?.invoke(gone)
    }

    fun onPacket(linkId: String, raw: ByteArray) {
        val frame = try { PlaneChatProtocol.decodePacket(raw) }
                    catch (e: IllegalArgumentException) { return }
        val link = synchronized(lock) { links[linkId] } ?: return
        when (frame.type) {
            FrameType.ACK -> {
                synchronized(lock) { link.waiting[frame.messageId] }?.let {
                    it.status = PlaneChatProtocol.readAck(frame.payload)
                    it.latch.countDown()
                }
                return
            }
            FrameType.NACK -> {
                worker.execute { resendChunks(link, frame) }; return
            }
            FrameType.PING -> {
                sendRaw(linkId, PlaneChatProtocol.encodeFrame(
                    FrameType.PONG, nextId(), ByteArray(0))); return
            }
            FrameType.PONG -> return
            FrameType.BYE -> { linkDown(linkId); return }
            else -> {}
        }
        val result = link.assembler.push(frame)
        when (result.status) {
            AssemblyStatus.DUPLICATE -> {
                if (frame.type == FrameType.CHAT)
                    sendAck(linkId, frame.messageId, AckStatus.ACCEPTED)
                return
            }
            AssemblyStatus.WAITING -> {
                if (result.sawLastChunk && result.missing.isNotEmpty())
                    worker.execute { sendNack(link, frame.messageId, result.missing) }
                return
            }
            AssemblyStatus.DROPPED -> return
            AssemblyStatus.COMPLETE -> {}
        }
        val env = try { PlaneChatProtocol.decodeEnvelope(result.payload!!) }
                  catch (e: Exception) {
                      if (frame.type == FrameType.CHAT)
                          sendAck(linkId, frame.messageId, AckStatus.MALFORMED)
                      return
                  }
        when (frame.type) {
            FrameType.HELLO -> handleHello(link, env, replyWelcome = true)
            FrameType.WELCOME -> handleHello(link, env, replyWelcome = false)
            FrameType.CHAT -> worker.execute { handleChat(link, frame.messageId, env) }
            FrameType.AUTH -> worker.execute { handleAuth(link, env) }
            FrameType.AUTH_RESULT -> onLog?.invoke("auth-result received")
            FrameType.TYPING -> handleTyping(env)
            else -> {}
        }
    }

    private fun handleHello(link: Link, env: JSONObject, replyWelcome: Boolean) {
        val info = PlaneChatProtocol.readHello(env) ?: return
        synchronized(lock) {
            link.peerId = info.peerId; link.label = info.name
            link.app = info.app
            link.peerMaxFrame = info.maxFrame; link.priv = info.priv
        }
        val people = info.directory.filter {
            it.peerId != myId &&
                !PlaneChatProtocol.isHardwareRelay(null, it.peerId)
        }
        if (link.isHardwareRelay) {
            // Infrastructure, not a person: status + directory only.
            onLog?.invoke("relay: ${info.name} (${info.peerId}), " +
                "${people.size} people via relay")
            onRelayStatus?.invoke(info.peerId, people.size)
        } else {
            onLog?.invoke("nearby: ${info.name} (${info.peerId})")
            onPassengerNearby?.invoke(info.peerId, info.name, info.priv)
            link.signalDbm?.let { onPassengerSignal?.invoke(info.peerId, it) }
        }
        if (people.isNotEmpty()) onDirectorySeen?.invoke(people)
        if (replyWelcome) worker.execute {
            sendEnvelope(link.linkId, FrameType.WELCOME,
                         helloEnvelope(true, link), false)
        }
        worker.execute { flushStored(info.peerId) }
    }

    private fun handleAuth(fromLink: Link, env: JSONObject) {
        val forId = env.optString("for", "")
        val fromId = env.optString("from", "")
        val proof = env.optString("proof", "")
        // Broadcast spill from a hardware relay (BlueZ notify):
        // auth for someone else is theirs to verify; do not forward.
        if (fromLink.isHardwareRelay && forId != myId) return
        if (forId != myId || fromId.isEmpty()) {
            linkIdFor(forId)?.let { target ->
                sendEnvelope(target, FrameType.AUTH, env, false)
            }
            return
        }
        val retry = LongArray(1)
        val outcome = gate.verifyIncoming(fromId, null, proof, retry)
        val ok = outcome == PrivateKeyGate.VerifyOutcome.OK
        val reason = when {
            ok -> null
            outcome == PrivateKeyGate.VerifyOutcome.COOLDOWN -> "cooldown"
            else -> "bad-proof"
        }
        sendEnvelope(fromLink.linkId, FrameType.AUTH_RESULT,
            PlaneChatProtocol.makeAuthResult(ok, reason,
                if (retry[0] > 0) retry[0] else null), false)
    }

    private fun handleChat(fromLink: Link, frameId: Long, env: JSONObject) {
        val chat = PlaneChatProtocol.readChat(env)
        if (chat == null) {
            sendAck(fromLink.linkId, frameId, AckStatus.MALFORMED); return
        }
        val srcId = chat.fromId ?: fromLink.peerId ?: "unknown"
        // Chat from the relay itself, or broadcast spill addressed
        // to someone else on a hardware-relay link: drop without
        // ACKing or re-relaying (the relay already routed it).
        if (PlaneChatProtocol.isHardwareRelay(null, srcId)) return
        if (fromLink.isHardwareRelay && chat.to != null &&
            chat.to != myId && chat.to != "*") return
        val key = srcId + "\n" + chat.id
        synchronized(lock) {
            if (key in seen) {
                sendAck(fromLink.linkId, frameId, AckStatus.ACCEPTED); return
            }
            seen.add(key); seenOrder.addLast(key)
            while (seenOrder.size > 1024) seen.remove(seenOrder.removeFirst())
        }
        if (chat.to == null || chat.to == myId) {
            if (gate.enabled) {
                val outcome = gate.verifyIncoming(srcId, chat.id, chat.auth)
                if (outcome != PrivateKeyGate.VerifyOutcome.OK) {
                    sendAck(fromLink.linkId, frameId, AckStatus.PRIVATE_REJECTED)
                    return
                }
            }
            onTextReceived?.invoke(IncomingText(srcId,
                chat.fromName ?: fromLink.label ?: "Passenger",
                chat.text, chat.id, chat.ts))
            sendAck(fromLink.linkId, frameId, AckStatus.ACCEPTED)
            return
        }
        if (chat.hops + 1 > PlaneChatProtocol.MAX_HOPS) {
            sendAck(fromLink.linkId, frameId, AckStatus.MALFORMED); return
        }
        val relayed = PlaneChatProtocol.makeChat(chat.id, chat.text,
            chat.ts ?: System.currentTimeMillis(), srcId, chat.fromName,
            chat.to, chat.hops + 1, chat.auth)
        if (chat.to == "*") {
            otherLinkIds(fromLink.linkId).forEach { id ->
                worker.execute {
                    sendEnvelope(id, FrameType.CHAT, relayed, true, relayed = true)
                }
            }
            sendAck(fromLink.linkId, frameId, AckStatus.ACCEPTED)
            return
        }
        if (chat.auth.isNullOrEmpty() && isKnownPrivate(chat.to)) {
            sendAck(fromLink.linkId, frameId, AckStatus.PRIVATE_REJECTED)
            return
        }
        val target = linkIdFor(chat.to)
        if (target != null) {
            val status = sendEnvelope(target, FrameType.CHAT, relayed,
                                      true, relayed = true)
            sendAck(fromLink.linkId, frameId, status)
            return
        }
        store(chat.to, relayed)
        sendAck(fromLink.linkId, frameId, AckStatus.STORED_AT_RELAY)
    }

    private fun isKnownPrivate(peerId: String): Boolean = synchronized(lock) {
        links.values.any {
            it.peerId == peerId && it.priv?.required == true
        }
    }

    private fun handleTyping(env: JSONObject) {
        val info = PlaneChatProtocol.readTyping(env) ?: return
        val fromId = info.fromId ?: return
        if (info.to != myId || fromId == myId) return
        val age = System.currentTimeMillis() - info.ts
        if (age < -30_000 || age >= 60_000) return
        if (gate.enabled) {
            val ok = listOf(info.ts, info.ts - 30_000).any {
                gate.verifyProofNoPenalty(fromId,
                    PlaneChatProtocol.typingProofChatId(it), info.auth)
            }
            if (!ok) return
        }
        onTyping?.invoke(fromId, info.typing)
    }

    /** Fire-and-forget typing signal; never queued or relayed. */
    fun sendTyping(toId: String, typing: Boolean, authProof: String?) {
        val target = linkIdFor(toId) ?: return
        val env = PlaneChatProtocol.makeTyping(
            System.currentTimeMillis(), myId, myLabel, toId, typing,
            authProof)
        worker.execute {
            sendEnvelope(target, FrameType.TYPING, env, false)
        }
    }

    fun sendText(toId: String, body: String, mid: String,
                 authProof: String?): AckStatus? {
        val env = PlaneChatProtocol.makeChat(mid, body,
            System.currentTimeMillis(), myId, myLabel, toId, 0, authProof)
        linkIdFor(toId)?.let { return sendEnvelope(it, FrameType.CHAT, env, true) }
        anyLinkId()?.let { return sendEnvelope(it, FrameType.CHAT, env, true) }
        return null
    }

    private fun flushStored(peerId: String) {
        val pending: List<Stored>
        synchronized(lock) {
            pruneStoredLocked()
            pending = stored.remove(peerId) ?: return
            if (pending.isEmpty()) return
        }
        val linkId = linkIdFor(peerId)
        if (linkId == null) { pending.forEach { store(peerId, it.envelope) }; return }
        for (s in pending) {
            val status = sendEnvelope(linkId, FrameType.CHAT, s.envelope,
                                      true, relayed = true)
            if (status == AckStatus.MALFORMED) store(peerId, s.envelope)
        }
    }
    private fun store(peerId: String, envelope: JSONObject) {
        synchronized(lock) {
            pruneStoredLocked()
            val list = stored.getOrPut(peerId) { mutableListOf() }
            list.add(Stored(envelope, System.currentTimeMillis()))
            while (list.size > STORED_CAP) list.removeAt(0)
        }
    }
    private fun pruneStoredLocked() {
        val cutoff = System.currentTimeMillis() - STORED_TTL_MS
        stored.values.forEach { list -> list.removeAll { it.at < cutoff } }
    }

    private fun sendEnvelope(linkId: String, type: FrameType, env: JSONObject,
                             waitAck: Boolean,
                             relayed: Boolean = false): AckStatus {
        val link = synchronized(lock) { links[linkId] }
            ?: return AckStatus.MALFORMED
        val frameBytes = minOf(link.peerMaxFrame, link.ourMaxFrame)
        val messageId = nextId()
        val frames = PlaneChatProtocol.splitEnvelope(type, messageId,
            PlaneChatProtocol.encodeEnvelope(env), frameBytes, relayed)
        synchronized(link.sendLock) {
            if (!waitAck) {
                frames.forEach { sendRaw(linkId, it) }
                return AckStatus.ACCEPTED
            }
            val wait = AckWait()
            synchronized(lock) {
                link.waiting[messageId] = wait
                link.inFlight[messageId] = frames
            }
            try {
                for (attempt in 0..MAX_RETRIES) {
                    frames.forEach { sendRaw(linkId, it) }
                    if (wait.latch.await(ACK_TIMEOUT_MS, TimeUnit.MILLISECONDS))
                        return wait.status
                }
                return AckStatus.STORED_AT_RELAY // unconfirmed
            } catch (e: InterruptedException) {
                Thread.currentThread().interrupt()
                return AckStatus.STORED_AT_RELAY
            } finally {
                synchronized(lock) {
                    link.waiting.remove(messageId)
                    link.inFlight.remove(messageId)
                }
            }
        }
    }

    private fun resendChunks(link: Link, nack: Frame) {
        val frames = synchronized(lock) { link.inFlight[nack.messageId] } ?: return
        for (seq in PlaneChatProtocol.readNack(nack.payload))
            if (seq in frames.indices) sendRaw(link.linkId, frames[seq])
    }
    private fun sendNack(link: Link, messageId: Long, missing: List<Int>) {
        val per = PlaneChatProtocol.maxNackSeqsPerFrame(
            minOf(link.peerMaxFrame, link.ourMaxFrame))
        var i = 0
        while (i < missing.size) {
            val batch = missing.subList(i, minOf(missing.size, i + per))
            sendRaw(link.linkId, PlaneChatProtocol.encodeFrame(
                FrameType.NACK, messageId,
                PlaneChatProtocol.nackPayload(batch, per)))
            i += per
        }
    }
    private fun sendAck(linkId: String, id: Long, s: AckStatus) =
        sendRaw(linkId, PlaneChatProtocol.encodeFrame(
            FrameType.ACK, id, PlaneChatProtocol.ackPayload(s)))
    private fun sendRaw(linkId: String, frame: ByteArray) {
        try { sendPacket?.invoke(linkId, frame) }
        catch (e: Exception) { onLog?.invoke("send failed: ${e.javaClass.simpleName}") }
    }
    private fun linkIdFor(peerId: String): String? = synchronized(lock) {
        links.values.firstOrNull { it.peerId == peerId }?.linkId
    }
    private fun anyLinkId(): String? = synchronized(lock) {
        // Via hardware relay first (it routes/stores), else any
        // identified link (native relay phone).
        (links.values.firstOrNull { it.isHardwareRelay }
            ?: links.values.firstOrNull { it.peerId != null })?.linkId
    }
    private fun otherLinkIds(exclude: String): List<String> = synchronized(lock) {
        links.values.filter { it.linkId != exclude && it.peerId != null }
            .map { it.linkId }
    }
    private fun nextId(): Long {
        var id = nextMessageId.incrementAndGet()
        if (id == 0L) id = nextMessageId.incrementAndGet()
        return id and 0xFFFFFFFFL
    }
}

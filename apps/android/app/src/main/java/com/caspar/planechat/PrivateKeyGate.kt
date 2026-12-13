package com.caspar.planechat

// PrivateKeyGate.kt — PlaneChat private mode per docs/PROTOCOL.md.
// Others need my 5-digit key to message me; they prove it without
// sending it: verifier=PBKDF2-HMAC-SHA256(key,salt,60000,32) hex,
// proof=SHA256("planechat-private-v1:"+verifier+":"+challenge+":"+
// context) hex. Contexts "<target>:<sender>" (auth) and
// "<target>:<sender>:<chatId>" (chat.auth). Only verifier stored.
// Peer keys I was given are cached as verifiers in encrypted state.
// 5 failures -> 60s cooldown (even correct proofs rejected).
// Rotation: new key+salt+challenge, re-hello. Share code:
// PLANECHAT1:<peerId>:<5 digits>. Honest limit: 100k combos,
// offline brute-force possible; convenience gate, not strong crypto.
import com.caspar.planechat.model.AppState
import com.caspar.planechat.model.Passenger
import com.caspar.planechat.protocol.PlaneChatProtocol
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

class PrivateKeyGate(private val state: AppState) {
    companion object {
        const val ITERATIONS = 60_000
        const val FAILURES_BEFORE_COOLDOWN = 5
        const val COOLDOWN_SECONDS = 60
        private val KEY_REGEX = Regex("^[0-9]{5}$")
        fun isKeyFormat(key: String?): Boolean =
            key != null && KEY_REGEX.matches(key)
        fun generateKey(): String =
            SecureRandom().nextInt(100_000).toString().padStart(5, '0')

        fun verifierHex(key: String, saltHex: String): String {
            val salt = hexToBytes(saltHex)
            val spec = PBEKeySpec(key.toCharArray(), salt, ITERATIONS, 256)
            val hash = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec).encoded
            return bytesToHex(hash)
        }
        fun proofHex(verifierHex: String, challenge: String,
                     context: String): String {
            val material = "planechat-private-v1:$verifierHex:$challenge:$context"
            return bytesToHex(MessageDigest.getInstance("SHA-256")
                .digest(material.toByteArray(Charsets.UTF_8)))
        }
        fun bytesToHex(b: ByteArray): String =
            b.joinToString("") { "%02x".format(it) }
        fun hexToBytes(h: String): ByteArray =
            ByteArray(h.length / 2) {
                h.substring(it * 2, it * 2 + 2).toInt(16).toByte()
            }
        fun tryParseShareCode(text: String): Pair<String, String>? {
            val parts = text.trim().split(":")
            if (parts.size != 3 || parts[0] != "PLANECHAT1") return null
            val peerId = PlaneChatProtocol.cleanPeerId(parts[1]) ?: return null
            if (!isKeyFormat(parts[2])) return null
            return peerId to parts[2]
        }
    }

    init {
        if (state.privateModeEnabled && state.myPrivateVerifier != null)
            state.myPrivateChallenge = randomHex16()
    }

    val enabled: Boolean
        get() = state.privateModeEnabled && state.myPrivateVerifier != null

    val myPrivateInfo: PlaneChatProtocol.PrivateInfo?
        get() = if (enabled) PlaneChatProtocol.PrivateInfo(
            true, state.myPrivateSalt, state.myPrivateChallenge) else null

    fun shareCode(key: String): String = "PLANECHAT1:${state.myId}:$key"

    fun setMyKey(key: String): Boolean {
        if (!isKeyFormat(key)) return false
        state.myPrivateSalt = randomHex16()
        state.myPrivateVerifier = verifierHex(key, state.myPrivateSalt!!)
        state.myPrivateChallenge = randomHex16()
        state.privateFailures = 0
        state.privateCooldownUntilMs = 0
        state.privateModeEnabled = true
        return true
    }
    fun disable() {
        state.privateModeEnabled = false
        state.myPrivateVerifier = null
        state.myPrivateSalt = null
        state.myPrivateChallenge = null
    }

    fun rememberPeerKey(peer: Passenger, key: String): Boolean {
        if (!isKeyFormat(key) || peer.privateSalt.isNullOrEmpty()) return false
        state.peerVerifiers[peer.id] = verifierHex(key, peer.privateSalt!!)
        return true
    }
    fun hasPeerVerifier(peerId: String): Boolean =
        state.peerVerifiers.containsKey(peerId)
    fun forgetPeerVerifier(peerId: String) { state.peerVerifiers.remove(peerId) }

    fun proofForChat(peer: Passenger, chatId: String): String? {
        val verifier = state.peerVerifiers[peer.id] ?: return null
        val challenge = peer.privateChallenge ?: return null
        return proofHex(verifier, challenge, "${peer.id}:${state.myId}:$chatId")
    }
    fun proofForAuth(peer: Passenger): String? {
        val verifier = state.peerVerifiers[peer.id] ?: return null
        val challenge = peer.privateChallenge ?: return null
        return proofHex(verifier, challenge, "${peer.id}:${state.myId}")
    }

    /** Proof check with no rate-limit penalty (typing indicators:
     *  unauthenticated noise must not lock out real messages). */
    fun verifyProofNoPenalty(senderId: String, chatId: String,
                             proof: String?): Boolean {
        if (!enabled) return true
        val verifier = state.myPrivateVerifier ?: return false
        val challenge = state.myPrivateChallenge ?: return false
        val expected = proofHex(verifier, challenge,
            "${state.myId}:$senderId:$chatId")
        return proof != null && try {
            MessageDigest.isEqual(hexToBytes(expected), hexToBytes(proof))
        } catch (e: Exception) { false }
    }

    enum class VerifyOutcome { OK, REJECTED, COOLDOWN }

    fun verifyIncoming(senderId: String, chatId: String?, proof: String?,
                       retryAfterMs: LongArray = LongArray(1)): VerifyOutcome {
        retryAfterMs[0] = 0
        if (!enabled) return VerifyOutcome.OK
        val now = System.currentTimeMillis()
        if (state.privateCooldownUntilMs > now) {
            retryAfterMs[0] = state.privateCooldownUntilMs - now
            return VerifyOutcome.COOLDOWN
        }
        val context = if (chatId == null) "${state.myId}:$senderId"
                      else "${state.myId}:$senderId:$chatId"
        val expected = proofHex(state.myPrivateVerifier!!,
                                state.myPrivateChallenge!!, context)
        val ok = proof != null && try {
            MessageDigest.isEqual(hexToBytes(expected), hexToBytes(proof))
        } catch (e: Exception) { false }
        if (ok) {
            state.privateFailures = 0
            return VerifyOutcome.OK
        }
        state.privateFailures++
        if (state.privateFailures >= FAILURES_BEFORE_COOLDOWN) {
            state.privateCooldownUntilMs = now + COOLDOWN_SECONDS * 1000L
            state.privateFailures = 0
            retryAfterMs[0] = COOLDOWN_SECONDS * 1000L
            return VerifyOutcome.COOLDOWN
        }
        return VerifyOutcome.REJECTED
    }

    private fun randomHex16(): String =
        bytesToHex(ByteArray(16).also { SecureRandom().nextBytes(it) })
}

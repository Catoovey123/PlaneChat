package com.caspar.planechat

import com.caspar.planechat.media.MediaHandoff
import com.caspar.planechat.model.AppState
import com.caspar.planechat.model.Onboarding
import com.caspar.planechat.model.OnboardingStep
import com.caspar.planechat.protocol.AssemblyStatus
import com.caspar.planechat.protocol.FrameType
import com.caspar.planechat.protocol.PacketAssembler
import com.caspar.planechat.protocol.PlaneChatProtocol
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

// Vectors from shared/test_vectors.json (docs/PROTOCOL.md contract),
// same bytes as Windows PlaneChat.exe --selftest.
class PlaneChatProtocolTest {
    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }
    private fun unhex(h: String) = ByteArray(h.length / 2) {
        h.substring(it * 2, it * 2 + 2).toInt(16).toByte()
    }

    @Test fun crc32() {
        assertEquals(0L, PlaneChatProtocol.crc32(ByteArray(0)))
        assertEquals(3421780262L,
            PlaneChatProtocol.crc32("123456789".toByteArray()))
        assertEquals(3105469410L,
            PlaneChatProtocol.crc32("PlaneChat".toByteArray()))
    }

    @Test fun frameVectors() {
        assertEquals("501300000000002a0000000168690c384cf8",
            hex(PlaneChatProtocol.encodeFrame(
                FrameType.CHAT, 42, "hi".toByteArray())))
        assertEquals("501400000000002a0000000100b6ccb061",
            hex(PlaneChatProtocol.encodeFrame(
                FrameType.ACK, 42, byteArrayOf(0))))
        assertEquals("50130000000003e8000200059d64e0f8",
            hex(PlaneChatProtocol.encodeFrame(
                FrameType.CHAT, 1000, ByteArray(0), seq = 2, total = 5)))
        assertEquals(
            "5011000000000007000000017b226b696e64223a2268656c6c6f227daac140a9",
            hex(PlaneChatProtocol.encodeFrame(FrameType.HELLO, 7,
                "{\"kind\":\"hello\"}".toByteArray())))
        assertEquals(
            "5019000000000063000000017b226b696e64223a2261757468227d9beedc06",
            hex(PlaneChatProtocol.encodeFrame(FrameType.AUTH, 99,
                "{\"kind\":\"auth\"}".toByteArray())))
    }

    @Test fun decodeAndReject() {
        val p = PlaneChatProtocol.decodeFrame(
            unhex("501300000000002a0000000168690c384cf8"))
        assertEquals(FrameType.CHAT, p.type)
        assertEquals(42L, p.messageId)
        assertEquals("hi", String(p.payload))
        try {
            PlaneChatProtocol.decodeFrame(
                unhex("501300000000002a00000001686900000000"))
            fail("bad CRC should reject")
        } catch (e: IllegalArgumentException) { /* expected */ }
    }

    @Test fun splitAssembleDuplicate() {
        val payload = ByteArray(200) { 'x'.code.toByte() }
        val frames = PlaneChatProtocol.splitEnvelope(
            FrameType.CHAT, 99, payload, 20)
        val assembler = PacketAssembler()
        var last: com.caspar.planechat.protocol.AssemblyResult? = null
        for (raw in frames)
            last = assembler.push(PlaneChatProtocol.decodeFrame(raw))
        assertEquals(AssemblyStatus.COMPLETE, last!!.status)
        assertEquals(200, last.payload!!.size)
        assertEquals(AssemblyStatus.DUPLICATE,
            assembler.push(PlaneChatProtocol.decodeFrame(frames[0])).status)
        assertTrue(frames.all { it.size <= 20 })
        assertEquals(2, PlaneChatProtocol.maxNackSeqsPerFrame(20))
    }

    @Test fun privateVector() {
        val verifier = PrivateKeyGate.verifierHex(
            "12345", "00112233445566778899aabbccddeeff")
        assertEquals(
            "457378f7901e786a79a3400134607256015cb6e23dbc721ef6296df91467f64d",
            verifier)
        assertEquals(
            "2232781180178d72df416fa87c7454cb21dd76af45f635634b9f10d43684a3ef",
            PrivateKeyGate.proofHex(verifier,
                "ffeeddccbbaa99887766554433221100",
                "companion-pi-1:phone-8f3ka"))
    }

    @Test fun mediaHandoffIsNotAirDropAndNeverClaimsReceipt() {
        assertEquals("Nearby Share / share sheet (not AirDrop)",
            MediaHandoff.CHOOSER_TITLE)
        assertEquals(
            "Photo handed off to Nearby Share / share sheet (not AirDrop) " +
                "(IMG_1.jpg) — PlaneChat can't confirm receipt",
            MediaHandoff.placeholderText("IMG_1.jpg", "image/jpeg"))
        assertEquals(
            "Video handed off to Nearby Share / share sheet (not AirDrop) " +
                "(clip.mp4) — PlaneChat can't confirm receipt",
            MediaHandoff.placeholderText("clip.mp4", "video/mp4"))
        assertTrue(MediaHandoff.isPhotoOrVideo("image/png"))
        assertTrue(MediaHandoff.isPhotoOrVideo("video/quicktime"))
        assertFalse(MediaHandoff.isPhotoOrVideo("application/pdf"))
        assertFalse(MediaHandoff.isPhotoOrVideo(null))
    }

    @Test fun onboardingStepsAndUsernameCacheDefaults() {
        // Genuine first open: profile first, then Bluetooth.
        assertEquals(OnboardingStep.PROFILE,
            Onboarding.step(false, null, false))
        // Killed between steps: resume at Bluetooth.
        assertEquals(OnboardingStep.BLUETOOTH,
            Onboarding.step(true, false, false))
        assertEquals(OnboardingStep.PROFILE,
            Onboarding.step(false, false, false))
        // Finished / pre-onboarding state: never nag again.
        assertEquals(OnboardingStep.DONE,
            Onboarding.step(true, true, false))
        assertEquals(OnboardingStep.DONE,
            Onboarding.step(true, null, false))
        assertEquals(OnboardingStep.DONE,
            Onboarding.step(false, null, true))
        // Username lives in persisted AppState (encrypted cache);
        // onboardingDone starts unset (tri-state null).
        val state = AppState()
        state.myLabel = "Caspar"
        assertEquals("Caspar", state.myLabel)
        assertEquals(null, state.onboardingDone)
    }

    @Test fun hardwareRelayIdentification() {
        assertEquals("PlaneChat Relay",
            PlaneChatProtocol.RELAY_DEVICE_NAME)
        assertTrue(PlaneChatProtocol.isHardwareRelay(
            "planechat-esp32-relay", "esp32-relay-a1b2c3"))
        assertTrue(PlaneChatProtocol.isHardwareRelay(
            "planechat-pi-relay", "pi-relay-a1b2c3"))
        assertTrue(PlaneChatProtocol.isHardwareRelay(
            null, "pi-relay-a1b2c3"))
        assertFalse(PlaneChatProtocol.isHardwareRelay(
            "planechat-android", "android-a1b2c3"))
        assertFalse(PlaneChatProtocol.isHardwareRelay(null, null))
    }

    @Test fun typingEnvelope() {
        assertEquals(11, FrameType.TYPING.code)
        assertEquals("typing:3",
            PlaneChatProtocol.typingProofChatId(90_000))
        val env = PlaneChatProtocol.makeTyping(90_000, "pc-abc123",
            "Sam", "pc-def456", true, "proof")
        val info = PlaneChatProtocol.readTyping(env)!!
        assertEquals("pc-abc123", info.fromId)
        assertEquals("pc-def456", info.to)
        assertTrue(info.typing)
        assertEquals("proof", info.auth)
    }
}

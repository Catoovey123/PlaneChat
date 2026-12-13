using System;
using System.Text;
using System.Windows.Forms;
using PlaneChat.Protocol;

namespace PlaneChat
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            if (args.Length > 0 && args[0] == "--selftest")
                return SelfTest.Run() ? 0 : 1;
            // Per-monitor DPI: crisp + correctly laid out when moved
            // between 100%/150%/200% displays (pairs with AutoScaleMode.Dpi
            // on the forms). Must be set before the first window.
            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }
    }

    // Vectors from shared/test_vectors.json (docs/PROTOCOL.md contract).
    internal static class SelfTest
    {
        public static bool Run()
        {
            bool ok = true;
            void Check(string name, bool cond)
            { Console.WriteLine((cond ? "PASS " : "FAIL ") + name); ok &= cond; }

            Check("crc32 empty", PlaneChatProtocol.Crc32(Array.Empty<byte>()) == 0u);
            Check("crc32 check", PlaneChatProtocol.Crc32(
                Encoding.ASCII.GetBytes("123456789")) == 3421780262u);
            Check("crc32 PlaneChat", PlaneChatProtocol.Crc32(
                Encoding.ASCII.GetBytes("PlaneChat")) == 3105469410u);
            Check("frame chat hi", Hex(PlaneChatProtocol.EncodeFrame(
                FrameType.Chat, 42, Encoding.ASCII.GetBytes("hi"))) ==
                "501300000000002a0000000168690c384cf8");
            Check("frame ack", Hex(PlaneChatProtocol.EncodeFrame(
                FrameType.Ack, 42, new byte[] { 0 })) ==
                "501400000000002a0000000100b6ccb061");
            Check("frame chunk", Hex(PlaneChatProtocol.EncodeFrame(
                FrameType.Chat, 1000, Array.Empty<byte>(), seq: 2, total: 5)) ==
                "50130000000003e8000200059d64e0f8");
            Check("frame hello", Hex(PlaneChatProtocol.EncodeFrame(
                FrameType.Hello, 7,
                Encoding.ASCII.GetBytes("{\"kind\":\"hello\"}"))) ==
                "5011000000000007000000017b226b696e64223a2268656c6c6f227daac140a9");
            Check("frame auth", Hex(PlaneChatProtocol.EncodeFrame(
                FrameType.Auth, 99,
                Encoding.ASCII.GetBytes("{\"kind\":\"auth\"}"))) ==
                "5019000000000063000000017b226b696e64223a2261757468227d9beedc06");
            var round = PlaneChatProtocol.DecodeFrame(Unhex(
                "501300000000002a0000000168690c384cf8"));
            Check("decode roundtrip", round.Type == FrameType.Chat &&
                round.MessageId == 42 &&
                Encoding.ASCII.GetString(round.Payload) == "hi");
            bool badCrc = false;
            try { PlaneChatProtocol.DecodeFrame(Unhex(
                "501300000000002a00000001686900000000")); }
            catch (FormatException) { badCrc = true; }
            Check("bad crc rejected", badCrc);

            var payload = Encoding.UTF8.GetBytes(new string('x', 200));
            var frames = PlaneChatProtocol.SplitEnvelope(
                FrameType.Chat, 99, payload, 20);
            var assembler = new PacketAssembler();
            AssemblyResult last = null;
            foreach (var raw in frames)
                last = assembler.Push(PlaneChatProtocol.DecodeFrame(raw));
            Check("split/assemble at 20B", last != null &&
                last.Status == AssemblyStatus.Complete &&
                last.Payload.Length == 200);
            Check("duplicate detected",
                assembler.Push(PlaneChatProtocol.DecodeFrame(frames[0])).Status ==
                AssemblyStatus.Duplicate);
            Check("nack batch at 20B = 2",
                PlaneChatProtocol.MaxNackSeqsPerFrame(20) == 2);

            // Private vector from shared/test_vectors.json.
            string verifier = PrivateKeyGate.VerifierHex("A7K9QX2M4P",
                "00112233445566778899aabbccddeeff");
            Check("private verifier", verifier ==
                "c769754001218a35666afa227342c3b501eb0844607dc0d01c304af42e8d9633");
            Check("private verifier case-insensitive",
                PrivateKeyGate.VerifierHex("a7k9qx2m4p",
                    "00112233445566778899aabbccddeeff") == verifier);
            Check("private proof", PrivateKeyGate.ProofHex(verifier,
                "ffeeddccbbaa99887766554433221100",
                "companion-pi-1:phone-8f3ka") ==
                "c11960511479f22a488698c2b908cac10acd387017dc89e52414fb3c036e2941");
            // Existing stored legacy verifier: unchanged derivation.
            string legacyVerifier = PrivateKeyGate.VerifierHex("12345",
                "00112233445566778899aabbccddeeff");
            Check("legacy private verifier", legacyVerifier ==
                "457378f7901e786a79a3400134607256015cb6e23dbc721ef6296df91467f64d");
            Check("legacy private proof",
                PrivateKeyGate.ProofHex(legacyVerifier,
                    "ffeeddccbbaa99887766554433221100",
                    "companion-pi-1:phone-8f3ka") ==
                "2232781180178d72df416fa87c7454cb21dd76af45f635634b9f10d43684a3ef");
            Check("key formats",
                PrivateKeyGate.IsKeyFormat("A7K9QX2M4P") &&
                PrivateKeyGate.IsKeyFormat("a7k9qx2m4p") &&
                !PrivateKeyGate.IsKeyFormat("12345") &&
                !PrivateKeyGate.IsKeyFormat("A7K9QX2M4") &&
                !PrivateKeyGate.IsKeyFormat("A7K9QX2M4PX") &&
                !PrivateKeyGate.IsKeyFormat("A7K9QX2M4!") &&
                !PrivateKeyGate.IsKeyFormat("A7K9QX2M P") &&
                PrivateKeyGate.IsLegacy("04213") &&
                !PrivateKeyGate.IsLegacy("0421a") &&
                PrivateKeyGate.IsAccepted("A7K9QX2M4P") &&
                PrivateKeyGate.IsAccepted("04213") &&
                !PrivateKeyGate.IsAccepted("4213") &&
                PrivateKeyGate.Normalize("a7k9qx2m4p") == "A7K9QX2M4P" &&
                PrivateKeyGate.Normalize("04213") == "04213");
            bool generatedOk = true;
            for (int i = 0; i < 50; i++)
            {
                string generated = PrivateKeyGate.GenerateKey();
                generatedOk &= generated.Length == 10 &&
                    PrivateKeyGate.IsKeyFormat(generated) &&
                    generated == PrivateKeyGate.Normalize(generated);
            }
            Check("generated keys are 10 chars A-Z0-9", generatedOk);

            // Gate behaviour: set, verify, cooldown, rotate.
            var state = new AppState();
            var gate = new PrivateKeyGate(state);
            Check("gate rejects legacy as my key", !gate.SetMyKey("04242"));
            Check("gate set my key",
                gate.SetMyKey("a7k9qx2m4p") && gate.Enabled);
            var peer = new Passenger { Id = state.MyId, Label = "Me",
                PrivateRequired = true,
                PrivateSalt = state.MyPrivateSalt,
                PrivateChallenge = state.MyPrivateChallenge };
            // Simulate sender who knows the key (same salt/challenge).
            var senderState = new AppState();
            var senderGate = new PrivateKeyGate(senderState);
            senderGate.RememberPeerKey(peer, "a7k9qx2m4p");
            string proof = senderGate.ProofForChat(peer, "chat-1");
            Check("gate proof verifies",
                gate.VerifyIncoming(senderState.MyId, "chat-1", proof, out _) ==
                PrivateKeyGate.VerifyOutcome.Ok);
            for (int i = 0; i < 5; i++)
                gate.VerifyIncoming("pc-x", "c", new string('0', 64), out _);
            Check("gate cooldown after 5 failures",
                gate.VerifyIncoming(senderState.MyId, "chat-1", proof, out long wait) ==
                PrivateKeyGate.VerifyOutcome.Cooldown && wait > 0);
            gate.SetMyKey("Z3B8N6K1QW"); // rotate clears cooldown, old proof dies
            Check("gate old proof dead after rotate",
                gate.VerifyIncoming(senderState.MyId, "chat-1", proof, out _) ==
                PrivateKeyGate.VerifyOutcome.Rejected);
            Check("share code roundtrip",
                PrivateKeyGate.TryParseShareCode(gate.ShareCode("z3b8n6k1qw"),
                    out string pid, out string key) &&
                pid == state.MyId && key == "Z3B8N6K1QW");
            Check("legacy share code still parses",
                PrivateKeyGate.TryParseShareCode(
                    "PLANECHAT1:" + state.MyId + ":04213",
                    out string legacyPid, out string legacyKey) &&
                legacyPid == state.MyId && legacyKey == "04213");
            Check("remember peer legacy key",
                senderGate.RememberPeerKey(peer, "04213"));
            // Media handoff: not AirDrop, never claims receipt.
            Check("handoff label is not AirDrop",
                MediaHandoff.ShareLabel ==
                    "Windows Share / nearby sharing (not AirDrop)");
            Check("handoff placeholder photo",
                MediaHandoff.PlaceholderText(@"C:\pics\IMG_1.jpg") ==
                    "Photo handed off to Windows Share / nearby sharing " +
                    "via Explorer (not AirDrop) (IMG_1.jpg) — PlaneChat " +
                    "can't confirm receipt");
            Check("handoff placeholder video",
                MediaHandoff.PlaceholderText(@"C:\pics\clip.MOV")
                    .StartsWith("Video handed off"));
            Check("handoff photo/video detection",
                MediaHandoff.IsPhotoOrVideo("a.png") &&
                MediaHandoff.IsPhotoOrVideo("a.mp4") &&
                !MediaHandoff.IsPhotoOrVideo("a.pdf"));
            Check("handoff explorer select args",
                MediaHandoff.ExplorerSelectArguments(@"C:\pics\IMG_1.jpg") ==
                    "/select,\"C:\\pics\\IMG_1.jpg\"");
            // Onboarding steps + username cache defaults.
            Check("onboarding first open is profile",
                Onboarding.Step(false, null, false) ==
                    OnboardingStep.Profile);
            Check("onboarding resumes at bluetooth",
                Onboarding.Step(true, false, false) ==
                    OnboardingStep.Bluetooth);
            Check("onboarding done not nagged",
                Onboarding.Step(true, true, false) ==
                    OnboardingStep.Done);
            Check("onboarding legacy not nagged",
                Onboarding.Step(true, null, false) ==
                    OnboardingStep.Done &&
                Onboarding.Step(false, null, true) ==
                    OnboardingStep.Done);
            var cacheState = new AppState { MyLabel = "Caspar" };
            Check("username in persisted state, onboarding unset",
                cacheState.MyLabel == "Caspar" &&
                cacheState.OnboardingDone == null);
            Check("hardware relay identification",
                PlaneChatProtocol.RelayDeviceName == "PlaneChat Relay" &&
                PlaneChatProtocol.IsHardwareRelay(
                    "planechat-esp32-relay", "esp32-relay-a1b2c3") &&
                PlaneChatProtocol.IsHardwareRelay(
                    "planechat-pi-relay", "pi-relay-a1b2c3") &&
                PlaneChatProtocol.IsHardwareRelay(null, "pi-relay-a1b2c3") &&
                !PlaneChatProtocol.IsHardwareRelay(
                    "planechat-windows", "windows-a1b2c3") &&
                !PlaneChatProtocol.IsHardwareRelay(null, null));
            Console.WriteLine(ok ? "ALL PASS" : "FAILURES");
            return ok;
        }
        private static string Hex(byte[] b) =>
            BitConverter.ToString(b).Replace("-", "").ToLowerInvariant();
        private static byte[] Unhex(string h)
        {
            var b = new byte[h.Length / 2];
            for (int i = 0; i < b.Length; i++)
                b[i] = Convert.ToByte(h.Substring(i * 2, 2), 16);
            return b;
        }
    }
}

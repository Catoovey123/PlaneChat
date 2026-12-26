import Foundation
import LocalAuthentication
import SwiftUI
import PlaneChatCore

/// Device-owner authentication for locked chats: Face ID /
/// Touch ID where available, falling back to the device
/// passcode (`.deviceOwnerAuthentication` covers both, and on
/// Mac Touch ID / account password). No biometrics are handled
/// by the app itself — LocalAuthentication does it all, and a
/// fresh LAContext per attempt means no reusable auth window
/// silently unlocks the next chat.
enum ChatLockAuthenticator {
    /// True when the device can authenticate its owner at all
    /// (biometrics enrolled or a passcode set). When false the
    /// caller falls back to the private key, if one is set.
    static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(
            .deviceOwnerAuthentication, error: &error)
    }

    /// "Face ID", "Touch ID" or "passcode", for button labels.
    static var methodName: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "passcode"
        }
    }

    /// Prompt and report success. Returns false on cancel,
    /// failure, or when no passcode/biometrics are set up.
    @MainActor
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthentication, error: &error) else {
            return false
        }
        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

/// Full-screen gate shown instead of a locked thread, whichever
/// door you came through (list, New Message, Nearby). Prompts
/// for Face ID / passcode on appear; if a private key is set it
/// can be typed instead (e.g. biometrics unavailable). The
/// thread, composer and typing state are not built at all
/// until this unlocks, so nothing leaks behind it.
struct LockedChatView: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var authenticating = false
    @State private var failed = false
    @State private var showKeyEntry = false
    @State private var key = ""
    @State private var keyError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                AvatarView(name: peer.name,
                           colorIndex: peer.resolvedAvatarColorIndex,
                           size: 76, isPrivate: peer.isPrivate)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "lock.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(Circle().fill(Theme.blue))
                    }
                VStack(spacing: 6) {
                    Text(peer.name).font(.title3.weight(.semibold))
                    Text("This chat is locked. Unlock with \(ChatLockAuthenticator.methodName) to read it.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 320)
                }
                if failed {
                    Text("That didn't unlock it. Try again.")
                        .font(.footnote).foregroundStyle(.red)
                }
                Button(action: authenticate) {
                    Group {
                        if authenticating {
                            ProgressView().tint(.white)
                        } else {
                            Label("Unlock", systemImage: "lock.open.fill")
                                .font(.headline)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: 320, minHeight: 52)
                    .background(Theme.blue, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(authenticating)
                if model.hasPrivateKey {
                    if showKeyEntry {
                        keyEntry
                    } else {
                        Button("Use my private key instead") {
                            showKeyEntry = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Theme.tap)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.groupedBackground)
        .task {
            // Straight to Face ID on open, like Messages' locked
            // chats. The button stays for retries / passcode.
            if ChatLockAuthenticator.isAvailable {
                authenticate()
            } else if model.hasPrivateKey {
                showKeyEntry = true
            }
        }
    }

    private var keyEntry: some View {
        VStack(spacing: 10) {
            SecureField("6 letters/numbers", text: $key)
                .font(.title3.monospaced().weight(.semibold))
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #endif
                .padding(.horizontal, 18)
                .frame(maxWidth: 340, minHeight: 56)
                .background(GlassBackground(cornerRadius: 16))
                .onChange(of: key) { _, value in
                    // Case-sensitive key: keep case exactly as typed.
                    let cleaned = String(value.filter {
                        $0.isASCII && ($0.isLetter || $0.isNumber)
                    }.prefix(6))
                    if cleaned != value { key = cleaned }
                    keyError = nil
                }
                .onSubmit(submitKey)
            if let keyError {
                Text(keyError).font(.footnote).foregroundStyle(.red)
            }
            Button(action: submitKey) {
                Text("Unlock with Key").font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: 320, minHeight: 52)
                    .background(Theme.blue, in: Capsule())
                    .opacity(PrivateKey.isAccepted(key) ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!PrivateKey.isAccepted(key))
        }
    }

    private func authenticate() {
        guard !authenticating else { return }
        authenticating = true
        failed = false
        Task { @MainActor in
            let ok = await ChatLockAuthenticator.authenticate(
                reason: "Unlock your chat with \(peer.name)")
            authenticating = false
            if ok {
                model.markChatUnlocked(peerID: peer.id)
            } else {
                failed = true
                if model.hasPrivateKey { showKeyEntry = true }
            }
        }
    }

    private func submitKey() {
        guard PrivateKey.isAccepted(key) else { return }
        if model.unlockChatWithPrivateKey(key, peerID: peer.id) {
            key = ""
        } else {
            keyError = model.lockWait > 0
                ? "Too many wrong tries. Wait \(Int(model.lockWait))s and try again."
                : "That key didn't work. Check it and try again."
            key = ""
        }
    }
}

import Foundation
import LocalAuthentication
import SwiftUI
import PlaneChatCore

/// Device-owner authentication for locked chats: the device
/// passcode, Face ID or Touch ID. `.deviceOwnerAuthentication`
/// is exactly that policy — biometrics first where enrolled,
/// with the system passcode prompt as the fallback (tap
/// "Use Passcode", or fail biometrics and iOS offers it). The
/// PlaneChat private key is NOT an unlock method for locked
/// chats; it only gates who can message you. No biometrics are
/// handled by the app itself — LocalAuthentication does it
/// all, and a fresh LAContext per attempt means no reusable
/// auth window silently unlocks the next chat.
enum ChatLockAuthenticator {
    /// True when the device can authenticate its owner at all
    /// (biometrics enrolled or a passcode set). When false, no
    /// passcode is set on the device and the chat cannot be
    /// unlocked until one is.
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
/// door you came through (list, New Message, Nearby, a tapped
/// notification). Unlocks with Face ID / Touch ID / the device
/// passcode only. The thread, composer and typing state are not
/// built at all until this unlocks, so nothing leaks behind it.
struct LockedChatView: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var authenticating = false
    @State private var failed = false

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
                            .overlay(Circle().strokeBorder(
                                Theme.background, lineWidth: 2))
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
                    Text(ChatLockAuthenticator.isAvailable
                         ? "That didn't unlock it. Try again, or use your device passcode."
                         : "This device has no passcode set, so the chat can't be unlocked. Set a passcode in iOS Settings, then try again.")
                        .font(.footnote).foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 320)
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
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.groupedBackground)
        .task {
            // Straight to Face ID / Touch ID on open, like
            // Messages' locked chats; the system prompt offers
            // the device passcode as its fallback. The button
            // stays for retries.
            authenticate()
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
                model.markRead(peerID: peer.id)
            } else {
                failed = true
            }
        }
    }
}

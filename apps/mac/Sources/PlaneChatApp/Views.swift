import SwiftUI
import PlaneChatCore

/// Sleek, minimal, vibrant. One accent gradient, lots of air, no mascots.
enum Theme {
    static let accent = LinearGradient(colors: [Color(red: 0.10, green: 0.55, blue: 1.0),
                                                Color(red: 0.55, green: 0.30, blue: 1.0)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sky = Color(red: 0.10, green: 0.55, blue: 1.0)
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Group {
            if !model.hasPrivateKey {
                KeySetupView()
            } else if !model.isUnlocked {
                UnlockView()
            } else {
                NearbyView()
            }
        }
        .frame(minWidth: 340, minHeight: 520)
    }
}

struct BrandHeader: View {
    var subtitle: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("PlaneChat").font(.largeTitle.bold())
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

/// Five dots + numeric pad. Used for setup, unlock, and rotation.
struct KeyPadView: View {
    var title: String
    var subtitle: String
    var confirmTitle: String
    var onConfirm: (String) -> Bool
    @State private var entry = ""
    @State private var shake = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            BrandHeader(subtitle: subtitle)
            Text(title).font(.headline)
            HStack(spacing: 14) {
                ForEach(0..<5, id: \.self) { i in
                    Circle()
                        .fill(i < entry.count ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.secondary.opacity(0.25)))
                        .frame(width: 16, height: 16)
                }
            }
            .offset(x: shake ? -8 : 0)
            .animation(.default.repeatCount(3, autoreverses: true).speed(6), value: shake)
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(72)), count: 3), spacing: 12) {
                ForEach(1...9, id: \.self) { digit in digitButton("\(digit)") }
                Color.clear.frame(width: 72, height: 56)
                digitButton("0")
                Button {
                    if !entry.isEmpty { entry.removeLast() }
                } label: {
                    Image(systemName: "delete.left").font(.title3).frame(width: 72, height: 56)
                }
                .buttonStyle(.plain)
            }
            Button(confirmTitle) {
                if !onConfirm(entry) {
                    error = "That key didn't work. Check it and try again."
                    entry = ""
                    shake.toggle()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.sky)
            .disabled(entry.count != 5)
            Spacer()
        }
        .padding(24)
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            if entry.count < 5 { entry += digit; error = nil }
        } label: {
            Text(digit).font(.title2.weight(.medium))
                .frame(width: 72, height: 56)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct KeySetupView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        KeyPadView(
            title: "Choose your 5-digit private key",
            subtitle: "Everyone you chat with enters the same key, in person. No account, no server — just Bluetooth.",
            confirmTitle: "Set key") { model.setPrivateKey($0) }
    }
}

struct UnlockView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack {
            KeyPadView(
                title: "Enter your private key",
                subtitle: model.lockWait > 0
                    ? "Too many wrong tries. Wait \(Int(model.lockWait))s and try again."
                    : "Your chats stay locked until the key is entered.",
                confirmTitle: "Unlock") { model.unlock(with: $0) }
            Text("Five digits is a casual lock, not strong encryption. Don't reuse an important PIN.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.horizontal, 32).padding(.bottom, 16)
        }
    }
}

struct NearbyView: View {
    @EnvironmentObject var model: AppModel
    @State private var showSettings = false
    var body: some View {
        NavigationStack {
            Group {
                if model.peers.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 40)).foregroundStyle(Theme.accent)
                        Text("No one nearby yet").font(.title3.bold())
                        Text("Open PlaneChat on another phone or Mac in Bluetooth range, with the same private key. They'll appear here — no internet needed.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text(model.bluetoothStatus).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(32)
                } else {
                    List(model.peers) { peer in
                        NavigationLink(value: peer.id) {
                            HStack(spacing: 12) {
                                Circle().fill(Theme.accent).frame(width: 40, height: 40)
                                    .overlay(Text(String(peer.name.prefix(1)).uppercased())
                                        .font(.headline).foregroundStyle(.white))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(peer.name).font(.body.weight(.medium))
                                    Text(peer.isConnected ? "\(peer.platform) · in range"
                                                          : "\(peer.platform) · last seen \(peer.lastSeen.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let rssi = peer.rssi {
                                    Text("\(rssi) dBm").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Nearby")
            .navigationDestination(for: String.self) { peerID in
                if let peer = model.peers.first(where: { $0.id == peerID }) {
                    ChatView(peer: peer)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.lock() } label: { Image(systemName: "lock") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct ChatView: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var draft = ""
    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.messages(for: peer.id)) { message in
                            MessageBubble(message: message).id(message.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: model.messages(for: peer.id).count) { _, _ in
                    if let last = model.messages(for: peer.id).last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            HStack(spacing: 10) {
                TextField("Message", text: $draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .navigationTitle(peer.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
    private func send() {
        model.send(text: draft, to: peer)
        draft = ""
    }
}

struct MessageBubble: View {
    var message: ChatMessage
    var body: some View {
        HStack {
            if message.outgoing { Spacer(minLength: 48) }
            VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 3) {
                Text(message.text)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(message.outgoing ? AnyShapeStyle(Theme.accent)
                                                 : AnyShapeStyle(Color.secondary.opacity(0.14)),
                                in: RoundedRectangle(cornerRadius: 18))
                    .foregroundStyle(message.outgoing ? .white : .primary)
                if message.outgoing {
                    Text(label(for: message.state)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !message.outgoing { Spacer(minLength: 48) }
        }
    }
    private func label(for state: MessageState) -> String {
        switch state {
        case .queued: return "Queued — sends when they're in range"
        case .sending: return "Sending…"
        case .sent: return "Sent — waiting for their device to confirm"
        case .delivered: return "Delivered"
        case .failed: return "Couldn't deliver"
        case .received: return ""
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var rotating = false
    @State private var confirmWipe = false
    var body: some View {
        NavigationStack {
            Form {
                Section("You") {
                    TextField("Display name", text: $model.displayName)
                    LabeledContent("Bluetooth", value: model.bluetoothStatus)
                }
                Section("Private key") {
                    Button("Change private key") { rotating = true }
                    if let code = model.shareCode {
                        LabeledContent("Share code", value: code)
                            .font(.caption.monospaced())
                    }
                    Text("Changing the key locks out anyone with the old one immediately. Tell your group the new key in person.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Honest limits") {
                    Text("Five digits is 100,000 combinations: a gate against nearby strangers, not strong encryption. Captured proofs can be brute-forced offline and chat text is plaintext on the radio. Chats stored on this device are sealed with a separate strong device key in the Keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button("Erase everything", role: .destructive) { confirmWipe = true }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $rotating) {
                KeyPadView(title: "Choose a new private key",
                           subtitle: "Everyone in your group needs the new key.",
                           confirmTitle: "Change key") { key in
                    let ok = model.setPrivateKey(key)
                    if ok { rotating = false }
                    return ok
                }
            }
            .confirmationDialog("Erase all chats, peers and the private key?",
                                isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Erase everything", role: .destructive) {
                    model.wipeEverything()
                    dismiss()
                }
            }
        }
        .frame(minWidth: 360, minHeight: 480)
    }
}

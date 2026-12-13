import SwiftUI
import UniformTypeIdentifiers
import PlaneChatCore
#if os(iOS)
import PhotosUI
#endif

/// Sleek, minimal, vibrant. One accent gradient, lots of air, no mascots.
enum Theme {
    static let accent = LinearGradient(colors: [Color(red: 0.10, green: 0.55, blue: 1.0),
                                                Color(red: 0.55, green: 0.30, blue: 1.0)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sky = Color(red: 0.10, green: 0.55, blue: 1.0)
    /// Minimum hit target (Apple HIG). Visual glyphs may be smaller;
    /// the tappable frame never is.
    static let tap: CGFloat = 44
    /// Reading-column cap so Mac / landscape rows and bubbles do not
    /// stretch edge-to-edge; on iPhone portrait (390pt) it never binds.
    static let column: CGFloat = 760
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
        #if os(macOS)
        .frame(minWidth: 680, idealWidth: 920, maxWidth: .infinity,
               minHeight: 520, idealHeight: 640, maxHeight: .infinity)
        #else
        // Fill whatever the window/safe area gives us (390x844 portrait,
        // landscape, Split View). Never force a minimum the screen
        // cannot satisfy; safe areas (Dynamic Island / notch, home
        // indicator) are respected by default — nothing here ignores them.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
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
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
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
        // Scrollable so large Dynamic Type / landscape / short windows
        // scroll instead of clipping the pad or the confirm button.
        ScrollView {
          VStack(spacing: 20) {
            BrandHeader(subtitle: subtitle)
            Text(title).font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                ForEach(0..<5, id: \.self) { i in
                    Circle()
                        .fill(i < entry.count ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.secondary.opacity(0.25)))
                        .frame(width: 16, height: 16)
                }
            }
            .offset(x: shake ? -8 : 0)
            .animation(.default.repeatCount(3, autoreverses: true).speed(6), value: shake)
            // Reserve the error line so the pad does not jump.
            Text(error ?? " ").font(.footnote).foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // Flexible columns: 3 x ~72pt on a 390pt phone, shrinking
            // (never below a 44pt target) on narrower windows.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: Theme.tap, maximum: 88), spacing: 12), count: 3), spacing: 12) {
                ForEach(1...9, id: \.self) { digit in digitButton("\(digit)") }
                Color.clear.frame(minHeight: 60)
                digitButton("0")
                Button {
                    if !entry.isEmpty { entry.removeLast() }
                } label: {
                    Image(systemName: "delete.left").font(.title3)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete last digit")
            }
            .frame(maxWidth: 320)
            Button {
                if !onConfirm(entry) {
                    error = "That key didn't work. Check it and try again."
                    entry = ""
                    shake.toggle()
                }
            } label: {
                Text(confirmTitle)
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Theme.sky)
            .disabled(entry.count != 5)
            .frame(maxWidth: 320, minHeight: 50)
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 24)
          // Safe area already clears the island/notch and home
          // indicator; this is just breathing room inside it.
          .padding(.vertical, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            if entry.count < 5 { entry += digit; error = nil }
        } label: {
            Text(digit).font(.title2.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                .contentShape(RoundedRectangle(cornerRadius: 16))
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
                .multilineTextAlignment(.center).frame(maxWidth: 340)
                .padding(.horizontal, 24).padding(.bottom, 8)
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
                  ScrollView {
                    VStack(spacing: 14) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 40)).foregroundStyle(Theme.accent)
                        Text("No one nearby yet").font(.title3.bold())
                        Text("Open PlaneChat on another phone or Mac in Bluetooth range, with the same private key. They'll appear here — no internet needed.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text(model.bluetoothStatus).font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 360)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 32).padding(.vertical, 40)
                  }
                  .scrollBounceBehavior(.basedOnSize)
                } else {
                    List(model.peers) { peer in
                        NavigationLink(value: peer.id) {
                            HStack(spacing: 12) {
                                Circle().fill(Theme.accent).frame(width: Theme.tap, height: Theme.tap)
                                    .overlay(Text(String(peer.name.prefix(1)).uppercased())
                                        .font(.headline).foregroundStyle(.white))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(peer.name).font(.body.weight(.medium))
                                        .lineLimit(1).truncationMode(.tail)
                                    Text(peer.isConnected ? "\(peer.platform) · in range"
                                                          : "\(peer.platform) · last seen \(peer.lastSeen.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.tail)
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 8)
                                if let rssi = peer.rssi {
                                    Text("\(rssi) dBm").font(.caption2).foregroundStyle(.secondary)
                                        .fixedSize()
                                }
                            }
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                    }
                    .listStyle(.plain)
                    .frame(maxWidth: Theme.column)
                    .frame(maxWidth: .infinity)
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
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.lock() } label: {
                        Image(systemName: "lock")
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Lock")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                #if os(iOS)
                    .presentationDragIndicator(.visible)
                #endif
            }
        }
    }
}

struct ChatView: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var draft = ""
    @State private var pendingMedia: PendingMedia?
    @State private var handoffError: String?
    #if os(iOS)
    @State private var showPhotoPicker = false
    @State private var pickedItem: PhotosPickerItem?
    #else
    @State private var showFileImporter = false
    #endif
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.messages(for: peer.id)) { message in
                        MessageBubble(message: message).id(message.id)
                    }
                }
                .frame(maxWidth: Theme.column)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            // Start pinned to the newest message; drag to dismiss
            // the keyboard interactively (iOS) instead of trapping it.
            .defaultScrollAnchor(.bottom)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onChange(of: model.messages(for: peer.id).count) { _, _ in
                if let last = model.messages(for: peer.id).last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        // Composer lives in the bottom safe-area inset: SwiftUI lifts
        // it above the keyboard and, with no keyboard, above the home
        // indicator — so only a small inner padding is needed here.
        // It also shrinks the scroll view instead of covering bubbles.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack(alignment: .bottom, spacing: 6) {
                    Button(action: attachTapped) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 22)).foregroundStyle(Theme.sky)
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Attach photo or video for AirDrop")
                    TextField("Message", text: $draft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...5)
                        .frame(minHeight: Theme.tap)
                        .submitLabel(.send)
                        .onSubmit(send)
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(Theme.accent)
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Send message")
                }
                .frame(maxWidth: Theme.column)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.top, 8).padding(.bottom, 6)
            }
            .background(.bar)
        }
        .navigationTitle(peer.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedItem,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: pickedItem) { _, item in loadPicked(item) }
        #else
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.image, .movie],
                      allowsMultipleSelection: false) { loadImported($0) }
        #endif
        .sheet(item: $pendingMedia) { media in
            MediaHandoffSheet(media: media,
                              onShareSheet: { share(media) },
                              onShortcut: { runShortcut(media) },
                              onCancel: { removeTemp(media) })
        }
        .alert("Photo/video handoff",
               isPresented: Binding(get: { handoffError != nil },
                                    set: { if !$0 { handoffError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(handoffError ?? "")
        }
    }
    private func send() {
        model.send(text: draft, to: peer)
        draft = ""
    }

    // MARK: Photo/video AirDrop handoff

    private func attachTapped() {
        #if os(iOS)
        showPhotoPicker = true
        #else
        showFileImporter = true
        #endif
    }

    #if os(iOS)
    /// Copy the picked photo/video to a temp file so the share sheet
    /// can be handed the actual file. Note: this loads it as Data, so
    /// very large videos use a lot of memory (see README).
    private func loadPicked(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            defer { pickedItem = nil }
            let type = item.supportedContentTypes.first
            let ext = type?.preferredFilenameExtension ?? "jpg"
            let kind = (type?.conforms(to: .movie) ?? false) ? "video" : "photo"
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                handoffError = "Couldn't load that photo or video."
                return
            }
            do {
                let dir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("planechat-\(UUID().uuidString)",
                                            isDirectory: true)
                try FileManager.default.createDirectory(at: dir,
                                                        withIntermediateDirectories: true)
                let url = dir.appendingPathComponent("\(kind).\(ext)")
                try data.write(to: url)
                pendingMedia = PendingMedia(url: url)
            } catch {
                handoffError = "Couldn't prepare that photo or video for AirDrop."
            }
        }
    }
    #else
    /// Copy the chosen file to a temp file (the original is untouched
    /// and the share sheet keeps working after the security scope ends).
    private func loadImported(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let source = urls.first else {
            if case .failure = result {
                handoffError = "Couldn't open that photo or video."
            }
            return
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("planechat-\(UUID().uuidString)",
                                        isDirectory: true)
            try FileManager.default.createDirectory(at: dir,
                                                    withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(source.lastPathComponent)
            try FileManager.default.copyItem(at: source, to: url)
            pendingMedia = PendingMedia(url: url)
        } catch {
            handoffError = "Couldn't prepare that photo or video for AirDrop."
        }
    }
    #endif

    /// Reliable path: the system share sheet gets the actual file.
    /// The placeholder is recorded only if AirDrop was the activity
    /// chosen/completed — and still never claims receipt.
    private func share(_ media: PendingMedia) {
        ShareSheetPresenter.present(url: media.url) { completed, wasAirDrop in
            if completed && wasAirDrop {
                model.recordMediaHandoff(fileName: media.fileName,
                                         via: .shareSheet, to: peer)
            } else if completed {
                handoffError = "Shared via the share sheet, but not AirDrop, so no AirDrop note was added to the chat."
            }
            removeTemp(media)
        }
    }

    /// Shortcut path: launches "PlaneChat AirDrop" by URL. The file
    /// bytes cannot travel with the URL, so the shortcut asks for the
    /// file again; the placeholder notes the handoff, not a delivery.
    private func runShortcut(_ media: PendingMedia) {
        ShortcutRunner.run { opened in
            if opened {
                model.recordMediaHandoff(fileName: media.fileName,
                                         via: .shortcut, to: peer)
            } else {
                handoffError = "Couldn't open Shortcuts. Use the share sheet instead, or set up the \u{201C}PlaneChat AirDrop\u{201D} shortcut (see README)."
            }
            removeTemp(media)
        }
    }

    private func removeTemp(_ media: PendingMedia) {
        #if os(iOS)
        // Safe once the activity/shortcut launch is done.
        try? FileManager.default.removeItem(
            at: media.url.deletingLastPathComponent())
        #else
        // Mac: the sharing service may still be reading the temp copy
        // after a service is chosen, so leave it for the system's
        // temp-folder cleanup instead of deleting under AirDrop.
        _ = media
        #endif
    }
}

struct MessageBubble: View {
    var message: ChatMessage
    var body: some View {
        HStack {
            // At 390pt this leaves a ~310pt bubble; the column cap
            // above keeps the same proportion readable on Mac.
            if message.outgoing { Spacer(minLength: 56) }
            VStack(alignment: message.outgoing ? .trailing : .leading, spacing: 3) {
                Text(message.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(message.outgoing ? AnyShapeStyle(Theme.accent)
                                                 : AnyShapeStyle(Color.secondary.opacity(0.14)),
                                in: RoundedRectangle(cornerRadius: 18))
                    .foregroundStyle(message.outgoing ? .white : .primary)
                if message.outgoing {
                    Text(label(for: message.state)).font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !message.outgoing { Spacer(minLength: 56) }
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
        case .handedOff: return "Handed off — PlaneChat can't confirm receipt"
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
                        .frame(minHeight: Theme.tap)
                    LabeledContent("Bluetooth", value: model.bluetoothStatus)
                }
                Section("Private key") {
                    Button("Change private key") { rotating = true }
                        .frame(minHeight: Theme.tap)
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
                        .frame(minHeight: Theme.tap)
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
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 520, minHeight: 480, idealHeight: 600)
        #endif
    }
}

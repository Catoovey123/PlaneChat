import SwiftUI
import AVFoundation
import PlaneChatCore
#if os(iOS)
import PhotosUI
import UIKit
#else
import AppKit
#endif

/// Group chats + chunked photo/voice media + profile photo UI.
/// Groups are a synthetic "grp-…" peer in the conversation
/// list, so this file only adds creation/details/media views;
/// list, lock, mute, pin, archive and search reuse the 1:1 UI.

// MARK: Image compression

enum MediaCompressor {
    /// Downscale + JPEG-compress until under `maxBytes`
    /// (photo cap 300 KB for BLE, avatar cap 6 KB for hello).
    static func jpeg(from data: Data, maxDimension: CGFloat,
                     maxBytes: Int) -> Data? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxDimension
            / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var quality: CGFloat = 0.7
        while quality >= 0.15 {
            if let out = resized.jpegData(
                compressionQuality: quality),
               out.count <= maxBytes {
                return out
            }
            quality -= 0.15
        }
        return resized.jpegData(compressionQuality: 0.1)
            .flatMap { $0.count <= maxBytes ? $0 : nil }
        #else
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.6])
            .flatMap { $0.count <= maxBytes ? $0 : nil }
        #endif
    }
    static func swiftUIImage(from data: Data) -> Image? {
        #if os(iOS)
        UIImage(data: data).map(Image.init(uiImage:))
        #else
        NSImage(data: data).map(Image.init(nsImage:))
        #endif
    }
}

// MARK: Media bubble content

/// Photo / voice content inside MessageBubble, with send/
/// receive progress while chunks are in flight.
struct MediaBubbleContent: View {
    @EnvironmentObject var model: AppModel
    var message: ChatMessage
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if message.mediaKind == "photo",
               let data = message.mediaData,
               let image = MediaCompressor
                   .swiftUIImage(from: data) {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 240, maxHeight: 320)
                    .clipShape(RoundedRectangle(
                        cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Photo")
            } else if message.mediaKind == "voice" {
                HStack(spacing: 10) {
                    Button(action: togglePlay) {
                        Image(systemName: playing
                              ? "pause.circle.fill"
                              : "play.circle.fill")
                            .font(.system(size: 34))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playing
                        ? "Pause voice message"
                        : "Play voice message")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Voice message")
                            .font(.body.weight(.medium))
                        Text(durationLabel)
                            .font(.caption).opacity(0.75)
                    }
                }
            }
            if let progress = model.mediaProgress[message.id] {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: 200)
                Text(message.outgoing
                     ? "Sending over Bluetooth… \(Int(progress * 100))%"
                     : "Receiving… \(Int(progress * 100))%")
                    .font(.caption2).opacity(0.75)
            }
        }
    }
    private var durationLabel: String {
        let seconds = Int(message.mediaDuration ?? 0)
        return String(format: "%d:%02d", seconds / 60,
                      seconds % 60)
    }
    private func togglePlay() {
        if playing {
            player?.pause(); playing = false; return
        }
        guard let data = message.mediaData else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        player = try? AVAudioPlayer(data: data)
        player?.play()
        playing = player != nil
        if let duration = player?.duration {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds:
                    UInt64(duration * 1_000_000_000))
                playing = false
            }
        }
    }
}

// MARK: Voice recorder

/// Record a short AAC voice note (32 kbps mono, 120s cap =
/// ~480 KB, under the 600 KB media cap) and hand the bytes
/// to the caller to chunk-send.
struct VoiceRecorderView: View {
    @Environment(\.dismiss) var dismiss
    var onSend: (Data, Double) -> Void
    @State private var recorder: AVAudioRecorder?
    @State private var recording = false
    @State private var elapsed: Double = 0
    @State private var fileURL: URL?
    @State private var error: String?
    @State private var timer: Timer?
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: recording
                      ? "waveform.circle.fill" : "mic.circle")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(recording
                                     ? .red : Theme.blue)
                Text(recording
                     ? String(format: "%d:%02d",
                              Int(elapsed) / 60,
                              Int(elapsed) % 60)
                     : "Voice message")
                    .font(.title3.weight(.semibold))
                Text("Up to 2 minutes. Sends over Bluetooth in chunks — keep both devices nearby.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let error {
                    Text(error).font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
                Button(action: recording ? stopAndSend : start) {
                    Text(recording ? "Stop & Send" : "Record")
                        .font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: 280, minHeight: 52)
                        .background(recording ? Color.red
                                    : Theme.blue, in: Capsule())
                }
                .buttonStyle(.plain)
                if recording {
                    Button("Cancel", role: .destructive) {
                        recorder?.stop(); cleanup(); dismiss()
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.groupedBackground)
            .navigationTitle("Voice Message")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        recorder?.stop(); cleanup(); dismiss()
                    }
                }
            }
        }
    }
    private func start() {
        #if os(iOS)
        AVAudioSession.sharedInstance()
            .requestRecordPermission { granted in
                Task { @MainActor in
                    if granted { beginRecording() }
                    else {
                        error = "Microphone permission denied — allow it in Settings."
                    }
                }
            }
        #else
        beginRecording()
        #endif
    }
    private func beginRecording() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(
            .playAndRecord, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 22050,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32000,
        ]
        guard let rec = try? AVAudioRecorder(
            url: url, settings: settings) else {
            error = "Couldn't start recording."
            return
        }
        fileURL = url
        recorder = rec
        rec.record(forDuration:
            TimeInterval(PlaneProtocol.maxVoiceSeconds))
        recording = true
        elapsed = 0
        timer = Timer.scheduledTimer(
            withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in
                elapsed = recorder?.currentTime ?? elapsed
                if elapsed >= Double(
                    PlaneProtocol.maxVoiceSeconds) {
                    stopAndSend()
                }
            }
        }
    }
    private func stopAndSend() {
        let duration = recorder?.currentTime ?? elapsed
        recorder?.stop()
        recording = false
        timer?.invalidate(); timer = nil
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              !data.isEmpty else {
            error = "Recording was empty."
            cleanup(); return
        }
        cleanup()
        onSend(data, max(1, duration))
        dismiss()
    }
    private func cleanup() {
        timer?.invalidate(); timer = nil
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
    }
}

// MARK: Create group

struct CreateGroupView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var colorIndex = 0
    @State private var selected: Set<String> = []
    private var people: [Peer] {
        model.peers.filter {
            !$0.isGroup && !model.isBlocked($0.id)
        }.sorted {
            if $0.isConnected != $1.isConnected {
                return $0.isConnected
            }
            return $0.lastSeen > $1.lastSeen
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        AvatarView(name: name.isEmpty
                                   ? "Group" : name,
                                   colorIndex: colorIndex,
                                   size: 52)
                        TextField("Group name", text: $name)
                            .font(.body.weight(.medium))
                    }
                    HStack(spacing: 10) {
                        ForEach(0..<UserProfile.colorCount,
                                id: \.self) { index in
                            Button { colorIndex = index } label: {
                                Circle()
                                    .fill(AvatarPalette
                                        .gradient(for: index))
                                    .frame(width: 30, height: 30)
                                    .overlay {
                                        if index == colorIndex {
                                            Image(systemName:
                                                "checkmark")
                                                .font(.caption
                                                    .weight(.bold))
                                                .foregroundStyle(
                                                    .white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(
                                "Group colour \(index + 1)")
                        }
                    }
                }
                Section("Add people nearby") {
                    if people.isEmpty {
                        Text("No one nearby yet. Open PlaneChat on other devices in Bluetooth range.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(people) { peer in
                        Button {
                            if selected.contains(peer.id) {
                                selected.remove(peer.id)
                            } else {
                                selected.insert(peer.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(
                                    name: peer.name,
                                    colorIndex: peer
                                        .resolvedAvatarColorIndex,
                                    size: 40,
                                    isPrivate: peer.isPrivate,
                                    photoData:
                                        peer.avatarPhotoData)
                                VStack(alignment: .leading,
                                       spacing: 1) {
                                    Text(peer.name)
                                        .foregroundStyle(.primary)
                                    Text(peer.isConnected
                                         ? "Nearby now"
                                         : "Not in range")
                                        .font(.caption)
                                        .foregroundStyle(
                                            .secondary)
                                }
                                Spacer()
                                Image(systemName:
                                    selected.contains(peer.id)
                                    ? "checkmark.circle.fill"
                                    : "circle")
                                    .foregroundStyle(
                                        selected.contains(peer.id)
                                        ? Theme.blue : .secondary)
                                    .font(.title3)
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    Text("Group messages are sent to each member over Bluetooth. Everyone needs the updated app; older versions won't see the group.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("New Group")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        if model.createGroup(
                            name: name,
                            colorIndex: colorIndex,
                            memberIDs: Array(selected)) != nil {
                            dismiss()
                        }
                    }
                    .disabled(name.trimmingCharacters(
                        in: .whitespaces).isEmpty
                        || selected.isEmpty)
                }
            }
        }
    }
}

// MARK: Group details

struct GroupDetailsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var peer: Peer
    @State private var showAddMembers = false
    @State private var editingName = false
    @State private var draftName = ""
    private var group: GroupChat? { model.group(for: peer.id) }
    var body: some View {
        NavigationStack {
            Form {
                if let group {
                    Section {
                        VStack(spacing: 8) {
                            AvatarView(name: group.name,
                                       colorIndex:
                                           group.colorIndex,
                                       size: 76)
                            Text(group.name)
                                .font(.title3.weight(.semibold))
                            Text("\(group.memberIDs.count) members")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        Button("Rename Group") {
                            draftName = group.name
                            editingName = true
                        }
                        HStack(spacing: 10) {
                            ForEach(0..<UserProfile.colorCount,
                                    id: \.self) { index in
                                Button {
                                    model.updateGroup(
                                        group,
                                        colorIndex: index)
                                } label: {
                                    Circle()
                                        .fill(AvatarPalette
                                            .gradient(for: index))
                                        .frame(width: 28,
                                               height: 28)
                                        .overlay {
                                            if index
                                                == group
                                                    .colorIndex {
                                                Image(systemName:
                                                    "checkmark")
                                                    .font(.caption2
                                                        .weight(
                                                            .bold))
                                                    .foregroundStyle(
                                                        .white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Section("Members") {
                        ForEach(group.memberIDs, id: \.self) {
                            memberID in
                            memberRow(group: group,
                                      memberID: memberID)
                        }
                        Button {
                            showAddMembers = true
                        } label: {
                            Label("Add Members",
                                  systemImage:
                                      "person.badge.plus")
                        }
                    }
                    Section("Conversation") {
                        Toggle(isOn: Binding(
                            get: { model.mutedPeerIDs
                                .contains(peer.id) },
                            set: { _ in model.toggleMuted(
                                peerID: peer.id) })) {
                            Label("Mute notifications",
                                  systemImage: "bell.slash")
                        }
                        Button(model.pinnedPeerIDs
                               .contains(peer.id)
                               ? "Unpin Conversation"
                               : "Pin Conversation") {
                            model.togglePinned(peerID: peer.id)
                        }
                        Button(model.archivedPeerIDs
                               .contains(peer.id)
                               ? "Unarchive" : "Archive") {
                            model.toggleArchived(
                                peerID: peer.id)
                            dismiss()
                        }
                        ShareLink(item:
                            model.exportChat(peer: peer)) {
                            Label("Export Chat",
                                  systemImage:
                                      "square.and.arrow.up")
                        }
                        Button {
                            if model.isChatLockEnabled(peer.id) {
                                if !model.isChatLocked(peer.id) {
                                    model.removeChatLock(
                                        peerID: peer.id)
                                } else {
                                    Task { @MainActor in
                                        if await
                                            ChatLockAuthenticator
                                            .authenticate(reason:
                                                "Remove the lock from this group") {
                                            model.removeChatLock(
                                                peerID: peer.id)
                                        }
                                    }
                                }
                            } else {
                                model.lockChat(peerID: peer.id)
                            }
                            dismiss()
                        } label: {
                            Label(model.isChatLockEnabled(peer.id)
                                  ? "Remove Lock" : "Lock Chat",
                                  systemImage:
                                      model.isChatLockEnabled(
                                          peer.id)
                                      ? "lock.open" : "lock.fill")
                        }
                        Button("Clear Chat", role: .destructive) {
                            model.clearChat(peerID: peer.id)
                            dismiss()
                        }
                    }
                    Section {
                        Button("Leave Group",
                               role: .destructive) {
                            model.leaveGroup(group)
                            dismiss()
                        }
                    }
                } else {
                    Text("This group is no longer available.")
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.groupedBackground)
            .navigationTitle(peer.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Rename Group", isPresented: $editingName) {
                TextField("Group name", text: $draftName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    if let group {
                        model.updateGroup(group,
                                          name: draftName)
                    }
                }
            }
            .sheet(isPresented: $showAddMembers) {
                if let group {
                    AddMembersView(group: group)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, idealWidth: 440,
               minHeight: 440, idealHeight: 560)
        #endif
    }
    @ViewBuilder
    private func memberRow(group: GroupChat,
                           memberID: String) -> some View {
        let isSelf = memberID == model.deviceID
        let member = model.peers.first { $0.id == memberID }
        HStack(spacing: 12) {
            AvatarView(name: isSelf ? model.profile.name
                       : (member?.name ?? "?"),
                       colorIndex: isSelf
                           ? model.profile.colorIndex
                           : (member?
                               .resolvedAvatarColorIndex ?? 0),
                       size: 40,
                       photoData: isSelf
                           ? model.profile.photoData
                           : member?.avatarPhotoData)
            VStack(alignment: .leading, spacing: 1) {
                Text(isSelf ? "\(model.profile.name) (you)"
                     : (member?.name ?? "Unknown member"))
                Text(memberID == group.creatorID
                     ? "Creator"
                     : (member?.isConnected == true
                        ? "Nearby now" : "Member"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !isSelf {
                Menu {
                    if model.isBlocked(memberID) {
                        Button("Unblock") {
                            model.unblock(peerID: memberID)
                        }
                    } else {
                        Button("Block Member",
                               role: .destructive) {
                            model.block(peerID: memberID)
                        }
                    }
                    if group.creatorID == model.deviceID {
                        Button("Remove from Group",
                               role: .destructive) {
                            model.removeGroupMember(
                                group, memberID: memberID)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                        .frame(width: Theme.tap,
                               height: Theme.tap)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Member actions")
            }
        }
        .frame(minHeight: 52)
    }
}

struct AddMembersView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var group: GroupChat
    @State private var selected: Set<String> = []
    private var candidates: [Peer] {
        model.peers.filter {
            !$0.isGroup && !model.isBlocked($0.id)
                && !group.memberIDs.contains($0.id)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if candidates.isEmpty {
                    Text("No one else nearby to add.")
                        .foregroundStyle(.secondary)
                }
                ForEach(candidates) { peer in
                    Button {
                        if selected.contains(peer.id) {
                            selected.remove(peer.id)
                        } else {
                            selected.insert(peer.id)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(
                                name: peer.name,
                                colorIndex: peer
                                    .resolvedAvatarColorIndex,
                                size: 40,
                                photoData: peer.avatarPhotoData)
                            Text(peer.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName:
                                selected.contains(peer.id)
                                ? "checkmark.circle.fill"
                                : "circle")
                                .foregroundStyle(
                                    selected.contains(peer.id)
                                    ? Theme.blue : .secondary)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Add Members")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.updateGroup(
                            group,
                            addMemberIDs: Array(selected))
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}

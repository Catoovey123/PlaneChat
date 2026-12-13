import SwiftUI
import UniformTypeIdentifiers
import PlaneChatCore
#if os(iOS)
import PhotosUI
import UIKit
#else
import AppKit
#endif

/// Apple Messages vibe: SF typography (the system font everywhere),
/// iMessage blue bubbles, Liquid Glass materials, minimal chrome and
/// Apple spacing. Deployment targets are iOS 17 / macOS 14, so the
/// glass is built from .ultraThinMaterial + hairline highlights rather
/// than the iOS 26 glassEffect API, which older SDKs cannot compile.
enum Theme {
    /// iMessage blue.
    static let blue = Color(red: 0.0, green: 0.478, blue: 1.0)
    /// Alias kept for MediaHandoffView.
    static let sky = blue
    static let accent = LinearGradient(
        colors: [Color(red: 0.0, green: 0.478, blue: 1.0),
                 Color(red: 0.35, green: 0.34, blue: 0.84)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Minimum hit target (Apple HIG).
    static let tap: CGFloat = 44
    /// Reading-column cap for Mac / landscape; never binds at 390pt.
    static let column: CGFloat = 760
    static var background: Color {
        #if os(iOS)
        Color(uiColor: .systemBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
    static var groupedBackground: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
    static var cardBackground: Color {
        #if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
    /// Incoming iMessage bubble grey, adapts to light/dark.
    static let incomingBubble = Color.secondary.opacity(0.16)
}

/// Avatar palette: Apple system colours, indexed by
/// UserProfile.colorIndex (0..<8) so the choice travels in hello.
enum AvatarPalette {
    static let gradients: [LinearGradient] = [
        gradient(0.0, 0.478, 1.0, 0.35, 0.34, 0.84),   // blue
        gradient(0.69, 0.32, 0.87, 0.35, 0.34, 0.84),  // purple
        gradient(1.0, 0.18, 0.33, 0.69, 0.32, 0.87),   // pink
        gradient(1.0, 0.58, 0.0, 1.0, 0.23, 0.19),     // orange
        gradient(0.20, 0.78, 0.35, 0.0, 0.78, 0.75),   // green
        gradient(0.0, 0.78, 0.75, 0.0, 0.48, 1.0),     // teal
        gradient(0.35, 0.34, 0.84, 0.69, 0.32, 0.87),  // indigo
        gradient(1.0, 0.23, 0.19, 1.0, 0.58, 0.0),     // red
    ]
    private static func gradient(_ r1: Double, _ g1: Double, _ b1: Double,
                                 _ r2: Double, _ g2: Double, _ b2: Double) -> LinearGradient {
        LinearGradient(colors: [Color(red: r1, green: g1, blue: b1),
                                Color(red: r2, green: g2, blue: b2)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static func gradient(for index: Int) -> LinearGradient {
        gradients[UserProfile.clampedColorIndex(index)]
    }
}

/// Initials avatar, Messages/AirDrop style. Private peers get a small
/// lock badge; open peers get nothing — tap and message.
struct AvatarView: View {
    var name: String
    var colorIndex: Int
    var size: CGFloat = 44
    var isPrivate: Bool = false
    var body: some View {
        Circle()
            .fill(AvatarPalette.gradient(for: colorIndex))
            .frame(width: size, height: size)
            .overlay(
                Text(UserProfile.initials(for: name))
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .overlay(alignment: .bottomTrailing) {
                if isPrivate {
                    Image(systemName: "lock.fill")
                        .font(.system(size: max(8, size * 0.20), weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: size * 0.36, height: size * 0.36)
                        .background(Theme.background, in: Circle())
                        .offset(x: size * 0.05, y: size * 0.05)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Liquid Glass surface: ultra-thin material, bright hairline edge,
/// soft shadow. Used for sheets, cards and the composer.
struct GlassBackground: View {
    var cornerRadius: CGFloat = 24
    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(0.55),
                                                Color.white.opacity(0.10)],
                                       startPoint: .topLeading,
                                       endPoint: .bottomTrailing),
                        lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 18, y: 6)
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Group {
            if model.profile.privateMode && model.hasPrivateKey && !model.isUnlocked {
                UnlockView()
            } else {
                NearbyView()
            }
        }
        #if os(macOS)
        .frame(minWidth: 680, idealWidth: 920, maxWidth: .infinity,
               minHeight: 520, idealHeight: 640, maxHeight: .infinity)
        #else
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
        // First open: two-step Liquid Glass onboarding over Nearby —
        // (1) username/colour/private key, (2) Bluetooth permission
        // and connect. Not dismissible; finishing step 2 flips
        // needsOnboarding, which is what actually closes it, landing
        // on the clean AirDrop-style Nearby.
        .sheet(isPresented: Binding(get: { model.needsOnboarding },
                                    set: { _ in })) {
            OnboardingView(initialStep: model.onboardingStep)
        }
    }
}

/// First-open onboarding, two steps in one Liquid Glass sheet.
/// Resumes at the Bluetooth step if the app was killed after the
/// profile was saved (model.onboardingStep).
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @State private var step: OnboardingStep
    init(initialStep: OnboardingStep) {
        _step = State(initialValue: initialStep)
    }
    var body: some View {
        Group {
            if step == .bluetooth {
                BluetoothOnboardingView()
                    .transition(.move(edge: .trailing)
                        .combined(with: .opacity))
            } else {
                ProfileEditorView(initial: model.profile,
                                  isOnboarding: true,
                                  hasPrivateKey: model.hasPrivateKey) {
                    withAnimation(.spring(response: 0.5,
                                          dampingFraction: 0.85)) {
                        step = .bluetooth
                    }
                }
                .transition(.move(edge: .leading)
                    .combined(with: .opacity))
            }
        }
    }
}

/// Step dots + "Step n of 2", Apple setup-screen style.
struct OnboardingStepHeader: View {
    var step: Int
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                ForEach(1...2, id: \.self) { i in
                    Capsule()
                        .fill(i == step ? Theme.blue
                                        : Color.secondary.opacity(0.30))
                        .frame(width: i == step ? 26 : 8, height: 8)
                }
            }
            Text("Step \(step) of 2")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(step) of 2")
    }
}

/// Onboarding step 2: pairing/Bluetooth permission/connect. There is
/// no pairing code to type — nearby PlaneChat devices find and
/// connect to each other automatically over Bluetooth LE once
/// permission is allowed. The private 5-digit code (if chosen in
/// step 1) is a separate message gate, not pairing.
struct BluetoothOnboardingView: View {
    @EnvironmentObject var model: AppModel
    @State private var attempted = false
    private var denied: Bool {
        model.bluetoothStatus.contains("permission denied")
    }
    var body: some View {
        ZStack {
            Theme.groupedBackground.ignoresSafeArea()
            Circle().fill(Theme.blue.opacity(0.30))
                .frame(width: 280, height: 280).blur(radius: 70)
                .offset(x: 120, y: -260)
            Circle().fill(Color(red: 0.20, green: 0.78, blue: 0.35)
                            .opacity(0.24))
                .frame(width: 260, height: 260).blur(radius: 70)
                .offset(x: -130, y: 280)
            ScrollView {
                VStack(spacing: 22) {
                    OnboardingStepHeader(step: 2)
                        .frame(height: Theme.tap)
                    ZStack {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.18),
                                          lineWidth: 1)
                            .frame(width: 150, height: 150)
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.18),
                                          lineWidth: 1)
                            .frame(width: 104, height: 104)
                        AvatarView(name: model.profile.name,
                                   colorIndex: model.profile.colorIndex,
                                   size: 76,
                                   isPrivate: model.profile.privateMode)
                            .shadow(color: Color.black.opacity(0.18),
                                    radius: 16, y: 8)
                    }
                    .frame(height: 160)
                    VStack(spacing: 6) {
                        Text("Connect over Bluetooth")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text("PlaneChat finds people nearby and connects automatically — no pairing code, no account, no internet.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    VStack(alignment: .leading, spacing: 14) {
                        onboardingRow(
                            icon: "antenna.radiowaves.left.and.right",
                            title: "You appear as \(model.profile.name)",
                            detail: model.profile.privateMode
                                ? "Private mode is on: people need your 5-digit code before they can message you."
                                : "Anyone nearby with PlaneChat can tap your name and message you, no code needed.")
                        onboardingRow(
                            icon: "person.2.wave.2",
                            title: "No pairing step",
                            detail: "Keep PlaneChat open on both devices in Bluetooth range and you'll pop into each other's Nearby, AirDrop-style.")
                        onboardingRow(
                            icon: "lock.shield",
                            title: "Nothing leaves the room",
                            detail: "Messages travel device-to-device over Bluetooth. There is no server to sign in to.")
                    }
                    .padding(18)
                    .frame(maxWidth: 420, alignment: .leading)
                    .background(GlassBackground(cornerRadius: 22))
                    HStack(spacing: 7) {
                        Circle()
                            .fill(model.bluetoothStatus == "Bluetooth on"
                                  ? Color.green : Theme.blue)
                            .frame(width: 8, height: 8)
                        Text(model.bluetoothStatus)
                            .font(.footnote.weight(.medium))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(
                        Color.white.opacity(0.35), lineWidth: 1))
                    VStack(spacing: 10) {
                        Button {
                            attempted = true
                            model.connectBluetooth()
                        } label: {
                            Text(attempted
                                 ? "Try connecting again"
                                 : "Allow Bluetooth & connect")
                                .font(.headline).foregroundStyle(.white)
                                .frame(maxWidth: 420, minHeight: 52)
                                .background(Theme.blue, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        if denied {
                            Button("Open Settings to allow Bluetooth") {
                                openBluetoothSettings()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.blue)
                            .frame(minHeight: Theme.tap)
                        }
                        Button {
                            model.finishOnboarding()
                        } label: {
                            Text(attempted
                                 ? "See who's nearby" : "Not now")
                                .font(.headline)
                                .foregroundStyle(attempted
                                                 ? Theme.blue : .secondary)
                                .frame(maxWidth: 420, minHeight: 48)
                        }
                        .buttonStyle(.plain)
                        if !attempted {
                            Text("You can connect later from Settings — or next time you open PlaneChat.")
                                .font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .interactiveDismissDisabled(true)
        #if os(iOS)
        .presentationDetents([.large])
        .presentationCornerRadius(32)
        .presentationDragIndicator(.hidden)
        .presentationBackground(.ultraThinMaterial)
        #else
        .frame(minWidth: 460, idealWidth: 540,
               minHeight: 600, idealHeight: 680)
        #endif
    }

    private func onboardingRow(icon: String, title: String,
                               detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.blue)
                .frame(width: 34, height: 34)
                .background(Theme.blue.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func openBluetoothSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #else
        if let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

/// Username choosing / profile editing. Same sheet for onboarding
/// step 1 and from Settings: name, avatar initials + colour, private
/// mode with an optional 5-digit key.
struct ProfileEditorView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var isOnboarding: Bool
    var hasPrivateKey: Bool
    /// Onboarding only: called after saving step 1 so the sheet can
    /// advance to the Bluetooth step instead of dismissing.
    var onSaved: (() -> Void)?
    @State private var name: String
    @State private var colorIndex: Int
    @State private var privateMode: Bool
    @State private var key = ""
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    init(initial: UserProfile, isOnboarding: Bool, hasPrivateKey: Bool,
         onSaved: (() -> Void)? = nil) {
        self.isOnboarding = isOnboarding
        self.hasPrivateKey = hasPrivateKey
        self.onSaved = onSaved
        _name = State(initialValue: initial.name)
        _colorIndex = State(initialValue: initial.colorIndex)
        _privateMode = State(initialValue: initial.privateMode)
    }

    private var canSave: Bool {
        !UserProfile.normalizedName(name).isEmpty
            && (!privateMode || key.count == 5
                || (key.isEmpty && hasPrivateKey))
    }

    var body: some View {
        ZStack {
            // Soft colour wash behind the glass, like an Apple setup
            // screen. Pure decoration, blurred well past recognition.
            Theme.groupedBackground.ignoresSafeArea()
            Circle().fill(Theme.blue.opacity(0.30))
                .frame(width: 280, height: 280).blur(radius: 70)
                .offset(x: -120, y: -260)
            Circle().fill(Color(red: 0.69, green: 0.32, blue: 0.87).opacity(0.26))
                .frame(width: 260, height: 260).blur(radius: 70)
                .offset(x: 130, y: 280)

            ScrollView {
                VStack(spacing: 22) {
                    HStack {
                        Spacer()
                        if !isOnboarding {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 32, height: 32)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .frame(width: Theme.tap, height: Theme.tap)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cancel")
                        }
                    }
                    .frame(height: Theme.tap)

                    AvatarView(name: name, colorIndex: colorIndex, size: 92,
                               isPrivate: privateMode)
                        .shadow(color: Color.black.opacity(0.18), radius: 16, y: 8)
                        .animation(.spring(response: 0.45, dampingFraction: 0.65),
                                   value: colorIndex)
                        .animation(.spring(response: 0.45, dampingFraction: 0.65),
                                   value: privateMode)

                    if isOnboarding {
                        OnboardingStepHeader(step: 1)
                    }
                    VStack(spacing: 6) {
                        Text(isOnboarding ? "Choose your name" : "Your profile")
                            .font(.title.bold())
                        Text("This is how people nearby see you. No account, no server — just Bluetooth.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)

                    VStack(spacing: 18) {
                        TextField("Your name", text: $name)
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.center)
                            .textFieldStyle(.plain)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            #if os(iOS)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            #endif
                            .padding(.horizontal, 18)
                            .frame(minHeight: 54)
                            .background(GlassBackground(cornerRadius: 18))
                            .onChange(of: name) { _, value in
                                if value.count > UserProfile.maxNameLength {
                                    name = String(value.prefix(UserProfile.maxNameLength))
                                }
                                error = nil
                            }

                        VStack(spacing: 10) {
                            Text("Avatar colour")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // 8 swatches fit one row at 390pt (8 x 40).
                            LazyVGrid(columns: Array(
                                repeating: GridItem(.flexible(minimum: 36, maximum: 44),
                                                    spacing: 4),
                                count: UserProfile.colorCount), spacing: 4) {
                                ForEach(0..<UserProfile.colorCount, id: \.self) { index in
                                    Button {
                                        withAnimation(.spring(response: 0.4,
                                                              dampingFraction: 0.65)) {
                                            colorIndex = index
                                        }
                                    } label: {
                                        Circle()
                                            .fill(AvatarPalette.gradient(for: index))
                                            .frame(width: 34, height: 34)
                                            .overlay {
                                                if index == colorIndex {
                                                    Image(systemName: "checkmark")
                                                        .font(.footnote.weight(.bold))
                                                        .foregroundStyle(.white)
                                                }
                                            }
                                            .overlay {
                                                if index == colorIndex {
                                                    Circle().strokeBorder(
                                                        Color.primary.opacity(0.35),
                                                        lineWidth: 2)
                                                        .frame(width: 40, height: 40)
                                                }
                                            }
                                            .frame(minWidth: 40, minHeight: Theme.tap)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Avatar colour \(index + 1)")
                                    .accessibilityAddTraits(
                                        index == colorIndex ? [.isSelected] : [])
                                }
                            }
                        }

                        VStack(spacing: 12) {
                            Toggle(isOn: $privateMode.animation(
                                .spring(response: 0.4, dampingFraction: 0.8))) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Private mode").font(.body.weight(.medium))
                                    Text(privateMode
                                         ? "People need your 5-digit code to message you."
                                         : "Anyone nearby can tap your name and message you.")
                                        .font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .tint(Theme.blue)
                            .frame(minHeight: Theme.tap)

                            if privateMode {
                                SecureField(hasPrivateKey
                                            ? "New 5-digit code (optional)"
                                            : "5-digit code",
                                            text: $key)
                                    .font(.title3.monospaced().weight(.semibold))
                                    .multilineTextAlignment(.center)
                                    .textFieldStyle(.plain)
                                    #if os(iOS)
                                    .keyboardType(.numberPad)
                                    #endif
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 52)
                                    .background(GlassBackground(cornerRadius: 16))
                                    .onChange(of: key) { _, value in
                                        let digits = String(
                                            value.filter { $0.isNumber && $0.isASCII }
                                                .prefix(5))
                                        if digits != value { key = digits }
                                        error = nil
                                    }
                                Text(hasPrivateKey
                                     ? "Leave blank to keep your current code. A new code locks out the old one immediately."
                                     : "Share it in person. Five digits is a casual gate, not strong encryption — don't reuse an important PIN.")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16)
                        .background(GlassBackground(cornerRadius: 20))
                    }
                    .frame(maxWidth: 420)

                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    Button(action: save) {
                        Text(isOnboarding ? "Continue" : "Save")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: 420, minHeight: 52)
                            .background(Theme.blue, in: Capsule())
                            .opacity(canSave ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .interactiveDismissDisabled(isOnboarding)
        #if os(iOS)
        .presentationDetents([.large])
        .presentationCornerRadius(32)
        .presentationDragIndicator(isOnboarding ? .hidden : .visible)
        .presentationBackground(.ultraThinMaterial)
        #else
        .frame(minWidth: 460, idealWidth: 540, minHeight: 600, idealHeight: 680)
        #endif
        .onAppear {
            if isOnboarding && name.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    nameFocused = true
                }
            }
        }
    }

    private func save() {
        let ok = model.saveProfile(name: name, colorIndex: colorIndex,
                                   privateMode: privateMode,
                                   newKey: key.isEmpty ? nil : key)
        if ok {
            if isOnboarding, let onSaved {
                onSaved()
            } else {
                dismiss()
            }
        } else {
            error = privateMode && key.count != 5 && !hasPrivateKey
                ? "Choose a 5-digit code, or turn private mode off."
                : "Enter a name to continue."
        }
    }
}

/// Five dots + numeric pad, for unlocking a private profile.
struct KeyPadView: View {
    var title: String
    var subtitle: String
    var confirmTitle: String
    var avatarName: String?
    var avatarColorIndex: Int = 0
    var onConfirm: (String) -> Bool
    @State private var entry = ""
    @State private var shake = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let avatarName {
                    AvatarView(name: avatarName, colorIndex: avatarColorIndex,
                               size: 76, isPrivate: true)
                        .shadow(color: Color.black.opacity(0.16), radius: 14, y: 6)
                } else {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                VStack(spacing: 6) {
                    Text(title).font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 340)
                }
                HStack(spacing: 14) {
                    ForEach(0..<5, id: \.self) { i in
                        Circle()
                            .fill(i < entry.count ? AnyShapeStyle(Theme.blue)
                                                  : AnyShapeStyle(Color.secondary.opacity(0.25)))
                            .frame(width: 14, height: 14)
                    }
                }
                .offset(x: shake ? -8 : 0)
                .animation(.default.repeatCount(3, autoreverses: true).speed(6),
                           value: shake)
                Text(error ?? " ").font(.footnote).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: Array(
                    repeating: GridItem(.flexible(minimum: Theme.tap, maximum: 80),
                                        spacing: 16),
                    count: 3), spacing: 14) {
                    ForEach(1...9, id: \.self) { digit in digitButton("\(digit)") }
                    Color.clear.frame(minHeight: 72)
                    digitButton("0")
                    Button {
                        if !entry.isEmpty { entry.removeLast() }
                    } label: {
                        Image(systemName: "delete.left").font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete last digit")
                }
                .frame(maxWidth: 272)
                Button {
                    if !onConfirm(entry) {
                        error = "That code didn't work. Check it and try again."
                        entry = ""
                        shake.toggle()
                    }
                } label: {
                    Text(confirmTitle).font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: 320, minHeight: 52)
                        .background(Theme.blue, in: Capsule())
                        .opacity(entry.count == 5 ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(entry.count != 5)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.groupedBackground)
    }

    private func digitButton(_ digit: String) -> some View {
        Button {
            if entry.count < 5 { entry += digit; error = nil }
        } label: {
            Text(digit).font(.title.weight(.medium))
                .frame(width: 72, height: 72)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.35),
                                               lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct UnlockView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            KeyPadView(
                title: model.profile.name.isEmpty ? "Welcome back"
                                                  : "Hi, \(model.profile.name)",
                subtitle: model.lockWait > 0
                    ? "Too many wrong tries. Wait \(Int(model.lockWait))s and try again."
                    : "Enter your 5-digit code to unlock PlaneChat.",
                confirmTitle: "Unlock",
                avatarName: model.profile.name,
                avatarColorIndex: model.profile.colorIndex) {
                model.unlock(with: $0)
            }
            Text("Five digits is a casual lock, not strong encryption. Don't reuse an important PIN.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 340)
                .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .background(Theme.groupedBackground)
    }
}

/// AirDrop-style discovery: searching radar with your own avatar at
/// the centre, nearby people popping in as avatar circles. Open
/// peers are tap-and-message; private peers carry a lock badge and
/// ask for their code in the chat.
struct NearbyView: View {
    @EnvironmentObject var model: AppModel
    @State private var showSettings = false

    private var sortedPeers: [Peer] {
        model.peers.sorted {
            if $0.isConnected != $1.isConnected { return $0.isConnected }
            if ($0.rssi ?? -999) != ($1.rssi ?? -999) {
                return ($0.rssi ?? -999) > ($1.rssi ?? -999)
            }
            return $0.lastSeen > $1.lastSeen
        }
    }
    /// In range now, or seen in the last two minutes.
    private var nearbyPeers: [Peer] {
        sortedPeers.filter {
            $0.isConnected || $0.lastSeen > Date().addingTimeInterval(-120)
        }
    }
    private var recentPeers: [Peer] {
        let nearbyIDs = Set(nearbyPeers.map(\.id))
        return sortedPeers.filter { !nearbyIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 26) {
                    RadarCard()
                    if nearbyPeers.isEmpty {
                        VStack(spacing: 6) {
                            Text("No one nearby yet")
                                .font(.title3.weight(.semibold))
                            Text("Open PlaneChat on another phone or Mac in Bluetooth range. They'll pop in here — tap a name to message, no code needed unless they show a lock.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: 360)
                        .padding(.horizontal, 12)
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("People nearby")
                                .font(.title3.weight(.semibold))
                            // 3 across at 390pt, more on Mac/landscape.
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92,
                                                                   maximum: 112),
                                                         spacing: 16)],
                                      spacing: 22) {
                                ForEach(nearbyPeers) { peer in
                                    NavigationLink(value: peer.id) {
                                        NearbyPeerCell(peer: peer)
                                    }
                                    .buttonStyle(.plain)
                                    .transition(.scale(scale: 0.35)
                                        .combined(with: .opacity))
                                }
                            }
                            .animation(.spring(response: 0.5,
                                               dampingFraction: 0.68),
                                       value: nearbyPeers.map(\.id))
                        }
                    }
                    if !recentPeers.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Recent")
                                .font(.title3.weight(.semibold))
                            VStack(spacing: 0) {
                                ForEach(recentPeers) { peer in
                                    NavigationLink(value: peer.id) {
                                        RecentPeerRow(peer: peer)
                                    }
                                    .buttonStyle(.plain)
                                    if peer.id != recentPeers.last?.id {
                                        Divider().padding(.leading, 72)
                                    }
                                }
                            }
                            .background(Theme.cardBackground,
                                        in: RoundedRectangle(cornerRadius: 20,
                                                             style: .continuous))
                        }
                    }
                }
                .frame(maxWidth: Theme.column)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(Theme.groupedBackground)
            .navigationTitle("Nearby")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .navigationDestination(for: String.self) { peerID in
                if let peer = model.peers.first(where: { $0.id == peerID }) {
                    ChatView(peer: peer)
                }
            }
            .toolbar {
                // Main stays clean AirDrop-style Nearby: the only
                // control is your avatar (profile/settings menu).
                // Profile, pairing/Bluetooth and private-key controls
                // all live behind it in Settings.
                ToolbarItem(placement: .primaryAction) {
                    // Own avatar, like the profile picture in Messages.
                    Button { showSettings = true } label: {
                        AvatarView(name: model.profile.name,
                                   colorIndex: model.profile.colorIndex,
                                   size: 34, isPrivate: model.profile.privateMode)
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(
                        "Settings: your profile, Bluetooth and private key")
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

/// Searching radar: concentric rings, a slow sweep, a pulse from your
/// avatar, and a glass status pill. Always on while Nearby is shown,
/// so "still looking" is never in doubt.
struct RadarCard: View {
    @EnvironmentObject var model: AppModel
    @State private var pulsing = false
    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                ForEach([64, 118, 172], id: \.self) { diameter in
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
                        .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                }
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let angle = context.date.timeIntervalSinceReferenceDate * 36
                    Circle()
                        .fill(AngularGradient(
                            colors: [Theme.blue.opacity(0.20),
                                     Theme.blue.opacity(0.0)],
                            center: .center,
                            startAngle: .degrees(0), endAngle: .degrees(90)))
                        .frame(width: 172, height: 172)
                        .rotationEffect(.degrees(
                            angle.truncatingRemainder(dividingBy: 360)))
                }
                Circle()
                    .strokeBorder(Theme.blue.opacity(pulsing ? 0 : 0.35),
                                  lineWidth: 2)
                    .frame(width: 76, height: 76)
                    .scaleEffect(pulsing ? 2.1 : 0.85)
                AvatarView(name: model.profile.name,
                           colorIndex: model.profile.colorIndex, size: 64,
                           isPrivate: model.profile.privateMode)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7),
                                                   lineWidth: 2))
                    .shadow(color: Color.black.opacity(0.16), radius: 12, y: 5)
            }
            .frame(height: 184)
            HStack(spacing: 7) {
                Circle().fill(Theme.blue)
                    .frame(width: 8, height: 8)
                    .opacity(pulsing ? 0.35 : 1)
                Text(model.bluetoothStatus == "Bluetooth on"
                     ? "Searching nearby" : model.bluetoothStatus)
                    .font(.footnote.weight(.medium))
                Text("·").foregroundStyle(.secondary)
                Text(model.profile.privateMode
                     ? "You appear as \(model.profile.name) · private"
                     : "You appear as \(model.profile.name)")
                    .font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35),
                                            lineWidth: 1))
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(GlassBackground(cornerRadius: 28))
        .onAppear {
            withAnimation(.easeOut(duration: 2.0)
                .repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Searching for people nearby. \(model.bluetoothStatus). You appear as \(model.profile.name).")
    }
}

struct NearbyPeerCell: View {
    var peer: Peer
    var body: some View {
        VStack(spacing: 7) {
            AvatarView(name: peer.name,
                       colorIndex: peer.resolvedAvatarColorIndex, size: 68,
                       isPrivate: peer.isPrivate)
                .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
            Text(peer.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity)
            HStack(spacing: 4) {
                if peer.isPrivate {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                    Text("Private")
                } else {
                    SignalBars(rssi: peer.rssi)
                    Text(signalLabel)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 6)
        .frame(minHeight: Theme.tap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(peer.isPrivate
            ? "\(peer.name), private, code needed to message"
            : "\(peer.name), \(signalLabel), tap to message")
    }
    /// RSSI to plain words; the dBm number means nothing on a plane.
    private var signalLabel: String {
        guard peer.isConnected else { return "Just seen" }
        guard let rssi = peer.rssi else { return "In range" }
        switch rssi {
        case -50...: return "Very close"
        case -65...: return "Nearby"
        case -80...: return "In range"
        default: return "Far"
        }
    }
}

struct SignalBars: View {
    var rssi: Int?
    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { i in
                Capsule()
                    .fill(i < filled ? Color.secondary
                                     : Color.secondary.opacity(0.25))
                    .frame(width: 3, height: CGFloat(4 + i * 2))
            }
        }
        .accessibilityHidden(true)
    }
    private var filled: Int {
        guard let rssi else { return 2 }
        switch rssi {
        case -50...: return 4
        case -65...: return 3
        case -80...: return 2
        default: return 1
        }
    }
}

struct RecentPeerRow: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: peer.name,
                       colorIndex: peer.resolvedAvatarColorIndex, size: 48,
                       isPrivate: peer.isPrivate)
            VStack(alignment: .leading, spacing: 2) {
                Text(peer.name).font(.body.weight(.semibold))
                    .lineLimit(1).truncationMode(.tail)
                Text(preview).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(peer.lastSeen.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }
    private var preview: String {
        if let last = model.messages(for: peer.id).last {
            return (last.outgoing ? "You: " : "") + last.text
        }
        return peer.isPrivate ? "Private · code needed" : peer.platform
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

    private var thread: [ChatMessage] { model.messages(for: peer.id) }
    private var lastOutgoingID: String? {
        thread.last(where: { $0.outgoing })?.id
    }
    private var statusLine: String {
        if peer.isPrivate {
            return model.canMessage(peer) ? "Private · code accepted"
                                          : "Private · code needed"
        }
        return peer.isConnected ? "Nearby · no code needed"
                                : "Last seen \(peer.lastSeen.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    if thread.isEmpty {
                        VStack(spacing: 10) {
                            AvatarView(name: peer.name,
                                       colorIndex: peer.resolvedAvatarColorIndex,
                                       size: 72, isPrivate: peer.isPrivate)
                            Text(peer.name).font(.title3.weight(.semibold))
                            Text(peer.isPrivate
                                 ? "Private mode is on. Enter their code below to start chatting."
                                 : "Say hello — messages travel straight over Bluetooth.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: 320)
                        .padding(.vertical, 36)
                    }
                    ForEach(thread) { message in
                        MessageBubble(message: message,
                                      showState: message.id == lastOutgoingID)
                            .id(message.id)
                            .transition(.scale(scale: 0.85, anchor: .bottom)
                                .combined(with: .opacity))
                    }
                }
                .frame(maxWidth: Theme.column)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .animation(.spring(response: 0.4, dampingFraction: 0.8),
                           value: thread.count)
            }
            .defaultScrollAnchor(.bottom)
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onChange(of: thread.count) { _, _ in
                if let last = thread.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .background(Theme.background)
        // Messages-style contact header in glass.
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    AvatarView(name: peer.name,
                               colorIndex: peer.resolvedAvatarColorIndex,
                               size: 38, isPrivate: peer.isPrivate)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(peer.name).font(.headline)
                            .lineLimit(1).truncationMode(.tail)
                        Text(statusLine).font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 8)
                    if let rssi = peer.rssi, peer.isConnected {
                        SignalBars(rssi: rssi)
                    }
                }
                .frame(maxWidth: Theme.column)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16).padding(.vertical, 8)
                Divider()
            }
            .background(.ultraThinMaterial)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.canMessage(peer) {
                composer
            } else {
                PrivateGateCard(peer: peer)
            }
        }
        // Name/avatar live in the glass header above; no duplicate
        // navigation title (Messages-style minimal chrome).
        .navigationTitle("")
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

    /// iMessage composer: glass capsule field, grey + for media,
    /// blue arrow disc to send.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button(action: attachTapped) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Color.secondary.opacity(0.14), in: Circle())
                    .frame(width: Theme.tap, height: Theme.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Attach photo or video for AirDrop")
            TextField("Message", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .frame(minHeight: 38)
                .background(GlassBackground(cornerRadius: 20))
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.blue, in: Circle())
                    .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty
                             ? 0.35 : 1)
                    .frame(width: Theme.tap, height: Theme.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel("Send message")
        }
        .frame(maxWidth: Theme.column)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.top, 8).padding(.bottom, 8)
        .background(.ultraThinMaterial)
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

/// Composer replacement for a private peer: enter their 5-digit code,
/// we prove it over Bluetooth (AUTH) and only unlock on their ok.
struct PrivateGateCard: View {
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var code = ""
    private var checking: Bool { model.pendingAuthPeerID == peer.id }
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                Text("\(peer.name) is in private mode")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
            }
            Text("Ask them for their 5-digit code. It is proved over Bluetooth and never sent or stored.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                SecureField("5-digit code", text: $code)
                    .font(.title3.monospaced().weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .background(GlassBackground(cornerRadius: 16))
                    .onChange(of: code) { _, value in
                        let digits = String(
                            value.filter { $0.isNumber && $0.isASCII }.prefix(5))
                        if digits != value { code = digits }
                    }
                    .onSubmit(submit)
                Button(action: submit) {
                    Group {
                        if checking {
                            ProgressView()
                        } else {
                            Text("Unlock").font(.headline)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 96, minHeight: 50)
                    .background(Theme.blue, in: Capsule())
                    .opacity(code.count == 5 && !checking ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(code.count != 5 || checking)
            }
            if let feedback = model.authFeedback[peer.id] {
                Text(feedback).font(.footnote).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: Theme.column)
        .frame(maxWidth: .infinity)
        .background(GlassBackground(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }
    private func submit() {
        model.submitPeerCode(code, for: peer)
    }
}

/// iMessage bubble: blue for you, grey for them, tight corner on the
/// tail side, delivery state only under your newest message.
struct MessageBubble: View {
    var message: ChatMessage
    var showState: Bool = true
    var body: some View {
        HStack {
            if message.outgoing { Spacer(minLength: 64) }
            VStack(alignment: message.outgoing ? .trailing : .leading,
                   spacing: 3) {
                Text(message.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(
                        message.outgoing ? AnyShapeStyle(Theme.blue)
                                         : AnyShapeStyle(Theme.incomingBubble),
                        in: UnevenRoundedRectangle(
                            cornerRadii: RectangleCornerRadii(
                                topLeading: 18,
                                bottomLeading: message.outgoing ? 18 : 5,
                                bottomTrailing: message.outgoing ? 5 : 18,
                                topTrailing: 18),
                            style: .continuous))
                    .foregroundStyle(message.outgoing ? .white : .primary)
                if message.outgoing && showState {
                    Text(label(for: message.state))
                        .font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !message.outgoing { Spacer(minLength: 64) }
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
    @State private var editingProfile = false
    @State private var confirmWipe = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { editingProfile = true } label: {
                        HStack(spacing: 14) {
                            AvatarView(name: model.profile.name,
                                       colorIndex: model.profile.colorIndex,
                                       size: 56,
                                       isPrivate: model.profile.privateMode)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.profile.name)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1).truncationMode(.tail)
                                Text(model.profile.privateMode
                                     ? "Private mode on · edit name, colour or code"
                                     : "Open to people nearby · edit name or colour")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 68)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Section("Bluetooth & pairing") {
                    LabeledContent("Bluetooth", value: model.bluetoothStatus)
                    Button("Connect / restart Bluetooth") {
                        model.connectBluetooth()
                    }
                    .frame(minHeight: Theme.tap)
                    Text("No pairing code: nearby PlaneChat devices find and connect to each other automatically over Bluetooth LE. Keep the app open on both devices — a locked phone may disappear from Nearby.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Private mode") {
                    LabeledContent("Status",
                                   value: model.profile.privateMode
                                       ? "On — code needed to message you"
                                       : "Off — anyone nearby can message you")
                    if model.profile.privateMode, let code = model.shareCode {
                        LabeledContent("Share code", value: code)
                            .font(.caption.monospaced())
                    }
                    if model.profile.privateMode {
                        Button("Lock now") {
                            model.lock()
                            dismiss()
                        }
                        .frame(minHeight: Theme.tap)
                    }
                    Text("Turn private mode on or off, or change your code, in Edit profile above. A new code locks out the old one immediately — tell your group in person.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Honest limits") {
                    Text("Five digits is 100,000 combinations: a gate against nearby strangers, not strong encryption. Captured proofs can be brute-forced offline and chat text is plaintext on the radio. Your profile, chats and peers stored on this device are sealed with a separate strong device key in the Keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button("Erase everything", role: .destructive) {
                        confirmWipe = true
                    }
                    .frame(minHeight: Theme.tap)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.groupedBackground)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $editingProfile) {
                ProfileEditorView(initial: model.profile, isOnboarding: false,
                                  hasPrivateKey: model.hasPrivateKey)
            }
            .confirmationDialog("Erase your profile, all chats, peers and the private code?",
                                isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Erase everything", role: .destructive) {
                    // Let this sheet finish dismissing before the
                    // first-open profile sheet presents over Nearby.
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        model.wipeEverything()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 560, minHeight: 520, idealHeight: 640)
        #endif
    }
}

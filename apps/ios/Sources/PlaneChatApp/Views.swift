import SwiftUI
#if os(iOS)
private let leadingPlacement: ToolbarItemPlacement = .topBarLeading
private let trailingPlacement: ToolbarItemPlacement = .topBarTrailing
#else
private let leadingPlacement: ToolbarItemPlacement = .navigation
private let trailingPlacement: ToolbarItemPlacement = .primaryAction
#endif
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
    /// Messages blue: #007AFF light, #0A84FF dark.
    static var blue: Color { dynamic(light: (0, 122, 255),
                                     dark: (10, 132, 255)) }
    static func dynamic(light: (Int, Int, Int),
                        dark: (Int, Int, Int)) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(c.0) / 255,
                           green: CGFloat(c.1) / 255,
                           blue: CGFloat(c.2) / 255, alpha: 1)
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(
                from: [.aqua, .darkAqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(c.0) / 255,
                           green: CGFloat(c.1) / 255,
                           blue: CGFloat(c.2) / 255, alpha: 1)
        })
        #endif
    }
    /// Alias kept for MediaHandoffView.
    static let sky = blue
    static var accent: LinearGradient { LinearGradient(
        colors: [blue, Color(red: 0.35, green: 0.34, blue: 0.84)],
        startPoint: .topLeading, endPoint: .bottomTrailing) }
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
    /// Incoming bubble grey: #E9E9EB light, #26262A dark.
    static var incomingBubble: Color {
        dynamic(light: (233, 233, 235), dark: (38, 38, 42))
    }
    /// Hairline separators, as in the conversation list.
    static var separator: Color {
        #if os(iOS)
        Color(uiColor: .separator)
        #else
        Color(nsColor: .separatorColor)
        #endif
    }
}

/// Copy text to the system pasteboard (message copy, share code).
func copyToPasteboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #else
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #endif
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
struct UnreadBadge: View {
    var count: Int
    var body: some View {
        if let badge = MessagesPresentation.unreadBadgeLabel(count: count) {
            Text(badge)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(Color.red))
                .overlay(Capsule().strokeBorder(Theme.background, lineWidth: 2))
                .offset(x: 7, y: -7)
        }
    }
}
struct AvatarView: View {
    var name: String
    var colorIndex: Int
    var size: CGFloat = 44
    var isPrivate: Bool = false
    /// Profile photo thumbnail; initials/colour when nil.
    var photoData: Data? = nil
    var body: some View {
        Circle()
            .fill(AvatarPalette.gradient(for: colorIndex))
            .frame(width: size, height: size)
            .overlay {
                if let photoData,
                   let image = MediaCompressor
                       .swiftUIImage(from: photoData) {
                    image.resizable().scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                } else {
                    Text(UserProfile.initials(for: name))
                        .font(.system(size: size * 0.38,
                                      weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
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
            .overlay(Circle().strokeBorder(
                Color.white.opacity(0.28), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.12),
                    radius: size * 0.06, y: 1)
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
            .overlay(
                // Specular sheen along the top edge (Liquid Glass).
                RoundedRectangle(cornerRadius: cornerRadius,
                                 style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color.white.opacity(0.22),
                                 Color.white.opacity(0.0)],
                        startPoint: .top, endPoint: .center))
            )
            .shadow(color: Color.black.opacity(0.10), radius: 18, y: 6)
    }
}

/// Staggered spring entrance for onboarding: fade + rise + settle,
/// honouring Reduce Motion (plain fade, no travel).
struct GlassEntrance: ViewModifier {
    var delay: Double
    var appeared: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 18)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.96)
            .animation(.spring(response: 0.55, dampingFraction: 0.82)
                        .delay(delay), value: appeared)
    }
}

extension View {
    func glassEntrance(delay: Double, appeared: Bool) -> some View {
        modifier(GlassEntrance(delay: delay, appeared: appeared))
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
      DeviceLayoutReader {
        Group {
            if model.profile.privateMode && model.hasPrivateKey && !model.isUnlocked {
                UnlockView()
            } else {
                MessagesRootView()
            }
        }
        #if os(macOS)
        .frame(minWidth: 680, idealWidth: 920, maxWidth: .infinity,
               minHeight: 520, idealHeight: 640, maxHeight: .infinity)
        #else
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
        // First open: two-step Liquid Glass onboarding over Messages —
        // (1) username/colour/private key, (2) Bluetooth permission
        // and connect. Not dismissible; finishing step 2 flips
        // needsOnboarding, which is what actually closes it, landing
        // on the pure Messages conversation list.
        .onChange(of: scenePhase) { _, phase in
            // Setting this also drives auto-refresh in AppModel:
            // returning to .active refreshes discovery at once
            // and restarts the 30s periodic refresh; leaving
            // .active stops the periodic refresh.
            model.appIsActive = phase == .active
            // Locked chats re-lock in the background. Not on
            // .inactive: the Face ID prompt itself goes inactive.
            if phase == .background { model.relockChats() }
        }
        .task {
            model.appIsActive = scenePhase == .active
            // Ask after onboarding, not over the profile sheet.
            if !model.needsOnboarding {
                NotificationService.shared.requestAuthorization()
            }
        }
        .onChange(of: model.needsOnboarding) { _, needs in
            if !needs {
                NotificationService.shared.requestAuthorization()
            }
        }
        .sheet(isPresented: Binding(get: { model.needsOnboarding },
                                    set: { _ in })) {
            OnboardingView(initialStep: model.onboardingStep)
        }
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
                    .transition(.opacity)
            } else {
                ProfileEditorView(initial: model.profile,
                                  isOnboarding: true,
                                  hasPrivateKey: model.hasPrivateKey) {
                    withAnimation(.spring(response: 0.5,
                                          dampingFraction: 0.85)) {
                        step = .bluetooth
                    }
                }
                .transition(.opacity)
            }
        }
        .id(step == .bluetooth ? 2 : 1)
        .animation(.easeInOut(duration: 0.25), value: step == .bluetooth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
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
/// permission is allowed. The private key (if chosen in
/// step 1) is a separate message gate, not pairing.
struct BluetoothOnboardingView: View {
    @Environment(\.layoutMetrics) private var layout
    @EnvironmentObject var model: AppModel
    @State private var attempted = false
    @State private var appeared = false
    private var denied: Bool {
        model.bluetoothStatus.contains("permission denied")
    }
    var body: some View {
        ZStack {
            Theme.groupedBackground.ignoresSafeArea()
            Circle().fill(Theme.blue.opacity(0.30))
                .frame(width: 280, height: 280).blur(radius: 70)
                .offset(x: 90, y: -240)
            Circle().fill(Color(red: 0.20, green: 0.78, blue: 0.35)
                            .opacity(0.24))
                .frame(width: 260, height: 260).blur(radius: 70)
                .offset(x: -90, y: 240)
            ScrollView {
                VStack(spacing: 22) {
                    OnboardingStepHeader(step: 2)
                        .frame(height: Theme.tap)
                        .glassEntrance(delay: 0, appeared: appeared)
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
                    .glassEntrance(delay: 0.06, appeared: appeared)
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
                    .glassEntrance(delay: 0.12, appeared: appeared)
                    VStack(alignment: .leading, spacing: 14) {
                        onboardingRow(
                            icon: "antenna.radiowaves.left.and.right",
                            title: "You appear as \(model.profile.name)",
                            detail: model.profile.privateMode
                                ? "Private mode is on: people need your 6-character key before they can message you."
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
                    .frame(maxWidth: layout.contentWidth, alignment: .leading)
                    .background(GlassBackground(cornerRadius: 22))
                    .glassEntrance(delay: 0.18, appeared: appeared)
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
                                .frame(maxWidth: layout.contentWidth, minHeight: 52)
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
                                .frame(maxWidth: layout.contentWidth, minHeight: 48)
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
                .padding(.horizontal, layout.horizontalPadding)
                .padding(.vertical, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .clipped()
        .onAppear { appeared = true }
        .interactiveDismissDisabled(true)
        #if os(iOS)
        .presentationDetents([.large])
        .presentationCornerRadius(24)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.groupedBackground)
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
/// mode with an optional 6-character key.
struct ProfileEditorView: View {
    @Environment(\.layoutMetrics) private var layout
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var isOnboarding: Bool
    var hasPrivateKey: Bool
    /// Onboarding only: called after saving step 1 so the sheet can
    /// advance to the Bluetooth step instead of dismissing.
    var onSaved: (() -> Void)?
    @State private var name: String
    @State private var status: String
    @State private var colorIndex: Int
    @State private var privateMode: Bool
    @State private var key = ""
    @State private var error: String?
    @State private var appeared = false
    @State private var photoData: Data?
    #if os(iOS)
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem?
    #endif
    @FocusState private var nameFocused: Bool

    init(initial: UserProfile, isOnboarding: Bool, hasPrivateKey: Bool,
         onSaved: (() -> Void)? = nil) {
        self.isOnboarding = isOnboarding
        self.hasPrivateKey = hasPrivateKey
        self.onSaved = onSaved
        _name = State(initialValue: initial.name)
        _status = State(initialValue: initial.status ?? "")
        _colorIndex = State(initialValue: initial.colorIndex)
        _privateMode = State(initialValue: initial.privateMode)
        _photoData = State(initialValue: initial.photoData)
    }

    private var canSave: Bool {
        !UserProfile.normalizedName(name).isEmpty
            && (!privateMode || PrivateKey.isValid(key)
                || (key.isEmpty && hasPrivateKey))
    }

    var body: some View {
        ZStack {
            // Soft colour wash behind the glass, like an Apple setup
            // screen. Pure decoration, blurred well past recognition.
            Theme.groupedBackground.ignoresSafeArea()
            Circle().fill(Theme.blue.opacity(0.30))
                .frame(width: 280, height: 280).blur(radius: 70)
                .offset(x: -90, y: -240)
            Circle().fill(Color(red: 0.69, green: 0.32, blue: 0.87).opacity(0.26))
                .frame(width: 260, height: 260).blur(radius: 70)
                .offset(x: 90, y: 240)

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

                    AvatarView(name: name, colorIndex: colorIndex, size: layout.heroAvatarSize,
                               isPrivate: privateMode,
                               photoData: photoData)
                        .shadow(color: Color.black.opacity(0.18), radius: 16, y: 8)
                        .animation(.spring(response: 0.45, dampingFraction: 0.65),
                                   value: colorIndex)
                        .animation(.spring(response: 0.45, dampingFraction: 0.65),
                                   value: privateMode)
                        .glassEntrance(delay: 0.04, appeared: appeared)

                    #if os(iOS)
                    HStack(spacing: 16) {
                        Button(photoData == nil
                               ? "Add Photo" : "Change Photo") {
                            showPhotoPicker = true
                        }
                        .font(.subheadline.weight(.semibold))
                        if photoData != nil {
                            Button("Remove Photo",
                                   role: .destructive) {
                                photoData = nil
                            }
                            .font(.subheadline)
                        }
                    }
                    #endif
                    if isOnboarding {
                        OnboardingStepHeader(step: 1)
                            .glassEntrance(delay: 0, appeared: appeared)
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
                    .glassEntrance(delay: 0.10, appeared: appeared)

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

                        TextField("Status (optional, e.g. On the plane ✈️)",
                                  text: $status)
                            .font(.body)
                            .multilineTextAlignment(.center)
                            .textFieldStyle(.plain)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 48)
                            .background(GlassBackground(cornerRadius: 18))
                            .onChange(of: status) { _, value in
                                if value.count > 60 {
                                    status = String(value.prefix(60))
                                }
                            }

                        VStack(spacing: 10) {
                            Text("Avatar colour")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // 8 swatches, sized from the actual
                            // content width so the row never
                            // overflows a small phone.
                            LazyVGrid(columns: Array(
                                repeating: GridItem(.fixed(layout.swatchCell),
                                                    spacing: 0),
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
                                            .frame(width: layout.swatchSize, height: layout.swatchSize)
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
                                                        .frame(width: layout.swatchSize + 6, height: layout.swatchSize + 6)
                                                }
                                            }
                                            .frame(minWidth: layout.swatchCell, minHeight: Theme.tap)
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
                                         ? "People need your 6-character key to message you."
                                         : "Anyone nearby can tap your name and message you.")
                                        .font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .tint(Theme.blue)
                            .frame(minHeight: Theme.tap)

                            if privateMode {
                                SecureField(hasPrivateKey
                                            ? "New 6-character key (optional)"
                                            : "6 letters/numbers",
                                            text: $key)
                                    .font(.title3.monospaced().weight(.semibold))
                                    .multilineTextAlignment(.center)
                                    .textFieldStyle(.plain)
                                    #if os(iOS)
                                    .keyboardType(.asciiCapable)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    #endif
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 52)
                                    .background(GlassBackground(cornerRadius: 16))
                                    .onChange(of: key) { _, value in
                                        let cleaned = PrivateKey.normalize(
                                            String(value.filter {
                                                $0.isASCII
                                                    && ($0.isLetter || $0.isNumber)
                                            }.prefix(6)))
                                        if cleaned != value { key = cleaned }
                                        error = nil
                                    }
                                Text(hasPrivateKey
                                     ? "6 letters/numbers, case sensitive. Leave blank to keep your current key. A new key locks out the old one immediately."
                                     : "Exactly 6 letters/numbers — case sensitive, no symbols or spaces. Share it in person; it's a casual gate, not strong encryption, so don't reuse an important password.")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16)
                        .background(GlassBackground(cornerRadius: 20))
                    }
                    .frame(maxWidth: layout.contentWidth)
                    .glassEntrance(delay: 0.16, appeared: appeared)

                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    Button(action: save) {
                        Text(isOnboarding ? "Continue" : "Save")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: layout.contentWidth, minHeight: 52)
                            .background(Theme.blue, in: Capsule())
                            .opacity(canSave ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .glassEntrance(delay: 0.22, appeared: appeared)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, layout.horizontalPadding)
                .padding(.bottom, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .clipped()
        #if os(iOS)
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $pickedPhoto,
                      matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task { @MainActor in
                defer { pickedPhoto = nil }
                if let data = try? await item
                    .loadTransferable(type: Data.self),
                   let thumb = MediaCompressor.jpeg(
                    from: data, maxDimension: 96,
                    maxBytes:
                        PlaneProtocol.maxAvatarPhotoBytes) {
                    photoData = thumb
                } else {
                    error = "Couldn't use that photo."
                }
            }
        }
        #endif
        .interactiveDismissDisabled(isOnboarding)
        #if os(iOS)
        .presentationDetents([.large])
        .presentationCornerRadius(24)
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.groupedBackground)
        #else
        .frame(minWidth: 460, idealWidth: 540, minHeight: 600, idealHeight: 680)
        #endif
        .onAppear {
            appeared = true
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
                                   newKey: key.isEmpty ? nil : key,
                                   status: status)
        if ok { model.setProfilePhoto(photoData) }
        if ok {
            if isOnboarding, let onSaved {
                onSaved()
            } else {
                dismiss()
            }
        } else {
            error = privateMode && !PrivateKey.isValid(key) && !hasPrivateKey
                ? "Choose a key of exactly 6 letters/numbers (case sensitive), or turn private mode off."
                : "Enter a name to continue."
        }
    }
}

/// Key entry for unlocking a private profile: a 6-character key
/// (letters/numbers, case sensitive), or a legacy 5-digit key
/// if the stored verifier predates the longer format.
struct KeyEntryView: View {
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
                SecureField("6 letters/numbers", text: $entry)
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
                    .offset(x: shake ? -8 : 0)
                    .animation(.default.repeatCount(3, autoreverses: true).speed(6),
                               value: shake)
                    .onChange(of: entry) { _, value in
                        let cleaned = PrivateKey.normalize(
                            String(value.filter {
                                $0.isASCII && ($0.isLetter || $0.isNumber)
                            }.prefix(6)))
                        if cleaned != value { entry = cleaned }
                        error = nil
                    }
                    .onSubmit(confirm)
                Text(error ?? " ").font(.footnote).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: confirm) {
                    Text(confirmTitle).font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: 320, minHeight: 52)
                        .background(Theme.blue, in: Capsule())
                        .opacity(PrivateKey.isAccepted(entry) ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!PrivateKey.isAccepted(entry))
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.groupedBackground)
    }

    private func confirm() {
        guard PrivateKey.isAccepted(entry) else { return }
        if !onConfirm(entry) {
            error = "That key didn't work. Check it and try again."
            entry = ""
            shake.toggle()
        }
    }
}

struct UnlockView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            KeyEntryView(
                title: model.profile.name.isEmpty ? "Welcome back"
                                                  : "Hi, \(model.profile.name)",
                subtitle: model.lockWait > 0
                    ? "Too many wrong tries. Wait \(Int(model.lockWait))s and try again."
                    : "Enter your 6-character key to unlock PlaneChat (letters/numbers, case sensitive) — or your old 5-digit key.",
                confirmTitle: "Unlock",
                avatarName: model.profile.name,
                avatarColorIndex: model.profile.colorIndex) {
                model.unlock(with: $0)
            }
            Text("A casual lock, not strong encryption. Don't reuse an important password.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 340)
                .padding(.horizontal, 24).padding(.bottom, 12)
        }
        .background(Theme.groupedBackground)
    }
}

/// Main UI is pure Messages: a conversation list and the thread.
/// Everything else — pairing/Bluetooth, Nearby discovery, account/
/// profile, private key, privacy — lives behind the avatar menu
/// (Settings) or the compose button's New Message picker, exactly
/// where Messages puts its own extras. No radar, no tabs, no
/// settings controls on the main screen.
struct MessagesRootView: View {
    @Environment(\.layoutMetrics) private var layout
    @EnvironmentObject var model: AppModel
    @State private var searchText = ""
    @State private var showSettings = false
    @State private var showNearby = false
    @State private var showNewMessage = false
    @State private var showArchived = false
    @State private var showStarred = false
    @FocusState private var searchFocused: Bool
    #if os(macOS)
    @State private var selectedPeerID: String?
    #else
    @State private var navigationPath: [String] = []
    #endif

    /// Conversations only: peers you have actually exchanged
    /// messages with, newest first. Nearby-but-never-messaged
    /// people do not clutter the list; they are in New Message.
    private var conversations: [(peer: Peer, last: ChatMessage)] {
        model.peers.compactMap { peer in
            model.lastMessage(for: peer.id).map { (peer, $0) }
        }
        .filter {
            model.archivedPeerIDs.contains($0.peer.id) == showArchived
        }
        .sorted {
            let pinA = model.pinnedPeerIDs.contains($0.peer.id)
            let pinB = model.pinnedPeerIDs.contains($1.peer.id)
            if pinA != pinB { return pinA }
            return $0.last.date > $1.last.date
        }
        .filter {
            // Search covers names, previews and full message text
            // (never locked/blocked content).
            if searchText.isEmpty { return true }
            if MessagesPresentation.matches(
                query: searchText, name: $0.peer.name,
                preview: model.isChatLocked($0.peer.id)
                    ? "" : previewText($0.last)) { return true }
            let peerID = $0.peer.id
            return model.searchMessages(query: searchText)
                .contains { $0.peerID == peerID }
        }
    }

    private func previewText(_ last: ChatMessage) -> String {
        if last.state == .handedOff { return last.text }
        return (last.outgoing ? "You: " : "") + last.displayText
    }

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            list
                .navigationSplitViewColumnWidth(min: 280, ideal: 340,
                                                max: 420)
        } detail: {
            if let id = selectedPeerID,
               let peer = model.peers.first(where: { $0.id == id }) {
                ChatView(peer: peer)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No Conversation Selected")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
            }
        }
        #else
        NavigationStack(path: $navigationPath) {
            list
                .navigationDestination(for: String.self) { peerID in
                    if let peer = model.peers.first(
                        where: { $0.id == peerID }) {
                        ChatView(peer: peer)
                    }
                }
        }
        #endif
    }

    @ViewBuilder
    private func conversationRow(item: (peer: Peer, last: ChatMessage)) -> some View {
        let isUnread: Bool = model.unreadPeerIDs.contains(item.peer.id)
        row(for: item.peer, last: item.last)
            .listRowInsets(EdgeInsets(top: 2, leading: layout.horizontalPadding - 4, bottom: 2, trailing: layout.horizontalPadding - 4))
            .listRowSeparatorTint(Theme.separator)
            .swipeActions(edge: HorizontalEdge.trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    model.deleteConversation(peerID: item.peer.id)
                } label: { Label("Delete", systemImage: "trash") }
            }
            .swipeActions(edge: HorizontalEdge.leading, allowsFullSwipe: true) {
                Button { model.toggleUnread(peerID: item.peer.id) } label: {
                    Label(isUnread ? "Read" : "Unread",
                          systemImage: isUnread ? "envelope.open" : "envelope.badge")
                }.tint(Theme.blue)
                Button { model.togglePinned(peerID: item.peer.id) } label: {
                    Label(model.pinnedPeerIDs.contains(item.peer.id)
                          ? "Unpin" : "Pin", systemImage: "pin")
                }.tint(.orange)
                Button { model.toggleArchived(peerID: item.peer.id) } label: {
                    Label(model.archivedPeerIDs.contains(item.peer.id)
                          ? "Unarchive" : "Archive",
                          systemImage: "archivebox")
                }.tint(.gray)
            }
            .contextMenu {
                if model.isChatLockEnabled(item.peer.id) {
                    Button {
                        removeLock(peerID: item.peer.id)
                    } label: {
                        Label("Remove Lock", systemImage: "lock.open")
                    }
                } else {
                    Button {
                        model.lockChat(peerID: item.peer.id)
                    } label: {
                        Label("Lock Chat", systemImage: "lock.fill")
                    }
                }
                Button(isUnread ? "Mark as Read" : "Mark as Unread") {
                    model.toggleUnread(peerID: item.peer.id)
                }
                Button(model.pinnedPeerIDs.contains(item.peer.id)
                       ? "Unpin" : "Pin") {
                    model.togglePinned(peerID: item.peer.id)
                }
                Button(model.mutedPeerIDs.contains(item.peer.id)
                       ? "Unmute Notifications" : "Mute Notifications") {
                    model.toggleMuted(peerID: item.peer.id)
                }
                Button(model.archivedPeerIDs.contains(item.peer.id)
                       ? "Unarchive" : "Archive") {
                    model.toggleArchived(peerID: item.peer.id)
                }
                if model.isBlocked(item.peer.id) {
                    Button("Unblock") { model.unblock(peerID: item.peer.id) }
                } else {
                    Button("Block", role: .destructive) {
                        model.block(peerID: item.peer.id)
                    }
                }
                Button("Clear Chat", role: .destructive) {
                    model.clearChat(peerID: item.peer.id)
                }
                Button("Delete Conversation", role: .destructive) {
                    model.deleteConversation(peerID: item.peer.id)
                }
            }
    }

    /// Removing a lock needs the same device authentication as
    /// opening the chat (Face ID / Touch ID / passcode), unless
    /// it is already unlocked this session.
    private func removeLock(peerID: String) {
        if !model.isChatLocked(peerID) {
            model.removeChatLock(peerID: peerID)
            return
        }
        Task { @MainActor in
            if await ChatLockAuthenticator.authenticate(
                reason: "Remove the lock from this chat") {
                model.removeChatLock(peerID: peerID)
            }
        }
    }

    private var list: some View {
        List {
            ForEach(conversations, id: \.peer.id) { item in
                conversationRow(item: item)
            }
        }
        .listStyle(.plain)
        .background(Theme.background)
        .scrollContentBackground(.hidden)
        // Pull-to-refresh: restart Bluetooth discovery and
        // re-hello nearby peers. Bounce even when the list is
        // empty/short so the pull always works.
        .scrollBounceBehavior(.always)
        .refreshable { await model.refresh() }
        .searchable(text: $searchText, prompt: "Search")
        // Cmd+N / Cmd+F on hidden background buttons so they work
        // even when the toolbar menu is closed.
        .background {
            Group {
                Button("") { showNewMessage = true }
                    .keyboardShortcut("n", modifiers: .command)
                Button("") { searchFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
            }
            .hidden()
            .accessibilityHidden(true)
        }
        .navigationTitle(showArchived ? "Archived" : "Messages")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .overlay(alignment: .bottom) {
            if model.bluetoothStatus != "Bluetooth on" {
                HStack(spacing: 8) {
                    Circle().fill(Color.orange)
                        .frame(width: 8, height: 8)
                    Text(model.bluetoothStatus)
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Settings") { showSettings = true }
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(
                    "Connection status: \(model.bluetoothStatus)")
            }
        }
        .overlay {
            if conversations.isEmpty {
                if searchText.isEmpty {
                    VStack(spacing: 6) {
                        Text("No Messages")
                            .font(.title3.weight(.semibold))
                        Text("Tap the compose button to message someone nearby.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 40)
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        }
        .toolbar {
            // Avatar menu: the only door to account, pairing,
            // Nearby and privacy. Nothing else on the main screen.
            ToolbarItem(placement: leadingPlacement) {
                Menu {
                    Button {
                        showNearby = true
                    } label: {
                        Label("Nearby", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    Button {
                        showArchived.toggle()
                    } label: {
                        Label(showArchived ? "Messages" : "Archived",
                              systemImage: "archivebox")
                    }
                    Button {
                        showStarred = true
                    } label: {
                        Label("Starred Messages", systemImage: "star")
                    }
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .keyboardShortcut(",", modifiers: .command)
                } label: {
                    AvatarView(name: model.profile.name,
                               colorIndex: model.profile.colorIndex,
                               size: 36,
                               isPrivate: model.profile.privateMode,
                               photoData: model.profile.photoData)
                        .frame(width: 36, height: 36)
                        .fixedSize()
                        .contentShape(Circle())
                        .overlay(alignment: .topTrailing) {
                            UnreadBadge(count: model.unreadPeerIDs.count)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "Account menu: Nearby, pairing, profile, private key and settings"
                    + (model.unreadPeerIDs.isEmpty ? ""
                       : ". \(model.unreadPeerIDs.count) unread conversation(s)"))
            }
            // Manual refresh: restart discovery now instead of
            // waiting for the 30s auto-refresh. Shows a spinner
            // while refreshing (also during pull-to-refresh).
            ToolbarItem(placement: trailingPlacement) {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Group {
                        if model.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.medium))
                                .foregroundStyle(Theme.blue)
                        }
                    }
                    .frame(width: Theme.tap, height: Theme.tap)
                    .contentShape(Rectangle())
                }
                .disabled(model.isRefreshing)
                .keyboardShortcut("r", modifiers: .command)
                .accessibilityLabel("Refresh nearby people")
            }
            ToolbarItem(placement: trailingPlacement) {
                Button { showNewMessage = true } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.blue)
                        .frame(width: Theme.tap, height: Theme.tap)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("New message")
            }
        }
        .onChange(of: model.pendingOpenPeerID) { _, peerID in
            guard let peerID else { return }
            // Tapped a notification: open that chat (the lock
            // gate still applies inside ChatView).
            #if os(macOS)
            selectedPeerID = peerID
            #else
            navigationPath = [peerID]
            #endif
            model.pendingOpenPeerID = nil
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
            #if os(iOS)
                .presentationDragIndicator(.visible)
            #endif
        }
        .onChange(of: showNearby) { _, open in
            if open { model.refreshNearby() }
        }
        .sheet(isPresented: $showNearby) {
            NavigationStack {
                NearbyView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showNearby = false }
                        }
                    }
            }
            #if os(iOS)
            .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(isPresented: $showStarred) {
            StarredMessagesView()
            #if os(iOS)
                .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(isPresented: $showNewMessage) {
            NewMessageView()
            #if os(iOS)
                .presentationDragIndicator(.visible)
            #endif
        }
    }

    @ViewBuilder
    private func row(for peer: Peer, last: ChatMessage) -> some View {
        #if os(macOS)
        Button {
            selectedPeerID = peer.id
        } label: {
            ConversationRow(peer: peer, last: last,
                            unread: model.unreadPeerIDs.contains(peer.id),
                            preview: previewText(last),
                            locked: model.isChatLocked(peer.id),
                            pinned: model.pinnedPeerIDs.contains(peer.id),
                            muted: model.mutedPeerIDs.contains(peer.id),
                            blocked: model.isBlocked(peer.id))
        }
        .buttonStyle(.plain)
        .listRowBackground(selectedPeerID == peer.id
                           ? Theme.blue.opacity(0.14) : Color.clear)
        #else
        // Hidden link: our own chevron is the disclosure indicator,
        // so List must not draw a second one.
        ConversationRow(peer: peer, last: last,
                        unread: model.unreadPeerIDs.contains(peer.id),
                        preview: previewText(last),
                        locked: model.isChatLocked(peer.id),
                        pinned: model.pinnedPeerIDs.contains(peer.id),
                        muted: model.mutedPeerIDs.contains(peer.id),
                        blocked: model.isBlocked(peer.id))
            .background(
                NavigationLink(value: peer.id) { EmptyView() }
                    .opacity(0))
        #endif
    }
}

/// One conversation row, Messages metrics: unread dot, 50pt avatar,
/// semibold name, two-line preview, time + chevron on the right.
struct ConversationRow: View {
    @Environment(\.layoutMetrics) private var layout
    var peer: Peer
    var last: ChatMessage
    var unread: Bool
    var preview: String
    /// Locked and not yet unlocked this session: lock icon by
    /// the name, preview blurred so it cannot be read (and the
    /// accessibility label never speaks it).
    var locked: Bool = false
    var pinned: Bool = false
    var muted: Bool = false
    var blocked: Bool = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(unread ? Theme.blue : Color.clear)
                .frame(width: 12, height: 12)
                .padding(.top, 19)
            AvatarView(name: peer.name,
                       colorIndex: peer.resolvedAvatarColorIndex,
                       size: layout.avatarSize, isPrivate: peer.isPrivate,
                       photoData: peer.avatarPhotoData)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(peer.name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1).truncationMode(.tail)
                    if locked {
                        Image(systemName: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.blue)
                    }
                    if pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    if muted {
                        Image(systemName: "bell.slash.fill")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if peer.isGroup {
                        Image(systemName: "person.3.fill")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if blocked {
                        Image(systemName: "hand.raised.fill")
                            .font(.caption2).foregroundStyle(.red)
                    }
                }
                Text(preview)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .blur(radius: locked ? 5 : 0)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text(MessagesPresentation.listTimeLabel(for: last.date))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .fixedSize()
            .padding(.top, 2)
        }
        .frame(minHeight: layout.rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(peer.name)\(unread ? ", unread" : "")\(locked ? ", locked chat" : ", \(preview)"), "
            + MessagesPresentation.listTimeLabel(for: last.date))
    }
}

/// Compose: Messages' New Message sheet. "To:" filter on top,
/// nearby people below, tap to open the thread. Discovery detail
/// (radar, pairing) stays behind the avatar menu, not here.
struct NewMessageView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var query = ""

    @State private var showCreateGroup = false
    private var people: [Peer] {
        model.peers
            .filter { !$0.isGroup && !model.isBlocked($0.id) }
            .sorted {
                if $0.isConnected != $1.isConnected {
                    return $0.isConnected
                }
                return $0.lastSeen > $1.lastSeen
            }
            .filter {
                MessagesPresentation.matches(query: query, name: $0.name,
                                             preview: "")
            }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("To:")
                        .font(.body).foregroundStyle(.secondary)
                    TextField("", text: $query)
                        .textFieldStyle(.plain)
                        .font(.body)
                        #if os(iOS)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        #endif
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                Divider()
                if people.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(query.isEmpty
                             ? "Searching for people nearby…"
                             : "No one nearby matches “\(query)”.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("Open PlaneChat on another device in Bluetooth range and they'll appear here.")
                            .font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 320)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 32)
                } else {
                    List {
                        ForEach(people) { peer in
                            NavigationLink(value: peer.id) {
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
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Text(peer.status
                                             ?? (peer.isPrivate
                                             ? "Private · code needed"
                                             : MessagesPresentation
                                                 .presenceLabel(
                                                     isConnected: peer.isConnected,
                                                     lastSeen: peer.lastSeen)))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 8)
                                    if peer.isConnected {
                                        Circle().fill(Color.green)
                                            .frame(width: 9, height: 9)
                                            .accessibilityLabel("Nearby now")
                                    }
                                }
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .listRowInsets(EdgeInsets(
                                top: 2, leading: 16, bottom: 2,
                                trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.background)
            .navigationTitle("New Message")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: String.self) { peerID in
                if let peer = model.peers.first(where: { $0.id == peerID }) {
                    ChatView(peer: peer)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showCreateGroup = true
                    } label: {
                        Label("New Group",
                              systemImage: "person.3")
                    }
                }
            }
            .sheet(isPresented: $showCreateGroup) {
                CreateGroupView()
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 480,
               minHeight: 480, idealHeight: 560)
        #endif
    }
}

/// AirDrop-style discovery, behind the avatar menu / Settings only:
/// searching radar with your own avatar at the centre, nearby
/// people popping in as avatar circles. Open peers are
/// tap-and-message; private peers carry a lock badge and ask for
/// their code in the chat.
struct NearbyView: View {
    @EnvironmentObject var model: AppModel

    private var sortedPeers: [Peer] {
        model.peers.filter {
            !$0.isGroup && !model.isBlocked($0.id)
        }.sorted {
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
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(for: String.self) { peerID in
            if let peer = model.peers.first(where: { $0.id == peerID }) {
                ChatView(peer: peer)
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
                           isPrivate: model.profile.privateMode,
                           photoData: model.profile.photoData)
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
                       isPrivate: peer.isPrivate,
                       photoData: peer.avatarPhotoData)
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
        case let v where v >= -50: return "Very close"
        case let v where v >= -65: return "Nearby"
        case let v where v >= -80: return "In range"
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
        case let v where v >= -50: return 4
        case let v where v >= -65: return 3
        case let v where v >= -80: return 2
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
                       isPrivate: peer.isPrivate,
                       photoData: peer.avatarPhotoData)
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
            return (last.outgoing ? "You: " : "") + last.displayText
        }
        return peer.isPrivate ? "Private · code needed" : peer.platform
    }
}

struct ChatView: View {
    @Environment(\.layoutMetrics) private var layout
    @EnvironmentObject var model: AppModel
    var peer: Peer
    @State private var draft = ""
    @State private var replyingTo: ChatMessage?
    @State private var editing: ChatMessage?
    @State private var forwarding: ChatMessage?
    @State private var infoMessage: ChatMessage?
    @State private var pendingMedia: PendingMedia?
    @State private var handoffError: String?
    @State private var showPeerDetails = false
    @State private var showVoiceRecorder = false
    @State private var showAttachMenu = false
    @State private var attachViaAirDrop = false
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
        if peer.isGroup {
            let count = model.group(for: peer.id)?
                .memberIDs.count ?? 0
            return "\(count) members"
        }
        if model.isBlocked(peer.id) { return "Blocked" }
        if let status = peer.status, !status.isEmpty { return status }
        if peer.isPrivate {
            return model.canMessage(peer) ? "Private · code accepted"
                                          : "Private · code needed"
        }
        return peer.isConnected ? "Nearby · no code needed"
                                : "Last seen \(peer.lastSeen.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        Group {
            if model.isChatLocked(peer.id) {
                // Locked: thread/composer are not built at all
                // until Face ID / Touch ID / device passcode unlocks
                // it for this session. Covers every entry point
                // (list, New Message, Nearby, Mac split view).
                LockedChatView(peer: peer)
            } else {
                threadBody
            }
        }
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .topBarTrailing) { lockToggleButton }
            #else
            ToolbarItem(placement: .primaryAction) { lockToggleButton }
            #endif
        }
    }

    private var lockToggleButton: some View {
        Button(action: toggleLock) {
            Image(systemName: model.isChatLockEnabled(peer.id)
                  ? "lock.fill" : "lock.open")
                .font(.body.weight(.medium))
                .foregroundStyle(model.isChatLockEnabled(peer.id)
                                 ? Theme.blue : .secondary)
                .frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isChatLockEnabled(peer.id)
                            ? "Remove lock from this chat"
                            : "Lock this chat")
    }

    private func toggleLock() {
        if !model.isChatLockEnabled(peer.id) {
            model.lockChat(peerID: peer.id)
        } else if !model.isChatLocked(peer.id) {
            model.removeChatLock(peerID: peer.id)
        } else {
            Task { @MainActor in
                if await ChatLockAuthenticator.authenticate(
                    reason: "Remove the lock from your chat with \(peer.name)") {
                    model.removeChatLock(peerID: peer.id)
                }
            }
        }
    }

    private var threadBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if thread.isEmpty {
                        VStack(spacing: 10) {
                            AvatarView(name: peer.name,
                                       colorIndex: peer.resolvedAvatarColorIndex,
                                       size: layout.heroAvatarSize - 12, isPrivate: peer.isPrivate)
                            Text(peer.name).font(.title3.weight(.semibold))
                            Text(peer.isGroup
                                 ? "Group messages go to every member over Bluetooth."
                                 : peer.isPrivate
                                 ? "Private mode is on. Enter their code below to start chatting."
                                 : "Say hello — messages travel straight over Bluetooth.")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: min(320, layout.contentWidth))
                        .padding(.vertical, 36)
                    }
                    ForEach(Array(thread.enumerated()), id: \.element.id) {
                        index, message in
                        let previous = index > 0 ? thread[index - 1] : nil
                        let next = index + 1 < thread.count
                            ? thread[index + 1] : nil
                        if MessagesPresentation.showsTimestamp(
                            previous: previous?.date,
                            current: message.date) {
                            Text(MessagesPresentation.timestampLabel(
                                for: message.date))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, index == 0 ? 4 : 18)
                                .padding(.bottom, 8)
                                .accessibilityLabel(
                                    MessagesPresentation.timestampLabel(
                                        for: message.date))
                        }
                        MessageBubble(
                            message: message,
                            showState: message.id == lastOutgoingID,
                            isLastInGroup: next.map {
                                !MessagesPresentation.sameGroup(
                                    previous: message, current: $0)
                            } ?? true,
                            onRetry: { model.retry(message: message,
                                                   peer: peer) },
                            onReact: { emoji in
                                model.react(to: message, peer: peer,
                                            emoji: emoji) },
                            onReply: { replyingTo = message },
                            onForward: { forwarding = message },
                            onStar: { model.toggleStar(
                                messageID: message.id) },
                            onEdit: message.outgoing
                                && message.deleted != true ? {
                                    editing = message
                                    draft = message.text
                                } : nil,
                            onDelete: message.outgoing
                                && message.deleted != true ? {
                                    model.deleteForEveryone(
                                        message: message, peer: peer)
                                } : nil,
                            onDeleteLocal: {
                                model.deleteMessageLocally(
                                    messageID: message.id) },
                            onInfo: { infoMessage = message })
                            .id(message.id)
                            .padding(.top, previous.map {
                                MessagesPresentation.sameGroup(
                                    previous: $0, current: message)
                                    ? 2 : 10
                            } ?? 0)
                            .transition(.scale(scale: 0.85,
                                               anchor: message.outgoing
                                                   ? .bottomTrailing
                                                   : .bottomLeading)
                                .combined(with: .opacity))
                    }
                    if model.typingPeerIDs.contains(peer.id) {
                        TypingBubble()
                            .id("typing-indicator")
                            .padding(.top, 10)
                            .transition(.scale(scale: 0.8,
                                               anchor: .bottomLeading)
                                .combined(with: .opacity))
                    }
                }
                .frame(maxWidth: layout.columnWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, layout.chatHorizontalPadding).padding(.vertical, 12)
                .animation(.spring(response: 0.4, dampingFraction: 0.8),
                           value: thread.count)
                .animation(.spring(response: 0.4, dampingFraction: 0.8),
                           value: model.typingPeerIDs.contains(peer.id))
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
            .onChange(of: model.typingPeerIDs.contains(peer.id)) {
                _, isTyping in
                if isTyping {
                    withAnimation {
                        proxy.scrollTo("typing-indicator", anchor: .bottom)
                    }
                }
            }
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.isBlocked(peer.id) {
                VStack(spacing: 8) {
                    Text("You blocked \(peer.name). They can't message you.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Unblock") { model.unblock(peerID: peer.id) }
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(.ultraThinMaterial)
            } else if model.canMessage(peer) {
                composer
            } else {
                PrivateGateCard(peer: peer)
            }
        }
        // Pure Messages header: centred avatar over name + chevron,
        // back button from the stack, nothing else. Status, signal
        // and privacy detail live behind tapping the header.
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { showPeerDetails = true } label: {
                    VStack(spacing: 1) {
                        AvatarView(name: peer.name,
                                   colorIndex: peer
                                       .resolvedAvatarColorIndex,
                                   size: 40, isPrivate: peer.isPrivate,
                                   photoData: peer.avatarPhotoData)
                        HStack(spacing: 2) {
                            Text(peer.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1).truncationMode(.tail)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: Theme.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(peer.name), conversation details")
            }
        }
        .sheet(isPresented: $showPeerDetails) {
            Group {
                if peer.isGroup {
                    GroupDetailsView(peer: peer)
                } else {
                    PeerDetailsView(peer: peer,
                                    statusLine: statusLine)
                }
            }
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #endif
        }
        .onAppear {
            model.openPeerID = peer.id
            model.markRead(peerID: peer.id)
        }
        .onDisappear {
            if model.openPeerID == peer.id { model.openPeerID = nil }
            model.sendTyping(to: peer, isTyping: false)
        }
        .onChange(of: draft) { _, value in
            model.sendTyping(
                to: peer,
                isTyping: !value.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty)
        }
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
        .sheet(item: $forwarding) { message in
            ForwardPickerView(message: message)
            #if os(iOS)
                .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(item: $infoMessage) { message in
            MessageInfoView(message: message, peer: peer)
            #if os(iOS)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            #endif
        }
        .sheet(isPresented: $showVoiceRecorder) {
            VoiceRecorderView { data, duration in
                model.sendMedia(data: data, kind: "voice",
                                duration: duration, to: peer)
            }
            #if os(iOS)
                .presentationDragIndicator(.visible)
            #endif
        }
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

    /// Messages composer: grey + disc, hairline capsule field
    /// ("Text Message"), blue arrow disc inside the capsule's
    /// trailing edge once there is text to send.
    private var composer: some View {
        VStack(spacing: 0) {
            if let target = editing ?? replyingTo {
                HStack(spacing: 8) {
                    Image(systemName: editing != nil
                          ? "pencil" : "arrowshape.turn.up.left")
                        .foregroundStyle(Theme.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(editing != nil ? "Editing message"
                             : "Replying to \(target.outgoing ? "yourself" : peer.name)")
                            .font(.caption.weight(.semibold))
                        Text(target.displayText)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 8)
                    Button {
                        if editing != nil { draft = "" }
                        editing = nil; replyingTo = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel")
                }
                .padding(.horizontal, layout.chatHorizontalPadding + 4)
                .padding(.vertical, 8)
                .background(Theme.cardBackground)
            }
            Divider()
            HStack(alignment: .bottom, spacing: 8) {
                Button { showAttachMenu = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color.secondary.opacity(0.14),
                                    in: Circle())
                        .frame(width: Theme.tap, height: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Attach photo, voice message or AirDrop")
                .confirmationDialog("Attach",
                                    isPresented: $showAttachMenu) {
                    Button("Photo (Bluetooth)") {
                        attachViaAirDrop = false
                        attachTapped()
                    }
                    Button("Voice Message") {
                        showVoiceRecorder = true
                    }
                    Button("Photo/Video via AirDrop") {
                        attachViaAirDrop = true
                        attachTapped()
                    }
                    Button("Cancel", role: .cancel) {}
                }
                HStack(alignment: .bottom, spacing: 4) {
                    TextField("Text Message", text: $draft,
                              axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .lineLimit(1...5)
                        .padding(.leading, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 36)
                        .submitLabel(.send)
                        .onSubmit(send)
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(
                                draft.trimmingCharacters(
                                    in: .whitespacesAndNewlines).isEmpty
                                    ? Color.secondary.opacity(0.35)
                                    : Theme.blue,
                                in: Circle())
                            .frame(width: 38, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Send message")
                    .animation(.spring(response: 0.35,
                                       dampingFraction: 0.75),
                               value: draft.isEmpty)
                }
                .background(Theme.background, in: Capsule())
                .overlay(Capsule().strokeBorder(
                    Color.secondary.opacity(0.35), lineWidth: 1))
            }
            .frame(maxWidth: layout.columnWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, layout.chatHorizontalPadding)
            .padding(.top, 6).padding(.bottom, 6)
        }
        .background(.ultraThinMaterial)
    }

    private func send() {
        if let editing {
            model.edit(message: editing, peer: peer, newText: draft)
            self.editing = nil
        } else {
            model.send(text: draft, to: peer, replyTo: replyingTo)
            replyingTo = nil
        }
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
            if kind == "photo" && !attachViaAirDrop {
                // Chunked Bluetooth photo (compressed to the
                // 300 KB cap); videos still use AirDrop.
                if let compressed = MediaCompressor.jpeg(
                    from: data, maxDimension: 1280,
                    maxBytes: PlaneProtocol.maxPhotoBytes) {
                    model.sendMedia(data: compressed,
                                    kind: "photo", to: peer)
                } else {
                    handoffError = "Couldn't compress that photo small enough for Bluetooth."
                }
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

/// Composer replacement for a private peer: enter their key,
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
            Text("Ask them for their 6-character key (letters/numbers, case sensitive) — or their old 5-digit key. It is proved over Bluetooth and never sent or stored.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                SecureField("Their key", text: $code)
                    .font(.title3.monospaced().weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    #if os(iOS)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .background(GlassBackground(cornerRadius: 16))
                    .onChange(of: code) { _, value in
                        let cleaned = PrivateKey.normalize(
                            String(value.filter {
                                $0.isASCII
                                    && ($0.isLetter || $0.isNumber)
                            }.prefix(6)))
                        if cleaned != value { code = cleaned }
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
                    .opacity(PrivateKey.isAccepted(code) && !checking ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!PrivateKey.isAccepted(code) || checking)
            }
            if let feedback = model.authFeedback[peer.id] {
                Text(feedback).font(.footnote).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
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

/// Conversation details behind the thread header (Messages puts
/// contact info there): status, signal, privacy, last seen.
/// None of this sits on the main thread screen.
struct PeerDetailsView: View {
    @Environment(\.layoutMetrics) private var layout
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var peer: Peer
    var statusLine: String
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        AvatarView(name: peer.name,
                                   colorIndex: peer
                                       .resolvedAvatarColorIndex,
                                   size: layout.heroAvatarSize - 12, isPrivate: peer.isPrivate)
                        Text(peer.name).font(.title3.weight(.semibold))
                        Text(statusLine).font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                Section("Details") {
                    LabeledContent("Status",
                                   value: peer.isConnected
                                       ? "Nearby now" : "Not in range")
                    if peer.isConnected {
                        HStack {
                            Text("Signal")
                            Spacer()
                            SignalBars(rssi: peer.rssi)
                        }
                    }
                    LabeledContent("Last seen",
                                   value: peer.lastSeen.formatted(
                                       date: .abbreviated,
                                       time: .shortened))
                    LabeledContent("Privacy",
                                   value: peer.isPrivate
                                       ? "Private · code needed"
                                       : "Open · no code needed")
                    LabeledContent("Device", value: peer.platform)
                    if let status = peer.status {
                        LabeledContent("Status", value: status)
                    }
                }
                Section("Conversation") {
                    Toggle(isOn: Binding(
                        get: { model.mutedPeerIDs.contains(peer.id) },
                        set: { _ in model.toggleMuted(peerID: peer.id) })) {
                        Label("Mute notifications", systemImage: "bell.slash")
                    }
                    Button(model.pinnedPeerIDs.contains(peer.id)
                           ? "Unpin Conversation" : "Pin Conversation") {
                        model.togglePinned(peerID: peer.id)
                    }
                    Button(model.archivedPeerIDs.contains(peer.id)
                           ? "Unarchive" : "Archive") {
                        model.toggleArchived(peerID: peer.id)
                        dismiss()
                    }
                    ShareLink(item: model.exportChat(peer: peer)) {
                        Label("Export Chat", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        model.shareContact(to: peer)
                        dismiss()
                    } label: {
                        Label("Share My Contact", systemImage: "person.crop.circle")
                    }
                    .disabled(model.isBlocked(peer.id))
                    Button("Clear Chat", role: .destructive) {
                        model.clearChat(peerID: peer.id)
                        dismiss()
                    }
                    if model.isBlocked(peer.id) {
                        Button("Unblock \(peer.name)") {
                            model.unblock(peerID: peer.id)
                        }
                    } else {
                        Button("Block \(peer.name)", role: .destructive) {
                            model.block(peerID: peer.id)
                            dismiss()
                        }
                    }
                }
                Section {
                    Button {
                        if model.isChatLockEnabled(peer.id) {
                            if !model.isChatLocked(peer.id) {
                                model.removeChatLock(peerID: peer.id)
                            } else {
                                Task { @MainActor in
                                    if await ChatLockAuthenticator
                                        .authenticate(
                                            reason: "Remove the lock from this chat") {
                                        model.removeChatLock(peerID: peer.id)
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
                              systemImage: model.isChatLockEnabled(peer.id)
                                  ? "lock.open" : "lock.fill")
                    }
                    .frame(minHeight: Theme.tap)
                    Button(model.unreadPeerIDs.contains(peer.id)
                           ? "Mark as Read" : "Mark as Unread") {
                        model.toggleUnread(peerID: peer.id)
                        dismiss()
                    }
                    .frame(minHeight: Theme.tap)
                    Button("Delete Conversation", role: .destructive) {
                        model.deleteConversation(peerID: peer.id)
                        dismiss()
                    }
                    .frame(minHeight: Theme.tap)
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
        }
        #if os(macOS)
        .frame(minWidth: 380, idealWidth: 440,
               minHeight: 440, idealHeight: 520)
        #endif
    }
}

/// Bubble outline with the little tail swoosh on the sender side,
/// drawn only on the last bubble of a group (Messages behaviour).
struct BubbleShape: Shape {
    var outgoing: Bool
    var hasTail: Bool
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 18,
                        style: .continuous)
        guard hasTail else { return path }
        let w = rect.width, h = rect.height
        var tail = Path()
        if outgoing {
            tail.move(to: CGPoint(x: w - 24, y: h - 5))
            tail.addQuadCurve(to: CGPoint(x: w - 1, y: h),
                              control: CGPoint(x: w - 11, y: h))
            tail.addQuadCurve(to: CGPoint(x: w - 15, y: h - 13),
                              control: CGPoint(x: w - 7, y: h - 5))
        } else {
            tail.move(to: CGPoint(x: 24, y: h - 5))
            tail.addQuadCurve(to: CGPoint(x: 1, y: h),
                              control: CGPoint(x: 11, y: h))
            tail.addQuadCurve(to: CGPoint(x: 15, y: h - 13),
                              control: CGPoint(x: 7, y: h - 5))
        }
        tail.closeSubpath()
        return path.union(tail)
    }
}

/// Three-dot typing bubble, grey, dots pulsing in sequence.
struct TypingBubble: View {
    @Environment(\.layoutMetrics) private var layout
    var body: some View {
        HStack {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) {
                context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        let phase = (t * 1.6 - Double(i) * 0.18)
                            .truncatingRemainder(dividingBy: 1)
                        let lift = phase < 0.5
                            ? sin(phase * .pi * 2) : 0
                        Circle()
                            .fill(Color.secondary
                                .opacity(0.45 + 0.45 * max(0, lift)))
                            .frame(width: 8, height: 8)
                            .scaleEffect(1 + 0.25 * max(0, lift))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.incomingBubble,
                            in: BubbleShape(outgoing: false,
                                            hasTail: true))
            }
            Spacer(minLength: layout.bubbleGutter)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Typing")
    }
}

/// Messages bubble: blue for you, grey for them, grouped spacing,
/// tail on the last of a group, emoji-only large with no bubble,
/// "Delivered" under your newest message, "Not Delivered" tap
/// to retry. Long-press to copy.
struct MessageBubble: View {
    @Environment(\.layoutMetrics) private var layout
    var message: ChatMessage
    var showState: Bool = true
    var isLastInGroup: Bool = true
    var onRetry: (() -> Void)?
    var onReact: ((String) -> Void)?
    var onReply: (() -> Void)?
    var onForward: (() -> Void)?
    var onStar: (() -> Void)?
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onDeleteLocal: (() -> Void)?
    var onInfo: (() -> Void)?
    var body: some View {
        HStack {
            if message.outgoing { Spacer(minLength: layout.bubbleGutter) }
            VStack(alignment: message.outgoing ? .trailing : .leading,
                   spacing: 3) {
                if message.deleted != true,
                   let emojiCount = MessagesPresentation
                    .emojiOnlyCount(message.text) {
                    Text(message.text)
                        .font(.system(size: emojiCount == 1 ? 64
                                      : emojiCount == 2 ? 54 : 46))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        if !message.outgoing,
                           let sender = message.senderName,
                           message.senderID != "system" {
                            Text(sender)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.blue)
                        }
                        if message.deleted != true,
                           message.mediaKind != nil {
                            MediaBubbleContent(message: message)
                        }
                        if message.forwarded == true {
                            Text("Forwarded")
                                .font(.caption2.italic())
                                .opacity(0.75)
                        }
                        if let quote = message.replyPreview {
                            Text(quote)
                                .font(.caption)
                                .lineLimit(2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(
                                    message.outgoing ? 0.18 : 0.07),
                                    in: RoundedRectangle(cornerRadius: 9))
                        }
                        if message.mediaKind == nil
                            || message.deleted == true {
                        Text(message.displayText)
                            .font(.body)
                            .italic(message.deleted == true)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        }
                        if message.edited == true
                            && message.deleted != true {
                            Text("Edited").font(.caption2).opacity(0.75)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(
                        message.outgoing
                            ? AnyShapeStyle(Theme.blue)
                            : AnyShapeStyle(Theme.incomingBubble),
                        in: BubbleShape(outgoing: message.outgoing,
                                        hasTail: isLastInGroup))
                    .foregroundStyle(message.outgoing
                                     ? .white : .primary)
                    .overlay(alignment: message.outgoing
                             ? .topLeading : .topTrailing) {
                        if let reactions = message.reactions,
                           !reactions.isEmpty {
                            Text(reactions.values.sorted().joined())
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.cardBackground,
                                            in: Capsule())
                                .overlay(Capsule().strokeBorder(
                                    Theme.separator, lineWidth: 1))
                                .offset(y: -10)
                        }
                    }
                    .padding(.top, (message.reactions?.isEmpty
                                    ?? true) ? 0 : 8)
                    if message.starred == true {
                        Label("Starred", systemImage: "star.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                if message.outgoing && showState
                    && !label(for: message.state).isEmpty {
                    if message.state == .failed {
                        Button {
                            onRetry?()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName:
                                    "exclamationmark.circle.fill")
                                    .foregroundStyle(.red)
                                Text("Not Delivered")
                                    .foregroundStyle(.red)
                                Text("Tap to retry")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption2)
                            .frame(minHeight: 28)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "Not delivered. Tap to retry sending.")
                    } else {
                        Text(label(for: message.state))
                            .font(.caption2).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.trailing, 4)
                    }
                }
            }
            .frame(maxWidth: max(0, layout.columnWidth
                                   - layout.bubbleGutter),
                   alignment: message.outgoing ? .trailing : .leading)
            .contextMenu {
                if message.deleted != true {
                    Menu {
                        ForEach(["❤️", "😂", "👍", "👎", "😮", "😢"],
                                id: \.self) { emoji in
                            Button(emoji) { onReact?(emoji) }
                        }
                    } label: {
                        Label("React", systemImage: "face.smiling")
                    }
                    Button { onReply?() } label: {
                        Label("Reply", systemImage: "arrowshape.turn.up.left")
                    }
                    Button { copyText(message.displayText) } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    Button { onForward?() } label: {
                        Label("Forward", systemImage: "arrowshape.turn.up.right")
                    }
                    Button { onStar?() } label: {
                        Label(message.starred == true
                              ? "Unstar" : "Star", systemImage: "star")
                    }
                    if let onEdit {
                        Button { onEdit() } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                    }
                }
                Button { onInfo?() } label: {
                    Label("Message Info", systemImage: "info.circle")
                }
                if let onDelete {
                    Button(role: .destructive) { onDelete() } label: {
                        Label("Delete for Everyone", systemImage: "trash")
                    }
                }
                Button(role: .destructive) { onDeleteLocal?() } label: {
                    Label("Delete for Me", systemImage: "trash.slash")
                }
                Text(message.date.formatted(date: .abbreviated,
                                            time: .shortened))
            }
            if !message.outgoing { Spacer(minLength: layout.bubbleGutter) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(message.outgoing ? "You" : "Them"): \(message.displayText)"
            + (message.outgoing && showState
               ? ". \(label(for: message.state))" : ""))
    }
    private func copyText(_ text: String) {
        copyToPasteboard(text)
    }
    private func label(for state: MessageState) -> String {
        switch state {
        case .queued: return "Queued — sends when they're in range"
        case .sending: return "Sending…"
        case .sent: return "Sent — waiting for their device to confirm"
        case .delivered: return "Delivered"
        case .read: return "Read"
        case .failed: return "Not Delivered"
        case .received: return ""
        case .handedOff: return "Handed off — PlaneChat can't confirm receipt"
        }
    }
}

/// Interactive ESP32 / Raspberry Pi relay setup guide (Settings →
/// Bluetooth relay). Optional on native: Skip/Close leaves at once
/// with no warning — native apps talk directly and never need a
/// relay (the no-relay warning is web-only). Checklist + progress
/// live only while the guide is open; nothing is persisted, so
/// skipping never nags on a later launch.
struct RelaySetupGuideView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var device = "ESP32"
    @State private var checked: Set<String> = []

    private struct Stage {
        let title: String
        let items: [String]
    }

    private var stages: [Stage] {
        let connect = Stage(title: "4 · Connect", items: [
            "Tap Connect to relay below — the relay advertises as "
                + "PlaneChat Relay and this app connects automatically",
        ])
        let test = Stage(title: "5 · Test it", items: [
            "Connect a second device to the same relay "
                + "(web/Bluefy or a native app)",
            "Check that person appears in Nearby — tap the person, "
                + "not the relay",
            "Send a test message. \u{201C}Stored at relay\u{201D} "
                + "means the relay is holding it; it is not on "
                + "their phone yet",
        ])
        if device == "ESP32" {
            return [
                Stage(title: "1 · Choose your relay", items: [
                    "ESP32 development board",
                    "USB cable and a USB power source",
                    "Computer with Arduino IDE (or Arduino CLI)",
                ]),
                Stage(title: "2 · Flash the relay", items: [
                    "Install the ESP32 Arduino core",
                    "Install NimBLE-Arduino 2.x "
                        + "(Arduino IDE → Library Manager)",
                    "Open hardware/esp32/relay/"
                        + "planechat_esp32_relay.ino, keeping "
                        + "planechat_relay_core.h in the same folder",
                    "Select your board (e.g. ESP32 Dev Module) "
                        + "and serial port",
                    "Compile and upload",
                ]),
                Stage(title: "3 · Power it", items: [
                    "Power the board over USB",
                    "Optional check: serial monitor at 115200 shows "
                        + "\u{201C}PlaneChat Relay up: "
                        + "esp32-relay-\u{2026}\u{201D}",
                ]),
                connect, test,
            ]
        }
        return [
            Stage(title: "1 · Choose your relay", items: [
                "Raspberry Pi with Bluetooth LE "
                    + "(Pi 3/4/5, Zero 2 W, \u{2026})",
                "Raspberry Pi OS (Bookworm or later)",
                "USB power source",
            ]),
            Stage(title: "2 · Install the relay", items: [
                "sudo apt update",
                "sudo apt install bluez python3-dbus python3-gi",
                "Get the relay: a repo checkout, or copy "
                    + "planechat_pi_relay.py and shared/protocol.py "
                    + "into one folder on the Pi",
                "Optional: require a private relay key with the "
                    + "PLANECHAT_RELAY_KEY environment variable "
                    + "(6 letters/numbers, never on the command line)",
                "Optional: install the systemd service "
                    + "(planechat-pi-relay.service) to run at boot",
            ]),
            Stage(title: "3 · Power it", items: [
                "Power the Pi",
                "Run python3 hardware/raspberry-pi/relay/"
                    + "planechat_pi_relay.py, or start the service",
                "It advertises as PlaneChat Relay",
            ]),
            connect, test,
        ]
    }

    private var total: Int { stages.reduce(0) { $0 + $1.items.count } }
    private var done: Int {
        checked.filter { $0.hasPrefix(device + "-") }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Optional. This app talks to nearby devices "
                         + "directly — a relay mainly lets web/Bluefy "
                         + "users join and holds messages for people "
                         + "out of range. Skip any time; nothing "
                         + "changes if you never set one up. Messages "
                         + "are plaintext inside the relay. Follow "
                         + "airline and crew instructions on Bluetooth.")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("Relay", selection: $device) {
                        Text("ESP32").tag("ESP32")
                        Text("Raspberry Pi").tag("Raspberry Pi")
                    }
                    .pickerStyle(.segmented)
                    ProgressView(value: Double(done),
                                 total: Double(max(total, 1))) {
                        Text(done == total
                             ? "All steps done — relay ready"
                             : "Step \(min(done + 1, total)) of "
                               + "\(total) · \(done) ticked off")
                            .font(.caption)
                    }
                    .accessibilityLabel(
                        "Setup progress: \(done) of \(total) steps done")
                }
                ForEach(Array(stages.enumerated()), id: \.offset) {
                    _, stage in
                    Section(stage.title) {
                        ForEach(stage.items, id: \.self) { item in
                            let key = device + "-" + item
                            Button {
                                if checked.contains(key) {
                                    checked.remove(key)
                                } else {
                                    checked.insert(key)
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName:
                                        checked.contains(key)
                                        ? "checkmark.circle.fill"
                                        : "circle")
                                        .foregroundStyle(
                                            checked.contains(key)
                                            ? Theme.blue : .secondary)
                                    Text(item)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false,
                                                   vertical: true)
                                }
                                .frame(minHeight: Theme.tap,
                                       alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(
                                checked.contains(key)
                                ? [.isSelected] : [])
                        }
                        if stage.title.hasPrefix("4") {
                            LabeledContent("Status",
                                           value: model.relayStatus)
                            Button("Connect to relay") {
                                model.connectRelay()
                            }
                            .frame(minHeight: Theme.tap)
                        }
                    }
                }
                Section {
                    Button("Skip for now") { dismiss() }
                        .frame(minHeight: Theme.tap)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.groupedBackground)
            .navigationTitle("Relay setup")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 560,
               minHeight: 520, idealHeight: 640)
        #endif
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var editingProfile = false
    @State private var showRelayGuide = false
    @State private var confirmWipe = false
    @State private var copiedShareCode = false
    var body: some View {
        NavigationStack {
            Form {
                // Everything that is not the chat list/thread lives
                // here, behind the avatar: account, pairing/Nearby,
                // privacy.
                Section("Account") {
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
                Section("Pairing & Nearby") {
                    NavigationLink {
                        NearbyView()
                    } label: {
                        Label("Nearby people",
                              systemImage: "antenna.radiowaves.left.and.right")
                            .frame(minHeight: Theme.tap)
                    }
                    LabeledContent("Bluetooth", value: model.bluetoothStatus)
                    Button("Connect / restart Bluetooth") {
                        model.connectBluetooth()
                    }
                    .frame(minHeight: Theme.tap)
                    Text("No pairing code: nearby PlaneChat devices find and connect to each other automatically over Bluetooth LE. Keep the app open on both devices — a locked phone may disappear from Nearby.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Bluetooth relay") {
                    LabeledContent("Status", value: model.relayStatus)
                    Button("Connect to relay") {
                        model.connectRelay()
                    }
                    .frame(minHeight: Theme.tap)
                    Button("Relay setup guide") {
                        showRelayGuide = true
                    }
                    .frame(minHeight: Theme.tap)
                    Text("Optional ESP32 / Raspberry Pi relay, so web users can reach each other without a native app nearby. Power the relay — it advertises as PlaneChat Relay — then tap Connect to relay; this app connects automatically and people on the relay appear in Nearby. Tap a person, not the relay. “Stored at relay” means the relay is holding the message; it is not on their phone yet. Messages are plaintext inside the relay. Follow airline and crew instructions on Bluetooth.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Notifications") {
                    Button("Turn on notifications") {
                        NotificationService.shared
                            .requestAuthorization()
                    }
                    .frame(minHeight: Theme.tap)
                    Text("PlaneChat notifies you locally when a message arrives over Bluetooth while the app is in the background or another chat is open. There is no server, so if the app is closed by iOS no message can arrive. Locked chats never show the message text. If you said no before, turn them on in iOS Settings > PlaneChat > Notifications.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Blocked") {
                    if model.blockedPeerIDs.isEmpty {
                        Text("No one blocked. Block someone from their chat or the conversation list — their messages are dropped and they disappear from Nearby.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(model.peers.filter {
                            model.isBlocked($0.id)
                        }) { peer in
                            HStack {
                                AvatarView(
                                    name: peer.name,
                                    colorIndex: peer.resolvedAvatarColorIndex,
                                    size: 36, isPrivate: peer.isPrivate)
                                Text(peer.name).lineLimit(1)
                                Spacer()
                                Button("Unblock") {
                                    model.unblock(peerID: peer.id)
                                }
                            }
                            .frame(minHeight: Theme.tap)
                        }
                    }
                }
                Section("Privacy") {
                    LabeledContent("Status",
                                   value: model.profile.privateMode
                                       ? "On — code needed to message you"
                                       : "Off — anyone nearby can message you")
                    if model.profile.privateMode, let code = model.shareCode {
                        LabeledContent("Share code", value: code)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Button {
                            copyToPasteboard(code)
                            copiedShareCode = true
                        } label: {
                            Label(copiedShareCode
                                  ? "Copied — share face-to-face only"
                                  : "Copy share code",
                                  systemImage: copiedShareCode
                                      ? "checkmark" : "doc.on.doc")
                        }
                        .frame(minHeight: Theme.tap)
                        .accessibilityHint(
                            "Copies your share code to the clipboard")
                    }
                    if model.profile.privateMode {
                        Button("Lock now") {
                            model.lock()
                            dismiss()
                        }
                        .frame(minHeight: Theme.tap)
                    }
                    Text("Private mode: turn it on or off, or change your code, in Edit profile above. A new code locks out the old one immediately — tell your group in person.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                #if os(macOS)
                Section("Keyboard shortcuts") {
                    LabeledContent("New message", value: "⌘N")
                    LabeledContent("Nearby", value: "⇧⌘N")
                    LabeledContent("Search", value: "⌘F")
                    LabeledContent("Settings", value: "⌘,")
                }
                #endif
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
            .sheet(isPresented: $showRelayGuide) {
                RelaySetupGuideView()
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



/// Forward a message to another nearby peer.
struct ForwardPickerView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var message: ChatMessage
    var body: some View {
        NavigationStack {
            List(model.peers.filter { !model.isBlocked($0.id) }) { peer in
                Button {
                    model.forward(message: message, to: peer)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(name: peer.name,
                                   colorIndex: peer.resolvedAvatarColorIndex,
                                   size: 40, isPrivate: peer.isPrivate,
                                   photoData: peer.avatarPhotoData)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(peer.name).foregroundStyle(.primary)
                            Text(peer.isConnected ? "Nearby now"
                                 : "Not in range — will queue")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Forward to…")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// Message details: time, state, reactions, reply/forward/edit.
struct MessageInfoView: View {
    @Environment(\.dismiss) var dismiss
    var message: ChatMessage
    var peer: Peer
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(message.displayText)
                        .textSelection(.enabled)
                }
                Section("Details") {
                    LabeledContent("From",
                                   value: message.outgoing
                                       ? "You" : peer.name)
                    LabeledContent("Sent", value: message.date.formatted(
                        date: .abbreviated, time: .standard))
                    LabeledContent("Status",
                                   value: message.state.rawValue
                                       .capitalized)
                    if message.edited == true {
                        LabeledContent("Edited", value: "Yes")
                    }
                    if message.forwarded == true {
                        LabeledContent("Forwarded", value: "Yes")
                    }
                    if message.starred == true {
                        LabeledContent("Starred", value: "Yes")
                    }
                    if let reactions = message.reactions,
                       !reactions.isEmpty {
                        LabeledContent("Reactions",
                                       value: reactions.values
                                           .sorted().joined(separator: " "))
                    }
                }
            }
            .navigationTitle("Message Info")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// All starred messages across conversations.
struct StarredMessagesView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                if model.starredMessages().isEmpty {
                    Text("No starred messages yet. Long-press a message and tap Star.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.starredMessages()) { message in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.peers.first {
                            $0.id == message.peerID
                        }?.name ?? "Unknown")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(message.displayText)
                        Text(message.date.formatted(
                            date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                    .swipeActions {
                        Button("Unstar") {
                            model.toggleStar(messageID: message.id)
                        }.tint(.orange)
                    }
                }
            }
            .navigationTitle("Starred")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

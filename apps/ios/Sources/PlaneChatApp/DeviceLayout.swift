import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Device-aware layout metrics.
///
/// The app was laid out around one width (~390pt) with fixed
/// 420pt content caps and 24pt padding, so on a real phone the
/// onboarding sheet clipped left/right and the avatar colour row
/// overflowed. These metrics are computed from the *actual*
/// window size (GeometryReader + safe area), the horizontal size
/// class, and the device idiom — so the same views fit an iPhone
/// SE/mini (320–375pt), a standard iPhone (390–402pt, e.g.
/// iPhone 14 at 390x844), a Pro Max (430–440pt), iPad (regular
/// width, split view included) and Mac, in either orientation
/// and in Split View / Stage Manager, where the window is
/// narrower than the device.
enum DeviceClass: Equatable {
    case smallPhone   // SE / mini / split-view narrow: <= 375pt wide
    case phone        // standard iPhone: 376...414pt
    case largePhone   // Pro Max / Plus: 415...599pt
    case tablet       // iPad regular width / Mac: >= 600pt
}

struct LayoutMetrics: Equatable {
    var deviceClass: DeviceClass = .phone
    /// Usable window width in points (safe-area aware).
    var windowWidth: CGFloat = 390
    var windowHeight: CGFloat = 844
    var isLandscape: Bool = false

    /// Page padding. Tighter on small phones so content gets the
    /// width, roomier on iPad.
    var horizontalPadding: CGFloat {
        switch deviceClass {
        case .smallPhone: return 16
        case .phone: return 20
        case .largePhone: return 24
        case .tablet: return 32
        }
    }

    /// Hard cap for sheet / onboarding content: never wider than
    /// the window minus padding (the old fixed 420pt cap plus
    /// 24pt padding needed 468pt and clipped on a 390pt phone),
    /// and never a stretched full-width column on iPad.
    var contentWidth: CGFloat {
        let available = max(280, windowWidth - horizontalPadding * 2)
        switch deviceClass {
        case .tablet: return min(available, 520)
        default: return min(available, 420)
        }
    }

    /// Side padding inside the chat thread / composer.
    var chatHorizontalPadding: CGFloat {
        switch deviceClass {
        case .smallPhone: return 12
        case .phone: return 16
        case .largePhone: return 16
        case .tablet: return 32
        }
    }

    /// Chat reading column (bubbles + composer). This is the
    /// width *inside* chatHorizontalPadding, so column + padding
    /// can never exceed the window. It used to be the full
    /// window width with padding added on top (390 + 40 = 430pt
    /// on an iPhone 14), which pushed bubbles, "Delivered" and
    /// the composer off both edges of the screen.
    var columnWidth: CGFloat {
        min(max(0, windowWidth - chatHorizontalPadding * 2), 760)
    }

    /// Empty space kept opposite a message bubble. Was a fixed
    /// 70pt, which starved bubbles on a 320pt SE.
    var bubbleGutter: CGFloat {
        switch deviceClass {
        case .smallPhone: return 44
        case .phone: return 60
        case .largePhone: return 72
        case .tablet: return 120
        }
    }

    var avatarSize: CGFloat {
        switch deviceClass {
        case .smallPhone: return 42
        case .phone: return 46
        case .largePhone: return 50
        case .tablet: return 52
        }
    }

    /// Hero avatar on onboarding / profile.
    var heroAvatarSize: CGFloat {
        switch deviceClass {
        case .smallPhone: return 76
        case .phone: return 88
        case .largePhone: return 96
        case .tablet: return 104
        }
    }

    var rowMinHeight: CGFloat {
        deviceClass == .smallPhone ? 62 : 68
    }

    /// Avatar colour swatches: 8 across must fit the content
    /// width. On a 390pt phone with 20pt padding that is
    /// (390 - 40) / 8 = 43pt per cell; the swatch scales down
    /// instead of overflowing, and the tap target stays >= 40.
    var swatchSize: CGFloat {
        let cell = contentWidth / 8
        return min(34, max(26, cell - 10))
    }
    var swatchCell: CGFloat { max(38, contentWidth / 8) }

    /// Minimum tap target (Apple HIG), never shrunk.
    var tapTarget: CGFloat { 44 }

    static func make(size: CGSize,
                     horizontalSizeClass: UserInterfaceSizeClass?) -> LayoutMetrics {
        var m = LayoutMetrics()
        m.windowWidth = size.width
        m.windowHeight = size.height
        m.isLandscape = size.width > size.height
        // Width wins over idiom: an iPad in a narrow Split View
        // column is a small phone layout, and a Pro Max in
        // landscape is a tablet-width layout.
        if horizontalSizeClass == .regular || size.width >= 600 {
            m.deviceClass = .tablet
        } else if size.width <= 375 {
            m.deviceClass = .smallPhone
        } else if size.width <= 414 {
            m.deviceClass = .phone
        } else {
            m.deviceClass = .largePhone
        }
        return m
    }
}

private struct LayoutMetricsKey: EnvironmentKey {
    static let defaultValue = LayoutMetrics()
}

extension EnvironmentValues {
    var layoutMetrics: LayoutMetrics {
        get { self[LayoutMetricsKey.self] }
        set { self[LayoutMetricsKey.self] = newValue }
    }
}

/// Wraps a view, measures the real window (safe area included
/// via GeometryReader) and publishes LayoutMetrics to the tree.
/// Recomputed on rotation / Split View resize automatically.
struct DeviceLayoutReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { geo in
            content()
                .frame(width: geo.size.width, height: geo.size.height)
                .environment(\.layoutMetrics,
                             LayoutMetrics.make(size: geo.size,
                                                horizontalSizeClass: sizeClass))
        }
    }
}

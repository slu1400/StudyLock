import SwiftUI
import AppKit

/// ألوان «موج» من DESIGN-TOKENS.md (فاتح وداكن).
/// قاعدة: لا نص أبيض فوق `teal` أو `amber`. استخدم `tealButton` و`amberScreen`.
enum Moj {
    static let background = dyn(0xEEF4F3, 0x0B1D20)
    static let surface = dyn(0xFFFFFF, 0x12292D)
    static let surfaceSoft = dyn(0xF6FAF9, 0x0F2427)
    static let ink = dyn(0x0B2E33, 0xE6F2F0)
    static let inkSecondary = dyn(0x2F4D52, 0xB9CFCC)
    static let muted = dyn(0x46646A, 0x93AEAB)
    static let faint = dyn(0x5E777B, 0x7A9592)
    static let primary = dyn(0x0B2E33, 0xE6F2F0)
    static let onPrimary = dyn(0xFFFFFF, 0x0B2E33)
    static let teal = dyn(0x0E9384, 0x2FB5A3)
    static let tealButton = dyn(0x0C7A6E, 0x0C7A6E)
    static let tealDeep = dyn(0x0B5F56, 0x9FE5DA)
    static let tealText = dyn(0x0B6B60, 0x5FD3C2)
    static let foam = dyn(0x7DD3C7, 0x7DD3C7)
    static let mint = dyn(0xD5EFEB, 0x173E3A)
    static let line = dyn(0xE1ECEA, 0x21403F)
    static let track = dyn(0xDCE9E7, 0x2C4F4F)
    static let outline = dyn(0x7E97A0, 0x6E8E8B)
    static let sand = dyn(0xF6E7CF, 0x3A2E1B)
    static let sandText = dyn(0x6B4108, 0xF2D9AE)
    static let amber = dyn(0xB7791F, 0xD39A45)
    static let amberScreen = dyn(0x94600F, 0x94600F)
    static let breakScreen = dyn(0x0C7A6E, 0x0C7A6E)
    static let pauseBlue = dyn(0x3E5C76, 0x3E5C76)
    static let mistakeBg = dyn(0xFBE4DD, 0x3D2019)
    static let mistakeText = dyn(0x8A2E17, 0xF4A58F)
    static let mistakeDot = dyn(0xE07A5F, 0xE07A5F)
    static let dangerBg = dyn(0xFDF3F2, 0x3A1A17)
    static let danger = dyn(0xB42318, 0xF49A8F)
    static let dangerLine = dyn(0xF3C7C2, 0x6B2C25)
    /// ظل البطاقات: ink بشفافية ٠٫٣٥ (في الداكن بدون ظل).
    static let shadow = Color(nsColor: NSColor(name: nil) { a in
        a.isDark ? .clear : NSColor(hex: 0x0B2E33).withAlphaComponent(0.35)
    })
    static let blob1 = dyn(0xCDEBE6, 0x12332F)
    static let blob2 = dyn(0xF6E7CF, 0x2A2416)
    /// الموجة اللي تحت الخلفية.
    static let wave = dyn(0xDCEEEB, 0x12302E)
    /// المد داخل كبسولة العداد.
    static let tide = dyn(0xE6F3F1, 0x173E3A)

    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in NSColor(hex: a.isDark ? dark : light) })
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua]).map { [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua].contains($0) } ?? false }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}

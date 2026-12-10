import SwiftUI
import AppKit

/// ألوان «موج» (النسخة 2 من DESIGN-SPEC): أساس هادي + لون لكل مادة + ألوان حالات واضحة.
/// قواعد: لا تدرجات، لا ظل ملوّن، لا بنفسجي/نيلي/وردي. نص أبيض فقط فوق `solid`.
enum Moj {
    // الأساس
    static let background = dyn(0xF1F6F5, 0x0B1D20)
    static let surface = dyn(0xFFFFFF, 0x12292D)
    static let surfaceSoft = dyn(0xF6FAF9, 0x0F2427)
    static let ink = dyn(0x0B2E33, 0xE6F2F0)
    static let inkSecondary = dyn(0x2F4D52, 0xB9CFCC)
    static let muted = dyn(0x46646A, 0x93AEAB)
    static let faint = dyn(0x5E777B, 0x7A9592)
    static let primary = dyn(0x0B2E33, 0xE6F2F0)
    static let onPrimary = dyn(0xFFFFFF, 0x0B2E33)
    static let line = dyn(0xE1ECEA, 0x21403F)
    static let track = dyn(0xDCE9E7, 0x2C4F4F)
    static let outline = dyn(0x7E97A0, 0x6E8E8B)

    // الهوية (التركوازي)
    static let teal = dyn(0x0E9384, 0x2FB5A3)
    static let tealButton = dyn(0x0C7A6E, 0x0C7A6E)
    static let tealDeep = dyn(0x0B5F56, 0x9FE5DA)
    static let tealText = dyn(0x0B6B60, 0x5FD3C2)
    static let mint = dyn(0xD5EFEB, 0x173E3A)

    // الحالات: نجاح / خطأ / تنبيه (الأكل) / إيقاف مؤقت
    static let success = MojTint(solid: 0x0C7A6E, soft: (0xD5EFEB, 0x173E3A), text: (0x0B5F56, 0x5FD3C2))
    static let error = MojTint(solid: 0xB42318, soft: (0xFBE4DD, 0x3D2019), text: (0x8A2E17, 0xF4A58F))
    static let warning = MojTint(solid: 0x94600F, soft: (0xF6E7CF, 0x3A2E1B), text: (0x6B4108, 0xF2D9AE))
    static let pause = MojTint(solid: 0x3E5C76, soft: (0xE4ECF3, 0x1E2B38), text: (0x2F4A63, 0xA9C3DB))

    // أسماء قديمة (تبقى عشان الشاشات) مربوطة بألوان الحالات
    static let sand = warning.soft
    static let sandText = warning.text
    static let amber = dyn(0xA8620B, 0xD39A45)
    static let amberScreen = dyn(0x94600F, 0x94600F)
    static let breakScreen = dyn(0x0C7A6E, 0x0C7A6E)
    static let pauseBlue = dyn(0x3E5C76, 0x3E5C76)
    static let mistakeBg = error.soft
    static let mistakeText = error.text
    static let mistakeDot = dyn(0xC2492F, 0xE07A5F)
    static let dangerBg = dyn(0xFDF3F2, 0x3A1A17)
    static let danger = dyn(0xB42318, 0xF49A8F)
    static let dangerLine = dyn(0xF3C7C2, 0x6B2C25)
    /// الموجة اللي تحت الخلفية.
    static let wave = dyn(0xDCEEEB, 0x12302E)
    /// المد داخل كبسولة العداد.
    static let tide = dyn(0xE3F1EF, 0x173E3A)

    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in NSColor(hex: a.isDark ? dark : light) })
    }

    static func fixed(_ hex: UInt32) -> Color { Color(nsColor: NSColor(hex: hex)) }
}

/// لون بثلاث درجات: `solid` للتعبئة (والنص عليه أبيض)، `soft` للخلفيات، `text` للنص فوق soft أو الأبيض.
struct MojTint: Equatable {
    let solidHex: UInt32
    let softHex: (UInt32, UInt32)
    let textHex: (UInt32, UInt32)

    init(solid: UInt32, soft: (UInt32, UInt32), text: (UInt32, UInt32)) {
        solidHex = solid; softHex = soft; textHex = text
    }

    var solid: Color { Moj.fixed(solidHex) }
    var soft: Color { Moj.dyn(softHex.0, softHex.1) }
    var text: Color { Moj.dyn(textHex.0, textHex.1) }
    /// رغوة الموج: solid أفتح 30% (خلطة ثابتة مع الأبيض، مو تدرج).
    var foam: Color {
        let c = NSColor(hex: solidHex)
        return Color(nsColor: c.blended(withFraction: 0.32, of: .white) ?? c)
    }

    static func == (a: MojTint, b: MojTint) -> Bool { a.solidHex == b.solidHex }

    /// لون الهوية (التركوازي) لما ما فيه مادة.
    static let brand = Moj.success
}

/// ألوان المواد وأيقوناتها.
enum SubjectStyle {
    static let math = MojTint(solid: 0x2B64B0, soft: (0xE3EDF9, 0x1C2A3E), text: (0x1F4F8F, 0x8DB8F0))
    static let physics = MojTint(solid: 0xA8620B, soft: (0xF8EBD3, 0x3A2C14), text: (0x7A4608, 0xE8B15C))
    static let chemistry = MojTint(solid: 0xC2492F, soft: (0xFBE5DF, 0x40211B), text: (0x95321C, 0xF29A86))
    static let biology = MojTint(solid: 0x2F8046, soft: (0xE1F1E5, 0x1B3524), text: (0x1F5E31, 0x7FCB92))
    static let skills = MojTint(solid: 0x0C7A6E, soft: (0xD5EFEB, 0x173E3A), text: (0x0B5F56, 0x5FD3C2))
    static let spare = [
        MojTint(solid: 0x3B8A8F, soft: (0xDDEFF0, 0x173538), text: (0x245F63, 0x8ACFD3)),
        MojTint(solid: 0x8A6A2F, soft: (0xF1E8D6, 0x332A18), text: (0x634B1E, 0xD9BE85)),
    ]

    static func tint(_ id: String?) -> MojTint {
        guard let id else { return .brand }
        switch id.lowercased() {
        case "math", "mathematics": return math
        case "physics": return physics
        case "chemistry": return chemistry
        case "biology": return biology
        case "skills": return skills
        default:
            let h = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
            return spare[h % spare.count]
        }
    }

    static func icon(_ id: String?) -> String {
        switch (id ?? "").lowercased() {
        case "math", "mathematics": return "x.squareroot"
        case "physics": return "atom"
        case "chemistry": return "flask"
        case "biology": return "leaf"
        case "skills": return "lightbulb"
        default: return "book"
        }
    }
}

private struct TintKey: EnvironmentKey { static let defaultValue: MojTint = .brand }
extension EnvironmentValues {
    /// لون المادة الحالية (للأزرار والخزان وشريط التقدم).
    var mojTint: MojTint {
        get { self[TintKey.self] }
        set { self[TintKey.self] = newValue }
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

// MARK: - تفضيلات الشكل (المظهر والخط)

/// تُحفظ في UserDefaults للتطبيق. الافتراضي: فاتح، والخط «أ» (Rubik للعناوين).
@MainActor @Observable
final class MojPrefs {
    static let shared = MojPrefs()

    enum Appearance: String, CaseIterable { case light, dark, system }
    enum FontSet: String, CaseIterable { case a, b, c }
    /// حجم خط النص: عادي، كبير، أكبر.
    enum TextSize: String, CaseIterable {
        case normal, large, larger
        var scale: CGFloat { switch self { case .normal: return 1; case .large: return 1.12; case .larger: return 1.25 } }
    }

    private(set) var appearance: Appearance
    private(set) var fontSet: FontSet
    /// الأصوات الهادئة (نهاية الجلسة، قبل نهاية البريك، الرجوع، الهدف اليومي).
    private(set) var soundsOn: Bool
    private(set) var textSize: TextSize

    private init() {
        appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: "moj.appearance") ?? "") ?? .light
        fontSet = FontSet(rawValue: UserDefaults.standard.string(forKey: "moj.fontSet") ?? "") ?? .a
        soundsOn = UserDefaults.standard.object(forKey: "moj.sounds") as? Bool ?? true
        textSize = TextSize(rawValue: UserDefaults.standard.string(forKey: "moj.textSize") ?? "") ?? .normal
        MojFont.current = fontSet
        MojFont.textScale = textSize.scale
    }

    func setTextSize(_ t: TextSize) {
        UserDefaults.standard.set(t.rawValue, forKey: "moj.textSize")
        MojFont.textScale = t.scale
        MojFont.clearCache()
        textSize = t
    }

    func setSoundsOn(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "moj.sounds")
        soundsOn = on
        if on { Sounds.play(.goal, force: true) }
    }

    func setAppearance(_ a: Appearance) {
        UserDefaults.standard.set(a.rawValue, forKey: "moj.appearance")
        appearance = a
        apply()
    }

    func setFontSet(_ f: FontSet) {
        UserDefaults.standard.set(f.rawValue, forKey: "moj.fontSet")
        MojFont.current = f
        MojFont.clearCache()
        fontSet = f
    }

    func apply() {
        switch appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }
}

// MARK: - الأصوات

/// أصوات النظام الخفيفة بصوت منخفض. تنكتم من الإعدادات.
@MainActor
enum Sounds {
    enum Cue {
        case sessionEnd, lastMinute, backToStudy, goal
        var name: String {
            switch self {
            case .sessionEnd: return "Glass"
            case .lastMinute: return "Tink"
            case .backToStudy: return "Pop"
            case .goal: return "Hero"
            }
        }
    }

    static func play(_ cue: Cue, force: Bool = false) {
        guard force || MojPrefs.shared.soundsOn else { return }
        guard let s = NSSound(named: NSSound.Name(cue.name))?.copy() as? NSSound else { return }
        s.volume = 0.35
        s.play()
    }
}

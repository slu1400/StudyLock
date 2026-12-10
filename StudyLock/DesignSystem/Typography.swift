import SwiftUI
import CoreText
import AppKit

/// الخطوط (كلها OFL ومضمّنة): النص Readex Pro دائماً، والعناوين والأرقام الكبيرة حسب التركيبة:
/// أ = Rubik (مستدير، الافتراضي)، ب = Baloo Bhaijaan 2 (مستدير جداً)، ج = Readex Pro بوزن أثقل.
enum MojFont {
    static var current: MojPrefs.FontSet = .a
    /// تكبير خط النص (العناوين الكبيرة ما تتغير عشان ما يخرب التخطيط).
    static var textScale: CGFloat = 1

    static func registerBundledFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in files where ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// العناوين والأرقام الكبيرة.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        Font(nsFont(display: true, size: size, weight: weight))
    }

    /// النص. أقل مقاس 13.
    static func text(_ size: CGFloat = 16, _ weight: Font.Weight = .regular) -> Font {
        let base = max(13, size)
        return Font(nsFont(display: false, size: textScale == 1 ? base : (base * textScale).rounded(), weight: weight))
    }

    // الخطوط «متغيّرة» (variable): نحدد الوزن بمحور wght مباشرة عشان يطلع نفس وزن التصميم بالضبط.
    private static var cache: [String: NSFont] = [:]
    private static let lock = NSLock()

    static func clearCache() { lock.lock(); cache = [:]; lock.unlock() }

    private enum Family { case readex, rubik, baloo
        var names: [String] {
            switch self {
            case .readex: return ["ReadexPro-Regular", "Readex Pro"]
            case .rubik: return ["Rubik-Light", "Rubik-Regular", "Rubik"]
            case .baloo: return ["BalooBhaijaan2-Regular", "Baloo Bhaijaan 2"]
            }
        }
        var family: String {
            switch self { case .readex: return "Readex Pro"; case .rubik: return "Rubik"; case .baloo: return "Baloo Bhaijaan 2" }
        }
        var range: ClosedRange<Int> {
            switch self { case .readex: return 200...700; case .rubik: return 300...900; case .baloo: return 400...800 }
        }
    }

    static func nsFont(display: Bool, size: CGFloat, weight: Font.Weight) -> NSFont {
        let fam: Family = !display ? .readex : (current == .a ? .rubik : current == .b ? .baloo : .readex)
        var w = wght(weight)
        // ج: العناوين Readex بوزن أثقل شوي. Rubik وBaloo أثقل بصرياً فنخففهم درجة.
        if display && fam == .readex { w = max(w, 600) }
        if display && fam == .rubik { w = max(400, w - 50) }
        if display && fam == .baloo { w = max(500, w - 50) }
        w = min(fam.range.upperBound, max(fam.range.lowerBound, w))
        let key = "\(fam)-\(size)-\(w)"
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        var base: NSFont? = nil
        for n in fam.names { if let f = NSFont(name: n, size: size) { base = f; break } }
        if base == nil {
            base = NSFontManager.shared.font(withFamily: fam.family, traits: [], weight: 5, size: size)
        }
        guard let base else { return NSFont.systemFont(ofSize: size, weight: .regular) }
        let tag = NSNumber(value: 0x7767_6874) // 'wght'
        let desc = base.fontDescriptor.addingAttributes([.variation: [tag: NSNumber(value: Double(w))]])
        let f = NSFont(descriptor: desc, size: size) ?? base
        cache[key] = f
        return f
    }

    private static func wght(_ weight: Font.Weight) -> Int {
        switch weight {
        case .ultraLight, .thin: return 200
        case .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold, .heavy, .black: return 700
        default: return 400
        }
    }
}

extension View {
    func mojText(_ size: CGFloat = 16, _ weight: Font.Weight = .regular, _ color: Color = Moj.ink) -> some View {
        font(MojFont.text(size, weight)).foregroundStyle(color)
    }
    func mojDisplay(_ size: CGFloat, _ weight: Font.Weight = .semibold, _ color: Color = Moj.ink) -> some View {
        font(MojFont.display(size, weight)).foregroundStyle(color)
    }
}

// MARK: - الأرقام الهندية

enum AR {
    private static let table: [Character] = ["٠", "١", "٢", "٣", "٤", "٥", "٦", "٧", "٨", "٩"]

    /// يحول أي أرقام إنجليزية في النص لأرقام هندية.
    /// الأرقام كلها إنجليزية (طلب الطالب). يحوّل أي رقم هندي من المنسّقات لإنجليزي.
    static func digits(_ s: String) -> String {
        String(s.map { ch -> Character in
            if let i = table.firstIndex(of: ch) { return Character(String(i)) }
            if ch == "." { return "." }
            if ch == "%" { return "%" }
            return ch
        })
    }

    static func n(_ v: Int) -> String { digits(String(v)) }

    /// يحول الأرقام الهندية لإنجليزية (لإدخال الرقم السري والحاسبة).
    static func latinDigits(_ s: String) -> String {
        String(s.map { ch in
            if let i = table.firstIndex(of: ch) { return Character(String(i)) }
            return ch
        })
    }

    static func percent(_ v: Double) -> String { String(Int(v.rounded())) + "%" }

    /// 24:10 أو 1:05:00
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return digits(h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec))
    }

    /// «1 ساعة و20 دقيقة» بشكل مختصر: 1:20 س
    static func duration(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 60 { return n(m) + " د" }
        return digits(String(format: "%d:%02d", m / 60, m % 60)) + " س"
    }

    static func minutesWord(_ m: Int) -> String {
        switch m {
        case 1: return "دقيقة"
        case 2: return "دقيقتين"
        case 3...10: return n(m) + " دقائق"
        default: return n(m) + " دقيقة"
        }
    }

    static func daysWord(_ d: Int) -> String {
        switch d {
        case 0: return "أقل من يوم"
        case 1: return "يوم"
        case 2: return "يومين"
        case 3...10: return n(d) + " أيام"
        default: return n(d) + " يوم"
        }
    }

    static func lessonsWord(_ c: Int) -> String {
        switch c {
        case 1: return "درس"
        case 2: return "درسين"
        case 3...10: return n(c) + " دروس"
        default: return n(c) + " درس"
        }
    }

    static func time(_ d: Date, tz: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar@numbers=latn")
        f.timeZone = tz
        f.dateFormat = "h:mm"
        return digits(f.string(from: d))
    }

    static func date(_ d: Date, tz: TimeZone = .current, style: String = "EEEE d MMMM") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar@numbers=latn")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = style
        return digits(f.string(from: d))
    }
}

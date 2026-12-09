import SwiftUI
import CoreText
import AppKit

/// الخطوط: El Messiri للعناوين والأرقام الكبيرة، وReadex Pro للنص. الاثنين OFL ومضمّنين.
enum MojFont {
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

    /// النص. أقل مقاس ١٣.
    static func text(_ size: CGFloat = 16, _ weight: Font.Weight = .regular) -> Font {
        Font(nsFont(display: false, size: max(13, size), weight: weight))
    }

    // الخطين «متغيّرين» (variable): نحدد الوزن بمحور wght مباشرة عشان يطلع نفس وزن التصميم بالضبط.
    private static var cache: [String: NSFont] = [:]
    private static let lock = NSLock()

    static func nsFont(display: Bool, size: CGFloat, weight: Font.Weight) -> NSFont {
        let w = wght(weight, display: display)
        let key = "\(display)-\(size)-\(w)"
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        let names = display ? ["ElMessiri-Regular", "El Messiri"] : ["ReadexPro-Regular", "Readex Pro"]
        var base: NSFont? = nil
        for n in names { if let f = NSFont(name: n, size: size) { base = f; break } }
        if base == nil {
            base = NSFontManager.shared.font(withFamily: display ? "El Messiri" : "Readex Pro", traits: [], weight: 5, size: size)
        }
        guard let base else { return NSFont.systemFont(ofSize: size, weight: .regular) }
        let tag = NSNumber(value: 0x7767_6874) // 'wght'
        let desc = base.fontDescriptor.addingAttributes([.variation: [tag: NSNumber(value: Double(w))]])
        let f = NSFont(descriptor: desc, size: size) ?? base
        cache[key] = f
        return f
    }

    private static func wght(_ weight: Font.Weight, display: Bool) -> Int {
        let v: Int
        switch weight {
        case .ultraLight, .thin: v = 200
        case .light: v = 300
        case .medium: v = 500
        case .semibold: v = 600
        case .bold, .heavy, .black: v = 700
        default: v = 400
        }
        // El Messiri من ٤٠٠ إلى ٧٠٠، وReadex Pro من ١٦٠ إلى ٧٠٠.
        return display ? max(400, min(700, v)) : max(200, min(700, v))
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
    static func digits(_ s: String) -> String {
        String(s.map { ch in
            if let v = ch.wholeNumberValue, ch.isASCII { return table[v] }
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

    static func percent(_ v: Double) -> String { digits(String(Int(v.rounded()))) + "٪" }

    /// ٢٤:١٠ أو ١:٠٥:٠٠
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return digits(h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec))
    }

    /// «١ ساعة و٢٠ دقيقة» بشكل مختصر: ١:٢٠ س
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
        f.locale = Locale(identifier: "ar")
        f.timeZone = tz
        f.dateFormat = "h:mm"
        return digits(f.string(from: d))
    }

    static func date(_ d: Date, tz: TimeZone = .current, style: String = "EEEE d MMMM") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = style
        return digits(f.string(from: d))
    }
}

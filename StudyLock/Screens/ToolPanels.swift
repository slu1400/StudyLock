import SwiftUI
import Foundation

// MARK: - الحاسبة العلمية

struct CalculatorPanel: View {
    @Environment(AppModel.self) private var model
    @State private var expr = ""
    @State private var result = ""

    private let keys: [String] = ["sin", "cos", "tan", "√", "C",
                                  "ln", "log", "^", "x²", "⌫",
                                  "7", "8", "9", "(", ")",
                                  "4", "5", "6", "×", "÷",
                                  "1", "2", "3", "+", "−",
                                  "0", ".", "π", "e", "="]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("الحاسبة").mojText(16, .semibold)
                Spacer()
                Button { model.calcOpen = false } label: { Image(systemName: "xmark") }.buttonStyle(.mojGhost).accessibilityLabel("إغلاق الحاسبة")
            }
            VStack(alignment: .trailing, spacing: 4) {
                Text(AR.digits(expr.isEmpty ? " " : expr)).mojText(16, .regular, Moj.muted).lineLimit(1).truncationMode(.head)
                // النتيجة الفاضية فراغ مو «٠».
                Text(AR.digits(result.isEmpty ? " " : result)).font(MojFont.display(32, .bold)).lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Moj.surfaceSoft))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 6), count: 5), spacing: 6) {
                ForEach(keys, id: \.self) { k in
                    Button { press(k) } label: {
                        Text(AR.digits(k)).font(MojFont.text(15, .medium))
                            .frame(width: 58, height: 44)
                            .background(RoundedRectangle(cornerRadius: 12).fill(k == "=" ? Moj.tealButton : (Int(k) != nil || k == "." ? Moj.surface : Moj.surfaceSoft)))
                            .foregroundStyle(k == "=" ? .white : Moj.ink)
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Moj.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("الزوايا بالدرجات").mojText(13, .regular, Moj.muted)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(18)
        .frame(width: 340)
        .mojCard(radius: 24)
    }

    private func press(_ k: String) {
        model.userActivity()
        switch k {
        case "C": expr = ""; result = ""
        case "⌫": if !expr.isEmpty { expr.removeLast() }
        case "=":
            if let v = MathParser(expr).evaluate() { result = MathParser.format(v) } else { result = "خطأ" }
        case "sin", "cos", "tan", "ln", "log": expr += k + "("
        case "√": expr += "√("
        case "x²": expr += "^2"
        default: expr += k
        }
    }
}

/// محلل بسيط: + − × ÷ ^ وأقواس ودوال، بأولويات صحيحة.
struct MathParser {
    private let chars: [Character]
    private var i = 0

    init(_ s: String) { chars = Array(s.replacingOccurrences(of: " ", with: "")) }

    static func format(_ v: Double) -> String {
        if v.isNaN || v.isInfinite { return "خطأ" }
        if abs(v - v.rounded()) < 1e-10 && abs(v) < 1e15 { return String(Int(v.rounded())) }
        var s = String(format: "%.10g", v)
        if s.contains("e") { return s }
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    func evaluate() -> Double? {
        var p = self
        guard let v = p.expression(), p.i == p.chars.count else { return nil }
        return v
    }

    private var peek: Character? { i < chars.count ? chars[i] : nil }

    private mutating func expression() -> Double? {
        guard var v = term() else { return nil }
        while let c = peek, c == "+" || c == "−" || c == "-" {
            i += 1
            guard let r = term() else { return nil }
            v = c == "+" ? v + r : v - r
        }
        return v
    }

    private mutating func term() -> Double? {
        guard var v = power() else { return nil }
        while let c = peek, c == "×" || c == "÷" || c == "*" || c == "/" {
            i += 1
            guard let r = power() else { return nil }
            v = (c == "×" || c == "*") ? v * r : v / r
        }
        return v
    }

    private mutating func power() -> Double? {
        guard let b = unary() else { return nil }
        if peek == "^" {
            i += 1
            guard let e = power() else { return nil }
            return pow(b, e)
        }
        return b
    }

    private mutating func unary() -> Double? {
        if peek == "−" || peek == "-" { i += 1; return unary().map { -$0 } }
        return primary()
    }

    private mutating func primary() -> Double? {
        guard let c = peek else { return nil }
        if c == "(" {
            i += 1
            let v = expression()
            if peek == ")" { i += 1 }
            return v
        }
        if c == "π" { i += 1; return .pi }
        if c == "e" { i += 1; return M_E }
        for (name, f) in Self.functions where startsWord(name) {
            i += name.count
            guard let arg = primary() else { return nil }
            return f(arg)
        }
        if c.isNumber || c == "." {
            var s = ""
            while let d = peek, d.isNumber || d == "." { s.append(d); i += 1 }
            return Double(AR.latinDigits(s))
        }
        return nil
    }

    private func startsWord(_ w: String) -> Bool {
        let wc = Array(w)
        guard i + wc.count <= chars.count else { return false }
        return Array(chars[i..<i + wc.count]) == wc
    }

    private static let functions: [(String, (Double) -> Double)] = [
        ("sin", { sin($0 * .pi / 180) }), ("cos", { cos($0 * .pi / 180) }), ("tan", { tan($0 * .pi / 180) }),
        ("ln", { log($0) }), ("log", { log10($0) }), ("√", { sqrt($0) }),
    ]
}

// MARK: - المسودة

struct Stroke: Codable, Hashable {
    var points: [CGPoint]
}

struct ScratchpadPanel: View {
    @Environment(AppModel.self) private var model
    let lessonKey: String
    let title: String
    @State private var drawing = false
    @State private var text = ""
    @State private var strokes: [Stroke] = []
    @State private var current: Stroke?

    private var fileURL: URL {
        DevPaths.notesDir.appendingPathComponent(lessonKey.replacingOccurrences(of: "/", with: "_") + ".json")
    }

    private struct Saved: Codable { var text: String; var strokes: [Stroke] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("مسودة \(title)").mojText(16, .semibold).lineLimit(1)
                Spacer()
                Button { model.notesOpen = false } label: { Image(systemName: "xmark") }.buttonStyle(.mojGhost).accessibilityLabel("إغلاق المسودة")
            }
            HStack {
                Segmented(options: [(false, "كتابة"), (true, "رسم")], selection: $drawing)
                Spacer()
                if drawing { Button("امسح الرسم") { strokes = []; save() }.buttonStyle(.moj(.ghost, size: 13, height: 36)) }
            }
            if drawing {
                Canvas { g, _ in
                    for s in strokes + (current.map { [$0] } ?? []) {
                        var p = Path()
                        if let f = s.points.first { p.move(to: f) }
                        s.points.dropFirst().forEach { p.addLine(to: $0) }
                        g.stroke(p, with: .color(Moj.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(Moj.surfaceSoft))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if current == nil { current = Stroke(points: []) }
                        current?.points.append(v.location)
                    }
                    .onEnded { _ in
                        if let c = current { strokes.append(c) }
                        current = nil
                        save()
                        model.userActivity()
                    })
                .environment(\.layoutDirection, .leftToRight)
            } else {
                TextEditor(text: $text)
                    .font(MojFont.text(15))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Moj.surfaceSoft))
                    .modifier(NoWritingTools())
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("اكتب ملاحظاتك أو حل المسألة هنا. تنحفظ مع الدرس.").mojText(14, .regular, Moj.faint).padding(14).allowsHitTesting(false)
                        }
                    }
                    .onChange(of: text) { _, _ in save() }
            }
        }
        .padding(18)
        .frame(width: 400, height: 440)
        .mojCard(radius: 24)
        .onAppear(perform: load)
    }

    private func load() {
        guard let d = try? Data(contentsOf: fileURL), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        text = s.text
        strokes = s.strokes
    }

    private func save() {
        if let d = try? JSONEncoder().encode(Saved(text: text, strokes: strokes)) { try? d.write(to: fileURL, options: .atomic) }
    }
}

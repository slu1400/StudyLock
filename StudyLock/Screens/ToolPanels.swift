import SwiftUI
import Foundation

// MARK: - الحاسبة العلمية

struct CalculatorPanel: View {
    @Environment(AppModel.self) private var model
    @State private var expr = ""
    @State private var result = ""

    private let keys: [String] = ["C", "⌫", "(", ")", "÷",
                                  "sin", "7", "8", "9", "×",
                                  "cos", "4", "5", "6", "−",
                                  "√", "1", "2", "3", "+",
                                  "x²", "π", "0", ".", "=",
                                  "tan", "ln", "log", "^", "e"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("الحاسبة").mojDisplay(18, .bold)
                Spacer()
                closeButton("إغلاق الحاسبة") { model.calcOpen = false }
            }
            .environment(\.layoutDirection, .rightToLeft)
            VStack(alignment: .trailing, spacing: 2) {
                Text(AR.digits(expr.isEmpty ? " " : expr)).mojText(13, .regular, Moj.muted).lineLimit(1).truncationMode(.head)
                // النتيجة الفاضية فراغ مو «٠».
                Text(AR.digits(result.isEmpty ? " " : result)).font(MojFont.display(28, .semibold)).lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .bottomTrailing)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                ForEach(keys, id: \.self) { k in
                    let digit = Int(k) != nil || k == "."
                    Button { press(k) } label: {
                        Text(AR.digits(k)).font(MojFont.text(16))
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(k == "=" ? Moj.tealButton : (digit ? Moj.background : Moj.mint)))
                            .foregroundStyle(k == "=" ? Color.white : (digit ? Moj.ink : Moj.tealDeep))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("الزوايا بالدرجات").mojText(12.5, .regular, Moj.muted)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(16)
        .frame(width: 300)
        .mojCard(radius: 28)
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
                Text("مسودة \(title)").mojDisplay(18, .bold).lineLimit(1)
                Spacer()
                closeButton("إغلاق المسودة") { model.notesOpen = false }
            }
            HStack {
                HStack(spacing: 2) {
                    PillButton(title: "كتابة", on: !drawing) { drawing = false }
                    PillButton(title: "رسم", on: drawing) { drawing = true }
                }
                .padding(4)
                .background(Capsule().fill(Moj.surface))
                .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
                Spacer()
                if drawing {
                    Button { strokes = []; save() } label: {
                        Text("امسح الرسم").font(MojFont.text(13.5)).foregroundStyle(Moj.muted)
                            .padding(.horizontal, 12).frame(height: 34).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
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
                    .lineSpacing(8)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
                    .modifier(NoWritingTools())
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("اكتب ملاحظاتك أو حل المسألة هنا. تنحفظ مع الدرس.").mojText(14, .regular, Moj.faint).padding(14).allowsHitTesting(false)
                        }
                    }
                    .onChange(of: text) { _, _ in save() }
            }
        }
        .padding(16)
        .frame(width: 340, height: 480)
        .mojCard(radius: 28)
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

/// زر ✕ الصغير في رأس اللوحات.
private func closeButton(_ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Moj.muted)
            .frame(width: 32, height: 32)
            .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
}

// MARK: - ورقة القوانين والملخصات السريعة

struct FormulaItem: Hashable {
    let name: String
    let formula: String
}

struct FormulaSection: Hashable {
    let title: String
    let items: [FormulaItem]
}

/// قوانين وملخصات سريعة لكل مادة (للمراجعة، مو بديل عن الدرس).
enum FormulaSheets {
    static func sections(for subjectId: String) -> [FormulaSection] {
        switch subjectId {
        case "math": return math
        case "physics": return physics
        case "chemistry": return chemistry
        case "biology": return biology
        default: return []
        }
    }

    private static func s(_ title: String, _ items: [(String, String)]) -> FormulaSection {
        FormulaSection(title: title, items: items.map { FormulaItem(name: $0.0, formula: $0.1) })
    }

    static let math: [FormulaSection] = [
        s("الجبر", [
            ("مربع مجموع", "(a + b)² = a² + 2ab + b²"),
            ("فرق مربعين", "a² − b² = (a − b)(a + b)"),
            ("القانون العام", "x = (−b ± √(b² − 4ac)) / 2a"),
            ("المميز", "Δ = b² − 4ac"),
            ("الأسس", "aᵐ · aⁿ = aᵐ⁺ⁿ ، (aᵐ)ⁿ = aᵐⁿ ، a⁰ = 1"),
            ("اللوغاريتم", "log(xy) = log x + log y ، log xⁿ = n log x"),
        ]),
        s("المتتابعات", [
            ("حد حسابية", "aₙ = a₁ + (n − 1)d"),
            ("مجموع حسابية", "Sₙ = n(a₁ + aₙ) / 2"),
            ("حد هندسية", "aₙ = a₁ · rⁿ⁻¹"),
            ("مجموع هندسية", "Sₙ = a₁(1 − rⁿ) / (1 − r)"),
            ("هندسية لا نهائية", "S = a₁ / (1 − r) ، |r| < 1"),
        ]),
        s("الهندسة والإحداثيات", [
            ("فيثاغورس", "a² + b² = c²"),
            ("الدائرة", "A = πr² ، C = 2πr"),
            ("المثلث", "A = ½ × القاعدة × الارتفاع"),
            ("الأسطوانة", "V = πr²h"),
            ("المخروط", "V = ⅓ πr²h"),
            ("الكرة", "V = ⁴⁄₃ πr³ ، A = 4πr²"),
            ("المسافة", "d = √((x₂ − x₁)² + (y₂ − y₁)²)"),
            ("الميل", "m = (y₂ − y₁) / (x₂ − x₁)"),
            ("المنتصف", "((x₁ + x₂)/2 , (y₁ + y₂)/2)"),
        ]),
        s("المثلثات", [
            ("المتطابقة الأساسية", "sin²θ + cos²θ = 1"),
            ("الظل", "tan θ = sin θ / cos θ"),
            ("قانون الجيوب", "a / sin A = b / sin B = c / sin C"),
            ("قانون جيوب التمام", "c² = a² + b² − 2ab cos C"),
            ("ضعف الزاوية", "sin 2θ = 2 sin θ cos θ"),
            ("ضعف الزاوية", "cos 2θ = cos²θ − sin²θ"),
        ]),
        s("التفاضل والتكامل", [
            ("القوة", "(xⁿ)′ = n xⁿ⁻¹"),
            ("الضرب", "(uv)′ = u′v + uv′"),
            ("القسمة", "(u/v)′ = (u′v − uv′) / v²"),
            ("الدوال المثلثية", "(sin x)′ = cos x ، (cos x)′ = −sin x"),
            ("الأسية واللوغاريتمية", "(eˣ)′ = eˣ ، (ln x)′ = 1/x"),
            ("تكامل القوة", "∫ xⁿ dx = xⁿ⁺¹/(n + 1) + C"),
        ]),
        s("الاحتمالات والإحصاء", [
            ("الاتحاد", "P(A ∪ B) = P(A) + P(B) − P(A ∩ B)"),
            ("التباديل", "ₙPᵣ = n! / (n − r)!"),
            ("التوافيق", "ₙCᵣ = n! / (r! (n − r)!)"),
            ("الوسط الحسابي", "x̄ = Σx / n"),
        ]),
    ]

    static let physics: [FormulaSection] = [
        s("الحركة بتسارع ثابت", [
            ("السرعة", "v = v₀ + at"),
            ("الإزاحة", "x = v₀t + ½at²"),
            ("بدون زمن", "v² = v₀² + 2ax"),
            ("تسارع الجاذبية", "g ≈ 9.8 m/s²"),
        ]),
        s("القوة والزخم", [
            ("نيوتن الثاني", "F = ma"),
            ("الوزن", "W = mg"),
            ("الاحتكاك", "f = μN"),
            ("الزخم", "p = mv"),
            ("الدفع", "FΔt = Δp"),
        ]),
        s("الشغل والطاقة", [
            ("الشغل", "W = Fd cos θ"),
            ("الطاقة الحركية", "KE = ½mv²"),
            ("طاقة الوضع", "PE = mgh"),
            ("القدرة", "P = W / t"),
        ]),
        s("الحركة الدائرية والجاذبية", [
            ("التسارع المركزي", "a = v² / r"),
            ("القوة المركزية", "F = mv² / r"),
            ("الجذب العام", "F = G m₁m₂ / r²"),
        ]),
        s("الكهرباء", [
            ("أوم", "V = IR"),
            ("القدرة", "P = IV = I²R = V²/R"),
            ("توالي", "R = R₁ + R₂ + …"),
            ("توازي", "1/R = 1/R₁ + 1/R₂ + …"),
            ("كولوم", "F = k q₁q₂ / r² ، k = 9 × 10⁹"),
        ]),
        s("الموجات والحرارة والموائع", [
            ("سرعة الموجة", "v = fλ"),
            ("الزمن الدوري", "T = 1 / f"),
            ("طاقة الفوتون", "E = hf"),
            ("كمية الحرارة", "Q = mcΔT"),
            ("الكثافة", "ρ = m / V"),
            ("الضغط", "P = F / A"),
            ("ضغط السائل", "P = ρgh"),
        ]),
    ]

    static let chemistry: [FormulaSection] = [
        s("المول", [
            ("عدد المولات", "n = m / M"),
            ("عدد الجسيمات", "N = n × 6.02 × 10²³"),
            ("حجم مول غاز (STP)", "22.4 L"),
            ("نسبة المردود", "(الفعلي ÷ النظري) × 100"),
        ]),
        s("المحاليل", [
            ("المولارية", "M = n / V(L)"),
            ("المولالية", "m = n / kg مذيب"),
            ("التخفيف", "M₁V₁ = M₂V₂"),
            ("النسبة بالكتلة", "(كتلة المذاب ÷ كتلة المحلول) × 100"),
        ]),
        s("الغازات", [
            ("الغاز المثالي", "PV = nRT ، R = 0.0821 L·atm/(mol·K)"),
            ("بويل", "P₁V₁ = P₂V₂"),
            ("شارل", "V₁ / T₁ = V₂ / T₂"),
            ("العام", "P₁V₁ / T₁ = P₂V₂ / T₂"),
            ("كلفن", "K = °C + 273"),
        ]),
        s("الأحماض والقواعد", [
            ("pH", "pH = −log[H⁺]"),
            ("pOH", "pOH = −log[OH⁻]"),
            ("عند ٢٥°C", "pH + pOH = 14"),
            ("ثابت تأين الماء", "Kw = [H⁺][OH⁻] = 1.0 × 10⁻¹⁴"),
        ]),
        s("الطاقة", [
            ("الحرارة", "q = mcΔT"),
            ("المحتوى الحراري", "ΔH = ΣH نواتج − ΣH متفاعلات"),
        ]),
    ]

    static let biology: [FormulaSection] = [
        s("الوراثة", [
            ("هجين × هجين (صفة وحدة)", "ظاهري 3:1 ، جيني 1:2:1"),
            ("هجين × هجين (صفتين)", "9:3:3:1"),
            ("تلقيح اختباري مع متنحي", "1:1"),
            ("هاردي واينبرغ", "p + q = 1 ، p² + 2pq + q² = 1"),
        ]),
        s("DNA والبروتين", [
            ("تزاوج القواعد في DNA", "A–T ، G–C"),
            ("في RNA", "A–U ، G–C"),
            ("النسخ والترجمة", "النسخ في النواة ← الترجمة في الريبوسوم"),
            ("الكودون", "٣ قواعد = حمض أميني واحد"),
        ]),
        s("انقسام الخلية", [
            ("المتساوي", "خليتين متماثلتين 2n"),
            ("المنصّف", "٤ خلايا n"),
            ("المراحل", "تمهيدي ← استوائي ← انفصالي ← نهائي"),
        ]),
        s("الطاقة في الخلية", [
            ("البناء الضوئي", "6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂"),
            ("التنفس الخلوي", "C₆H₁₂O₆ + 6O₂ → 6CO₂ + 6H₂O + ATP"),
            ("انتقال الطاقة", "قاعدة ١٠٪ بين كل مستوى غذائي والتالي"),
        ]),
        s("التصنيف", [
            ("من الأعم للأخص", "مملكة ← شعبة ← طائفة ← رتبة ← فصيلة ← جنس ← نوع"),
        ]),
    ]
}

struct FormulaSheetPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let subject: Subject

    var body: some View {
        let sections = FormulaSheets.sections(for: subject.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("قوانين \(subject.name)").mojDisplay(18, .bold).lineLimit(1)
                Spacer()
                closeButton("إغلاق ورقة القوانين") { model.formulasOpen = false }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(sections, id: \.self) { sec in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(sec.title).mojText(13.5, .semibold, tint.text)
                            ForEach(sec.items, id: \.self) { item in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name).mojText(13, .regular, Moj.muted)
                                    Text(Self.isolated(item.formula)).font(MojFont.text(15, .medium)).foregroundStyle(Moj.ink)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Moj.surfaceSoft))
                            }
                        }
                    }
                    Text("ملخص سريع للمراجعة، التفاصيل في الدرس").mojText(13, .regular, Moj.faint)
                }
            }
            .scrollIndicators(.never)
        }
        .padding(16)
        .frame(width: 360, height: 520)
        .mojCard(radius: 28)
    }

    /// القوانين اللي تبدأ بحرف لاتيني تنعرض من اليسار لليمين حتى داخل الواجهة العربية.
    static func isolated(_ f: String) -> String {
        let firstLetter = f.unicodeScalars.first { CharacterSet.letters.contains($0) }
        guard let c = firstLetter, !(0x0600...0x06FF).contains(c.value) else { return f }
        return "\u{2066}" + f + "\u{2069}"
    }
}

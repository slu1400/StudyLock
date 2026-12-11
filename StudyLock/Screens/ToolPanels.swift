import SwiftUI
import Foundation
import AVFoundation
import WebKit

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
            VStack(alignment: .trailing, spacing: 2) {
                Text(AR.digits(expr.isEmpty ? " " : expr)).mojText(13, .regular, Moj.muted).lineLimit(1).truncationMode(.head)
                // النتيجة الفاضية فراغ مو «0».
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
        .padding(.horizontal, 14).padding(.bottom, 12)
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
        // ───── أولى ثانوي ─────
        s("١. التبرير والمستقيم", [
            ("الزاويتان المتتامتان: مجموعهما 90° (استخدمها لما يعطيك زاوية ويطلب متممتها)", "∠1 + ∠2 = 90°"),
            ("الزاويتان المتكاملتان / على مستقيم: مجموعهما 180°", "∠1 + ∠2 = 180°"),
            ("الزاويتان المتقابلتان بالرأس متطابقتان", "∠1 = ∠3"),
            ("مستقيمان متوازيان وقاطع: المتبادلتان والمتناظرتان متطابقتان", "∠متبادلة = ∠متبادلة ، ∠متناظرة = ∠متناظرة"),
            ("مستقيمان متوازيان وقاطع: الداخلتان على جهة واحدة مجموعهما 180°", "∠1 + ∠2 = 180°"),
            ("ميل المستقيم المار بنقطتين (لو سؤال عن الاتجاه أو التوازي)", "m = (y₂ − y₁) / (x₂ − x₁)"),
            ("المستقيمان المتوازيان ميلاهما متساويان", "m₁ = m₂"),
            ("المستقيمان المتعامدان حاصل ضرب ميليهما −1", "m₁ · m₂ = −1"),
            ("معادلة المستقيم بصيغة الميل والمقطع", "y = mx + b"),
            ("معادلة المستقيم بصيغة النقطة والميل", "y − y₁ = m(x − x₁)"),
            ("البعد بين نقطتين (طول القطعة)", "d = √((x₂ − x₁)² + (y₂ − y₁)²)"),
            ("منتصف القطعة", "M = ((x₁ + x₂)/2 , (y₁ + y₂)/2)"),
        ]),
        s("٢. المثلث", [
            ("مجموع زوايا المثلث", "∠A + ∠B + ∠C = 180°"),
            ("الزاوية الخارجية = مجموع الداخليتين البعيدتين عنها", "∠خارجية = ∠A + ∠B"),
            ("المثلث متطابق الضلعين: زاويتا القاعدة متطابقتان", "AB = AC ⇒ ∠B = ∠C"),
            ("متباينة المثلث: أي ضلعين مجموعهما أكبر من الثالث (للتأكد هل ثلاثة أطوال تكوّن مثلث)", "a + b > c"),
            ("نظرية فيثاغورس في المثلث القائم", "a² + b² = c²"),
            ("مثلث 45°−45°−90°: الوتر = الضلع × √2", "c = a√2"),
            ("مثلث 30°−60°−90°: الضلع المقابل لـ30° = نصف الوتر، والمقابل لـ60° = ½ الوتر × √3", "a = c/2 ، b = a√3"),
            ("مساحة المثلث", "A = ½ × القاعدة × الارتفاع"),
            ("القطعة المنصفة (تصل منتصفي ضلعين): توازي الضلع الثالث وطولها نصفه", "DE = ½ BC"),
            ("متوسطات المثلث تتقاطع في نقطة تبعد ⅔ المتوسط عن الرأس", "AG = ⅔ AD"),
        ]),
        s("٣. المضلعات والأشكال الرباعية", [
            ("مجموع الزوايا الداخلية لمضلع عدد أضلاعه n", "S = (n − 2) × 180°"),
            ("قياس الزاوية الداخلية لمضلع منتظم", "∠ = (n − 2) × 180° / n"),
            ("مجموع الزوايا الخارجية لأي مضلع محدب", "360°"),
            ("متوازي الأضلاع: كل ضلعين متقابلين متطابقان، والزوايا المتقابلة متطابقة، والقطران ينصف كل منهما الآخر", "AB = CD ، AD = BC"),
            ("مساحة متوازي الأضلاع", "A = القاعدة × الارتفاع"),
            ("مساحة المعين (من القطرين)", "A = ½ d₁ d₂"),
            ("مساحة شبه المنحرف", "A = ½ (b₁ + b₂) h"),
            ("القطعة المتوسطة في شبه المنحرف", "m = ½ (b₁ + b₂)"),
            ("مساحة المستطيل ومحيطه", "A = L × W ، P = 2(L + W)"),
        ]),
        s("٤. التشابه والتحويلات", [
            ("تشابه مثلثين: الأضلاع المتناظرة متناسبة", "AB / DE = BC / EF = AC / DF"),
            ("نسبة محيطي مضلعين متشابهين = نسبة التشابه", "P₁ / P₂ = k"),
            ("نسبة مساحتي مضلعين متشابهين = مربع نسبة التشابه", "A₁ / A₂ = k²"),
            ("التناسب: حاصل ضرب الطرفين = حاصل ضرب الوسطين", "a/b = c/d ⇒ ad = bc"),
            ("الانسحاب: أضف الإزاحة لكل نقطة", "(x, y) → (x + a, y + b)"),
            ("الانعكاس حول محور x", "(x, y) → (x, −y)"),
            ("الانعكاس حول محور y", "(x, y) → (−x, y)"),
            ("الانعكاس حول المستقيم y = x", "(x, y) → (y, x)"),
            ("الدوران 90° عكس عقارب الساعة حول نقطة الأصل", "(x, y) → (−y, x)"),
            ("الدوران 180° حول نقطة الأصل", "(x, y) → (−x, −y)"),
            ("التمدد بمعامل k حول نقطة الأصل", "(x, y) → (kx, ky)"),
        ]),
        s("٥. الدائرة", [
            ("محيط الدائرة", "C = 2πr = πd"),
            ("مساحة الدائرة", "A = πr²"),
            ("طول القوس: الزاوية المركزية ÷ 360 × المحيط", "l = (θ / 360°) × 2πr"),
            ("مساحة القطاع الدائري", "A = (θ / 360°) × πr²"),
            ("قياس القوس = قياس الزاوية المركزية المقابلة له", "قوس AB = ∠AOB"),
            ("الزاوية المحيطية = نصف القوس المقابل لها", "∠ = ½ قوس"),
            ("الزاوية المحيطية المرسومة على قطر = 90°", "∠ = 90°"),
            ("الزاوية الناتجة عن مماس ووتر = نصف القوس المقابل لها", "∠ = ½ قوس"),
            ("الزاوية الداخلية بين وترين متقاطعين داخل الدائرة", "∠ = ½ (قوس₁ + قوس₂)"),
            ("الزاوية الخارجية بين قاطعين أو مماسين", "∠ = ½ (القوس الكبير − القوس الصغير)"),
            ("المماس عمودي على نصف القطر عند نقطة التماس", "OT ⊥ المماس"),
            ("المماسان المرسومان من نقطة خارج الدائرة متطابقان", "PA = PB"),
            ("وترين متقاطعين داخل الدائرة: حاصل ضرب جزأي الأول = حاصل ضرب جزأي الثاني", "AE · EB = CE · ED"),
        ]),
        // ───── ثاني ثانوي ─────
        s("٦. الدوال والمتباينات", [
            ("المجال: كل قيم x المسموحة. المدى: كل قيم y الناتجة", "المجال ← x ، المدى ← y"),
            ("الدالة الزوجية: متماثلة حول محور y", "f(−x) = f(x)"),
            ("الدالة الفردية: متماثلة حول نقطة الأصل", "f(−x) = −f(x)"),
            ("القيمة المطلقة: حل المعادلة", "|x| = a ⇒ x = a أو x = −a"),
            ("متباينة القيمة المطلقة (أقل من): تصير متباينة مركبة بـ«و»", "|x| < a ⇒ −a < x < a"),
            ("متباينة القيمة المطلقة (أكبر من): تصير متباينة مركبة بـ«أو»", "|x| > a ⇒ x > a أو x < −a"),
            ("لما تضرب أو تقسم طرفي المتباينة على عدد سالب اقلب الإشارة", "−x > 3 ⇒ x < −3"),
        ]),
        s("٧. المصفوفات", [
            ("رتبة المصفوفة: عدد الصفوف × عدد الأعمدة", "m × n"),
            ("جمع وطرح المصفوفات: بشرط نفس الرتبة، جمع العناصر المتناظرة", "A ± B = [aᵢⱼ ± bᵢⱼ]"),
            ("ضرب عدد في مصفوفة: اضربه في كل عنصر", "kA = [k·aᵢⱼ]"),
            ("ضرب مصفوفتين: ممكن فقط لو أعمدة الأولى = صفوف الثانية، والناتج m × p", "(m×n)(n×p) = (m×p)"),
            ("ضرب المصفوفات غير تبديلي", "AB ≠ BA"),
            ("محدد مصفوفة 2×2", "|a b; c d| = ad − bc"),
            ("معكوس مصفوفة 2×2 (يوجد فقط لو المحدد ≠ 0)", "A⁻¹ = 1/(ad − bc) × [d −b; −c a]"),
            ("حل نظام معادلات بالمصفوفات", "AX = B ⇒ X = A⁻¹B"),
        ]),
        s("٨. الأعداد المركبة والمعادلة التربيعية", [
            ("وحدة الأعداد التخيلية", "i = √−1 ، i² = −1"),
            ("قوى i تتكرر كل 4: قسّم الأس على 4 وانظر الباقي", "i¹ = i ، i² = −1 ، i³ = −i ، i⁴ = 1"),
            ("العدد المركب", "z = a + bi"),
            ("جمع وطرح المركبة: اجمع الحقيقي مع الحقيقي والتخيلي مع التخيلي", "(a + bi) ± (c + di) = (a ± c) + (b ± d)i"),
            ("ضرب المركبة", "(a + bi)(c + di) = (ac − bd) + (ad + bc)i"),
            ("المرافق: استخدمه عند القسمة للتخلص من i في المقام", "مرافق a + bi هو a − bi"),
            ("حاصل ضرب العدد في مرافقه عدد حقيقي", "(a + bi)(a − bi) = a² + b²"),
            ("القانون العام لحل المعادلة التربيعية ax² + bx + c = 0", "x = (−b ± √(b² − 4ac)) / 2a"),
            ("المميز: يحدد نوع الجذور", "Δ = b² − 4ac"),
            ("Δ > 0 جذران حقيقيان مختلفان ، Δ = 0 جذر حقيقي مكرر ، Δ < 0 جذران مركبان", "Δ > 0 ، Δ = 0 ، Δ < 0"),
            ("مجموع الجذرين وحاصل ضربهما (بدون حل المعادلة)", "x₁ + x₂ = −b/a ، x₁x₂ = c/a"),
            ("إكمال المربع: لتحويل الدالة التربيعية لصيغة الرأس", "y = a(x − h)² + k"),
            ("إحداثي x لرأس القطع المكافئ ومحور التماثل", "x = −b / 2a"),
        ]),
        s("٩. كثيرات الحدود", [
            ("مربع مجموع / فرق", "(a ± b)² = a² ± 2ab + b²"),
            ("فرق مربعين", "a² − b² = (a − b)(a + b)"),
            ("مجموع مكعبين", "a³ + b³ = (a + b)(a² − ab + b²)"),
            ("فرق مكعبين", "a³ − b³ = (a − b)(a² + ab + b²)"),
            ("الأسس: ضرب أساس واحد", "aᵐ · aⁿ = aᵐ⁺ⁿ"),
            ("الأسس: القسمة", "aᵐ / aⁿ = aᵐ⁻ⁿ"),
            ("الأسس: قوة القوة", "(aᵐ)ⁿ = aᵐⁿ"),
            ("الأس الصفري والسالب", "a⁰ = 1 ، a⁻ⁿ = 1/aⁿ"),
            ("نظرية الباقي: باقي قسمة f(x) على (x − a) يساوي f(a)", "r = f(a)"),
            ("نظرية العوامل: (x − a) عامل من عوامل f(x) إذا كان", "f(a) = 0"),
            ("نظرية الجذور النسبية: الجذور النسبية الممكنة", "± (عوامل الحد الثابت) / (عوامل المعامل الرئيس)"),
        ]),
        s("١٠. العمليات على الدوال والدالة الجذرية", [
            ("مجموع / فرق / ضرب دالتين", "(f ± g)(x) = f(x) ± g(x) ، (f·g)(x) = f(x)·g(x)"),
            ("قسمة دالتين: المقام لا يساوي صفر", "(f/g)(x) = f(x)/g(x) ، g(x) ≠ 0"),
            ("تركيب الدوال: طبّق g أولاً ثم f", "(f∘g)(x) = f(g(x))"),
            ("الدالة العكسية: بدّل x و y ثم حل لـ y", "f(f⁻¹(x)) = x"),
            ("الجذور والأسس النسبية", "ⁿ√a = a^(1/n) ، ⁿ√(aᵐ) = a^(m/n)"),
            ("ضرب وقسمة الجذور", "√a · √b = √(ab) ، √a / √b = √(a/b)"),
            ("إنطاق المقام: اضرب بسطاً ومقاماً في المرافق", "1/(√a + √b) = (√a − √b)/(a − b)"),
            ("حل المعادلة الجذرية: ربّع الطرفين ثم تأكد من الحلول (قد يظهر حل دخيل)", "√x = a ⇒ x = a²"),
        ]),
        s("١١. الدوال النسبية", [
            ("المحاذي الرأسي: أصفار المقام (بعد الاختصار)", "مقام = 0"),
            ("المحاذي الأفقي لو درجة البسط < درجة المقام", "y = 0"),
            ("المحاذي الأفقي لو الدرجتان متساويتان", "y = معامل البسط الرئيس / معامل المقام الرئيس"),
            ("التغير الطردي", "y = kx"),
            ("التغير العكسي", "y = k / x ⇒ xy = k"),
            ("التغير المشترك", "y = kxz"),
            ("جمع وطرح الكسور النسبية: وحّد المقامات", "a/b ± c/d = (ad ± bc) / bd"),
            ("ضرب الكسور وقسمتها (القسمة = ضرب في المقلوب)", "a/b ÷ c/d = a/b × d/c"),
        ]),
        s("١٢. المتتابعات والمتسلسلات", [
            ("المتتابعة الحسابية: الأساس (الفرق بين حدين متتاليين)", "d = aₙ − aₙ₋₁"),
            ("الحد النوني في الحسابية", "aₙ = a₁ + (n − 1)d"),
            ("مجموع n حداً في الحسابية (لو تعرف الحد الأول والأخير)", "Sₙ = n(a₁ + aₙ) / 2"),
            ("مجموع n حداً في الحسابية (لو تعرف الأساس)", "Sₙ = n/2 [2a₁ + (n − 1)d]"),
            ("الوسط الحسابي بين عددين", "a = (x + y) / 2"),
            ("المتتابعة الهندسية: الأساس (النسبة بين حدين متتاليين)", "r = aₙ / aₙ₋₁"),
            ("الحد النوني في الهندسية", "aₙ = a₁ · rⁿ⁻¹"),
            ("مجموع n حداً في الهندسية (r ≠ 1)", "Sₙ = a₁(1 − rⁿ) / (1 − r)"),
            ("مجموع الهندسية اللانهائية (فقط لو |r| < 1)", "S = a₁ / (1 − r)"),
            ("الوسط الهندسي بين عددين موجبين", "g = √(xy)"),
            ("رمز المجموع: مجموع حدود حسابية أو هندسية", "Σ aₖ من k = 1 إلى n"),
            ("مجموع أول n عدداً طبيعياً", "Σ k = n(n + 1) / 2"),
        ]),
        s("١٣. نظرية ذات الحدين", [
            ("مضروب العدد", "n! = n(n − 1)(n − 2)···1 ، 0! = 1"),
            ("المفكوك: الحد العام (الحد رقم r + 1)", "Tᵣ₊₁ = ⁿCᵣ aⁿ⁻ʳ bʳ"),
            ("معاملات ذات الحدين", "ⁿCᵣ = n! / (r!(n − r)!)"),
            ("عدد حدود المفكوك", "n + 1"),
            ("مجموع المعاملات: ضع x = 1", "2ⁿ (لو (1 + x)ⁿ)"),
        ]),
        s("١٤. الاحتمالات والعد", [
            ("مبدأ العد الأساسي: اضرب عدد الطرق لكل خطوة", "n₁ × n₂ × n₃ × ···"),
            ("التباديل (الترتيب مهم)", "ⁿPᵣ = n! / (n − r)!"),
            ("التوافيق (الترتيب غير مهم)", "ⁿCᵣ = n! / (r!(n − r)!)"),
            ("تباديل عناصر مكررة", "n! / (n₁! n₂! ···)"),
            ("الاحتمال البسيط", "P(A) = عدد النواتج المرغوبة / عدد النواتج الكلية"),
            ("الحدث المتمم", "P(A′) = 1 − P(A)"),
            ("احتمال الحدثين المستقلين (حدوث الاثنين معاً)", "P(A ∩ B) = P(A) · P(B)"),
            ("الاحتمال الشرطي (الحدث B بعد وقوع A)", "P(B|A) = P(A ∩ B) / P(A)"),
            ("احتمال الحدثين المتنافيين (A أو B)", "P(A ∪ B) = P(A) + P(B)"),
            ("احتمال A أو B لو غير متنافيين", "P(A ∪ B) = P(A) + P(B) − P(A ∩ B)"),
            ("الوسط الحسابي", "x̄ = Σx / n"),
            ("الانحراف المعياري", "σ = √(Σ(x − x̄)² / n)"),
        ]),
        s("١٥. حسابات المثلثات", [
            ("النسب المثلثية في المثلث القائم", "sin θ = المقابل/الوتر ، cos θ = المجاور/الوتر ، tan θ = المقابل/المجاور"),
            ("tan بدلالة sin و cos", "tan θ = sin θ / cos θ"),
            ("المتطابقة الأساسية", "sin²θ + cos²θ = 1"),
            ("قلب النسب: قاطع التمام والقاطع وظل التمام", "csc θ = 1/sin θ ، sec θ = 1/cos θ ، cot θ = 1/tan θ"),
            ("التحويل من درجات إلى راديان", "راديان = درجات × π / 180"),
            ("التحويل من راديان إلى درجات", "درجات = راديان × 180 / π"),
            ("طول القوس بالراديان", "l = rθ"),
            ("مساحة القطاع بالراديان", "A = ½ r²θ"),
            ("قانون الجيوب: عند معرفة زاويتين وضلع، أو ضلعين وزاوية مقابلة لأحدهما", "a / sin A = b / sin B = c / sin C"),
            ("قانون جيب التمام: عند معرفة ضلعين والزاوية بينهما، أو الأضلاع الثلاثة", "c² = a² + b² − 2ab cos C"),
            ("مساحة المثلث بضلعين والزاوية بينهما", "A = ½ ab sin C"),
            ("قانون هيرون: مساحة المثلث من أضلاعه الثلاثة", "A = √(s(s−a)(s−b)(s−c)) ، s = (a+b+c)/2"),
            ("زاوية المرجع وإشارات النسب: الربع الأول الكل موجب، الثاني sin، الثالث tan، الرابع cos", "ر١: الكل ، ر٢: sin ، ر٣: tan ، ر٤: cos"),
            ("قيم خاصة", "sin30° = ½ ، cos60° = ½ ، sin45° = cos45° = √2/2 ، sin60° = cos30° = √3/2 ، tan45° = 1"),
        ]),
    ]

    static let physics: [FormulaSection] = [
        // ───── أولى ثانوي ─────
        s("١. الإزاحة والسرعة والتسارع", [
            ("الإزاحة (m): الموقع النهائي − الابتدائي، لها اتجاه", "Δd = d_f − d_i"),
            ("السرعة المتجهة المتوسطة (m/s)", "v = Δd / Δt = (d_f − d_i) / (t_f − t_i)"),
            ("السرعة المتوسطة (القياسية) = المسافة ÷ الزمن", "v = d / t"),
            ("التحويل من km/h إلى m/s: قسّم على 3.6 (والعكس اضرب)", "m/s × 3.6 = km/h"),
            ("التسارع (m/s²): التغير في السرعة ÷ الزمن", "a = Δv / Δt = (v_f − v_i) / (t_f − t_i)"),
            ("السرعة المتوسطة لسرعتين (فقط لو التسارع ثابت)", "v̄ = (v₁ + v₂) / 2"),
            ("ميل منحنى (الموقع − الزمن) = السرعة المتجهة", "الميل = Δd / Δt"),
            ("ميل منحنى (السرعة − الزمن) = التسارع، والمساحة تحته = الإزاحة", "الميل = a ، المساحة = Δd"),
        ]),
        s("٢. الحركة بتسارع ثابت (المعادلات الثلاث)", [
            ("١: ما فيها إزاحة. استخدمها لما تعرف الزمن", "v_f = v_i + aΔt"),
            ("٢: ما فيها زمن. استخدمها لما تعرف المسافة", "v_f² = v_i² + 2aΔd"),
            ("٣: ما فيها السرعة النهائية", "Δd = v_i t + ½ a t²"),
            ("إشارة التسارع: موجب لو تزيد السرعة، سالب لو تتباطأ", "تسارع (+) ↔ تزيد ، تسارع (−) ↔ تتباطأ"),
        ]),
        s("٣. السقوط الحر والمقذوف رأسياً", [
            ("تسارع الجاذبية الأرضية (يقرّب 10 في المسائل أحياناً)", "g = 9.8 m/s²"),
            ("نفس المعادلات الثلاث لكن a ← g و d ← y", "v_f = v_i + gΔt"),
            ("بدون زمن", "v_f² = v_i² + 2gΔy"),
            ("الارتفاع (m)", "Δy = v_i t + ½ g t²"),
            ("عند أقصى ارتفاع السرعة تساوي صفر، وزمن الصعود = زمن الهبوط", "v_f = 0"),
            ("جاذبية القمر نسبة لجاذبية الأرض", "a_moon = ⅙ g"),
        ]),
        s("٤. القوى وقوانين نيوتن", [
            ("القانون الأول: لو محصلة القوى صفر يبقى الجسم ساكن أو بسرعة ثابتة", "ΣF = 0"),
            ("القانون الثاني: التسارع (m/s²) = محصلة القوى (N) ÷ الكتلة (kg)", "a = ΣF / m"),
            ("القانون الثاني بصيغة القوة", "ΣF = ma"),
            ("القانون الثالث: لكل فعل رد فعل مساوٍ له ومعاكس", "F_AB = −F_BA"),
            ("الوزن (N) = قوة الجاذبية: الكتلة ثابتة والوزن يتغير بتغير المكان", "F_g = mg"),
            ("الوزن الظاهر في مصعد يتسارع لأعلى (أو يتباطأ لأسفل)", "F_g = m(g + a)"),
            ("الوزن الظاهر في مصعد يتسارع لأسفل (أو يتباطأ لأعلى)", "F_g = m(g − a)"),
            ("الوزن الظاهر لو المصعد ساكن أو بسرعة ثابتة", "F_g = mg"),
            ("القوة العمودية على سطح أفقي (من غير قوى رأسية ثانية)", "F_N = F_g"),
            ("القوة العمودية لو أثرت قوة رأسية F لأعلى / لأسفل", "F_N = F_g − F  /  F_N = F_g + F"),
            ("قوة الشد في حبل يحمل جسم ساكن", "F_T = mg"),
            ("السرعة الحدية: لما القوة المعيقة تساوي قوة الجاذبية", "F_g = F_d"),
        ]),
        s("٥. المتجهات", [
            ("المحصلة لمتجهين بنفس الاتجاه", "R = A + B"),
            ("المحصلة لمتجهين بعكس الاتجاه", "R = A − B"),
            ("متعامدين: نظرية فيثاغورس", "R² = A² + B²"),
            ("بينهما زاوية θ: قانون جيب التمام", "R² = A² + B² − 2AB cos θ"),
            ("المركبة الأفقية", "A_x = A cos θ"),
            ("المركبة الرأسية", "A_y = A sin θ"),
            ("المقدار من المركبتين", "A² = A_x² + A_y²"),
            ("الزاوية من المركبتين", "θ = tan⁻¹(A_y / A_x)"),
            ("القوة الموازِنة تساوي المحصلة في المقدار وتعاكسها في الاتجاه", "F_eq = −R"),
        ]),
        s("٦. الاحتكاك والحركة على مستوى مائل", [
            ("الاحتكاك السكوني (أكبر قيمة له قبل أن يتحرك الجسم)", "f_s ≤ μ_s F_N"),
            ("الاحتكاك الحركي، μ بدون وحدة وμ_s أكبر من μ_k", "f_k = μ_k F_N"),
            ("تسارع جسم يُدفع بقوة أفقية F مع احتكاك", "a = (F − μ_k F_N) / m"),
            ("مركبة الوزن الموازية للمستوى (تسحب الجسم للأسفل)", "F_gx = mg sin θ"),
            ("مركبة الوزن العمودية على المستوى", "F_gy = mg cos θ"),
            ("القوة العمودية على المستوى المائل", "F_N = mg cos θ"),
            ("تسارع الانزلاق على مستوى أملس", "a = g sin θ"),
            ("تسارع الانزلاق مع احتكاك", "a = g sin θ − μ_k g cos θ"),
            ("g_x أكبر من g_y لما الزاوية أكبر من 45°", "θ > 45° ⇒ g_x > g_y"),
        ]),
        s("٧. المقذوفات بزاوية", [
            ("السرعة الأفقية (ثابتة طوال الحركة)", "v_ix = v_i cos θ"),
            ("السرعة الرأسية الابتدائية", "v_iy = v_i sin θ"),
            ("زمن الوصول لأقصى ارتفاع (الصعود)", "t = v_i sin θ / g"),
            ("زمن التحليق = ضعف زمن الصعود", "t′ = 2 × t"),
            ("أقصى ارتفاع", "y_max = v_i² sin²θ / 2g"),
            ("المدى الأفقي", "R = v_i cos θ × t′"),
            ("أقصى مدى أفقي لما زاوية القذف", "θ = 45°"),
        ]),
        s("٨. الحركة الدائرية والسرعة النسبية", [
            ("التسارع المركزي (m/s²) نحو المركز", "a_c = v² / r = ω² r = 4π² r / T²"),
            ("القوة المركزية", "F_c = m a_c = m v² / r"),
            ("السرعة المماسية", "v = rω = 2πr / T"),
            ("السرعة الزاوية", "ω = 2π / T"),
            ("السرعة النسبية لجسم a بالنسبة للأرض (E)", "v_a/E = v_a/b + v_b/E"),
        ]),

        // ───── ثاني ثانوي ─────
        s("٩. الجاذبية", [
            ("قانون نيوتن للجذب العام", "F = G m₁m₂ / r²"),
            ("ثابت الجذب الكوني", "G = 6.67 × 10⁻¹¹ N·m²/kg²"),
            ("كبلر الثالث: النسبة بين مربعي زمنين دوريين = النسبة بين مكعبي البعدين", "(T_a / T_b)² = (r_a / r_b)³"),
            ("الزمن الدوري لقمر صناعي (r = نصف قطر المدار من مركز الأرض)", "T = 2π √( r³ / G m_E )"),
            ("تسارع الجاذبية الأرضية", "g = G m_E / r_E²"),
            ("تسارع الجاذبية عند ارتفاع مختلف (r من مركز الأرض)", "a = g (r_E / r)²"),
            ("كبلر الأول والثاني: المدار إهليلجي، والكوكب أسرع ما يكون عند أقرب نقطة من الشمس", "المساحات المكنوسة متساوية في أزمنة متساوية"),
            ("القوة تتناسب طردياً مع الكتلتين وعكسياً مع مربع المسافة", "F ∝ m₁m₂ ، F ∝ 1/r²"),
        ]),
        s("١٠. الحركة الدورانية", [
            ("الإزاحة الزاوية (rad) = عدد الدورات × 2π", "θ = 2π × عدد الدورات"),
            ("السرعة الزاوية المتجهة (rad/s)", "ω = Δθ / Δt"),
            ("التسارع الزاوي (rad/s²)", "α = Δω / Δt"),
            ("التردد: عدد الدورات في الثانية", "f = ω / 2π"),
            ("التحويل من درجات إلى راديان", "rad = درجات × π / 180"),
            ("التحويل من راديان إلى درجات", "درجات = rad × 180 / π"),
            ("الإزاحة الخطية من الزاوية", "d = r × θ"),
            ("السرعة الخطية من الزاوية", "v = r × ω"),
            ("التسارع الخطي من الزاوي", "a = r × α"),
        ]),
        s("١١. العزم والاتزان", [
            ("العزم (N·m) = القوة × ذراع القوة", "τ = F L"),
            ("العزم بدلالة الزاوية بين القوة وذراعها", "τ = F r sin θ"),
            ("أكبر عزم لما القوة عمودية، وينعدم لما موازية للذراع", "θ = 90° ⇒ sin θ = 1"),
            ("اتزان العتلة (الأرجوحة): العزمان متساويان", "F₁ r₁ = F₂ r₂"),
            ("شرط الاتزان الانتقالي", "ΣF = 0"),
            ("شرط الاتزان الدوراني", "Στ = 0"),
            ("الجسم متزن ميكانيكياً لما يتحقق الشرطان", "ΣF = 0  و  Στ = 0"),
        ]),
        s("١٢. الدفع والزخم", [
            ("الزخم (kg·m/s)", "p = mv"),
            ("الدفع (N·s) = القوة × زمن التأثير", "I = F Δt"),
            ("الدفع = التغير في الزخم", "F Δt = m Δv = Δp"),
            ("المساحة تحت منحنى (القوة − الزمن) = الدفع", "المساحة = I"),
            ("حفظ الزخم في نظام معزول", "p_i = p_f"),
            ("التصادم: الكتلتان تتحركان معاً بعد التصادم", "m₁v₁ + m₂v₂ = (m₁ + m₂) v_f"),
            ("التصادم العام", "m₁v₁i + m₂v₂i = m₁v₁f + m₂v₂f"),
        ]),
        s("١٣. الشغل والطاقة", [
            ("الشغل (J) = القوة × الإزاحة × جيب تمام الزاوية بينهما", "W = F d cos θ"),
            ("شغل الجاذبية (موجب لو نزل الجسم وسالب لو ارتفع)", "W = mgd"),
            ("شغل الاحتكاك (دائماً سالب)", "W = −μ_k F_N d"),
            ("الشغل الكلي لعدة قوى", "ΣW = W₁ + W₂ + …"),
            ("المساحة تحت منحنى (القوة − الإزاحة) = الشغل", "المساحة = W"),
            ("الطاقة الحركية (J)", "KE = ½ m v²"),
            ("طاقة الوضع الجاذبية (J)", "PE = mgh"),
            ("الطاقة الميكانيكية", "E = KE + PE"),
            ("نظرية الشغل والطاقة الحركية", "W = ΔKE = ½ m (v_f² − v_i²)"),
            ("حفظ الطاقة الميكانيكية (نظام معزول بدون احتكاك)", "KE_i + PE_i = KE_f + PE_f"),
            ("تصادم مرن: الطاقة الحركية محفوظة", "KE_i = KE_f"),
        ]),
        s("١٤. القدرة والآلات", [
            ("القدرة (W) = الشغل ÷ الزمن", "P = W / t"),
            ("القدرة بدلالة القوة والمسافة", "P = F d / t"),
            ("القدرة بدلالة القوة والسرعة", "P = F v"),
            ("قدرة رفع جسم", "P = mgd / t"),
            ("وحدات القدرة: 1 kW = 1000 W ، 1 hp = 746 W", "1 hp = 746 W"),
            ("الفائدة الميكانيكية للآلة = قوة المقاومة ÷ القوة المبذولة", "MA = F_r / F_e"),
            ("الفائدة الميكانيكية المثالية = إزاحة القوة ÷ إزاحة المقاومة", "IMA = d_e / d_r"),
            ("كفاءة الآلة (أقل من 100% دائماً)", "e = (W_o / W_i) × 100"),
            ("الكفاءة بدلالة الفائدتين", "e = (MA / IMA) × 100"),
            ("الفائدة المركبة = حاصل ضرب فوائد الآلات البسيطة", "MA = MA₁ × MA₂"),
        ]),
        s("١٥. الحرارة والديناميكا الحرارية", [
            ("من سيلسيوس إلى كلفن", "T_K = T_C + 273"),
            ("من كلفن إلى سيلسيوس", "T_C = T_K − 273"),
            ("من سيلسيوس إلى فهرنهايت: كل 1°C = 1 K = 1.8°F", "ΔT_F = 1.8 × ΔT_C"),
            ("كمية الحرارة (J) = الكتلة × الحرارة النوعية × تغير الحرارة", "Q = m C ΔT"),
            ("الحرارة النوعية (J/kg·K)", "C = Q / (m ΔT)"),
            ("الحرارة الكامنة للانصهار", "Q = m H_f"),
            ("الحرارة الكامنة للتبخر", "Q = m H_v"),
            ("القانون الأول للديناميكا الحرارية (حفظ الطاقة)", "ΔU = Q − W"),
            ("التغير في الإنتروبي (J/K) — القانون الثاني", "ΔS = Q / T"),
            ("كفاءة المحرك الحراري", "e = W / Q_in × 100"),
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
            ("عند 25°C", "pH + pOH = 14"),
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
            ("الكودون", "3 قواعد = حمض أميني واحد"),
        ]),
        s("انقسام الخلية", [
            ("المتساوي", "خليتين متماثلتين 2n"),
            ("المنصّف", "4 خلايا n"),
            ("المراحل", "تمهيدي ← استوائي ← انفصالي ← نهائي"),
        ]),
        s("الطاقة في الخلية", [
            ("البناء الضوئي", "6CO₂ + 6H₂O → C₆H₁₂O₆ + 6O₂"),
            ("التنفس الخلوي", "C₆H₁₂O₆ + 6O₂ → 6CO₂ + 6H₂O + ATP"),
            ("انتقال الطاقة", "قاعدة 10% بين كل مستوى غذائي والتالي"),
        ]),
        s("التصنيف", [
            ("من الأعم للأخص", "مملكة ← شعبة ← طائفة ← رتبة ← فصيلة ← جنس ← نوع"),
        ]),
    ]
}

struct FormulaSheetPanel: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: String?

    var body: some View {
        let ids = model.selectedSubjects.map(\.id).filter { !FormulaSheets.sections(for: $0).isEmpty }
        let current: String? = { if case .subject(let id) = model.tab, ids.contains(id) { return id }; return nil }()
        let sid = chosen.flatMap { ids.contains($0) ? $0 : nil } ?? current ?? ids.first ?? ""
        let tint = SubjectStyle.tint(sid)
        VStack(alignment: .leading, spacing: 10) {
            if ids.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(ids, id: \.self) { id in
                            let on = id == sid
                            Button { chosen = id } label: {
                                Text(model.catalog?.subject(id: id)?.name ?? id).font(MojFont.text(13.5, on ? .medium : .regular))
                                    .foregroundStyle(on ? SubjectStyle.tint(id).text : Moj.inkSecondary)
                                    .padding(.horizontal, 12).frame(height: 32)
                                    .background(Capsule().fill(on ? SubjectStyle.tint(id).soft : Moj.surfaceSoft))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(FormulaSheets.sections(for: sid), id: \.self) { sec in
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
        .padding(.horizontal, 14).padding(.bottom, 12)
    }

    /// القوانين اللي تبدأ بحرف لاتيني تنعرض من اليسار لليمين حتى داخل الواجهة العربية.
    static func isolated(_ f: String) -> String {
        let firstLetter = f.unicodeScalars.first { CharacterSet.letters.contains($0) }
        guard let c = firstLetter, !(0x0600...0x06FF).contains(c.value) else { return f }
        return "\u{2066}" + f + "\u{2069}"
    }
}

// MARK: - الأدوات العائمة

enum FloatTool: String, CaseIterable, Identifiable {
    case calculator, notes, formulas, music
    var id: String { rawValue }

    var title: String {
        switch self { case .calculator: return "الحاسبة"; case .notes: return "الملاحظات"; case .formulas: return "القوانين"; case .music: return "الموسيقى" }
    }
    var icon: String {
        switch self { case .calculator: return "plus.forwardslash.minus"; case .notes: return "note.text"; case .formulas: return "function"; case .music: return "music.note" }
    }
    var minSize: CGSize {
        switch self { case .calculator: return CGSize(width: 280, height: 500); case .notes: return CGSize(width: 300, height: 320)
        case .formulas: return CGSize(width: 300, height: 320); case .music: return CGSize(width: 300, height: 220) }
    }

    /// المكان الافتراضي (من فوق يسار طبقة الأدوات).
    static let defaults: [FloatTool: FloatState] = [
        .calculator: FloatState(origin: CGPoint(x: 40, y: 96), size: CGSize(width: 300, height: 540)),
        .notes: FloatState(origin: CGPoint(x: 360, y: 96), size: CGSize(width: 420, height: 520)),
        .formulas: FloatState(origin: CGPoint(x: 40, y: 96), size: CGSize(width: 360, height: 520)),
        .music: FloatState(origin: CGPoint(x: 800, y: 96), size: CGSize(width: 340, height: 360)),
    ]
}

struct FloatState: Equatable {
    var open = false
    var collapsed = false
    var origin: CGPoint
    var size: CGSize
    var z: Double = 0
}

/// طبقة فوق المحتوى فيها الأدوات المفتوحة. الأماكن بإحداثيات من اليسار عشان السحب يكون طبيعي.
struct FloatingLayer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                ForEach(FloatTool.allCases) { t in
                    if let st = model.floats[t], st.open {
                        FloatingWindow(tool: t, bounds: geo.size).zIndex(st.z)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .coordinateSpace(name: "floatLayer")
        .environment(\.layoutDirection, .leftToRight)
        .opacity(model.floatsHidden ? 0 : 1)
    }
}

struct FloatingWindow: View {
    @Environment(AppModel.self) private var model
    let tool: FloatTool
    let bounds: CGSize
    @State private var dragStart: CGPoint?
    @State private var sizeStart: CGSize?

    var body: some View {
        let st = model.floats[tool] ?? FloatTool.defaults[tool]!
        let size = st.collapsed ? CGSize(width: 56, height: 56) : CGSize(width: max(tool.minSize.width, st.size.width), height: max(tool.minSize.height, st.size.height))
        let origin = clamp(st.origin, size: size)
        Group {
            if st.collapsed { bubble } else { window(size) }
        }
        .offset(x: origin.x, y: origin.y)
        .simultaneousGesture(TapGesture().onEnded { model.bringToFront(tool) })
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("floatLayer"))
            .onChanged { v in
                let start = dragStart ?? (model.floats[tool]?.origin ?? .zero)
                if dragStart == nil { dragStart = start; model.bringToFront(tool) }
                model.floats[tool]?.origin = CGPoint(x: start.x + v.translation.width, y: start.y + v.translation.height)
            }
            .onEnded { _ in
                if let st = model.floats[tool] {
                    let size = st.collapsed ? CGSize(width: 56, height: 56) : st.size
                    model.floats[tool]?.origin = clamp(st.origin, size: size)
                }
                dragStart = nil
                model.userActivity()
            }
    }

    private var resize: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("floatLayer"))
            .onChanged { v in
                let start = sizeStart ?? (model.floats[tool]?.size ?? tool.minSize)
                if sizeStart == nil { sizeStart = start }
                model.floats[tool]?.size = CGSize(width: min(bounds.width - 20, max(tool.minSize.width, start.width + v.translation.width)),
                                                  height: min(bounds.height - 20, max(tool.minSize.height, start.height + v.translation.height)))
            }
            .onEnded { _ in sizeStart = nil }
    }

    /// مصغّرة: أيقونة دائرية تتحرك، وضغطة ترجعها.
    private var bubble: some View {
        Image(systemName: tool.icon).font(.system(size: 20, weight: .medium))
            .foregroundStyle(Moj.onPrimary)
            .frame(width: 56, height: 56)
            .background(Circle().fill(Moj.primary))
            .shadow(color: Moj.ink.opacity(0.25), radius: 10, y: 6)
            .contentShape(Circle())
            .onTapGesture { withAnimation(Motion.out(0.4)) { model.floats[tool]?.collapsed = false }; model.bringToFront(tool) }
            .gesture(drag)
            .help(tool.title)
            .accessibilityLabel(tool.title)
            .accessibilityAddTraits(.isButton)
    }

    private func window(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: tool.icon).font(.system(size: 14)).foregroundStyle(Moj.tealText)
                Text(tool.title).mojDisplay(17, .bold)
                Spacer()
                headerButton("minus", "صغّرها لأيقونة") { withAnimation(Motion.out(0.4)) { model.floats[tool]?.collapsed = true } }
                headerButton("xmark", "إغلاق") { model.setTool(tool, open: false) }
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(height: 48)
            .contentShape(Rectangle())
            .gesture(drag)
            .environment(\.layoutDirection, .rightToLeft)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.layoutDirection, .rightToLeft)
        }
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Moj.surface))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Moj.ink.opacity(0.22), radius: 24, y: 14)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Moj.muted)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
                .gesture(resize)
                .help("غيّر الحجم")
                .padding(4)
        }
    }

    @ViewBuilder private var content: some View {
        switch tool {
        case .calculator: CalculatorPanel()
        case .notes: NotesPanel()
        case .formulas: FormulaSheetPanel()
        case .music: MusicPanel()
        }
    }

    private func headerButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(Moj.muted)
                .frame(width: 32, height: 32).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func clamp(_ p: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: min(max(8, p.x), max(8, bounds.width - size.width - 8)),
                y: min(max(8, p.y), max(8, bounds.height - size.height - 8)))
    }
}

// MARK: - الملاحظات (عامة لكل شي)

struct Stroke: Codable, Hashable {
    var points: [CGPoint]
    var color: Int?
}

struct NoteShot: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var date: Date
}

/// قطعة في صفحة الملاحظات: نص، أو رسم، أو لقطة شاشة.
struct NoteBlock: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case text, sketch, shot }
    var id = UUID().uuidString
    var kind: Kind
    var text: String = ""
    var strokes: [Stroke] = []
    var shot: NoteShot?
}

/// الملاحظات: صفحة وحدة لكل الدروس، فيها الكتابة والرسم والصور بالترتيب.
struct NotesPanel: View {
    @Environment(AppModel.self) private var model
    @State private var blocks: [NoteBlock] = []
    @State private var loaded = false
    @State private var preview: NoteShot?
    @State private var focusId: String?

    private struct SavedV2: Codable { var version: Int; var blocks: [NoteBlock] }
    private struct SavedV1: Codable { var text: String; var strokes: [Stroke]; var shots: [NoteShot]? }
    private static var fileURL: URL { DevPaths.notesDir.appendingPathComponent("notes-all.json") }
    static var shotsDir: URL {
        let d = DevPaths.notesDir.appendingPathComponent("shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    var body: some View {
        VStack(spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach($blocks) { $b in
                            blockView($b).id(b.id)
                        }
                        Color.clear.frame(height: 4).id("end")
                    }
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.never)
                .onChange(of: blocks.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
            HStack(spacing: 6) {
                addButton("نص", "text.alignright") { add(NoteBlock(kind: .text)) }
                addButton("رسم", "scribble") { add(NoteBlock(kind: .sketch)) }
                Spacer()
                Button { Task { await takeShot() } } label: {
                    Label("لقطة للشاشة", systemImage: "camera.viewfinder").mojText(13.5, .medium, Moj.tealText)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(Moj.mint)).contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.96))
                .help("يصوّر الشاشة اللي قدامك الحين ويحطها في الملاحظات")
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
        .onAppear(perform: load)
        .sheet(item: $preview) { s in
            VStack(spacing: 12) {
                if let img = NSImage(contentsOf: Self.shotsDir.appendingPathComponent(s.id + ".png")) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 1000, maxHeight: 640)
                }
                HStack {
                    Text(s.title).mojText(14, .regular, Moj.muted)
                    Spacer()
                    Button("تمام") { preview = nil }.buttonStyle(.moj(.primary, size: 14, height: 40)).keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    @ViewBuilder private func blockView(_ b: Binding<NoteBlock>) -> some View {
        let block = b.wrappedValue
        ZStack(alignment: .topLeading) {
            switch block.kind {
            case .text:
                TextField("اكتب هنا…", text: b.text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(MojFont.text(15))
                    .lineSpacing(6)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
                    .modifier(NoWritingTools())
                    .onChange(of: block.text) { _, _ in save() }
            case .sketch:
                SketchBlock(strokes: b.strokes) { save(); model.userActivity() }
            case .shot:
                if let shot = block.shot {
                    Button { preview = shot } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ShotThumb(url: Self.shotsDir.appendingPathComponent(shot.id + ".png"))
                                .frame(height: 170).frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(shot.title).mojText(12.5, .regular, Moj.muted).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale(scale: 0.98))
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { remove(block) } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Moj.muted)
                    .frame(width: 22, height: 22).background(Circle().fill(Moj.surface))
                    .overlay(Circle().strokeBorder(Moj.line, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("امسح")
            .padding(6)
        }
    }

    private func addButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).mojText(13.5, .regular, Moj.inkSecondary)
                .padding(.horizontal, 12).frame(height: 34)
                .background(Capsule().fill(Moj.surfaceSoft)).contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.96))
    }

    private func add(_ b: NoteBlock) {
        withAnimation(Motion.out(0.3)) { blocks.append(b) }
        save()
    }

    private func remove(_ b: NoteBlock) {
        if let s = b.shot { try? FileManager.default.removeItem(at: Self.shotsDir.appendingPathComponent(s.id + ".png")) }
        withAnimation(Motion.out(0.3)) { blocks.removeAll { $0.id == b.id } }
        if blocks.isEmpty { blocks = [NoteBlock(kind: .text)] }
        save()
    }

    // MARK: الحفظ

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let d = try? Data(contentsOf: Self.fileURL) {
            if let v2 = try? JSONDecoder().decode(SavedV2.self, from: d) { blocks = v2.blocks }
            else if let v1 = try? JSONDecoder().decode(SavedV1.self, from: d) {
                // النسخة السابقة: نص ورسم ولقطات في صفحات منفصلة، تنجمع في صفحة وحدة.
                if !v1.text.isEmpty { blocks.append(NoteBlock(kind: .text, text: v1.text)) }
                if !v1.strokes.isEmpty { blocks.append(NoteBlock(kind: .sketch, strokes: v1.strokes)) }
                for s in v1.shots ?? [] { blocks.append(NoteBlock(kind: .shot, shot: s)) }
            }
        } else {
            // أول مرة: نجمع مسودات الدروس القديمة عشان ما يضيع شي.
            let files = (try? FileManager.default.contentsOfDirectory(at: DevPaths.notesDir, includingPropertiesForKeys: nil)) ?? []
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where f.pathExtension == "json" && f.lastPathComponent != "notes-all.json" {
                struct Old: Codable { var text: String }
                guard let d = try? Data(contentsOf: f), let o = try? JSONDecoder().decode(Old.self, from: d), !o.text.isEmpty else { continue }
                let key = f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: "/")
                let title = model.catalog?.lesson(key: key)?.lesson.title ?? key
                blocks.append(NoteBlock(kind: .text, text: "— \(title)\n\(o.text)"))
            }
        }
        if blocks.isEmpty { blocks = [NoteBlock(kind: .text)] }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(SavedV2(version: 2, blocks: blocks)) { try? d.write(to: Self.fileURL, options: .atomic) }
    }

    /// يصوّر النافذة اللي قدام الطالب (بدون الأدوات العائمة)، والموقع لو مفتوح.
    @MainActor private func takeShot() async {
        model.floatsHidden = true
        try? await Task.sleep(for: .milliseconds(120))
        defer { model.floatsHidden = false }
        guard let image = await ScreenShot.capture(model: model),
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { NSSound.beep(); return }
        let id = UUID().uuidString
        do { try png.write(to: Self.shotsDir.appendingPathComponent(id + ".png")) } catch { NSSound.beep(); return }
        let shot = NoteShot(id: id, title: model.shotTitle + "، " + AR.time(Date()), date: Date())
        add(NoteBlock(kind: .shot, shot: shot))
        // سطر فاضي بعد الصورة عشان تكمل كتابة تحتها.
        add(NoteBlock(kind: .text))
        model.showToast("انحطت اللقطة في الملاحظات")
    }
}

/// رسم داخل صفحة الملاحظات.
struct SketchBlock: View {
    @Environment(AppModel.self) private var model
    @Binding var strokes: [Stroke]
    var onChange: () -> Void
    @State private var current: Stroke?
    @State private var penColor = 0
    private let pens: [Color] = [Moj.ink, Moj.tealButton, Moj.danger, SubjectStyle.math.solid]

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(pens.indices, id: \.self) { i in
                    Button { penColor = i } label: {
                        Circle().fill(pens[i]).frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(pens[i], lineWidth: penColor == i ? 1.5 : 0).padding(-3))
                            .frame(width: 26, height: 26).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button { if !strokes.isEmpty { strokes.removeLast(); onChange() } } label: {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 12)).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Moj.muted).help("تراجع").disabled(strokes.isEmpty)
                .padding(.trailing, 26)
            }
            Canvas { g, _ in
                for s in strokes + (current.map { [$0] } ?? []) {
                    var p = Path()
                    if let f = s.points.first { p.move(to: f) }
                    s.points.dropFirst().forEach { p.addLine(to: $0) }
                    let c = pens[min(max(0, s.color ?? 0), pens.count - 1)]
                    g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 220)
            .background(RoundedRectangle(cornerRadius: 12).fill(Moj.surface))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if current == nil { current = Stroke(points: [], color: penColor) }
                    current?.points.append(v.location)
                }
                .onEnded { _ in
                    if let c = current { strokes.append(c) }
                    current = nil
                    onChange()
                })
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
    }
}

struct ShotThumb: View {
    let url: URL
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            Rectangle().fill(Moj.track)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .task(id: url) {
            guard image == nil, let img = NSImage(contentsOf: url) else { return }
            image = img
        }
    }
}


/// لقطة للنافذة الرئيسية بالضبط. محتوى الموقع (WKWebView) ما ينرسم مع النافذة، فنصوّره لحاله ونحطه مكانه.
@MainActor
enum ScreenShot {
    static func capture(model: AppModel) async -> NSImage? {
        guard let window = NSApp.windows.first(where: { $0 is KioskWindow && $0.isVisible }) ?? NSApp.mainWindow,
              let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let base = NSImage(size: view.bounds.size)
        base.addRepresentation(rep)
        guard let web = findWeb(in: view), !web.isHiddenOrHasHiddenAncestor, web.visibleRect.width > 10 else { return base }
        let config = WKSnapshotConfiguration()
        let webImage: NSImage? = await withCheckedContinuation { c in
            web.takeSnapshot(with: config) { img, _ in c.resume(returning: img) }
        }
        guard let webImage else { return base }
        let frame = web.convert(web.bounds, to: view)
        let out = NSImage(size: view.bounds.size)
        out.lockFocus()
        base.draw(in: NSRect(origin: .zero, size: view.bounds.size))
        // إحداثيات NSView (من تحت) لو الـcontentView مو flipped.
        let y = view.isFlipped ? view.bounds.height - frame.maxY : frame.minY
        webImage.draw(in: NSRect(x: frame.minX, y: y, width: frame.width, height: frame.height))
        out.unlockFocus()
        return out
    }

    private static func findWeb(in v: NSView) -> WKWebView? {
        if let w = v as? WKWebView { return w }
        for s in v.subviews { if let w = findWeb(in: s) { return w } }
        return nil
    }
}

// MARK: - الموسيقى

/// الموسيقى: تنحط قبل القفل (في الإعداد)، وتشتغل وتتعدل من داخل التطبيق.
@MainActor @Observable
final class MusicPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = MusicPlayer()

    private(set) var tracks: [URL] = []
    private(set) var index = 0
    private(set) var playing = false
    var volume: Float = 0.6 { didSet { player?.volume = volume; UserDefaults.standard.set(volume, forKey: "moj.musicVolume") } }
    var shuffle = false
    var repeatOne = false
    private var player: AVAudioPlayer?

    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("StudyLock-Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac"]

    override init() {
        super.init()
        if let v = UserDefaults.standard.object(forKey: "moj.musicVolume") as? Float { volume = v }
        reload()
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil)) ?? []
        tracks = files.filter { Self.audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        if index >= tracks.count { index = 0 }
    }

    var currentTitle: String { tracks.indices.contains(index) ? tracks[index].deletingPathExtension().lastPathComponent : "" }
    var progress: Double { guard let p = player, p.duration > 0 else { return 0 }; return p.currentTime / p.duration }

    /// ينسخ ملفات أو مجلدات صوت لمكتبة التطبيق (الإعداد بس، قبل القفل).
    func importItems(_ urls: [URL]) {
        let fm = FileManager.default
        var files: [URL] = []
        for u in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
                let e = fm.enumerator(at: u, includingPropertiesForKeys: nil)
                while let f = e?.nextObject() as? URL { if Self.audioExtensions.contains(f.pathExtension.lowercased()) { files.append(f) } }
            } else if Self.audioExtensions.contains(u.pathExtension.lowercased()) {
                files.append(u)
            }
        }
        for f in files {
            let dest = Self.dir.appendingPathComponent(f.lastPathComponent)
            if !fm.fileExists(atPath: dest.path) { try? fm.copyItem(at: f, to: dest) }
        }
        reload()
    }

    func removeAll() {
        stop()
        for t in tracks { try? FileManager.default.removeItem(at: t) }
        reload()
    }

    func play(at i: Int? = nil) {
        guard !tracks.isEmpty else { return }
        if let i { index = max(0, min(tracks.count - 1, i)); player = nil }
        if player == nil {
            player = try? AVAudioPlayer(contentsOf: tracks[index])
            player?.delegate = self
            player?.volume = volume
        }
        player?.play()
        playing = player?.isPlaying ?? false
    }

    func pause() { player?.pause(); playing = false }
    func toggle() { playing ? pause() : play() }
    func stop() { player?.stop(); player = nil; playing = false }

    func next() {
        guard !tracks.isEmpty else { return }
        let n = shuffle && tracks.count > 1 ? ((index + Int.random(in: 1..<tracks.count)) % tracks.count) : (index + 1) % tracks.count
        play(at: n)
    }

    func previous() {
        guard !tracks.isEmpty else { return }
        if let p = player, p.currentTime > 3 { p.currentTime = 0; return }
        play(at: (index - 1 + tracks.count) % tracks.count)
    }

    func seek(_ f: Double) { if let p = player { p.currentTime = max(0, min(p.duration, p.duration * f)) } }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.repeatOne { self.play(at: self.index) } else { self.next() }
        }
    }
}

struct MusicPanel: View {
    @Environment(AppModel.self) private var model
    @State private var music = MusicPlayer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if music.tracks.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "music.note.list").font(.system(size: 28)).foregroundStyle(Moj.muted)
                    Text("ما فيه موسيقى. تنضاف قبل القفل من خطوة «المراجعة» في الإعداد.").mojText(14, .regular, Moj.muted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(music.currentTitle).mojText(15, .medium).lineLimit(1)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Moj.track)
                                Capsule().fill(Moj.tealButton).frame(width: max(4, g.size.width * music.progress))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { p in music.seek(Double(p.x / max(1, g.size.width))) }
                        }
                        .frame(height: 6)
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                HStack(spacing: 10) {
                    small("shuffle", "عشوائي", on: music.shuffle) { music.shuffle.toggle() }
                    Spacer()
                    small("backward.fill", "السابق") { music.previous() }
                    Button { music.toggle() } label: {
                        Image(systemName: music.playing ? "pause.fill" : "play.fill").font(.system(size: 18))
                            .foregroundStyle(.white).frame(width: 48, height: 48)
                            .background(Circle().fill(Moj.tealButton)).contentShape(Circle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(music.playing ? "إيقاف" : "تشغيل")
                    small("forward.fill", "التالي") { music.next() }
                    Spacer()
                    small("repeat.1", "تكرار المقطع", on: music.repeatOne) { music.repeatOne.toggle() }
                }
                .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundStyle(Moj.muted)
                    Slider(value: Binding(get: { Double(music.volume) }, set: { music.volume = Float($0) }), in: 0...1)
                        .tint(Moj.tealButton)
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundStyle(Moj.muted)
                }
                .environment(\.layoutDirection, .leftToRight)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(music.tracks.indices, id: \.self) { i in
                            Button { music.play(at: i) } label: {
                                HStack {
                                    Image(systemName: i == music.index && music.playing ? "speaker.wave.2.fill" : "music.note")
                                        .font(.system(size: 12)).foregroundStyle(i == music.index ? Moj.tealText : Moj.muted).frame(width: 18)
                                    Text(music.tracks[i].deletingPathExtension().lastPathComponent).mojText(13.5, i == music.index ? .medium : .regular).lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 10).fill(i == music.index ? Moj.mint : Color.clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
    }

    private func small(_ icon: String, _ label: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14))
                .foregroundStyle(on ? Moj.tealText : Moj.inkSecondary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(on ? Moj.mint : Color.clear))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .help(label)
        .accessibilityLabel(label)
    }
}

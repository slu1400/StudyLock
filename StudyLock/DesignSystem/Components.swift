import SwiftUI

// MARK: - الحركة

enum Motion {
    /// cubic-bezier(.16,1,.3,1) للانتقالات الكبيرة
    static func out(_ d: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: d) }
    /// cubic-bezier(.7,0,.2,1) لحركة الفتح
    static func drain(_ d: Double) -> Animation { .timingCurve(0.7, 0, 0.2, 1, duration: d) }
    /// نابض للتفاعلات الصغيرة (ضغط، تحديد، ✓، تبديل).
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.78)
    /// نابض بطيء للخزانات وأشرطة التقدم.
    static let slowSpring = Animation.spring(response: 1.3, dampingFraction: 0.82)
    static let tab = spring
    static let reveal = out(0.7)
    /// التأخير المتدرّج بين عناصر القوائم.
    static func stagger(_ i: Int, base: Double = 0) -> Double { base + 0.05 * Double(min(i, 12)) }
    /// تبديل الشاشات: القديمة تختفي بسرعة، والجديدة تدخل بعدها بانزلاق خفيف، عشان ما يتراكبون.
    static var screen: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 12)).animation(out(0.45).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
    /// النوافذ المنبثقة (الإعدادات، البحث، التقارير…): تكبر من ٠٫٩٦ مع تلاشي.
    static var pop: AnyTransition { .scale(scale: 0.96).combined(with: .opacity) }
}

private struct AmbientKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// الحركة المتكررة (الموج والفقاعات) شغالة أو لا. توقف أثناء القراءة وحل الاختبار والطاقة المنخفضة.
    var mojAmbient: Bool {
        get { self[AmbientKey.self] }
        set { self[AmbientKey.self] = newValue }
    }
}

// MARK: - البطاقة

/// بطاقة: سطح + حد رفيع + ظلين صغيرين محايدين (فاتح). الداكن: حد بدون ظل.
struct MojCard: ViewModifier {
    var radius: CGFloat = 24
    var padding: CGFloat = 0
    var fill: Color = Moj.surface
    var lifted = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .padding(padding)
            .background {
                shape.fill(fill)
                    .shadow(color: scheme == .dark ? .clear : .black.opacity(0.06), radius: 1, y: 1)
                    .shadow(color: scheme == .dark ? .clear : .black.opacity(lifted ? 0.11 : 0.07), radius: lifted ? 9 : 6, y: lifted ? 6 : 4)
            }
            .overlay(shape.strokeBorder(Moj.line, lineWidth: 1))
    }
}

extension View {
    func mojCard(radius: CGFloat = 24, padding: CGFloat = 0, fill: Color = Moj.surface) -> some View {
        modifier(MojCard(radius: radius, padding: padding, fill: fill))
    }
}

/// مرور الماوس: ارتفاع نقطتين + ظل محايد أكبر شوي (0.2 ث). الداكن بدون ظل.
struct HoverLift: ViewModifier {
    var amount: CGFloat = 2
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let on = over && !reduceMotion
        content
            .compositingGroup()
            .shadow(color: .black.opacity(on && scheme != .dark ? 0.08 : 0), radius: on ? 12 : 6, y: on ? 8 : 4)
            .offset(y: on ? -amount : 0)
            .animation(.easeOut(duration: 0.2), value: over)
            .onHover { over = $0 }
    }
}

extension View {
    func hoverLift(_ amount: CGFloat = 2) -> some View { modifier(HoverLift(amount: amount)) }
}

// MARK: - الأزرار

struct MojButtonStyle: ButtonStyle {
    enum Kind { case primary, teal, tint, soft, ghost, outline, danger, sand, onDark }
    var kind: Kind = .primary
    var size: CGFloat = 16
    var height: CGFloat = 48
    var expand = false

    func makeBody(configuration: Configuration) -> some View {
        MojButtonBody(configuration: configuration, style: self)
    }

    struct MojButtonBody: View {
        let configuration: Configuration
        let style: MojButtonStyle
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.mojTint) private var tint
        @State private var hover = false

        var body: some View {
            let (bg, fg, stroke) = colors
            configuration.label
                .font(MojFont.text(style.size, .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, style.kind == .ghost ? 10 : 22)
                .frame(minWidth: 44, minHeight: max(44, style.height))
                .frame(maxWidth: style.expand ? .infinity : nil)
                .background(Capsule().fill(bg))
                .overlay(Capsule().fill(Color.white.opacity(hover && enabled && style.kind != .ghost ? 0.08 : 0)))
                .overlay(Capsule().strokeBorder(stroke, lineWidth: stroke == .clear ? 0 : 1))
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
                .onHover { hover = $0 }
        }

        var colors: (Color, Color, Color) {
            switch style.kind {
            case .primary: return (Moj.primary, Moj.onPrimary, .clear)
            case .teal: return (Moj.tealButton, .white, .clear)
            case .tint: return (tint.solid, .white, .clear)
            case .soft: return (tint.soft, tint.text, .clear)
            case .ghost: return (.clear, Moj.ink, .clear)
            case .outline: return (Moj.surface, Moj.ink, Moj.line)
            case .danger: return (Moj.dangerBg, Moj.danger, Moj.dangerLine)
            case .sand: return (Moj.sand, Moj.sandText, .clear)
            case .onDark: return (Color.white.opacity(0.18), .white, Color.white.opacity(0.35))
            }
        }
    }
}

extension ButtonStyle where Self == MojButtonStyle {
    static var mojPrimary: MojButtonStyle { MojButtonStyle(kind: .primary) }
    static var mojTeal: MojButtonStyle { MojButtonStyle(kind: .teal) }
    static var mojSoft: MojButtonStyle { MojButtonStyle(kind: .soft) }
    static var mojGhost: MojButtonStyle { MojButtonStyle(kind: .ghost, height: 40) }
    static var mojOutline: MojButtonStyle { MojButtonStyle(kind: .outline) }
    static var mojDanger: MojButtonStyle { MojButtonStyle(kind: .danger) }
    static func moj(_ k: MojButtonStyle.Kind, size: CGFloat = 16, height: CGFloat = 48, expand: Bool = false) -> MojButtonStyle {
        MojButtonStyle(kind: k, size: size, height: height, expand: expand)
    }
}

/// زر أيقونة (الأدوات): دائرة 40 بحد رفيع، soft عند المرور، primary عند التفعيل.
struct IconButton: View {
    var icon: String
    var label: String
    var on = false
    var size: CGFloat = 40
    var action: () -> Void
    @State private var hover = false
    @Environment(\.mojTint) private var tint

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(on ? Moj.onPrimary : (hover ? tint.text : Moj.inkSecondary))
                .frame(width: size, height: size)
                .background(Circle().fill(on ? Moj.primary : (hover ? tint.soft : Moj.surface)))
                .overlay(Circle().strokeBorder(on ? Color.clear : Moj.line, lineWidth: 1))
                .frame(width: max(44, size), height: max(44, size))
                .contentShape(Circle())
                .animation(Motion.spring, value: on)
                .animation(.easeOut(duration: 0.15), value: hover)
        }
        .buttonStyle(PressScale())
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// ضغط بنابض 0.97 لأي زر بدون شكل.
struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Motion.spring, value: configuration.isPressed)
    }
}

/// أيقونة المادة: مربع زواياه 10 بخلفية soft ورمز بلون text.
struct SubjectIcon: View {
    var subjectId: String?
    var size: CGFloat = 36
    var filled = false
    var body: some View {
        let t = SubjectStyle.tint(subjectId)
        Image(systemName: SubjectStyle.icon(subjectId))
            .font(.system(size: size * 0.46, weight: filled ? .semibold : .regular))
            .foregroundStyle(filled ? Color.white : t.text)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(filled ? t.solid : t.soft))
            .accessibilityHidden(true)
    }
}

/// حلقة تقدم صغيرة بلون المادة.
struct ProgressRing: View {
    var fraction: Double
    var tint: MojTint
    var size: CGFloat = 22
    var lineWidth: CGFloat = 3
    @State private var shown: Double = 0
    var body: some View {
        ZStack {
            Circle().stroke(Moj.track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, shown))
                .stroke(tint.solid, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // بدون هذا الصفر يطلع نقطة صغيرة (رأس الخط المدوّر).
                .opacity(shown > 0.005 ? 1 : 0)
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(Motion.slowSpring.delay(0.2)) { shown = fraction } }
        .onChange(of: fraction) { _, v in withAnimation(Motion.slowSpring) { shown = v } }
        .accessibilityLabel(AR.percent(fraction * 100))
    }
}

/// مفتاح مقسّم بشكل كبسولة (المنهج / الشروحات، اليوم / الفترة) مع مؤشر منزلق.
struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var useTint = false
    @Namespace private var ns
    @Environment(\.mojTint) private var tint

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let value = options[i].0
                let label = options[i].1
                let on = selection == value
                Button { withAnimation(Motion.spring) { selection = value } } label: {
                    Text(label)
                        .font(MojFont.text(14, .medium))
                        .foregroundStyle(on ? (useTint ? Color.white : Moj.onPrimary) : Moj.inkSecondary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 34)
                        .background {
                            if on {
                                Capsule().fill(useTint ? tint.solid : Moj.primary).matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Moj.surfaceSoft))
        .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
    }
}

// MARK: - الموج

struct WaveShape: Shape {
    var phase: Double
    var amplitude: CGFloat
    var baseline: CGFloat   // من فوق (0...1)
    var wavelength: CGFloat = 200

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y0 = rect.height * baseline
        p.move(to: CGPoint(x: 0, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: y0))
        var x: CGFloat = 0
        while x <= rect.width + 4 {
            let y = y0 + sin((x / wavelength + CGFloat(phase)) * 2 * .pi) * amplitude
            p.addLine(to: CGPoint(x: x, y: y))
            x += 4
        }
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.closeSubpath()
        return p
    }
}

/// طبقة موج تتحرك أفقياً. توقف لما الحركة المحيطة توقف أو «تقليل الحركة» مفعّل.
struct WaveLayer: View {
    var color: Color
    var amplitude: CGFloat = 8
    var baseline: CGFloat = 0.3
    var period: Double = 7
    var reversed = false
    var wavelength: CGFloat = 200
    @Environment(\.mojAmbient) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let running = ambient && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate / period
            let phase = (reversed ? -t : t).truncatingRemainder(dividingBy: 1)
            WaveShape(phase: running ? phase : 0.25, amplitude: amplitude, baseline: baseline, wavelength: wavelength)
                .fill(color)
        }
    }
}

/// خزان ماء بالنسبة (التقدم)، بلون المادة.
struct WaterTank: View {
    var fraction: Double
    var cornerRadius: CGFloat = 22
    var background: Color? = nil
    var tint: MojTint? = nil
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mojTint) private var envTint

    var body: some View {
        let t = tint ?? envTint
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                (background ?? t.soft)
                let h = max(0, min(1, shown)) * geo.size.height
                ZStack(alignment: .top) {
                    WaveLayer(color: t.foam, amplitude: 5, baseline: 0.0, period: 12, reversed: true, wavelength: 140)
                        .frame(height: 24).offset(y: -10)
                    WaveLayer(color: t.solid, amplitude: 5, baseline: 0.15, period: 7, wavelength: 160)
                        .frame(height: 24).offset(y: -6)
                    Rectangle().fill(t.solid).padding(.top, 14)
                }
                .frame(height: h + (h > 0 ? 10 : 0))
                .opacity(h > 0 ? 1 : 0)
                Bubbles().frame(height: geo.size.height * 0.8)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.4), value: t.solidHex)
        .onAppear {
            if reduceMotion { shown = fraction } else { withAnimation(Motion.slowSpring.delay(0.15)) { shown = fraction } }
        }
        .onChange(of: fraction) { _, v in
            if reduceMotion { shown = v } else { withAnimation(Motion.slowSpring) { shown = v } }
        }
        .accessibilityElement()
        .accessibilityLabel("التقدم \(AR.percent(fraction * 100))")
    }
}

/// نسبة فوق الخزان: الجزء اللي تحت الماء أبيض واللي فوقه بلون المادة، عشان الرقم يبان دايماً
/// (قبل كان لون واحد ويضيع لما الماء يوصل نص الرقم).
struct TankPercent: View {
    var fraction: Double
    var tint: MojTint
    var size: CGFloat = 40
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            // الخزان يرسم ٤٪ كحد أدنى، فالقناع يمشي معه، بس الرقم نفسه يبقى الحقيقي (0٪ مو 4٪).
            let level = max(0.04, min(1, shown)) * geo.size.height
            // القناع لازم يكون بحجم الخزان كامل (مو بحجم النص)، عشان حد الأبيض يطابق سطح الماء.
            ZStack {
                label.foregroundStyle(tint.text)
                    .frame(width: geo.size.width, height: geo.size.height)
                label.foregroundStyle(Color.white)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .mask(alignment: .bottom) { Rectangle().frame(height: max(0, level - 2)) }
            }
        }
        .onAppear {
            if reduceMotion { shown = fraction } else { withAnimation(Motion.slowSpring.delay(0.15)) { shown = fraction } }
        }
        .onChange(of: fraction) { _, v in
            if reduceMotion { shown = v } else { withAnimation(Motion.slowSpring) { shown = v } }
        }
        .accessibilityHidden(true)
    }

    private var label: some View {
        CountUp(target: fraction * 100, suffix: "%").font(MojFont.display(size, .semibold))
    }
}

struct Bubbles: View {
    @Environment(\.mojAmbient) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if ambient && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                Canvas { g, size in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    for i in 0..<5 {
                        let p = ((t + Double(i) * 1.1) / 5).truncatingRemainder(dividingBy: 1)
                        let x = size.width * (0.15 + 0.17 * CGFloat(i))
                        let y = size.height * (1 - CGFloat(p))
                        let r = CGFloat(3 + i % 3 * 2) * CGFloat(0.5 + p * 0.5)
                        let alpha = p < 0.15 ? p / 0.15 * 0.9 : 0.9 * (1 - p)
                        g.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                 with: .color(.white.opacity(alpha)), lineWidth: 1.5)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// شعار «موج»: دائرة فيها موج يتحرك بهدوء.
struct MojLogo: View {
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            Circle().fill(Moj.fixed(0x0B2E33))
            WaveLayer(color: Moj.fixed(0x0E9384), amplitude: size * 0.07, baseline: 0.55, period: 7, wavelength: size)
                .clipShape(Circle())
        }
        .frame(width: size, height: size)
        .environment(\.mojAmbient, true)
        .accessibilityHidden(true)
    }
}

/// الخلفية: لون صلب وموجة هادية تحت (بدون بقع ضبابية).
struct AmbientBackground: View {
    var body: some View {
        ZStack {
            Moj.background
            VStack {
                Spacer()
                ZStack(alignment: .bottom) {
                    WaveLayer(color: Moj.wave, amplitude: 10, baseline: 0.45, period: 16, reversed: true, wavelength: 520)
                        .frame(height: 120).opacity(0.45)
                    WaveLayer(color: Moj.wave, amplitude: 8, baseline: 0.55, period: 11, wavelength: 380)
                        .frame(height: 90).opacity(0.6)
                }
            }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

// MARK: - ظهور العناصر

/// انزلاق 16 نقطة + تلاشي (بدون تغبيش).
struct Reveal: ViewModifier {
    var delay: Double = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .onAppear {
                if reduceMotion { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
                else { withAnimation(Motion.reveal.delay(delay)) { shown = true } }
            }
    }
}

extension View {
    func reveal(_ delay: Double = 0) -> some View { modifier(Reveal(delay: delay)) }
}

/// نبضة: حلقة رفيعة بلون المادة تتوسع وتتلاشى مرة وحدة (بدل اللمعة).
struct PulseRing: View {
    var active: Bool
    var color: Color
    @State private var t: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Capsule()
            .strokeBorder(color, lineWidth: 2)
            .scaleEffect(x: 1 + 0.12 * t, y: 1 + 0.45 * t)
            .opacity(Double(1 - t))
            .allowsHitTesting(false)
            .onAppear { run() }
            .onChange(of: active) { _, _ in run() }
    }
    private func run() {
        guard active, !reduceMotion else { t = 1; return }
        t = 0
        withAnimation(.easeOut(duration: 1.1).delay(0.5)) { t = 1 }
    }
}

/// ✓ يُرسم بخط متحرك.
struct DrawnCheck: View {
    var color: Color = .white
    var lineWidth: CGFloat = 6
    var delay: Double = 0
    @State private var p: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        CheckShape()
            .trim(from: 0, to: p)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .onAppear {
                if reduceMotion { p = 1 } else { withAnimation(.easeOut(duration: 0.55).delay(delay)) { p = 1 } }
            }
    }
}

struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.18, y: r.minY + r.height * 0.54))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.76))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.84, y: r.minY + r.height * 0.28))
        return p
    }
}

/// قطرات تتناثر من سطح الماء مرة وحدة (نجاح الاختبار).
struct Droplets: View {
    var tint: MojTint
    var count = 18
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { ctx in
                Canvas { g, size in
                    let t = ctx.date.timeIntervalSince(start)
                    guard t < 2.4 else { return }
                    for i in 0..<count {
                        let seed = Double(i) * 12.9898
                        let rnd = { (k: Double) in (sin(seed * k) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
                        let delay = rnd(1.7) * 0.35
                        let tt = max(0, t - delay)
                        guard tt > 0 else { continue }
                        let vx = (rnd(3.1) - 0.5) * 260
                        let vy = -(260 + rnd(5.3) * 260)
                        let x = size.width * (0.2 + 0.6 * rnd(7.7)) + vx * tt
                        let y = size.height + vy * tt + 0.5 * 900 * tt * tt
                        let r = 3 + rnd(9.1) * 5
                        let alpha = max(0, 1 - tt / 1.8)
                        let c: Color = i % 3 == 0 ? tint.foam : (i % 3 == 1 ? tint.solid : .white)
                        g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 1.25, width: r * 2, height: r * 2.5)), with: .color(c.opacity(alpha)))
                    }
                }
            }
            .allowsHitTesting(false)
            .onAppear { start = Date() }
        }
    }
}

/// رقم يعد من صفر.
struct CountingText: View, Animatable {
    var value: Double
    var suffix: String = ""
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View { Text(AR.n(Int(value.rounded())) + suffix) }
}

struct CountUp: View {
    var target: Double
    var suffix: String = ""
    var duration: Double = 1.6
    @State private var v: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        CountingText(value: v, suffix: suffix)
            .onAppear { if reduceMotion { v = target } else { withAnimation(Motion.out(duration)) { v = target } } }
            .onChange(of: target) { _, t in if reduceMotion { v = t } else { withAnimation(Motion.out(1.4)) { v = t } } }
    }
}

/// نقاط الخطوات أو نقاط الرقم السري.
struct Dots: View {
    var count: Int
    var filled: Int
    var color: Color = Moj.ink
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { i in
                Circle()
                    .fill(i < filled ? color : Color.clear)
                    .overlay(Circle().strokeBorder(i < filled ? color : Moj.outline, lineWidth: 1.5))
                    .frame(width: size, height: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(AR.n(filled)) من \(AR.n(count))")
    }
}

struct Chip: View {
    var text: String
    var fill: Color = Moj.mint
    var color: Color = Moj.tealDeep
    init(text: String, fill: Color = Moj.mint, color: Color = Moj.tealDeep) { self.text = text; self.fill = fill; self.color = color }
    init(text: String, tint: MojTint) { self.text = text; self.fill = tint.soft; self.color = tint.text }
    var body: some View {
        Text(text)
            .font(MojFont.text(13, .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(fill))
    }
}

/// اهتزاز (لوحة الرقم عند الغلط).
struct Shake: GeometryEffect {
    var travel: CGFloat = 8
    var shakes: CGFloat = 3
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * shakes * 2), y: 0))
    }
}

/// شاشة بعنوان كبير في النص (تستخدمها الشاشات الهادية).
struct CenteredHero<Content: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 18) {
            Text(title).mojDisplay(36, .bold).multilineTextAlignment(.center).reveal()
            if let subtitle { Text(subtitle).mojText(17, .regular, Moj.inkSecondary).multilineTextAlignment(.center).reveal(0.06) }
            content.reveal(0.12)
        }
        .frame(maxWidth: 720)
        .padding(40)
    }
}

// MARK: - لوحة الأرقام (مثل النموذج)

/// زر لوحة الأرقام: زاوية 18، خط العناوين، خلفية بلون الخلفية. «تم» بلون الأزرار الرئيسية.
struct KeypadKeyStyle: ButtonStyle {
    enum Kind { case digit, ok, clear }
    var kind: Kind = .digit
    var height: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        KeyBody(configuration: configuration, kind: kind, height: height)
    }

    private struct KeyBody: View {
        let configuration: Configuration
        let kind: Kind
        let height: CGFloat
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(kind == .ok ? MojFont.text(16, .medium) : MojFont.display(23, .semibold))
                .foregroundStyle(kind == .ok ? Moj.onPrimary : Moj.ink)
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(kind == .ok ? Moj.primary : kind == .clear ? Color.clear : Moj.background))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
        }
    }
}

/// لوحة أرقام 3×4: تسعة أرقام، ثم مسح، رقم، تم. الترتيب يجي من برا (مخلوط أو عادي).
struct Keypad: View {
    var order: [Int]
    var okLabel = "تم"
    var keyHeight: CGFloat = 56
    var spacing: CGFloat = 10
    var onDigit: (Int) -> Void
    var onDelete: () -> Void
    var onOK: () -> Void

    var body: some View {
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(0..<3, id: \.self) { r in
                GridRow {
                    ForEach(0..<3, id: \.self) { c in digit(order[r * 3 + c]) }
                }
            }
            GridRow {
                Button(action: onDelete) { Image(systemName: "delete.left").font(.system(size: 20, weight: .medium)) }
                    .buttonStyle(KeypadKeyStyle(kind: .clear, height: keyHeight))
                    .accessibilityLabel("مسح")
                digit(order[9])
                Button(okLabel, action: onOK).buttonStyle(KeypadKeyStyle(kind: .ok, height: keyHeight))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func digit(_ n: Int) -> some View {
        Button { onDigit(n) } label: { Text(AR.n(n)) }
            .buttonStyle(KeypadKeyStyle(height: keyHeight))
            .accessibilityLabel("رقم \(AR.n(n))")
    }
}

/// يلتقط الأرقام من الكيبورد (والحذف وEnter) للوحات الأرقام.
struct DigitKeyCatcher: NSViewRepresentable {
    var onDigit: (Int) -> Void
    var onDelete: () -> Void
    var onEnter: () -> Void

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
            if NSApp.keyWindow?.firstResponder is NSTextView { return e }
            let c = context.coordinator
            if let ch = e.charactersIgnoringModifiers, let d = Int(AR.latinDigits(ch)), (0...9).contains(d) { c.onDigit(d); return nil }
            switch e.keyCode {
            case 51, 117: c.onDelete(); return nil
            case 36, 76: c.onEnter(); return nil
            default: return e
            }
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onDigit = onDigit
        context.coordinator.onDelete = onDelete
        context.coordinator.onEnter = onEnter
    }
    func makeCoordinator() -> Coordinator { Coordinator(onDigit: onDigit, onDelete: onDelete, onEnter: onEnter) }
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let m = coordinator.monitor { NSEvent.removeMonitor(m) }
    }

    final class Coordinator {
        var onDigit: (Int) -> Void
        var onDelete: () -> Void
        var onEnter: () -> Void
        var monitor: Any?
        init(onDigit: @escaping (Int) -> Void, onDelete: @escaping () -> Void, onEnter: @escaping () -> Void) {
            self.onDigit = onDigit; self.onDelete = onDelete; self.onEnter = onEnter
        }
    }
}

/// نقاط إدخال الرقم السري (14 نقطة، تعبئة بلون primary).
struct PinDots: View {
    var count: Int
    var filled: Int
    var size: CGFloat = 14
    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { i in
                Circle()
                    .fill(i < filled ? Moj.primary : Color.clear)
                    .overlay(Circle().strokeBorder(i < filled ? Color.clear : Moj.outline, lineWidth: 1.5))
                    .frame(width: size, height: size)
                    .scaleEffect(i < filled ? 1.1 : 1)
                    .animation(Motion.spring, value: filled)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("\(AR.n(filled)) أرقام")
    }
}

import SwiftUI

// MARK: - الحركة

enum Motion {
    /// cubic-bezier(.16,1,.3,1)
    static func out(_ d: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: d) }
    /// cubic-bezier(.7,0,.2,1) لحركة الفتح
    static func drain(_ d: Double) -> Animation { .timingCurve(0.7, 0, 0.2, 1, duration: d) }
    static let tab = out(0.6)
    static let reveal = out(0.9)
}

private struct AmbientKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// الحركة المتكررة (الموج والفقاعات) شغالة أو لا. توقف بعد ٦٠ ثانية من آخر انتقال وأثناء القراءة.
    var mojAmbient: Bool {
        get { self[AmbientKey.self] }
        set { self[AmbientKey.self] = newValue }
    }
}

// MARK: - البطاقة

struct MojCard: ViewModifier {
    var radius: CGFloat = 28
    var padding: CGFloat = 0
    var fill: Color = Moj.surface
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                // الظل على الشكل بس (مو على النص اللي داخله): 0 24 50 -30 بلون ink شفافية ٠٫٣٥.
                ZStack {
                    if scheme != .dark {
                        GeometryReader { g in
                            let inset = min(30, min(g.size.width, g.size.height) * 0.3)
                            RoundedRectangle(cornerRadius: max(0, min(radius, g.size.height / 2) - inset / 2), style: .continuous)
                                .fill(Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.35)))
                                .padding(inset)
                                .offset(y: 24)
                                .blur(radius: 22)
                        }
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.04)))
                            .offset(y: 1)
                    }
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(scheme == .dark ? Moj.line : Color.clear, lineWidth: 1)
                }
            }
    }
}

extension View {
    func mojCard(radius: CGFloat = 28, padding: CGFloat = 0, fill: Color = Moj.surface) -> some View {
        modifier(MojCard(radius: radius, padding: padding, fill: fill))
    }
}

// MARK: - الأزرار

struct MojButtonStyle: ButtonStyle {
    enum Kind { case primary, teal, soft, ghost, outline, danger, sand, onDark }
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

        var body: some View {
            let (bg, fg, stroke) = colors
            configuration.label
                .font(MojFont.text(style.size, .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, style.kind == .ghost ? 10 : 22)
                .frame(minWidth: 44, minHeight: max(44, style.height))
                .frame(maxWidth: style.expand ? .infinity : nil)
                .background(Capsule().fill(bg))
                .overlay(Capsule().strokeBorder(stroke, lineWidth: stroke == .clear ? 0 : 1.5))
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(Motion.out(0.3), value: configuration.isPressed)
        }

        var colors: (Color, Color, Color) {
            switch style.kind {
            case .primary: return (Moj.primary, Moj.onPrimary, .clear)
            case .teal: return (Moj.tealButton, .white, .clear)
            case .soft: return (Moj.mint, Moj.tealDeep, .clear)
            case .ghost: return (.clear, Moj.ink, .clear)
            case .outline: return (Moj.surface, Moj.ink, Moj.outline)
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

/// مفتاح مقسّم بشكل كبسولة (المنهج / الشروحات، اليوم / الفترة).
struct Segmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let value = options[i].0
                let label = options[i].1
                Button { withAnimation(Motion.tab) { selection = value } } label: {
                    Text(label)
                        .font(MojFont.text(14, .medium))
                        .foregroundStyle(selection == value ? Moj.onPrimary : Moj.inkSecondary)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 36)
                        .background {
                            if selection == value {
                                Capsule().fill(Moj.primary).matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .mojCard(radius: 999)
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

/// خزان ماء بالنسبة (التقدم).
struct WaterTank: View {
    var fraction: Double
    var cornerRadius: CGFloat = 22
    var background: Color = Moj.track
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                background
                let h = max(0, min(1, shown)) * geo.size.height
                ZStack(alignment: .top) {
                    WaveLayer(color: Moj.foam, amplitude: 5, baseline: 0.0, period: 12, reversed: true, wavelength: 140)
                        .frame(height: 24).offset(y: -10)
                    WaveLayer(color: Moj.teal, amplitude: 5, baseline: 0.15, period: 7, wavelength: 160)
                        .frame(height: 24).offset(y: -6)
                    Rectangle().fill(Moj.teal).padding(.top, 14)
                }
                .frame(height: h + (h > 0 ? 10 : 0))
                .opacity(h > 0 ? 1 : 0)
                Bubbles().frame(height: geo.size.height * 0.8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .onAppear {
            if reduceMotion { shown = fraction } else { withAnimation(Motion.out(1.8)) { shown = fraction } }
        }
        .onChange(of: fraction) { _, v in
            if reduceMotion { shown = v } else { withAnimation(Motion.out(1.6)) { shown = v } }
        }
        .accessibilityElement()
        .accessibilityLabel("التقدم \(AR.percent(fraction * 100))")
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

/// شعار «موج»: دائرة فيها موج.
struct MojLogo: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(Color(nsColor: NSColor(hex: 0x0B2E33)))
            WaveLayer(color: Color(nsColor: NSColor(hex: 0x0E9384)), amplitude: size * 0.07, baseline: 0.55, period: 7, wavelength: size)
                .clipShape(Circle())
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// الخلفية: بقعتين ضبابيتين وموجة تحت.
struct AmbientBackground: View {
    @Environment(\.mojAmbient) private var ambient
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Moj.background
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !(ambient && !reduceMotion))) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    let d1 = CGFloat(sin(t / 22 * 2 * .pi)), d2 = CGFloat(sin(t / 28 * 2 * .pi))
                    ZStack {
                        Circle().fill(Moj.blob1).frame(width: 520, height: 520).blur(radius: 80)
                            .position(x: 140 + d1 * 40, y: 0 + d1 * -30)
                        Circle().fill(Moj.blob2).frame(width: 420, height: 420).blur(radius: 90).opacity(0.6)
                            .position(x: geo.size.width + 10 - d2 * 40, y: 330 + d2 * 30)
                    }
                }
                VStack {
                    Spacer()
                    WaveLayer(color: Moj.wave, amplitude: 10, baseline: 0.35, period: 12, reversed: true, wavelength: 400)
                        .frame(height: 110).opacity(0.5)
                }
            }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

// MARK: - ظهور العناصر

struct Reveal: ViewModifier {
    var delay: Double = 0
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 20)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .onAppear {
                if reduceMotion { shown = true } else { withAnimation(Motion.reveal.delay(delay)) { shown = true } }
            }
    }
}

extension View {
    func reveal(_ delay: Double = 0) -> some View { modifier(Reveal(delay: delay)) }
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
            .onChange(of: target) { _, t in withAnimation(Motion.out(1.4)) { v = t } }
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
            Text(title).mojDisplay(44, .bold).multilineTextAlignment(.center).reveal()
            if let subtitle { Text(subtitle).mojText(17, .regular, Moj.inkSecondary).multilineTextAlignment(.center).reveal(0.06) }
            content.reveal(0.12)
        }
        .frame(maxWidth: 720)
        .padding(40)
    }
}

// MARK: - لوحة الأرقام (مثل النموذج)

/// زر لوحة الأرقام: زاوية ١٨، خط El Messiri، خلفية بلون الخلفية. «تم» بلون الأزرار الرئيسية.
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
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.out(0.3), value: configuration.isPressed)
        }
    }
}

/// لوحة أرقام ٣×٤: تسعة أرقام، ثم مسح، رقم، تم. الترتيب يجي من برا (مخلوط أو عادي).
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

/// نقاط إدخال الرقم السري (١٤ نقطة، تعبئة بلون tealButton).
struct PinDots: View {
    var count: Int
    var filled: Int
    var size: CGFloat = 14
    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { i in
                Circle()
                    .fill(i < filled ? Moj.tealButton : Color.clear)
                    .overlay(Circle().strokeBorder(i < filled ? Color.clear : Moj.outline, lineWidth: 1.5))
                    .frame(width: size, height: size)
                    .scaleEffect(i < filled ? 1.1 : 1)
                    .animation(Motion.out(0.25), value: filled)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("\(AR.n(filled)) أرقام")
    }
}

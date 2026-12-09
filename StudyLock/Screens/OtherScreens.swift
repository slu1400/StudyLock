import SwiftUI

private func hoursWord(_ h: Int) -> String {
    switch h {
    case 1: return "ساعة"
    case 2: return "ساعتين"
    case 3...10: return AR.n(h) + " ساعات"
    default: return AR.n(h) + " ساعة"
    }
}

/// «يومين و٤ ساعات»، «٣ ساعات و٢٠ دقيقة»، «١٢ دقيقة»
private func spanWords(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds / 60))
    let d = total / 1440, h = (total % 1440) / 60, m = total % 60
    if d > 0 { return h > 0 ? AR.daysWord(d) + " و" + hoursWord(h) : AR.daysWord(d) }
    if h > 0 { return m > 0 ? hoursWord(h) + " و" + AR.minutesWord(m) : hoursWord(h) }
    return m > 0 ? AR.minutesWord(m) : "أقل من دقيقة"
}

/// موجة ثابتة أسفل الشاشة (مثل النموذج).
private struct BottomWater: View {
    var height: CGFloat
    var wave: Color
    var fill: Color
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .top) {
                WaveLayer(color: wave, amplitude: 10, baseline: 0.5, period: 9, wavelength: 900)
                    .frame(height: 40).offset(y: -20)
                fill.padding(.top, 10)
            }
            .frame(height: height)
        }
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// قبل البداية: عد تنازلي، والجهاز مفتوح عادي.
struct ScheduledView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let start = model.state.period?.start ?? model.now
        let end = model.state.period?.deadline ?? start
        let tz = model.state.period?.timeZone ?? .current
        ZStack {
            BottomWater(height: 80, wave: Moj.tide, fill: Moj.tide)
            VStack(spacing: 10) {
                Text("تبدأ الفترة بعد").mojText(15, .regular, Moj.muted).reveal()
                Text(spanWords(start.timeIntervalSince(model.now)))
                    .font(MojFont.display(96, .bold)).multilineTextAlignment(.center)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .reveal(0.06)
                Text("\(AR.date(start, tz: tz)) الساعة \(AR.time(start, tz: tz))، وتنتهي \(AR.date(end, tz: tz))")
                    .mojText(16, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                    .reveal(0.1)
                Text("الجهاز مفتوح عادي لين تبدأ").mojText(14, .regular, Moj.tealDeep)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(Capsule().fill(Moj.mint))
                    .padding(.top, 6)
                    .reveal(0.14)
            }
            .padding(40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// نهاية الفترة: احتفال وملخص، والجهاز مفتوح.
struct FinishedView: View {
    @Environment(AppModel.self) private var model
    @State private var showStats = false
    @State private var confirmUninstall = false

    var body: some View {
        let summary = model.core?.summary()
        GeometryReader { geo in
        let water = showStats ? 0 : min(150, geo.size.height * 0.16)
        ZStack {
            if !showStats { BottomWater(height: water, wave: Color(nsColor: NSColor(hex: 0x7DD3C7)), fill: Moj.breakScreen) }
            ScrollView {
                VStack(spacing: 14) {
                    Circle()
                        .fill(RadialGradient(colors: [.white, Color(nsColor: NSColor(hex: 0xE9F3F1)), Color(nsColor: NSColor(hex: 0xBFD7D3))],
                                             center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 70))
                        .frame(width: 96, height: 96)
                        .shadow(color: Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.35)), radius: 18, y: 18)
                        .reveal()
                    Text(reason(model.state.finishReason)).mojText(15, .regular, Moj.tealText).reveal(0.05)
                    Text("انتهت الفترة، والجهاز مفتوح").mojDisplay(52, .bold).multilineTextAlignment(.center).reveal(0.1)
                    if let s = summary {
                        HStack(spacing: 12) {
                            tile("وقت المذاكرة", hoursWord(max(0, Int((s.studySeconds / 3600).rounded()))))
                            tile("الدروس", "\(AR.n(s.lessonsCompleted)) من \(AR.n(s.lessonsTotal))")
                            tile("متوسط الدرجات", s.averageScore.map(AR.percent) ?? "—")
                            tile("أطول يوم", longest(s.longestDaySeconds))
                        }
                        .padding(.top, 8)
                        .reveal(0.16)
                    }
                    HStack(spacing: 10) {
                        Button { withAnimation(Motion.out(0.4)) { showStats.toggle() } } label: {
                            Text(showStats ? "إخفاء الإحصائيات" : "الإحصائيات").font(MojFont.text(15.5)).foregroundStyle(Moj.ink)
                                .padding(.horizontal, 22).frame(height: 50)
                                .background(Capsule().fill(Moj.surface))
                                .shadow(color: Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.12)), radius: 12, y: 8)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        Button { try? model.perform { try $0.newPeriod() } } label: {
                            Text("فترة جديدة").font(MojFont.text(15.5)).foregroundStyle(Moj.onPrimary)
                                .padding(.horizontal, 24).frame(height: 50)
                                .background(Capsule().fill(Moj.primary)).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        Button { confirmUninstall = true } label: {
                            Text("إزالة التطبيق").font(MojFont.text(15.5)).foregroundStyle(Moj.danger)
                                .padding(.horizontal, 22).frame(height: 50)
                                .background(Capsule().fill(Moj.dangerBg))
                                .overlay(Capsule().strokeBorder(Moj.dangerLine, lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 12)
                    .reveal(0.22)
                    Text("«إزالة التطبيق» تطلب كلمة سر الماك").mojText(13, .regular, Moj.muted).reveal(0.26)
                    if showStats { StatsView().frame(maxWidth: 1200, minHeight: 700).padding(.top, 20) }
                }
                .padding(.horizontal, 40).padding(.vertical, showStats ? 40 : 20)
                .frame(maxWidth: .infinity)
                .frame(minHeight: showStats ? 0 : geo.size.height - water - 20)
            }
            .scrollDisabled(!showStats)
            .padding(.bottom, showStats ? 0 : water + 20)
        }
        }
        .overlay {
            if confirmUninstall {
                ConfirmCard(title: "إزالة التطبيق", message: "افتح ملف الـDMG وشغّل «uninstall.command». بيطلب كلمة سر الماك، ويوقف الحارس ويحذف ملفاته.",
                            confirm: "فهمت", cancel: "رجوع", onConfirm: { confirmUninstall = false }, onCancel: { confirmUninstall = false })
            }
        }
    }

    private func longest(_ seconds: Double) -> String {
        let h = seconds / 3600
        if h < 1 { return AR.minutesWord(Int((seconds / 60).rounded())) }
        let r = (h * 2).rounded() / 2
        return r == r.rounded() ? hoursWord(Int(r)) : AR.digits(String(format: "%.1f", r)).replacingOccurrences(of: ".", with: "٫") + " ساعة"
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).mojText(13, .regular, Moj.muted)
            Text(value).font(MojFont.display(28, .bold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(width: 150)
        .mojCard(radius: 22)
    }

    private func reason(_ r: FinishReason?) -> String {
        switch r {
        case .allLessonsDone: return "خلّصت كل الدروس"
        case .deadlineReached: return "وصل موعد النهاية"
        case .guardianEnded: return "ألغى الشخص الثاني الفترة"
        case nil: return ""
        }
    }
}

/// خطأ: القفل باقي، والشخص الثاني يقدر يفتح بالرقم السري أو كود الطوارئ.
struct ErrorScreen: View {
    @Environment(AppModel.self) private var model
    var message: String?
    @State private var panel: Bool? = nil   // nil: مخفية، false: رقم سري، true: كود

    var body: some View {
        ZStack {
            BottomWater(height: 80, wave: Moj.tide, fill: Moj.tide)
            if let viaCode = panel, model.core != nil {
                VStack(spacing: 0) {
                    GuardianView(startWithCode: viaCode, onClose: { withAnimation(Motion.out(0.4)) { panel = nil } })
                }
                .transition(.opacity)
            } else {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Moj.dangerBg)
                        Text("!").font(MojFont.display(36, .bold)).foregroundStyle(Moj.danger)
                    }
                    .frame(width: 72, height: 72)
                    Text("صار خطأ، والقفل باقي").mojDisplay(40, .bold).multilineTextAlignment(.center)
                    Text("التطبيق ما يقدر يوصل للحارس. الجهاز ما ينفتح من نفسه.")
                        .mojText(16, .regular, Moj.inkSecondary)
                        .multilineTextAlignment(.center).lineSpacing(8)
                        .frame(maxWidth: 520)
                    if let message {
                        Text(message).mojText(14, .regular, Moj.muted)
                            .multilineTextAlignment(.center).frame(maxWidth: 520)
                            .textSelection(.enabled)
                    }
                    if model.core != nil {
                        HStack(spacing: 10) {
                            Button { withAnimation(Motion.out(0.4)) { panel = false } } label: {
                                Text("الرقم السري").font(MojFont.text(15.5)).foregroundStyle(Moj.onPrimary)
                                    .padding(.horizontal, 24).frame(height: 48)
                                    .background(Capsule().fill(Moj.primary)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            Button { withAnimation(Motion.out(0.4)) { panel = true } } label: {
                                Text("كود الطوارئ").font(MojFont.text(15.5)).foregroundStyle(Moj.ink)
                                    .padding(.horizontal, 22).frame(height: 48)
                                    .background(Capsule().fill(Moj.surface)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(40)
                .reveal()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// وضع الليل: بعد ٥ دقائق بدون نشاط، الشاشة تخفت للساعة بس.
struct NightView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            Color(nsColor: NSColor(hex: 0x071214)).ignoresSafeArea()
            VStack(spacing: 18) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AR.time(ctx.date)).font(MojFont.display(110, .bold)).foregroundStyle(Color(nsColor: NSColor(hex: 0xB9CCCA))).monospacedDigit()
                }
                Text("الشاشة خفتت لأن ما فيه نشاط ٥ دقائق، حرّك الماوس عشان ترجع").mojText(15, .regular, Color(nsColor: NSColor(hex: 0x9FB3B1)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.userActivity() }
    }
}

/// الشاشات الثانية الموصولة: خلفية هادية فيها الساعة والوقت الباقي على البريك.
struct SecondaryDisplayView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AR.time(ctx.date)).font(MojFont.display(120, .bold)).monospacedDigit()
                }
                Text("البريك بعد \(AR.clock(model.core?.breakRemaining ?? 0))").mojText(22, .medium, Moj.inkSecondary)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.mojAmbient, false)
    }
}

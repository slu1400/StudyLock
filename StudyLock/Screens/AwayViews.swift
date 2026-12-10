import SwiftUI

enum AwayStyle {
    static func color(_ p: Phase) -> Color {
        switch p {
        case .meal: return Moj.amberScreen
        case .paused: return Moj.pauseBlue
        default: return Moj.breakScreen
        }
    }
    static func title(_ p: Phase, settings: StudySettings) -> String {
        switch p {
        case .shortBreak: return "وقت البريك: \(AR.minutesWord(Int(settings.shortBreakMinutes)))"
        case .longBreak: return "بريك طويل: \(AR.minutesWord(Int(settings.longBreakMinutes)))"
        case .meal: return "وقت الأكل: \(AR.minutesWord(Int(settings.mealMinutes)))"
        case .paused: return "إيقاف مؤقت من الشخص الثاني"
        default: return ""
        }
    }
    static func image(_ p: Phase) -> String {
        switch p { case .meal: return "bg-meal"; case .paused: return "bg-pause"; default: return "bg-break" }
    }
}

/// حركة الفتح: العنوان يظهر ٠٫٥ ث، بعدها الماء ينحسر لتحت (١٫٤ ث) وتنكشف الشاشة.
struct AwayRevealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: Phase
    @State private var titleShown = false
    @State private var drained = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ZStack(alignment: .top) {
                    WaveLayer(color: AwayStyle.color(phase).opacity(0.6), amplitude: 14, baseline: 0.5, period: 5, wavelength: 420)
                        .frame(height: 80).offset(y: -50)
                    AwayStyle.color(phase).padding(.top, 10)
                    if let img = NSImage(named: AwayStyle.image(phase)) {
                        Image(nsImage: img).resizable().scaledToFill().opacity(0.35).padding(.top, 10).clipped()
                    }
                }
                .offset(y: drained ? geo.size.height + 80 : 0)
                .opacity(reduceMotion && drained ? 0 : 1)

                VStack(spacing: 8) {
                    Text(AwayStyle.title(phase, settings: model.settings))
                        .font(MojFont.display(52, .bold))
                    Text("الجهاز ينفتح الحين").font(MojFont.text(16)).opacity(0.9)
                }
                .foregroundStyle(.white)
                .opacity(titleShown && !drained ? 1 : 0)
                    .offset(y: titleShown ? 0 : 16)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            if reduceMotion {
                titleShown = true
                withAnimation(.easeOut(duration: 0.3)) { drained = true }
                return
            }
            withAnimation(.easeOut(duration: 0.5)) { titleShown = true }
            withAnimation(Motion.drain(1.4).delay(0.5)) { drained = true }
        }
    }
}

/// رجوع القفل: الماء يطلع من تحت ويغطي الشاشة (١٫٢ ث)، وبعدها تبان المذاكرة.
struct FloodView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var risen = false
    @State private var gone = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                WaveLayer(color: Moj.background, amplitude: 14, baseline: 0.5, period: 5, wavelength: 420)
                    .frame(height: 80).offset(y: -50)
                Moj.background.padding(.top, 10)
                Text("نرجع للمذاكرة").font(MojFont.display(34, .bold)).foregroundStyle(Moj.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .offset(y: risen ? 0 : geo.size.height + 80)
            .opacity(gone ? 0 : 1)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            if reduceMotion {
                risen = true
                withAnimation(.easeOut(duration: 0.3)) { gone = true }
                return
            }
            withAnimation(Motion.out(1.2)) { risen = true }
            withAnimation(.easeOut(duration: 0.4).delay(1.25)) { gone = true }
        }
    }
}

/// الكبسولة العائمة وقت البريك والأكل والإيقاف. فوق كل النوافذ وفي كل الـSpaces.
struct AwayCapsuleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        let phase = model.state.phase
        let remaining = model.core?.awayRemaining ?? 0
        let lastMinute = remaining <= 60 && phase != .paused
        let tz = model.state.period?.timeZone ?? .current
        VStack {
            HStack(spacing: 14) {
                Circle().fill(.white.opacity(0.9)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label(phase, tz: tz)).font(MojFont.text(13)).foregroundStyle(.white.opacity(0.9))
                    Text(AR.clock(remaining)).font(MojFont.display(lastMinute ? 30 : 20, .bold)).monospacedDigit().foregroundStyle(.white)
                }
                if lastMinute {
                    Text("باقي دقيقة، احفظ شغلك").font(MojFont.text(14.5)).foregroundStyle(.white)
                }
                switch phase {
                case .meal:
                    capButton("خلّصت أكلي") { model.endAwayEarly() }
                case .paused:
                    capButton("رجّع القفل") {
                        model.showGuardian = true
                        model.onWindowModeChange?()
                    }
                default:
                    if model.core?.canPostponeBreak == true {
                        capButton("أجّل للرصيد") { model.postponeBreak() }
                    }
                    capButton("رجعني للمذاكرة") { model.endAwayEarly() }
                }
            }
            .padding(.leading, lastMinute ? 16 : 14)
            .padding(.trailing, lastMinute ? 16 : 10)
            .padding(.vertical, lastMinute ? 14 : 8)
            .frame(minHeight: lastMinute ? 76 : 52)
            .background(Capsule().fill(AwayStyle.color(phase)))
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
            .animation(reduceMotion ? nil : Motion.out(0.6), value: lastMinute)
            .offset(y: shown || reduceMotion ? 0 : -90)
            .opacity(shown ? 1 : 0)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.top, 6)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.3) : Motion.out(0.5)) { shown = true } }
        .onChange(of: phase) { _, p in if !p.isAway { shown = false } else { withAnimation(Motion.out(0.5)) { shown = true } } }
    }

    private func capButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(MojFont.text(14)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(.white.opacity(0.2)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func label(_ p: Phase, tz: TimeZone) -> String {
        switch p {
        case .shortBreak: return "بريك"
        case .longBreak: return "بريك طويل"
        case .meal: return "وقت الأكل"
        case .paused:
            if let end = model.state.awayEndsAt { return "متوقف مؤقتاً، يرجع القفل \(AR.time(end, tz: tz))" }
            return "متوقف مؤقتاً"
        default: return ""
        }
    }
}

// MARK: - الحضور

/// «لسه تذاكر؟»: يطلع بعد ١٠ دقائق بدون أي استجابة، والعداد واقف لين يجاوب.
struct PresencePrompt: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let mins = Int(model.settings.presenceIdleMinutes)
        VStack(spacing: 18) {
            Image(systemName: "hand.raised").font(.system(size: 30)).foregroundStyle(Moj.tealText)
                .frame(width: 64, height: 64).background(Circle().fill(Moj.mint))
            Text("لسه تذاكر؟").mojDisplay(32, .bold)
            Text("ما فيه أي استجابة من \(AR.minutesWord(mins))، فوقّفنا حسبان المذاكرة لين تجاوب.")
                .mojText(16, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("إيه، كنت أذاكر") { model.confirmPresence() }
                    .buttonStyle(.moj(.teal, expand: true))
                    .keyboardShortcut(.defaultAction)
                Button("وقفت مذاكرة") { model.stopStudying() }
                    .buttonStyle(.moj(.outline, expand: true))
            }
            Text("«كنت أذاكر» تحسب الدقايق اللي قبل السؤال، و«وقفت» ما تحسبها").mojText(13, .regular, Moj.muted)
        }
        .padding(32)
        .frame(width: 460)
        .mojCard()
    }
}

/// شريط «المذاكرة واقفة» فوق المحتوى بعد «وقفت مذاكرة».
struct StudyPausedBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "pause.circle").font(.system(size: 18)).foregroundStyle(Moj.pause.text)
            Text("حسبان المذاكرة واقف لأنك ضغطت «وقفت مذاكرة». الجهاز باقي مقفل.").mojText(14.5, .regular, Moj.pause.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.resumeStudying() } label: { Label("رجعت أذاكر", systemImage: "play.fill") }
                .buttonStyle(.moj(.primary, size: 14.5, height: 40))
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.pause.soft))
    }
}

// MARK: - الصلاة

/// «روح صلّ»: يقفل كل شي بعد الأذان بعشر دقايق، والمذاكرة والبريك واقفين.
struct PrayerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lock = model.state.prayerLock
        let name = lock.flatMap { Prayer(rawValue: $0.prayer)?.arabic } ?? "الصلاة"
        ZStack {
            Moj.fixed(0x0B2E33).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "moon.stars").font(.system(size: 44, weight: .light)).foregroundStyle(.white.opacity(0.9))
                Text("روح صلّ").font(MojFont.display(64, .bold)).foregroundStyle(.white)
                Text("أذّن \(name). الجهاز مقفل والعدادات واقفة لين ترجع.").mojText(18, .regular, .white.opacity(0.8))
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, (lock?.endsAt ?? ctx.date).timeIntervalSince(ctx.date))
                    VStack(spacing: 16) {
                        Text(AR.clock(left)).font(MojFont.display(40, .semibold)).monospacedDigit().foregroundStyle(.white)
                            .contentTransition(.numericText(countsDown: true))
                        if model.core?.canFinishPrayer == true {
                            Button { model.finishPrayer() } label: { Label("صليت", systemImage: "checkmark") }
                                .buttonStyle(.moj(.onDark, size: 17, height: 52))
                                .transition(.scale.combined(with: .opacity))
                        } else if let lock {
                            let wait = max(0, lock.startedAt.addingTimeInterval(model.settings.prayerDoneAfterMinutes * 60).timeIntervalSince(ctx.date))
                            Text("زر «صليت» يطلع بعد \(AR.clock(wait))").mojText(14, .regular, .white.opacity(0.6))
                        }
                    }
                    .animation(Motion.out(0.4), value: model.core?.canFinishPrayer == true)
                }
            }
            .padding(40)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// رصيد البريك: تاخذ منه متى ما بغيت.
struct BreakBankButton: View {
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        let bank = Int(((model.core?.breakBank ?? 0) / 60).rounded(.down))
        if bank >= 1 && model.state.phase == .studying {
            Button { open.toggle() } label: {
                Label("رصيد \(AR.n(bank)) د", systemImage: "cup.and.saucer.fill").font(MojFont.text(13.5, .medium))
                    .foregroundStyle(Moj.tealText)
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(Capsule().fill(Moj.mint)).contentShape(Capsule())
            }
            .buttonStyle(PressScale(scale: 0.96))
            .help("رصيد البريك من البريكات المؤجلة")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("خذ بريك من رصيدك").mojText(15, .semibold)
                    Text("رصيدك \(AR.minutesWord(bank)). بعد البريك، عداد المذاكرة يكمل من حيث وقف.").mojText(13, .regular, Moj.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(Array(Set([5, 10, 15, bank].filter { $0 >= 1 && $0 <= bank })).sorted(), id: \.self) { m in
                            Button(m == bank ? "كله (\(AR.n(m)) د)" : "\(AR.n(m)) د") { open = false; model.takeBankBreak(minutes: Double(m)) }
                                .buttonStyle(.moj(.soft, size: 13.5, height: 36))
                        }
                    }
                }
                .padding(16)
                .frame(width: 300)
                .environment(\.layoutDirection, .rightToLeft)
            }
        }
    }
}

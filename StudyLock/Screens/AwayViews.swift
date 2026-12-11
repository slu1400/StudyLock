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

/// حركة الفتح: العنوان يظهر 0.5 ث، بعدها الماء ينحسر لتحت (1.4 ث) وتنكشف الشاشة.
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

/// رجوع القفل: الماء يطلع من تحت ويغطي الشاشة (1.2 ث)، وبعدها تبان المذاكرة.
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

/// جزيرة البريك: ملزوقة بالنوتش فوق الشاشة. صغيرة على جنبي النوتش (الوقت والأيقونة)،
/// وأول ما تقرّب منها تنفتح بحركة ناعمة فيها الوقت الباقي والخيارات. تقدر تخفيها لخط صغير.
/// إذا باقي دقيقة تنزل منها رسالة «باقي دقيقة» بصوت خفيف.
struct AwayCapsuleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var notchWidth: CGFloat = 0
    var notchHeight: CGFloat = 0

    @State private var hovering = false
    @State private var intro = true
    @State private var hidden = false
    @State private var toast = false
    @State private var shown = false

    private var barH: CGFloat { max(notchHeight, 32) }

    enum IslandState { case tucked, ears, toast, open }

    var body: some View {
        let phase = model.state.phase
        let remaining = model.core?.awayRemaining ?? 0
        let lastMinute = remaining <= 60 && phase != .paused && phase.isAway
        let shape: IslandState = (hovering || intro) ? .open : toast ? .toast : hidden ? .tucked : .ears
        let size = islandSize(shape)
        VStack(spacing: 0) {
            let notch = NotchShape(radius: shape == .open || shape == .toast ? 26 : 12)
            ZStack(alignment: .top) {
                Color.black
                content(shape, phase: phase, remaining: remaining, lastMinute: lastMinute)
                    .frame(width: size.width, height: size.height, alignment: .top)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(notch)
            .background(notch.fill(Color.black).shadow(color: .black.opacity(shape == .open ? 0.35 : 0.15), radius: shape == .open ? 18 : 6, y: 6))
            .contentShape(Rectangle())
            .onHover { h in withAnimation(spring) { hovering = h } }
            .scaleEffect(shown ? 1 : 0.6, anchor: .top)
            .opacity(shown ? 1 : 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : spring) { shown = true }
            intro = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { withAnimation(spring) { intro = false } }
        }
        .onChange(of: phase) { _, p in
            if p.isAway {
                hidden = false
                withAnimation(spring) { shown = true; intro = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { withAnimation(spring) { intro = false } }
            } else {
                shown = false
            }
        }
        .onChange(of: lastMinute) { _, now in
            guard now else { toast = false; return }
            withAnimation(spring) { toast = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { withAnimation(spring) { toast = false } }
        }
    }

    private var spring: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.78) }

    private func islandSize(_ s: IslandState) -> CGSize {
        switch s {
        case .tucked: return CGSize(width: max(notchWidth + 28, 120), height: barH + 4)
        case .ears: return CGSize(width: max(notchWidth, 60) + 190, height: barH)
        case .toast: return CGSize(width: max(notchWidth + 200, 400), height: barH + 64)
        case .open: return CGSize(width: max(notchWidth + 220, 440), height: barH + 150 + (canExtend(model.state.phase) ? 44 : 0))
        }
    }

    @ViewBuilder
    private func content(_ s: IslandState, phase: Phase, remaining: TimeInterval, lastMinute: Bool) -> some View {
        let tint = islandTint(phase)
        switch s {
        case .tucked:
            VStack { Spacer(); Capsule().fill(tint).frame(width: 36, height: 3).padding(.bottom, 3) }
                .transition(.opacity)
        case .ears:
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: icon(phase)).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                        .symbolEffect(.pulse, options: .repeating, isActive: lastMinute)
                }
                .frame(width: 95)
                Spacer(minLength: max(notchWidth, 60))
                Text(AR.clock(remaining)).font(MojFont.display(14, .semibold)).monospacedDigit()
                    .foregroundStyle(lastMinute ? Color.orange : .white)
                    .contentTransition(.numericText(countsDown: true))
                    .frame(width: 95)
            }
            .frame(height: barH)
            .transition(.opacity)
        case .toast:
            VStack(spacing: 0) {
                Color.clear.frame(height: barH)
                HStack(spacing: 12) {
                    Image(systemName: "bell.badge.fill").font(.system(size: 20)).foregroundStyle(.orange)
                        .symbolEffect(.bounce, options: .repeat(2), value: s == .toast)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("باقي دقيقة").font(MojFont.display(17, .bold)).foregroundStyle(.white)
                        Text(model.core?.canExtendBreak == true ? "قرّب الماوس لو تبي تزيد من رصيدك" : "احفظ شغلك، بعدها نرجع للمذاكرة")
                            .font(MojFont.text(13)).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Text(AR.clock(remaining)).font(MojFont.display(22, .bold)).monospacedDigit().foregroundStyle(.orange)
                        .contentTransition(.numericText(countsDown: true))
                }
                .padding(.horizontal, 22).frame(height: 64)
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        case .open:
            VStack(spacing: 0) {
                Color.clear.frame(height: barH)
                HStack(spacing: 16) {
                    ring(phase: phase, remaining: remaining, tint: tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(phase)).font(MojFont.text(13)).foregroundStyle(.white.opacity(0.65))
                        Text(AR.clock(remaining)).font(MojFont.display(34, .bold)).monospacedDigit()
                            .foregroundStyle(lastMinute ? Color.orange : .white)
                            .contentTransition(.numericText(countsDown: true))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22).padding(.top, 10)
                HStack(spacing: 8) {
                    switch phase {
                    case .meal:
                        islandButton("خلّصت أكلي", "fork.knife", prominent: true) { model.endAwayEarly() }
                        if model.core?.canUndoMeal == true {
                            islandButton("انضغط بالغلط", "arrow.uturn.backward") { model.undoMeal() }
                        }
                    case .paused:
                        islandButton("رجّع القفل", "lock.fill", prominent: true) {
                            model.showGuardian = true
                            model.onWindowModeChange?()
                        }
                    default:
                        islandButton("رجعني", "arrow.uturn.backward", prominent: true) { model.endAwayEarly() }
                        if model.core?.canPostponeBreak == true {
                            islandButton("أجّل للرصيد", "tray.and.arrow.down") { model.postponeBreak() }
                        }
                    }
                    Spacer(minLength: 0)
                    islandButton("إخفاء", "chevron.up") {
                        withAnimation(spring) { hidden = true; hovering = false; intro = false }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 14)
                if canExtend(phase) { extendRow.padding(.horizontal, 18).padding(.top, 10) }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
        }
    }

    private func canExtend(_ p: Phase) -> Bool {
        (p == .shortBreak || p == .longBreak) && model.core?.canExtendBreak == true
    }

    /// «زيد من رصيدك»: يمدد البريك الحالي من رصيد البريك، متى ما بغيت.
    private var extendRow: some View {
        let bank = Int(((model.core?.breakBank ?? 0) / 60).rounded(.down))
        let options = Array(Set([5, 10, 15, bank].filter { $0 >= 1 && $0 <= bank })).sorted()
        return HStack(spacing: 6) {
            Image(systemName: "plus.circle.fill").font(.system(size: 13)).foregroundStyle(islandTint(.shortBreak))
            Text("زيد من رصيدك (\(AR.n(bank)) د)").font(MojFont.text(13)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            ForEach(options, id: \.self) { m in
                Button { withAnimation(spring) { model.extendBreak(minutes: Double(m)) } } label: {
                    Text(m == bank && ![5, 10, 15].contains(m) ? "كله +\(AR.n(m))" : "+\(AR.n(m)) د")
                        .font(MojFont.text(13, .medium)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11).frame(height: 30)
                        .background(Capsule().fill(islandTint(.shortBreak).opacity(0.22)))
                        .overlay(Capsule().stroke(islandTint(.shortBreak).opacity(0.45), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.94))
                .help("يزيد البريك \(AR.minutesWord(m)) من رصيدك")
            }
        }
        .frame(height: 34)
        .transition(.opacity)
    }

    private func ring(phase: Phase, remaining: TimeInterval, tint: Color) -> some View {
        let total = max(1, (model.state.awayEndsAt ?? .now).timeIntervalSince(model.state.awayStartedAt ?? .now))
        let frac = phase == .paused ? 1 : min(1, max(0, remaining / total))
        return ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 5)
            Circle().trim(from: 0, to: frac).stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: frac)
            Image(systemName: icon(phase)).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: 54, height: 54)
    }

    private func islandButton(_ title: String, _ symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(MojFont.text(13.5, .medium))
                .foregroundStyle(prominent ? Color.black : .white)
                .padding(.horizontal, 14).frame(height: 34)
                .background(Capsule().fill(prominent ? Color.white : Color.white.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.95))
    }

    /// ألوان فاتحة تبان على الأسود.
    private func islandTint(_ p: Phase) -> Color {
        switch p {
        case .meal: return Moj.fixed(0xF5B971)
        case .paused: return Moj.fixed(0x9CC3F5)
        default: return Moj.fixed(0x7DD3C7)
        }
    }

    private func icon(_ p: Phase) -> String {
        switch p {
        case .meal: return "fork.knife"
        case .paused: return "pause.fill"
        case .longBreak: return "sofa.fill"
        default: return "cup.and.saucer.fill"
        }
    }

    private func label(_ p: Phase) -> String {
        let tz = model.state.period?.timeZone ?? .current
        switch p {
        case .shortBreak: return model.state.bankBreak == true ? "بريك من الرصيد" : "بريك"
        case .longBreak: return "بريك طويل"
        case .meal: return "وقت الأكل"
        case .paused:
            if let end = model.state.awayEndsAt { return "متوقف مؤقتاً، يرجع القفل \(AR.time(end, tz: tz))" }
            return "متوقف مؤقتاً"
        default: return ""
        }
    }
}

/// شكل النوتش: فوق مستقيم ملزوق بحافة الشاشة، وتحت زوايا دائرية.
struct NotchShape: SwiftUI.Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }
    func path(in r: CGRect) -> Path {
        let rad = min(radius, r.height / 2, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: r.maxX - rad, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - rad), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - الحضور

/// «لسه تذاكر؟»: يطلع بعد 10 دقائق بدون أي استجابة، والعداد واقف لين يجاوب.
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

/// «جا وقت البريك»: تاخذه الحين، ولا تحطه في رصيدك وتكمل؟ لو ما جاوب يبدأ لحاله بعد دقيقتين.
struct BreakOfferPrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let core = model.core
        let long = core?.nextBreakIsLong == true
        let mins = Int(long ? model.settings.longBreakMinutes : model.settings.shortBreakMinutes)
        let bank = Int(((core?.breakBank ?? 0) / 60).rounded(.down))
        let maxBank = Int(StateEngine.maxBankSeconds / 60)
        let room = max(0, maxBank - bank)
        VStack(spacing: 18) {
            Image(systemName: long ? "sofa.fill" : "cup.and.saucer.fill").font(.system(size: 28)).foregroundStyle(Moj.tealText)
                .frame(width: 64, height: 64).background(Circle().fill(Moj.mint))
                .scaleEffect(appeared ? 1 : 0.6)
                .symbolEffect(.bounce, value: appeared)
            VStack(spacing: 6) {
                Text(long ? "جا وقت البريك الطويل" : "جا وقت البريك").mojDisplay(30, .bold)
                Text("\(AR.minutesWord(mins)) لك. تبيها الحين، ولا تحطها في رصيدك وتكمل مذاكرة؟")
                    .mojText(16, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button { model.answerBreakOffer(takeNow: true) } label: {
                    Label("خذه الحين", systemImage: "cup.and.saucer.fill")
                }
                .buttonStyle(.moj(.teal, expand: true))
                .keyboardShortcut(.defaultAction)
                Button { model.answerBreakOffer(takeNow: false) } label: {
                    Label("حطه في الرصيد", systemImage: "tray.and.arrow.down.fill")
                }
                .buttonStyle(.moj(.outline, expand: true))
            }
            HStack(spacing: 6) {
                Label("رصيدك \(AR.minutesWord(bank))", systemImage: "clock.arrow.circlepath")
                if mins > room {
                    Text("· يتسع لـ\(AR.minutesWord(room)) بس")
                }
            }
            .mojText(13.5, .medium, Moj.tealText)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Moj.mint.opacity(0.6)))
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let left = model.core?.breakOfferRemaining ?? StateEngine.breakOfferSeconds
                VStack(spacing: 8) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.line)
                            Capsule().fill(Moj.tealText.opacity(0.7))
                                .frame(width: geo.size.width * CGFloat(left / StateEngine.breakOfferSeconds))
                                .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
                        }
                    }
                    .frame(height: 4)
                    Text("لو ما اخترت، البريك يبدأ لحاله بعد \(AR.clock(left))")
                        .mojText(13, .regular, Moj.muted).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                }
            }
            Text("العداد واقف لين تختار، والرصيد تاخذه متى ما بغيت من قائمة البريك.").mojText(12.5, .regular, Moj.muted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(width: 480)
        .mojCard()
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.7)) { appeared = true }
        }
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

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
        case .paused: return "متوقف مؤقتاً"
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

                Text(AwayStyle.title(phase, settings: model.settings))
                    .font(MojFont.display(52, .bold))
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
                WaveLayer(color: Moj.teal.opacity(0.6), amplitude: 14, baseline: 0.5, period: 5, wavelength: 420)
                    .frame(height: 80).offset(y: -50)
                Moj.tealButton.padding(.top, 10)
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(label(phase, lastMinute: lastMinute)).font(MojFont.text(13, .medium)).foregroundStyle(.white.opacity(0.9))
                    if phase == .paused, let end = model.state.awayEndsAt {
                        Text("يرجع القفل \(AR.time(end, tz: tz))").font(MojFont.display(lastMinute ? 22 : 18, .bold)).foregroundStyle(.white)
                    } else {
                        Text(AR.clock(remaining)).font(MojFont.display(lastMinute ? 28 : 20, .bold)).monospacedDigit().foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 4)
                switch phase {
                case .meal:
                    Button("خلّصت أكلي") { model.endAwayEarly() }.buttonStyle(.moj(.onDark, size: 14, height: 38))
                case .paused:
                    Button("رجّع القفل") {
                        model.showGuardian = true
                        model.onWindowModeChange?()
                    }.buttonStyle(.moj(.onDark, size: 14, height: 38))
                default:
                    Button("رجعني للمذاكرة") { model.endAwayEarly() }.buttonStyle(.moj(.onDark, size: 14, height: 38))
                }
            }
            .padding(.horizontal, 20)
            .frame(height: lastMinute ? 76 : 52)
            .background(Capsule().fill(AwayStyle.color(phase)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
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

    private func label(_ p: Phase, lastMinute: Bool) -> String {
        if lastMinute { return "باقي دقيقة. احفظ شغلك" }
        switch p {
        case .shortBreak: return "بريك"
        case .longBreak: return "بريك طويل"
        case .meal: return "وقت الأكل"
        case .paused: return "متوقف مؤقتاً"
        default: return ""
        }
    }
}

import SwiftUI

private func hoursWord(_ h: Int) -> String {
    switch h {
    case 1: return "ساعة"
    case 2: return "ساعتين"
    case 3...10: return AR.n(h) + " ساعات"
    default: return AR.n(h) + " ساعة"
    }
}

/// «يومين و4 ساعات»، «3 ساعات و20 دقيقة»، «12 دقيقة»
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
                    ZStack {
                        Circle().fill(Moj.tealButton)
                        DrawnCheck(color: .white, lineWidth: 6, delay: 0.4).frame(width: 44, height: 44)
                    }
                    .frame(width: 88, height: 88)
                    .reveal()
                    Text(reason(model.state.finishReason)).mojText(15, .regular, Moj.tealText).reveal(0.05)
                    Text("انتهت الفترة، والجهاز مفتوح").mojDisplay(40, .semibold).multilineTextAlignment(.center).reveal(0.1)
                    if let s = summary {
                        HStack(spacing: 12) {
                            tile("وقت المذاكرة", hoursWord(max(0, Int((s.studySeconds / 3600).rounded()))), icon: "clock", tint: SubjectStyle.math).reveal(0.16)
                            tile("الدروس", "\(AR.n(s.lessonsCompleted)) من \(AR.n(s.lessonsTotal))", icon: "book", tint: SubjectStyle.biology).reveal(0.21)
                            tile("متوسط الدرجات", s.averageScore.map(AR.percent) ?? "—", icon: "checkmark.seal", tint: SubjectStyle.chemistry).reveal(0.26)
                            tile("أطول يوم", longest(s.longestDaySeconds), icon: "sun.max", tint: SubjectStyle.physics).reveal(0.31)
                        }
                        .padding(.top, 8)
                    }
                    HStack(spacing: 10) {
                        Button { withAnimation(Motion.out(0.4)) { showStats.toggle() } } label: {
                            Text(showStats ? "إخفاء الإحصائيات" : "الإحصائيات").font(MojFont.text(15.5)).foregroundStyle(Moj.ink)
                                .padding(.horizontal, 22).frame(height: 50)
                                .mojCard(radius: 999)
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
        return r == r.rounded() ? hoursWord(Int(r)) : AR.digits(String(format: "%.1f", r)) + " ساعة"
    }

    private func tile(_ title: String, _ value: String, icon: String, tint: MojTint) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(tint.text)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.soft))
            Text(title).mojText(13, .regular, Moj.muted)
            Text(value).font(MojFont.display(26, .semibold)).foregroundStyle(tint.text).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(width: 156)
        .mojCard(radius: 20)
        .hoverLift()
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
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 28)).foregroundStyle(Moj.danger)
                    }
                    .frame(width: 72, height: 72)
                    Text("صار خطأ، والقفل باقي").mojDisplay(36, .semibold).multilineTextAlignment(.center)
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

/// وضع الليل: بعد 5 دقائق بدون نشاط، الشاشة تخفت للساعة بس.
struct NightView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            Color(nsColor: NSColor(hex: 0x071214)).ignoresSafeArea()
            VStack(spacing: 18) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AR.time(ctx.date)).font(MojFont.display(110, .bold)).foregroundStyle(Color(nsColor: NSColor(hex: 0xB9CCCA))).monospacedDigit()
                }
                Text("الشاشة خفتت لأن ما فيه نشاط 5 دقائق، حرّك الماوس عشان ترجع").mojText(15, .regular, Color(nsColor: NSColor(hex: 0x9FB3B1)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.userActivity() }
    }
}

/// دور كل شاشة إضافية: ساعة بس، أو الكتاب، أو الشرح (موقع الشرح وChatGPT). ينحفظ لكل شاشة ويبقى ثابت.
enum ScreenRole: String, CaseIterable {
    case clock, book, web
    var title: String {
        switch self { case .clock: return "ساعة"; case .book: return "الكتاب"; case .web: return "الشرح" }
    }
    var symbol: String {
        switch self { case .clock: return "clock"; case .book: return "book.pages"; case .web: return "play.rectangle" }
    }
    static func key(_ screenID: String) -> String { "screenRole.\(screenID)" }
    static func load(_ screenID: String) -> ScreenRole {
        UserDefaults.standard.string(forKey: key(screenID)).flatMap(ScreenRole.init(rawValue:)) ?? .clock
    }
    static func save(_ r: ScreenRole, _ screenID: String) { UserDefaults.standard.set(r.rawValue, forKey: key(screenID)) }
}

/// الشاشات الثانية وقت القفل: كل شاشة تختار دورها (كتاب أو شرح أو ساعة) ويبقى محفوظ لها.
struct SecondaryDisplayView: View {
    @Environment(AppModel.self) private var model
    var screenID: String = "0"
    @State private var role: ScreenRole = .clock
    @State private var pdf = PDFController()
    @State private var gate: WebGate?
    @State private var loadedKey: String?
    @State private var pickerHover = false

    var body: some View {
        let ref = model.displayLesson
        ZStack(alignment: .top) {
            AmbientBackground()
            Group {
                switch role {
                case .clock: clock.transition(.opacity)
                case .book: book(ref).transition(.opacity.combined(with: .scale(scale: 0.98)))
                case .web: web(ref).transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .padding(.top, role == .clock ? 0 : 64)
            .padding([.horizontal, .bottom], role == .clock ? 0 : 18)
            picker.padding(.top, 14)
        }
        .animation(Motion.out(0.45), value: role)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.mojAmbient, false)
        .onAppear {
            role = ScreenRole.load(screenID)
            load(ref)
        }
        .onChange(of: ref?.key) { _, _ in load(model.displayLesson) }
    }

    private var clock: some View {
        VStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(AR.time(ctx.date)).font(MojFont.display(120, .bold)).monospacedDigit()
            }
            Text("البريك بعد \(AR.clock(model.core?.breakRemaining ?? 0))").mojText(22, .medium, Moj.inkSecondary)
            Text("اختر من فوق: هذي الشاشة تصير للكتاب أو للشرح").mojText(14, .regular, Moj.muted).padding(.top, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var picker: some View {
        HStack(spacing: 4) {
            ForEach(ScreenRole.allCases, id: \.self) { r in
                Button {
                    withAnimation(Motion.spring) { role = r }
                    ScreenRole.save(r, screenID)
                } label: {
                    Label(r.title, systemImage: r.symbol).font(MojFont.text(13.5, role == r ? .semibold : .regular))
                        .foregroundStyle(role == r ? Moj.onPrimary : Moj.inkSecondary)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background {
                            if role == r { Capsule().fill(Moj.primary).matchedGeometryEffect(id: "pill", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.96))
            }
            if let ref = model.displayLesson, role != .clock {
                Divider().frame(height: 20).padding(.horizontal, 6)
                Text(ref.lesson.title).mojText(13, .regular, Moj.muted).lineLimit(1).padding(.trailing, 10)
            }
        }
        .padding(4)
        .background(Capsule().fill(Moj.surface).shadow(color: .black.opacity(0.08), radius: 10, y: 3))
        .opacity(role == .clock || pickerHover ? 1 : 0.55)
        .onHover { h in withAnimation(Motion.out(0.25)) { pickerHover = h } }
    }

    @Namespace private var ns

    @ViewBuilder
    private func book(_ ref: LessonRef?) -> some View {
        if ref != nil, pdf.lesson != nil {
            PDFLessonView(controller: pdf, startIndex: pdf.index)
                .id(loadedKey)
                .background(Moj.surface)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .mojCard()
        } else {
            empty("افتح درس في الشاشة الرئيسية ويطلع كتابه هنا")
        }
    }

    @ViewBuilder
    private func web(_ ref: LessonRef?) -> some View {
        let url = ref.flatMap { ($0.lesson.explanationURL ?? $0.subject.explanationsURL).flatMap(URL.init(string:)) }
        if let gate {
            let scope = "screen.\(screenID)"
            let pool = WebPool.shared
            let chat = pool.showsChat(scope)
            VStack(spacing: 0) {
                if !gate.pageFullscreen {
                HStack(spacing: 6) {
                    navButton("arrow.right") { gate.webView?.goBack() }.disabled(!gate.canGoBack)
                    navButton("arrow.left") { gate.webView?.goForward() }.disabled(!gate.canGoForward)
                    navButton("arrow.clockwise") { gate.webView?.reload() }
                    if let url {
                        Button("صفحة الدرس") { pool.open(url, scope: scope, chat: false) }.buttonStyle(.moj(.soft, size: 13.5, height: 34))
                    }
                    Button(chat ? "رجوع للشرح" : "ChatGPT") { pool.setChat(!chat, scope: scope) }
                        .buttonStyle(.moj(.soft, size: 13.5, height: 34))
                    Spacer()
                    Text(gate.currentHost).mojText(13, .regular, Moj.muted).environment(\.layoutDirection, .leftToRight)
                }
                .padding(10)
                .background(Moj.surfaceSoft)
                }
                // نفس المتصفح يبقى: تغيير الدرس ما يرجعك للصفحة الأم.
                WebGateView(gate: gate, scope: scope, chat: chat, startURL: url ?? WebPool.chatURL)
            }
            .background(Moj.surface)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .mojCard()
        } else {
            empty("ما فيه مواقع شرح مسموحة")
        }
    }

    private func navButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Moj.inkSecondary)
                .frame(width: 34, height: 34).background(Circle().fill(Moj.surface)).contentShape(Circle())
        }
        .buttonStyle(PressScale(scale: 0.92))
    }

    private func empty(_ text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: role.symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Moj.faint)
            Text(text).mojText(16, .regular, Moj.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load(_ ref: LessonRef?) {
        guard let ref, ref.key != loadedKey else { return }
        let doc = model.content?.lessonDocument(ref)
        pdf.lesson = doc
        pdf.index = min(model.progress(ref.key).lastPage, max(0, (doc?.document.pageCount ?? 1) - 1))
        pdf.onActivity = { [weak model] in model?.userActivity() }
        pdf.onPage = { [weak model] _ in model?.userActivity() }
        if gate == nil, let catalog = model.catalog {
            let g = WebGate(navigationDomains: catalog.navigationDomains, resourceDomains: catalog.resourceDomains, openSiteDomains: catalog.openSiteDomains)
            g.onVideoActivity = { [weak model] in model?.videoActivity() }
            gate = g
        }
        loadedKey = ref.key
    }
}

// MARK: - اليوم

/// شاشة «اليوم»: كمّل من حيث وقفت، الدرس التالي، الهدف اليومي، السلسلة، والخطة المقترحة.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var editingGoal = false
    @State private var goalKind: DailyGoalKind = .lessons
    @State private var goalTarget = 2
    @State private var practiceSubjects: Set<String> = []
    @State private var practiceCount = 10

    var body: some View {
        let plan = model.core?.dailyPlan()
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header.reveal()
                if let c = model.state.carryOver, !c.seen { carryOverCard(c).transition(.move(edge: .top).combined(with: .opacity)) }
                HStack(alignment: .top, spacing: 14) {
                    resumeCard.frame(maxWidth: .infinity).reveal(0.05)
                    nextCard.frame(maxWidth: .infinity).reveal(0.08)
                }
                HStack(alignment: .top, spacing: 14) {
                    goalCard.frame(width: 350).reveal(0.11)
                    planCard(plan).frame(maxWidth: .infinity).reveal(0.14)
                }
                practiceCard.reveal(0.17)
            }
            .padding(4)
        }
        .scrollIndicators(.never)
    }

    /// تنبيه: دروس أمس اللي ما خلصت انقسمت على الأيام الجاية.
    private func carryOverCard(_ c: CarryOver) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "calendar.badge.clock").font(.system(size: 20)).foregroundStyle(Moj.sandText)
                .frame(width: 44, height: 44).background(Circle().fill(Moj.surface))
            VStack(alignment: .leading, spacing: 2) {
                Text("أمس باقي عليك \(AR.lessonsWord(c.missed))").mojText(15.5, .semibold, Moj.sandText)
                Text("قسمناها على الأيام الجاية، صار المطلوب \(AR.lessonsWord(c.newPerDay)) باليوم. خطة اليوم تحت محدّثة.")
                    .mojText(14, .regular, Moj.sandText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("تمام") { withAnimation(Motion.out(0.4)) { model.markCarryOverSeen() } }
                .buttonStyle(.moj(.sand, size: 14, height: 40))
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.sand))
    }

    private func cardTitle(_ t: String, icon: String) -> some View {
        Label(t, systemImage: icon).mojDisplay(18, .semibold)
    }

    // MARK: الرأس

    private var header: some View {
        let streak = model.streak
        let tz = model.state.period?.timeZone ?? .current
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AR.date(model.now, tz: tz)).mojDisplay(30, .semibold)
                Text("باقي \(AR.daysWord(model.daysLeft)) على موعد النهاية").mojText(14, .regular, Moj.muted)
            }
            Spacer()
            if model.settings.prayerLockEnabled, let next = PrayerTimes.next(after: model.now) {
                infoChip("moon.stars", "\(next.prayer.arabic) \(AR.time(next.at, tz: PrayerTimes.riyadhZone))",
                         "يقفل للصلاة بعد الأذان بـ\(AR.n(Int(model.settings.prayerDelayMinutes))) دقايق")
            }
            if let bank = model.core?.breakBank, bank >= 60 {
                infoChip("cup.and.saucer", "رصيد البريك \(AR.n(Int(bank / 60))) د", "تاخذه من زر البريك فوق متى ما بغيت")
            }
            HStack(spacing: 8) {
                Image(systemName: "flame").font(.system(size: 15)).foregroundStyle(Moj.warning.text)
                VStack(alignment: .leading, spacing: -2) {
                    Text("سلسلة المذاكرة").mojText(13, .regular, Moj.muted)
                    Text(streak == 0 ? "ابدأها اليوم" : AR.daysWord(streak) + " ورا بعض").mojDisplay(18, .semibold, Moj.warning.text)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(Moj.warning.soft))
            .help("اليوم ينحسب في السلسلة لو ذاكرت نص ساعة على الأقل")
            if model.dueCount > 0 {
                Button { model.beginReview(all: false) } label: {
                    Label("راجع \(AR.n(model.dueCount)) من أخطائي", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.moj(.outline, size: 14, height: 44))
            }
        }
    }

    private func infoChip(_ symbol: String, _ text: String, _ help: String) -> some View {
        Label(text, systemImage: symbol)
            .font(MojFont.text(13.5, .medium)).foregroundStyle(Moj.inkSecondary)
            .padding(.horizontal, 14).frame(height: 44)
            .background(Capsule().fill(Moj.surface))
            .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
            .help(help)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    // MARK: كمّل من حيث وقفت

    private var resumeCard: some View {
        let key = model.resumeLessonKey
        let ref = key.flatMap { model.catalog?.lesson(key: $0) }
        let tint = SubjectStyle.tint(ref?.subject.id)
        return VStack(alignment: .leading, spacing: 10) {
            cardTitle("كمّل من حيث وقفت", icon: "bookmark")
            if let ref, let key {
                HStack(spacing: 10) {
                    SubjectIcon(subjectId: ref.subject.id, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ref.lesson.title).mojText(16, .medium).lineLimit(1)
                        Text("\(ref.subject.name)، صفحة \(AR.n(model.progress(key).lastPage + 1)) من \(AR.n(ref.lesson.pageCount))")
                            .mojText(13, .regular, Moj.muted).lineLimit(1)
                    }
                }
                Button { model.resume() } label: { Label("كمّل", systemImage: "play.fill") }
                    .buttonStyle(.moj(.tint, size: 15, height: 44))
                    .environment(\.mojTint, tint)
                    .keyboardShortcut(.defaultAction)
            } else {
                Text("أول ما تفتح درس، بتلقاه هنا عشان ترجع له بضغطة").mojText(14, .regular, Moj.muted)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .mojCard()
    }

    // MARK: الدرس التالي

    private var nextCard: some View {
        let key = model.suggestedKey
        let ref = key.flatMap { model.catalog?.lesson(key: $0) }
        let tint = SubjectStyle.tint(ref?.subject.id)
        return VStack(alignment: .leading, spacing: 10) {
            cardTitle("الدرس التالي", icon: "arrow.forward.circle")
            if let ref, let key {
                HStack(spacing: 10) {
                    SubjectIcon(subjectId: ref.subject.id, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ref.lesson.title).mojText(16, .medium).lineLimit(1)
                        Text("\(ref.subject.name)، \(ref.unit.title)").mojText(13, .regular, Moj.muted).lineLimit(1)
                    }
                }
                Button { model.mode = .pdf; model.open(lessonKey: key) } label: { Label("افتحه", systemImage: "book") }
                    .buttonStyle(.moj(.soft, size: 15, height: 44))
                    .environment(\.mojTint, tint)
            } else {
                Text("خلّصت كل الدروس المختارة").mojText(14, .regular, Moj.muted)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .mojCard()
    }

    // MARK: الهدف اليومي

    private var goalCard: some View {
        let g = model.dailyGoal
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                cardTitle("هدفك اليوم", icon: "target")
                Spacer()
                if g != nil && !editingGoal {
                    Button("تعديل") { startEdit() }.buttonStyle(.moj(.ghost, size: 13.5, height: 34))
                }
            }
            if editingGoal || g == nil {
                goalEditor
            } else if let g {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Moj.track, lineWidth: 10)
                        Circle().trim(from: 0, to: g.fraction)
                            .stroke(g.achieved ? Moj.tealButton : Moj.teal, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(Motion.slowSpring, value: g.fraction)
                        if g.achieved {
                            Image(systemName: "checkmark").font(.system(size: 22, weight: .semibold)).foregroundStyle(Moj.tealButton)
                        } else {
                            Text(AR.percent(g.fraction * 100)).mojDisplay(18, .semibold)
                        }
                    }
                    .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(goalLine(g)).mojText(16, .medium)
                        Text(g.achieved ? "حققته، كل الاحترام" : remainingLine(g)).mojText(13.5, .regular, g.achieved ? Moj.tealText : Moj.muted)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .mojCard()
    }

    private var goalEditor: some View {
        let range = DailyGoal.range(goalKind)
        let step = goalKind == .lessons ? 1 : 15
        return VStack(alignment: .leading, spacing: 12) {
            Segmented(options: [(DailyGoalKind.lessons, "دروس"), (.minutes, "دقائق")],
                      selection: Binding(get: { goalKind }, set: { k in
                          goalKind = k
                          goalTarget = k == .lessons ? 2 : 120
                      }))
            HStack(spacing: 12) {
                IconButton(icon: "minus", label: "أقل", size: 36) { goalTarget = max(range.lowerBound, goalTarget - step) }
                Text(goalKind == .lessons ? AR.lessonsWord(goalTarget) : AR.duration(Double(goalTarget) * 60))
                    .mojDisplay(22, .semibold).monospacedDigit().frame(minWidth: 110)
                    .contentTransition(.numericText())
                IconButton(icon: "plus", label: "أكثر", size: 36) { goalTarget = min(range.upperBound, goalTarget + step) }
            }
            HStack(spacing: 8) {
                Button("احفظ الهدف") {
                    model.setDailyGoal(DailyGoal(kind: goalKind, target: goalTarget))
                    editingGoal = false
                }
                .buttonStyle(.moj(.teal, size: 14.5, height: 42))
                if model.dailyGoal != nil {
                    Button("بدون هدف") { model.setDailyGoal(nil); editingGoal = false }.buttonStyle(.moj(.outline, size: 14.5, height: 42))
                    Button("إلغاء") { editingGoal = false }.buttonStyle(.moj(.ghost, size: 14.5, height: 42))
                }
            }
        }
    }

    private func startEdit() {
        if let g = model.state.dailyGoal { goalKind = g.kind; goalTarget = g.target }
        editingGoal = true
    }

    private func goalLine(_ g: DailyGoalProgress) -> String {
        switch g.goal.kind {
        case .lessons: return "\(AR.n(min(g.done, g.goal.target))) من \(AR.lessonsWord(g.goal.target))"
        case .minutes: return "\(AR.duration(Double(g.done) * 60)) من \(AR.duration(Double(g.goal.target) * 60))"
        }
    }

    private func remainingLine(_ g: DailyGoalProgress) -> String {
        let left = max(0, g.goal.target - g.done)
        switch g.goal.kind {
        case .lessons: return "باقي " + AR.lessonsWord(left)
        case .minutes: return "باقي " + AR.duration(Double(left) * 60)
        }
    }

    // MARK: الاختبار العشوائي

    private var practiceCard: some View {
        let subjects = model.selectedSubjects.filter(\.hasTests)
        let chosen = practiceSubjects.isEmpty ? Set(subjects.map(\.id)) : practiceSubjects
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                cardTitle("اختبار عشوائي", icon: "shuffle")
                Spacer()
                Text("ما يأثر على تقدم الدروس، والغلط ينحفظ في «أخطائي»").mojText(13, .regular, Moj.muted)
            }
            HStack(spacing: 10) {
                ForEach(subjects) { s in
                    let on = chosen.contains(s.id)
                    let t = SubjectStyle.tint(s.id)
                    Button {
                        var next = chosen
                        if on { next.remove(s.id) } else { next.insert(s.id) }
                        if !next.isEmpty { practiceSubjects = next }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14))
                            Text(s.name).font(MojFont.text(14, on ? .medium : .regular))
                        }
                        .foregroundStyle(on ? t.text : Moj.inkSecondary)
                        .padding(.horizontal, 14).frame(height: 38)
                        .background(Capsule().fill(on ? t.soft : Moj.surface))
                        .overlay(Capsule().strokeBorder(on ? Color.clear : Moj.line, lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressScale(scale: 0.96))
                }
                Spacer()
                IconButton(icon: "minus", label: "أقل", size: 36) { practiceCount = max(StateEngine.practiceRange.lowerBound, practiceCount - 5) }
                Text("\(AR.n(practiceCount)) سؤال").mojDisplay(20, .semibold).monospacedDigit().frame(minWidth: 80)
                    .contentTransition(.numericText())
                IconButton(icon: "plus", label: "أكثر", size: 36) { practiceCount = min(StateEngine.practiceRange.upperBound, practiceCount + 5) }
                Button { model.beginPractice(subjects: Array(chosen), count: practiceCount) } label: {
                    Label("ابدأ", systemImage: "play.fill")
                }
                .buttonStyle(.moj(.teal, size: 15, height: 44))
                .disabled(subjects.isEmpty || model.state.phase != .studying)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    // MARK: الخطة المقترحة

    private func planSummary(_ plan: DailyPlan) -> String {
        if plan.remaining == 0 { return plan.reviewing ? "خلّصت كل الدروس، وهذي فترة المراجعة: ركّز على «أخطائي»" : "خلّصت كل الدروس" }
        if plan.reviewing { return "بدأت فترة المراجعة وباقي عليك \(AR.lessonsWord(plan.remaining))، خلّصها اليوم وبعدها راجع" }
        var s = "باقي \(AR.lessonsWord(plan.remaining)) في \(AR.daysWord(plan.daysLeft)) مذاكرة، يعني تقريباً \(AR.lessonsWord(plan.lessonsPerDay)) باليوم"
        if let r = model.state.prefs?.reviewFrom { s += "، والمراجعة تبدأ \(AR.date(r, style: "EEEE d MMMM"))" }
        return s
    }

    private func planCard(_ plan: DailyPlan?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                cardTitle("دروس اليوم حسب الخطة", icon: "list.bullet.rectangle")
                Spacer()
                if let plan, !plan.today.isEmpty {
                    Text("باقي \(AR.lessonsWord(plan.today.count))").mojText(13, .medium, Moj.tealText)
                        .padding(.horizontal, 10).padding(.vertical, 3).background(Capsule().fill(Moj.mint))
                }
            }
            if let plan {
                Text(planSummary(plan))
                    .mojText(14, .regular, Moj.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if plan.isOffDay && plan.remaining > 0 {
                    Label("اليوم يوم راحة في خطتك، أي درس تخلصه يخفف الأيام الجاية", systemImage: "leaf")
                        .mojText(14, .regular, Moj.tealText)
                } else if plan.today.isEmpty && plan.remaining > 0 {
                    Label("خلّصت نصيب اليوم (\(AR.lessonsWord(plan.doneToday)))، أي درس زيادة يخفف بكرة", systemImage: "checkmark.seal")
                        .mojText(14, .regular, Moj.tealText)
                }
                ForEach(Array(plan.today.enumerated()), id: \.element) { i, k in
                    if let ref = model.catalog?.lesson(key: k) {
                        Button { model.mode = .pdf; model.open(lessonKey: k) } label: {
                            HStack(spacing: 10) {
                                Text(AR.n(i + 1)).mojText(13, .medium, Moj.muted).frame(width: 18)
                                SubjectIcon(subjectId: ref.subject.id, size: 26)
                                Text(ref.lesson.title).mojText(14.5).lineLimit(1)
                                Spacer()
                                Text(ref.subject.name).mojText(13, .regular, SubjectStyle.tint(ref.subject.id).text)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale(scale: 0.98))
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .mojCard()
    }
}

// MARK: - المفضلة

struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0

    var body: some View {
        let all = model.state.favorites ?? []
        let questions: [String] = all.filter(FavoriteKey.isQuestion).reversed()
        let pages: [FavPage] = all.compactMap { k in FavoriteKey.splitPage(k).map { FavPage(id: k, lessonKey: $0.lesson, index: $0.index) } }.reversed()
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("علّم أي سؤال أو صفحة بالنجمة عشان ترجع لها هنا").mojText(14, .regular, Moj.muted)
                Spacer()
                Segmented(options: [(0, "الأسئلة (\(AR.n(questions.count)))"), (1, "الصفحات (\(AR.n(pages.count)))")], selection: $section)
                    .fixedSize()
            }
            .reveal()
            if (section == 0 ? questions.isEmpty : pages.isEmpty) {
                VStack(spacing: 10) {
                    Image(systemName: "star").font(.system(size: 34)).foregroundStyle(Moj.warning.solid)
                    Text(section == 0 ? "ما فيه أسئلة في المفضلة" : "ما فيه صفحات في المفضلة").mojDisplay(24, .semibold)
                    Text(section == 0 ? "النجمة موجودة في الاختبار، وفي «أخطائي»، وفي النتيجة" : "النجمة موجودة في شريط الصفحة تحت المنهج")
                        .mojText(15, .regular, Moj.muted)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mojCard()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
                        if section == 0 {
                            ForEach(questions, id: \.self) { k in FavoriteQuestionCard(key: k) }
                        } else {
                            ForEach(pages) { item in FavoritePageCard(key: item.id, lessonKey: item.lessonKey, index: item.index) }
                        }
                    }
                    .padding(2)
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: section) { _, _ in model.markTransition() }
    }
}

struct FavPage: Identifiable { let id: String; let lessonKey: String; let index: Int }

struct FavoriteQuestionCard: View {
    @Environment(AppModel.self) private var model
    let key: String

    var body: some View {
        let lk = LessonKey.split(questionKey: key).lesson
        let ref = model.catalog?.lesson(key: lk)
        let q = model.core?.question(forKey: key)
        let tint = SubjectStyle.tint(ref?.subject.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Chip(text: ref?.subject.name ?? "", tint: tint)
                Text(ref?.lesson.title ?? "").mojText(13, .regular, Moj.muted).lineLimit(1)
                Spacer()
                FavoriteStar(key: key, compact: true)
            }
            Text(q?.text ?? "سؤال محذوف").mojText(15.5).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            if let ch = q?.choices, !ch.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ch) { c in Label(c.text, systemImage: "circle").mojText(14, .regular, Moj.inkSecondary) }
                }
            }
            HStack {
                Spacer()
                Button {
                    if let p = q?.page, let i = model.pageIndex(lessonKey: lk, printed: p) { model.open(lessonKey: lk, page: i) }
                    else { model.mode = .pdf; model.open(lessonKey: lk) }
                } label: {
                    Label("افتح الدرس", systemImage: "book").mojText(13.5, .regular, tint.text)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(tint.soft)).contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.96))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mojCard()
    }
}

struct FavoritePageCard: View {
    @Environment(AppModel.self) private var model
    let key: String
    let lessonKey: String
    let index: Int

    var body: some View {
        let ref = model.catalog?.lesson(key: lessonKey)
        let tint = SubjectStyle.tint(ref?.subject.id)
        Button { model.open(lessonKey: lessonKey, page: index) } label: {
            HStack(spacing: 12) {
                SubjectIcon(subjectId: ref?.subject.id ?? "", size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref?.lesson.title ?? lessonKey).mojText(15.5, .medium).lineLimit(1)
                    Text("\(ref?.subject.name ?? "")، الصفحة \(AR.n(index + 1)) في الدرس\(printed.map { "، ص \($0)" } ?? "")")
                        .mojText(13, .regular, Moj.muted).lineLimit(1)
                }
                Spacer()
                FavoriteStar(key: key, compact: true)
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(tint.text)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
        .mojCard()
    }

    private var printed: String? {
        guard let ref = model.catalog?.lesson(key: lessonKey) else { return nil }
        var i = 0
        for r in ref.lesson.ranges {
            let offset = ref.subject.file(id: r.file)?.pageOffset ?? 0
            for p in r.from...max(r.from, r.to) {
                if i == index { return AR.n(p - offset) }
                i += 1
            }
        }
        return nil
    }
}

// MARK: - البحث

struct SearchPanel: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        let hits = model.searchResults()
        let lessons = hits.filter { $0.kind == .lesson }
        let questions = hits.filter { $0.kind == .question }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(Moj.muted)
                TextField("ابحث في عناوين الدروس والأسئلة", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                    .font(MojFont.text(17))
                    .focused($focused)
                    .onSubmit { if let first = hits.first { model.openHit(first) } }
                    .modifier(NoWritingTools())
                Button { model.searchOpen = false } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Moj.muted)
                        .frame(width: 32, height: 32).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("إغلاق البحث")
            }
            .padding(.horizontal, 16).frame(height: 52)
            .background(Capsule().fill(Moj.surfaceSoft))
            .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
            if model.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("البحث يتجاهل التشكيل والهمزات، مثلاً «مساله» تلقى «مسألة»").mojText(13.5, .regular, Moj.muted).padding(.horizontal, 6)
            } else if hits.isEmpty {
                Text("ما لقيت شي").mojText(14, .regular, Moj.muted).padding(.horizontal, 6)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if !lessons.isEmpty { section("الدروس", lessons) }
                        if !questions.isEmpty { section("الأسئلة", questions) }
                    }
                }
                .scrollIndicators(.never)
                .frame(maxHeight: 460)
            }
        }
        .padding(18)
        .frame(width: 620)
        .mojCard(radius: 28)
        .onAppear { focused = true }
    }

    private func section(_ title: String, _ items: [SearchHit]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).mojText(13, .medium, Moj.muted).padding(.horizontal, 6).padding(.top, 4)
            ForEach(items) { h in row(h) }
        }
    }

    private func row(_ h: SearchHit) -> some View {
        let ref = model.catalog?.lesson(key: h.lessonKey)
        let tint = SubjectStyle.tint(ref?.subject.id)
        return Button { model.openHit(h) } label: {
            HStack(spacing: 10) {
                SubjectIcon(subjectId: ref?.subject.id ?? "", size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(h.title).mojText(14.5).lineLimit(2).multilineTextAlignment(.leading)
                    Text(h.kind == .lesson ? "\(ref?.subject.name ?? "")، \(ref?.unit.title ?? "")"
                                           : "\(ref?.subject.name ?? "")، \(ref?.lesson.title ?? "")" + (h.page.map { "، صفحة \(AR.n($0))" } ?? ""))
                        .mojText(13, .regular, tint.text).lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
    }
}

// MARK: - تقييم الدرس

struct LessonReportCard: View {
    @Environment(AppModel.self) private var model
    let lessonKey: String

    var body: some View {
        let ref = model.catalog?.lesson(key: lessonKey)
        let r = model.lessonReport(lessonKey)
        let tint = SubjectStyle.tint(ref?.subject.id)
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(tint.solid)
                DrawnCheck(color: .white, lineWidth: 5, delay: 0.2).frame(width: 30, height: 30)
            }
            .frame(width: 64, height: 64)
            Text("تقييم «\(ref?.lesson.title ?? "")»").mojDisplay(24, .semibold).multilineTextAlignment(.center)
            if let r {
                HStack(spacing: 12) {
                    StatTile(title: "وقتك في الدرس", value: AR.duration(r.seconds), note: nil, icon: "clock", tint: tint)
                    StatTile(title: "الصفحات المقروءة", value: "\(AR.n(r.pagesRead)) من \(AR.n(r.pageCount))", note: nil, icon: "doc.text", tint: tint)
                }
                Text(ratingText(r)).mojText(15, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("تمام") { withAnimation(Motion.out(0.4)) { model.lessonReportShown = nil } }
                .buttonStyle(.moj(.primary, expand: true))
                .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 480)
        .mojCard()
    }

    private func ratingText(_ r: LessonReport) -> String {
        switch r.rating {
        case .thorough: return "قراءة متأنية: مريت على أغلب الصفحات وأخذت وقتك فيها"
        case .good: return "قراءة جيدة. لو رجعت للصفحات اللي ما انقرت، بتثبت أكثر"
        case .quick: return "قراءة سريعة: صفحات كثير ما أخذت وقتها. ارجع لها لو تحس فيه شي ما ثبت"
        case .notStarted: return "ما فيه وقت مسجّل في هذا الدرس للحين"
        }
    }
}

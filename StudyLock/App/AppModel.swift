import SwiftUI
import AppKit
import Observation
import IOKit.pwr_mgt
import CoreGraphics

/// حالة الاختبار الجاري في الواجهة (الإجابات قبل التسليم).
struct TestSession: Equatable {
    var paper: TestPaper
    var answers: [String: AnswerValue] = [:]
    var index = 0
    var flagged: Set<String> = []
    var confirmSubmit = false
    var confirmExit = false
    /// التصحيح الفوري: تضغط الإجابة ويطلع صح أو خطأ وينقلك تلقائي. آخر اختيار ينحفظ.
    var instant = UserDefaults.standard.bool(forKey: TestSession.instantKey)
    /// الأسئلة اللي انكشف صحها بالتصحيح الفوري.
    var checked: [String: CheckedAnswer] = [:]
    static let instantKey = "quizInstantMode"

    var current: PaperQuestion { paper.questions[index] }
    var allAnswered: Bool { paper.questions.allSatisfy { answers[$0.key] != nil } }
    var answeredCount: Int { paper.questions.filter { answers[$0.key] != nil }.count }
    var rightCount: Int { checked.values.filter(\.isCorrect).count }
    var wrongCount: Int { checked.values.filter { !$0.isCorrect }.count }
    /// أول سؤال فاضي بعد الحالي (ويلف للبداية).
    var nextUnanswered: Int? {
        let n = paper.questions.count
        return (1..<max(1, n)).map { (index + $0) % n }.first { answers[paper.questions[$0].key] == nil }
    }
}

enum AwayTransition: Equatable {
    case none
    /// حركة الفتح: العنوان ثم الماء ينحسر.
    case opening(Phase)
    /// رجوع القفل: الماء يطلع ويغطي الشاشة.
    case closing
}

/// الواجهة تاخذ كل شي من الحارس (هنا StateEngine داخل التطبيق في نسخة التطوير)، وما تقرر شي بنفسها.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable { case today, subject(String), progress, mistakes, favorites }
    enum StudyMode: Hashable { case pdf, web }

    // المصدر
    let content: ContentLoader?
    let core: GuardClient?
    let fakeClock: FakeClock?
    var loadError: String?

    // نسخة من حالة الحارس، تتحدث كل ثانية
    private(set) var state = CoreState()
    private(set) var now = Date()
    private(set) var tickCount = 0

    // التنقل
    var tab: Tab = .today
    var lessonBySubject: [String: String] = [:]
    var lastLessonKey: String?
    var mode: StudyMode = .pdf
    var reading = false
    /// الأدوات العائمة (الحاسبة والملاحظات والقوانين والموسيقى): تتحرك وتتصغر لأيقونة وتبقى فوق كل شي.
    var floats: [FloatTool: FloatState] = FloatTool.defaults
    var calcOpen: Bool {
        get { floats[.calculator]?.open ?? false }
        set { setTool(.calculator, open: newValue) }
    }
    var notesOpen: Bool {
        get { floats[.notes]?.open ?? false }
        set { setTool(.notes, open: newValue) }
    }
    var formulasOpen: Bool {
        get { floats[.formulas]?.open ?? false }
        set { setTool(.formulas, open: newValue) }
    }
    var musicOpen: Bool {
        get { floats[.music]?.open ?? false }
        set { setTool(.music, open: newValue) }
    }
    /// أدوات مخفية مؤقتاً (وقت لقطة الشاشة).
    var floatsHidden = false
    /// الملاحظات مكبّرة على قد الصفحة.
    var notesExpanded = false

    func setTool(_ t: FloatTool, open: Bool) {
        var st = floats[t] ?? FloatTool.defaults[t]!
        st.open = open
        if open { st.collapsed = false; st.z = (floats.values.map(\.z).max() ?? 0) + 1 }
        withAnimation(Motion.out(0.4)) { floats[t] = st }
        markTransition()
    }

    func toggleTool(_ t: FloatTool) { setTool(t, open: !(floats[t]?.open ?? false)) }

    func bringToFront(_ t: FloatTool) {
        let top = floats.values.map(\.z).max() ?? 0
        if (floats[t]?.z ?? 0) < top { floats[t]?.z = top + 1 }
    }

    /// اسم المكان الحالي، يطلع تحت لقطة الشاشة.
    var shotTitle: String {
        switch tab {
        case .today: return "اليوم"
        case .progress: return "تقدمي"
        case .mistakes: return "أخطائي"
        case .favorites: return "المفضلة"
        case .subject(let id):
            guard let s = catalog?.subjects.first(where: { $0.id == id }) else { return "درس" }
            if let k = currentLessonKey(subject: s), let l = catalog?.lesson(key: k)?.lesson { return l.title }
            return s.name
        }
    }

    /// وضع التركيز: الملف أو الموقع ياخذ الشاشة كلها، وزر واحد يطلعك.
    var focus: Bool {
        get { reading }
        set { withAnimation(Motion.out(0.5)) { reading = newValue }; markTransition() }
    }
    var test: TestSession?
    var result: TestResult?
    var showGuardian = false
    var guardianStartInEdit = false
    var editingProgress = false
    var pendingExempt: [String: Bool] = [:]
    var guardianToken: String?
    var guardianViaCode = false
    var mealConfirm = false
    var dueBannerHidden = false
    var showDevPanel = false
    var awayTransition: AwayTransition = .none
    var lastTransition = Date()
    var lastInputAt = Date()
    var reportingQuestion: String?
    /// المسافة فوق المحتوى: النوتش وقت القفل، أو شريط العنوان في النافذة العادية.
    var topInset: CGFloat = 0
    @ObservationIgnored private var displayAssertion: IOPMAssertionID = 0
    @ObservationIgnored private var presenceObservers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var promptSoundFor: Date?
    @ObservationIgnored private var offerSoundFor: Date?
    var flashcardsOpen = false
    /// سجل الاختبارات (يفتح من «تقدمي» و«أخطائي» وشاشة النتيجة).
    var historyOpen = false
    var progressSection = 0
    var searchOpen = false
    var searchQuery = ""
    /// طلب فتح صفحة معيّنة في الدرس (من البحث أو المفضلة أو «كمّل من حيث وقفت»).
    var pageJump: (lessonKey: String, index: Int)?
    /// فيديو الشرح في ملء الشاشة (يخفي شريط وضع التركيز).
    var webFullscreen = false
    /// رسالة هادئة تظهر فوق وتختفي.
    var toast: String?
    private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var searchIndexCache: SearchIndex?

    // الإعداد
    var setupStep = 0
    var setupSelected: Set<String> = []

    /// يتغير لما الشكل المطلوب للنوافذ يتغير (KioskController يراقبه).
    var onWindowModeChange: (() -> Void)?

    private var timer: Timer?
    private var lastActivityReport = Date.distantPast

    init() {
        var content: ContentLoader?
        var core: GuardClient?
        var fake: FakeClock?
        var err: String?
        do {
            let c = try ContentLoader()
            content = c
            #if DEV_ESCAPE
            // نسخة التطوير: منطق الحالات داخل التطبيق، مع ساعة مزيفة.
            let answers: AnswerPack
            do { answers = try DevPaths.loadAnswers() } catch {
                answers = [:]
                err = "ملف الإجابات ناقص: \(DevPaths.answersPack.path)"
            }
            let clock = FakeClock()
            fake = clock
            var devCatalog = c.catalog
            // تصوير الشاشات: قفل الصلاة يغطي كل اللقطات لو صادف وقت أذان.
            if SnapshotRunner.directory != nil { devCatalog.settings.prayerLockEnabled = false }
            let engine = StateEngine(catalog: devCatalog, answers: answers, clock: clock,
                                     store: FileStateStore(directory: DevPaths.stateDir),
                                     questions: { [weak c] key in c?.questions(lessonKey: key) ?? [] })
            core = GuardClient(local: engine)
            #else
            // نسخة الإصدار: الحارس هو المرجع، والإجابات عنده بس.
            core = GuardClient(remoteCatalog: c.catalog, questions: { [weak c] key in c?.questions(lessonKey: key) ?? [] })
            #endif
        } catch {
            err = "ملف المحتوى ناقص: \(error.localizedDescription)"
        }
        self.content = content
        self.core = core
        self.fakeClock = fake
        self.loadError = err
        if let core {
            if core.state.phase == .testing { core.abandonTest() }
            sync()
            if selectedSubjects.isEmpty == false { tab = .today }
            // بعد التحديث التلقائي (أو أي إعادة تشغيل): يرجع لنفس الدرس، والـPDF يفتح على آخر صفحة.
            if let k = core.state.currentLesson, core.state.period?.lessons.contains(k) == true {
                let sid = LessonKey.subjectId(k)
                if selectedSubjects.contains(where: { $0.id == sid }) {
                    lessonBySubject[sid] = k
                    tab = .subject(sid)
                }
            }
        }
        observeScreen()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // يمشي حتى وقت سحب أو قائمة مفتوحة، عشان الحارس يعرف إن التطبيق حي.
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    // MARK: - المزامنة

    private func sync() {
        guard let core else { return }
        state = core.state
        now = core.now
    }

    func tick() {
        guard let core else { return }
        let before = core.state.phase
        core.tick()
        let after = core.state.phase
        sync()
        tickCount += 1
        if before != after { phaseChanged(from: before, to: after) } else { onWindowModeChange?() }
        if after.isAway, let r = core.awayRemaining, r <= 60, !core.state.lastMinuteWarned, after != .paused {
            core.markLastMinuteWarned()
            Sounds.play(.lastMinute)
            sync()
        }
        checkDailyGoal()
        announceBankChanges()
        updatePresence()
        checkScreenState()
    }

    /// كل استدعاء يغيّر الحالة يمر من هنا عشان الواجهة تتحدث ويتعامل مع تغيّر الحالة.
    func perform(_ body: (GuardClient) throws -> Void) rethrows {
        guard let core else { return }
        let before = core.state.phase
        try body(core)
        sync()
        let after = core.state.phase
        if before != after { phaseChanged(from: before, to: after) }
    }

    private func phaseChanged(from: Phase, to: Phase) {
        markTransition()
        if from.isLocked && to.isAway {
            if to == .shortBreak || to == .longBreak { Sounds.play(.sessionEnd) }
            awayTransition = .opening(to)
            test = nil
            calcOpen = false
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(reduceMotion ? 0.35 : 1.95))
                if case .opening = self.awayTransition { self.awayTransition = .none }
                self.onWindowModeChange?()
            }
        } else if from.isAway && to.isLocked {
            Sounds.play(.backToStudy)
            showGuardian = false
            awayTransition = .closing
            onWindowModeChange?()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(reduceMotion ? 0.35 : 1.7))
                if self.awayTransition == .closing { self.awayTransition = .none }
            }
        } else {
            if to == .finished { test = nil; result = nil; showGuardian = false; searchIndexCache = nil; lessonReportShown = nil }
            onWindowModeChange?()
        }
    }

    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: - النشاط والحركة

    func markTransition() { lastTransition = Date() }

    /// الحركة المتكررة (الموج والفقاعات) توقف أثناء القراءة وحل الاختبار، ولما النافذة مو نشطة أو الطاقة منخفضة.
    var ambient: Bool {
        _ = tickCount
        return !reading && test == nil && NSApp.isActive && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    func userActivity() {
        lastInputAt = Date()
        guard Date().timeIntervalSince(lastActivityReport) > 2 else { return }
        lastActivityReport = Date()
        core?.reportActivity(.input)
    }

    func videoActivity() {
        lastInputAt = Date()
        core?.reportActivity(.video)
    }

    var isNight: Bool {
        _ = tickCount
        guard state.phase.isLocked, test == nil, state.idlePromptAt == nil, state.studyPaused != true else { return false }
        return Date().timeIntervalSince(lastInputAt) > settings.nightIdleMinutes * 60
    }

    // MARK: - الحضور والشاشة

    /// الشاشة تنطفي أو الجهاز ينقفل أو ينام: العداد يكمّل. ولما ترجع: يرجع يعتمد على الاستجابة.
    private func observeScreen() {
        let ws = NSWorkspace.shared.notificationCenter
        let dc = DistributedNotificationCenter.default()
        func add(_ c: NotificationCenter, _ name: Notification.Name, off: Bool) {
            let o = c.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screenChanged(off: off) }
            }
            presenceObservers.append((c, o))
        }
        add(ws, NSWorkspace.screensDidSleepNotification, off: true)
        add(ws, NSWorkspace.willSleepNotification, off: true)
        add(ws, NSWorkspace.sessionDidResignActiveNotification, off: true)
        add(ws, NSWorkspace.screensDidWakeNotification, off: false)
        add(ws, NSWorkspace.didWakeNotification, off: false)
        add(ws, NSWorkspace.sessionDidBecomeActiveNotification, off: false)
        add(dc, Notification.Name("com.apple.screenIsLocked"), off: true)
        add(dc, Notification.Name("com.apple.screenIsUnlocked"), off: false)
    }

    private func screenChanged(off: Bool) {
        guard let core, state.phase != .setup, state.phase != .finished else { return }
        // «صحى» الجهاز ما يعني إن الطالب رجع: ممكن يصحى لحاله والشاشة مقفلة أو مطفية.
        let reallyOff = off || Self.sessionLockedOrAsleep
        core.setScreenOff(reallyOff)
        if !reallyOff { lastInputAt = Date() }
        sync()
    }

    /// الجهاز مقفل (شاشة القفل)، أو الجلسة مو قدام، أو الشاشة نايمة.
    static var sessionLockedOrAsleep: Bool {
        if let d = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if (d["CGSSessionScreenIsLocked"] as? Bool) == true || (d["CGSSessionScreenIsLocked"] as? Int) == 1 { return true }
            if let on = d["kCGSSessionOnConsoleKey"] as? Bool, !on { return true }
        }
        return CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }

    @ObservationIgnored private var lastScreenCheck = Date.distantPast

    /// كل ثلاث ثواني نتأكد إن حالة الشاشة عند الحارس صحيحة، لو فاتنا إشعار.
    private func checkScreenState() {
        guard let core, state.phase != .setup, state.phase != .finished,
              Date().timeIntervalSince(lastScreenCheck) >= 3 else { return }
        lastScreenCheck = Date()
        let off = Self.sessionLockedOrAsleep
        if off && state.screenOffAt == nil {
            core.setScreenOff(true)
            sync()
        } else if !off && state.screenOffAt != nil && Date().timeIntervalSince(lastInputAt) < 5 {
            // رجع يستخدم الجهاز وفاتنا إشعار الصحيان.
            core.setScreenOff(false)
            sync()
        }
    }

    /// وقت القفل الشاشة ما تطفي لحالها (عشان سؤال «لسه تذاكر؟» يشتغل)، تطفي بس لما الطالب يطفيها أو يقفل الجهاز.
    private func updatePresence() {
        let want = state.phase.isLocked && kioskBypassed == false
        if want && displayAssertion == 0 {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn), "موج: وقت المذاكرة" as CFString, &id) == kIOReturnSuccess {
                displayAssertion = id
            }
        } else if !want && displayAssertion != 0 {
            IOPMAssertionRelease(displayAssertion)
            displayAssertion = 0
        }
        if let p = state.idlePromptAt, promptSoundFor != p {
            promptSoundFor = p
            Sounds.play(.lastMinute)
        }
        if let p = state.breakOfferAt, offerSoundFor != p, state.phase == .studying {
            offerSoundFor = p
            Sounds.play(.lastMinute)
        }
    }

    var isCountingPaused: Bool { _ = tickCount; return core?.isCountingPaused ?? false }

    func confirmPresence() {
        perform { $0.confirmPresence() }
        lastInputAt = Date()
    }

    func stopStudying() {
        do { try perform { try $0.stopStudying() } } catch { NSSound.beep() }
    }

    func resumeStudying() {
        perform { $0.resumeStudying() }
        lastInputAt = Date()
        Sounds.play(.backToStudy)
    }

    func markCarryOverSeen() { perform { $0.markCarryOverSeen() } }

    // MARK: - المحتوى

    var catalog: ContentCatalog? { content?.catalog }
    var settings: StudySettings { core?.settings ?? catalog?.settings ?? StudySettings() }

    var selectedSubjects: [Subject] {
        guard let catalog else { return [] }
        let keys = Set(state.period?.lessons ?? [])
        return catalog.subjects.filter { s in keys.contains { LessonKey.subjectId($0) == s.id } }
    }

    func lessons(of subject: Subject) -> [(Unit, [Lesson])] {
        let keys = Set(state.period?.lessons ?? [])
        return subject.units.compactMap { u in
            let ls = u.lessons.filter { keys.contains(LessonKey.make(subject.id, $0.id)) }
            return ls.isEmpty ? nil : (u, ls)
        }
    }

    func currentLessonKey(subject: Subject) -> String? {
        if let k = lessonBySubject[subject.id] { return k }
        if let k = core?.suggestedLesson(in: subject.id) { return k }
        return lessons(of: subject).first.flatMap { u in u.1.first.map { LessonKey.make(subject.id, $0.id) } }
    }

    /// الدرس اللي تعرضه الشاشات الثانية: درس المادة المفتوحة، أو آخر درس فتحته، أو المقترح.
    var displayLesson: LessonRef? {
        guard let catalog else { return nil }
        if case .subject(let sid) = tab, let s = catalog.subject(id: sid), let k = currentLessonKey(subject: s) {
            return catalog.lesson(key: k)
        }
        if let k = lastLessonKey ?? core?.suggestedLesson() { return catalog.lesson(key: k) }
        return nil
    }

    func progress(_ key: String) -> LessonProgress { state.progress[key] ?? LessonProgress() }

    func subjectFraction(_ s: Subject) -> Double {
        let keys = (state.period?.lessons ?? []).filter { LessonKey.subjectId($0) == s.id }
        guard !keys.isEmpty else { return 0 }
        return Double(keys.filter { progress($0).status.isComplete }.count) / Double(keys.count)
    }

    var overallFraction: Double {
        let keys = state.period?.lessons ?? []
        guard !keys.isEmpty else { return 0 }
        return Double(keys.filter { progress($0).status.isComplete }.count) / Double(keys.count)
    }

    var suggestedKey: String? { _ = tickCount; return core?.suggestedLesson() }

    var daysLeft: Int {
        guard let d = state.period?.deadline else { return 0 }
        return max(0, Int(ceil(d.timeIntervalSince(now) / 86400)))
    }

    var dueCount: Int { _ = tickCount; return core?.dueMistakes.count ?? 0 }

    func select(tab: Tab) {
        guard tab != self.tab else { return }
        withAnimation(Motion.tab) { self.tab = tab }
        markTransition()
        if case .subject = tab {} else { core?.reportPage(lessonKey: nil, index: nil) }
    }

    func open(lessonKey: String) {
        let sid = LessonKey.subjectId(lessonKey)
        closeFlyout()
        lessonBySubject[sid] = lessonKey
        lastLessonKey = lessonKey
        select(tab: .subject(sid))
        markTransition()
    }

    // MARK: - اليوم والهدف والمفضلة والبحث

    var dailyGoal: DailyGoalProgress? { _ = tickCount; return core?.dailyGoalProgress() }
    var streak: Int { _ = tickCount; return core?.studyStreak() ?? 0 }

    var settingsOpen = false

    // MARK: لوحة دروس المادة (تطلع جنب الشريط الجانبي)

    /// الشريط الجانبي مصغّر لشريط ضيق (أيقونات المواد والحالة والوقت). ينحفظ.
    var sidebarRail: Bool = UserDefaults.standard.bool(forKey: "sidebarRail") {
        didSet { UserDefaults.standard.set(sidebarRail, forKey: "sidebarRail") }
    }
    var flyoutSubject: String?
    /// انفتحت بضغطة (تبقى لين تختار درس أو تضغط برا)، مو بمرور الماوس.
    var flyoutPinned = false
    @ObservationIgnored private var flyoutHovered = false
    @ObservationIgnored private var rowHovered: String?
    @ObservationIgnored private var flyoutCloseTask: Task<Void, Never>?

    func hoverSubject(_ id: String, _ inside: Bool) {
        if inside {
            rowHovered = id
            flyoutCloseTask?.cancel()
            if flyoutSubject != id {
                flyoutPinned = false
                // مرور سريع ما يفتحها: ننتظر شوي.
                flyoutCloseTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    guard !Task.isCancelled, self.rowHovered == id else { return }
                    self.flyoutSubject = id
                }
            }
        } else {
            if rowHovered == id { rowHovered = nil }
            scheduleFlyoutClose()
        }
    }

    func hoverFlyout(_ inside: Bool) {
        flyoutHovered = inside
        if inside { flyoutCloseTask?.cancel() } else { scheduleFlyoutClose() }
    }

    private func scheduleFlyoutClose() {
        guard !flyoutPinned else { return }
        flyoutCloseTask?.cancel()
        flyoutCloseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, !self.flyoutHovered, self.rowHovered == nil, !self.flyoutPinned else { return }
            self.flyoutSubject = nil
        }
    }

    func closeFlyout() {
        flyoutCloseTask?.cancel()
        flyoutPinned = false
        flyoutSubject = nil
    }
    /// الإعدادات منفتحة من لوحة الشخص الثاني (البريك وأيام الراحة والمراجعة).
    var settingsGuardian = false

    func takeBankBreak(minutes: Double) {
        do { try perform { try $0.takeBankBreak(minutes: minutes) } } catch { NSSound.beep() }
    }

    func finishPrayer() {
        do { try perform { try $0.finishPrayer() } } catch { NSSound.beep() }
    }

    /// جواب «تبي البريك الحين ولا تحطه في الرصيد؟».
    func answerBreakOffer(takeNow: Bool) {
        do {
            try perform { try $0.answerBreakOffer(takeNow: takeNow) }
            if !takeNow {
                showToast("انحط البريك في رصيدك، ورصيدك صار \(AR.minutesWord(Int(((core?.breakBank ?? 0) / 60).rounded())))")
            }
        } catch { NSSound.beep() }
    }

    /// يزيد البريك الحالي من الرصيد.
    func extendBreak(minutes: Double) {
        do {
            try perform { try $0.extendBreak(minutes: minutes) }
            Sounds.play(.lastMinute)
        } catch { NSSound.beep() }
    }

    func postponeBreak() {
        guard !state.phase.isAway || beginAwayAction() else { return }
        do {
            try perform { try $0.postponeBreak() }
            showToast("انأجل البريك، ورصيدك صار \(AR.minutesWord(Int(((core?.breakBank ?? 0) / 60).rounded())))")
        } catch { NSSound.beep() }
    }

    /// يرجع true لو انحفظت.
    @discardableResult
    func setPrefs(_ p: StudyPrefs) -> Bool {
        let token = guardianToken.flatMap { core?.isSessionValid($0) == true ? $0 : nil }
        do { try perform { try $0.setPrefs(p, token: token) }; return true } catch { NSSound.beep(); return false }
    }

    func setDailyGoal(_ goal: DailyGoal?) {
        do { try perform { try $0.setDailyGoal(goal) } } catch { NSSound.beep() }
    }

    private func checkDailyGoal() {
        guard state.phase.isLocked, let g = core?.dailyGoalProgress(), g.achieved else { return }
        let key = "moj.goalCelebrated"
        let stamp = "\(state.dayKey)-\(g.goal.kind.rawValue)-\(g.goal.target)"
        guard UserDefaults.standard.string(forKey: key) != stamp else { return }
        UserDefaults.standard.set(stamp, forKey: key)
        Sounds.play(.goal)
        showToast("حققت هدفك اليومي")
    }

    /// تنبيه لما يرجع وقت لرصيدك لحاله: بريك انقطع لأن الجهاز طفى، أو تعويض.
    private func announceBankChanges() {
        let d = UserDefaults.standard
        let bank = AR.minutesWord(Int(((core?.breakBank ?? 0) / 60).rounded()))
        if let r = state.lastBankRefund, r.seconds >= 30 {
            let stamp = "\(r.at.timeIntervalSince1970)"
            if d.string(forKey: "moj.bankRefundSeen") != stamp {
                d.set(stamp, forKey: "moj.bankRefundSeen")
                showToast("الجهاز طفى وسط البريك: رجع \(AR.minutesWord(Int((r.seconds / 60).rounded()))) لرصيدك، ورصيدك صار \(bank)")
            }
        }
        for (grant, text) in [("2026-12-12-bank-lost-on-shutdown", "الـ٤٠ دقيقة"), ("2026-12-13-bank-lost-20", "الـ٢٠ دقيقة"), ("2026-12-14-bank-lost-60", "الساعة")]
        where state.grantsApplied?.contains(grant) == true && !d.bool(forKey: "moj.grantSeen.\(grant)") {
            d.set(true, forKey: "moj.grantSeen.\(grant)")
            showToast("رجعت لك \(text) اللي ضاعت، ورصيدك صار \(bank)")
            break
        }
    }

    func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(Motion.out(0.5)) { toast = text }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.out(0.5)) { self.toast = nil }
        }
    }

    func isFavorite(_ key: String) -> Bool { state.favorites?.contains(key) ?? false }

    func toggleFavorite(_ key: String) {
        do { try perform { try $0.toggleFavorite(key) } } catch { NSSound.beep() }
    }

    /// يفتح الدرس على صفحة معيّنة (ترتيبها داخل الدرس).
    func open(lessonKey: String, page index: Int) {
        pageJump = (lessonKey, index)
        mode = .pdf
        open(lessonKey: lessonKey)
    }

    /// «كمّل من حيث وقفت»: آخر درس وآخر صفحة.
    var resumeLessonKey: String? {
        guard let k = state.lastLessonKey ?? state.currentLesson, state.period?.lessons.contains(k) == true else { return nil }
        return k
    }

    func resume() {
        guard let k = resumeLessonKey else { return }
        open(lessonKey: k, page: progress(k).lastPage)
    }

    var searchIndex: SearchIndex? {
        if let searchIndexCache { return searchIndexCache }
        guard let catalog, let content, let lessons = state.period?.lessons else { return nil }
        let idx = SearchIndex(catalog: catalog, lessons: lessons, questions: { content.questions(lessonKey: $0) })
        searchIndexCache = idx
        return idx
    }

    func searchResults() -> [SearchHit] { searchIndex?.search(searchQuery) ?? [] }

    /// يفتح نتيجة البحث: الدرس، أو صفحة السؤال لو معروفة.
    func openHit(_ hit: SearchHit) {
        searchOpen = false
        if hit.kind == .question, let page = hit.page, let index = pageIndex(lessonKey: hit.lessonKey, printed: page) {
            open(lessonKey: hit.lessonKey, page: index)
        } else {
            mode = .pdf
            open(lessonKey: hit.lessonKey)
        }
    }

    /// ترتيب الصفحة داخل الدرس من رقمها المطبوع في الكتاب.
    func pageIndex(lessonKey: String, printed: Int) -> Int? {
        guard let ref = catalog?.lesson(key: lessonKey) else { return nil }
        var i = 0
        for r in ref.lesson.ranges {
            let offset = ref.subject.file(id: r.file)?.pageOffset ?? 0
            for p in r.from...max(r.from, r.to) {
                if p - offset == printed { return i }
                i += 1
            }
        }
        return nil
    }

    /// «اسأل ChatGPT عن هذا السؤال»: ينسخ السؤال وإجابتك والصحيحة، ويفتح ChatGPT في الشروحات.
    func askChatGPT(questionKey: String, question: Question, yours: AnswerValue?, correct: AnswerValue?, explanation: String?) {
        func text(_ v: AnswerValue?) -> String {
            guard let v else { return "ما جاوبت" }
            switch v {
            case .bool(let b): return b ? "صح" : "خطأ"
            case .choice(let id): return question.choices?.first { $0.id == id }?.text ?? id
            }
        }
        var lines = ["اشرح لي هذا السؤال خطوة خطوة، وليش إجابتي غلط:", "", "السؤال: \(question.text)"]
        if let ch = question.choices, !ch.isEmpty {
            lines.append("الخيارات: " + ch.map(\.text).joined(separator: "، "))
        }
        lines.append("إجابتي: \(text(yours))")
        if let correct { lines.append("الإجابة الصحيحة: \(text(correct))") }
        if let explanation, !explanation.isEmpty { lines.append("شرح الكتاب: \(explanation)") }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lines.joined(separator: "\n"), forType: .string)
        let lessonKey = LessonKey.split(questionKey: questionKey).lesson
        test = nil
        result = nil
        mode = .web
        // ChatGPT في متصفحه، والشرح يبقى على صفحته.
        WebPool.shared.open(WebPool.chatURL, scope: "main", chat: true)
        open(lessonKey: lessonKey)
        showToast("نسخت السؤال، الصقه في ChatGPT بـ⌘V")
    }

    // MARK: - الاختبار

    func beginTest(lessonKey: String) {
        do {
            var paper: TestPaper?
            try perform { paper = try $0.beginTest(lessonKey: lessonKey) }
            if let paper { withAnimation(Motion.out(0.6)) { test = TestSession(paper: paper) } }
            calcOpen = false; notesOpen = false; formulasOpen = false
        } catch { NSSound.beep() }
    }

    /// آخر إعداد للاختبار العشوائي (عشان «اختبار ثاني»).
    var lastPractice: (subjects: [String], count: Int)?

    func repeatPractice() {
        guard let p = lastPractice else { return }
        beginPractice(subjects: p.subjects, count: p.count)
    }

    func beginPractice(subjects: [String], count: Int) {
        lastPractice = (subjects, count)
        do {
            var paper: TestPaper?
            try perform { paper = try $0.beginPractice(subjects: subjects, count: count) }
            if let paper { withAnimation(Motion.out(0.6)) { test = TestSession(paper: paper) } }
            calcOpen = false; notesOpen = false; formulasOpen = false
        } catch { NSSound.beep() }
    }

    func beginReview(all: Bool) {
        do {
            var paper: TestPaper?
            try perform { paper = try $0.beginReview(all: all) }
            if let paper { withAnimation(Motion.out(0.6)) { test = TestSession(paper: paper) } }
        } catch { NSSound.beep() }
    }

    /// التصحيح الفوري لسؤال: الحارس يقفل الإجابة ويرجع الصح.
    @discardableResult
    func checkAnswer(_ key: String, _ value: AnswerValue) -> CheckedAnswer? {
        guard let core, var t = test, t.checked[key] == nil else { return test?.checked[key] }
        do {
            let c = try core.checkAnswer(key: key, answer: value)
            t.answers[key] = c.given
            t.checked[key] = c
            test = t
            userActivity()
            return c
        } catch {
            t.answers[key] = value
            test = t
            showToast("ما قدرت أصحح السؤال الحين، إجابتك انحفظت وتنصحح بعد التسليم")
            return nil
        }
    }

    func submitTest() {
        guard let t = test else { return }
        var r: TestResult?
        do { try perform { r = try $0.submitTest(answers: t.answers) } } catch { NSSound.beep() }
        // الاختبار يروح والنتيجة تجي في نفس الحركة، فتتلاشى وحدة فوق الثانية بدون ما تومض الشاشة الرئيسية بينهم.
        // (لو بدأ البريك بعد التسليم، الانتقال للبريك سكّر الاختبار أصلاً.)
        withAnimation(Motion.out(0.45)) {
            test = nil
            if let r, !r.finishedPeriod { result = r }
        }
    }

    func abandonTest() {
        test = nil
        perform { $0.abandonTest() }
    }

    // MARK: - المواد بدون اختبارات

    func lessonSecondsRemaining(_ key: String) -> Int { _ = tickCount; return core?.lessonSecondsRemaining(lessonKey: key) ?? 0 }
    func lessonSecondsSpent(_ key: String) -> Double { _ = tickCount; return core?.lessonSecondsSpent(lessonKey: key) ?? 0 }
    func lessonReport(_ key: String) -> LessonReport? { _ = tickCount; return core?.lessonReport(lessonKey: key) }
    /// تقييم الدرس اللي انعرض بعد «خلصت».
    var lessonReportShown: String?
    func pagesRemaining(_ key: String) -> Int { _ = tickCount; return core?.pagesRemaining(lessonKey: key) ?? 0 }

    func markDone(_ key: String) {
        do {
            try perform { try $0.markLessonDone(lessonKey: key) }
            if state.phase != .finished { withAnimation(Motion.out(0.5)) { lessonReportShown = key } }
        } catch { NSSound.beep() }
    }

    // MARK: - الأكل والبريك

    var mealAvailability: MealAvailability { _ = tickCount; return core?.mealAvailability() ?? .notNow }

    func startMeal() {
        mealConfirm = false
        do { try perform { try $0.startMeal() } } catch { NSSound.beep() }
    }

    func undoMeal() {
        guard beginAwayAction() else { return }
        do { try perform { try $0.undoMeal() } } catch { NSSound.beep() }
    }

    /// «رجعني» و«خلّصت أكلي». الضغطات المتكررة تنبلع: أول ضغطة بس توصل،
    /// وما فيه أصوات ولا تبديل نوافذ ورا بعض (هذا اللي كان يعلّق الشاشة).
    func endAwayEarly() {
        guard beginAwayAction() else { return }
        let wasBreak = state.phase == .shortBreak || state.phase == .longBreak
        let bankBefore = core?.breakBank ?? 0
        do {
            try perform { try $0.endAwayEarly() }
            if let r = core?.state.lastBankRefund {
                UserDefaults.standard.set("\(r.at.timeIntervalSince1970)", forKey: "moj.bankRefundSeen")
            }
            let added = (core?.breakBank ?? 0) - bankBefore
            if wasBreak, added >= 30 {
                showToast("رجع \(AR.minutesWord(Int((added / 60).rounded()))) لرصيدك، ورصيدك صار \(AR.minutesWord(Int(((core?.breakBank ?? 0) / 60).rounded())))")
            }
        } catch {}
    }

    @ObservationIgnored private var lastAwayActionAt = Date.distantPast

    /// يقبل ضغطة وحدة كل ثانيتين، وبس والحالة بريك أو أكل.
    private func beginAwayAction() -> Bool {
        guard state.phase.isAway, awayTransition == .none, Date().timeIntervalSince(lastAwayActionAt) > 2 else { return false }
        lastAwayActionAt = Date()
        return true
    }

    // MARK: - الشخص الثاني

    func authorize(pin: String) -> AuthResult {
        var r: AuthResult = .wrong(remaining: 0)
        perform { r = $0.authorize(pin: pin) }
        if case .ok(let t, let via) = r { guardianToken = t; guardianViaCode = via }
        return r
    }

    func authorize(code: String) -> AuthResult {
        var r: AuthResult = .invalidCode
        perform { r = $0.authorize(emergencyCode: code) }
        if case .ok(let t, let via) = r { guardianToken = t; guardianViaCode = via }
        return r
    }

    var guardianSessionValid: Bool {
        _ = tickCount
        guard let t = guardianToken else { return false }
        return core?.isSessionValid(t) ?? false
    }

    func guardianDo(_ body: (GuardClient, String) throws -> Void) -> Bool {
        guard let t = guardianToken else { return false }
        do { try perform { try body($0, t) }; return true } catch { NSSound.beep(); return false }
    }

    func closeGuardian() {
        showGuardian = false
        guardianToken = nil
        guardianStartInEdit = false
        onWindowModeChange?()
    }

    // MARK: - نسخة التطوير

    /// نسخة التطوير بس: القفل متوقف بالمخرج السري.
    var kioskBypassed = false

    #if DEV_ESCAPE
    func devAdvance(_ seconds: TimeInterval) { fakeClock?.advance(seconds); tick() }
    func devAddStudy(_ seconds: TimeInterval) { perform { $0.devAddStudySeconds(seconds) } }
    func devReset() {
        kioskBypassed = true
        try? FileManager.default.removeItem(at: DevPaths.stateDir)
        NSApp.terminate(nil)
    }
    #endif
}

import Foundation

/// آلة الحالات. نفس الكود يشتغل داخل التطبيق في نسخة التطوير، وداخل الحارس في النسخة النهائية.
/// كل قرار (متى ينفتح الجهاز، متى يرجع القفل، التصحيح، الرقم السري) هنا بس.
public final class StateEngine {
    public private(set) var state: CoreState
    public let catalog: ContentCatalog
    public var settings: StudySettings {
        var s = catalog.settings
        if let p = state.prefs {
            if let v = p.studyMinutes { s.studyMinutes = v }
            if let v = p.shortBreakMinutes { s.shortBreakMinutes = v }
            if let v = p.longBreakMinutes { s.longBreakMinutes = v }
            if let v = p.longBreakEvery { s.longBreakEvery = v }
        }
        return s
    }
    public let clock: StudyClock
    /// الوقت الفعّال بعد حماية الساعة (آخر tick).
    public private(set) var now: Date

    private let answers: AnswerPack
    private let questionProvider: (String) -> [Question]
    private let store: StateStore?
    private var lastContinuous: TimeInterval
    private var lastSaveContinuous: TimeInterval
    private var lastWallSaveContinuous: TimeInterval
    private var sessions: [String: (expires: Date, viaCode: Bool)] = [:]
    private var questionCache: [String: [Question]] = [:]

    public init(catalog: ContentCatalog, answers: AnswerPack, clock: StudyClock,
                store: StateStore? = nil, questions: @escaping (String) -> [Question]) {
        self.catalog = catalog
        self.answers = answers
        self.clock = clock
        self.store = store
        self.questionProvider = questions
        self.state = store?.load() ?? CoreState()
        self.lastContinuous = clock.continuousSeconds
        self.lastSaveContinuous = lastContinuous
        self.lastWallSaveContinuous = lastContinuous
        self.now = clock.wallNow
        self.now = protectedNow(delta: 0)
        state.currentPage = nil
        // الجهاز طفى (أو التطبيق انقفل) وسط بريك: اللي ما استخدمته من البريك يرجع لرصيدك كامل،
        // وما ينحسب عليك وقت الجهاز وهو مطفي.
        if let saved = state.lastSavedAt, now.timeIntervalSince(saved) > 30,
           state.phase == .shortBreak || state.phase == .longBreak {
            endBreakAfterShutdown(savedAt: saved)
        }
        // الجهاز كان مطفي أو التطبيق كان مسكّر: الوقت هذا ما ينحسب مذاكرة.
        if let saved = state.lastSavedAt, now.timeIntervalSince(saved) > 30, state.phase.isLocked {
            state.events.append(EventRecord(kind: .shutdown, start: saved, end: now))
            state.pendingStatsSeconds = 0
        }
        if state.phase == .testing, state.activeTest == nil { state.phase = .studying }
        rollDayIfNeeded()
        advance(delta: 0)
    }

    // MARK: - الوقت

    private var timeZone: TimeZone { state.period?.timeZone ?? .current }

    private func protectedNow(delta: TimeInterval) -> Date {
        let wall = clock.wallNow
        guard let last = state.lastKnownWallClock else { return wall }
        // لو ساعة الجهاز رجعت لورا أكثر من دقيقتين: نتجاهلها ونكمل من آخر وقت معروف.
        if wall < last.addingTimeInterval(-120) {
            let t = max(last, now).addingTimeInterval(delta)
            if state.events.last?.kind != .clockTamper || (state.events.last?.start ?? .distantPast) < t.addingTimeInterval(-600) {
                state.events.append(EventRecord(kind: .clockTamper, start: t, end: wall))
            }
            return t
        }
        return wall
    }

    /// يُستدعى كل ثانية.
    public func tick() {
        let mono = clock.continuousSeconds
        var delta = mono - lastContinuous
        if delta < 0 { delta = 0 }
        lastContinuous = mono
        now = protectedNow(delta: delta)
        if now > (state.lastKnownWallClock ?? .distantPast), mono - lastWallSaveContinuous >= 30 || state.lastKnownWallClock == nil {
            state.lastKnownWallClock = now
            lastWallSaveContinuous = mono
        }
        rollDayIfNeeded()
        applyOneTimeGrants()
        advance(delta: delta)
        if mono - lastSaveContinuous >= 10 { save() }
    }

    public func save() {
        state.lastSavedAt = now
        state.lastKnownWallClock = max(state.lastKnownWallClock ?? now, now)
        lastSaveContinuous = clock.continuousSeconds
        store?.save(state)
    }

    private func rollDayIfNeeded() {
        let key = DayMath.dayKey(now, timeZone: timeZone, dayStart: settings.dayStartOffsetSeconds)
        if key != state.dayKey {
            let previous = state.dayKey
            state.dayKey = key
            state.breaksToday = 0
            state.mealsToday = []
            planNewDay(previous: previous)
        }
    }

    /// أول اليوم: نسجل نصيبه من الخطة، ولو أمس ما خلص نصيبه، الباقي ينوزع على الأيام الجاية مع تنبيه.
    private func planNewDay(previous: String) {
        guard state.period != nil, state.phase != .finished, let plan = dailyPlan() else { return }
        var targets = state.planTargetByDay ?? [:]
        if !previous.isEmpty, let before = targets[previous] {
            let missed = before - (state.completionsByDay[previous] ?? 0)
            state.carryOver = missed > 0 && plan.remaining > 0
                ? CarryOver(dayKey: state.dayKey, missed: missed, newPerDay: plan.lessonsPerDay) : nil
        }
        targets[state.dayKey] = plan.lessonsPerDay
        if targets.count > 60 { for k in targets.keys.sorted().prefix(targets.count - 60) { targets[k] = nil } }
        state.planTargetByDay = targets
    }

    public func markCarryOverSeen() {
        guard state.carryOver != nil, state.carryOver?.seen == false else { return }
        state.carryOver?.seen = true
        save()
    }

    private func advance(delta: TimeInterval) {
        switch state.phase {
        case .setup, .finished:
            return
        case .scheduled:
            if let p = state.period, now >= p.start { enterStudyingFresh() }
            return
        default:
            break
        }
        if let p = state.period, now >= p.deadline {
            finish(.deadlineReached)
            return
        }
        if state.phase == .studying || state.phase == .testing { checkPrayer() }
        switch state.phase {
        case .studying, .testing:
            if let offer = state.breakOfferAt, state.phase == .studying {
                // ما جاوب على سؤال البريك: يبدأ البريك لحاله (بس والشاشة شغالة ومو وقت صلاة).
                if now.timeIntervalSince(offer) >= Self.breakOfferSeconds && canStartBreakNow {
                    startBreak()
                }
                return
            }
            let counted = countedSeconds(delta: delta)
            state.studySecondsSinceBreak += counted
            state.pendingStatsSeconds += counted
            // والشاشة مطفية ما فيه إدخال يثبّت الوقت، فينحسب أول بأول.
            if state.screenOffAt != nil { commitPendingStats() }
            if state.phase == .studying {
                if state.screenOffAt == nil { accumulatePage(counted) }
                if counted > 0, let lk = state.currentLesson { state.lessonSeconds = (state.lessonSeconds ?? [:]).merging([lk: counted], uniquingKeysWith: +) }
            }
            if state.studySecondsSinceBreak >= settings.studyMinutes * 60 {
                // البريك ما يبدأ والشاشة مطفية أو الجهاز مقفل أو نايم، ولا والعداد واقف:
                // يستنى لين ترجع، وأول ما ترجع يبدأ.
                if state.phase == .studying && canStartBreakNow { offerBreak() } else { state.breakDue = true }
            }
        case .shortBreak, .longBreak, .meal, .paused:
            if let end = state.awayEndsAt, now >= end { returnFromAway() }
        default:
            break
        }
    }

    /// كم ثانية من آخر delta تنحسب مذاكرة:
    /// - «وقفت مذاكرة» أو سؤال «لسه تذاكر؟» مفتوح: ولا ثانية.
    /// - الشاشة مطفية أو الجهاز مقفل: يوقف من لحظة ما انطفت (المذاكرة كلها على الجهاز).
    /// - غير كذا: لين ١٠ دقائق من آخر استجابة، وبعدها يطلع السؤال ويوقف العداد.
    private func countedSeconds(delta: TimeInterval) -> TimeInterval {
        guard delta > 0, state.studyPaused != true, state.idlePromptAt == nil, state.prayerLock == nil,
              let last = state.lastActivityAt else { return 0 }
        let start = now.addingTimeInterval(-delta)
        let windowEnd: Date
        if let off = state.screenOffAt {
            windowEnd = max(off, last).addingTimeInterval(settings.screenOffMaxMinutes * 60)
        } else {
            windowEnd = last.addingTimeInterval(settings.presenceIdleMinutes * 60)
            if now >= windowEnd, state.phase == .studying { state.idlePromptAt = windowEnd }
        }
        return max(0, min(delta, min(now, windowEnd).timeIntervalSince(start)))
    }

    // MARK: - الصلاة

    /// يبدأ قفل الصلاة لو حان وقتها (مو وسط اختبار)، وينهيه لما تخلص مدته.
    private func checkPrayer() {
        if let lock = state.prayerLock {
            if now >= lock.endsAt { endPrayerLock() }
            return
        }
        guard settings.prayerLockEnabled, state.phase == .studying, state.activeTest == nil else { return }
        let times = PrayerTimes.times(on: now)
        let delay = settings.prayerDelayMinutes * 60
        for p in Prayer.allCases {
            guard let adhan = times[p] else { continue }
            let start = adhan.addingTimeInterval(delay)
            let key = state.dayKey + "-" + p.rawValue
            guard now >= start, now < adhan.addingTimeInterval(settings.prayerWindowMinutes * 60),
                  !(state.prayersLocked ?? []).contains(key) else { continue }
            commitIfActive()
            state.prayersLocked = Array(((state.prayersLocked ?? []) + [key]).suffix(20))
            state.prayerLock = PrayerLock(prayer: p.rawValue, startedAt: now, endsAt: now.addingTimeInterval(settings.prayerLockMinutes * 60))
            state.idlePromptAt = nil
            save()
            return
        }
    }

    private func endPrayerLock() {
        state.prayerLock = nil
        refreshBreakOffer()
        state.lastActivityAt = now
        state.pendingStatsSeconds = 0
        save()
    }

    /// زر «صليت»: يطلع بعد كم دقيقة من بداية القفل.
    public var canFinishPrayer: Bool {
        guard let lock = state.prayerLock else { return false }
        return now >= lock.startedAt.addingTimeInterval(settings.prayerDoneAfterMinutes * 60)
    }

    public func finishPrayer() throws {
        guard canFinishPrayer else { throw EngineError.notAllowedNow }
        endPrayerLock()
    }

    // MARK: - الحضور: «وقفت مذاكرة» و«لسه تذاكر؟» والشاشة المطفية

    /// العداد واقف (وقفت مذاكرة، أو السؤال مفتوح، أو ما فيه استجابة).
    public var isCountingPaused: Bool {
        if state.studyPaused == true || state.idlePromptAt != nil || state.prayerLock != nil { return true }
        guard let last = state.lastActivityAt else { return true }
        if let off = state.screenOffAt { return now >= max(off, last).addingTimeInterval(settings.screenOffMaxMinutes * 60) }
        return now.timeIntervalSince(last) >= settings.presenceIdleMinutes * 60
    }

    /// «كنت أذاكر»: يجاوب على السؤال، والدقايق اللي قبل السؤال تنحسب.
    public func confirmPresence() {
        guard state.idlePromptAt != nil else { return }
        state.idlePromptAt = nil
        commitPendingStats()
        state.lastActivityAt = now
        save()
    }

    /// «وقفت مذاكرة»: العداد يوقف لين «رجعت». لو كان السؤال مفتوح، الدقايق اللي قبله ما تنحسب.
    public func stopStudying() throws {
        guard state.phase == .studying else { throw EngineError.notAllowedNow }
        if state.idlePromptAt != nil {
            state.studySecondsSinceBreak = max(0, state.studySecondsSinceBreak - state.pendingStatsSeconds)
            state.pendingStatsSeconds = 0
        } else {
            commitPendingStats()
        }
        state.idlePromptAt = nil
        state.studyPaused = true
        save()
    }

    /// «رجعت أذاكر».
    public func resumeStudying() {
        guard state.studyPaused == true else { return }
        state.studyPaused = nil
        state.lastActivityAt = now
        state.pendingStatsSeconds = 0
        refreshBreakOffer()
        save()
    }

    /// التطبيق يبلّغ لما الشاشة تنطفي أو الجهاز ينقفل أو ينام، ولما يرجع.
    public func setScreenOff(_ off: Bool) {
        if off {
            guard state.screenOffAt == nil else { return }
            if state.idlePromptAt == nil { commitPendingStats() }
            state.screenOffAt = now
        } else {
            guard state.screenOffAt != nil else { return }
            state.screenOffAt = nil
            if state.idlePromptAt == nil, state.studyPaused != true { state.lastActivityAt = now }
            // سؤال البريك يرجع يعطيك وقتك كامل لما ترجع للجهاز.
            if state.breakOfferAt != nil { state.breakOfferAt = now }
        }
        save()
    }

    // MARK: - النشاط والصفحات

    public enum ActivityKind: String, Codable, Sendable { case input, video, scroll }

    public func reportActivity(_ kind: ActivityKind = .input) {
        // السؤال مفتوح: لازم يجاوب عليه، والإدخال لحاله ما يرجّع العداد.
        guard state.idlePromptAt == nil else { return }
        if state.studyPaused != true { commitPendingStats() }
        state.lastActivityAt = now
    }

    private func commitPendingStats() {
        let s = state.pendingStatsSeconds
        guard s > 0 else { return }
        state.pendingStatsSeconds = 0
        state.studyByDay[state.dayKey, default: 0] += s
        let subject = state.currentPage.map { LessonKey.subjectId($0.lessonKey) }
            ?? state.activeTest?.lessonKey.map(LessonKey.subjectId)
        if let subject { state.studyBySubject[subject, default: 0] += s }
    }

    /// التطبيق يبلّغ كل ما تتغير الصفحة. nil = المستخدم مو على صفحة منهج (مثلاً في الشروحات).
    public func reportPage(lessonKey: String?, index: Int?) {
        guard let lessonKey else { state.currentPage = nil; state.currentLesson = nil; return }
        state.currentLesson = lessonKey
        if state.lastLessonKey != lessonKey, catalog.lesson(key: lessonKey) != nil { state.lastLessonKey = lessonKey }
        // index سالب = داخل الدرس بس مو على صفحة (الشروحات).
        guard let index, index >= 0 else { state.currentPage = nil; return }
        state.currentPage = CurrentPage(lessonKey: lessonKey, index: index)
        state.progress[lessonKey, default: LessonProgress()].lastPage = index
    }

    private func accumulatePage(_ seconds: TimeInterval) {
        guard seconds > 0, let cp = state.currentPage else { return }
        let k = String(cp.index)
        let before = state.pageSeconds[cp.lessonKey]?[k] ?? 0
        let after = before + seconds
        state.pageSeconds[cp.lessonKey, default: [:]][k] = after
        if before < settings.secondsPerPage && after >= settings.secondsPerPage {
            pageRead()
        }
    }

    private func pageRead() {
        guard var g = state.hourGoal, !g.achieved else { return }
        g.readPages += 1
        if g.readPages >= g.targetPages {
            g.achieved = true
            state.goalsAchieved += 1
            state.achievementsByHour[String(DayMath.hour(now, timeZone: timeZone)), default: 0] += 1
        }
        state.hourGoal = g
    }

    public func pagesRemaining(lessonKey: String) -> Int {
        guard let ref = catalog.lesson(key: lessonKey) else { return 0 }
        let secs = state.pageSeconds[lessonKey] ?? [:]
        return (0..<ref.lesson.pageCount).filter { (secs[String($0)] ?? 0) < settings.secondsPerPage }.count
    }

    public func lessonSecondsSpent(lessonKey: String) -> Double { state.lessonSeconds?[lessonKey] ?? 0 }

    /// الثواني الباقية عشان تقدر تعلّم الدرس «خلصت» (للمواد اللي لها حد أدنى بالدقايق)، وإلا 0.
    public func lessonSecondsRemaining(lessonKey: String) -> Int {
        guard let ref = catalog.lesson(key: lessonKey), let m = ref.subject.minLessonMinutes else { return 0 }
        return max(0, Int((m * 60 - lessonSecondsSpent(lessonKey: lessonKey)).rounded(.up)))
    }

    public func secondsOnPage(lessonKey: String, index: Int) -> Double {
        state.pageSeconds[lessonKey]?[String(index)] ?? 0
    }

    // MARK: - الإعداد

    public func setPin(_ pin: String) throws {
        guard state.phase == .setup else { throw EngineError.notAllowedNow }
        try storePin(pin)
    }

    private func storePin(_ pin: String) throws {
        guard pin.count >= settings.pinMinDigits, pin.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw EngineError.invalidPin }
        let salt = Hash.randomBytes(16)
        let hash = Hash.pbkdf2(password: Array(pin.utf8), salt: salt, iterations: 5_000)
        state.security.pinSalt = Hash.hex(salt)
        state.security.pinHash = Hash.hex(hash)
        state.security.pinLength = pin.count
        state.security.failedCount = 0
        save()
    }

    public var hasPin: Bool { state.security.pinHash != nil }

    /// يرجع السر بصيغة Base32 ورابط otpauth لرمز QR.
    public func createEmergencySecret() throws -> (secret: String, url: String) {
        guard state.phase == .setup else { throw EngineError.notAllowedNow }
        let secret = Base32.encode(Hash.randomBytes(20))
        state.security.totpSecret = secret
        state.security.totpConfirmed = false
        save()
        return (secret, TOTP.provisioningURL(secretBase32: secret))
    }

    public func confirmEmergencyCode(_ code: String) -> Bool {
        guard let s = state.security.totpSecret, let key = Base32.decode(s),
              let c = TOTP.match(code: code, secret: key, at: now) else { return false }
        state.security.totpConfirmed = true
        state.security.lastUsedTotpCounter = c
        save()
        return true
    }

    public func startPeriod(_ config: PeriodConfig) throws {
        guard state.phase == .setup else { throw EngineError.notAllowedNow }
        guard hasPin, state.security.totpConfirmed, !config.lessons.isEmpty, config.deadline > now,
              config.deadline > config.start else { throw EngineError.notConfigured }
        state.period = config
        for key in config.lessons where state.progress[key] == nil { state.progress[key] = LessonProgress() }
        // الدروس اللي الطالب خلّصها قبل الفترة تظهر «خلص» حتى لو ما اختارها.
        for ref in catalog.allLessons where ref.lesson.completed == true {
            var p = state.progress[ref.key] ?? LessonProgress()
            if !p.status.isComplete { p.status = .done; p.source = .pages; state.progress[ref.key] = p }
        }
        state.dayKey = ""
        rollDayIfNeeded()
        if config.start <= now { enterStudyingFresh() } else { state.phase = .scheduled }
        save()
    }

    private func enterStudyingFresh() {
        state.phase = .studying
        state.lastActivityAt = now
        state.idlePromptAt = nil
        state.studySecondsSinceBreak = 0
        startHourGoal()
    }

    // MARK: - هدف الساعة والدرس المقترح

    private func startHourGoal() {
        let readPages = state.pageSeconds.values.reduce(0) { acc, pages in
            acc + pages.values.filter { $0 >= settings.secondsPerPage }.count
        }
        let studied = state.studyByDay.values.reduce(0, +)
        var target = 8
        if studied >= 30 * 60, readPages > 0 {
            let perMinute = Double(readPages) / (studied / 60)
            target = Int((perMinute * settings.studyMinutes).rounded())
        }
        target = min(40, max(3, target))
        state.hourGoal = HourGoal(targetPages: target, readPages: 0, achieved: false, startedAt: now, lessonKey: suggestedLesson())
        state.goalsTotal += 1
    }

    public var selectedLessons: [String] { state.period?.lessons ?? [] }

    public func isComplete(_ key: String) -> Bool { state.progress[key]?.status.isComplete ?? false }

    public var allComplete: Bool { !selectedLessons.isEmpty && selectedLessons.allSatisfy(isComplete) }

    /// أول درس ما خلص، من المادة اللي فيها أكثر دروس باقية مقارنة بوقتها.
    public func suggestedLesson() -> String? {
        let remaining = selectedLessons.filter { !isComplete($0) }
        guard !remaining.isEmpty else { return nil }
        let bySubject = Dictionary(grouping: remaining, by: LessonKey.subjectId)
        let best = bySubject.max { a, b in
            let ha = max(0.5, (state.studyBySubject[a.key] ?? 0) / 3600)
            let hb = max(0.5, (state.studyBySubject[b.key] ?? 0) / 3600)
            let sa = Double(a.value.count) / ha, sb = Double(b.value.count) / hb
            return sa == sb ? a.key > b.key : sa < sb
        }
        guard let subjectId = best?.key else { return remaining.first }
        let order = catalog.allLessons.map(\.key)
        return order.first { LessonKey.subjectId($0) == subjectId && remaining.contains($0) }
    }

    public func suggestedLesson(in subjectId: String) -> String? {
        let order = catalog.allLessons.map(\.key)
        return order.first { LessonKey.subjectId($0) == subjectId && selectedLessons.contains($0) && !isComplete($0) }
    }

    // MARK: - البريك والأكل

    public var breakThreshold: TimeInterval { settings.studyMinutes * 60 }
    public var breakRemaining: TimeInterval { max(0, breakThreshold - state.studySecondsSinceBreak) }
    public var isIdleForBreak: Bool { isCountingPaused }
    public var awayRemaining: TimeInterval? { state.awayEndsAt.map { max(0, $0.timeIntervalSince(now)) } }
    public var nextBreakIsLong: Bool { (state.breaksToday + 1) % max(1, settings.longBreakEvery) == 0 }

    /// الطالب قدام الجهاز: الشاشة شغالة، وما فيه سؤال «لسه تذاكر؟» ولا «وقفت مذاكرة» ولا قفل صلاة.
    private var canStartBreakNow: Bool {
        state.screenOffAt == nil && state.idlePromptAt == nil && state.studyPaused != true && state.prayerLock == nil
    }

    /// كم ثانية يستنى سؤال «البريك الحين ولا للرصيد؟» قبل ما يبدأ البريك لحاله.
    public static let breakOfferSeconds: TimeInterval = 120

    /// وقت البريك: يسأل الطالب أول. لو الرصيد مليان ما فيه خيار، يبدأ البريك على طول.
    private func offerBreak() {
        guard breakBank < Self.maxBankSeconds else { startBreak(); return }
        if state.breakOfferAt == nil {
            commitIfActive()
            state.breakOfferAt = now
        }
        state.breakDue = true
        save()
    }

    public var isBreakOfferPending: Bool { state.breakOfferAt != nil && state.phase == .studying }

    /// كم باقي على بداية البريك لحاله لو ما جاوب.
    public var breakOfferRemaining: TimeInterval? {
        guard isBreakOfferPending, let at = state.breakOfferAt else { return nil }
        return max(0, Self.breakOfferSeconds - now.timeIntervalSince(at))
    }

    /// بعد صلاة أو «رجعت أذاكر»: السؤال يرجع يعطيك وقتك كامل.
    private func refreshBreakOffer() {
        if state.breakOfferAt != nil { state.breakOfferAt = now }
    }

    /// جواب سؤال البريك: true = خذه الحين، false = حطه في الرصيد.
    public func answerBreakOffer(takeNow: Bool) throws {
        guard isBreakOfferPending else { throw EngineError.notAllowedNow }
        if takeNow || breakBank >= Self.maxBankSeconds {
            startBreak()
            return
        }
        state.breakOfferAt = nil
        commitIfActive()
        state.breaksToday += 1
        let long = state.breaksToday % max(1, settings.longBreakEvery) == 0
        addToBank((long ? settings.longBreakMinutes : settings.shortBreakMinutes) * 60)
        state.studySecondsSinceBreak = 0
        state.breakDue = false
        state.lastActivityAt = now
        state.idlePromptAt = nil
        startHourGoal()
        save()
    }

    /// يمدد البريك الحالي من الرصيد، متى ما بغى.
    public var canExtendBreak: Bool {
        (state.phase == .shortBreak || state.phase == .longBreak) && breakBank >= 60 && state.awayEndsAt != nil
    }

    public func extendBreak(minutes: Double) throws {
        let secs = minutes * 60
        guard canExtendBreak, minutes >= 1, secs <= breakBank + 1, let end = state.awayEndsAt else { throw EngineError.notAllowedNow }
        state.breakBank = max(0, breakBank - secs)
        state.awayEndsAt = max(end, now).addingTimeInterval(secs)
        state.lastMinuteWarned = false
        save()
    }

    private func startBreak() {
        state.breakOfferAt = nil
        commitIfActive()
        state.breaksToday += 1
        let long = state.breaksToday % max(1, settings.longBreakEvery) == 0
        state.phase = long ? .longBreak : .shortBreak
        let minutes = long ? settings.longBreakMinutes : settings.shortBreakMinutes
        beginAway(kind: long ? .longBreak : .shortBreak, minutes: minutes)
        state.breakDue = false
        save()
    }

    private func beginAway(kind: EventKind, minutes: Double) {
        // أي بريك أو أكل أو إيقاف يقفل سؤال البريك؛ لو باقي البريك مستحق يرجع السؤال بعدها.
        state.breakOfferAt = nil
        state.awayStartedAt = now
        state.awayEndsAt = now.addingTimeInterval(minutes * 60)
        state.lastMinuteWarned = false
        state.events.append(EventRecord(kind: kind, start: now, end: nil))
    }

    private func closeOpenAwayEvent() {
        if let i = state.events.lastIndex(where: { [.shortBreak, .longBreak, .meal, .paused].contains($0.kind) && $0.end == nil }) {
            state.events[i].end = now
        }
    }

    private func returnFromAway() {
        let fromBank = state.bankBreak == true
        let anyBreak = state.phase == .shortBreak || state.phase == .longBreak
        if (fromBank || anyBreak), let end = state.awayEndsAt, end > now {
            // «رجعني» قبل ما يخلص البريك: الباقي منه يرجع لرصيدك كامل وما يضيع (بدون حد أعلى).
            refundToBank(end.timeIntervalSince(now))
        }
        state.bankBreak = nil
        let wasBreak = anyBreak && !fromBank
        closeOpenAwayEvent()
        state.awayStartedAt = nil
        state.awayEndsAt = nil
        state.phase = .studying
        state.lastActivityAt = now
        state.idlePromptAt = nil
        state.pendingStatsSeconds = 0
        if wasBreak {
            state.studySecondsSinceBreak = 0
            startHourGoal()
        }
        save()
    }

    public func markLastMinuteWarned() { state.lastMinuteWarned = true }

    public func mealAvailability() -> MealAvailability {
        let used = state.mealsToday.count
        if used >= settings.mealsPerDay { return .noneLeftToday }
        if let last = state.mealsToday.last {
            let ready = last.addingTimeInterval(settings.mealMinGapHours * 3600)
            if now < ready { return .waitUntil(ready) }
        }
        guard state.phase == .studying else { return .notNow }
        return .available(remaining: settings.mealsPerDay - used)
    }

    public func startMeal() throws {
        guard case .available = mealAvailability() else { throw EngineError.notAllowedNow }
        commitIfActive()
        state.mealsToday.append(now)
        state.phase = .meal
        beginAway(kind: .meal, minutes: settings.mealMinutes)
        save()
    }

    /// «رجعني للمذاكرة» و«خلّصت أكلي».
    // MARK: تأجيل البريك ورصيده

    /// أقصى رصيد بريك (ثواني).
    public static let maxBankSeconds: Double = 60 * 60

    public var breakBank: TimeInterval { state.breakBank ?? 0 }

    /// يزيد الرصيد لين الحد، وما ينقّصه لو كان فوق الحد (من تعويض).
    private func addToBank(_ secs: TimeInterval) {
        state.breakBank = max(breakBank, min(Self.maxBankSeconds, breakBank + max(0, secs)))
    }

    /// يرجّع وقت كان في رصيدك أصلاً (باقي بريك ما استخدمته): بدون حد أعلى، عشان ما يضيع منه شي.
    private func refundToBank(_ secs: TimeInterval) {
        guard secs > 0 else { return }
        state.breakBank = breakBank + secs
        state.lastBankRefund = BankRefund(seconds: secs, at: now)
    }

    /// الجهاز طفى وسط بريك: البريك يوقف عند آخر حفظ، والباقي منه يرجع للرصيد، وترجع للمذاكرة.
    private func endBreakAfterShutdown(savedAt saved: Date) {
        let left = max(0, (state.awayEndsAt ?? saved).timeIntervalSince(saved))
        let wasBank = state.bankBreak == true
        if let i = state.events.lastIndex(where: { [.shortBreak, .longBreak].contains($0.kind) && $0.end == nil }) {
            state.events[i].end = saved
        }
        refundToBank(left)
        state.bankBreak = nil
        state.awayStartedAt = nil
        state.awayEndsAt = nil
        state.phase = .studying
        state.lastActivityAt = now
        state.idlePromptAt = nil
        state.pendingStatsSeconds = 0
        if !wasBank {
            state.studySecondsSinceBreak = 0
            startHourGoal()
        }
        save()
    }

    /// البريك الجاي (أو اللي بدأ للتو) يتأجل وينضاف لرصيدك: قبله بخمس دقايق، أو في أول دقيقتين منه.
    public var canPostponeBreak: Bool {
        guard breakBank < Self.maxBankSeconds else { return false }
        switch state.phase {
        case .studying: return breakRemaining <= 5 * 60 && state.studyPaused != true && state.prayerLock == nil
        case .shortBreak, .longBreak:
            return state.bankBreak != true && (state.awayStartedAt.map { now.timeIntervalSince($0) <= 120 } ?? false)
        default: return false
        }
    }

    public func postponeBreak() throws {
        guard canPostponeBreak else { throw EngineError.notAllowedNow }
        var add: TimeInterval
        if state.phase == .studying {
            // نعدّ البريك كأنه صار (عشان ترتيب البريك الطويل)، ودقايقه للرصيد.
            commitIfActive()
            state.breaksToday += 1
            let long = state.breaksToday % max(1, settings.longBreakEvery) == 0
            add = (long ? settings.longBreakMinutes : settings.shortBreakMinutes) * 60
        } else {
            add = max(0, state.awayEndsAt?.timeIntervalSince(now) ?? 0)
            closeOpenAwayEvent()
            state.awayStartedAt = nil
            state.awayEndsAt = nil
            state.phase = .studying
            state.lastActivityAt = now
            state.idlePromptAt = nil
            state.pendingStatsSeconds = 0
        }
        state.studySecondsSinceBreak = 0
        state.breakDue = false
        state.breakOfferAt = nil
        addToBank(add)
        startHourGoal()
        save()
    }

    /// تعويض لمرة وحدة: البريك الطويل اللي ضاع لما بدأ والجهاز نايم ورجعت منه (ديسمبر ٢٠٢٦).
    /// وتعويض ١٢ ديسمبر ٢٠٢٦: ٤٠ دقيقة رصيد ضاعت لما طفى الجهاز وسط بريك الرصيد.
    /// `seconds` فاضية = بريك طويل.
    public static let defaultOneTimeGrants: [(id: String, until: Date, seconds: TimeInterval?)] = [
        ("2026-12-lost-long-break", Date(timeIntervalSince1970: 1_798_761_600), nil),   // لين ١ يناير ٢٠٢٧
        ("2026-12-12-bank-lost-on-shutdown", Date(timeIntervalSince1970: 1_798_761_600), 40 * 60),
        ("2026-12-13-bank-lost-20", Date(timeIntervalSince1970: 1_798_761_600), 20 * 60),
        ("2026-12-14-bank-lost-60", Date(timeIntervalSince1970: 1_798_761_600), 60 * 60),
    ]

    /// الاختبارات تفضّيها.
    public var oneTimeGrants = StateEngine.defaultOneTimeGrants

    private func applyOneTimeGrants() {
        guard state.period != nil, state.phase != .setup, state.phase != .finished else { return }
        var applied = state.grantsApplied ?? []
        var changed = false
        for g in oneTimeGrants where !applied.contains(g.id) && now < g.until {
            state.breakBank = breakBank + (g.seconds ?? settings.longBreakMinutes * 60)
            applied.append(g.id)
            changed = true
        }
        if changed {
            state.grantsApplied = applied
            save()
        }
    }

    /// بريك من الرصيد، متى ما بغيت. بعده عداد المذاكرة يكمل من حيث وقف.
    public func takeBankBreak(minutes: Double) throws {
        let secs = minutes * 60
        guard state.phase == .studying, state.activeTest == nil, state.prayerLock == nil,
              minutes >= 1, secs <= breakBank + 1 else { throw EngineError.notAllowedNow }
        commitIfActive()
        state.breakBank = max(0, breakBank - secs)
        state.phase = .shortBreak
        state.bankBreak = true
        beginAway(kind: .shortBreak, minutes: minutes)
        save()
    }

    /// تراجع عن الأكل لو انضغط بالغلط: أول 3 دقايق، والوجبة ترجع لك.
    public var canUndoMeal: Bool {
        state.phase == .meal && (state.awayStartedAt.map { now.timeIntervalSince($0) <= 180 } ?? false)
    }

    public func undoMeal() throws {
        guard canUndoMeal else { throw EngineError.notAllowedNow }
        if !state.mealsToday.isEmpty { state.mealsToday.removeLast() }
        returnFromAway()
    }

    /// الشخص الثاني يرجّع آخر وجبة انحسبت اليوم (وينهي الأكل لو هو شغال).
    public func restoreMeal(token: String) throws {
        _ = try check(token)
        guard !state.mealsToday.isEmpty else { throw EngineError.notAllowedNow }
        state.mealsToday.removeLast()
        if state.phase == .meal { returnFromAway() } else { save() }
    }

    public func endAwayEarly() throws {
        guard [.shortBreak, .longBreak, .meal].contains(state.phase) else { throw EngineError.notAllowedNow }
        returnFromAway()
    }

    private func commitIfActive() {
        if state.idlePromptAt == nil { commitPendingStats() }
        state.pendingStatsSeconds = 0
    }

    // MARK: - الاختبارات

    public func questions(for lessonKey: String) -> [Question] {
        if let q = questionCache[lessonKey] { return q }
        let q = questionProvider(lessonKey)
        questionCache[lessonKey] = q
        return q
    }

    public func question(forKey key: String) -> Question? {
        let (lk, qid) = LessonKey.split(questionKey: key)
        return questions(for: lk).first { $0.id == qid }
    }

    private var excludedKeys: Set<String> { Set(state.reports.filter(\.excluded).map(\.questionKey)) }

    private func makePaper(keys: [String], lessonKey: String?, isReview: Bool, shuffle: Bool, practice: Bool = false) -> TestPaper {
        var items: [PaperQuestion] = keys.compactMap { key in
            guard var q = question(forKey: key) else { return nil }
            if q.fixedOrder != true, let ch = q.choices { q.choices = ch.shuffled() }
            return PaperQuestion(key: key, lessonKey: LessonKey.split(questionKey: key).lesson, question: q)
        }
        if shuffle { items.shuffle() }
        let id = UUID().uuidString
        state.activeTest = ActiveTest(attemptId: id, lessonKey: lessonKey, isReview: isReview, isPractice: practice ? true : nil,
                                      questionKeys: items.map(\.key), startedAt: now)
        state.phase = .testing
        state.breakOfferAt = nil
        state.events.append(EventRecord(kind: .test, start: now, end: nil))
        state.lastActivityAt = now
        return TestPaper(attemptId: id, lessonKey: lessonKey, isReview: isReview, isPractice: practice ? true : nil, questions: items)
    }

    /// حدود الاختبار العشوائي.
    public static let practiceRange = 5...50

    /// اختبار عشوائي من الدروس المختارة في مادة أو أكثر (اللي فيها اختبارات). ما يغيّر حالة الدروس،
    /// بس الأسئلة الغلط تنحفظ في «أخطائي» مثل أي اختبار.
    public func beginPractice(subjects: [String], count: Int) throws -> TestPaper {
        guard state.phase == .studying else { throw EngineError.notAllowedNow }
        guard Self.practiceRange.contains(count) else { throw EngineError.notAllowedNow }
        let wanted = Set(subjects)
        let excluded = excludedKeys
        let lessons = selectedLessons.filter { wanted.contains(LessonKey.subjectId($0)) && (catalog.lesson(key: $0)?.subject.hasTests ?? false) }
        let pool = lessons.flatMap { lk in questions(for: lk).map { LessonKey.question(lk, $0.id) } }.filter { !excluded.contains($0) }
        guard !pool.isEmpty else { throw EngineError.unknownLesson }
        commitIfActive()
        return makePaper(keys: Array(pool.shuffled().prefix(count)), lessonKey: nil, isReview: true, shuffle: false, practice: true)
    }

    public func beginTest(lessonKey: String) throws -> TestPaper {
        guard state.phase == .studying else { throw EngineError.notAllowedNow }
        guard let ref = catalog.lesson(key: lessonKey), ref.subject.hasTests else { throw EngineError.unknownLesson }
        let excluded = excludedKeys
        let keys = questions(for: lessonKey).map { LessonKey.question(lessonKey, $0.id) }.filter { !excluded.contains($0) }
        guard !keys.isEmpty else { throw EngineError.unknownLesson }
        commitIfActive()
        return makePaper(keys: keys, lessonKey: lessonKey, isReview: false, shuffle: true)
    }

    public var dueMistakes: [Mistake] {
        state.mistakes.values.filter { $0.nextReview <= now }.sorted { $0.nextReview < $1.nextReview }
    }

    public func beginReview(all: Bool) throws -> TestPaper {
        guard state.phase == .studying else { throw EngineError.notAllowedNow }
        let excluded = excludedKeys
        let list = all ? state.mistakes.values.sorted { $0.nextReview < $1.nextReview } : Array(dueMistakes.prefix(settings.reviewTestSize))
        let keys = list.map(\.questionKey).filter { !excluded.contains($0) }
        guard !keys.isEmpty else { throw EngineError.notAllowedNow }
        commitIfActive()
        return makePaper(keys: keys, lessonKey: nil, isReview: true, shuffle: true)
    }

    private func answerEntry(_ key: String) -> AnswerEntry? {
        let (lk, qid) = LessonKey.split(questionKey: key)
        return answers[lk]?[qid]
    }

    /// التصحيح الفوري: يقفل إجابة سؤال من الاختبار الحالي ويرجع الإجابة الصحيحة والشرح.
    /// لو السؤال انكشف قبل، يرجع نفس الشي بدون ما يغيّر الإجابة المقفولة.
    public func checkAnswer(key: String, answer: AnswerValue) throws -> CheckedAnswer {
        guard state.phase == .testing, var active = state.activeTest, active.questionKeys.contains(key),
              let entry = answerEntry(key) else { throw EngineError.notAllowedNow }
        var checked = active.checked ?? [:]
        let locked = checked[key] ?? answer
        if checked[key] == nil {
            checked[key] = locked
            active.checked = checked
            state.activeTest = active
            save()
        }
        return CheckedAnswer(key: key, given: locked, correct: entry.answer, explanation: entry.explanation)
    }

    public func submitTest(answers submitted: [String: AnswerValue]) throws -> TestResult {
        guard state.phase == .testing, let active = state.activeTest else { throw EngineError.notAllowedNow }
        // الإجابات اللي انكشفت بالتصحيح الفوري ما تتغير.
        let given = submitted.merging(active.checked ?? [:]) { _, locked in locked }
        var wrong: [WrongItem] = []
        var correctCount = 0
        var cleared = 0
        for key in active.questionKeys {
            guard let entry = answerEntry(key), let q = question(forKey: key) else { continue }
            let mine = given[key]
            if mine == entry.answer {
                correctCount += 1
                cleared += recordCorrect(key) ? 1 : 0
            } else {
                wrong.append(WrongItem(key: key, question: q, yourAnswer: mine, correct: entry.answer, explanation: entry.explanation))
                recordWrong(key, answer: mine)
            }
        }
        let total = active.questionKeys.count
        let score = total == 0 ? 0 : Double(correctCount) / Double(total) * 100
        var passed = false
        var wasPassed = false
        var best: Double?
        if let lk = active.lessonKey, !active.isReview {
            var p = state.progress[lk] ?? LessonProgress()
            wasPassed = p.status == .passed
            p.attempts += 1
            passed = score > settings.passAbovePercent
            p.bestScore = max(p.bestScore ?? 0, score)
            if passed {
                if !p.status.isComplete { markCompletion() }
                p.status = .passed
                p.source = .test
                p.statusBeforeExempt = nil
            } else {
                p.failedAttempts += 1
            }
            best = p.bestScore
            state.progress[lk] = p
        }
        state.attempts.append(TestAttempt(id: active.attemptId, lessonKey: active.lessonKey, isReview: active.isReview,
                                          startedAt: active.startedAt, duration: now.timeIntervalSince(active.startedAt),
                                          score: score, wrongQuestionKeys: wrong.map(\.key), submitted: true,
                                          questionKeys: active.questionKeys, answers: given, isPractice: active.isPractice,
                                          instant: (active.checked?.isEmpty == false) ? true : nil))
        endTestPhase()
        var finished = false
        var breakStarted = false
        if allComplete {
            finish(.allLessonsDone)
            finished = true
        } else if state.breakDue || state.studySecondsSinceBreak >= breakThreshold {
            offerBreak()
            breakStarted = state.phase == .shortBreak || state.phase == .longBreak
        }
        save()
        return TestResult(lessonKey: active.lessonKey, isReview: active.isReview, isPractice: active.isPractice, score: score, correctCount: correctCount,
                          total: total, passed: passed, wasAlreadyPassed: wasPassed, bestScore: best, wrong: wrong,
                          finishedPeriod: finished, breakStarted: breakStarted, reviewCleared: cleared,
                          reviewRemaining: state.mistakes.count)
    }

    /// «رجوع للدرس» من نص الاختبار: المحاولة ما تنحسب.
    public func abandonTest() {
        guard state.phase == .testing, let active = state.activeTest else { return }
        // اللي انكشف غلطه بالتصحيح الفوري ينحفظ في «أخطائي» حتى لو طلع من الاختبار.
        for (key, given) in active.checked ?? [:] {
            if let entry = answerEntry(key), entry.answer != given { recordWrong(key, answer: given) }
        }
        state.attempts.append(TestAttempt(id: active.attemptId, lessonKey: active.lessonKey, isReview: active.isReview,
                                          startedAt: active.startedAt, duration: now.timeIntervalSince(active.startedAt),
                                          score: nil, wrongQuestionKeys: [], submitted: false))
        endTestPhase()
        if state.breakDue || state.studySecondsSinceBreak >= breakThreshold { offerBreak() }
        save()
    }

    private func endTestPhase() {
        commitIfActive()
        state.activeTest = nil
        if let i = state.events.lastIndex(where: { $0.kind == .test && $0.end == nil }) { state.events[i].end = now }
        state.phase = .studying
        state.lastActivityAt = now
    }

    private func markCompletion() {
        state.completionsByDay[state.dayKey, default: 0] += 1
        state.achievementsByHour[String(DayMath.hour(now, timeZone: timeZone)), default: 0] += 1
    }

    private func recordWrong(_ key: String, answer: AnswerValue?) {
        let lk = LessonKey.split(questionKey: key).lesson
        var m = state.mistakes[key] ?? Mistake(questionKey: key, lessonKey: lk, lastAnswer: nil, wrongCount: 0,
                                                correctStreak: 0, nextReview: now, lastWrong: now)
        m.wrongCount += 1
        m.correctStreak = 0
        m.lastAnswer = answer
        m.lastWrong = now
        m.nextReview = now.addingTimeInterval((settings.reviewIntervalsDays.first ?? 1) * 86400)
        state.mistakes[key] = m
    }

    /// يرجع true لو السؤال طلع من «أخطائي».
    private func recordCorrect(_ key: String) -> Bool {
        guard var m = state.mistakes[key], m.nextReview <= now else { return false }
        m.correctStreak += 1
        if m.correctStreak >= settings.reviewCorrectToClear {
            state.mistakes[key] = nil
            return true
        }
        let iv = settings.reviewIntervalsDays
        let days = iv.isEmpty ? 1 : iv[min(m.correctStreak, iv.count - 1)]
        m.nextReview = now.addingTimeInterval(days * 86400)
        state.mistakes[key] = m
        return false
    }

    public func correctAnswer(forKey key: String) -> AnswerEntry? {
        // متاح بس للأسئلة اللي غلط فيها الطالب (انعرضت له الإجابة بعد المحاولة).
        // أو سؤال انكشف بالتصحيح الفوري، أو سؤال من اختبار مسلّم (للسجل).
        let revealed = state.mistakes[key] != nil
            || state.activeTest?.checked?[key] != nil
            || state.attempts.contains(where: { $0.wrongQuestionKeys.contains(key) || ($0.submitted && $0.questionKeys?.contains(key) == true) })
        guard revealed else { return nil }
        return answerEntry(key)
    }

    // MARK: - المواد بدون اختبارات

    public func markLessonDone(lessonKey: String) throws {
        guard state.phase == .studying else { throw EngineError.notAllowedNow }
        guard let ref = catalog.lesson(key: lessonKey), !ref.subject.hasTests else { throw EngineError.unknownLesson }
        if ref.subject.minLessonMinutes != nil {
            let secs = lessonSecondsRemaining(lessonKey: lessonKey)
            guard secs == 0 else { throw EngineError.lessonTimeShort(remainingSeconds: secs) }
        } else {
            let remaining = pagesRemaining(lessonKey: lessonKey)
            guard remaining == 0 else { throw EngineError.pagesIncomplete(remaining: remaining) }
        }
        var p = state.progress[lessonKey] ?? LessonProgress()
        if !p.status.isComplete { markCompletion() }
        p.status = .done
        p.source = .pages
        state.progress[lessonKey] = p
        if allComplete { finish(.allLessonsDone) }
        save()
    }

    // MARK: - الإبلاغ عن سؤال

    public func reportQuestion(key: String, reason: ReportReason, note: String) {
        state.reports.append(QuestionReport(id: UUID().uuidString, questionKey: key, reason: reason, note: note, date: now, excluded: false))
        save()
    }

    // MARK: - المفضلة والهدف اليومي (ما تغيّر القفل)

    public func isFavorite(_ key: String) -> Bool { state.favorites?.contains(key) ?? false }

    /// يضيف سؤال أو صفحة للمفضلة أو يشيلها. يرجع الحالة الجديدة.
    @discardableResult
    public func toggleFavorite(_ key: String) throws -> Bool {
        var list = state.favorites ?? []
        if let i = list.firstIndex(of: key) {
            list.remove(at: i)
            state.favorites = list
            save()
            return false
        }
        if FavoriteKey.isQuestion(key) {
            guard question(forKey: key) != nil else { throw EngineError.unknownLesson }
        } else if let page = FavoriteKey.splitPage(key) {
            guard let ref = catalog.lesson(key: page.lesson), page.index < max(1, ref.lesson.pageCount) else { throw EngineError.unknownLesson }
        } else {
            throw EngineError.unknownLesson
        }
        guard list.count < 500 else { throw EngineError.notAllowedNow }
        list.append(key)
        state.favorites = list
        save()
        return true
    }

    /// nil يشيل الهدف.
    public func setDailyGoal(_ goal: DailyGoal?) throws {
        if let goal {
            guard DailyGoal.range(goal.kind).contains(goal.target) else { throw EngineError.notAllowedNow }
        }
        state.dailyGoal = goal
        save()
    }

    /// إعدادات المذاكرة. البريك يعدله الطالب بحد: ٥ دقايق بريك لكل ٢٥ دقيقة مذاكرة.
    /// أيام الراحة وبداية المراجعة (وأي شي برا الحد) للشخص الثاني بس.
    public func setPrefs(_ prefs: StudyPrefs, token: String? = nil) throws {
        var guardian = false
        if let token { _ = try check(token); guardian = true }
        let lim = StudyPrefs.guardianLimits
        let old = state.prefs ?? StudyPrefs()
        func ok<T: Comparable>(_ v: T?, _ r: ClosedRange<T>) -> Bool { v.map { r.contains($0) } ?? true }
        guard ok(prefs.studyMinutes, lim.study), ok(prefs.shortBreakMinutes, lim.shortBreak),
              ok(prefs.longBreakMinutes, lim.longBreak), ok(prefs.longBreakEvery, lim.longEvery) else { throw EngineError.notAllowedNow }
        let touchesBreaks = prefs.studyMinutes != nil || prefs.shortBreakMinutes != nil || prefs.longBreakMinutes != nil || prefs.longBreakEvery != nil
        if !guardian {
            guard Set(prefs.offWeekdays ?? []) == Set(old.offWeekdays ?? []), prefs.reviewFrom == old.reviewFrom else {
                throw EngineError.unauthorized
            }
            var m = catalog.settings
            if let v = prefs.studyMinutes { m.studyMinutes = v }
            if let v = prefs.shortBreakMinutes { m.shortBreakMinutes = v }
            if let v = prefs.longBreakMinutes { m.longBreakMinutes = v }
            if let v = prefs.longBreakEvery { m.longBreakEvery = v }
            guard !touchesBreaks || StudyPrefs.withinStudentRatio(study: m.studyMinutes, shortBreak: m.shortBreakMinutes,
                                                longBreak: m.longBreakMinutes, longEvery: m.longBreakEvery) else {
                throw EngineError.notAllowedNow
            }
        }
        let off = Array(Set(prefs.offWeekdays ?? [])).filter { (1...7).contains($0) }.sorted()
        if off.count > lim.maxOffDays && off != (old.offWeekdays ?? []).sorted() { throw EngineError.notAllowedNow }
        if let r = prefs.reviewFrom, let p = state.period {
            guard r > p.start, r <= p.deadline else { throw EngineError.notAllowedNow }
        }
        var next = prefs
        next.offWeekdays = off.isEmpty ? nil : off
        state.prefs = next
        // خطة اليوم تتحدث مع الإعدادات الجديدة.
        if let plan = dailyPlan() {
            var t = state.planTargetByDay ?? [:]
            t[state.dayKey] = plan.lessonsPerDay
            state.planTargetByDay = t
        }
        save()
    }

    // MARK: - الشخص الثاني

    public var pinLockedUntil: Date? {
        guard let u = state.security.lockedUntil, u > now else { return nil }
        return u
    }

    public var pinAttemptsRemaining: Int { settings.lockoutAttempts - state.security.failedCount }

    public func authorize(pin: String) -> AuthResult {
        if let until = pinLockedUntil { return .locked(until: until) }
        guard let saltHex = state.security.pinSalt, let hashHex = state.security.pinHash else { return .wrong(remaining: 0) }
        let salt = hexBytes(saltHex)
        let computed = Hash.pbkdf2(password: Array(pin.utf8), salt: salt, iterations: 5_000)
        if Hash.constantTimeEqual(computed, hexBytes(hashHex)) {
            state.security.failedCount = 0
            state.security.lockoutLevel = 0
            state.security.lockedUntil = nil
            save()
            return .ok(token: newSession(viaCode: false), viaCode: false)
        }
        state.security.failedCount += 1
        if state.security.failedCount >= settings.lockoutAttempts {
            state.security.lockoutLevel += 1
            let mins = settings.lockoutMinutes
            let m = mins.isEmpty ? 15 : mins[min(state.security.lockoutLevel - 1, mins.count - 1)]
            let until = now.addingTimeInterval(m * 60)
            state.security.lockedUntil = until
            state.security.failedCount = 0
            save()
            return .locked(until: until)
        }
        save()
        return .wrong(remaining: pinAttemptsRemaining)
    }

    /// كود الطوارئ: يشتغل حتى وقت إقفال الرقم، ومرة وحدة بس.
    public func authorize(emergencyCode code: String) -> AuthResult {
        guard let s = state.security.totpSecret, let key = Base32.decode(s),
              let c = TOTP.match(code: code, secret: key, at: now), c > state.security.lastUsedTotpCounter else {
            return .invalidCode
        }
        state.security.lastUsedTotpCounter = c
        save()
        return .ok(token: newSession(viaCode: true), viaCode: true)
    }

    private func newSession(viaCode: Bool) -> String {
        let t = UUID().uuidString
        sessions[t] = (now.addingTimeInterval(settings.guardianSessionSeconds), viaCode)
        return t
    }

    private func check(_ token: String) throws -> Bool {
        guard let s = sessions[token], s.expires > now else { throw EngineError.unauthorized }
        return s.viaCode
    }

    public func isSessionValid(_ token: String) -> Bool { (try? check(token)) != nil }

    private func logGuardian(_ kind: GuardianActionKind, viaCode: Bool, detail: String? = nil) {
        state.guardianActions.append(GuardianAction(kind: kind, date: now, viaCode: viaCode, detail: detail))
    }

    public func pause(token: String, minutes: Double) throws {
        let via = try check(token)
        guard ![.setup, .scheduled, .finished].contains(state.phase), minutes > 0 else { throw EngineError.notAllowedNow }
        if state.phase == .testing { abandonTestSilently() }
        if state.phase == .shortBreak || state.phase == .longBreak { state.studySecondsSinceBreak = 0 }
        if state.phase.isAway { closeOpenAwayEvent() }
        commitIfActive()
        state.phase = .paused
        beginAway(kind: .paused, minutes: minutes)
        logGuardian(.pause, viaCode: via, detail: "\(Int(minutes))")
        save()
    }

    private func abandonTestSilently() {
        guard let active = state.activeTest else { return }
        state.attempts.append(TestAttempt(id: active.attemptId, lessonKey: active.lessonKey, isReview: active.isReview,
                                          startedAt: active.startedAt, duration: now.timeIntervalSince(active.startedAt),
                                          score: nil, wrongQuestionKeys: [], submitted: false))
        endTestPhase()
    }

    public func resume(token: String) throws {
        let via = try check(token)
        guard state.phase == .paused else { throw EngineError.notAllowedNow }
        logGuardian(.resume, viaCode: via)
        returnFromAway()
    }

    public func endPeriod(token: String) throws {
        let via = try check(token)
        guard state.phase != .finished, state.period != nil else { throw EngineError.notAllowedNow }
        logGuardian(.endPeriod, viaCode: via)
        finish(.guardianEnded)
    }

    /// إعفاء دروس أو إرجاعها. القيمة true = مُعفى.
    public func setExempt(token: String, changes: [String: Bool]) throws {
        let via = try check(token)
        for (key, exempt) in changes {
            var p = state.progress[key] ?? LessonProgress()
            if exempt, p.status != .exempt {
                p.statusBeforeExempt = p.status
                p.status = .exempt
                p.source = .guardian
            } else if !exempt, p.status == .exempt {
                p.status = p.statusBeforeExempt ?? .notStarted
                p.statusBeforeExempt = nil
                p.source = p.status == .notStarted ? nil : p.source
            }
            state.progress[key] = p
        }
        logGuardian(.exempt, viaCode: via, detail: changes.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ","))
        if state.phase != .finished, state.phase != .setup, allComplete { finish(.allLessonsDone) }
        save()
    }

    /// تغيير الرقم يحتاج الرقم القديم (ما يشتغل بكود الطوارئ).
    public func changePin(token: String, newPin: String) throws {
        let via = try check(token)
        guard !via else { throw EngineError.unauthorized }
        try storePin(newPin)
        logGuardian(.changePin, viaCode: false)
        save()
    }

    public func setQuestionExcluded(token: String, reportId: String, excluded: Bool) throws {
        _ = try check(token)
        if let i = state.reports.firstIndex(where: { $0.id == reportId }) { state.reports[i].excluded = excluded }
        save()
    }

    // MARK: - النهاية

    private func finish(_ reason: FinishReason) {
        if state.phase == .testing { abandonTestSilently() }
        if state.phase.isAway { closeOpenAwayEvent() }
        commitIfActive()
        state.phase = .finished
        state.finishReason = reason
        state.finishedAt = now
        state.awayEndsAt = nil
        state.awayStartedAt = nil
        save()
    }

    public func summary() -> PeriodSummary? {
        guard let p = state.period, let reason = state.finishReason else { return nil }
        let scores = p.lessons.compactMap { state.progress[$0]?.bestScore }
        return PeriodSummary(start: p.start, end: state.finishedAt ?? now, reason: reason,
                             studySeconds: state.studyByDay.values.reduce(0, +),
                             lessonsCompleted: p.lessons.filter(isComplete).count, lessonsTotal: p.lessons.count,
                             averageScore: scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count),
                             longestDaySeconds: state.studyByDay.values.max() ?? 0)
    }

    /// «فترة جديدة»: الإحصائيات القديمة تنحفظ في الأرشيف.
    public func newPeriod() throws {
        guard state.phase == .finished else { throw EngineError.notAllowedNow }
        var archive = state.archive
        if let s = summary() { archive.append(s) }
        let wall = state.lastKnownWallClock
        let favorites = state.favorites
        let goal = state.dailyGoal
        state = CoreState()
        state.archive = archive
        state.favorites = favorites
        state.dailyGoal = goal
        state.lastKnownWallClock = wall
        sessions = [:]
        save()
    }

    // MARK: - نسخة الواجهة (التطبيق وقت ما يكون الحارس شغال)

    /// التطبيق يحتفظ بنسخة للقراءة بس: ياخذ الحالة من الحارس كل ثانية ويحسب منها
    /// القيم المشتقة (العدادات والدرس المقترح والإحصائيات) بنفس الكود. ما يحفظ شي.
    public func adopt(_ newState: CoreState, now newNow: Date) {
        state = newState
        now = newNow
        questionCache = [:]
    }

    // MARK: - أدوات نسخة التطوير (ما تنبني في نسخة الإصدار)

    #if DEBUG
    /// يزود عداد البريك مباشرة (الساعة المزيفة لحالها توقف العداد بسبب عدم النشاط).
    public func devAddStudySeconds(_ s: TimeInterval) {
        state.studySecondsSinceBreak += s
        state.lastActivityAt = now
        advance(delta: 0)
    }

    public func devCurrentEmergencyCode() -> String? {
        guard let s = state.security.totpSecret, let key = Base32.decode(s) else { return nil }
        return TOTP.code(secret: key, counter: TOTP.counter(at: now))
    }
    #endif

    private func hexBytes(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex, let j = s.index(i, offsetBy: 2, limitedBy: s.endIndex) {
            if let b = UInt8(s[i..<j], radix: 16) { out.append(b) }
            i = j
        }
        return out
    }
}

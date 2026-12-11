import Foundation

/// الاتصال بالحارس. نفس واجهة StateEngine، بطريقتين:
/// - محلي (نسخة التطوير): StateEngine داخل التطبيق، والإجابات من مجلد التطوير.
/// - الحارس (نسخة الإصدار): كل تغيير يروح للحارس عبر السوكت، والتطبيق يحتفظ بنسخة للقراءة بس
///   يحسب منها العدادات والإحصائيات بنفس كود StateCore.
final class GuardClient {
    enum Mode { case local, remote }
    let mode: Mode
    private let engine: StateEngine
    private(set) var lastContact = Date()
    private(set) var reachable = true

    var state: CoreState { engine.state }
    var now: Date { engine.now }
    var catalog: ContentCatalog { engine.catalog }
    var settings: StudySettings { engine.settings }

    /// نسخة التطوير.
    init(local engine: StateEngine) {
        self.engine = engine
        mode = .local
    }

    /// نسخة الإصدار: نسخة للقراءة من الحالة، والحارس هو المرجع.
    init(remoteCatalog catalog: ContentCatalog, questions: @escaping (String) -> [Question]) {
        engine = StateEngine(catalog: catalog, answers: [:], clock: SystemClock(), store: nil, questions: questions)
        mode = .remote
        _ = try? send(.snapshot)
    }

    // MARK: - الإرسال

    @discardableResult
    private func send(_ req: GuardRequest) throws -> GuardPayload {
        do {
            let body = try GuardCodec.encoder.encode(req)
            let data = try UnixSocket.request(GuardPaths.socketPath, body)
            let resp = try GuardCodec.decoder.decode(GuardResponse.self, from: data)
            engine.adopt(resp.state, now: resp.now)
            lastContact = Date()
            reachable = true
            if let e = resp.error { throw e }
            return resp.payload
        } catch let e as EngineError {
            throw e
        } catch {
            reachable = false
            throw EngineError.notAllowedNow
        }
    }

    /// يرجع true لو الحارس ما رد أكثر من 10 ثواني.
    var guardLost: Bool { mode == .remote && Date().timeIntervalSince(lastContact) > 10 }

    // MARK: - كل ثانية

    func tick() {
        switch mode {
        case .local: engine.tick()
        case .remote: _ = try? send(.snapshot)
        }
    }

    func save() { if mode == .local { engine.save() } }

    // MARK: - القراءة (محسوبة محلياً من الحالة)

    var breakRemaining: TimeInterval { engine.breakRemaining }
    var breakThreshold: TimeInterval { engine.breakThreshold }
    var isIdleForBreak: Bool { engine.isIdleForBreak }
    var nextBreakIsLong: Bool { engine.nextBreakIsLong }
    var awayRemaining: TimeInterval? { engine.awayRemaining }
    var pinLockedUntil: Date? { engine.pinLockedUntil }
    var hasPin: Bool { engine.hasPin }
    var dueMistakes: [Mistake] { engine.dueMistakes }
    var selectedLessons: [String] { engine.selectedLessons }
    func pagesRemaining(lessonKey: String) -> Int { engine.pagesRemaining(lessonKey: lessonKey) }
    func lessonSecondsRemaining(lessonKey: String) -> Int { engine.lessonSecondsRemaining(lessonKey: lessonKey) }
    func secondsOnPage(lessonKey: String, index: Int) -> Double { engine.secondsOnPage(lessonKey: lessonKey, index: index) }
    func suggestedLesson() -> String? { engine.suggestedLesson() }
    func suggestedLesson(in subjectId: String) -> String? { engine.suggestedLesson(in: subjectId) }
    func mealAvailability() -> MealAvailability { engine.mealAvailability() }
    func question(forKey key: String) -> Question? { engine.question(forKey: key) }
    func stats(todayOnly: Bool) -> StatsSnapshot { engine.stats(todayOnly: todayOnly) }
    func forecast() -> Forecast { engine.forecast() }
    func summary() -> PeriodSummary? { engine.summary() }
    func isFavorite(_ key: String) -> Bool { engine.isFavorite(key) }
    func dailyGoalProgress() -> DailyGoalProgress? { engine.dailyGoalProgress() }
    func studyStreak() -> Int { engine.studyStreak() }
    func readiness() -> [SubjectReadiness] { engine.readiness() }
    func weeklySummary() -> WeeklySummary { engine.weeklySummary() }
    func dailyPlan() -> DailyPlan? { engine.dailyPlan() }
    func lessonReport(lessonKey: String) -> LessonReport? { engine.lessonReport(lessonKey: lessonKey) }
    func lessonSecondsSpent(lessonKey: String) -> Double { engine.lessonSecondsSpent(lessonKey: lessonKey) }
    func questions(for lessonKey: String) -> [Question] { engine.questions(for: lessonKey) }

    private var answerCache: [String: AnswerEntry] = [:]
    func correctAnswer(forKey key: String) -> AnswerEntry? {
        if mode == .local { return engine.correctAnswer(forKey: key) }
        if let a = answerCache[key] { return a }
        guard case .answer(let a)? = try? send(.correctAnswer(key: key)) else { return nil }
        if let a { answerCache[key] = a }
        return a
    }

    func isSessionValid(_ token: String) -> Bool {
        if mode == .local { return engine.isSessionValid(token) }
        guard case .bool(let b)? = try? send(.isSessionValid(token)) else { return false }
        return b
    }

    // MARK: - التغييرات

    func reportActivity(_ kind: StateEngine.ActivityKind = .input) {
        if mode == .local { engine.reportActivity(kind) } else { _ = try? send(.reportActivity(kind)) }
    }

    func reportPage(lessonKey: String?, index: Int?) {
        if mode == .local { engine.reportPage(lessonKey: lessonKey, index: index) } else { _ = try? send(.reportPage(lessonKey: lessonKey, index: index)) }
    }

    func markLastMinuteWarned() {
        if mode == .local { engine.markLastMinuteWarned() } else { _ = try? send(.markLastMinuteWarned) }
    }

    func setPin(_ pin: String) throws {
        if mode == .local { try engine.setPin(pin) } else { try send(.setPin(pin)) }
    }

    func createEmergencySecret() throws -> (secret: String, url: String) {
        if mode == .local { return try engine.createEmergencySecret() }
        guard case .secret(let s, let u) = try send(.createEmergencySecret) else { throw EngineError.notAllowedNow }
        return (s, u)
    }

    func confirmEmergencyCode(_ code: String) -> Bool {
        if mode == .local { return engine.confirmEmergencyCode(code) }
        guard case .bool(let b)? = try? send(.confirmEmergencyCode(code)) else { return false }
        return b
    }

    func startPeriod(_ config: PeriodConfig) throws {
        if mode == .local { try engine.startPeriod(config) } else { try send(.startPeriod(config)) }
    }

    func beginTest(lessonKey: String) throws -> TestPaper {
        if mode == .local { return try engine.beginTest(lessonKey: lessonKey) }
        guard case .paper(let p) = try send(.beginTest(lessonKey: lessonKey)) else { throw EngineError.notAllowedNow }
        return p
    }

    func beginReview(all: Bool) throws -> TestPaper {
        if mode == .local { return try engine.beginReview(all: all) }
        guard case .paper(let p) = try send(.beginReview(all: all)) else { throw EngineError.notAllowedNow }
        return p
    }

    func checkAnswer(key: String, answer: AnswerValue) throws -> CheckedAnswer {
        if mode == .local { return try engine.checkAnswer(key: key, answer: answer) }
        guard case .checked(let c) = try send(.checkAnswer(key: key, answer: answer)) else { throw EngineError.notAllowedNow }
        return c
    }

    func submitTest(answers: [String: AnswerValue]) throws -> TestResult {
        if mode == .local { return try engine.submitTest(answers: answers) }
        guard case .result(let r) = try send(.submitTest(answers)) else { throw EngineError.notAllowedNow }
        return r
    }

    func abandonTest() {
        if mode == .local { engine.abandonTest() } else { _ = try? send(.abandonTest) }
    }

    func markLessonDone(lessonKey: String) throws {
        if mode == .local { try engine.markLessonDone(lessonKey: lessonKey) } else { try send(.markLessonDone(lessonKey: lessonKey)) }
    }

    func reportQuestion(key: String, reason: ReportReason, note: String) {
        if mode == .local { engine.reportQuestion(key: key, reason: reason, note: note) }
        else { _ = try? send(.reportQuestion(key: key, reason: reason, note: note)) }
    }

    func startMeal() throws {
        if mode == .local { try engine.startMeal() } else { try send(.startMeal) }
    }

    func endAwayEarly() throws {
        if mode == .local { try engine.endAwayEarly() } else { try send(.endAwayEarly) }
    }

    func authorize(pin: String) -> AuthResult {
        if mode == .local { return engine.authorize(pin: pin) }
        guard case .auth(let r)? = try? send(.authorizePin(pin)) else { return .wrong(remaining: engine.pinAttemptsRemaining) }
        return r
    }

    func authorize(emergencyCode code: String) -> AuthResult {
        if mode == .local { return engine.authorize(emergencyCode: code) }
        guard case .auth(let r)? = try? send(.authorizeCode(code)) else { return .invalidCode }
        return r
    }

    func pause(token: String, minutes: Double) throws {
        if mode == .local { try engine.pause(token: token, minutes: minutes) } else { try send(.pause(token: token, minutes: minutes)) }
    }

    func resume(token: String) throws {
        if mode == .local { try engine.resume(token: token) } else { try send(.resume(token: token)) }
    }

    func endPeriod(token: String) throws {
        if mode == .local { try engine.endPeriod(token: token) } else { try send(.endPeriod(token: token)) }
    }

    func setExempt(token: String, changes: [String: Bool]) throws {
        if mode == .local { try engine.setExempt(token: token, changes: changes) } else { try send(.setExempt(token: token, changes: changes)) }
    }

    func changePin(token: String, newPin: String) throws {
        if mode == .local { try engine.changePin(token: token, newPin: newPin) } else { try send(.changePin(token: token, newPin: newPin)) }
    }

    func setQuestionExcluded(token: String, reportId: String, excluded: Bool) throws {
        if mode == .local { try engine.setQuestionExcluded(token: token, reportId: reportId, excluded: excluded) }
        else { try send(.setQuestionExcluded(token: token, reportId: reportId, excluded: excluded)) }
    }

    func toggleFavorite(_ key: String) throws {
        if mode == .local { try engine.toggleFavorite(key) } else { try send(.toggleFavorite(key: key)) }
    }

    func beginPractice(subjects: [String], count: Int) throws -> TestPaper {
        if mode == .local { return try engine.beginPractice(subjects: subjects, count: count) }
        guard case .paper(let p) = try send(.beginPractice(subjects: subjects, count: count)) else { throw EngineError.notAllowedNow }
        return p
    }

    func lessonStrengths() -> [LessonStrength] { engine.lessonStrengths() }
    var isCountingPaused: Bool { engine.isCountingPaused }

    func confirmPresence() { if mode == .local { engine.confirmPresence() } else { _ = try? send(.confirmPresence) } }
    func stopStudying() throws { if mode == .local { try engine.stopStudying() } else { try send(.stopStudying) } }
    func resumeStudying() { if mode == .local { engine.resumeStudying() } else { _ = try? send(.resumeStudying) } }
    func setScreenOff(_ off: Bool) { if mode == .local { engine.setScreenOff(off) } else { _ = try? send(.setScreenOff(off)) } }
    func markCarryOverSeen() { if mode == .local { engine.markCarryOverSeen() } else { _ = try? send(.markCarryOverSeen) } }

    var canPostponeBreak: Bool { engine.canPostponeBreak }
    var catalogSettings: StudySettings { engine.catalog.settings }
    func postponeBreak() throws { if mode == .local { try engine.postponeBreak() } else { try send(.postponeBreak) } }
    var breakBank: TimeInterval { engine.breakBank }
    var canFinishPrayer: Bool { engine.canFinishPrayer }
    func takeBankBreak(minutes: Double) throws { if mode == .local { try engine.takeBankBreak(minutes: minutes) } else { try send(.takeBankBreak(minutes: minutes)) } }
    var canUndoMeal: Bool { engine.canUndoMeal }
    var isBreakOfferPending: Bool { engine.isBreakOfferPending }
    var breakOfferRemaining: TimeInterval? { engine.breakOfferRemaining }
    func answerBreakOffer(takeNow: Bool) throws {
        if mode == .local { try engine.answerBreakOffer(takeNow: takeNow) } else { try send(.answerBreakOffer(takeNow: takeNow)) }
    }
    var canExtendBreak: Bool { engine.canExtendBreak }
    func extendBreak(minutes: Double) throws {
        if mode == .local { try engine.extendBreak(minutes: minutes) } else { try send(.extendBreak(minutes: minutes)) }
    }
    func undoMeal() throws { if mode == .local { try engine.undoMeal() } else { try send(.undoMeal) } }
    func restoreMeal(token: String) throws {
        if mode == .local { try engine.restoreMeal(token: token) } else { try send(.restoreMeal(token: token)) }
    }
    func finishPrayer() throws { if mode == .local { try engine.finishPrayer() } else { try send(.finishPrayer) } }

    func setPrefs(_ p: StudyPrefs, token: String?) throws {
        if mode == .local { try engine.setPrefs(p, token: token) } else { try send(.setPrefs(p, token: token)) }
    }

    func setDailyGoal(_ goal: DailyGoal?) throws {
        if mode == .local { try engine.setDailyGoal(goal) } else { try send(.setDailyGoal(goal)) }
    }

    func newPeriod() throws {
        if mode == .local { try engine.newPeriod() } else { try send(.newPeriod) }
    }

    // MARK: - التحديث التلقائي (الحارس هو اللي يحدّث)

    func updateStatus() -> UpdateStatus {
        if mode == .remote, case .update(let s)? = try? send(.updateStatus) { return s }
        return localUpdateStatus
    }

    func checkForUpdates() -> UpdateStatus {
        if mode == .remote, case .update(let s)? = try? send(.checkForUpdates) { return s }
        return localUpdateStatus
    }

    func setUpdateToken(token: String, githubToken: String) throws -> UpdateStatus {
        guard mode == .remote else { return localUpdateStatus }
        guard case .update(let s) = try send(.setUpdateToken(token: token, githubToken: githubToken)) else { throw EngineError.notAllowedNow }
        return s
    }

    private var localUpdateStatus: UpdateStatus {
        let info = Bundle.main.infoDictionary
        return UpdateStatus(installedVersion: info?["CFBundleShortVersionString"] as? String ?? "؟",
                            installedBuild: Int(info?["CFBundleVersion"] as? String ?? "") ?? 0,
                            enabled: false,
                            message: mode == .local ? "نسخة التطوير ما تتحدث تلقائياً." : "الحارس ما رد.")
    }

    // MARK: - نسخة التطوير بس (محلي)

    #if DEBUG
    func devAddStudySeconds(_ s: TimeInterval) { if mode == .local { engine.devAddStudySeconds(s) } }
    func devCurrentEmergencyCode() -> String? { mode == .local ? engine.devCurrentEmergencyCode() : nil }
    #endif
}

import XCTest
@testable import StateCore

final class CryptoTests: XCTestCase {
    func testSHA1() {
        XCTAssertEqual(Hash.hex(Hash.sha1(Array("abc".utf8))), "a9993e364706816aba3e25717850c26c9cd0d89d")
        XCTAssertEqual(Hash.hex(Hash.sha1([])), "da39a3ee5e6b4b0d3255bfef95601890afd80709")
    }

    func testSHA256() {
        XCTAssertEqual(Hash.hex(Hash.sha256(Array("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let long = Array(String(repeating: "a", count: 1000).utf8)
        XCTAssertEqual(Hash.sha256(long).count, 32)
    }

    func testTOTPRFC6238() {
        // RFC 6238 الملحق B (SHA1): الوقت ٥٩ ثانية = 94287082، وآخر ٦ أرقام 287082.
        let secret = Array("12345678901234567890".utf8)
        XCTAssertEqual(TOTP.code(secret: secret, counter: TOTP.counter(at: Date(timeIntervalSince1970: 59))), "287082")
        XCTAssertEqual(TOTP.code(secret: secret, counter: TOTP.counter(at: Date(timeIntervalSince1970: 1111111109))), "081804")
    }

    func testBase32RoundTrip() {
        let b = Hash.randomBytes(20)
        XCTAssertEqual(Base32.decode(Base32.encode(b)), b)
        XCTAssertEqual(Base32.encode(Array("foobar".utf8)), "MZXW6YTBOI")
    }
}

final class EngineTests: XCTestCase {
    var clock: ManualClock!
    var engine: StateEngine!

    static func catalog(hasTests: Bool = true, prayers: Bool = false) -> ContentCatalog {
        let lessons = (1...3).map { Lesson(id: "l\($0)", title: "درس \($0)", ranges: [PageRange(file: "f", from: 1, to: 2)]) }
        let s1 = Subject(id: "phy", name: "فيزياء", hasTests: true, files: [ContentFile(id: "f", pdf: "x.pdf")],
                         units: [Unit(id: "u1", title: "وحدة", lessons: lessons)])
        let s2 = Subject(id: "read", name: "قراءة", hasTests: false, files: [ContentFile(id: "f", pdf: "y.pdf")],
                         units: [Unit(id: "u1", title: "وحدة", lessons: [Lesson(id: "r1", title: "نص", ranges: [PageRange(file: "f", from: 1, to: 2)])])])
        var settings = StudySettings()
        settings.prayerLockEnabled = prayers
        return ContentCatalog(subjects: [s1, s2], settings: settings)
    }

    static func questions(_ lessonKey: String) -> [Question] {
        (1...10).map { Question(id: "q\($0)", type: .mcq, text: "سؤال \($0)", choices: [Choice(id: "a", text: "أ"), Choice(id: "b", text: "ب")]) }
    }

    static var answers: AnswerPack {
        var p: AnswerPack = [:]
        for l in ["phy/l1", "phy/l2", "phy/l3"] {
            p[l] = Dictionary(uniqueKeysWithValues: (1...10).map { ("q\($0)", AnswerEntry(answer: .choice("a"), explanation: "شرح")) })
        }
        return p
    }

    override func setUp() {
        clock = ManualClock()
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: MemoryStateStore(),
                             questions: Self.questions)
        engine.oneTimeGrants = []
    }

    func start(lessons: [String] = ["phy/l1", "phy/l2", "phy/l3", "read/r1"]) throws {
        try engine.setPin("123456")
        let s = try engine.createEmergencySecret()
        let code = TOTP.code(secret: Base32.decode(s.secret)!, counter: TOTP.counter(at: engine.now))
        XCTAssertTrue(engine.confirmEmergencyCode(code))
        try engine.startPeriod(PeriodConfig(start: engine.now, deadline: engine.now.addingTimeInterval(30 * 86400), lessons: lessons))
    }

    func run(seconds: Int, active: Bool = true) {
        for _ in 0..<seconds {
            clock.advance(1)
            engine.tick()
            if active { engine.reportActivity() }
        }
    }

    func answers(_ paper: TestPaper, correct: Int) -> [String: AnswerValue] {
        var a: [String: AnswerValue] = [:]
        for (i, q) in paper.questions.enumerated() { a[q.key] = i < correct ? .choice("a") : .choice("b") }
        return a
    }

    func testStartRequiresPinAndCode() {
        XCTAssertThrowsError(try engine.startPeriod(PeriodConfig(start: engine.now, deadline: engine.now.addingTimeInterval(86400), lessons: ["phy/l1"])))
        XCTAssertThrowsError(try engine.setPin("12345"))
    }

    func testBreakAfterFiftyMinutesAndThirdIsLong() throws {
        try start()
        XCTAssertEqual(engine.state.phase, .studying)
        run(seconds: 50 * 60)
        XCTAssertTrue(engine.isBreakOfferPending, "يسأل أول")
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertEqual(engine.state.phase, .shortBreak)
        run(seconds: 10 * 60, active: false)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 0, accuracy: 2)
        run(seconds: 50 * 60)
        XCTAssertTrue(engine.isBreakOfferPending)
        // ما جاوب: يبدأ البريك لحاله بعد دقيقتين.
        run(seconds: Int(StateEngine.breakOfferSeconds) + 1)
        XCTAssertEqual(engine.state.phase, .shortBreak)
        XCTAssertNil(engine.state.breakOfferAt)
        try engine.endAwayEarly()
        run(seconds: 50 * 60)
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertEqual(engine.state.phase, .longBreak)
    }

    func testIdleStopsBreakCounter() throws {
        try start()
        run(seconds: 60)
        run(seconds: 40 * 60, active: false)
        // ١٠ دقائق بدون استجابة: يطلع السؤال ويوقف العداد
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 11 * 60, accuracy: 3)
        XCTAssertTrue(engine.isIdleForBreak)
        XCTAssertNotNil(engine.state.idlePromptAt)
    }

    func testBreakWaitsForTestSubmission() throws {
        try start()
        run(seconds: 49 * 60)
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        run(seconds: 3 * 60)
        XCTAssertEqual(engine.state.phase, .testing)
        XCTAssertTrue(engine.state.breakDue)
        let r = try engine.submitTest(answers: answers(paper, correct: 10))
        XCTAssertFalse(r.breakStarted, "بعد الاختبار يسأل أول")
        XCTAssertTrue(engine.isBreakOfferPending)
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertEqual(engine.state.phase, .shortBreak)
    }

    func testPassNeedsMoreThanEighty() throws {
        try start()
        var paper = try engine.beginTest(lessonKey: "phy/l1")
        var r = try engine.submitTest(answers: answers(paper, correct: 8))
        XCTAssertFalse(r.passed)
        XCTAssertEqual(r.wrong.count, 2)
        XCTAssertEqual(engine.state.mistakes.count, 2)
        paper = try engine.beginTest(lessonKey: "phy/l1")
        r = try engine.submitTest(answers: answers(paper, correct: 9))
        XCTAssertTrue(r.passed)
        XCTAssertEqual(engine.state.progress["phy/l1"]?.status, .passed)
        // الإعادة ما تلغي النجاح
        paper = try engine.beginTest(lessonKey: "phy/l1")
        r = try engine.submitTest(answers: answers(paper, correct: 0))
        XCTAssertTrue(r.wasAlreadyPassed)
        XCTAssertEqual(engine.state.progress["phy/l1"]?.status, .passed)
        XCTAssertEqual(engine.state.progress["phy/l1"]?.bestScore ?? 0, 90, accuracy: 0.01)
    }

    func testMealRules() throws {
        try start()
        guard case .available(let n) = engine.mealAvailability() else { return XCTFail() }
        XCTAssertEqual(n, 2)
        try engine.startMeal()
        XCTAssertEqual(engine.state.phase, .meal)
        try engine.endAwayEarly()
        if case .waitUntil = engine.mealAvailability() {} else { XCTFail("لازم ٣ ساعات بين الوجبتين") }
        clock.advance(3 * 3600); engine.tick(); engine.reportActivity()
        try engine.startMeal()
        run(seconds: 30 * 60, active: false)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.mealAvailability(), .noneLeftToday)
    }

    func testNoTestSubjectNeedsFortySecondsPerPage() throws {
        try start()
        XCTAssertThrowsError(try engine.markLessonDone(lessonKey: "read/r1"))
        engine.reportPage(lessonKey: "read/r1", index: 0)
        run(seconds: 41)
        XCTAssertEqual(engine.pagesRemaining(lessonKey: "read/r1"), 1)
        engine.reportPage(lessonKey: "read/r1", index: 1)
        run(seconds: 41)
        XCTAssertEqual(engine.pagesRemaining(lessonKey: "read/r1"), 0)
        try engine.markLessonDone(lessonKey: "read/r1")
        XCTAssertEqual(engine.state.progress["read/r1"]?.status, .done)
    }

    func testPinLockoutAndEmergencyCode() throws {
        try start()
        for _ in 0..<4 { if case .wrong = engine.authorize(pin: "000000") {} else { XCTFail() } }
        guard case .locked(let until) = engine.authorize(pin: "000000") else { return XCTFail() }
        XCTAssertEqual(until.timeIntervalSince(engine.now), 15 * 60, accuracy: 1)
        if case .locked = engine.authorize(pin: "123456") {} else { XCTFail("الرقم الصح ما يشتغل وقت الإقفال") }
        let code = engine.devCurrentEmergencyCode()!
        // نفس الكود اللي استخدم وقت الإعداد ما يشتغل مرة ثانية
        clock.advance(31); engine.tick()
        let fresh = engine.devCurrentEmergencyCode()!
        guard case .ok(let token, true) = engine.authorize(emergencyCode: fresh) else { return XCTFail() }
        XCTAssertEqual(engine.authorize(emergencyCode: fresh), .invalidCode)
        XCTAssertThrowsError(try engine.changePin(token: token, newPin: "999999"))
        try engine.pause(token: token, minutes: 15)
        XCTAssertEqual(engine.state.phase, .paused)
        _ = code
    }

    func testPauseAndResume() throws {
        try start()
        run(seconds: 10 * 60)
        guard case .ok(let t, false) = engine.authorize(pin: "123456") else { return XCTFail() }
        try engine.pause(token: t, minutes: 60)
        run(seconds: 30 * 60, active: false)
        XCTAssertEqual(engine.state.phase, .paused)
        XCTAssertThrowsError(try engine.resume(token: t), "الجلسة تنتهي بعد دقيقتين")
        guard case .ok(let t2, _) = engine.authorize(pin: "123456") else { return XCTFail() }
        try engine.resume(token: t2)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 10 * 60, accuracy: 3)
    }

    func testDeadlineFinishes() throws {
        try start()
        clock.powerOff(for: 31 * 86400)
        engine.tick()
        XCTAssertEqual(engine.state.phase, .finished)
        XCTAssertEqual(engine.state.finishReason, .deadlineReached)
    }

    func testAllLessonsDoneFinishes() throws {
        try start(lessons: ["phy/l1"])
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        let r = try engine.submitTest(answers: answers(paper, correct: 10))
        XCTAssertTrue(r.finishedPeriod)
        XCTAssertEqual(engine.state.finishReason, .allLessonsDone)
    }

    func testExemptAndGuardianEnd() throws {
        try start(lessons: ["phy/l1", "phy/l2"])
        guard case .ok(let t, _) = engine.authorize(pin: "123456") else { return XCTFail() }
        try engine.setExempt(token: t, changes: ["phy/l1": true])
        XCTAssertEqual(engine.state.progress["phy/l1"]?.status, .exempt)
        try engine.setExempt(token: t, changes: ["phy/l1": false])
        XCTAssertEqual(engine.state.progress["phy/l1"]?.status, .notStarted)
        try engine.endPeriod(token: t)
        XCTAssertEqual(engine.state.finishReason, .guardianEnded)
    }

    func testSessionExpires() throws {
        try start()
        guard case .ok(let t, _) = engine.authorize(pin: "123456") else { return XCTFail() }
        clock.advance(121); engine.tick()
        XCTAssertThrowsError(try engine.pause(token: t, minutes: 10))
    }

    func testSpacedReview() throws {
        try start()
        var paper = try engine.beginTest(lessonKey: "phy/l1")
        _ = try engine.submitTest(answers: answers(paper, correct: 9))
        XCTAssertEqual(engine.state.mistakes.count, 1)
        XCTAssertTrue(engine.dueMistakes.isEmpty)
        XCTAssertThrowsError(try engine.beginReview(all: false))
        for days in [1.0, 3.0, 7.0] {
            clock.advance(days * 86400 + 60); engine.tick(); engine.reportActivity()
            if engine.state.phase != .studying {
                // البريك أو موعد النهاية
                if engine.state.phase.isAway { try? engine.endAwayEarly() }
            }
            paper = try engine.beginReview(all: false)
            XCTAssertEqual(paper.questions.count, 1)
            _ = try engine.submitTest(answers: answers(paper, correct: 1))
        }
        XCTAssertTrue(engine.state.mistakes.isEmpty)
    }

    func testClockGoingBackIsIgnored() throws {
        try start()
        run(seconds: 40)
        let before = engine.now
        clock.wallNow = clock.wallNow.addingTimeInterval(-3 * 3600)
        clock.continuousSeconds += 1
        engine.tick()
        XCTAssertGreaterThanOrEqual(engine.now, before)
        XCTAssertEqual(engine.state.events.last?.kind, .clockTamper)
    }

    func testBreakRunsWhilePoweredOff() throws {
        try start()
        run(seconds: 50 * 60)
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertEqual(engine.state.phase, .shortBreak)
        clock.powerOff(for: 15 * 60)
        engine.tick()
        XCTAssertEqual(engine.state.phase, .studying)
    }

    func testPersistenceRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = FileStateStore(directory: dir)
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store, questions: Self.questions)
        engine.oneTimeGrants = []
        try start()
        run(seconds: 5 * 60)
        engine.save()
        let again = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store, questions: Self.questions)
        XCTAssertEqual(again.state.phase, .studying)
        XCTAssertEqual(again.state.studySecondsSinceBreak, engine.state.studySecondsSinceBreak, accuracy: 1)
    }

    func testStatsAndForecast() throws {
        try start()
        run(seconds: 30 * 60)
        let s = engine.stats(todayOnly: true)
        XCTAssertGreaterThan(s.studySeconds, 25 * 60)
        XCTAssertEqual(engine.forecast(), .notEnoughData)
    }

    // MARK: - الميزات الجديدة

    func testFavoritesToggleAndValidate() throws {
        try start()
        XCTAssertTrue(try engine.toggleFavorite("phy/l1#q1"))
        XCTAssertTrue(engine.isFavorite("phy/l1#q1"))
        XCTAssertTrue(try engine.toggleFavorite(FavoriteKey.page("phy/l2", 1)))
        XCTAssertFalse(try engine.toggleFavorite("phy/l1#q1"))
        XCTAssertFalse(engine.isFavorite("phy/l1#q1"))
        XCTAssertThrowsError(try engine.toggleFavorite("phy/l1#nope"))
        XCTAssertThrowsError(try engine.toggleFavorite("phy/l9@0"))
        XCTAssertThrowsError(try engine.toggleFavorite(FavoriteKey.page("phy/l2", 5)))
        XCTAssertEqual(engine.state.favorites ?? [], ["phy/l2@1"])
        XCTAssertEqual(FavoriteKey.splitPage("phy/l2@1")?.index, 1)
        XCTAssertNil(FavoriteKey.splitPage("phy/l2#q1"))
    }

    func testOldStateWithoutNewFieldsStillDecodes() throws {
        try start()
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(engine.state)) as! [String: Any]
        json["favorites"] = nil; json["dailyGoal"] = nil; json["lastLessonKey"] = nil
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(CoreState.self, from: data)
        XCTAssertNil(decoded.favorites)
        XCTAssertEqual(decoded.phase, .studying)
    }

    func testLastLessonSurvivesLeavingTheLesson() throws {
        try start()
        engine.reportPage(lessonKey: "phy/l2", index: 1)
        engine.reportPage(lessonKey: nil, index: nil)
        XCTAssertNil(engine.state.currentLesson)
        XCTAssertEqual(engine.state.lastLessonKey, "phy/l2")
        XCTAssertEqual(engine.state.progress["phy/l2"]?.lastPage, 1)
    }

    func testDailyGoalLessonsAndMinutes() throws {
        try start()
        XCTAssertThrowsError(try engine.setDailyGoal(DailyGoal(kind: .lessons, target: 0)))
        XCTAssertThrowsError(try engine.setDailyGoal(DailyGoal(kind: .minutes, target: 5)))
        try engine.setDailyGoal(DailyGoal(kind: .lessons, target: 2))
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        _ = try engine.submitTest(answers: answers(paper, correct: 10))
        var g = try XCTUnwrap(engine.dailyGoalProgress())
        XCTAssertEqual(g.done, 1)
        XCTAssertFalse(g.achieved)
        try engine.setDailyGoal(DailyGoal(kind: .minutes, target: 15))
        engine.reportPage(lessonKey: "phy/l2", index: 0)
        run(seconds: 20 * 60)
        g = try XCTUnwrap(engine.dailyGoalProgress())
        XCTAssertTrue(g.achieved)
        try engine.setDailyGoal(nil)
        XCTAssertNil(engine.dailyGoalProgress())
    }

    func testStreakCountsConsecutiveDays() throws {
        try start()
        let tz = engine.state.period!.timeZone
        let ds = engine.settings.dayStartOffsetSeconds
        func key(_ i: Int) -> String { DayMath.dayKey(engine.now.addingTimeInterval(-Double(i) * 86400), timeZone: tz, dayStart: ds) }
        var st = engine.state
        st.studyByDay[key(1)] = 3600
        st.studyByDay[key(2)] = 3600
        st.studyByDay[key(4)] = 3600
        engine.adopt(st, now: engine.now)
        // اليوم ما وصل الحد: السلسلة من أمس.
        XCTAssertEqual(engine.studyStreak(), 2)
        st.studyByDay[key(0)] = 3600
        engine.adopt(st, now: engine.now)
        XCTAssertEqual(engine.studyStreak(), 3)
    }

    func testReadinessAndPlanAndWeekly() throws {
        try start()
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        _ = try engine.submitTest(answers: answers(paper, correct: 10))
        let r = engine.readiness()
        XCTAssertEqual(r.map(\.subjectId), ["phy", "read"])
        XCTAssertGreaterThan(r[0].percent, r[1].percent)
        XCTAssertEqual(r[0].averageScore ?? 0, 100, accuracy: 0.1)
        let plan = try XCTUnwrap(engine.dailyPlan())
        XCTAssertEqual(plan.remaining, 3)
        XCTAssertEqual(plan.doneToday, 1)
        XCTAssertGreaterThanOrEqual(plan.lessonsPerDay, 1)
        XCTAssertEqual(Set(plan.today).count, plan.today.count)
        XCTAssertFalse(plan.today.contains("phy/l1"))
        let w = engine.weeklySummary()
        XCTAssertEqual(w.lessonsDone, 1)
        XCTAssertEqual(w.tests, 1)
    }

    func testPlanSpreadsAcrossSubjects() throws {
        try start()
        var st = engine.state
        let todayStart = DayMath.nextDayStart(after: engine.now, timeZone: st.period!.timeZone,
                                              dayStart: engine.settings.dayStartOffsetSeconds).addingTimeInterval(-86400)
        st.period!.deadline = todayStart.addingTimeInterval(1.5 * 86400)
        engine.adopt(st, now: engine.now)
        let plan = try XCTUnwrap(engine.dailyPlan())
        XCTAssertEqual(plan.daysLeft, 2)
        XCTAssertEqual(plan.today.count, 2)
        XCTAssertEqual(Set(plan.today.map(LessonKey.subjectId)).count, 2)
    }

    func guardianToken() throws -> String {
        guard case .ok(let t, _) = engine.authorize(pin: "123456") else { throw EngineError.unauthorized }
        return t
    }

    func testOnlyGuardianCanChangeBreaksAndRestDays() throws {
        try start()
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(shortBreakMinutes: 12)))
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(offWeekdays: [6])))
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(shortBreakMinutes: 12), token: "fake"))
        let t = try guardianToken()
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(shortBreakMinutes: 90), token: t))
        try engine.setPrefs(StudyPrefs(studyMinutes: 60, shortBreakMinutes: 12), token: t)
        XCTAssertEqual(engine.settings.studyMinutes, 60)
        XCTAssertEqual(engine.settings.shortBreakMinutes, 12)
        XCTAssertEqual(engine.breakThreshold, 60 * 60)
        try engine.setPrefs(StudyPrefs.preset(.deep), token: t)
        XCTAssertEqual(engine.settings.studyMinutes, 180)
        XCTAssertEqual(StudyPrefs.preset(.deep).mode, .deep)
    }

    func testPostponedBreakGoesToTheBankAndCanBeTakenLater() throws {
        try start()
        engine.reportActivity()
        let threshold = engine.breakThreshold
        XCTAssertFalse(engine.canPostponeBreak)
        run(seconds: Int(threshold) - 4 * 60)
        XCTAssertTrue(engine.canPostponeBreak)
        try engine.postponeBreak()
        XCTAssertEqual(engine.breakBank, engine.settings.shortBreakMinutes * 60, accuracy: 1)
        XCTAssertEqual(engine.breakRemaining, threshold, accuracy: 2)
        // بريك من الرصيد بعد شوي، وبعده العداد يكمل من حيث وقف.
        run(seconds: 10 * 60)
        let before = engine.state.studySecondsSinceBreak
        try engine.takeBankBreak(minutes: 6)
        XCTAssertTrue(engine.state.phase.isAway)
        XCTAssertEqual(engine.breakBank, 4 * 60, accuracy: 1)
        run(seconds: 6 * 60 + 2, active: false)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, before, accuracy: 3)
        XCTAssertThrowsError(try engine.takeBankBreak(minutes: 10), "أكثر من الرصيد")
        // رجعت بدري من بريك الرصيد: الباقي يرجع.
        try engine.takeBankBreak(minutes: 4)
        run(seconds: 60, active: false)
        try engine.endAwayEarly()
        XCTAssertEqual(engine.breakBank, 3 * 60, accuracy: 3)
    }

    func testMealPressedByMistakeCanBeUndoneOrRestored() throws {
        try start()
        engine.reportActivity()
        try engine.startMeal()
        XCTAssertEqual(engine.state.mealsToday.count, 1)
        XCTAssertTrue(engine.canUndoMeal)
        run(seconds: 60, active: false)
        try engine.undoMeal()
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertTrue(engine.state.mealsToday.isEmpty)
        // بعد 3 دقايق ما ينفع التراجع، بس الشخص الثاني يقدر يرجّعها.
        try engine.startMeal()
        run(seconds: 4 * 60, active: false)
        XCTAssertFalse(engine.canUndoMeal)
        XCTAssertThrowsError(try engine.undoMeal())
        XCTAssertThrowsError(try engine.restoreMeal(token: "fake"))
        try engine.restoreMeal(token: try guardianToken())
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertTrue(engine.state.mealsToday.isEmpty)
    }

    func testStudentBreakRatioCap() throws {
        try start()
        try engine.setPrefs(StudyPrefs.preset(.quick))
        XCTAssertEqual(engine.settings.studyMinutes, 25)
        try engine.setPrefs(StudyPrefs.preset(.deep))
        XCTAssertEqual(engine.settings.studyMinutes, 180)
        try engine.setPrefs(StudyPrefs.preset(.normal))
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(studyMinutes: 25, shortBreakMinutes: 6, longBreakMinutes: 6, longBreakEvery: 1)))
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(studyMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 30, longBreakEvery: 2)))
        try engine.setPrefs(StudyPrefs(studyMinutes: 50, shortBreakMinutes: 8, longBreakMinutes: 12, longBreakEvery: 2))
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(offWeekdays: [6])), "أيام الراحة للشخص الثاني")
    }

    func testPrayerTimesRiyadhAreSane() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = PrayerTimes.riyadhZone
        let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12))!
        let t = PrayerTimes.times(on: day)
        func hm(_ p: Prayer) -> Double { let c = cal.dateComponents([.hour, .minute], from: t[p]!); return Double(c.hour!) + Double(c.minute!) / 60 }
        XCTAssertEqual(hm(.fajr), 5.0, accuracy: 0.25)
        XCTAssertEqual(hm(.dhuhr), 11.78, accuracy: 0.2)
        XCTAssertEqual(hm(.asr), 14.75, accuracy: 0.25)
        XCTAssertEqual(hm(.maghrib), 17.1, accuracy: 0.2)
        XCTAssertEqual(hm(.isha), 18.6, accuracy: 0.2)
    }

    func testPrayerLockStopsCountingAndEnds() throws {
        engine = StateEngine(catalog: Self.catalog(prayers: true), answers: Self.answers, clock: clock, store: MemoryStateStore(),
                             questions: Self.questions)
        engine.oneTimeGrants = []
        try start()
        let dhuhr = try XCTUnwrap(PrayerTimes.times(on: engine.now)[.dhuhr])
        let gap = dhuhr.timeIntervalSince(engine.now) + 10 * 60 + 5
        XCTAssertGreaterThan(gap, 0)
        // نوصل لوقت القفل والشاشة شغالة (نسوي بريكات عادية في الطريق).
        clock.advance(gap - 2)
        engine.tick()
        if engine.state.phase.isAway { try engine.endAwayEarly() }
        run(seconds: 5)
        let lock = try XCTUnwrap(engine.state.prayerLock)
        XCTAssertEqual(lock.prayer, "dhuhr")
        XCTAssertFalse(engine.canFinishPrayer)
        let studied = engine.state.studySecondsSinceBreak
        run(seconds: 60)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, studied, accuracy: 1, "ما فيه حسبان وقت الصلاة")
        run(seconds: 7 * 60)
        XCTAssertTrue(engine.canFinishPrayer)
        try engine.finishPrayer()
        XCTAssertNil(engine.state.prayerLock)
        run(seconds: 30 * 60)
        XCTAssertNil(engine.state.prayerLock, "نفس الصلاة ما تنقفل مرتين")
    }

    func testOffDayAndReviewDateShapeThePlan() throws {
        try start()
        var st = engine.state
        let tz = st.period!.timeZone
        let todayStart = DayMath.nextDayStart(after: engine.now, timeZone: tz,
                                              dayStart: engine.settings.dayStartOffsetSeconds).addingTimeInterval(-86400)
        st.period!.deadline = todayStart.addingTimeInterval(10 * 86400)
        engine.adopt(st, now: engine.now)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let today = cal.component(.weekday, from: todayStart.addingTimeInterval(12 * 3600))
        try engine.setPrefs(StudyPrefs(offWeekdays: [today]), token: guardianToken())
        let off = try XCTUnwrap(engine.dailyPlan())
        XCTAssertTrue(off.isOffDay)
        XCTAssertTrue(off.today.isEmpty)
        XCTAssertEqual(off.daysLeft, 8)
        // المراجعة بعد يومين: الدروس كلها لازم تخلص في يوم المذاكرة الباقي.
        try engine.setPrefs(StudyPrefs(offWeekdays: [today], reviewFrom: todayStart.addingTimeInterval(2 * 86400)), token: guardianToken())
        let plan = try XCTUnwrap(engine.dailyPlan())
        XCTAssertEqual(plan.daysLeft, 1)
        XCTAssertEqual(plan.lessonsPerDay, 0)
        try engine.setPrefs(StudyPrefs(reviewFrom: todayStart.addingTimeInterval(2 * 86400)), token: guardianToken())
        let plan2 = try XCTUnwrap(engine.dailyPlan())
        XCTAssertEqual(plan2.daysLeft, 2)
        XCTAssertEqual(plan2.lessonsPerDay, 2)
        XCTAssertThrowsError(try engine.setPrefs(StudyPrefs(reviewFrom: todayStart.addingTimeInterval(30 * 86400)), token: guardianToken()))
    }

    func testLessonReport() throws {
        try start()
        engine.reportPage(lessonKey: "read/r1", index: 0)
        run(seconds: 90)
        engine.reportPage(lessonKey: "read/r1", index: 1)
        run(seconds: 90)
        let rep = try XCTUnwrap(engine.lessonReport(lessonKey: "read/r1"))
        XCTAssertEqual(rep.pageCount, 2)
        XCTAssertEqual(rep.pagesRead, 2)
        XCTAssertEqual(rep.rating, .thorough)
    }

    func testArabicSearchIgnoresDiacriticsAndHamza() {
        XCTAssertEqual(ArabicSearch.normalize("الإِحْصَاءُ"), ArabicSearch.normalize("الاحصاء"))
        XCTAssertEqual(ArabicSearch.normalize("مسألة"), ArabicSearch.normalize("مساله"))
        XCTAssertEqual(ArabicSearch.normalize("سؤال ١٢"), "سوال 12")
        let idx = SearchIndex(catalog: Self.catalog(), lessons: ["phy/l1", "phy/l2", "read/r1"], questions: { _ in
            [Question(id: "q1", type: .mcq, text: "ما وحدة القُوَّة؟", choices: [Choice(id: "a", text: "نيوتن")])]
        })
        XCTAssertEqual(idx.search("دَرْس ٢").first?.lessonKey, "phy/l2")
        let hits = idx.search("القوة نيوتن")
        XCTAssertEqual(hits.count, 2)
        XCTAssertTrue(hits.allSatisfy { $0.kind == .question })
        XCTAssertTrue(idx.search("   ").isEmpty)
    }

    func testPracticeTestDoesNotChangeLessonProgress() throws {
        try start()
        XCTAssertThrowsError(try engine.beginPractice(subjects: ["phy"], count: 3))
        XCTAssertThrowsError(try engine.beginPractice(subjects: ["read"], count: 10))
        let paper = try engine.beginPractice(subjects: ["phy", "read"], count: 12)
        XCTAssertEqual(paper.questions.count, 12)
        XCTAssertEqual(paper.isPractice, true)
        XCTAssertEqual(Set(paper.questions.map(\.key)).count, 12)
        let r = try engine.submitTest(answers: answers(paper, correct: 6))
        XCTAssertEqual(r.isPractice, true)
        XCTAssertEqual(r.wrong.count, 6)
        XCTAssertEqual(engine.state.mistakes.count, 6)
        XCTAssertFalse(engine.isComplete("phy/l1"))
        XCTAssertEqual(engine.state.phase, .studying)
    }

    func testLessonStrengths() throws {
        try start()
        var paper = try engine.beginTest(lessonKey: "phy/l1")
        _ = try engine.submitTest(answers: answers(paper, correct: 10))
        paper = try engine.beginTest(lessonKey: "phy/l2")
        _ = try engine.submitTest(answers: answers(paper, correct: 5))
        let map = Dictionary(uniqueKeysWithValues: engine.lessonStrengths().map { ($0.lessonKey, $0.level) })
        XCTAssertEqual(map["phy/l1"], .strong)
        XCTAssertEqual(map["phy/l2"], .weak)
        XCTAssertEqual(map["phy/l3"], .untested)
        XCTAssertNil(map["read/r1"])
    }

    // MARK: - الحضور

    func testIdlePromptPausesAndConfirmCountsTheTenMinutes() throws {
        try start()
        run(seconds: 60)
        run(seconds: 15 * 60, active: false)
        XCTAssertNotNil(engine.state.idlePromptAt)
        let committed = engine.state.studyByDay.values.reduce(0, +)
        XCTAssertEqual(committed, 60, accuracy: 3)
        // الإدخال لحاله ما يرجّع العداد
        engine.reportActivity()
        run(seconds: 60, active: false)
        XCTAssertNotNil(engine.state.idlePromptAt)
        engine.confirmPresence()
        XCTAssertNil(engine.state.idlePromptAt)
        XCTAssertEqual(engine.state.studyByDay.values.reduce(0, +), 11 * 60, accuracy: 3)
        run(seconds: 60)
        XCTAssertEqual(engine.state.studyByDay.values.reduce(0, +), 12 * 60, accuracy: 3)
    }

    func testStopStudyingAfterPromptDropsTheIdleMinutes() throws {
        try start()
        run(seconds: 60)
        run(seconds: 12 * 60, active: false)
        try engine.stopStudying()
        XCTAssertEqual(engine.state.studyPaused, true)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 60, accuracy: 3)
        XCTAssertEqual(engine.state.studyByDay.values.reduce(0, +), 60, accuracy: 3)
        run(seconds: 30 * 60)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 60, accuracy: 3)
        XCTAssertNil(engine.state.idlePromptAt, "ما يطلع السؤال وهو واقف")
        engine.resumeStudying()
        run(seconds: 120)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 180, accuracy: 3)
        XCTAssertEqual(engine.state.phase, .studying)
    }

    func testScreenOffStopsCountingRightAway() throws {
        try start()
        run(seconds: 60)
        engine.setScreenOff(true)
        run(seconds: 30 * 60, active: false)
        XCTAssertNil(engine.state.idlePromptAt)
        XCTAssertEqual(engine.state.studyByDay.values.reduce(0, +), 60, accuracy: 3)
        let before = engine.breakRemaining
        clock.advance(3 * 3600)
        engine.tick()
        XCTAssertEqual(engine.state.phase, .studying, "الشاشة مطفية: لا مذاكرة ولا بريك")
        XCTAssertEqual(engine.breakRemaining, before, accuracy: 1)
        engine.setScreenOff(false)
        XCTAssertNil(engine.state.screenOffAt)
        run(seconds: 60)
        XCTAssertEqual(engine.state.studyByDay.values.reduce(0, +), 120, accuracy: 3)
    }

    func testBreakWaitsWhileScreenIsOffAndStartsWhenBack() throws {
        try start()
        run(seconds: Int(engine.breakThreshold) - 30)
        XCTAssertEqual(engine.state.phase, .studying)
        // الشاشة شغالة بس ما فيه إدخال، والعداد وصل الحد وهي تنطفي: البريك ما يبدأ.
        var st = engine.state
        st.studySecondsSinceBreak = engine.breakThreshold + 5
        st.screenOffAt = engine.now
        engine.adopt(st, now: engine.now)
        run(seconds: 20 * 60, active: false)
        XCTAssertEqual(engine.state.phase, .studying, "الجهاز نايم: البريك يستنى")
        engine.setScreenOff(false)
        clock.advance(1)
        engine.tick()
        XCTAssertTrue(engine.isBreakOfferPending, "رجعت: يسألك عن البريك")
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertTrue(engine.state.phase == .shortBreak || engine.state.phase == .longBreak, "رجعت: يبدأ البريك")
    }

    func testReturningEarlyFromABreakRefundsTheRestToTheBank() throws {
        try start()
        run(seconds: Int(engine.breakThreshold) + 5)
        try engine.answerBreakOffer(takeNow: true)
        XCTAssertTrue(engine.state.phase == .shortBreak || engine.state.phase == .longBreak)
        let total = engine.awayRemaining ?? 0
        run(seconds: 60, active: false)
        try engine.endAwayEarly()
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.breakBank, total - 60, accuracy: 3)
        XCTAssertThrowsError(try engine.endAwayEarly(), "الضغطة الثانية ما تسوي شي")
        XCTAssertEqual(engine.breakBank, total - 60, accuracy: 3)
    }

    func testBreakOfferCanGoToTheBank() throws {
        try start()
        run(seconds: Int(engine.breakThreshold))
        XCTAssertTrue(engine.isBreakOfferPending)
        let studied = engine.state.studySecondsSinceBreak
        run(seconds: 60)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, studied, accuracy: 1, "العداد واقف وهو يسأل")
        XCTAssertEqual(engine.state.phase, .studying)
        try engine.answerBreakOffer(takeNow: false)
        XCTAssertFalse(engine.isBreakOfferPending)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.breakBank, engine.settings.shortBreakMinutes * 60, accuracy: 1)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 0, accuracy: 1)
        XCTAssertThrowsError(try engine.answerBreakOffer(takeNow: true), "ما فيه سؤال")
    }

    func testBreakOfferWaitsForPrayerAndMeal() throws {
        try start()
        run(seconds: Int(engine.breakThreshold))
        XCTAssertTrue(engine.isBreakOfferPending)
        // أكل وهو يسأل: السؤال يروح، وبعد الأكل يرجع من جديد.
        try engine.startMeal()
        XCTAssertNil(engine.state.breakOfferAt)
        try engine.endAwayEarly()
        clock.advance(1); engine.tick(); engine.reportActivity()
        XCTAssertTrue(engine.isBreakOfferPending)
        // «وقفت مذاكرة»: ما يبدأ البريك لحاله، ولما يرجع ياخذ وقته كامل.
        try engine.stopStudying()
        run(seconds: 5 * 60)
        XCTAssertEqual(engine.state.phase, .studying)
        engine.resumeStudying()
        run(seconds: Int(StateEngine.breakOfferSeconds) - 10)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertTrue(engine.isBreakOfferPending)
        run(seconds: 20)
        XCTAssertTrue(engine.state.phase == .shortBreak || engine.state.phase == .longBreak)
    }

    func testExtendBreakFromTheBank() throws {
        try start()
        var st = engine.state
        st.breakBank = 20 * 60
        engine.adopt(st, now: engine.now)
        XCTAssertFalse(engine.canExtendBreak, "ما فيه بريك")
        XCTAssertThrowsError(try engine.extendBreak(minutes: 5))
        run(seconds: Int(engine.breakThreshold))
        try engine.answerBreakOffer(takeNow: true)
        let left = engine.awayRemaining ?? 0
        XCTAssertTrue(engine.canExtendBreak)
        try engine.extendBreak(minutes: 5)
        XCTAssertEqual(engine.awayRemaining ?? 0, left + 5 * 60, accuracy: 1)
        XCTAssertEqual(engine.breakBank, 15 * 60, accuracy: 1)
        XCTAssertThrowsError(try engine.extendBreak(minutes: 30), "أكثر من الرصيد")
        try engine.extendBreak(minutes: 15)
        XCTAssertEqual(engine.breakBank, 0, accuracy: 1)
        XCTAssertFalse(engine.canExtendBreak)
    }

    func testOneTimeGrantAddsALongBreakOnce() throws {
        engine.oneTimeGrants = [("test-grant", engine.now.addingTimeInterval(86400), nil)]
        try start()
        run(seconds: 5)
        XCTAssertEqual(engine.breakBank, engine.settings.longBreakMinutes * 60, accuracy: 1)
        run(seconds: 5)
        XCTAssertEqual(engine.breakBank, engine.settings.longBreakMinutes * 60, accuracy: 1)
        XCTAssertEqual(engine.state.grantsApplied, ["test-grant"])
    }

    func testOneTimeGrantWithFixedMinutes() throws {
        engine.oneTimeGrants = [("g40", engine.now.addingTimeInterval(86400), TimeInterval(40 * 60))]
        try start()
        run(seconds: 3)
        XCTAssertEqual(engine.breakBank, 40 * 60, accuracy: 1)
    }

    func testDefaultGrantsIncludeLostBankAfterShutdown() {
        XCTAssertTrue(StateEngine.defaultOneTimeGrants.contains { $0.id == "2026-12-12-bank-lost-on-shutdown" && $0.seconds == 40 * 60 })
    }

    /// يشغّل الحارس من جديد على نفس الملف بعد ما الجهاز يطفى `off` ثانية.
    func restart(store: MemoryStateStore, after off: TimeInterval) {
        clock.powerOff(for: off)
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store,
                             questions: Self.questions)
        engine.oneTimeGrants = []
    }

    func testBankBreakSurvivesShutdown() throws {
        let store = MemoryStateStore()
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store, questions: Self.questions)
        engine.oneTimeGrants = []
        try start()
        var st = engine.state
        st.breakBank = 40 * 60
        engine.adopt(st, now: engine.now)
        try engine.takeBankBreak(minutes: 40)
        XCTAssertEqual(engine.breakBank, 0, accuracy: 1)
        run(seconds: 5 * 60, active: false)   // استخدم ٥ دقايق
        engine.save()
        restart(store: store, after: 3 * 3600)  // الجهاز طفى ٣ ساعات
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.breakBank, 35 * 60, accuracy: 2, "ينخصم بس اللي استخدمته")
        XCTAssertEqual(engine.state.lastBankRefund?.seconds ?? 0, 35 * 60, accuracy: 2)
        XCTAssertNil(engine.state.bankBreak)
        XCTAssertEqual(store.saved?.breakBank ?? 0, 35 * 60, accuracy: 2, "انحفظ على طول")
        // تشغيل ثاني ما يكرر الإرجاع.
        restart(store: store, after: 60)
        XCTAssertEqual(engine.breakBank, 35 * 60, accuracy: 2)
    }

    func testRegularBreakRemainderGoesToBankAfterShutdown() throws {
        let store = MemoryStateStore()
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store, questions: Self.questions)
        engine.oneTimeGrants = []
        try start()
        run(seconds: Int(engine.breakThreshold))
        try engine.answerBreakOffer(takeNow: true)
        let total = engine.awayRemaining ?? 0
        run(seconds: 60, active: false)
        engine.save()
        restart(store: store, after: 7200)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.breakBank, total - 60, accuracy: 2)
    }

    func testReturnEarlyRefundIsNotCappedForBankBreak() throws {
        try start()
        var st = engine.state
        st.breakBank = StateEngine.maxBankSeconds
        engine.adopt(st, now: engine.now)
        try engine.takeBankBreak(minutes: 60)
        run(seconds: 60, active: false)
        try engine.endAwayEarly()
        XCTAssertEqual(engine.breakBank, StateEngine.maxBankSeconds - 60, accuracy: 2)
    }

    func testCarryOverWhenYesterdaysShareIsNotDone() throws {
        try start()
        var st = engine.state
        let today = st.dayKey
        st.planTargetByDay = [today: 2]
        engine.adopt(st, now: engine.now)
        clock.advance(86400)
        engine.tick()
        let c = try XCTUnwrap(engine.state.carryOver)
        XCTAssertEqual(c.missed, 2)
        XCTAssertFalse(c.seen)
        XCTAssertNotNil(engine.state.planTargetByDay?[engine.state.dayKey])
        engine.markCarryOverSeen()
        XCTAssertEqual(engine.state.carryOver?.seen, true)
    }

    func testInstantCheckLocksAnswerAndHistoryKeepsEverything() throws {
        try start()
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        let k0 = paper.questions[0].key, k1 = paper.questions[1].key
        // قبل الكشف: الإجابة الصحيحة مخفية.
        XCTAssertNil(engine.correctAnswer(forKey: k1))
        let c0 = try engine.checkAnswer(key: k0, answer: .choice("b"))
        XCTAssertFalse(c0.isCorrect)
        XCTAssertEqual(c0.correct, .choice("a"))
        // الإجابة المكشوفة ما تتغير، حتى لو أرسل غيرها.
        XCTAssertEqual(try engine.checkAnswer(key: k0, answer: .choice("a")).given, .choice("b"))
        XCTAssertTrue(try engine.checkAnswer(key: k1, answer: .choice("a")).isCorrect)
        var a = answers(paper, correct: 10)
        a[k0] = .choice("a")
        let r = try engine.submitTest(answers: a)
        XCTAssertEqual(r.correctCount, 9)
        let attempt = try XCTUnwrap(engine.state.attempts.last)
        XCTAssertEqual(attempt.questionKeys, paper.questions.map(\.key))
        XCTAssertEqual(attempt.answers?[k0], .choice("b"))
        XCTAssertEqual(attempt.instant, true)
        XCTAssertEqual(attempt.wrongQuestionKeys, [k0])
        XCTAssertNotNil(engine.correctAnswer(forKey: k1), "السجل يعرض الصح للأسئلة المسلّمة")
        XCTAssertThrowsError(try engine.checkAnswer(key: k1, answer: .choice("a")), "ما فيه اختبار شغال")
    }

    func testAbandonKeepsInstantMistakes() throws {
        try start()
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        _ = try engine.checkAnswer(key: paper.questions[0].key, answer: .choice("b"))
        engine.abandonTest()
        XCTAssertNotNil(engine.state.mistakes[paper.questions[0].key])
    }
}

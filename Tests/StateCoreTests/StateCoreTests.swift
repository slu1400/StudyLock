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

    static func catalog(hasTests: Bool = true) -> ContentCatalog {
        let lessons = (1...3).map { Lesson(id: "l\($0)", title: "درس \($0)", ranges: [PageRange(file: "f", from: 1, to: 2)]) }
        let s1 = Subject(id: "phy", name: "فيزياء", hasTests: true, files: [ContentFile(id: "f", pdf: "x.pdf")],
                         units: [Unit(id: "u1", title: "وحدة", lessons: lessons)])
        let s2 = Subject(id: "read", name: "قراءة", hasTests: false, files: [ContentFile(id: "f", pdf: "y.pdf")],
                         units: [Unit(id: "u1", title: "وحدة", lessons: [Lesson(id: "r1", title: "نص", ranges: [PageRange(file: "f", from: 1, to: 2)])])])
        return ContentCatalog(subjects: [s1, s2])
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
        XCTAssertEqual(engine.state.phase, .shortBreak)
        run(seconds: 10 * 60, active: false)
        XCTAssertEqual(engine.state.phase, .studying)
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 0, accuracy: 2)
        run(seconds: 50 * 60)
        XCTAssertEqual(engine.state.phase, .shortBreak)
        try engine.endAwayEarly()
        run(seconds: 50 * 60)
        XCTAssertEqual(engine.state.phase, .longBreak)
    }

    func testIdleStopsBreakCounter() throws {
        try start()
        run(seconds: 60)
        run(seconds: 40 * 60, active: false)
        // ٢٠ دقيقة بدون نشاط توقف العداد
        XCTAssertEqual(engine.state.studySecondsSinceBreak, 21 * 60, accuracy: 3)
        XCTAssertTrue(engine.isIdleForBreak)
    }

    func testBreakWaitsForTestSubmission() throws {
        try start()
        run(seconds: 49 * 60)
        let paper = try engine.beginTest(lessonKey: "phy/l1")
        run(seconds: 3 * 60)
        XCTAssertEqual(engine.state.phase, .testing)
        XCTAssertTrue(engine.state.breakDue)
        let r = try engine.submitTest(answers: answers(paper, correct: 10))
        XCTAssertTrue(r.breakStarted)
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
        XCTAssertEqual(engine.state.phase, .shortBreak)
        clock.powerOff(for: 15 * 60)
        engine.tick()
        XCTAssertEqual(engine.state.phase, .studying)
    }

    func testPersistenceRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = FileStateStore(directory: dir)
        engine = StateEngine(catalog: Self.catalog(), answers: Self.answers, clock: clock, store: store, questions: Self.questions)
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
}

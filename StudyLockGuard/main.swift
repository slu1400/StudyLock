import Foundation
import Darwin
import SystemConfiguration

// الحارس (StudyLockGuard): يشتغل كـLaunchDaemon بصلاحيات root.
// يمسك الحالة والعدادات والرقم السري وكود الطوارئ والإجابات، ويرجّع التطبيق لو انسكّر،
// وينهي البرامج الغريبة وقت القفل. التطبيق مجرد واجهة.

// فحص من التحديث التلقائي: الحارس الجديد يشتغل؟ (قبل أي شي ثاني)
if CommandLine.arguments.contains("--version") {
    print("StudyLockGuard ok")
    exit(0)
}

let log = GuardLog()
log.write("الحارس بدأ (pid \(getpid()))")

guard getuid() == 0 else {
    log.write("لازم يشتغل بصلاحيات root")
    exit(1)
}

let fm = FileManager.default
try? fm.createDirectory(at: GuardPaths.supportDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
chmod(GuardPaths.supportDir.path, 0o700)

guard let configData = try? Data(contentsOf: GuardPaths.configFile),
      let config = try? JSONDecoder().decode(GuardConfig.self, from: configData) else {
    log.write("ملف الإعداد ناقص: \(GuardPaths.configFile.path)")
    sleep(30)
    exit(1)
}

let contentRoot = URL(fileURLWithPath: config.appPath).appendingPathComponent("Contents/Resources/Content")
let catalog: ContentCatalog
do { catalog = try ContentFiles.loadCatalog(root: contentRoot) } catch {
    log.write("ملف المحتوى ما انقرا: \(error)")
    if Updater.rollbackIfPending(appPath: config.appPath, log: log) { sleep(1); exit(1) }
    sleep(30)
    exit(1)
}

let answers: AnswerPack
do { answers = try ContentFiles.loadAnswers(GuardPaths.answersPack) } catch {
    log.write("ملف الإجابات ما انقرا: \(error)")
    answers = [:]
}

var questionCache: [String: [Question]] = [:]
let engine = StateEngine(catalog: catalog, answers: answers, clock: SystemClock(),
                         store: FileStateStore(directory: GuardPaths.stateDir)) { key in
    if let q = questionCache[key] { return q }
    let q = ContentFiles.loadQuestions(root: contentRoot, catalog: catalog, lessonKey: key)
    questionCache[key] = q
    return q
}
// كل شغل الحالة على طابور واحد.
let engineQueue = DispatchQueue(label: "studylock.engine")
let relockQueue = DispatchQueue(label: "studylock.relock")
let enforcer = SessionEnforcer(config: config, log: log)
let watchdog = AppWatchdog(config: config, log: log)
let updater = Updater(config: config, log: log, engineQueue: engineQueue,
                      isSafeToApply: { engine.state.activeTest == nil && engine.state.phase != .testing },
                      prepareExit: { engine.save() })

// MARK: - السوكت

let server = GuardServer(path: GuardPaths.socketPath, allowedUID: config.studentUID, log: log) { data in
    engineQueue.sync { handle(data) }
}

func respond(_ payload: GuardPayload = .none, error: EngineError? = nil) -> Data {
    let r = GuardResponse(state: engine.state, now: engine.now, payload: payload, error: error)
    return (try? GuardCodec.encoder.encode(r)) ?? Data()
}

/// كم ثانية (والجهاز صاحي) من آخر طلب من التطبيق. التطبيق يسأل كل ثانية.
var secondsSinceAppContact = 0

func handle(_ data: Data) -> Data {
    secondsSinceAppContact = 0
    guard let req = try? GuardCodec.decoder.decode(GuardRequest.self, from: data) else {
        return respond(error: .notAllowedNow)
    }
    do {
        switch req {
        case .snapshot: return respond()
        case .reportActivity(let k): engine.reportActivity(k); return respond()
        case .reportPage(let l, let i): engine.reportPage(lessonKey: l, index: i); return respond()
        case .setPin(let p): try engine.setPin(p); return respond()
        case .createEmergencySecret:
            let s = try engine.createEmergencySecret()
            return respond(.secret(secret: s.secret, url: s.url))
        case .confirmEmergencyCode(let c): return respond(.bool(engine.confirmEmergencyCode(c)))
        case .startPeriod(let c):
            try engine.startPeriod(c)
            enforcer.recordBaseline()
            return respond()
        case .beginTest(let l): return respond(.paper(try engine.beginTest(lessonKey: l)))
        case .beginReview(let all): return respond(.paper(try engine.beginReview(all: all)))
        case .submitTest(let a): return respond(.result(try engine.submitTest(answers: a)))
        case .abandonTest: engine.abandonTest(); return respond()
        case .markLessonDone(let l): try engine.markLessonDone(lessonKey: l); return respond()
        case .reportQuestion(let k, let r, let n): engine.reportQuestion(key: k, reason: r, note: n); return respond()
        case .startMeal: try engine.startMeal(); return respond()
        case .endAwayEarly: try engine.endAwayEarly(); return respond()
        case .markLastMinuteWarned: engine.markLastMinuteWarned(); return respond()
        case .authorizePin(let p): return respond(.auth(engine.authorize(pin: p)))
        case .authorizeCode(let c): return respond(.auth(engine.authorize(emergencyCode: c)))
        case .isSessionValid(let t): return respond(.bool(engine.isSessionValid(t)))
        case .pause(let t, let m): try engine.pause(token: t, minutes: m); return respond()
        case .resume(let t): try engine.resume(token: t); return respond()
        case .endPeriod(let t): try engine.endPeriod(token: t); return respond()
        case .setExempt(let t, let c): try engine.setExempt(token: t, changes: c); return respond()
        case .changePin(let t, let p): try engine.changePin(token: t, newPin: p); return respond()
        case .setQuestionExcluded(let t, let r, let e): try engine.setQuestionExcluded(token: t, reportId: r, excluded: e); return respond()
        case .correctAnswer(let k): return respond(.answer(engine.correctAnswer(forKey: k)))
        case .checkAnswer(let k, let a): return respond(.checked(try engine.checkAnswer(key: k, answer: a)))
        case .newPeriod: try engine.newPeriod(); return respond()
        case .toggleFavorite(let k): return respond(.bool(try engine.toggleFavorite(k)))
        case .setDailyGoal(let g): try engine.setDailyGoal(g); return respond()
        case .beginPractice(let s, let c): return respond(.paper(try engine.beginPractice(subjects: s, count: c)))
        case .confirmPresence: engine.confirmPresence(); return respond()
        case .stopStudying: try engine.stopStudying(); return respond()
        case .resumeStudying: engine.resumeStudying(); return respond()
        case .setScreenOff(let off): engine.setScreenOff(off); return respond()
        case .markCarryOverSeen: engine.markCarryOverSeen(); return respond()
        case .setPrefs(let p, let t): try engine.setPrefs(p, token: t); return respond()
        case .postponeBreak: try engine.postponeBreak(); return respond()
        case .takeBankBreak(let m): try engine.takeBankBreak(minutes: m); return respond()
        case .answerBreakOffer(let t): try engine.answerBreakOffer(takeNow: t); return respond()
        case .extendBreak(let m): try engine.extendBreak(minutes: m); return respond()
        case .finishPrayer: try engine.finishPrayer(); return respond()
        case .undoMeal: try engine.undoMeal(); return respond()
        case .restoreMeal(let t): try engine.restoreMeal(token: t); return respond()
        case .updateStatus: return respond(.update(updater.status))
        case .checkForUpdates: updater.checkSoon(); return respond(.update(updater.status))
        case .setUpdateToken(let t, let g):
            guard engine.isSessionValid(t) else { return respond(error: .unauthorized) }
            try updater.saveToken(g)
            return respond(.update(updater.status))
        }
    } catch let e as EngineError {
        return respond(error: e)
    } catch {
        return respond(error: .notAllowedNow)
    }
}

do { try server.start() } catch {
    log.write("السوكت ما اشتغل: \(error)")
    if Updater.rollbackIfPending(appPath: config.appPath, log: log) { sleep(1); exit(1) }
    sleep(10)
    exit(1)
}

// السوكت اشتغل: لو هذا أول تشغيل بعد تحديث، التحديث نجح.
Updater.finishPendingUpdate(log: log)
updater.start()

// MARK: - كل ثانية

var lastPhase = engine.state.phase
let timer = DispatchSource.makeTimerSource(queue: engineQueue)
timer.schedule(deadline: .now(), repeating: .seconds(1))
var tickCount = 0
timer.setEventHandler {
    engine.tick()
    tickCount += 1
    let phase = engine.state.phase
    if phase != lastPhase {
        log.write("الحالة: \(lastPhase.rawValue) ← \(phase.rawValue)")
        // رجوع القفل بعد البريك أو الأكل أو الإيقاف: نفحص السكربتات ونسكّر برامج البريك.
        // يشتغل برا طابور الحالة: فحص السكربتات يشغّل برامج وممكن يطوّل، والتطبيق ينتظر ردودنا.
        if lastPhase.isAway && phase.isLocked { relockQueue.async { enforcer.onRelock() } }
        lastPhase = phase
    }
    if tickCount % 2 == 0 {
        enforcer.enforce(phase: phase)
        watchdog.check(phase: phase)
    }
    // التطبيق معلّق (شاشة سودا والماوس بس): وقت القفل والشاشة شغالة وما سأل دقيقة كاملة،
    // نسكّره والمراقب يرجّعه خلال ثواني.
    secondsSinceAppContact += 1
    if secondsSinceAppContact >= 60 {
        secondsSinceAppContact = 0
        if phase.isLocked, engine.state.screenOffAt == nil { watchdog.killIfHung() }
    }
}
timer.resume()

signal(SIGTERM, SIG_IGN)
let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: engineQueue)
sigterm.setEventHandler {
    engine.save()
    log.write("الحارس وقف (SIGTERM)")
    exit(0)
}
sigterm.resume()

dispatchMain()

import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// الطلبات اللي يرسلها التطبيق للحارس. الحارس هو اللي يقرر كل شي.
public enum GuardRequest: Codable, Sendable {
    case snapshot
    case reportActivity(StateEngine.ActivityKind)
    case reportPage(lessonKey: String?, index: Int?)
    case setPin(String)
    case createEmergencySecret
    case confirmEmergencyCode(String)
    case startPeriod(PeriodConfig)
    case beginTest(lessonKey: String)
    case beginReview(all: Bool)
    case submitTest([String: AnswerValue])
    case abandonTest
    case markLessonDone(lessonKey: String)
    case reportQuestion(key: String, reason: ReportReason, note: String)
    case startMeal
    case endAwayEarly
    case markLastMinuteWarned
    case authorizePin(String)
    case authorizeCode(String)
    case isSessionValid(String)
    case pause(token: String, minutes: Double)
    case resume(token: String)
    case endPeriod(token: String)
    case setExempt(token: String, changes: [String: Bool])
    case changePin(token: String, newPin: String)
    case setQuestionExcluded(token: String, reportId: String, excluded: Bool)
    case correctAnswer(key: String)
    case newPeriod
    /// التحديث التلقائي: الحالة، والتحقق الحين، وحفظ رمز GitHub (يحتاج جلسة الشخص الثاني).
    case updateStatus
    case checkForUpdates
    case setUpdateToken(token: String, githubToken: String)
    /// المفضلة والهدف اليومي (ما تغيّر القفل).
    case toggleFavorite(key: String)
    case setDailyGoal(DailyGoal?)
    case beginPractice(subjects: [String], count: Int)
    /// الحضور: «لسه تذاكر؟»، «وقفت مذاكرة»، «رجعت»، والشاشة المطفية.
    case confirmPresence
    case stopStudying
    case resumeStudying
    case setScreenOff(Bool)
    case markCarryOverSeen
    /// إعدادات الطالب (البريك، أيام الراحة، بداية المراجعة). الرمز اختياري: معه حدود الشخص الثاني.
    case setPrefs(StudyPrefs, token: String?)
    case postponeBreak
    case takeBankBreak(minutes: Double)
    /// جواب «تبي البريك الحين ولا للرصيد؟».
    case answerBreakOffer(takeNow: Bool)
    /// يمدد البريك الحالي من الرصيد.
    case extendBreak(minutes: Double)
    case finishPrayer
    case undoMeal
    case restoreMeal(token: String)
    /// التصحيح الفوري: يقفل إجابة سؤال ويرجع الصح.
    case checkAnswer(key: String, answer: AnswerValue)
}

public enum GuardPayload: Codable, Sendable {
    case none
    case paper(TestPaper)
    case result(TestResult)
    case auth(AuthResult)
    case secret(secret: String, url: String)
    case bool(Bool)
    case answer(AnswerEntry?)
    case update(UpdateStatus)
    case checked(CheckedAnswer)
}

/// حالة التحديث التلقائي كما يشوفها الحارس.
public struct UpdateStatus: Codable, Sendable, Equatable {
    public var installedVersion: String
    public var installedBuild: Int
    public var latestBuild: Int?
    /// فيه رمز GitHub محفوظ عند الحارس.
    public var enabled: Bool
    public var checking: Bool
    /// نسخة جديدة نزلت وتنتظر وقت مناسب (مثلاً نهاية الاختبار).
    public var waiting: Bool
    public var lastCheck: Date?
    public var message: String
    public init(installedVersion: String, installedBuild: Int, latestBuild: Int? = nil, enabled: Bool,
                checking: Bool = false, waiting: Bool = false, lastCheck: Date? = nil, message: String) {
        self.installedVersion = installedVersion; self.installedBuild = installedBuild; self.latestBuild = latestBuild
        self.enabled = enabled; self.checking = checking; self.waiting = waiting; self.lastCheck = lastCheck; self.message = message
    }
}

public struct GuardResponse: Codable, Sendable {
    public var state: CoreState
    public var now: Date
    public var payload: GuardPayload
    public var error: EngineError?
    public init(state: CoreState, now: Date, payload: GuardPayload = .none, error: EngineError? = nil) {
        self.state = state; self.now = now; self.payload = payload; self.error = error
    }
}

public enum GuardPaths {
    /// مجلد الحارس: root، صلاحيات 700، والملفات 600.
    public static let supportDir = URL(fileURLWithPath: "/Library/Application Support/StudyLockGuard", isDirectory: true)
    public static let socketDir = "/var/run/studylock"
    public static let socketPath = "/var/run/studylock/guard.sock"
    public static var answersPack: URL { supportDir.appendingPathComponent("StudyLock-Answers.pack") }
    public static var configFile: URL { supportDir.appendingPathComponent("config.json") }
    public static var stateDir: URL { supportDir.appendingPathComponent("state", isDirectory: true) }
    public static var quarantineDir: URL { supportDir.appendingPathComponent("quarantine", isDirectory: true) }
    public static var logFile: URL { supportDir.appendingPathComponent("guard.log") }
    /// رمز GitHub للتحديث (root، 600). الطالب ما يقدر يقراه.
    public static var updateSettings: URL { supportDir.appendingPathComponent("update.json") }
    public static var updatesDir: URL { supportDir.appendingPathComponent("updates", isDirectory: true) }
}

public struct GuardConfig: Codable, Sendable {
    public var studentUser: String
    public var studentUID: UInt32
    public var appPath: String
}

public enum GuardCodec {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}

/// سوكت يونكس بسيط: اتصال لكل طلب، الطلب كامل ثم إغلاق الكتابة، والرد كامل ثم إغلاق.
public enum UnixSocket {
    public enum Failure: Error { case socket, connect, write, read }

    static func makeAddress(_ path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            for (i, b) in bytes.prefix(buf.count - 1).enumerated() { buf[i] = b }
            buf[min(bytes.count, buf.count - 1)] = 0
        }
        return addr
    }

    public static func readAll(_ fd: Int32, limit: Int = 64 * 1024 * 1024) -> Data? {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &buf, buf.count)
            if n < 0 { if errno == EINTR { continue }; return nil }
            if n == 0 { break }
            data.append(buf, count: n)
            if data.count > limit { return nil }
        }
        return data
    }

    public static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            var off = 0
            while off < raw.count {
                let n = write(fd, base + off, raw.count - off)
                if n < 0 { if errno == EINTR { continue }; return false }
                off += n
            }
            return true
        }
    }

    /// طلب واحد من التطبيق للحارس.
    public static func request(_ path: String, _ body: Data, timeout: Int = 5) throws -> Data {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.socket }
        defer { close(fd) }
        var tv = timeval(tv_sec: timeout, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = makeAddress(path)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0 else { throw Failure.connect }
        guard writeAll(fd, body) else { throw Failure.write }
        shutdown(fd, SHUT_WR)
        guard let resp = readAll(fd) else { throw Failure.read }
        return resp
    }
}

import Foundation

public enum Phase: String, Codable, Sendable {
    case setup, scheduled, studying, testing, shortBreak, longBreak, meal, paused, finished

    /// الجهاز مقفل في هذي الحالات.
    public var isLocked: Bool { self == .studying || self == .testing }
    /// الجهاز مفتوح مؤقتاً.
    public var isAway: Bool { self == .shortBreak || self == .longBreak || self == .meal || self == .paused }
}

public enum FinishReason: String, Codable, Sendable { case allLessonsDone, deadlineReached, guardianEnded }

public struct PeriodConfig: Codable, Hashable, Sendable {
    public var start: Date
    public var deadline: Date
    public var timeZoneId: String
    public var lessons: [String]
    public init(start: Date, deadline: Date, timeZoneId: String = TimeZone.current.identifier, lessons: [String]) {
        self.start = start; self.deadline = deadline; self.timeZoneId = timeZoneId; self.lessons = lessons
    }
    public var timeZone: TimeZone { TimeZone(identifier: timeZoneId) ?? .current }
}

public enum LessonStatus: String, Codable, Sendable { case notStarted, passed, done, exempt
    public var isComplete: Bool { self != .notStarted }
}
public enum ProgressSource: String, Codable, Sendable { case test, pages, guardian }

public struct LessonProgress: Codable, Hashable, Sendable {
    public var status: LessonStatus = .notStarted
    public var source: ProgressSource?
    public var bestScore: Double?
    public var lastPage: Int = 0
    public var attempts: Int = 0
    public var failedAttempts: Int = 0
    /// الحالة قبل الإعفاء، عشان ترجع لو انشال الإعفاء.
    public var statusBeforeExempt: LessonStatus?
    public init() {}
}

public struct TestAttempt: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var lessonKey: String?
    public var isReview: Bool
    public var startedAt: Date
    public var duration: TimeInterval
    public var score: Double?
    public var wrongQuestionKeys: [String]
    public var submitted: Bool
    /// كل أسئلة الاختبار بالترتيب، وإجابات الطالب (لسجل الاختبارات). المحاولات القديمة ما فيها هذي.
    public var questionKeys: [String]?
    public var answers: [String: AnswerValue]?
    public var isPractice: Bool?
    /// انحل بوضع التصحيح الفوري.
    public var instant: Bool?
}

public struct ActiveTest: Codable, Hashable, Sendable {
    public var attemptId: String
    public var lessonKey: String?
    public var isReview: Bool
    /// اختبار عشوائي من مادة أو أكثر (ما يأثر على تقدم الدروس).
    public var isPractice: Bool?
    public var questionKeys: [String]
    public var startedAt: Date
    /// التصحيح الفوري: الإجابات اللي انكشف صحها. تنقفل وما تتغير، والتسليم ياخذها هي.
    public var checked: [String: AnswerValue]?
}

public struct Mistake: Codable, Hashable, Identifiable, Sendable {
    public var id: String { questionKey }
    public var questionKey: String
    public var lessonKey: String
    public var lastAnswer: AnswerValue?
    public var wrongCount: Int
    public var correctStreak: Int
    public var nextReview: Date
    public var lastWrong: Date
}

public enum ReportReason: String, Codable, CaseIterable, Sendable { case wrongAnswer, incomplete, unrelated }

public struct QuestionReport: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var questionKey: String
    public var reason: ReportReason
    public var note: String
    public var date: Date
    public var excluded: Bool
}

public enum EventKind: String, Codable, Sendable { case shortBreak, longBreak, meal, paused, test, shutdown, clockTamper }

public struct EventRecord: Codable, Hashable, Sendable {
    public var kind: EventKind
    public var start: Date
    public var end: Date?
}

public struct HourGoal: Codable, Hashable, Sendable {
    public var targetPages: Int
    public var readPages: Int
    public var achieved: Bool
    public var startedAt: Date
    public var lessonKey: String?
}

public enum GuardianActionKind: String, Codable, Sendable { case pause, resume, endPeriod, exempt, changePin }

public struct GuardianAction: Codable, Hashable, Sendable {
    public var kind: GuardianActionKind
    public var date: Date
    public var viaCode: Bool
    public var detail: String?
}

public struct SecurityState: Codable, Hashable, Sendable {
    public var pinHash: String?
    public var pinSalt: String?
    public var pinLength: Int = 0
    public var failedCount: Int = 0
    public var lockoutLevel: Int = 0
    public var lockedUntil: Date?
    public var totpSecret: String?
    public var totpConfirmed: Bool = false
    public var lastUsedTotpCounter: Int64 = 0
    public init() {}
}

public struct PeriodSummary: Codable, Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var reason: FinishReason
    public var studySeconds: Double
    public var lessonsCompleted: Int
    public var lessonsTotal: Int
    public var averageScore: Double?
    public var longestDaySeconds: Double
}

public struct CoreState: Codable, Sendable {
    public var schemaVersion = 1
    public var phase: Phase = .setup
    public var period: PeriodConfig?

    // البريك والأكل والإيقاف
    public var awayStartedAt: Date?
    public var awayEndsAt: Date?
    public var lastMinuteWarned = false
    public var breakDue = false
    public var studySecondsSinceBreak: Double = 0
    public var breaksToday = 0
    public var mealsToday: [Date] = []
    public var dayKey: String = ""

    // النشاط
    public var lastActivityAt: Date?
    public var pendingStatsSeconds: Double = 0
    public var currentPage: CurrentPage?

    // التقدم
    public var progress: [String: LessonProgress] = [:]
    public var pageSeconds: [String: [String: Double]] = [:]
    /// الدرس اللي فيه الطالب الحين (منهج أو شروحات)، وثواني كل درس. اختياري عشان الحالة القديمة تنقرا.
    public var currentLesson: String?
    public var lessonSeconds: [String: Double]?
    public var attempts: [TestAttempt] = []
    public var activeTest: ActiveTest?
    public var mistakes: [String: Mistake] = [:]
    public var reports: [QuestionReport] = []
    /// المفضلة: مفاتيح أسئلة ("subject/lesson#q") وصفحات ("subject/lesson@index"). اختياري عشان الحالة القديمة تنقرا.
    public var favorites: [String]?
    /// آخر درس فتحه الطالب (لـ«كمّل من حيث وقفت»)، ما ينمسح لما يطلع من الدرس.
    public var lastLessonKey: String?
    /// الهدف اليومي اللي يحدده الطالب.
    public var dailyGoal: DailyGoal?
    /// الطالب ضغط «وقفت مذاكرة»: الجهاز يبقى مقفل بس العداد ما يحسب.
    public var studyPaused: Bool?
    /// وقت ظهور سؤال «لسه تذاكر؟» (بعد ١٠ دقائق بدون استجابة). العداد واقف لين يجاوب.
    public var idlePromptAt: Date?
    /// الشاشة مطفية أو الجهاز مقفل من هذا الوقت: العداد يكمّل (لحد أقصى).
    public var screenOffAt: Date?
    /// نصيب كل يوم من الخطة (يتسجل أول اليوم)، عشان نعرف وش باقي من أمس.
    public var planTargetByDay: [String: Int]?
    /// دروس ما خلصت أمس وانوزعت على الأيام الجاية.
    public var carryOver: CarryOver?
    /// إعدادات الطالب (البريك وأيام الراحة وبداية المراجعة).
    public var prefs: StudyPrefs?
    /// كم مرة تأجل البريك الجاي (قديم، ما يستخدم).
    public var breakPostpones: Int?
    /// رصيد البريك (ثواني) من البريكات المؤجلة.
    public var breakBank: Double?
    /// البريك الحالي من الرصيد: لما يخلص، عداد المذاكرة يكمل من حيث وقف.
    public var bankBreak: Bool?
    /// وقت ظهور سؤال «تبي البريك الحين ولا تحطه في الرصيد؟». العداد واقف لين يجاوب،
    /// ولو ما جاوب خلال دقيقتين يبدأ البريك لحاله.
    public var breakOfferAt: Date?
    /// قفل الصلاة الحالي.
    public var prayerLock: PrayerLock?
    /// الصلوات اللي انقفل لها اليوم (مفتاح اليوم + اسم الصلاة).
    public var prayersLocked: [String]?
    /// تعويضات لمرة وحدة انضافت للرصيد (عشان ما تتكرر).
    public var grantsApplied: [String]?
    /// آخر مرة رجع وقت للرصيد من بريك ما كمل (رجعني أو طفى الجهاز)، عشان التنبيه.
    public var lastBankRefund: BankRefund?

    // الإحصائيات
    public var events: [EventRecord] = []
    public var studyByDay: [String: Double] = [:]
    public var studyBySubject: [String: Double] = [:]
    public var completionsByDay: [String: Int] = [:]
    public var achievementsByHour: [String: Int] = [:]
    public var hourGoal: HourGoal?
    public var goalsAchieved = 0
    public var goalsTotal = 0

    // الأمان
    public var security = SecurityState()
    public var guardianActions: [GuardianAction] = []

    // النهاية
    public var finishReason: FinishReason?
    public var finishedAt: Date?
    public var archive: [PeriodSummary] = []

    // الوقت
    public var lastKnownWallClock: Date?
    public var lastSavedAt: Date?

    public init() {}
}

public struct CarryOver: Codable, Hashable, Sendable {
    /// اليوم اللي انعرض فيه التنبيه.
    public var dayKey: String
    public var missed: Int
    public var newPerDay: Int
    public var seen: Bool
    public init(dayKey: String, missed: Int, newPerDay: Int, seen: Bool = false) {
        self.dayKey = dayKey; self.missed = missed; self.newPerDay = newPerDay; self.seen = seen
    }
}

/// إعدادات المذاكرة، يعدلها الشخص الثاني بس. nil = القيمة الافتراضية.
public struct StudyPrefs: Codable, Hashable, Sendable {
    public var studyMinutes: Double?
    public var shortBreakMinutes: Double?
    public var longBreakMinutes: Double?
    public var longBreakEvery: Int?
    /// أيام الراحة في الأسبوع (١ الأحد ... ٧ السبت): ما ينحط عليها دروس في الخطة.
    public var offWeekdays: [Int]?
    /// من هذا اليوم تبدأ المراجعة إلى موعد النهاية، والدروس الجديدة لازم تخلص قبله.
    public var reviewFrom: Date?

    public init(studyMinutes: Double? = nil, shortBreakMinutes: Double? = nil, longBreakMinutes: Double? = nil,
                longBreakEvery: Int? = nil, offWeekdays: [Int]? = nil, reviewFrom: Date? = nil) {
        self.studyMinutes = studyMinutes; self.shortBreakMinutes = shortBreakMinutes; self.longBreakMinutes = longBreakMinutes
        self.longBreakEvery = longBreakEvery; self.offWeekdays = offWeekdays; self.reviewFrom = reviewFrom
    }

    public struct Limits: Sendable {
        public var study: ClosedRange<Double>
        public var shortBreak: ClosedRange<Double>
        public var longBreak: ClosedRange<Double>
        public var longEvery: ClosedRange<Int>
        public var maxOffDays: Int
    }

    /// أوضاع جاهزة: التركيز العميق (٣ ساعات ثم نص ساعة)، والسريع (٢٥ و٥)، والعادي (القيم الأصلية).
    public enum Mode: String, CaseIterable, Sendable { case normal, deep, quick }
    public static func preset(_ m: Mode) -> StudyPrefs {
        switch m {
        case .normal: return StudyPrefs()
        case .deep: return StudyPrefs(studyMinutes: 180, shortBreakMinutes: 30, longBreakMinutes: 30, longBreakEvery: 1)
        case .quick: return StudyPrefs(studyMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 5, longBreakEvery: 1)
        }
    }
    /// أي وضع يطابق الإعدادات الحالية (nil = مخصص).
    public var mode: Mode? {
        for m in Mode.allCases {
            let p = Self.preset(m)
            if p.studyMinutes == studyMinutes && p.shortBreakMinutes == shortBreakMinutes
                && p.longBreakMinutes == longBreakMinutes && p.longBreakEvery == longBreakEvery { return m }
        }
        return nil
    }
    /// حد الطالب: ٥ دقايق بريك لكل ٢٥ دقيقة مذاكرة (البريك الطويل محسوب على دورته كاملة).
    public static let studentBreakRatio = 5.0 / 25.0
    public static func withinStudentRatio(study: Double, shortBreak: Double, longBreak: Double, longEvery: Int) -> Bool {
        let cap = study * studentBreakRatio + 0.001
        let every = Double(max(1, longEvery))
        let cycleBreak = shortBreak * (every - 1) + longBreak
        return study >= 15 && shortBreak <= cap && cycleBreak <= cap * every
    }

    public static let guardianLimits = Limits(study: 15...180, shortBreak: 3...45, longBreak: 5...90, longEvery: 1...6, maxOffDays: 3)
}

public struct PrayerLock: Codable, Hashable, Sendable {
    public var prayer: String
    public var startedAt: Date
    public var endsAt: Date
    public init(prayer: String, startedAt: Date, endsAt: Date) { self.prayer = prayer; self.startedAt = startedAt; self.endsAt = endsAt }
}

public enum DailyGoalKind: String, Codable, Sendable { case lessons, minutes }

public struct DailyGoal: Codable, Hashable, Sendable {
    public var kind: DailyGoalKind
    public var target: Int
    public init(kind: DailyGoalKind, target: Int) { self.kind = kind; self.target = target }

    /// الحدود المسموحة: من درس إلى ٢٠ درس، أو من ١٥ دقيقة إلى ١٥ ساعة.
    public static func range(_ kind: DailyGoalKind) -> ClosedRange<Int> { kind == .lessons ? 1...20 : 15...900 }
}

public enum FavoriteKey {
    public static func page(_ lessonKey: String, _ index: Int) -> String { "\(lessonKey)@\(index)" }
    /// يرجع الدرس ورقم الصفحة لو المفتاح مفتاح صفحة.
    public static func splitPage(_ key: String) -> (lesson: String, index: Int)? {
        guard !key.contains("#") else { return nil }
        let p = key.split(separator: "@", maxSplits: 1).map(String.init)
        guard p.count == 2, let i = Int(p[1]), i >= 0 else { return nil }
        return (p[0], i)
    }
    public static func isQuestion(_ key: String) -> Bool { key.contains("#") }
}

public struct CurrentPage: Codable, Hashable, Sendable {
    public var lessonKey: String
    public var index: Int
}

// MARK: - ما يرجع للتطبيق

public struct PaperQuestion: Codable, Hashable, Identifiable, Sendable {
    public var id: String { key }
    public var key: String
    public var lessonKey: String
    public var question: Question
}

public struct TestPaper: Codable, Hashable, Sendable {
    public var attemptId: String
    public var lessonKey: String?
    public var isReview: Bool
    public var isPractice: Bool?
    public var questions: [PaperQuestion]
}

/// رد التصحيح الفوري لسؤال واحد.
public struct CheckedAnswer: Codable, Hashable, Sendable {
    public var key: String
    public var given: AnswerValue
    public var correct: AnswerValue
    public var explanation: String?
    public var isCorrect: Bool { given == correct }
    public init(key: String, given: AnswerValue, correct: AnswerValue, explanation: String?) {
        self.key = key; self.given = given; self.correct = correct; self.explanation = explanation
    }
}

public struct WrongItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String { key }
    public var key: String
    public var question: Question
    public var yourAnswer: AnswerValue?
    public var correct: AnswerValue
    public var explanation: String?
}

public struct TestResult: Codable, Hashable, Sendable {
    public var lessonKey: String?
    public var isReview: Bool
    public var isPractice: Bool?
    public var score: Double
    public var correctCount: Int
    public var total: Int
    public var passed: Bool
    public var wasAlreadyPassed: Bool
    public var bestScore: Double?
    public var wrong: [WrongItem]
    public var finishedPeriod: Bool
    public var breakStarted: Bool
    public var reviewCleared: Int
    public var reviewRemaining: Int
}

public enum MealAvailability: Codable, Hashable, Sendable {
    case available(remaining: Int)
    case waitUntil(Date)
    case noneLeftToday
    case notNow
}

public enum AuthResult: Codable, Hashable, Sendable {
    case ok(token: String, viaCode: Bool)
    case wrong(remaining: Int)
    case locked(until: Date)
    case invalidCode
}

public enum EngineError: Error, Codable, Equatable, Sendable {
    case notAllowedNow
    case unauthorized
    case invalidPin
    case unknownLesson
    case pagesIncomplete(remaining: Int)
    case lessonTimeShort(remainingSeconds: Int)
    case notConfigured
}

/// وقت رجع لرصيد البريك من بريك ما كمل.
public struct BankRefund: Codable, Hashable, Sendable {
    public var seconds: Double
    public var at: Date
    public init(seconds: Double, at: Date) { self.seconds = seconds; self.at = at }
}

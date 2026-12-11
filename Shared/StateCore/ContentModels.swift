import Foundation

// MARK: - ملف المحتوى (subjects.json)

public struct ContentCatalog: Codable, Sendable {
    public var version: Int
    public var subjects: [Subject]
    public var settings: StudySettings
    public var navigationDomains: [String]
    public var resourceDomains: [String]
    /// مواقع شرح موثوقة: وأنت فيها، الصفحة تقدر تحمّل الفيديو والموارد من أي دومين أو IP
    /// (مشغلات الفيديو تتغير وتجيب من خوادم ثانية). التنقل نفسه يبقى مقفول على navigationDomains.
    public var openSiteDomains: [String]

    public init(version: Int = 3, subjects: [Subject], settings: StudySettings = StudySettings(),
                navigationDomains: [String] = [], resourceDomains: [String] = [], openSiteDomains: [String] = []) {
        self.version = version
        self.subjects = subjects
        self.settings = settings
        self.navigationDomains = navigationDomains
        self.resourceDomains = resourceDomains
        self.openSiteDomains = openSiteDomains
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        subjects = try c.decode([Subject].self, forKey: .subjects)
        settings = try c.decodeIfPresent(StudySettings.self, forKey: .settings) ?? StudySettings()
        navigationDomains = try c.decodeIfPresent([String].self, forKey: .navigationDomains) ?? []
        resourceDomains = try c.decodeIfPresent([String].self, forKey: .resourceDomains) ?? []
        openSiteDomains = try c.decodeIfPresent([String].self, forKey: .openSiteDomains) ?? []
    }

    /// كل الدروس بمفتاحها الكامل "subject/lesson" بترتيب المحتوى.
    public var allLessons: [LessonRef] {
        subjects.flatMap { s in
            s.units.flatMap { u in u.lessons.map { LessonRef(subject: s, unit: u, lesson: $0) } }
        }
    }

    public func subject(id: String) -> Subject? { subjects.first { $0.id == id } }

    public func lesson(key: String) -> LessonRef? {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let s = subject(id: parts[0]) else { return nil }
        for u in s.units { if let l = u.lessons.first(where: { $0.id == parts[1] }) { return LessonRef(subject: s, unit: u, lesson: l) } }
        return nil
    }
}

public struct LessonRef: Hashable, Sendable {
    public let subject: Subject
    public let unit: Unit
    public let lesson: Lesson
    public var key: String { LessonKey.make(subject.id, lesson.id) }
}

public enum LessonKey {
    public static func make(_ subjectId: String, _ lessonId: String) -> String { "\(subjectId)/\(lessonId)" }
    public static func subjectId(_ key: String) -> String { String(key.split(separator: "/").first ?? "") }
    public static func question(_ lessonKey: String, _ questionId: String) -> String { "\(lessonKey)#\(questionId)" }
    public static func split(questionKey: String) -> (lesson: String, question: String) {
        let p = questionKey.split(separator: "#", maxSplits: 1).map(String.init)
        return (p.first ?? "", p.count > 1 ? p[1] : "")
    }
}

public struct Subject: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var hasTests: Bool
    public var files: [ContentFile]
    public var explanationsURL: String?
    /// الحد الأدنى بالدقايق داخل الدرس قبل ما تقدر تعلّمه «خلصت» (للمواد بدون اختبارات). nil = شرط الصفحات.
    public var minLessonMinutes: Double?
    public var units: [Unit]

    public init(id: String, name: String, hasTests: Bool = true, files: [ContentFile] = [], explanationsURL: String? = nil, minLessonMinutes: Double? = nil, units: [Unit]) {
        self.id = id; self.name = name; self.hasTests = hasTests; self.files = files
        self.explanationsURL = explanationsURL; self.minLessonMinutes = minLessonMinutes; self.units = units
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        hasTests = try c.decodeIfPresent(Bool.self, forKey: .hasTests) ?? true
        files = try c.decodeIfPresent([ContentFile].self, forKey: .files) ?? []
        explanationsURL = try c.decodeIfPresent(String.self, forKey: .explanationsURL)
        minLessonMinutes = try c.decodeIfPresent(Double.self, forKey: .minLessonMinutes)
        units = try c.decode([Unit].self, forKey: .units)
    }

    public var lessonCount: Int { units.reduce(0) { $0 + $1.lessons.count } }
    public func file(id: String) -> ContentFile? { files.first { $0.id == id } }
}

public struct ContentFile: Codable, Hashable, Sendable {
    public var id: String
    public var pdf: String
    public var pageOffset: Int
    public init(id: String, pdf: String, pageOffset: Int = 0) { self.id = id; self.pdf = pdf; self.pageOffset = pageOffset }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pdf = try c.decode(String.self, forKey: .pdf)
        pageOffset = try c.decodeIfPresent(Int.self, forKey: .pageOffset) ?? 0
    }
}

public struct Unit: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var lessons: [Lesson]
    public init(id: String, title: String, lessons: [Lesson]) { self.id = id; self.title = title; self.lessons = lessons }
}

public struct Lesson: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var ranges: [PageRange]
    public var explanationURL: String?
    public var questions: String?
    /// الطالب خلّصه قبل الفترة: ما يدخل افتراضياً في الدروس المختارة ويظهر «خلص».
    public var completed: Bool?
    public init(id: String, title: String, ranges: [PageRange], explanationURL: String? = nil, questions: String? = nil, completed: Bool? = nil) {
        self.id = id; self.title = title; self.ranges = ranges; self.explanationURL = explanationURL; self.questions = questions; self.completed = completed
    }
    /// عدد صفحات الدرس (مجموع كل النطاقات).
    public var pageCount: Int { ranges.reduce(0) { $0 + max(0, $1.to - $1.from + 1) } }
}

/// `from` و`to` ترتيب الصفحة داخل ملف PDF (يبدأ من ١)، مو الرقم المطبوع.
public struct PageRange: Codable, Hashable, Sendable {
    public var file: String
    public var from: Int
    public var to: Int
    public init(file: String, from: Int, to: Int) { self.file = file; self.from = from; self.to = to }
}

// MARK: - الأسئلة (بدون إجابات)

public enum QuestionType: String, Codable, Sendable { case mcq, truefalse }

public struct Question: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var type: QuestionType
    public var text: String
    public var image: String?
    public var choices: [Choice]?
    public var fixedOrder: Bool?
    public var page: Int?

    public init(id: String, type: QuestionType, text: String, image: String? = nil, choices: [Choice]? = nil, fixedOrder: Bool? = nil, page: Int? = nil) {
        self.id = id; self.type = type; self.text = text; self.image = image
        self.choices = choices; self.fixedOrder = fixedOrder; self.page = page
    }
}

public struct Choice: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public var image: String?
    public init(id: String, text: String, image: String? = nil) { self.id = id; self.text = text; self.image = image }
}

// MARK: - الإجابات (عند الحارس بس)

public enum AnswerValue: Codable, Hashable, Sendable {
    case choice(String)
    case bool(Bool)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b) } else { self = .choice(try c.decode(String.self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .choice(let s): try c.encode(s); case .bool(let b): try c.encode(b) }
    }
}

public struct AnswerEntry: Codable, Hashable, Sendable {
    public var answer: AnswerValue
    public var explanation: String?
    public init(answer: AnswerValue, explanation: String? = nil) { self.answer = answer; self.explanation = explanation }
}

/// المفتاح "subject/lesson" ثم معرّف السؤال.
public typealias AnswerPack = [String: [String: AnswerEntry]]

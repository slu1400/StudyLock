import Foundation
import PDFKit
import AppKit

/// يقرا ملفات المحتوى من حزمة التطبيق (Contents/Resources/Content). الإجابات مو هنا.
final class ContentLoader {
    let root: URL
    let catalog: ContentCatalog
    private var pdfCache: [String: PDFDocument] = [:]
    private var questionCache: [String: [Question]] = [:]
    private(set) var problems: [String] = []

    init(root: URL? = Bundle.main.resourceURL?.appendingPathComponent("Content")) throws {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        self.root = root
        let data = try Data(contentsOf: root.appendingPathComponent("subjects.json"))
        catalog = try JSONDecoder().decode(ContentCatalog.self, from: data)
    }

    func questions(lessonKey: String) -> [Question] {
        if let q = questionCache[lessonKey] { return q }
        guard let ref = catalog.lesson(key: lessonKey), let path = ref.lesson.questions else { return [] }
        do {
            let data = try Data(contentsOf: root.appendingPathComponent(path))
            let q = try JSONDecoder().decode([Question].self, from: data)
            questionCache[lessonKey] = q
            return q
        } catch {
            problems.append("أسئلة \(lessonKey): \(error.localizedDescription)")
            return []
        }
    }

    func image(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        return NSImage(contentsOf: root.appendingPathComponent(path))
    }

    private func pdf(subject: Subject, fileId: String) -> (PDFDocument, ContentFile)? {
        guard let f = subject.file(id: fileId) else { return nil }
        let key = "\(subject.id)/\(fileId)"
        if let d = pdfCache[key] { return (d, f) }
        guard let d = PDFDocument(url: root.appendingPathComponent(f.pdf)) else { return nil }
        pdfCache[key] = d
        return (d, f)
    }

    /// مستند فيه صفحات الدرس بس (من كل النطاقات)، مع الرقم المطبوع لكل صفحة.
    func lessonDocument(_ ref: LessonRef) -> LessonDocument? {
        let doc = PDFDocument()
        var labels: [String] = []
        for r in ref.lesson.ranges {
            guard let pair = pdf(subject: ref.subject, fileId: r.file) else { return nil }
            let (src, file) = pair
            for i in r.from...max(r.from, r.to) {
                guard let page = src.page(at: i - 1)?.copy() as? PDFPage else { return nil }
                doc.insert(page, at: doc.pageCount)
                labels.append(String(i - file.pageOffset))
            }
        }
        return doc.pageCount > 0 ? LessonDocument(document: doc, printedLabels: labels) : nil
    }
}

struct LessonDocument {
    let document: PDFDocument
    let printedLabels: [String]
}

/// مكان ملف الإجابات في نسخة التطوير. في النسخة النهائية الملف عند الحارس بس
/// (/Library/Application Support/StudyLockGuard/، root، 600) والتطبيق ما يقراه أبداً.
enum DevPaths {
    static var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("StudyLock-Dev", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var answersPack: URL { supportDir.appendingPathComponent("StudyLock-Answers.pack") }
    static var stateDir: URL { supportDir.appendingPathComponent("state", isDirectory: true) }
    static var notesDir: URL {
        let d = supportDir.appendingPathComponent("notes", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func loadAnswers() throws -> AnswerPack {
        let data = try Data(contentsOf: answersPack)
        return try JSONDecoder().decode(AnswerPack.self, from: data)
    }
}

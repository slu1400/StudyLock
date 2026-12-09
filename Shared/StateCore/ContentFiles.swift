import Foundation

/// قراءة ملفات المحتوى (JSON بس). يستخدمها التطبيق والحارس.
public enum ContentFiles {
    public static func loadCatalog(root: URL) throws -> ContentCatalog {
        let data = try Data(contentsOf: root.appendingPathComponent("subjects.json"))
        return try JSONDecoder().decode(ContentCatalog.self, from: data)
    }

    public static func loadQuestions(root: URL, catalog: ContentCatalog, lessonKey: String) -> [Question] {
        guard let ref = catalog.lesson(key: lessonKey), let path = ref.lesson.questions,
              let data = try? Data(contentsOf: root.appendingPathComponent(path)) else { return [] }
        return (try? JSONDecoder().decode([Question].self, from: data)) ?? []
    }

    public static func loadAnswers(_ url: URL) throws -> AnswerPack {
        try JSONDecoder().decode(AnswerPack.self, from: Data(contentsOf: url))
    }
}

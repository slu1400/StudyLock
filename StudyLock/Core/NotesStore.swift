import SwiftUI
import AppKit

// MARK: - شكل الملاحظة المحفوظ

/// قطعة نص بتنسيقها، أو صورة (رقمها في مجلد الصور).
struct NoteRun: Codable, Hashable {
    var t: String?
    var b: Bool?
    var h: Bool?
    var img: String?
}

/// سطر (فقرة): نص عادي، عنوان، نقطة، أو مهمة بصح.
struct NotePara: Codable, Hashable {
    enum Kind: String, Codable { case body, heading, bullet, check }
    var k: Kind = .body
    var done: Bool?
    var runs: [NoteRun] = []

    var text: String { runs.compactMap(\.t).joined() }
}

struct Note: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title = ""
    var lessonKey: String?
    var subjectId: String?
    var created = Date()
    var updated = Date()
    var paras: [NotePara] = [NotePara()]

    var plain: String { paras.map(\.text).joined(separator: "\n") }
    var images: [String] { paras.flatMap { $0.runs.compactMap(\.img) } }

    /// العنوان اللي ينعرض: المكتوب، أو أول سطر فيه كلام.
    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if let first = paras.map({ $0.text.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) { return String(first.prefix(60)) }
        return "ملاحظة بدون عنوان"
    }

    /// سطرين من الكلام تحت العنوان في القائمة.
    var snippet: String {
        var lines = paras.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if title.trimmingCharacters(in: .whitespaces).isEmpty, !lines.isEmpty { lines.removeFirst() }
        return lines.prefix(3).joined(separator: " · ")
    }

    var checkCounts: (done: Int, total: Int) {
        let checks = paras.filter { $0.k == .check }
        return (checks.filter { $0.done == true }.count, checks.count)
    }
}

// MARK: - المخزن

/// كل الملاحظات: كل ملاحظة مربوطة بدرس أو مادة (أو عامة)، وتنحفظ في ملف واحد مع مجلد صور.
@MainActor @Observable
final class NotesStore {
    static let shared = NotesStore()

    private(set) var notes: [Note] = []
    /// الملاحظة المفتوحة (تبقى مفتوحة لو سكّرت الأداة ورجعت لها).
    var openId: String?
    private var loaded = false
    private var saveTask: Task<Void, Never>?

    private struct Saved: Codable { var version: Int; var notes: [Note] }

    static var fileURL: URL { DevPaths.notesDir.appendingPathComponent("notes-v3.json") }
    static var imagesDir: URL {
        let d = DevPaths.notesDir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func imageURL(_ id: String) -> URL { imagesDir.appendingPathComponent(id + ".png") }

    func loadIfNeeded(catalog: ContentCatalog?) {
        guard !loaded else { return }
        loaded = true
        if let d = try? Data(contentsOf: Self.fileURL), let s = try? Self.decoder.decode(Saved.self, from: d) {
            notes = s.notes
            return
        }
        notes = LegacyNotes.migrate(catalog: catalog)
        saveNow()
    }

    func note(_ id: String?) -> Note? {
        guard let id else { return nil }
        return notes.first { $0.id == id }
    }

    @discardableResult
    func create(lessonKey: String?, subjectId: String?) -> Note {
        let n = Note(lessonKey: lessonKey, subjectId: subjectId)
        notes.insert(n, at: 0)
        scheduleSave()
        return n
    }

    func update(_ id: String, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var n = notes[i]
        change(&n)
        guard n != notes[i] else { return }
        n.updated = Date()
        notes[i] = n
        scheduleSave()
    }

    func delete(_ id: String) {
        guard let n = note(id) else { return }
        for img in n.images { try? FileManager.default.removeItem(at: Self.imageURL(img)) }
        notes.removeAll { $0.id == id }
        scheduleSave()
    }

    /// يحفظ صورة PNG ويرجع رقمها.
    static func storeImage(_ image: NSImage) -> String? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let id = UUID().uuidString
        do { try png.write(to: imageURL(id)) } catch { return nil }
        return id
    }

    // MARK: الحفظ

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard let d = try? Self.encoder.encode(Saved(version: 3, notes: notes)) else { return }
        try? d.write(to: Self.fileURL, options: .atomic)
    }

    // MARK: لنسخة التطوير (صور CI)

    func devSample(lessonKey: String?, subjectId: String?) -> Note {
        if let n = notes.first(where: { $0.title == "ملخص الدرس" }) { return n }
        var n = create(lessonKey: lessonKey, subjectId: subjectId)
        n.title = "ملخص الدرس"
        n.paras = [
            NotePara(k: .heading, runs: [NoteRun(t: "أهم الأفكار")]),
            NotePara(k: .body, runs: [NoteRun(t: "الاحتمال = "), NoteRun(t: "عدد النواتج المطلوبة ÷ عدد عناصر فضاء العينة", b: true)]),
            NotePara(k: .bullet, runs: [NoteRun(t: "انتبه: "), NoteRun(t: "الحوادث المستقلة", h: true), NoteRun(t: " نضرب احتمالاتها")]),
            NotePara(k: .bullet, runs: [NoteRun(t: "المتنافية: نجمع")]),
            NotePara(k: .heading, runs: [NoteRun(t: "قبل الاختبار")]),
            NotePara(k: .check, done: true, runs: [NoteRun(t: "حل أسئلة صفحة 88")]),
            NotePara(k: .check, done: false, runs: [NoteRun(t: "راجع سؤال 13 مرة ثانية")]),
        ]
        update(n.id) { $0 = n }
        return n
    }
}

// MARK: - النقل من الملاحظات القديمة

struct Stroke: Codable, Hashable {
    var points: [CGPoint]
    var color: Int?
}

struct NoteShot: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var date: Date
}

/// الألوان الثابتة للرسم (على خلفية بيضاء عشان تبان في الوضع الليلي بعد).
@MainActor
enum SketchInk {
    static let hexes: [UInt32] = [0x0B2E33, 0x0C7A6E, 0xB42318, 0x2B64B0]
    static func color(_ i: Int?) -> NSColor { NSColor(hex: hexes[min(max(0, i ?? 0), hexes.count - 1)]) }

    /// يرسم الخطوط في صورة على قد الرسم.
    static func render(_ strokes: [Stroke], canvas: CGSize? = nil) -> NSImage? {
        let pts = strokes.flatMap(\.points)
        guard !pts.isEmpty else { return nil }
        let pad: CGFloat = 16
        let rect: CGRect
        if let canvas { rect = CGRect(origin: .zero, size: canvas) } else {
            let xs = pts.map(\.x), ys = pts.map(\.y)
            rect = CGRect(x: xs.min()! - pad, y: ys.min()! - pad, width: max(80, xs.max()! - xs.min()! + pad * 2), height: max(60, ys.max()! - ys.min()! + pad * 2))
        }
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.width * scale), pixelsHigh: Int(rect.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = rect.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: CGRect(origin: .zero, size: rect.size), xRadius: 12, yRadius: 12).fill()
        for s in strokes {
            let p = NSBezierPath()
            p.lineWidth = 2.5; p.lineCapStyle = .round; p.lineJoinStyle = .round
            // نقاط الرسم من فوق، والرسم هنا من تحت.
            for (i, pt) in s.points.enumerated() {
                let q = CGPoint(x: pt.x - rect.minX, y: rect.height - (pt.y - rect.minY))
                if i == 0 { p.move(to: q) } else { p.line(to: q) }
            }
            if s.points.count == 1, let f = s.points.first {
                let q = CGPoint(x: f.x - rect.minX, y: rect.height - (f.y - rect.minY))
                p.line(to: CGPoint(x: q.x + 0.5, y: q.y))
            }
            color(s.color).setStroke()
            p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: rect.size)
        img.addRepresentation(rep)
        return img
    }
}

@MainActor
enum LegacyNotes {
    private struct Block: Codable {
        enum Kind: String, Codable { case text, sketch, shot }
        var kind: Kind
        var text: String?
        var strokes: [Stroke]?
        var shot: NoteShot?
    }
    private struct SavedV2: Codable { var version: Int; var blocks: [Block] }
    private struct SavedV1: Codable { var text: String; var strokes: [Stroke]; var shots: [NoteShot]? }
    private struct PerLesson: Codable { var text: String }

    private static var oldShots: URL { DevPaths.notesDir.appendingPathComponent("shots", isDirectory: true) }

    /// الملفات القديمة تبقى مكانها (نسخة احتياطية)، وننسخ منها لملاحظات جديدة.
    static func migrate(catalog: ContentCatalog?) -> [Note] {
        let dir = DevPaths.notesDir
        let all = dir.appendingPathComponent("notes-all.json")
        var out: [Note] = []
        if let d = try? Data(contentsOf: all) {
            var paras: [NotePara] = []
            if let v2 = try? JSONDecoder().decode(SavedV2.self, from: d) {
                for b in v2.blocks { paras += convert(b) }
            } else if let v1 = try? JSONDecoder().decode(SavedV1.self, from: d) {
                paras += textParas(v1.text)
                if let img = SketchInk.render(v1.strokes), let id = NotesStore.storeImage(img) { paras.append(NotePara(runs: [NoteRun(img: id)])) }
                for s in v1.shots ?? [] { paras += convert(Block(kind: .shot, shot: s)) }
            }
            while let last = paras.last, last.runs.allSatisfy({ $0.img == nil }), last.text.trimmingCharacters(in: .whitespaces).isEmpty {
                paras.removeLast()
            }
            if !paras.isEmpty {
                let date = (try? all.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                out.append(Note(title: "ملاحظاتي السابقة", created: date, updated: date, paras: paras))
            }
        } else {
            // أقدم نسخة: ملف لكل درس. كل ملف يصير ملاحظة مربوطة بدرسه.
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "json" && f.lastPathComponent.hasPrefix("notes-") == false {
                guard let d = try? Data(contentsOf: f), let o = try? JSONDecoder().decode(PerLesson.self, from: d), !o.text.isEmpty else { continue }
                let key = f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: "/")
                let ref = catalog?.lesson(key: key)
                out.append(Note(title: ref?.lesson.title ?? "", lessonKey: ref == nil ? nil : key,
                                subjectId: ref?.subject.id ?? LessonKey.subjectId(key), paras: textParas(o.text)))
            }
        }
        return out
    }

    private static func convert(_ b: Block) -> [NotePara] {
        switch b.kind {
        case .text: return textParas(b.text ?? "")
        case .sketch:
            guard let img = SketchInk.render(b.strokes ?? []), let id = NotesStore.storeImage(img) else { return [] }
            return [NotePara(runs: [NoteRun(img: id)])]
        case .shot:
            guard let s = b.shot else { return [] }
            let src = oldShots.appendingPathComponent(s.id + ".png")
            guard FileManager.default.fileExists(atPath: src.path) else { return [] }
            let id = UUID().uuidString
            guard (try? FileManager.default.copyItem(at: src, to: NotesStore.imageURL(id))) != nil else { return [] }
            return [NotePara(runs: [NoteRun(img: id)]), NotePara(runs: [NoteRun(t: s.title)])]
        }
    }

    private static func textParas(_ s: String) -> [NotePara] {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        return t.components(separatedBy: "\n").map { line in
            if line.hasPrefix("— ") { return NotePara(k: .heading, runs: [NoteRun(t: String(line.dropFirst(2)))]) }
            if line.hasPrefix("- ") || line.hasPrefix("• ") { return NotePara(k: .bullet, runs: [NoteRun(t: String(line.dropFirst(2)))]) }
            return NotePara(runs: line.isEmpty ? [] : [NoteRun(t: line)])
        }
    }
}

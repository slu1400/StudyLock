import Foundation

public protocol StateStore: AnyObject {
    func load() -> CoreState?
    func save(_ state: CoreState)
}

public final class MemoryStateStore: StateStore {
    public var saved: CoreState?
    public init(_ s: CoreState? = nil) { saved = s }
    public func load() -> CoreState? { saved }
    public func save(_ state: CoreState) { saved = state }
}

/// يحفظ الحالة في ملف JSON مع ٣ نسخ احتياطية. لو الملف خرب، يرجع لآخر نسخة سليمة.
/// في الحارس المجلد يكون `/Library/Application Support/StudyLockGuard/` بصلاحيات 600.
public final class FileStateStore: StateStore {
    public let directory: URL
    public let backups: Int
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
    private var saveCount = 0

    public init(directory: URL, backups: Int = 3) {
        self.directory = directory
        self.backups = backups
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
    }

    private func url(_ i: Int) -> URL {
        directory.appendingPathComponent(i == 0 ? "state.json" : "state.\(i).json")
    }

    public func load() -> CoreState? {
        for i in 0...backups {
            if let data = try? Data(contentsOf: url(i)), let s = try? decoder.decode(CoreState.self, from: data) {
                return s
            }
        }
        return nil
    }

    public func save(_ state: CoreState) {
        guard let data = try? encoder.encode(state) else { return }
        let fm = FileManager.default
        saveCount += 1
        // نسخة احتياطية كل ٣٠ حفظة تقريباً (كل ٥ دقائق مع الحفظ كل ١٠ ثواني).
        if saveCount % 30 == 1, fm.fileExists(atPath: url(0).path) {
            for i in stride(from: backups, to: 0, by: -1) {
                let src = url(i - 1), dst = url(i)
                if fm.fileExists(atPath: src.path) {
                    try? fm.removeItem(at: dst)
                    try? fm.copyItem(at: src, to: dst)
                }
            }
        }
        try? data.write(to: url(0), options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(0).path)
    }
}

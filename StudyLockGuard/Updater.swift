import Foundation
import CryptoKit
import Darwin

// التحديث التلقائي: الحارس (root) هو اللي يحدّث، لأن التطبيق في /Applications ملك root والطالب ما يقدر يعدله.
//
// كل ٦ ساعات (وبعد ٣ دقائق من التشغيل، ولما التطبيق يطلب):
// ١) يقرا إصدار «latest» من مستودع GitHub الخاص برمز محفوظ عنده (update.json، root، 600).
// ٢) يقرا StudyLock-version.json، ولو رقم البناء أكبر من المثبت ينزّل StudyLock-update.zip ويتأكد من SHA-256.
// ٣) يفك الملف ويفحصه: رقم البناء، معرّف التطبيق، الحارس الجديد يشتغل، المحتوى والإجابات تنقرا.
// ٤) ينتظر وقت آمن (مو وسط اختبار)، ثم يبدّل التطبيق والحارس والإجابات ويحتفظ بنسخة احتياطية،
//    ويسكّر التطبيق ويطلع. launchd يشغّل الحارس الجديد، والحارس الجديد يرجّع التطبيق.
// ٥) لو الحارس الجديد ما قدر يقرا المحتوى أو يفتح السوكت: يرجّع النسخة القديمة بنفسه.

struct UpdateSettings: Codable {
    var token: String
    var repo: String?
    /// للتجربة بس (CI): إصدار غير «latest».
    var tag: String?
}

struct UpdateManifest: Codable {
    var build: Int
    var version: String?
    var sha256: String
    var asset: String?
}

private struct AppliedMarker: Codable {
    var from: Int
    var to: Int
    var at: Date
}

final class Updater: NSObject, URLSessionTaskDelegate {
    static let defaultRepo = "slu1400/StudyLock"
    static let releaseTag = "latest"
    static let manifestName = "StudyLock-version.json"
    static let zipName = "StudyLock-update.zip"
    static let checkInterval: TimeInterval = 6 * 3600
    static let retryInterval: TimeInterval = 30 * 60

    let config: GuardConfig
    let log: GuardLog
    let engineQueue: DispatchQueue
    /// يُستدعى على engineQueue: هل الوقت مناسب نبدّل التطبيق؟
    let isSafeToApply: () -> Bool
    /// يُستدعى على engineQueue قبل ما يطلع الحارس (حفظ الحالة).
    let prepareExit: () -> Void

    private let queue = DispatchQueue(label: "studylock.update")
    private let lock = NSLock()
    private var _status: UpdateStatus
    private var timer: DispatchSourceTimer?
    private var staged: (manifest: UpdateManifest, dir: URL)?
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 30 * 60
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    private static var workDir: URL { GuardPaths.updatesDir }
    private static var backupDir: URL { workDir.appendingPathComponent("backup", isDirectory: true) }
    private static var stagingDir: URL { workDir.appendingPathComponent("staged", isDirectory: true) }
    private static var markerFile: URL { workDir.appendingPathComponent("applied.json") }

    init(config: GuardConfig, log: GuardLog, engineQueue: DispatchQueue,
         isSafeToApply: @escaping () -> Bool, prepareExit: @escaping () -> Void) {
        self.config = config
        self.log = log
        self.engineQueue = engineQueue
        self.isSafeToApply = isSafeToApply
        self.prepareExit = prepareExit
        let v = Self.installedVersion(appPath: config.appPath)
        _status = UpdateStatus(installedVersion: v.version, installedBuild: v.build,
                               enabled: Self.loadSettings() != nil, message: "")
        super.init()
        _status.message = _status.enabled ? "ما تحقق بعد" : Self.disabledMessage
    }

    static let disabledMessage = "التحديث التلقائي مو مفعّل: أدخل رمز GitHub من «التحديثات» في لوحة الشخص الثاني."

    var status: UpdateStatus {
        lock.lock(); defer { lock.unlock() }
        return _status
    }

    private func setStatus(_ body: (inout UpdateStatus) -> Void) {
        lock.lock(); body(&_status); lock.unlock()
    }

    // MARK: - الجدولة

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 180, repeating: Self.checkInterval)
        t.setEventHandler { [weak self] in self?.check() }
        t.resume()
        timer = t
    }

    func checkSoon() {
        queue.async { [weak self] in self?.check() }
    }

    private func retryLater(_ seconds: TimeInterval) {
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.check() }
    }

    // MARK: - الرمز

    static func loadSettings() -> UpdateSettings? {
        guard let data = try? Data(contentsOf: GuardPaths.updateSettings),
              let s = try? JSONDecoder().decode(UpdateSettings.self, from: data),
              !s.token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    /// يحفظ الرمز (أو يمسحه لو فاضي) ويتحقق مباشرة.
    func saveToken(_ token: String) throws {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = GuardPaths.updateSettings
        if t.isEmpty {
            try? FileManager.default.removeItem(at: url)
            setStatus { $0.enabled = false; $0.message = Self.disabledMessage }
            log.write("التحديث: انمسح الرمز")
            return
        }
        var s = Self.loadSettings() ?? UpdateSettings(token: t, repo: nil)
        s.token = t
        let data = try JSONEncoder().encode(s)
        let tmp = url.appendingPathExtension("tmp")
        FileManager.default.createFile(atPath: tmp.path, contents: nil, attributes: [.posixPermissions: 0o600])
        try data.write(to: tmp)
        chmod(tmp.path, 0o600)
        guard rename(tmp.path, url.path) == 0 else { throw EngineError.notAllowedNow }
        setStatus { $0.enabled = true; $0.message = "انحفظ الرمز، جاري التحقق…" }
        log.write("التحديث: انحفظ رمز جديد")
        checkSoon()
    }

    // MARK: - التحقق

    private func check() {
        guard let settings = Self.loadSettings() else {
            setStatus { $0.enabled = false; $0.message = Self.disabledMessage }
            return
        }
        let installed = Self.installedVersion(appPath: config.appPath)
        setStatus {
            $0.enabled = true; $0.checking = true
            $0.installedBuild = installed.build; $0.installedVersion = installed.version
        }
        defer { setStatus { $0.checking = false; $0.lastCheck = Date() } }
        do {
            let repo = settings.repo ?? Self.defaultRepo
            let assets = try releaseAssets(repo: repo, tag: settings.tag ?? Self.releaseTag, token: settings.token)
            guard let manifestAsset = assets.first(where: { $0.name == Self.manifestName }) else {
                setStatus { $0.message = "الإصدار على GitHub ما فيه ملف التحديث بعد. بيحاول بعد شوي." }
                retryLater(Self.retryInterval)
                return
            }
            let mData = try download(manifestAsset.url, token: settings.token)
            let manifest = try JSONDecoder().decode(UpdateManifest.self, from: mData)
            setStatus { $0.latestBuild = manifest.build }
            guard manifest.build > installed.build else {
                setStatus { $0.waiting = false; $0.message = "عندك آخر نسخة." }
                return
            }
            if let s = staged, s.manifest.build == manifest.build {
                tryApply()
                return
            }
            let zipName = manifest.asset ?? Self.zipName
            guard let zipAsset = assets.first(where: { $0.name == zipName }) else {
                setStatus { $0.message = "النسخة \(manifest.build) لسا ترفع على GitHub. بيحاول بعد شوي." }
                retryLater(Self.retryInterval)
                return
            }
            setStatus { $0.message = "جاري تنزيل النسخة \(manifest.version ?? String(manifest.build))…" }
            log.write("التحديث: تنزيل البناء \(manifest.build) (المثبت \(installed.build))")
            let dir = try downloadAndStage(zipAsset, manifest: manifest, token: settings.token)
            staged = (manifest, dir)
            log.write("التحديث: البناء \(manifest.build) جاهز")
            tryApply()
        } catch let e as UpdateError {
            setStatus { $0.message = e.message }
            log.write("التحديث: \(e.message)")
            retryLater(Self.retryInterval)
        } catch {
            setStatus { $0.message = "ما قدر يتحقق: \(error.localizedDescription)" }
            log.write("التحديث: خطأ \(error)")
            retryLater(Self.retryInterval)
        }
    }

    struct UpdateError: Error { let message: String }
    private struct Asset { let name: String; let url: URL }

    private func apiRequest(_ url: URL, token: String, accept: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue(accept, forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        r.setValue("StudyLockGuard", forHTTPHeaderField: "User-Agent")
        return r
    }

    private func releaseAssets(repo: String, tag: String, token: String) throws -> [Asset] {
        let url = URL(string: "https://api.github.com/repos/\(repo)/releases/tags/\(tag)")!
        let (data, code) = try fetch(apiRequest(url, token: token, accept: "application/vnd.github+json"))
        switch code {
        case 200: break
        case 401: throw UpdateError(message: "رمز GitHub غلط أو انتهى. أدخل رمز جديد من «التحديثات».")
        case 403, 404: throw UpdateError(message: "الرمز ما يقدر يوصل للإصدارات (\(code)). تأكد إنه على مستودع StudyLock وصلاحية Contents: Read.")
        default: throw UpdateError(message: "GitHub رد بـ\(code). بيحاول بعد شوي.")
        }
        struct Release: Decodable { struct A: Decodable { let name: String; let url: String }; let assets: [A] }
        let rel = try JSONDecoder().decode(Release.self, from: data)
        return rel.assets.compactMap { a in URL(string: a.url).map { Asset(name: a.name, url: $0) } }
    }

    private func download(_ url: URL, token: String) throws -> Data {
        let (data, code) = try fetch(apiRequest(url, token: token, accept: "application/octet-stream"))
        guard code == 200 else { throw UpdateError(message: "تنزيل ملف التحديث فشل (\(code)).") }
        return data
    }

    private func fetch(_ req: URLRequest) throws -> (Data, Int) {
        let sem = DispatchSemaphore(value: 0)
        var result: Result<(Data, Int), Error> = .failure(UpdateError(message: "ما فيه رد"))
        session.dataTask(with: req) { data, resp, err in
            if let err { result = .failure(err) }
            else { result = .success((data ?? Data(), (resp as? HTTPURLResponse)?.statusCode ?? 0)) }
            sem.signal()
        }.resume()
        sem.wait()
        return try result.get()
    }

    private func downloadFile(_ req: URLRequest, to dest: URL) throws -> Int {
        let sem = DispatchSemaphore(value: 0)
        var result: Result<Int, Error> = .failure(UpdateError(message: "ما فيه رد"))
        session.downloadTask(with: req) { tmp, resp, err in
            if let err { result = .failure(err) }
            else if let tmp {
                try? FileManager.default.removeItem(at: dest)
                do { try FileManager.default.moveItem(at: tmp, to: dest); result = .success((resp as? HTTPURLResponse)?.statusCode ?? 0) }
                catch { result = .failure(error) }
            }
            sem.signal()
        }.resume()
        sem.wait()
        return try result.get()
    }

    /// أصول GitHub تحوّل لرابط تخزين موقّع على دومين ثاني: ما نرسل الرمز له.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var r = request
        if r.url?.host != "api.github.com" { r.setValue(nil, forHTTPHeaderField: "Authorization") }
        completionHandler(r)
    }

    // MARK: - التنزيل والفحص

    private func downloadAndStage(_ asset: Asset, manifest: UpdateManifest, token: String) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.workDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(Self.workDir.path, 0o700)
        let zip = Self.workDir.appendingPathComponent("download.zip")
        defer { try? fm.removeItem(at: zip) }
        let code = try downloadFile(apiRequest(asset.url, token: token, accept: "application/octet-stream"), to: zip)
        guard code == 200 else { throw UpdateError(message: "تنزيل التحديث فشل (\(code)).") }

        let data = try Data(contentsOf: zip, options: .alwaysMapped)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == manifest.sha256.lowercased() else { throw UpdateError(message: "ملف التحديث خربان (SHA-256 ما تطابق). بيحاول بعد شوي.") }

        let dir = Self.stagingDir
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]).status == 0 else {
            throw UpdateError(message: "ما قدر يفك ملف التحديث.")
        }
        try validate(dir: dir, manifest: manifest)
        return dir
    }

    private func validate(dir: URL, manifest: UpdateManifest) throws {
        let fm = FileManager.default
        let app = dir.appendingPathComponent("StudyLock.app")
        let pack = dir.appendingPathComponent("StudyLock-Answers.pack")
        let newVersion = Self.installedVersion(appPath: app.path)
        guard newVersion.build == manifest.build else {
            throw UpdateError(message: "رقم البناء داخل التحديث (\(newVersion.build)) ما يطابق \(manifest.build).")
        }
        let oldID = Bundle(path: config.appPath)?.bundleIdentifier
        let newID = Bundle(path: app.path)?.bundleIdentifier
        guard newID == "com.moj.studylock", oldID == nil || oldID == newID else {
            throw UpdateError(message: "التحديث مو لنفس التطبيق.")
        }
        let guardExe = app.appendingPathComponent("Contents/MacOS/StudyLockGuard")
        guard fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/StudyLock").path),
              fm.isExecutableFile(atPath: guardExe.path) else {
            throw UpdateError(message: "التحديث ناقص (التطبيق أو الحارس).")
        }
        Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        let probe = Self.run(guardExe.path, ["--version"])
        guard probe.status == 0 else { throw UpdateError(message: "الحارس الجديد ما اشتغل في الفحص.") }
        do {
            let root = app.appendingPathComponent("Contents/Resources/Content")
            _ = try ContentFiles.loadCatalog(root: root)
            _ = try ContentFiles.loadAnswers(pack)
        } catch {
            throw UpdateError(message: "محتوى التحديث ما انقرا: \(error)")
        }
    }

    // MARK: - التبديل

    private func tryApply() {
        guard let s = staged else { return }
        var applied = false
        engineQueue.sync {
            guard isSafeToApply() else { return }
            applied = true
            apply(manifest: s.manifest, dir: s.dir)   // يطلع من الحارس لو نجح
        }
        if !applied {
            setStatus { $0.waiting = true; $0.message = "النسخة \(s.manifest.version ?? String(s.manifest.build)) جاهزة، تنزل بعد ما يخلص الاختبار." }
            queue.asyncAfter(deadline: .now() + 60) { [weak self] in self?.tryApply() }
        }
    }

    /// يشتغل على engineQueue: ما فيه طلبات من التطبيق وقت التبديل.
    private func apply(manifest: UpdateManifest, dir: URL) {
        let fm = FileManager.default
        let appURL = URL(fileURLWithPath: config.appPath)
        let newApp = dir.appendingPathComponent("StudyLock.app")
        let newPack = dir.appendingPathComponent("StudyLock-Answers.pack")
        let guardPath = GuardPaths.supportDir.appendingPathComponent("StudyLockGuard")
        let backup = Self.backupDir
        let oldBuild = Self.installedVersion(appPath: config.appPath).build

        Self.run("/usr/sbin/chown", ["-R", "root:wheel", newApp.path])
        Self.run("/bin/chmod", ["-R", "go-w", newApp.path])

        try? fm.removeItem(at: backup)
        do {
            try fm.createDirectory(at: backup, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.copyItem(at: guardPath, to: backup.appendingPathComponent("StudyLockGuard"))
            if fm.fileExists(atPath: GuardPaths.answersPack.path) {
                try fm.copyItem(at: GuardPaths.answersPack, to: backup.appendingPathComponent("StudyLock-Answers.pack"))
            }
            try fm.moveItem(at: appURL, to: backup.appendingPathComponent("StudyLock.app"))
        } catch {
            log.write("التحديث: النسخة الاحتياطية فشلت: \(error)")
            if !fm.fileExists(atPath: appURL.path) {
                try? fm.moveItem(at: backup.appendingPathComponent("StudyLock.app"), to: appURL)
            }
            setStatus { $0.message = "التبديل ما نجح، بيحاول بعدين." }
            return
        }
        do {
            try fm.moveItem(at: newApp, to: appURL)
            try Self.replace(guardPath, with: appURL.appendingPathComponent("Contents/MacOS/StudyLockGuard"), mode: 0o700)
            try Self.replace(GuardPaths.answersPack, with: newPack, mode: 0o600)
            let marker = AppliedMarker(from: oldBuild, to: manifest.build, at: Date())
            try JSONEncoder().encode(marker).write(to: Self.markerFile)
        } catch {
            log.write("التحديث: التبديل فشل، أرجّع القديم: \(error)")
            Self.restoreBackup(appPath: config.appPath, log: log)
            setStatus { $0.message = "التبديل ما نجح، رجعت النسخة القديمة." }
            return
        }
        staged = nil
        try? fm.removeItem(at: dir)
        log.write("التحديث: ركّبت البناء \(manifest.build) بدل \(oldBuild). أسكّر التطبيق وأعيد تشغيل الحارس.")
        // التطبيق القديم (انتقل للنسخة الاحتياطية) ينسكّر، والحارس الجديد يشغّل التطبيق الجديد.
        let oldPrefix = backup.appendingPathComponent("StudyLock.app").path + "/"
        let appPrefix = config.appPath + "/"
        for p in Processes.all() where p.uid == config.studentUID && (p.path.hasPrefix(oldPrefix) || p.path.hasPrefix(appPrefix)) {
            kill(p.pid, SIGKILL)
        }
        prepareExit()
        exit(0)   // launchd (KeepAlive) يشغّل الحارس الجديد
    }

    private static func replace(_ target: URL, with source: URL, mode: mode_t) throws {
        let tmp = target.appendingPathExtension("new")
        try? FileManager.default.removeItem(at: tmp)
        try FileManager.default.copyItem(at: source, to: tmp)
        chown(tmp.path, 0, 0)
        chmod(tmp.path, mode)
        guard rename(tmp.path, target.path) == 0 else { throw UpdateError(message: "rename \(target.lastPathComponent)") }
    }

    // MARK: - بعد إعادة التشغيل

    /// يُستدعى بعد ما يشتغل السوكت: التحديث نجح، نمسح النسخة الاحتياطية.
    static func finishPendingUpdate(log: GuardLog) {
        guard let data = try? Data(contentsOf: markerFile),
              let m = try? JSONDecoder().decode(AppliedMarker.self, from: data) else { return }
        try? FileManager.default.removeItem(at: markerFile)
        try? FileManager.default.removeItem(at: backupDir)
        log.write("التحديث: اشتغل البناء \(m.to) (كان \(m.from))")
    }

    /// يُستدعى لو الحارس ما قدر يبدأ بعد تحديث: يرجّع النسخة القديمة. يرجع true لو رجّع.
    @discardableResult
    static func rollbackIfPending(appPath: String, log: GuardLog) -> Bool {
        guard FileManager.default.fileExists(atPath: markerFile.path) else { return false }
        try? FileManager.default.removeItem(at: markerFile)
        log.write("التحديث: الحارس الجديد ما اشتغل، أرجّع النسخة القديمة")
        return restoreBackup(appPath: appPath, log: log)
    }

    @discardableResult
    private static func restoreBackup(appPath: String, log: GuardLog) -> Bool {
        let fm = FileManager.default
        let backup = backupDir
        let oldApp = backup.appendingPathComponent("StudyLock.app")
        guard fm.fileExists(atPath: oldApp.path) else { log.write("التحديث: ما فيه نسخة احتياطية"); return false }
        let appURL = URL(fileURLWithPath: appPath)
        let failed = workDir.appendingPathComponent("failed.app")
        try? fm.removeItem(at: failed)
        if fm.fileExists(atPath: appURL.path) { try? fm.moveItem(at: appURL, to: failed) }
        do { try fm.moveItem(at: oldApp, to: appURL) } catch { log.write("التحديث: ما قدرت أرجّع التطبيق: \(error)"); return false }
        let g = backup.appendingPathComponent("StudyLockGuard")
        if fm.fileExists(atPath: g.path) {
            try? replace(GuardPaths.supportDir.appendingPathComponent("StudyLockGuard"), with: g, mode: 0o700)
        }
        let p = backup.appendingPathComponent("StudyLock-Answers.pack")
        if fm.fileExists(atPath: p.path) { try? replace(GuardPaths.answersPack, with: p, mode: 0o600) }
        try? fm.removeItem(at: failed)
        try? fm.removeItem(at: backup)
        log.write("التحديث: رجعت النسخة القديمة")
        return true
    }

    // MARK: - أدوات

    static func installedVersion(appPath: String) -> (version: String, build: Int) {
        let plist = NSDictionary(contentsOfFile: appPath + "/Contents/Info.plist")
        let build = Int((plist?["CFBundleVersion"] as? String) ?? "") ?? 0
        let version = (plist?["CFBundleShortVersionString"] as? String) ?? "؟"
        return (version, build)
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

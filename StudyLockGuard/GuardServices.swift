import Foundation
import Darwin
import SystemConfiguration

// MARK: - السجل

final class GuardLog {
    private let queue = DispatchQueue(label: "studylock.log")
    private let formatter: ISO8601DateFormatter = ISO8601DateFormatter()

    func write(_ msg: String) {
        let line = "\(formatter.string(from: Date())) \(msg)\n"
        queue.async {
            let url = GuardPaths.logFile
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            } else {
                try? Data(line.utf8).write(to: url)
                chmod(url.path, 0o600)
            }
            FileHandle.standardError.write(Data(line.utf8))
        }
    }
}

// MARK: - السوكت

/// يستقبل الطلبات من التطبيق. يقبل بس من حساب الطالب (أو root)، والحارس يقرر كل شي.
final class GuardServer {
    let path: String
    let allowedUID: UInt32
    let log: GuardLog
    let handler: (Data) -> Data
    private var fd: Int32 = -1

    init(path: String, allowedUID: UInt32, log: GuardLog, handler: @escaping (Data) -> Data) {
        self.path = path; self.allowedUID = allowedUID; self.log = log; self.handler = handler
    }

    func start() throws {
        mkdir(GuardPaths.socketDir, 0o755)
        chown(GuardPaths.socketDir, 0, 0)
        chmod(GuardPaths.socketDir, 0o755)
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw UnixSocket.Failure.socket }
        var addr = UnixSocket.makeAddressPublic(path)
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard r == 0 else { throw UnixSocket.Failure.connect }
        // الطالب يقدر يتصل، والتحقق من هويته بعد الاتصال (getpeereid).
        chmod(path, 0o666)
        guard listen(fd, 16) == 0 else { throw UnixSocket.Failure.connect }
        let t = Thread { [weak self] in self?.acceptLoop() }
        t.name = "studylock.accept"
        t.start()
    }

    private func acceptLoop() {
        while true {
            let c = accept(fd, nil, nil)
            if c < 0 { if errno == EINTR { continue }; usleep(100_000); continue }
            DispatchQueue.global(qos: .userInitiated).async { [self] in serve(c) }
        }
    }

    private func serve(_ c: Int32) {
        defer { close(c) }
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(c, &uid, &gid) == 0, uid == 0 || uid == allowedUID else {
            log.write("رفض اتصال من uid \(uid)")
            return
        }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        guard let req = UnixSocket.readAll(c, limit: 4 * 1024 * 1024) else { return }
        _ = UnixSocket.writeAll(c, handler(req))
    }
}

extension UnixSocket {
    static func makeAddressPublic(_ path: String) -> sockaddr_un { makeAddress(path) }
}

// MARK: - العمليات

enum Processes {
    struct Info { let pid: pid_t; let uid: uid_t; let path: String }

    static func all() -> [Info] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard n > 0 else { return [] }
        var out: [Info] = []
        var pathBuf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(n)) where pid > 0 {
            var info = proc_bsdshortinfo()
            let sz = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, sz) == sz else { continue }
            guard proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 else { continue }
            out.append(Info(pid: pid, uid: info.pbsi_uid, path: String(cString: pathBuf)))
        }
        return out
    }
}

// MARK: - SessionEnforcer

/// وقت القفل: ينهي أي برنامج للطالب غير StudyLock وبرامج النظام الأساسية.
/// وطول الفترة: أدوات النظام (Terminal وActivity Monitor وغيرها) ممنوعة حتى وقت البريك.
final class SessionEnforcer {
    let config: GuardConfig
    let log: GuardLog
    private var baselineAgents: Set<String> = []

    /// ممنوعة طول الفترة (الطبقة الرابعة، بدل Screen Time).
    static let alwaysBlocked = [
        "/System/Applications/Utilities/Terminal.app", "/System/Applications/Utilities/Activity Monitor.app",
        "/System/Applications/Utilities/Script Editor.app", "/System/Applications/Automator.app",
        "/System/Applications/Shortcuts.app", "/System/Applications/Utilities/Console.app",
        "/Applications/iTerm.app", "/Applications/Warp.app", "/Applications/Utilities/Terminal.app",
        "/usr/bin/osascript", "/usr/bin/shortcuts", "/usr/bin/automator",
    ]

    /// وقت القفل: أي برنامج للطالب من هذي المسارات ينسكّر.
    static let lockedPrefixes = [
        "/Applications/", "/System/Applications/", "/System/Volumes/Preboot/Cryptexes/App/System/Applications/",
        "/Users/", "/opt/", "/usr/local/", "/private/tmp/", "/tmp/", "/private/var/folders/",
        "/bin/", "/usr/bin/python", "/usr/bin/perl", "/usr/bin/ruby", "/usr/bin/swift", "/usr/bin/node",
    ]

    init(config: GuardConfig, log: GuardLog) {
        self.config = config
        self.log = log
        recordBaseline()
    }

    private var studentHome: String {
        if let pw = getpwnam(config.studentUser), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return "/Users/\(config.studentUser)"
    }

    private var appExecutablePrefix: String { config.appPath.hasSuffix("/") ? config.appPath : config.appPath + "/" }

    func enforce(phase: Phase) {
        let active = phase != .setup && phase != .finished
        guard active else { return }
        let locked = phase.isLocked
        for p in Processes.all() where p.uid == config.studentUID {
            if p.path.hasPrefix(appExecutablePrefix) { continue }
            let blockedAlways = Self.alwaysBlocked.contains { p.path == $0 || p.path.hasPrefix($0 + "/") }
            let blockedNow = locked && Self.lockedPrefixes.contains { p.path.hasPrefix($0) }
            if blockedAlways || blockedNow {
                kill(p.pid, SIGKILL)
                log.write("سكّرت \(p.path) (pid \(p.pid))")
            }
        }
    }

    // MARK: فحص السكربتات

    private var agentsDir: String { studentHome + "/Library/LaunchAgents" }

    func recordBaseline() {
        baselineAgents = Set((try? FileManager.default.contentsOfDirectory(atPath: agentsDir)) ?? [])
    }

    /// عند كل رجوع للقفل: crontab الطالب، ومجلد LaunchAgents. أي شي جديد يتعطل ويتسجل.
    func onRelock() {
        let fm = FileManager.default
        try? fm.createDirectory(at: GuardPaths.quarantineDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let now = Set((try? fm.contentsOfDirectory(atPath: agentsDir)) ?? [])
        for name in now.subtracting(baselineAgents) {
            let src = agentsDir + "/" + name
            if let dict = NSDictionary(contentsOfFile: src), let label = dict["Label"] as? String {
                run("/bin/launchctl", ["bootout", "gui/\(config.studentUID)/\(label)"])
            }
            let dst = GuardPaths.quarantineDir.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(name)").path
            do { try fm.moveItem(atPath: src, toPath: dst); log.write("عطّلت LaunchAgent جديد: \(name)") }
            catch { log.write("ما قدرت أعطّل \(name): \(error)") }
        }
        let cron = run("/usr/bin/crontab", ["-u", config.studentUser, "-l"])
        if cron.status == 0, !cron.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let dst = GuardPaths.quarantineDir.appendingPathComponent("crontab-\(Int(Date().timeIntervalSince1970)).txt")
            try? cron.output.write(to: dst, atomically: true, encoding: .utf8)
            run("/usr/bin/crontab", ["-u", config.studentUser, "-r"])
            log.write("مسحت crontab الطالب")
        }
        enforce(phase: .studying)
    }

    @discardableResult
    func run(_ path: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

// MARK: - AppWatchdog

/// يشغّل التطبيق في جلسة الطالب، ويرجعه خلال ثواني لو انسكّر. ينتظر مدة تزيد لو انهار كثير.
final class AppWatchdog {
    let config: GuardConfig
    let log: GuardLog
    private var launches: [Date] = []
    private var nextAllowed = Date.distantPast

    init(config: GuardConfig, log: GuardLog) { self.config = config; self.log = log }

    private var consoleUID: uid_t? {
        var uid: uid_t = 0, gid: gid_t = 0
        guard let name = SCDynamicStoreCopyConsoleUser(nil, &uid, &gid) as String?, name != "loginwindow" else { return nil }
        return uid
    }

    private var appRunning: Bool {
        let exe = config.appPath + "/Contents/MacOS/StudyLock"
        return Processes.all().contains { $0.uid == config.studentUID && $0.path == exe }
    }

    /// التطبيق شغال بس ما يرد (معلّق): نسكّره، و`check` يشغّله من جديد.
    func killIfHung() {
        guard consoleUID == config.studentUID else { return }
        let exe = config.appPath + "/Contents/MacOS/StudyLock"
        for p in Processes.all() where p.uid == config.studentUID && p.path == exe {
            kill(p.pid, SIGKILL)
            log.write("التطبيق ما رد دقيقة وهو مقفل، سكّرته عشان يرجع (pid \(p.pid))")
        }
    }

    func check(phase: Phase) {
        guard phase != .finished, phase != .setup, consoleUID == config.studentUID, !appRunning, Date() >= nextAllowed else { return }
        launches = launches.filter { Date().timeIntervalSince($0) < 300 }
        launches.append(Date())
        if launches.count >= 3 {
            let wait = min(60.0, Double(launches.count - 2) * 10)
            nextAllowed = Date().addingTimeInterval(wait)
            log.write("التطبيق انسكّر \(launches.count) مرات في ٥ دقائق، أنتظر \(Int(wait)) ثانية")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["asuser", String(config.studentUID), "/usr/bin/sudo", "-u", config.studentUser, "/usr/bin/open", "-a", config.appPath]
        do { try p.run(); log.write("شغّلت التطبيق") } catch { log.write("ما قدرت أشغّل التطبيق: \(error)") }
    }
}

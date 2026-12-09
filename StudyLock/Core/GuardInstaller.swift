import Foundation
import AppKit

/// تثبيت الحارس من داخل التطبيق على نفس الحساب: يطلب كلمة سر الماك مرة وحدة.
enum GuardInstaller {
    static let packName = "StudyLock-Answers.pack"
    static let installedApp = "/Applications/StudyLock.app"

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: GuardPaths.socketPath) }

    /// يدوّر ملف الإجابات جنب التطبيق، أو في ملف الـDMG المفتوح، أو في التنزيلات وسطح المكتب.
    static func findPack() -> URL? {
        let fm = FileManager.default
        var candidates = [Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(packName)]
        if let vols = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil) {
            candidates += vols.map { $0.appendingPathComponent(packName) }
        }
        let home = fm.homeDirectoryForCurrentUser
        for d in ["Downloads", "Desktop", "Downloads/StudyLock", "Desktop/StudyLock"] {
            candidates.append(home.appendingPathComponent(d).appendingPathComponent(packName))
        }
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    @MainActor
    static func choosePack() -> URL? {
        let panel = NSOpenPanel()
        panel.message = "اختر ملف \(packName) (تلقاه داخل ملف الـDMG)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    enum InstallError: Error { case cancelled, failed(String) }

    /// يشغّل سكربت التثبيت بصلاحيات المدير (نافذة كلمة السر حقت النظام).
    static func install(pack: URL) async throws {
        guard let script = Bundle.main.url(forResource: "install-guard", withExtension: "sh", subdirectory: "Installer") else {
            throw InstallError.failed("سكربت التثبيت ناقص داخل التطبيق")
        }
        func q(_ s: String) -> String {
            "quoted form of \"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let user = NSUserName()
        let cmd = "do shell script \"/bin/bash \" & \(q(script.path)) & \" \" & \(q(user)) & \" \" & \(q(Bundle.main.bundleURL.path)) & \" \" & \(q(pack.path)) & \" 2>&1\" with prompt \"موج يحتاج كلمة سر الماك عشان يثبّت الحارس.\" with administrator privileges"
        let result: (Int32, String) = await Task.detached { () -> (Int32, String) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", cmd]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            do { try p.run() } catch { return (Int32(-1), error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
        if result.0 != 0 {
            if result.1.contains("-128") { throw InstallError.cancelled }
            throw InstallError.failed(result.1.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// لو التطبيق مفتوح من الـDMG أو من مكان ثاني: يفتح نسخة Applications ويسكّر هذي.
    @MainActor
    static func relaunchFromApplicationsIfNeeded() -> Bool {
        let here = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        guard here != installedApp else { return false }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: installedApp), configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }
}

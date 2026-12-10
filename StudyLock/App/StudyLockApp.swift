import SwiftUI
import AppKit

@main
struct StudyLockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // النوافذ يديرها KioskController بنفسه (نافذة بملء الشاشة على كل شاشة وقت القفل).
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: AppModel!
    private var kiosk: KioskController!
    private var monitors: [Any] = []
    /// يمنع App Nap: عداد التطبيق يبقى يمشي كل ثانية حتى لو النافذة مخفية وقت البريك.
    private var noNap: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MojFont.registerBundledFonts()
        noNap = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                      reason: "موج: عداد المذاكرة والبريك")
        MojPrefs.shared.apply()
        #if DEV_ESCAPE
        SnapshotRunner.resetStateIfNeeded()
        #endif
        model = AppModel()
        kiosk = KioskController(model: model)
        model.onWindowModeChange = { [weak self] in self?.kiosk.apply() }
        kiosk.apply()
        installMonitors()
        SystemStatus.shared.start()
        #if DEV_ESCAPE
        SnapshotRunner.run(model: model)
        #endif
    }

    private func installMonitors() {
        // أي لمس أو كتابة = نشاط. والاختصارات الخطرة تنبلع وقت القفل.
        let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved, .flagsChanged]
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self else { return event }
            self.model.userActivity()
            return self.kiosk.filter(event)
        }) { monitors.append(m) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // يرفض الإغلاق ما دام القفل شغال (حتى أثناء البريك: الحارس هو اللي يقرر).
        if model?.core == nil { return .terminateNow }
        if model.kioskBypassed { return .terminateNow }
        switch model.state.phase {
        case .setup, .finished: return .terminateNow
        default: return .terminateCancel
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidResignActive(_ notification: Notification) {
        kiosk?.reassertIfNeeded()
    }
}

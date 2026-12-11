import AppKit
import SwiftUI

/// النافذة اللي ما تتحرك ولا تتصغر، وتقبل الكيبورد حتى بدون إطار.
final class KioskWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var locked = false
    override func performMiniaturize(_ sender: Any?) { if !locked { super.performMiniaturize(sender) } }
    override func performClose(_ sender: Any?) { if !locked { super.performClose(sender) } }
    override func close() { if !locked { super.close() } }
}

final class CapsulePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// وضع الكشك حسب الحالة: مقفل (نافذة تغطي كل شاشة)، مفتوح مؤقتاً (كبسولة عائمة)، أو عادي.
@MainActor
final class KioskController {
    enum Mode: Equatable { case normal, locked, away, awayGuardian }

    private let model: AppModel
    private let mainWindow: KioskWindow
    private var secondaryWindows: [NSWindow] = []
    private var capsule: CapsulePanel?
    private(set) var mode: Mode = .normal
    private var screenObserver: Any?
    private var spaceObserver: Any?

    static let lockedOptions: NSApplication.PresentationOptions = [
        .hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit,
        .disableSessionTermination, .disableHideApplication, .disableAppleMenu,
    ]

    init(model: AppModel) {
        self.model = model
        mainWindow = KioskWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        mainWindow.title = "موج"
        mainWindow.titlebarAppearsTransparent = true
        mainWindow.titleVisibility = .hidden
        mainWindow.isReleasedWhenClosed = false
        mainWindow.minSize = NSSize(width: 1100, height: 720)
        mainWindow.contentView = NSHostingView(rootView: RootView().environment(model))
        mainWindow.center()
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply(force: true) }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                         object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reassertIfNeeded() }
        }
    }

    private var desiredMode: Mode {
        if model.core == nil { return model.kioskBypassed ? .normal : .locked }
        // الحارس ما يرد وقت القفل = يبقى مقفل.
        if model.core?.mode == .remote, !GuardInstaller.isInstalled { return .normal }
        if model.core?.guardLost == true, model.state.phase != .setup, model.state.phase != .finished, !model.kioskBypassed { return .locked }
        if model.kioskBypassed { return .normal }
        let phase = model.state.phase
        if model.loadError != nil && phase != .setup && phase != .finished { return .locked }
        if phase.isLocked { return .locked }
        if phase.isAway {
            if case .opening = model.awayTransition { return .locked }
            return model.showGuardian ? .awayGuardian : .away
        }
        return .normal
    }

    func apply(force: Bool = false) {
        let m = desiredMode
        // نافذة الرقم السري مستثناة من تسجيل الشاشة.
        mainWindow.sharingType = model.showGuardian ? .none : .readOnly
        let inset: CGFloat = m == .locked ? (mainWindow.screen ?? NSScreen.main)?.safeAreaInsets.top ?? 0 : (m == .normal || m == .awayGuardian ? 28 : 0)
        if model.topInset != inset { model.topInset = inset }
        guard force || m != mode else {
            if m == .locked { keepLockedWindowUp() }
            return
        }
        mode = m
        switch m {
        case .locked: enterLocked()
        case .away: enterAway()
        case .awayGuardian: enterAwayGuardian()
        case .normal: enterNormal()
        }
    }

    // MARK: - مقفل

    private func enterLocked() {
        hideCapsule()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        mainWindow.locked = true
        mainWindow.styleMask = [.borderless, .fullSizeContentView]
        mainWindow.level = .statusBar
        mainWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        mainWindow.isMovable = false
        mainWindow.hasShadow = false
        mainWindow.setFrame(Self.snapshotFrame ?? screen.frame, display: true)
        mainWindow.makeKeyAndOrderFront(nil)
        mainWindow.orderFrontRegardless()
        mainWindow.contentView?.needsDisplay = true
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = Self.lockedOptions
        rebuildSecondaryWindows(except: screen)
    }

    private func rebuildSecondaryWindows(except main: NSScreen) {
        secondaryWindows.forEach { $0.orderOut(nil) }
        secondaryWindows = NSScreen.screens.filter { $0 != main }.map { screen in
            let w = KioskWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.locked = true
            w.level = .statusBar
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
            w.contentView = NSHostingView(rootView: SecondaryDisplayView(screenID: id).environment(model))
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            return w
        }
    }

    private var lastKeepUp = Date.distantPast

    /// وقت القفل: لو النافذة اختفت أو التطبيق مو قدام (مثلاً بعد الرجوع من البريك والتفعيل ما مشى)،
    /// نرجعها. بدل ما تبقى الشاشة سودا والماوس بس.
    private func keepLockedWindowUp() {
        guard Date().timeIntervalSince(lastKeepUp) >= 3, model.state.screenOffAt == nil else { return }
        guard !mainWindow.isVisible || !NSApp.isActive || !mainWindow.isOnActiveSpace else { return }
        lastKeepUp = Date()
        if !mainWindow.isVisible { enterLocked() } else { reassertIfNeeded() }
    }

    /// لو حاول شي يطلع فوق التطبيق وقت القفل، نرجع للأمام.
    func reassertIfNeeded() {
        guard mode == .locked else { return }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow.makeKeyAndOrderFront(nil)
        mainWindow.orderFrontRegardless()
        NSApp.presentationOptions = Self.lockedOptions
    }

    // MARK: - مفتوح مؤقتاً

    private func enterAway() {
        clearLock()
        mainWindow.orderOut(nil)
        showCapsule()
    }

    private func enterAwayGuardian() {
        clearLock()
        hideCapsule()
        styleNormal(size: NSSize(width: 560, height: 760))
        mainWindow.sharingType = .none
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// جزيرة البريك فوق الشاشة ملزوقة بالنوتش (أو بنص الشريط العلوي إذا الشاشة بدون نوتش).
    private func showCapsule() {
        let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        var notchW: CGFloat = 0, notchH: CGFloat = 0
        if let screen, screen.safeAreaInsets.top > 0 {
            notchH = screen.safeAreaInsets.top
            if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
                notchW = max(0, screen.frame.width - l.width - r.width)
            }
        }
        let size = NSSize(width: 720, height: 260)
        let panel = capsule ?? {
            let p = CapsulePanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.hidesOnDeactivate = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.isMovable = false
            capsule = p
            return p
        }()
        panel.contentView = NSHostingView(rootView: AwayCapsuleView(notchWidth: notchW, notchHeight: notchH).environment(model))
        if let screen {
            let f = screen.frame
            panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
    }

    private func hideCapsule() { capsule?.orderOut(nil) }

    // MARK: - عادي

    private func clearLock() {
        NSApp.presentationOptions = []
        secondaryWindows.forEach { $0.orderOut(nil) }
        secondaryWindows = []
        mainWindow.locked = false
    }

    private func enterNormal() {
        clearLock()
        hideCapsule()
        styleNormal(size: NSSize(width: 1440, height: 900))
        mainWindow.sharingType = .readOnly
        mainWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func styleNormal(size: NSSize) {
        mainWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        mainWindow.level = .normal
        mainWindow.collectionBehavior = [.fullScreenPrimary]
        mainWindow.isMovable = true
        mainWindow.hasShadow = true
        mainWindow.titlebarAppearsTransparent = true
        mainWindow.titleVisibility = .hidden
        if let snap = Self.snapshotFrame, size.width > 1000 {
            mainWindow.setFrame(snap, display: true)
        } else if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let w = min(size.width, f.width), h = min(size.height, f.height)
            mainWindow.setFrame(NSRect(x: f.midX - w / 2, y: f.midY - h / 2, width: w, height: h), display: true)
        }
    }

    /// نسخة التطوير وقت تصوير الشاشات: مقاس ثابت مثل النموذج.
    static var snapshotFrame: NSRect? {
        #if DEV_ESCAPE
        if SnapshotRunner.directory != nil { return NSRect(x: 0, y: 0, width: 1440, height: 900) }
        #endif
        return nil
    }

    // MARK: - الاختصارات

    /// يبلع الاختصارات اللي تطلعك من التطبيق وقت القفل. (Cmd+Tab وForce Quit تقفلها presentationOptions.)
    func filter(_ event: NSEvent) -> NSEvent? {
        #if DEV_ESCAPE
        // المخرج السري لنسخة التطوير: Ctrl+Option+Cmd+Shift+X يوقف القفل، وD تفتح أدوات التطوير.
        // نسخة الإصدار تنبني بدون DEV_ESCAPE، فهذا الكود ما يكون فيها أصلاً.
        let devMods: NSEvent.ModifierFlags = [.control, .option, .command, .shift]
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == devMods {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "x":
                model.kioskBypassed.toggle()
                apply(force: true)
                return nil
            case "d":
                model.showDevPanel.toggle()
                return nil
            default: break
            }
        }
        #endif
        guard mode == .locked, event.type == .keyDown else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            // نخلي النسخ واللصق والتراجع والتحديد والبحث داخل التطبيق.
            let allowed: Set<String> = ["c", "v", "x", "z", "a", "f", "b", "=", "+", "-", "0"]
            if allowed.contains(key) && !flags.contains(.control) && !flags.contains(.option) { return event }
            return nil
        }
        if flags.contains(.control) && (event.keyCode == 126 || event.keyCode == 125 || event.keyCode == 123 || event.keyCode == 124) {
            return nil   // Ctrl+الأسهم (Mission Control والمساحات)
        }
        return event
    }
}

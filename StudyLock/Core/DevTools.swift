#if DEV_ESCAPE
import SwiftUI

/// أدوات نسخة التطوير (Ctrl+Option+Cmd+Shift+D). ما تنبني في نسخة الإصدار.
struct DevPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("أدوات التطوير").font(.system(size: 14, weight: .bold))
                Spacer()
                Button("✕") { model.showDevPanel = false }.buttonStyle(.borderless)
            }
            Text("الحالة: \(model.state.phase.rawValue)  |  القفل \(model.kioskBypassed ? "متوقف (المخرج السري)" : "شغال")")
                .font(.system(size: 12, design: .monospaced))
            Text("الوقت: \(model.now.formatted(date: .abbreviated, time: .standard))").font(.system(size: 12, design: .monospaced))
            if let c = model.core?.devCurrentEmergencyCode() {
                Text("كود الطوارئ الحالي: \(c)").font(.system(size: 12, design: .monospaced))
            }
            Divider()
            Text("الساعة المزيفة").font(.system(size: 12, weight: .semibold))
            HStack {
                Button("+1 د") { model.devAdvance(60) }
                Button("+10 د") { model.devAdvance(600) }
                Button("+1 س") { model.devAdvance(3600) }
                Button("+1 يوم") { model.devAdvance(86400) }
                Button("+7 أيام") { model.devAdvance(7 * 86400) }
            }
            HStack {
                Text("السرعة")
                ForEach([1.0, 10, 60, 600], id: \.self) { sp in
                    Button("×\(Int(sp))") { model.fakeClock?.speed = sp }
                }
            }
            Divider()
            HStack {
                Button("+10 د مذاكرة") { model.devAddStudy(600) }
                Button("+49 د مذاكرة") { model.devAddStudy(49 * 60) }
            }
            HStack {
                Button(model.kioskBypassed ? "شغّل القفل" : "وقّف القفل") {
                    model.kioskBypassed.toggle()
                    model.onWindowModeChange?()
                }
                Button("مسح الحالة والخروج", role: .destructive) { model.devReset() }
            }
        }
        .buttonStyle(.bordered)
        .font(.system(size: 12))
        .padding(16)
        .frame(width: 460)
        .background(RoundedRectangle(cornerRadius: 16).fill(.regularMaterial))
        .environment(\.layoutDirection, .rightToLeft)
    }
}
#endif

#if DEV_ESCAPE
import AppKit

/// نسخة التطوير بس: يلف على الشاشات ويصوّرها (STUDYLOCK_SNAPSHOT_DIR=مجلد). يستخدمه CI عشان نراجع التصميم.
@MainActor
enum SnapshotRunner {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["STUDYLOCK_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func resetStateIfNeeded() {
        guard directory != nil else { return }
        try? FileManager.default.removeItem(at: DevPaths.stateDir)
    }

    static func run(model: AppModel) {
        guard let dir = directory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Task { @MainActor in
            await go(model: model, dir: dir)
            model.kioskBypassed = true
            NSApp.terminate(nil)
        }
    }

    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    private static func shot(_ name: String, _ model: AppModel, dir: URL, settle: Double = 2.6) async {
        model.userActivity()
        await wait(settle)
        let full = dir.appendingPathComponent("\(name).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-m", full.path]
        try? p.run()
        p.waitUntilExit()
        for (i, w) in NSApp.windows.enumerated() where w.isVisible && w.frame.width > 100 {
            let wp = Process()
            wp.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            wp.arguments = ["-x", "-o", "-l", String(w.windowNumber), dir.appendingPathComponent("\(name)~l\(i).png").path]
            try? wp.run()
            wp.waitUntilExit()
            guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            if let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: dir.appendingPathComponent("\(name)~w\(i).png"))
            }
        }
        print("snapshot: \(name)")
    }

    private static func go(model: AppModel, dir: URL) async {
        await wait(2)
        let all = model.catalog?.allLessons.map(\.key) ?? []
        model.setupSelected = Set(all)
        for step in 0..<5 {
            model.setupStep = step
            await shot("01-setup-\(step)", model, dir: dir)
        }
        guard let core = model.core else { return }
        try? core.setPin("135790")
        _ = try? core.createEmergencySecret()
        if let c = core.devCurrentEmergencyCode() { _ = core.confirmEmergencyCode(c) }
        let cfg = PeriodConfig(start: core.now, deadline: core.now.addingTimeInterval(15 * 86400),
                               timeZoneId: TimeZone.current.identifier, lessons: all)
        try? model.perform { try $0.startPeriod(cfg) }
        try? model.perform { try $0.setDailyGoal(DailyGoal(kind: .lessons, target: 3)) }
        model.tab = .today
        await shot("02a-today", model, dir: dir, settle: 3)
        if let first = model.selectedSubjects.first { model.tab = .subject(first.id) }
        await shot("02-study", model, dir: dir, settle: 4)
        if let first = model.selectedSubjects.first {
            model.flyoutSubject = first.id
            model.flyoutPinned = true
            await shot("02b-lessons-flyout", model, dir: dir)
            model.closeFlyout()
            model.sidebarRail = true
            await shot("02c-sidebar-rail", model, dir: dir)
            model.sidebarRail = false
        }
        model.mode = .web
        await shot("03-study-web", model, dir: dir)
        model.mode = .pdf
        if let noTests = model.selectedSubjects.first(where: { !$0.hasTests }) {
            model.select(tab: .subject(noTests.id))
            await shot("04-subject-no-tests", model, dir: dir)
        }
        for s in model.selectedSubjects.dropFirst() where s.hasTests {
            model.select(tab: .subject(s.id))
            await shot("04-subject-\(s.id)", model, dir: dir)
        }
        if let s = model.selectedSubjects.first(where: { !FormulaSheets.sections(for: $0.id).isEmpty }) {
            model.select(tab: .subject(s.id))
            model.formulasOpen = true
            await shot("04-formulas", model, dir: dir)
            model.formulasOpen = false
        }
        if let s = model.selectedSubjects.first(where: \.hasTests), let k = model.currentLessonKey(subject: s) {
            if let q = model.core?.questions(for: k).first { model.toggleFavorite(LessonKey.question(k, q.id)) }
            model.toggleFavorite(FavoriteKey.page(k, 0))
        }
        model.searchQuery = "الخلية"
        model.searchOpen = true
        await shot("04-search", model, dir: dir)
        model.searchOpen = false
        if let s = model.selectedSubjects.first(where: { !$0.hasTests && $0.minLessonMinutes != nil }), let k = model.currentLessonKey(subject: s) {
            model.lessonReportShown = k
            await shot("04-lesson-report", model, dir: dir)
            model.lessonReportShown = nil
        }
        MojPrefs.shared.setFontSet(.b)
        await shot("04-font-b", model, dir: dir)
        MojPrefs.shared.setFontSet(.c)
        await shot("04-font-c", model, dir: dir)
        MojPrefs.shared.setFontSet(.a)
        if let first = model.selectedSubjects.first { model.select(tab: .subject(first.id)) }
        model.focus = true
        await shot("04-reading", model, dir: dir)
        model.focus = false
        model.setTool(.calculator, open: true)
        model.setTool(.notes, open: true)
        model.setTool(.music, open: true)
        await shot("04-floats", model, dir: dir)
        model.floats[.calculator]?.collapsed = true
        model.floats[.music]?.collapsed = true
        await shot("04-floats-collapsed", model, dir: dir)
        for t in FloatTool.allCases { model.setTool(t, open: false) }
        model.stopStudying()
        await shot("04-paused", model, dir: dir)
        model.resumeStudying()
        model.settingsOpen = true
        await shot("04-settings", model, dir: dir)
        model.settingsOpen = false
        NotesStore.shared.loadIfNeeded(catalog: model.catalog)
        if let first = model.selectedSubjects.first { model.select(tab: .subject(first.id)) }
        let ref = model.displayLesson
        let sample = NotesStore.shared.devSample(lessonKey: ref?.key, subjectId: ref?.subject.id)
        NotesStore.shared.openId = sample.id
        model.setTool(.notes, open: true)
        await shot("04-notes", model, dir: dir)
        model.notesExpanded = true
        await shot("04-notes-expanded", model, dir: dir)
        model.notesExpanded = false
        NotesStore.shared.openId = nil
        await shot("04-notes-list", model, dir: dir)
        model.setTool(.notes, open: false)
        model.select(tab: .progress)
        await shot("05-progress", model, dir: dir)
        model.progressSection = 1
        await shot("05b-stats", model, dir: dir)
        model.progressSection = 0
        model.select(tab: .mistakes)
        await shot("06-mistakes", model, dir: dir)
        model.select(tab: .favorites)
        await shot("06b-favorites", model, dir: dir)
        if let s = model.selectedSubjects.first(where: \.hasTests), let k = model.currentLessonKey(subject: s) {
            model.select(tab: .subject(s.id))
            model.beginTest(lessonKey: k)
            await shot("07-test", model, dir: dir)
            if var t = model.test {
                for (i, q) in t.paper.questions.enumerated() where i % 2 == 0 {
                    if let c = q.question.choices?.first { t.answers[q.key] = .choice(c.id) } else { t.answers[q.key] = .bool(true) }
                }
                model.test = t
            }
            await shot("07-test-answered", model, dir: dir, settle: 1.5)
            // التصحيح الفوري: سؤال غلط مع الشرح.
            if var t = model.test {
                t.instant = true
                if let i = t.paper.questions.firstIndex(where: { t.answers[$0.key] == nil }) {
                    t.index = i
                    model.test = t
                    let q = t.paper.questions[i]
                    let pick: AnswerValue = q.question.choices.map { .choice($0.last?.id ?? "") } ?? .bool(false)
                    model.checkAnswer(q.key, pick)
                }
            }
            await shot("07b-test-instant", model, dir: dir, settle: 1.2)
            if var t = model.test { t.instant = false; model.test = t }
            model.submitTest()
            await shot("08-result", model, dir: dir)
            model.result = nil
            model.select(tab: .mistakes)
            model.flashcardsOpen = true
            await shot("08b-flashcards", model, dir: dir)
            model.flashcardsOpen = false
            model.historyOpen = true
            await shot("08g-history", model, dir: dir, settle: 1)
            model.historyOpen = false
            model.select(tab: .progress)
            model.progressSection = 1
            await shot("08c-stats-after-test", model, dir: dir)
            model.progressSection = 0
            model.beginPractice(subjects: model.selectedSubjects.filter(\.hasTests).map(\.id), count: 10)
            await shot("08d-practice", model, dir: dir)
            if var t = model.test {
                for (i, q) in t.paper.questions.enumerated() where i % 3 == 0 {
                    if let c = q.question.choices?.first { t.answers[q.key] = .choice(c.id) } else { t.answers[q.key] = .bool(true) }
                }
                model.test = t
            }
            model.submitTest()
            await shot("08e-practice-result", model, dir: dir)
            model.result = nil
            MojPrefs.shared.setTextSize(.larger)
            model.select(tab: .today)
            await shot("08f-text-larger", model, dir: dir)
            MojPrefs.shared.setTextSize(.normal)
        }
        model.showGuardian = true
        model.onWindowModeChange?()
        await shot("09-guardian-pin", model, dir: dir)
        _ = model.authorize(pin: "135790")
        model.showGuardian = false
        try? await Task.sleep(nanoseconds: 300_000_000)
        model.showGuardian = true
        await shot("10-guardian-menu", model, dir: dir)
        model.settingsGuardian = true
        model.settingsOpen = true
        model.showGuardian = false
        await shot("10b-guardian-study-settings", model, dir: dir)
        model.settingsOpen = false
        model.settingsGuardian = false
        model.closeGuardian()
        model.devAddStudy(50 * 60)
        model.tick()
        await shot("11-break-opening", model, dir: dir, settle: 0.8)
        await shot("12-break-capsule", model, dir: dir, settle: 1.2)
        await shot("12b-break-island-small", model, dir: dir, settle: 3)
        model.endAwayEarly()
        await shot("13-relock", model, dir: dir, settle: 0.6)
        await wait(2)
        model.startMeal()
        await shot("14-meal", model, dir: dir, settle: 3)
        model.endAwayEarly()
        await wait(2.5)
        model.lastInputAt = .distantPast
        await wait(1.5)
        await shotNoActivity("15-night", model, dir: dir)
        model.lastInputAt = Date()
        NSApp.appearance = NSAppearance(named: .darkAqua)
        if let first = model.selectedSubjects.first { model.select(tab: .subject(first.id)) }
        await shot("16-dark-study", model, dir: dir)
        model.select(tab: .progress)
        await shot("17-dark-progress", model, dir: dir)
        NSApp.appearance = NSAppearance(named: .aqua)
        if case .ok(let token, _) = core.authorize(pin: "135790") {
            try? model.perform { try $0.endPeriod(token: token) }
        }
        await shot("18-finished", model, dir: dir, settle: 3)
    }

    private static func shotNoActivity(_ name: String, _ model: AppModel, dir: URL) async {
        let saved = model.lastInputAt
        let full = dir.appendingPathComponent("\(name).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-m", full.path]
        try? p.run()
        p.waitUntilExit()
        model.lastInputAt = saved
        print("snapshot: \(name)")
    }
}
#endif

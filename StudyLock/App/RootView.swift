import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var prefs = MojPrefs.shared

    var body: some View {
        ZStack {
            AmbientBackground()
            content.padding(.top, model.topInset)
            overlays
        }
        .id("\(prefs.fontSet.rawValue)-\(prefs.textSize.rawValue)")
        .animation(.easeInOut(duration: 0.3), value: prefs.appearance)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar@numbers=latn"))
        .environment(\.mojAmbient, model.ambient)
        .font(MojFont.text(16))
        .foregroundStyle(Moj.ink)
        .frame(minWidth: 520, minHeight: 600)
    }

    @ViewBuilder private var content: some View {
        if model.core == nil {
            ErrorScreen(message: model.loadError)
        } else if model.core?.mode == .remote && !GuardInstaller.isInstalled {
            GuardInstallView()
        } else if model.core?.guardLost == true {
            ErrorScreen(message: "يحاول يرجع الاتصال كل شوي. لو طوّل، شغّل التطبيق من جديد.")
        } else if model.loadError != nil && model.state.phase != .setup && model.state.phase != .finished {
            ErrorScreen(message: model.loadError)
        } else {
            switch model.state.phase {
            case .setup: SetupView()
            case .scheduled: ScheduledView()
            case .finished: FinishedView()
            case .paused, .shortBreak, .longBreak, .meal:
                if model.showGuardian {
                    ZStack { Moj.background.ignoresSafeArea(); GuardianView() }
                } else { MainShell() }
            case .studying, .testing:
                if let _ = model.test { TestView().transition(.opacity) }
                else if let _ = model.result { ResultView().transition(.opacity) }
                else { MainShell() }
            }
        }
    }

    @ViewBuilder private var overlays: some View {
        if model.showGuardian && model.state.phase.isLocked {
            Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.55))
                .ignoresSafeArea()
            .onTapGesture { model.closeGuardian() }
            GuardianView()
                .padding(30)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if model.mealConfirm {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.mealConfirm = false }
            MealConfirmView().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if model.searchOpen && model.state.phase.isLocked && model.test == nil {
            Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { model.searchOpen = false }
            SearchPanel()
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 90)
                .transition(.scale(scale: 0.97, anchor: .top).combined(with: .opacity))
        }
        if model.settingsOpen && (model.state.phase.isLocked || model.settingsGuardian) && model.test == nil {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture {
                model.settingsOpen = false
                if model.settingsGuardian { model.settingsGuardian = false; model.guardianToken = nil }
            }
            SettingsView().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if model.flashcardsOpen && model.state.phase.isLocked && model.test == nil {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.flashcardsOpen = false }
            FlashcardsView().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if model.historyOpen && model.state.phase.isLocked && model.test == nil {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.historyOpen = false }
            TestHistoryView().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if let key = model.lessonReportShown, model.state.phase.isLocked {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.lessonReportShown = nil }
            LessonReportCard(lessonKey: key).transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if let t = model.toast {
            Label(t, systemImage: "checkmark.circle")
                .mojText(15, .medium, Moj.tealDeep)
                .padding(.horizontal, 20).frame(height: 48)
                .background(Capsule().fill(Moj.mint))
                .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 84)
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
        if model.state.phase.isLocked && !model.showGuardian && model.awayTransition == .none {
            FloatingLayer().padding(.top, model.topInset)
        }
        if let key = model.reportingQuestion {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { model.reportingQuestion = nil }
            ReportQuestionView(questionKey: key)
        }
        switch model.awayTransition {
        case .opening(let phase): AwayRevealView(phase: phase)
        case .closing: FloodView()
        case .none: EmptyView()
        }
        if model.isNight { NightView().transition(.opacity) }
        if model.state.prayerLock != nil && model.state.phase.isLocked {
            PrayerView().transition(.opacity)
        }
        if model.state.phase == .studying && model.state.idlePromptAt != nil && model.test == nil && !model.showGuardian {
            Color.black.opacity(0.4).ignoresSafeArea()
            PresencePrompt().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        if model.state.phase == .studying && model.state.breakOfferAt != nil && model.state.prayerLock == nil
            && model.state.idlePromptAt == nil && model.test == nil && !model.showGuardian {
            Color.black.opacity(0.4).ignoresSafeArea().transition(.opacity)
            BreakOfferPrompt().transition(.scale(scale: 0.96).combined(with: .opacity))
        }
        #if DEV_ESCAPE
        if model.showDevPanel { DevPanel().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(24) }
        #endif
    }
}

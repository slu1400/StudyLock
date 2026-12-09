import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var prefs = MojPrefs.shared

    var body: some View {
        ZStack {
            AmbientBackground()
            content
            overlays
        }
        .id(prefs.fontSet)
        .animation(.easeInOut(duration: 0.3), value: prefs.appearance)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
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
        #if DEV_ESCAPE
        if model.showDevPanel { DevPanel().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(24) }
        #endif
    }
}

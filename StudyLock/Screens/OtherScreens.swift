import SwiftUI

/// قبل البداية: عد تنازلي، والجهاز مفتوح عادي.
struct ScheduledView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let start = model.state.period?.start ?? model.now
        CenteredHero(title: "الفترة تبدأ قريب", subtitle: "الجهاز مفتوح عادي لين \(AR.date(start)) الساعة \(AR.time(start))") {
            VStack(spacing: 18) {
                Text(AR.clock(start.timeIntervalSince(model.now))).font(MojFont.display(96, .bold)).monospacedDigit()
                Text("\(AR.lessonsWord(model.state.period?.lessons.count ?? 0)) لين \(AR.date(model.state.period?.deadline ?? start))")
                    .mojText(16, .regular, Moj.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// نهاية الفترة: احتفال وملخص، والجهاز مفتوح.
struct FinishedView: View {
    @Environment(AppModel.self) private var model
    @State private var showStats = false
    @State private var confirmUninstall = false

    var body: some View {
        let summary = model.core?.summary()
        ScrollView {
            VStack(spacing: 26) {
                ZStack {
                    Circle().fill(Moj.mint).frame(width: 200, height: 200)
                    WaterTank(fraction: model.overallFraction, cornerRadius: 90).frame(width: 170, height: 170).clipShape(Circle())
                    Image(systemName: "lock.open.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.2), radius: 6)
                }
                .reveal()
                VStack(spacing: 8) {
                    Text("الجهاز مفتوح").mojDisplay(52, .bold)
                    Text(reason(model.state.finishReason)).mojText(19, .medium, Moj.tealDeep)
                }
                .reveal(0.08)
                if let s = summary {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16) {
                        StatTile(title: "وقت المذاكرة", value: AR.duration(s.studySeconds))
                        StatTile(title: "الدروس", value: "\(AR.n(s.lessonsCompleted)) من \(AR.n(s.lessonsTotal))")
                        StatTile(title: "متوسط الدرجات", value: s.averageScore.map(AR.percent) ?? "—")
                        StatTile(title: "أطول يوم", value: AR.duration(s.longestDaySeconds))
                    }
                    .frame(maxWidth: 1000)
                    .reveal(0.14)
                }
                HStack(spacing: 12) {
                    Button(showStats ? "إخفاء الإحصائيات" : "الإحصائيات") { showStats.toggle() }.buttonStyle(.mojOutline)
                    Button("فترة جديدة") { try? model.perform { try $0.newPeriod() } }.buttonStyle(.mojPrimary)
                    Button("إزالة التطبيق") { confirmUninstall = true }.buttonStyle(.mojDanger)
                }
                .reveal(0.2)
                if showStats { StatsView().frame(maxWidth: 1200, minHeight: 700) }
            }
            .padding(40)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if confirmUninstall {
                ConfirmCard(title: "إزالة التطبيق", message: "الإزالة تكون من حساب المدير: شغّل «uninstall.command» من مجلد التثبيت، وبيطلب كلمة سر المدير. يوقف الحارس ويحذف ملفاته.",
                            confirm: "فهمت", cancel: "رجوع", onConfirm: { confirmUninstall = false }, onCancel: { confirmUninstall = false })
            }
        }
    }

    private func reason(_ r: FinishReason?) -> String {
        switch r {
        case .allLessonsDone: return "خلّصت كل الدروس"
        case .deadlineReached: return "وصل موعد النهاية"
        case .guardianEnded: return "ألغى الشخص الثاني الفترة"
        case nil: return ""
        }
    }
}

/// خطأ: القفل باقي، مع الرقم السري وكود الطوارئ.
struct ErrorScreen: View {
    @Environment(AppModel.self) private var model
    var message: String?
    var body: some View {
        HStack(spacing: 60) {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 44)).foregroundStyle(Moj.amber)
                Text("صار خطأ، القفل باقي").mojDisplay(44, .bold)
                Text("الجهاز ما ينفتح من نفسه. الشخص الثاني يقدر يفتحه برقمه السري أو بكود الطوارئ.").mojText(17, .regular, Moj.inkSecondary)
                if let message { Text(message).font(.system(size: 13, design: .monospaced)).foregroundStyle(Moj.muted).textSelection(.enabled) }
            }
            .frame(maxWidth: 460, alignment: .leading)
            if model.core != nil {
                GuardianView().frame(width: 460).mojCard()
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// وضع الليل: بعد ٥ دقائق بدون نشاط، الشاشة تخفت للساعة بس.
struct NightView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            VStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AR.time(ctx.date)).font(MojFont.display(120, .bold)).foregroundStyle(.white.opacity(0.85)).monospacedDigit()
                }
                Text("المس أي مكان عشان ترجع").mojText(15, .regular, .white.opacity(0.6))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.userActivity() }
    }
}

/// الشاشات الثانية الموصولة: خلفية هادية فيها الساعة والوقت الباقي على البريك.
struct SecondaryDisplayView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AR.time(ctx.date)).font(MojFont.display(120, .bold)).monospacedDigit()
                }
                Text("البريك بعد \(AR.clock(model.core?.breakRemaining ?? 0))").mojText(22, .medium, Moj.inkSecondary)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.mojAmbient, false)
    }
}

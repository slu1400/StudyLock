import SwiftUI

/// تقدمي: المواد والإحصائيات.
struct ProgressScreen: View {
    @Environment(AppModel.self) private var model
    private var section: Int { model.progressSection }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 16) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.editingProgress ? "اضغط على أي درس باقي عشان تعفيه، أو على درس مُعفى عشان ترجعه" : "التعديل يحتاج الرقم السري، عشان ما ينتجاوز القفل")
                        .mojText(14, .regular, Moj.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    Button { withAnimation(Motion.out(0.4)) { model.historyOpen = true } } label: {
                        Label("سجل الاختبارات", systemImage: "list.bullet.clipboard")
                    }
                    .buttonStyle(.moj(.outline, size: 15, height: 44))
                    Segmented(options: [(0, "المواد"), (1, "الإحصائيات")], selection: $model.progressSection)
                    if section == 0 {
                        if model.editingProgress {
                            Button("إلغاء") { model.pendingExempt = [:]; model.editingProgress = false }
                                .buttonStyle(CardPillStyle())
                            Button("حفظ التقدم") { saveEdit() }.buttonStyle(.moj(.teal, size: 15, height: 46))
                        } else {
                            Button { model.guardianStartInEdit = true; model.showGuardian = true; model.onWindowModeChange?() } label: {
                                Label("تعديل التقدم", systemImage: "lock")
                            }
                            .buttonStyle(.moj(.outline, size: 15, height: 44))
                        }
                    }
                }
                .fixedSize()
            }
            .reveal()
            ZStack(alignment: .top) {
                if section == 0 { SubjectsProgress().transition(.opacity.combined(with: .offset(y: 10))) }
                else { StatsView().transition(.opacity.combined(with: .offset(y: 10))) }
            }
            .animation(Motion.out(0.45), value: section)
        }
        .onChange(of: section) { _, _ in model.markTransition() }
    }

    private func saveEdit() {
        let changes = model.pendingExempt
        if model.guardianSessionValid, model.guardianDo({ try $0.setExempt(token: $1, changes: changes) }) {
            model.pendingExempt = [:]
            model.editingProgress = false
        } else {
            model.guardianStartInEdit = true
            model.showGuardian = true
            model.onWindowModeChange?()
        }
    }
}

struct SubjectsProgress: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(Array(model.selectedSubjects.enumerated()), id: \.element.id) { i, s in
                        SubjectCard(subject: s).reveal(Motion.stagger(i, base: 0.05)).hoverLift()
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.never)
            HStack(spacing: 18) {
                legend(fill: Moj.inkSecondary, stroke: nil, "نجحت أو خلّصت (بلون المادة)")
                legend(fill: .clear, stroke: Moj.inkSecondary, "مُعفى من الشخص الثاني")
                legend(fill: .clear, stroke: Moj.outline, "باقي")
            }
        }
    }

    private func legend(fill: Color, stroke: Color?, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(stroke ?? .clear, lineWidth: 1.5))
                .frame(width: 14, height: 14)
            Text(text).mojText(13, .regular, Moj.muted)
        }
    }
}

struct SubjectCard: View {
    @Environment(AppModel.self) private var model
    let subject: Subject

    var body: some View {
        let f = model.subjectFraction(subject)
        let lessons = model.lessons(of: subject).flatMap { $0.1 }
        let done = lessons.filter { model.progress(LessonKey.make(subject.id, $0.id)).status.isComplete }.count
        let t = SubjectStyle.tint(subject.id)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SubjectIcon(subjectId: subject.id, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(subject.name).mojDisplay(19, .semibold, t.text)
                    Text("\(AR.n(done)) من \(AR.lessonsWord(lessons.count))" + (subject.hasTests ? "" : "، بدون اختبارات")).mojText(13, .regular, Moj.muted)
                }
                Spacer()
            }
            ZStack {
                WaterTank(fraction: max(f, 0.04), cornerRadius: 18, tint: t)
                // الرقم أبيض تحت الماء وبلون المادة فوقه، فيبان دايماً.
                TankPercent(fraction: f, tint: t, size: 40)
            }
            .frame(height: 120)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(Array(lessons.enumerated()), id: \.element.id) { i, l in lessonChip(l, number: i + 1) }
            }
        }
        .padding(16)
        .mojCard()
        .environment(\.mojTint, t)
        .overlay {
            if model.editingProgress {
                RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(t.solid, lineWidth: 2)
            }
        }
    }

    private func lessonChip(_ l: Lesson, number: Int) -> some View {
        let tint = SubjectStyle.tint(subject.id)
        let key = LessonKey.make(subject.id, l.id)
        let p = model.progress(key)
        let pending = model.pendingExempt[key]
        let passed = p.status == .passed || p.status == .done
        let exempt = !passed && (pending ?? (p.status == .exempt))
        return Button {
            if model.editingProgress {
                guard !passed else { return }
                let original = p.status == .exempt
                let newValue = !exempt
                if newValue == original { model.pendingExempt[key] = nil } else { model.pendingExempt[key] = newValue }
            } else {
                model.open(lessonKey: key)
            }
        } label: {
            Text(AR.n(number)).font(MojFont.text(14, .medium))
                .foregroundStyle(passed ? Color.white : exempt ? tint.text : Moj.inkSecondary)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(passed ? tint.solid : exempt ? tint.soft : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(passed ? Color.clear : exempt ? tint.solid : Moj.line, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if pending != nil { Circle().fill(Moj.warning.solid).frame(width: 8, height: 8).offset(x: 2, y: -2) }
                }
                .contentShape(Rectangle())
                .animation(Motion.spring, value: exempt)
        }
        .buttonStyle(PressScale(scale: 0.92))
        .help(l.title)
        .accessibilityLabel("الدرس \(AR.n(number))، \(l.title)\(passed ? "، ناجح" : exempt ? "، مُعفى" : "")")
    }
}

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var today = true
    @State private var grown = false

    var body: some View {
        let s = model.core?.stats(todayOnly: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Segmented(options: [(true, "اليوم"), (false, "الفترة كاملة")], selection: $today)
                if let s {
                    if !s.hasAnyData {
                        VStack(spacing: 8) {
                            Text("الأرقام تبان بعد أول ساعة مذاكرة").mojDisplay(24, .bold)
                            Text("ابدأ أول درس، وبعدها بتشوف وقتك وتقدمك هنا").mojText(14.5, .regular, Moj.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(48)
                        .mojCard()
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14),
                                        GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                        StatTile(title: "وقت المذاكرة", value: AR.duration(s.studySeconds), note: nil, icon: "clock", tint: SubjectStyle.math).reveal(0.04)
                        StatTile(title: "الدروس المنجزة", value: "\(AR.n(s.lessonsDone)) من \(AR.n(s.lessonsTotal))", note: nil, icon: "book", tint: SubjectStyle.biology).reveal(0.08)
                        StatTile(title: "البريكات", value: AR.n(s.shortBreaks + s.longBreaks),
                                 note: "\(AR.n(s.longBreaks)) طويل، \(AR.n(Int(s.breakMinutes))) دقيقة، أكل \(AR.n(s.meals))", icon: "cup.and.saucer", tint: SubjectStyle.physics).reveal(0.12)
                        StatTile(title: "أهداف الساعة", value: s.goalsTotal == 0 ? "—" : AR.percent(Double(s.goalsAchieved) / Double(s.goalsTotal) * 100),
                                 note: "\(AR.n(s.goalsAchieved)) من \(AR.n(s.goalsTotal))", icon: "checkmark.seal", tint: SubjectStyle.chemistry).reveal(0.16)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        readinessCard().frame(maxWidth: .infinity)
                        weeklyCard().frame(maxWidth: .infinity)
                    }
                    strengthCard()
                    HStack(alignment: .top, spacing: 14) {
                        dailyChart(s).frame(maxWidth: .infinity).layoutPriority(1.4)
                        forecastCard(s).frame(maxWidth: .infinity)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        subjectTime(s).frame(maxWidth: .infinity)
                        weakCard(s).frame(maxWidth: .infinity)
                        bestTimeCard(s).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(4)
        }
        .onChange(of: today) { _, _ in model.markTransition() }
    }

    private func cardTitle(_ t: String) -> some View { Text(t).mojDisplay(18, .semibold) }

    private func dailyChart(_ s: StatsSnapshot) -> some View {
        let days = Array(s.daily.suffix(7))
        let maxH = max(1, (days.map { $0.seconds / 3600 }.max() ?? 1))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                cardTitle("وقت المذاكرة اليومي")
                Spacer()
                Text("بالساعات، آخر \(AR.n(max(1, days.count))) أيام").mojText(13, .regular, Moj.muted)
            }
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(days) { d in
                    let h = d.seconds / 3600
                    let isToday = d.dayKey == model.state.dayKey
                    VStack(spacing: 6) {
                        Text(AR.digits(String(format: "%.1f", h))).mojText(12.5, .regular, Moj.inkSecondary)
                        GeometryReader { g in
                            VStack {
                                Spacer(minLength: 0)
                                UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 10)
                                    .fill(isToday ? Moj.tealButton : MojTint.brand.foam)
                                    .frame(width: min(44, g.size.width), height: max(4, g.size.height * h / maxH * (grown ? 1 : 0.02)))
                                    .animation(Motion.slowSpring.delay(0.05 * Double(days.firstIndex(where: { $0.id == d.id }) ?? 0)), value: grown)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        Text(isToday ? "اليوم" : AR.date(d.date, style: "EEEE")).mojText(12.5, .regular, Moj.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(AR.duration(d.seconds)) مذاكرة")
                }
            }
            .frame(height: 170)
            .onAppear { grown = true }
            .padding(.top, 8)
        }
        .padding(20)
        .mojCard()
    }

    private func forecastCard(_ s: StatsSnapshot) -> some View {
        let text: String
        var color = Moj.ink
        switch s.forecast {
        case .notEnoughData: text = "التوقع يبان بعد يوم مذاكرة كامل"; color = Moj.muted
        case .done: text = "خلّصت كل الدروس"
        case .onTrack: text = "بسرعتك الحالية تخلص مع الموعد"
        case .ahead(let d): text = "بسرعتك الحالية تخلص قبل الموعد بـ\(AR.daysWord(d))"; color = Moj.tealText
        case .behind(let per): text = "متأخر شوي، تحتاج \(AR.lessonsWord(Int(ceil(per)))) باليوم"; color = Moj.mistakeText
        }
        return VStack(alignment: .leading, spacing: 12) {
            cardTitle("توقع الانتهاء")
            Text(text).mojText(16, .regular, color).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
            if let d = model.state.period?.deadline {
                Text("موعد النهاية: \(AR.date(d))").mojText(13, .regular, Moj.muted)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
        .mojCard()
    }

    private func weakCard(_ s: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            cardTitle("الدروس الضعيفة")
            if s.weakLessons.isEmpty {
                Text("ما فيه درس رسبت فيه مرتين").mojText(14, .regular, Moj.muted)
            } else {
                ForEach(s.weakLessons, id: \.self) { k in
                    let ref = model.catalog?.lesson(key: k)
                    Button { model.open(lessonKey: k) } label: {
                        HStack {
                            Text(ref.map { "\($0.subject.name)، \($0.lesson.title)" } ?? k).mojText(14)
                            Spacer()
                            Text("رسبت أكثر من مرة").mojText(14, .regular, Moj.mistakeText)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let a = s.averageBestScore {
                Text("متوسط أفضل درجة \(AR.percent(a))، والنجاح من أول محاولة \(AR.percent(s.firstAttemptPassRate ?? 0))").mojText(13, .regular, Moj.inkSecondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    private func bestTimeCard(_ s: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            cardTitle("أفضل وقت لك")
            if let h = s.bestHour {
                Text("من \(hourText(h)) إلى \(hourText((h + 2) % 24)) تنجز أكثر").mojText(15)
            } else {
                Text("يبان بعد 3 أيام مذاكرة").mojText(15, .regular, Moj.muted)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    private func subjectTime(_ s: StatsSnapshot) -> some View {
        let total = max(1, s.subjects.map(\.seconds).reduce(0, +))
        return VStack(alignment: .leading, spacing: 10) {
            cardTitle("توزيع الوقت")
            ForEach(s.subjects) { sub in
                let pct = sub.seconds / total
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SubjectIcon(subjectId: sub.subjectId, size: 24)
                        Text(model.catalog?.subject(id: sub.subjectId)?.name ?? sub.subjectId).mojText(13.5)
                        Spacer()
                        Text("\(AR.n(Int((pct * 100).rounded())))% من وقتك، \(AR.n(sub.remainingLessons)) باقي").mojText(13, .regular, Moj.muted)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.track)
                            Capsule().fill(SubjectStyle.tint(sub.subjectId).solid).frame(width: max(4, g.size.width * pct * (grown ? 1 : 0)))
                                .animation(Motion.slowSpring, value: grown)
                        }
                    }
                    .frame(height: 8)
                    .help("\(AR.duration(sub.seconds))")
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    /// توقع الجاهزية لكل مادة (الإنجاز، أفضل الدرجات، الوقت، والأخطاء المفتوحة).
    private func readinessCard() -> some View {
        let list = model.core?.readiness() ?? []
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                cardTitle("جاهزيتك لكل مادة")
                Spacer()
                Text("من الإنجاز والدرجات والوقت").mojText(13, .regular, Moj.muted)
            }
            ForEach(list) { r in
                let t = SubjectStyle.tint(r.subjectId)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        SubjectIcon(subjectId: r.subjectId, size: 24)
                        Text(model.catalog?.subject(id: r.subjectId)?.name ?? r.subjectId).mojText(14, .medium)
                        Text(readinessWord(r.percent)).mojText(13, .regular, Moj.muted)
                        Spacer()
                        Text(AR.percent(Double(r.percent))).mojDisplay(18, .semibold, t.text)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.track)
                            Capsule().fill(t.solid).frame(width: max(4, g.size.width * Double(r.percent) / 100 * (grown ? 1 : 0)))
                                .animation(Motion.slowSpring, value: grown)
                        }
                    }
                    .frame(height: 8)
                    Text(readinessNote(r)).mojText(13, .regular, Moj.muted).lineLimit(1)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    /// خريطة القوة والضعف: كل درس فيه اختبار بلون حسب مستواه.
    private func strengthCard() -> some View {
        let list = model.core?.lessonStrengths() ?? []
        let bySubject = Dictionary(grouping: list) { LessonKey.subjectId($0.lessonKey) }
        let order = model.selectedSubjects.map(\.id).filter { bySubject[$0] != nil }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                cardTitle("خريطة القوة والضعف")
                Spacer()
                HStack(spacing: 14) {
                    legendDot(.strong); legendDot(.medium); legendDot(.weak); legendDot(.untested)
                }
            }
            ForEach(order, id: \.self) { sid in
                let items = bySubject[sid] ?? []
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        SubjectIcon(subjectId: sid, size: 24)
                        Text(model.catalog?.subject(id: sid)?.name ?? sid).mojText(14, .medium)
                        Text(summary(items)).mojText(13, .regular, Moj.muted)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40, maximum: 52), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                            strengthChip(it, number: i + 1)
                        }
                    }
                }
            }
            if order.isEmpty {
                Text("تبان بعد أول اختبار درس").mojText(14, .regular, Moj.muted)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    private func strengthColors(_ l: StrengthLevel) -> (Color, Color) {
        switch l {
        case .strong: return (Moj.success.soft, Moj.success.text)
        case .medium: return (Moj.warning.soft, Moj.warning.text)
        case .weak: return (Moj.error.soft, Moj.error.text)
        case .untested: return (Moj.surfaceSoft, Moj.muted)
        }
    }

    private func strengthWord(_ l: StrengthLevel) -> String {
        switch l { case .strong: return "قوي"; case .medium: return "متوسط"; case .weak: return "ضعيف"; case .untested: return "ما اختبرته" }
    }

    private func legendDot(_ l: StrengthLevel) -> some View {
        let (bg, fg) = strengthColors(l)
        return HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 4).fill(bg)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(fg.opacity(0.5), lineWidth: 1))
                .frame(width: 14, height: 14)
            Text(strengthWord(l)).mojText(13, .regular, Moj.muted)
        }
    }

    private func summary(_ items: [LessonStrength]) -> String {
        let strong = items.filter { $0.level == .strong }.count
        let weak = items.filter { $0.level == .weak }.count
        return "\(AR.n(strong)) قوي، \(AR.n(weak)) ضعيف"
    }

    private func strengthChip(_ it: LessonStrength, number: Int) -> some View {
        let (bg, fg) = strengthColors(it.level)
        let title = model.catalog?.lesson(key: it.lessonKey)?.lesson.title ?? ""
        var tip = "\(title)، \(strengthWord(it.level))"
        if let b = it.bestScore { tip += "، أفضل درجة \(AR.percent(b))" }
        if it.openMistakes > 0 { tip += "، \(AR.n(it.openMistakes)) خطأ مفتوح" }
        return Button { model.open(lessonKey: it.lessonKey) } label: {
            Text(AR.n(number)).font(MojFont.text(13.5, .medium)).foregroundStyle(fg)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(bg))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(it.level == .untested ? Moj.line : Color.clear, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.92))
        .help(tip)
        .accessibilityLabel(tip)
    }

    private func readinessWord(_ p: Int) -> String {
        switch p {
        case 85...: return "جاهز"
        case 60..<85: return "قريب"
        case 30..<60: return "في الطريق"
        default: return "بداية"
        }
    }

    private func readinessNote(_ r: SubjectReadiness) -> String {
        var parts = ["أنجزت \(AR.percent(r.completion * 100))"]
        if let a = r.averageScore { parts.append("متوسط درجاتك \(AR.percent(a))") }
        parts.append("وقتك \(AR.duration(r.studySeconds))")
        if r.openMistakes > 0 { parts.append("\(AR.n(r.openMistakes)) خطأ مفتوح") }
        return parts.joined(separator: "، ")
    }

    /// الملخص الأسبوعي: آخر 7 أيام مقارنة باللي قبلها، وما تأخرت فيه.
    private func weeklyCard() -> some View {
        let w = model.core?.weeklySummary()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                cardTitle("ملخص الأسبوع")
                Spacer()
                Text("آخر 7 أيام").mojText(13, .regular, Moj.muted)
            }
            if let w {
                HStack(spacing: 10) {
                    weekStat("المذاكرة", AR.duration(w.studySeconds), delta(w.studySeconds / 3600, w.previousStudySeconds / 3600, unit: "س"))
                    weekStat("الدروس", AR.n(w.lessonsDone), delta(Double(w.lessonsDone), Double(w.previousLessonsDone), unit: ""))
                    weekStat("أيام المذاكرة", "\(AR.n(w.activeDays)) من 7", nil)
                }
                Text(w.tests == 0 ? "ما اختبرت هذا الأسبوع" :
                        "اختبرت \(AR.n(w.tests)) مرة" + (w.averageScore.map { "، ومتوسطك \(AR.percent($0))" } ?? ""))
                    .mojText(14, .regular, Moj.inkSecondary)
                let behind = w.behindSubjects.compactMap { model.catalog?.subject(id: $0)?.name }
                if behind.isEmpty && w.weakLessons.isEmpty {
                    Label("ما فيه مادة متأخرة عن الباقي", systemImage: "checkmark.seal").mojText(14, .regular, Moj.tealText)
                } else {
                    if !behind.isEmpty {
                        Label("تأخرت في: " + behind.joined(separator: "، "), systemImage: "exclamationmark.circle")
                            .mojText(14, .regular, Moj.mistakeText)
                    }
                    ForEach(w.weakLessons.prefix(3), id: \.self) { k in
                        Button { model.open(lessonKey: k) } label: {
                            HStack {
                                Text(model.catalog?.lesson(key: k)?.lesson.title ?? k).mojText(13.5).lineLimit(1)
                                Spacer()
                                Text("رسبت فيه مرتين، ارجع له").mojText(13, .regular, Moj.mistakeText)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Moj.surfaceSoft))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }

    private func weekStat(_ title: String, _ value: String, _ delta: (String, Bool)?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).mojText(13, .regular, Moj.muted)
            Text(value).mojDisplay(22, .semibold).lineLimit(1).minimumScaleFactor(0.7)
            if let delta {
                Text(delta.0).mojText(13, .regular, delta.1 ? Moj.tealText : Moj.mistakeText).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
    }

    /// الفرق عن الأسبوع اللي قبله.
    private func delta(_ now: Double, _ before: Double, unit: String) -> (String, Bool)? {
        let d = now - before
        guard abs(d) >= 0.1 else { return before > 0 ? ("نفس الأسبوع اللي قبله", true) : nil }
        let v = unit.isEmpty ? AR.n(Int(abs(d).rounded())) : AR.digits(String(format: "%.1f", abs(d))) + " " + unit
        return (d > 0 ? "أكثر بـ\(v)" : "أقل بـ\(v)", d > 0)
    }

    private func hourText(_ h: Int) -> String {
        let h12 = h % 12 == 0 ? 12 : h % 12
        let part = h < 12 ? (h < 5 ? "الفجر" : "الصبح") : (h < 16 ? "الظهر" : (h < 19 ? "العصر" : "الليل"))
        return "\(AR.n(h12)) \(part)"
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var note: String?
    var icon: String = "chart.bar.xaxis"
    var tint: MojTint = .brand
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 14)).foregroundStyle(tint.text)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.soft))
                Text(title).mojText(13, .regular, Moj.muted)
            }
            Text(value).mojDisplay(32, .semibold, tint.text).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if let note { Text(note).mojText(13, .regular, Moj.muted) }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }
}

// MARK: - سجل الاختبارات

/// سجل الاختبارات: كل اختبار سلّمته، وتفتحه وتشوف وش صح ووش غلط.
struct TestHistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = "all"
    @State private var selectedId: String?
    @State private var show = "wrong"

    var body: some View {
        let all = model.state.attempts.filter(\.submitted).reversed().filter(matches)
        let selected = all.first { $0.id == selectedId } ?? all.first
        HStack(alignment: .top, spacing: 20) {
            list(Array(all), selected: selected?.id)
                .frame(width: 380)
            ZStack(alignment: .top) {
                if let a = selected { detail(a).id(a.id).transition(.opacity) }
                else {
                    VStack(spacing: 8) {
                        Image(systemName: "list.bullet.clipboard").font(.system(size: 30)).foregroundStyle(Moj.faint)
                        Text("ما فيه اختبارات مسلّمة لسا").mojText(16, .medium, Moj.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Moj.surfaceSoft))
        }
        .padding(26)
        .frame(maxWidth: 1060, maxHeight: 700)
        .mojCard()
        .padding(30)
        .overlay(alignment: .topTrailing) {
            Button { close() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Moj.muted)
                    .frame(width: 32, height: 32).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("إغلاق السجل")
            .padding(14)
        }
        .animation(Motion.out(0.35), value: selected?.id)
    }

    private func close() { withAnimation(Motion.out(0.4)) { model.historyOpen = false } }

    private func matches(_ a: TestAttempt) -> Bool {
        switch filter {
        case "all": return true
        case "review": return a.isReview
        default: return !a.isReview && a.lessonKey.map(LessonKey.subjectId) == filter
        }
    }

    // MARK: القائمة

    private func list(_ all: [TestAttempt], selected: String?) -> some View {
        let subjects = model.selectedSubjects.filter(\.hasTests)
        let cal = Calendar.current
        let groups = Dictionary(grouping: all) { cal.startOfDay(for: $0.startedAt) }
        let days = groups.keys.sorted(by: >)
        return VStack(alignment: .leading, spacing: 10) {
            Text("سجل الاختبارات").mojDisplay(26, .bold)
            Text("كل اختبار سلّمته، افتحه وشوف وش صح ووش غلط").mojText(13.5, .regular, Moj.muted)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    chip("الكل", "all", nil)
                    ForEach(subjects) { s in chip(s.name, s.id, SubjectStyle.tint(s.id)) }
                    chip("مراجعة", "review", nil)
                }
            }
            .scrollIndicators(.never)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(days, id: \.self) { d in
                        Text(dayTitle(d)).mojText(12.5, .medium, Moj.faint).padding(.top, 6).padding(.horizontal, 4)
                        ForEach(groups[d] ?? []) { a in row(a, on: a.id == selected) }
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.never)
        }
    }

    private func chip(_ title: String, _ value: String, _ tint: MojTint?) -> some View {
        let on = filter == value
        return Button { withAnimation(Motion.spring) { filter = value; selectedId = nil } } label: {
            HStack(spacing: 6) {
                if let tint { Circle().fill(on ? Color.white : tint.solid).frame(width: 7, height: 7) }
                Text(title).font(MojFont.text(13, on ? .medium : .regular))
            }
            .foregroundStyle(on ? (tint == nil ? Moj.onPrimary : .white) : Moj.inkSecondary)
            .padding(.horizontal, 13).frame(height: 32)
            .background(Capsule().fill(on ? (tint?.solid ?? Moj.primary) : Moj.surface))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Moj.line, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.96))
    }

    private func row(_ a: TestAttempt, on: Bool) -> some View {
        let score = Int((a.score ?? 0).rounded())
        let st = status(a)
        let total = a.questionKeys?.count
        let wrong = a.wrongQuestionKeys.count
        var meta = [subjectName(a), AR.time(a.startedAt)].compactMap { $0 }
        if let total { meta.append("\(AR.n(total - wrong)) من \(AR.n(total))") }
        if a.instant == true { meta.append("تصحيح فوري") }
        return Button { withAnimation(Motion.out(0.3)) { selectedId = a.id; show = a.wrongQuestionKeys.isEmpty ? "all" : "wrong" } } label: {
            HStack(spacing: 12) {
                Text(AR.n(score) + "%").font(MojFont.display(14, .semibold)).foregroundStyle(st.tint.text)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(st.tint.soft))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(a)).mojText(15, .medium).lineLimit(1)
                    Text(meta.joined(separator: "، ")).mojText(12.5, .regular, Moj.muted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Chip(text: st.label, tint: st.tint)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.surface))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? Moj.ink : Moj.line, lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.98))
    }

    // MARK: التفاصيل

    private struct Item: Identifiable {
        var id: String { key }
        let key: String
        let number: Int
        let wrong: Bool
    }

    private func detail(_ a: TestAttempt) -> some View {
        let keys = a.questionKeys ?? a.wrongQuestionKeys
        let wrongSet = Set(a.wrongQuestionKeys)
        let items = keys.enumerated().map { Item(key: $1, number: $0 + 1, wrong: wrongSet.contains($1)) }
        let shown = items.filter { show == "all" || (show == "wrong" ? $0.wrong : !$0.wrong) }
        let st = status(a)
        let right = (a.questionKeys?.count ?? 0) - a.wrongQuestionKeys.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text([subjectName(a), AR.date(a.startedAt, style: "EEEE d MMMM") + "، " + AR.time(a.startedAt)].compactMap { $0 }.joined(separator: "، "))
                        .mojText(13, .regular, st.tint.text)
                    Text(title(a)).mojDisplay(22, .bold).lineLimit(1)
                }
                Spacer()
                if a.questionKeys != nil { stat(AR.n(right), "صح", Moj.success.text) }
                stat(AR.n(a.wrongQuestionKeys.count), "خطأ", Moj.error.text)
                stat(AR.clock(a.duration), "الوقت", Moj.ink)
                Text(AR.n(Int((a.score ?? 0).rounded())) + "%").font(MojFont.display(38, .semibold)).foregroundStyle(st.tint.text)
            }
            .padding(.trailing, 30)
            if a.questionKeys != nil {
                Segmented(options: [("all", "الكل (\(AR.n(items.count)))"), ("wrong", "الأخطاء (\(AR.n(a.wrongQuestionKeys.count)))"), ("right", "الصح (\(AR.n(right)))")],
                          selection: $show)
            } else {
                Text("هذا اختبار قديم، محفوظ منه الأخطاء بس. الاختبارات الجديدة تنحفظ كاملة.").mojText(13, .regular, Moj.muted)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(shown) { item in HistoryQuestionRow(attempt: a, key: item.key, number: item.number, wrong: item.wrong) }
                    if shown.isEmpty {
                        Text(show == "wrong" ? "ما غلطت في ولا سؤال" : "ما فيه أسئلة هنا").mojText(14, .regular, Moj.muted).padding(30)
                    }
                }
                .padding(1)
            }
            .scrollIndicators(.never)
            if canRetake(a), let lk = a.lessonKey {
                HStack {
                    Button("أعد الاختبار") {
                        model.historyOpen = false
                        model.beginTest(lessonKey: lk)
                    }
                    .buttonStyle(CTAStyle())
                    .environment(\.mojTint, SubjectStyle.tint(LessonKey.subjectId(lk)))
                    Spacer()
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(value).font(MojFont.display(18, .semibold)).foregroundStyle(color)
            Text(label).mojText(12, .regular, Moj.muted)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surface))
    }

    // MARK: مساعدات

    private func canRetake(_ a: TestAttempt) -> Bool {
        guard let lk = a.lessonKey, !a.isReview, a.isPractice != true, model.state.phase == .studying else { return false }
        return model.state.period?.lessons.contains(lk) == true
    }

    private func title(_ a: TestAttempt) -> String {
        if a.isReview { return "مراجعة من «أخطائي»" }
        if a.isPractice == true { return "اختبار عشوائي" }
        return a.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.lesson.title } ?? "اختبار"
    }

    private func subjectName(_ a: TestAttempt) -> String? {
        guard !a.isReview, a.isPractice != true else { return nil }
        return a.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.subject.name }
    }

    private func status(_ a: TestAttempt) -> (label: String, tint: MojTint) {
        if a.isReview { return ("مراجعة", Moj.pause) }
        if a.isPractice == true { return ("عشوائي", Moj.pause) }
        return (a.score ?? 0) > model.settings.passAbovePercent ? ("ناجح", Moj.success) : ("ما نجح", Moj.error)
    }

    private func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "اليوم" }
        if cal.isDateInYesterday(d) { return "أمس" }
        return AR.date(d, style: "EEEE d MMMM")
    }
}

/// سؤال في سجل الاختبارات: السؤال، وإجابتك والصح، والشرح.
private struct HistoryQuestionRow: View {
    @Environment(AppModel.self) private var model
    let attempt: TestAttempt
    let key: String
    let number: Int
    let wrong: Bool
    @State private var open = false

    var body: some View {
        let q = model.core?.question(forKey: key)
        let given = attempt.answers?[key] ?? (wrong ? model.state.mistakes[key]?.lastAnswer : nil)
        let entry = wrong ? model.core?.correctAnswer(forKey: key) : nil
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Motion.out(0.3)) { open.toggle() } } label: {
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().fill(wrong ? Moj.error.solid : Moj.success.solid)
                        Image(systemName: wrong ? "xmark" : "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    }
                    .frame(width: 24, height: 24)
                    Text("\(AR.n(number)). " + (q?.text ?? "سؤال محذوف")).mojText(15, .medium, Moj.ink)
                        .lineSpacing(4)
                        .lineLimit(wrong || open ? nil : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 11)).foregroundStyle(Moj.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if wrong || open {
                HStack(alignment: .top, spacing: 10) {
                    if wrong {
                        pill("إجابتك", text(given, q), Moj.error)
                        pill("الصح", text(entry?.answer, q), Moj.success)
                    } else {
                        pill("إجابتك (صح)", text(given, q), Moj.success)
                    }
                }
                .padding(.leading, 34)
                if let e = entry?.explanation, !e.isEmpty {
                    Text(e).mojText(13.5, .regular, Moj.inkSecondary).lineSpacing(5).padding(.leading, 34)
                        .lineLimit(open ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                    if !open {
                        Text("اضغط على السؤال عشان تشوف الشرح كامل").mojText(12, .regular, Moj.faint).padding(.leading, 34)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.surface))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
    }

    private func pill(_ title: String, _ value: String, _ tint: MojTint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).mojText(11.5, .regular, tint.text)
            Text(value).mojText(13.5, .medium, tint.text)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.soft))
    }

    private func text(_ v: AnswerValue?, _ q: Question?) -> String {
        guard let v else { return "ما جاوبت" }
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return q?.choices?.first { $0.id == id }?.text ?? id
        }
    }
}

import SwiftUI
import Charts

/// تقدمي: المواد والإحصائيات.
struct ProgressScreen: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("تقدمي").mojDisplay(42, .bold)
                Spacer()
                Segmented(options: [(0, "المواد"), (1, "الإحصائيات")], selection: $section)
            }
            .reveal()
            if section == 0 { SubjectsProgress() } else { StatsView() }
        }
        .onChange(of: section) { _, _ in model.markTransition() }
    }
}

struct SubjectsProgress: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 14) {
            if model.editingProgress {
                HStack {
                    Text("اضغط على أي درس عشان تعفيه أو ترجعه").mojText(16, .medium, Moj.tealDeep)
                    Spacer()
                    Button("إلغاء") { model.pendingExempt = [:]; model.editingProgress = false }.buttonStyle(.mojOutline)
                    Button("حفظ") {
                        let changes = model.pendingExempt
                        if model.guardianSessionValid, model.guardianDo({ try $0.setExempt(token: $1, changes: changes) }) {
                            model.pendingExempt = [:]
                            model.editingProgress = false
                        } else {
                            model.guardianStartInEdit = true
                            model.showGuardian = true
                        }
                    }.buttonStyle(.mojTeal)
                }
                .padding(.horizontal, 22).padding(.vertical, 10)
                .background(Capsule().fill(Moj.mint))
            } else {
                HStack {
                    Spacer()
                    Button("تعديل التقدم") { model.guardianStartInEdit = true; model.showGuardian = true }
                        .buttonStyle(.moj(.outline, size: 14, height: 40))
                }
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 18)], spacing: 18) {
                    ForEach(Array(model.selectedSubjects.enumerated()), id: \.element.id) { i, s in
                        SubjectCard(subject: s).reveal(0.04 * Double(i))
                    }
                }
                .padding(4)
            }
        }
    }
}

struct SubjectCard: View {
    @Environment(AppModel.self) private var model
    let subject: Subject

    var body: some View {
        let f = model.subjectFraction(subject)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                WaterTank(fraction: f, cornerRadius: 20).frame(width: 84, height: 110)
                VStack(alignment: .leading, spacing: 4) {
                    Text(subject.name).mojDisplay(26, .bold)
                    CountUp(target: f * 100, suffix: "٪").font(MojFont.display(34, .semibold)).foregroundStyle(Moj.tealText)
                    if !subject.hasTests { Text("بدون اختبارات").mojText(13, .regular, Moj.muted) }
                }
                Spacer()
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                    ForEach(model.lessons(of: subject).flatMap { $0.1 }) { l in
                        lessonButton(l)
                    }
                }
            }
            .frame(maxHeight: 150)
        }
        .padding(22)
        .mojCard()
    }

    private func lessonButton(_ l: Lesson) -> some View {
        let key = LessonKey.make(subject.id, l.id)
        let p = model.progress(key)
        let pending = model.pendingExempt[key]
        let exempt = pending ?? (p.status == .exempt)
        let complete = exempt || p.status.isComplete
        let number = (model.lessons(of: subject).flatMap { $0.1 }.firstIndex(of: l) ?? 0) + 1
        return Button {
            if model.editingProgress {
                model.pendingExempt[key] = !exempt
            } else {
                model.open(lessonKey: key)
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(complete ? (exempt ? Moj.track : Moj.tealButton) : Moj.surface)
                RoundedRectangle(cornerRadius: 14).strokeBorder(complete ? Color.clear : Moj.outline, lineWidth: 1.5)
                if complete {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(exempt ? Moj.muted : .white)
                } else {
                    Text(AR.n(number)).font(MojFont.text(14, .semibold)).foregroundStyle(Moj.inkSecondary)
                }
                if pending != nil {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Moj.amber, lineWidth: 2)
                }
            }
            .frame(width: 46, height: 46)
        }
        .buttonStyle(.plain)
        .help(l.title)
        .accessibilityLabel("\(l.title)\(complete ? (exempt ? "، مُعفى" : "، خلص") : "")")
    }
}

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var today = true

    var body: some View {
        let s = model.core?.stats(todayOnly: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Segmented(options: [(true, "اليوم"), (false, "الفترة كاملة")], selection: $today)
                    Spacer()
                }
                if let s {
                    if !s.hasAnyData {
                        Text("الأرقام تبان بعد أول ساعة مذاكرة").mojText(15, .medium, Moj.muted)
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Capsule().fill(Moj.surfaceSoft))
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16),
                                        GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                        StatTile(title: "وقت المذاكرة", value: AR.duration(s.studySeconds), note: nil)
                        StatTile(title: "الدروس المنجزة", value: "\(AR.n(s.lessonsDone)) من \(AR.n(s.lessonsTotal))", note: nil)
                        StatTile(title: "البريكات", value: AR.n(s.shortBreaks + s.longBreaks),
                                 note: "\(AR.n(s.longBreaks)) طويل، \(AR.n(Int(s.breakMinutes))) دقيقة، أكل \(AR.n(s.meals))")
                        StatTile(title: "أهداف الساعة", value: s.goalsTotal == 0 ? "—" : AR.percent(Double(s.goalsAchieved) / Double(s.goalsTotal) * 100),
                                 note: "\(AR.n(s.goalsAchieved)) من \(AR.n(s.goalsTotal))")
                    }
                    HStack(alignment: .top, spacing: 16) {
                        dailyChart(s).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 16) {
                            forecastCard(s)
                            insightCard(s)
                        }
                        .frame(width: 380)
                    }
                    subjectTime(s)
                }
            }
            .padding(4)
        }
        .onChange(of: today) { _, _ in model.markTransition() }
    }

    private func dailyChart(_ s: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("وقت المذاكرة اليومي").mojText(16, .semibold)
            Chart(s.daily) { d in
                BarMark(x: .value("اليوم", d.date, unit: .day), y: .value("ساعات", d.seconds / 3600))
                    .foregroundStyle(d.dayKey == model.state.dayKey ? Moj.tealButton : Moj.teal.opacity(0.55))
                    .cornerRadius(6)
            }
            .chartYAxis {
                AxisMarks { v in
                    AxisGridLine().foregroundStyle(Moj.line)
                    AxisValueLabel { Text(AR.digits(String(format: "%.0f", v.as(Double.self) ?? 0)) + " س").font(MojFont.text(13)) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { v in
                    AxisValueLabel { Text(v.as(Date.self).map { AR.date($0, style: "d/M") } ?? "").font(MojFont.text(13)) }
                }
            }
            .frame(height: 220)
        }
        .padding(22)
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
        return VStack(alignment: .leading, spacing: 8) {
            Text("توقع الانتهاء").mojText(14, .medium, Moj.muted)
            Text(text).mojText(18, .semibold, color)
            if let d = model.state.period?.deadline {
                Text("موعد النهاية: \(AR.date(d))").mojText(13, .regular, Moj.muted)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mojCard()
    }

    private func insightCard(_ s: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("الدروس الضعيفة").mojText(14, .medium, Moj.muted)
            if s.weakLessons.isEmpty {
                Text("ما فيه درس رسبت فيه مرتين").mojText(15)
            } else {
                ForEach(s.weakLessons, id: \.self) { k in
                    Button { model.open(lessonKey: k) } label: {
                        Text(model.catalog?.lesson(key: k)?.lesson.title ?? k).mojText(15, .medium, Moj.mistakeText)
                    }.buttonStyle(.plain)
                }
            }
            Divider()
            Text("أفضل وقت لك").mojText(14, .medium, Moj.muted)
            if let h = s.bestHour {
                Text("من \(hourText(h)) إلى \(hourText((h + 2) % 24))").mojText(15, .semibold)
            } else {
                Text("يبان بعد ٣ أيام مذاكرة").mojText(15, .regular, Moj.muted)
            }
            if let a = s.averageBestScore {
                Divider()
                Text("متوسط أفضل درجة \(AR.percent(a))، والنجاح من أول محاولة \(AR.percent(s.firstAttemptPassRate ?? 0))").mojText(14, .regular, Moj.inkSecondary)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mojCard()
    }

    private func subjectTime(_ s: StatsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("توزيع الوقت").mojText(16, .semibold)
            ForEach(s.subjects) { sub in
                HStack(spacing: 14) {
                    Text(model.catalog?.subject(id: sub.subjectId)?.name ?? sub.subjectId).mojText(15, .medium).frame(width: 120, alignment: .leading)
                    GeometryReader { g in
                        let maxS = max(1, s.subjects.map(\.seconds).max() ?? 1)
                        Capsule().fill(Moj.teal).frame(width: max(6, g.size.width * sub.seconds / maxS))
                    }
                    .frame(height: 10)
                    Text(AR.duration(sub.seconds)).mojText(14, .regular, Moj.inkSecondary).frame(width: 80, alignment: .trailing)
                    Text("باقي \(AR.n(sub.remainingLessons))").mojText(13, .regular, Moj.muted).frame(width: 70, alignment: .trailing)
                }
            }
        }
        .padding(22)
        .mojCard()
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
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).mojText(14, .medium, Moj.muted)
            Text(value).mojDisplay(34, .bold)
            if let note { Text(note).mojText(13, .regular, Moj.muted) }
        }
        .padding(22)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .mojCard()
    }
}

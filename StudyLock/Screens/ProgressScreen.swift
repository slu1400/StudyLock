import SwiftUI

/// تقدمي: المواد والإحصائيات.
struct ProgressScreen: View {
    @Environment(AppModel.self) private var model
    @State private var section = 0

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("تقدمي").mojDisplay(40, .bold)
                    Text(model.editingProgress ? "اضغط على أي درس باقي عشان تعفيه، أو على درس مُعفى عشان ترجعه" : "التعديل يحتاج الرقم السري، عشان ما ينتجاوز القفل")
                        .mojText(14, .regular, Moj.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        PillButton(title: "المواد", on: section == 0) { section = 0 }
                        PillButton(title: "الإحصائيات", on: section == 1) { section = 1 }
                    }
                    .padding(4)
                    .mojCard(radius: 999)
                    if section == 0 {
                        if model.editingProgress {
                            Button("إلغاء") { model.pendingExempt = [:]; model.editingProgress = false }
                                .buttonStyle(CardPillStyle())
                            Button { saveEdit() } label: {
                                Text("حفظ التقدم").font(MojFont.text(15, .semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 24).frame(height: 46)
                                    .background(Capsule().fill(Moj.tealButton)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button { model.guardianStartInEdit = true; model.showGuardian = true; model.onWindowModeChange?() } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "pencil").font(.system(size: 14, weight: .semibold))
                                    Text("تعديل التقدم").font(MojFont.text(15))
                                }
                                .foregroundStyle(Moj.onPrimary)
                                .padding(.horizontal, 20).frame(height: 46)
                                .background(Capsule().fill(Moj.primary)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .fixedSize()
            }
            .reveal()
            if section == 0 { SubjectsProgress() } else { StatsView() }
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
                        SubjectCard(subject: s).reveal(0.06 * Double(i))
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.never)
            HStack(spacing: 18) {
                legend(fill: Moj.tealButton, stroke: nil, "نجحت أو خلّصت")
                legend(fill: Moj.mint, stroke: Moj.tealDeep, "مُعفى من الشخص الثاني")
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
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                WaterTank(fraction: max(f, 0.04), cornerRadius: 22, background: Moj.surfaceSoft)
                CountUp(target: f * 100, suffix: "٪").font(MojFont.display(46, .bold))
                    .foregroundStyle(f >= 0.55 ? Color.white : Moj.ink)
            }
            .frame(height: 140)
            HStack(alignment: .firstTextBaseline) {
                Text(subject.name).mojDisplay(21, .bold)
                Spacer()
                Text("\(AR.n(done)) من \(AR.n(lessons.count))" + (subject.hasTests ? "" : "، بدون اختبارات")).mojText(13, .regular, Moj.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(Array(lessons.enumerated()), id: \.element.id) { i, l in lessonChip(l, number: i + 1) }
            }
        }
        .padding(14)
        .mojCard()
        .overlay {
            if model.editingProgress {
                RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Moj.tealButton, lineWidth: 2)
            }
        }
    }

    private func lessonChip(_ l: Lesson, number: Int) -> some View {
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
                .foregroundStyle(passed ? Color.white : exempt ? Moj.tealDeep : Moj.inkSecondary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(passed ? Moj.tealButton : exempt ? Moj.mint : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(passed ? Color.clear : exempt ? Moj.tealDeep : Moj.outline, lineWidth: 1.5))
                .overlay(alignment: .topTrailing) {
                    if pending != nil { Circle().fill(Moj.amber).frame(width: 8, height: 8).offset(x: 2, y: -2) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(l.title)
        .accessibilityLabel("الدرس \(AR.n(number))، \(l.title)\(passed ? "، ناجح" : exempt ? "، مُعفى" : "")")
    }
}

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var today = true

    var body: some View {
        let s = model.core?.stats(todayOnly: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 2) {
                    PillButton(title: "اليوم", on: today) { today = true }
                    PillButton(title: "الفترة كاملة", on: !today) { today = false }
                }
                .padding(4)
                .mojCard(radius: 999)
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
                        StatTile(title: "وقت المذاكرة", value: AR.duration(s.studySeconds), note: nil)
                        StatTile(title: "الدروس المنجزة", value: "\(AR.n(s.lessonsDone)) من \(AR.n(s.lessonsTotal))", note: nil)
                        StatTile(title: "البريكات", value: AR.n(s.shortBreaks + s.longBreaks),
                                 note: "\(AR.n(s.longBreaks)) طويل، \(AR.n(Int(s.breakMinutes))) دقيقة، أكل \(AR.n(s.meals))")
                        StatTile(title: "أهداف الساعة", value: s.goalsTotal == 0 ? "—" : AR.percent(Double(s.goalsAchieved) / Double(s.goalsTotal) * 100),
                                 note: "\(AR.n(s.goalsAchieved)) من \(AR.n(s.goalsTotal))")
                    }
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

    private func cardTitle(_ t: String) -> some View { Text(t).mojDisplay(19, .bold) }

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
                        Text(AR.digits(String(format: "%.1f", h)).replacingOccurrences(of: ".", with: "٫")).mojText(12.5, .regular, Moj.inkSecondary)
                        GeometryReader { g in
                            VStack {
                                Spacer(minLength: 0)
                                UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 10)
                                    .fill(isToday ? Moj.tealButton : Moj.foam)
                                    .frame(width: min(44, g.size.width), height: max(4, g.size.height * h / maxH))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        Text(isToday ? "اليوم" : AR.date(d.date, style: "EEEE")).mojText(12.5, .regular, Moj.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 170)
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
                Text("يبان بعد ٣ أيام مذاكرة").mojText(15, .regular, Moj.muted)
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
                        Text(model.catalog?.subject(id: sub.subjectId)?.name ?? sub.subjectId).mojText(13.5)
                        Spacer()
                        Text("\(AR.n(Int((pct * 100).rounded())))٪ من وقتك، \(AR.n(sub.remainingLessons)) باقي").mojText(13, .regular, Moj.muted)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.track)
                            Capsule().fill(Moj.tealButton).frame(width: max(4, g.size.width * pct))
                        }
                    }
                    .frame(height: 8)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
        VStack(alignment: .leading, spacing: 4) {
            Text(title).mojText(13, .regular, Moj.muted)
            Text(value).mojDisplay(34, .bold).lineLimit(1).minimumScaleFactor(0.6)
            if let note { Text(note).mojText(13, .regular, Moj.tealText) }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mojCard()
    }
}

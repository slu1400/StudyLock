import SwiftUI

/// أخطائي: كل سؤال غلطت فيه، مع المراجعة المتباعدة.
struct MistakesView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: String = "all"

    var body: some View {
        let subjects = model.selectedSubjects.filter(\.hasTests)
        let total = model.state.mistakes.count
        let all = model.state.mistakes.values
            .filter { filter == "all" || LessonKey.subjectId($0.lessonKey) == filter }
            .sorted { $0.nextReview < $1.nextReview }
        let intervals = model.settings.reviewIntervalsDays.map { daysText(Int($0)) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        if total > 0 {
                            Text(countText(total)).mojText(13, .regular, Moj.mistakeText)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Capsule().fill(Moj.mistakeBg))
                        }
                    }
                    Text("كل سؤال تغلط فيه ينحفظ هنا ويرجع لك " + joinThen(intervals)).mojText(14, .regular, Moj.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if total > 0 {
                    HStack(spacing: 8) {
                        Button("اختبرني فيها كلها") { model.beginReview(all: true) }.buttonStyle(.moj(.outline, size: 15, height: 46))
                        Button("اختبرني في اللي حان وقتها (\(AR.n(model.dueCount)))") { model.beginReview(all: false) }
                            .buttonStyle(CTAStyle())
                            .disabled(model.dueCount == 0)
                    }
                    .fixedSize()
                }
            }
            .reveal()
            if total == 0 {
                VStack(spacing: 10) {
                    ZStack {
                        Circle().fill(Moj.tealButton)
                        DrawnCheck(color: .white, lineWidth: 5, delay: 0.3).frame(width: 36, height: 36)
                    }
                    .frame(width: 72, height: 72)
                    Text("ما عندك أخطاء").mojDisplay(26, .semibold)
                    Text("كل سؤال تغلط فيه بيرجع لك هنا لين تثبّته").mojText(15, .regular, Moj.muted)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mojCard()
                .reveal(0.06)
            } else {
                HStack(spacing: 8) {
                    filterChip("الكل", "all", tint: nil)
                    ForEach(subjects) { s in filterChip(s.name, s.id, tint: SubjectStyle.tint(s.id)) }
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { i, m in
                            MistakeCard(mistake: m).reveal(Motion.stagger(i, base: 0.04)).hoverLift()
                        }
                    }
                    .padding(2)
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: filter) { _, _ in model.markTransition() }
    }

    private func filterChip(_ title: String, _ value: String, tint: MojTint?) -> some View {
        let on = filter == value
        return Button { withAnimation(Motion.spring) { filter = value } } label: {
            HStack(spacing: 6) {
                if let tint { Circle().fill(on ? Color.white : tint.solid).frame(width: 8, height: 8) }
                Text(title).font(MojFont.text(14, on ? .medium : .regular))
            }
            .foregroundStyle(on ? (tint == nil ? Moj.onPrimary : .white) : Moj.inkSecondary)
            .padding(.horizontal, 16).frame(height: 38)
            .background(Capsule().fill(on ? (tint?.solid ?? Moj.primary) : Moj.surface))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Moj.line, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.96))
    }

    private func countText(_ n: Int) -> String {
        n == 1 ? "سؤال واحد" : n == 2 ? "سؤالين" : n <= 10 ? "\(AR.n(n)) أسئلة" : "\(AR.n(n)) سؤال"
    }

    private func daysText(_ d: Int) -> String {
        if d == 7 { return "أسبوع" }
        if d == 14 { return "أسبوعين" }
        return d == 1 ? "يوم" : d == 2 ? "يومين" : d <= 10 ? "\(AR.n(d)) أيام" : "\(AR.n(d)) يوم"
    }

    private func joinThen(_ parts: [String]) -> String {
        guard let first = parts.first else { return "" }
        return "بعد " + ([first] + parts.dropFirst().map { "ثم " + $0 }).joined(separator: "، ")
    }
}

struct MistakeCard: View {
    @Environment(AppModel.self) private var model
    let mistake: Mistake

    var body: some View {
        let ref = model.catalog?.lesson(key: mistake.lessonKey)
        let q = model.core?.question(forKey: mistake.questionKey)
        let entry = model.core?.correctAnswer(forKey: mistake.questionKey)
        let due = mistake.nextReview <= model.now
        let times = mistake.wrongCount
        let tint = SubjectStyle.tint(ref?.subject.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(ref?.subject.name ?? "").font(MojFont.text(13, .medium)).foregroundStyle(tint.text)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(tint.soft))
                Text(ref?.lesson.title ?? "").mojText(13, .regular, Moj.muted).lineLimit(1)
                Spacer()
                Text(due ? "حان وقته" : nextText(mistake.nextReview))
                    .mojText(13, .regular, due ? Moj.mistakeText : Moj.muted)
                    .padding(.horizontal, due ? 10 : 0).padding(.vertical, 3)
                    .background(Capsule().fill(due ? Moj.mistakeBg : Color.clear))
            }
            Text(q?.text ?? "سؤال محذوف").mojText(15.5).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Label("إجابتك: \(text(mistake.lastAnswer, q))", systemImage: "xmark").mojText(14, .regular, Moj.error.text)
                Label("الصح: \(text(entry?.answer, q))", systemImage: "checkmark").mojText(14, .regular, Moj.success.text)
            }
            if let e = entry?.explanation, !e.isEmpty {
                Text(e + (q?.page.map { "، صفحة \(AR.n($0))" } ?? ""))
                    .mojText(13.5, .regular, Moj.inkSecondary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Moj.surfaceSoft))
            }
            Rectangle().fill(Moj.line).frame(height: 1).padding(.top, 2)
            HStack {
                HStack(spacing: 6) {
                    HStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { j in
                            Circle().fill(j < times ? tint.solid : Moj.track).frame(width: 8, height: 8)
                        }
                    }
                    Text("غلطت فيه " + (times == 1 ? "مرة" : times == 2 ? "مرتين" : "\(AR.n(times)) مرات")).mojText(13, .regular, Moj.muted)
                }
                Spacer()
                if let q {
                    AskChatGPTButton {
                        model.askChatGPT(questionKey: mistake.questionKey, question: q, yours: mistake.lastAnswer,
                                         correct: entry?.answer, explanation: entry?.explanation)
                    }
                }
                FavoriteStar(key: mistake.questionKey, compact: true)
                Button { model.reportingQuestion = mistake.questionKey } label: {
                    Label("بلّغ عن السؤال", systemImage: "flag").font(MojFont.text(13)).foregroundStyle(Moj.muted)
                        .padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mojCard()
    }

    private func nextText(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: model.now), to: cal.startOfDay(for: d)).day ?? 0
        switch days {
        case ...1: return "يرجع بكرة"
        case 2: return "بعد يومين"
        case 7: return "بعد أسبوع"
        case 3...10: return "بعد \(AR.n(days)) أيام"
        default: return "بعد \(AR.n(days)) يوم"
        }
    }

    private func text(_ v: AnswerValue?, _ q: Question?) -> String {
        guard let v else { return "ما جاوبت" }
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return q?.choices?.first { $0.id == id }?.text ?? id
        }
    }
}

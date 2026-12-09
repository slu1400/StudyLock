import SwiftUI

/// أخطائي: كل سؤال غلطت فيه، مع المراجعة المتباعدة.
struct MistakesView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: String = "all"

    var body: some View {
        let subjects = model.selectedSubjects.filter(\.hasTests)
        let all = model.state.mistakes.values
            .filter { filter == "all" || LessonKey.subjectId($0.lessonKey) == filter }
            .sorted { $0.nextReview < $1.nextReview }
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Text("أخطائي").mojDisplay(42, .bold)
                Spacer()
                Segmented(options: [("all", "الكل")] + subjects.map { ($0.id, $0.name) }, selection: $filter)
            }
            .reveal()
            if model.state.mistakes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.seal").font(.system(size: 54)).foregroundStyle(Moj.tealText)
                    Text("ما عندك أخطاء").mojDisplay(32, .bold)
                    Text("كل سؤال تغلط فيه بيرجع لك هنا").mojText(17, .regular, Moj.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .reveal(0.06)
            } else {
                HStack(spacing: 12) {
                    Text("\(AR.n(model.dueCount)) حان وقتها، و\(AR.n(model.state.mistakes.count)) كلها").mojText(15, .medium, Moj.inkSecondary)
                    Spacer()
                    Button("اختبرني في اللي حان وقتها") { model.beginReview(all: false) }.buttonStyle(.mojPrimary).disabled(model.dueCount == 0)
                    Button("اختبرني فيها كلها") { model.beginReview(all: true) }.buttonStyle(.mojOutline)
                }
                .reveal(0.04)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 16)], spacing: 16) {
                        ForEach(all) { m in MistakeCard(mistake: m) }
                    }
                    .padding(4)
                }
            }
        }
        .onChange(of: filter) { _, _ in model.markTransition() }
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(ref?.subject.name ?? "")، \(ref?.lesson.title ?? "")").mojText(13, .medium, Moj.muted)
                Spacer()
                HStack(spacing: 3) {
                    ForEach(0..<min(5, mistake.wrongCount), id: \.self) { _ in Circle().fill(Moj.mistakeDot).frame(width: 7, height: 7) }
                }
                .accessibilityLabel("غلطت \(AR.n(mistake.wrongCount)) مرات")
            }
            Text(q?.text ?? "سؤال محذوف").mojText(17, .medium)
            HStack(alignment: .top, spacing: 10) {
                pill("إجابتك", text(mistake.lastAnswer, q), Moj.mistakeBg, Moj.mistakeText)
                pill("الصح", text(entry?.answer, q), Moj.mint, Moj.tealDeep)
            }
            if let e = entry?.explanation, !e.isEmpty { Text(e).mojText(14, .regular, Moj.inkSecondary) }
            HStack {
                Chip(text: due ? "حان وقتها" : "ترجع \(AR.date(mistake.nextReview, style: "EEEE"))",
                     fill: due ? Moj.mistakeBg : Moj.surfaceSoft, color: due ? Moj.mistakeText : Moj.inkSecondary)
                if mistake.correctStreak > 0 {
                    Text("صح \(AR.n(mistake.correctStreak)) من \(AR.n(model.settings.reviewCorrectToClear))").mojText(13, .regular, Moj.tealText)
                }
                Spacer()
                Button("بلّغ عن السؤال") { model.reportingQuestion = mistake.questionKey }.buttonStyle(.moj(.ghost, size: 13, height: 36))
            }
        }
        .padding(22)
        .mojCard(radius: 24)
    }

    private func text(_ v: AnswerValue?, _ q: Question?) -> String {
        guard let v else { return "—" }
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return q?.choices?.first { $0.id == id }?.text ?? id
        }
    }

    private func pill(_ title: String, _ value: String, _ fill: Color, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).mojText(13, .medium, color)
            Text(value).mojText(14, .semibold, color)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(fill))
    }
}

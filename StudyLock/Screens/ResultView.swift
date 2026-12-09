import SwiftUI

struct ResultView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let r = model.result { content(r) }
    }

    private func content(_ r: TestResult) -> some View {
        let lessonKey = r.lessonKey
        let ref = lessonKey.flatMap { model.catalog?.lesson(key: $0) }
        let passed = r.isReview || r.passed
        return ScrollView {
            VStack(spacing: 24) {
                ZStack {
                    if passed && !r.isReview {
                        Circle().fill(Moj.mint).frame(width: 230, height: 230).reveal()
                    }
                    VStack(spacing: 0) {
                        CountUp(target: r.score, suffix: "٪", duration: 1.8)
                            .font(MojFont.display(110, .bold))
                            .foregroundStyle(passed ? Moj.tealDeep : Moj.ink)
                        Text("\(AR.n(r.correctCount)) من \(AR.n(r.total)) صح").mojText(16, .regular, Moj.muted)
                    }
                }
                .padding(.top, 20)

                VStack(spacing: 8) {
                    Text(headline(r)).mojDisplay(42, .bold).multilineTextAlignment(.center)
                    Text(subline(r)).mojText(17, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                }
                .reveal(0.1)

                HStack(spacing: 12) {
                    if r.isReview {
                        Button("رجوع للمذاكرة") { close() }.buttonStyle(.moj(.primary, height: 52))
                    } else if r.passed {
                        if let next = nextLesson(after: lessonKey) {
                            Button("الدرس التالي") { close(); model.open(lessonKey: next) }.buttonStyle(.moj(.teal, height: 52))
                        } else {
                            Button("رجوع للمادة") { close() }.buttonStyle(.moj(.teal, height: 52))
                        }
                        Button("أعد الاختبار") { retake(lessonKey) }.buttonStyle(.moj(.outline, height: 52))
                    } else {
                        Button("أعد الاختبار") { retake(lessonKey) }.buttonStyle(.moj(.primary, height: 52))
                        Button("ارجع للدرس") { close(); if let k = lessonKey { model.open(lessonKey: k) } }.buttonStyle(.moj(.outline, height: 52))
                    }
                }
                .reveal(0.16)

                if !r.wrong.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("الأسئلة الغلط").mojDisplay(26, .semibold)
                        ForEach(r.wrong) { w in WrongCard(item: w, subject: ref?.subject) }
                    }
                    .frame(maxWidth: 860, alignment: .leading)
                    .reveal(0.22)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(40)
        }
    }

    private func headline(_ r: TestResult) -> String {
        if r.isReview { return "خلصت المراجعة" }
        if r.passed { return r.wasAlreadyPassed ? "نجحت مرة ثانية" : "نجحت" }
        if r.wasAlreadyPassed { return "الدرس باقي ناجح" }
        return "تحتاج أكثر من \(AR.percent(model.settings.passAbovePercent))"
    }

    private func subline(_ r: TestResult) -> String {
        if r.isReview {
            return "طلع من «أخطائي» \(AR.n(r.reviewCleared)) \(r.reviewCleared == 1 ? "سؤال" : "أسئلة")، وباقي \(AR.n(r.reviewRemaining))."
        }
        if r.wasAlreadyPassed, let b = r.bestScore { return "أفضل درجة لك \(AR.percent(b)) تبقى محسوبة." }
        if r.passed { return "الدرس انحسب. كمّل على راحتك." }
        return "راجع الأسئلة الغلط تحت، وارجع للدرس أو أعد الاختبار متى ما تبي."
    }

    private func nextLesson(after key: String?) -> String? {
        guard let key else { return nil }
        let sid = LessonKey.subjectId(key)
        return model.core?.suggestedLesson(in: sid)
    }

    private func close() {
        withAnimation(Motion.out(0.5)) { model.result = nil }
        model.markTransition()
    }

    private func retake(_ key: String?) {
        close()
        if let key { model.beginTest(lessonKey: key) }
    }
}

struct WrongCard: View {
    @Environment(AppModel.self) private var model
    let item: WrongItem
    let subject: Subject?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.question.text).mojText(17, .medium)
            HStack(alignment: .top, spacing: 12) {
                answerBox(title: "إجابتك", text: answerText(item.yourAnswer), fill: Moj.mistakeBg, color: Moj.mistakeText)
                answerBox(title: "الصح", text: answerText(item.correct), fill: Moj.mint, color: Moj.tealDeep)
            }
            if let e = item.explanation, !e.isEmpty { Text(e).mojText(15, .regular, Moj.inkSecondary) }
            HStack {
                if let p = item.question.page { Text("صفحة \(AR.n(p))").mojText(13, .medium, Moj.muted) }
                Spacer()
                Button("بلّغ عن السؤال") { model.reportingQuestion = item.key }.buttonStyle(.moj(.ghost, size: 13, height: 36))
            }
        }
        .padding(22)
        .mojCard(radius: 24)
    }

    private func answerText(_ v: AnswerValue?) -> String {
        guard let v else { return "ما جاوبت" }
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return item.question.choices?.first { $0.id == id }?.text ?? id
        }
    }

    private func answerBox(title: String, text: String, fill: Color, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).mojText(13, .medium, color)
            Text(text).mojText(15, .semibold, color)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(fill))
    }
}

struct ReportQuestionView: View {
    @Environment(AppModel.self) private var model
    let questionKey: String
    @State private var reason: ReportReason = .wrongAnswer
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("بلّغ عن السؤال").mojDisplay(28, .bold)
            ForEach(ReportReason.allCases, id: \.self) { r in
                Button { reason = r } label: {
                    HStack {
                        Image(systemName: reason == r ? "largecircle.fill.circle" : "circle").foregroundStyle(reason == r ? Moj.tealText : Moj.outline)
                        Text(label(r)).mojText(16)
                        Spacer()
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            TextField("ملاحظة (اختياري)", text: $note, axis: .vertical)
                .textFieldStyle(.plain).font(MojFont.text(15)).lineLimit(3...5)
                .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Moj.surfaceSoft))
                .modifier(NoWritingTools())
            Text("السؤال يتعلّم، والشخص الثاني يقدر يستثنيه من الاختبارات.").mojText(13, .regular, Moj.muted)
            HStack {
                Button("أرسل") {
                    model.perform { $0.reportQuestion(key: questionKey, reason: reason, note: note) }
                    model.reportingQuestion = nil
                }.buttonStyle(.moj(.primary, expand: true))
                Button("إلغاء") { model.reportingQuestion = nil }.buttonStyle(.moj(.outline, expand: true))
            }
        }
        .padding(30)
        .frame(width: 460)
        .mojCard()
    }

    private func label(_ r: ReportReason) -> String {
        switch r { case .wrongAnswer: return "الإجابة غلط"; case .incomplete: return "السؤال ناقص"; case .unrelated: return "ما له علاقة بالدرس" }
    }
}

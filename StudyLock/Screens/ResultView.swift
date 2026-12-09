import SwiftUI

struct ResultView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let r = model.result { content(r) }
    }

    private func content(_ r: TestResult) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ResultWater(fraction: r.isReview || r.passed ? 0.40 : 0.22)
                Group {
                    if r.isReview { review(r, geo.size) }
                    else if r.passed { pass(r, geo.size) }
                    else { fail(r) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func lessonName(_ r: TestResult) -> String {
        r.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.lesson.title } ?? ""
    }

    private func correctLine(_ r: TestResult) -> String {
        "\(AR.n(r.correctCount)) من \(AR.n(r.total)) إجابة صحيحة"
    }

    private func savedLine(_ r: TestResult) -> String? {
        let n = r.wrong.count
        if n == 0 { return nil }
        if n == 1 { return "سؤال واحد انحفظ في «أخطائي»" }
        if n == 2 { return "سؤالين انحفظوا في «أخطائي»" }
        return "\(AR.n(n)) \(n <= 10 ? "أسئلة" : "سؤال") انحفظت في «أخطائي»"
    }

    private func pass(_ r: TestResult, _ size: CGSize) -> some View {
        let next = nextLesson(after: r.lessonKey)
        return VStack(spacing: 10) {
            CountUp(target: r.score, suffix: "٪", duration: 1.8).font(MojFont.display(120, .bold)).foregroundStyle(Moj.ink).reveal()
            Text(correctLine(r) + (lessonName(r).isEmpty ? "" : "، \(lessonName(r))")).mojText(16, .regular, Moj.inkSecondary).reveal(0.4)
            if let b = r.bestScore, r.wasAlreadyPassed {
                Text("أفضل درجة لك \(AR.n(Int(b.rounded())))٪، وتبقى محسوبة").mojText(13.5, .regular, Moj.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Moj.surface)).reveal(0.5)
            } else {
                Text("الدرس انحسب، كمّل على راحتك").mojText(13.5, .regular, Moj.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Moj.surface)).reveal(0.5)
            }
            Spacer(minLength: 0)
            Text(r.wasAlreadyPassed ? "نجحت مرة ثانية" : "نجحت في الدرس").mojDisplay(38, .bold, .white).reveal(0.9)
            if let saved = savedLine(r) {
                Text(saved).mojText(14, .regular, .white)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Color.black.opacity(0.18))).reveal(1.0)
            }
            HStack(spacing: 10) {
                Button("أعد الاختبار") { retake(r.lessonKey) }.buttonStyle(OnWaterStyle(solid: false))
                Button(next != nil ? "الدرس التالي" : "رجوع للمادة") {
                    close()
                    if let next { model.open(lessonKey: next) }
                }
                .buttonStyle(OnWaterStyle(solid: true))
                .keyboardShortcut(.defaultAction)
            }
            .reveal(1.1)
            .padding(.bottom, size.height * 0.09)
        }
        .padding(.top, size.height * 0.07)
    }

    private func review(_ r: TestResult, _ size: CGSize) -> some View {
        let back = r.total - r.correctCount
        let headline: String = {
            let c = r.correctCount
            let a = c == 0 ? "ولا سؤال قرب يطلع" : c == 1 ? "سؤال قرب يطلع" : c == 2 ? "سؤالين قربوا يطلعون" : "\(AR.n(c)) أسئلة قربت تطلع"
            if back == 0 { return a }
            let b = back == 1 ? "وسؤال رجع للبداية" : back == 2 ? "وسؤالين رجعوا للبداية" : "و\(AR.n(back)) أسئلة رجعت للبداية"
            return a + "، " + b
        }()
        return VStack(spacing: 10) {
            (Text(AR.n(r.correctCount)) + Text(" من \(AR.n(r.total))")).font(MojFont.display(110, .bold)).foregroundStyle(Moj.ink).reveal()
            Text("اختبار مراجعة من «أخطائي»").mojText(16, .regular, Moj.inkSecondary).reveal(0.4)
            Spacer(minLength: 0)
            Text(headline).mojDisplay(34, .bold, .white).multilineTextAlignment(.center).reveal(0.9)
            Text("السؤال يطلع من «أخطائي» بعد \(AR.n(model.settings.reviewCorrectToClear)) إجابات صح في مواعيدها")
                .mojText(14, .regular, .white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Color.black.opacity(0.18))).reveal(1.0)
            Button("رجوع لأخطائي") { close(); model.select(tab: .mistakes) }
                .buttonStyle(OnWaterStyle(solid: true))
                .keyboardShortcut(.defaultAction)
                .reveal(1.1)
                .padding(.bottom, size.height * 0.09)
        }
        .padding(.top, size.height * 0.08)
    }

    private func fail(_ r: TestResult) -> some View {
        let pass = model.settings.passAbovePercent
        let need = min(r.total, Int(floor(Double(r.total) * pass / 100)) + 1)
        return HStack(alignment: .center, spacing: 28) {
            VStack(spacing: 10) {
                CountUp(target: r.score, suffix: "٪", duration: 1.8).font(MojFont.display(110, .bold)).foregroundStyle(Moj.ink)
                Text(correctLine(r)).mojText(16, .regular, Moj.inkSecondary)
                Text(r.wasAlreadyPassed ? "الدرس باقي ناجح" : "تحتاج أكثر من \(AR.n(Int(pass)))٪").mojDisplay(26, .bold).padding(.top, 8)
                Text(r.wasAlreadyPassed
                     ? "أفضل درجة لك \(AR.n(Int((r.bestScore ?? 0).rounded())))٪ تبقى محسوبة. راجع الأسئلة هنا متى ما تبي"
                     : "يعني \(AR.n(need)) من \(AR.n(r.total)). راجع الأسئلة هنا، وارجع للدرس أو أعد الاختبار في أي وقت")
                    .mojText(14.5, .regular, Moj.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("ارجع للدرس") { close(); if let k = r.lessonKey { model.open(lessonKey: k) } }
                        .buttonStyle(CardPillStyle(size: 15.5))
                    Button("أعد الاختبار") { retake(r.lessonKey) }
                        .buttonStyle(CTAStyle())
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 10)
            }
            .frame(width: 320)
            .reveal()
            if !r.wrong.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("الأسئلة اللي غلطت فيها (\(AR.n(r.wrong.count)))").mojDisplay(20, .bold)
                        ForEach(r.wrong) { w in
                            WrongCard(item: w, number: nil)
                        }
                    }
                    .padding(20)
                }
                .scrollIndicators(.never)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .mojCard()
                .reveal(0.2)
            }
        }
        .padding(.horizontal, 40).padding(.top, 24).padding(.bottom, 30)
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
    var number: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let number { Text("سؤال \(AR.n(number))").mojText(13, .regular, Moj.muted) }
                Spacer()
                if let p = item.question.page { Text("صفحة \(AR.n(p))").mojText(13, .regular, Moj.muted) }
            }
            Text(item.question.text).mojText(15).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            Text("إجابتك: \(answerText(item.yourAnswer))").mojText(14, .regular, Moj.mistakeText)
            Text("الصح: \(answerText(item.correct))").mojText(14, .regular, Moj.tealText)
            if let e = item.explanation, !e.isEmpty {
                Text(e).mojText(13.5, .regular, Moj.inkSecondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button { model.reportingQuestion = item.key } label: {
                    Text("بلّغ عن السؤال").mojText(13, .regular, Moj.muted).padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.surfaceSoft))
    }

    private func answerText(_ v: AnswerValue?) -> String {
        guard let v else { return "ما جاوبت" }
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return item.question.choices?.first { $0.id == id }?.text ?? id
        }
    }
}

/// الماء في شاشة النتيجة: يطلع من تحت مع موج وفقاعات.
struct ResultWater: View {
    var fraction: CGFloat
    @State private var shown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let h = g.size.height * shown
            ZStack(alignment: .top) {
                WaveLayer(color: Moj.foam, amplitude: 9, baseline: 0.45, period: 12, reversed: true, wavelength: 400)
                    .frame(height: 70).offset(y: -30)
                WaveLayer(color: Moj.teal, amplitude: 9, baseline: 0.45, period: 7, wavelength: 400)
                    .frame(height: 70).offset(y: -20)
                Rectangle().fill(Moj.tealButton).padding(.top, 22)
                Bubbles().frame(height: max(0, h - 20)).offset(y: 20)
            }
            .frame(height: h)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .environment(\.mojAmbient, true)
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            if reduceMotion { shown = fraction } else { withAnimation(Motion.out(1.8)) { shown = fraction } }
        }
    }
}

/// أزرار فوق الماء: أبيض مصمت أو بحد أبيض.
struct OnWaterStyle: ButtonStyle {
    var solid: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(solid ? MojFont.display(19, .semibold) : MojFont.text(16))
            .foregroundStyle(solid ? Color(nsColor: NSColor(hex: 0x0B2E33)) : .white)
            .padding(.horizontal, solid ? 32 : 26).frame(height: solid ? 56 : 54)
            .background(Capsule().fill(solid ? Color.white : Color.clear))
            .overlay(Capsule().strokeBorder(solid ? Color.clear : Color.white.opacity(0.75), lineWidth: 1.5))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.out(0.3), value: configuration.isPressed)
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

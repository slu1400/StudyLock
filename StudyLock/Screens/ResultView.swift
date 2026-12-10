import SwiftUI

struct ResultView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let r = model.result { content(r) }
    }

    private func content(_ r: TestResult) -> some View {
        let tint = r.isReview ? MojTint.brand : SubjectStyle.tint(r.lessonKey.map(LessonKey.subjectId))
        return GeometryReader { geo in
            ZStack(alignment: .bottom) {
                ResultWater(fraction: r.isPractice == true ? 0.22 : (r.isReview || r.passed ? 0.40 : 0.22), tint: tint)
                if r.passed && !r.isReview {
                    Droplets(tint: tint)
                        .frame(height: geo.size.height * 0.6)
                        .offset(y: -geo.size.height * 0.40)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                Group {
                    if r.isPractice == true { practice(r) }
                    else if r.isReview { review(r, geo.size) }
                    else if r.passed { pass(r, geo.size) }
                    else { fail(r) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.mojTint, tint)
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
            CountUp(target: r.score, suffix: "%", duration: 1.8).font(MojFont.display(110, .semibold)).foregroundStyle(Moj.ink).reveal()
            Text(correctLine(r) + (lessonName(r).isEmpty ? "" : "، \(lessonName(r))")).mojText(16, .regular, Moj.inkSecondary).reveal(0.4)
            if let b = r.bestScore, r.wasAlreadyPassed {
                Text("أفضل درجة لك \(AR.n(Int(b.rounded())))%، وتبقى محسوبة").mojText(13.5, .regular, Moj.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Moj.surface)).reveal(0.5)
            } else {
                Text("الدرس انحسب، كمّل على راحتك").mojText(13.5, .regular, Moj.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 5).background(Capsule().fill(Moj.surface)).reveal(0.5)
            }
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(Color.white.opacity(0.22))
                DrawnCheck(color: .white, lineWidth: 5, delay: 1.0).frame(width: 34, height: 34)
            }
            .frame(width: 60, height: 60)
            .reveal(0.8)
            Text(r.wasAlreadyPassed ? "نجحت مرة ثانية" : "نجحت في الدرس").mojDisplay(36, .semibold, .white).reveal(0.9)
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
            (Text(AR.n(r.correctCount)) + Text(" من \(AR.n(r.total))")).font(MojFont.display(96, .semibold)).foregroundStyle(Moj.ink).reveal()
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

    /// نتيجة الاختبار العشوائي: الدرجة والأسئلة الغلط، بدون نجاح أو رسوب.
    private func practice(_ r: TestResult) -> some View {
        HStack(alignment: .center, spacing: 28) {
            VStack(spacing: 10) {
                CountUp(target: r.score, suffix: "%", duration: 1.8).font(MojFont.display(96, .semibold)).foregroundStyle(Moj.ink)
                Text(correctLine(r)).mojText(16, .regular, Moj.inkSecondary)
                Text("اختبار عشوائي").mojDisplay(26, .bold).padding(.top, 8)
                Text(savedLine(r).map { $0 + "، وما يأثر على تقدم الدروس" } ?? "ما غلطت في ولا سؤال")
                    .mojText(14.5, .regular, Moj.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button("رجوع لليوم") { close(); model.select(tab: .today) }
                        .buttonStyle(CardPillStyle(size: 15.5))
                    Button("اختبار عشوائي ثاني") { close(); model.repeatPractice() }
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
                        Text("الأسئلة اللي غلطت فيها (\(AR.n(r.wrong.count)))").mojDisplay(20, .semibold)
                        ForEach(Array(r.wrong.enumerated()), id: \.element.id) { i, w in
                            WrongCard(item: w, number: nil).reveal(Motion.stagger(i, base: 0.3))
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

    private func fail(_ r: TestResult) -> some View {
        let pass = model.settings.passAbovePercent
        let need = min(r.total, Int(floor(Double(r.total) * pass / 100)) + 1)
        return HStack(alignment: .center, spacing: 28) {
            VStack(spacing: 10) {
                CountUp(target: r.score, suffix: "%", duration: 1.8).font(MojFont.display(96, .semibold)).foregroundStyle(Moj.ink)
                Text(correctLine(r)).mojText(16, .regular, Moj.inkSecondary)
                Text(r.wasAlreadyPassed ? "الدرس باقي ناجح" : "تحتاج أكثر من \(AR.n(Int(pass)))%").mojDisplay(26, .bold).padding(.top, 8)
                Text(r.wasAlreadyPassed
                     ? "أفضل درجة لك \(AR.n(Int((r.bestScore ?? 0).rounded())))% تبقى محسوبة. راجع الأسئلة هنا متى ما تبي"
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
                        Text("الأسئلة اللي غلطت فيها (\(AR.n(r.wrong.count)))").mojDisplay(20, .semibold)
                        ForEach(Array(r.wrong.enumerated()), id: \.element.id) { i, w in
                            WrongCard(item: w, number: nil).reveal(Motion.stagger(i, base: 0.3))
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
            Label("إجابتك: \(answerText(item.yourAnswer))", systemImage: "xmark").mojText(14, .regular, Moj.error.text)
            Label("الصح: \(answerText(item.correct))", systemImage: "checkmark").mojText(14, .regular, Moj.success.text)
            if let e = item.explanation, !e.isEmpty {
                Text(e).mojText(13.5, .regular, Moj.inkSecondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                AskChatGPTButton {
                    model.askChatGPT(questionKey: item.key, question: item.question, yours: item.yourAnswer,
                                     correct: item.correct, explanation: item.explanation)
                }
                Spacer()
                FavoriteStar(key: item.key, compact: true)
                Button { model.reportingQuestion = item.key } label: {
                    Label("بلّغ عن السؤال", systemImage: "flag").mojText(13, .regular, Moj.muted).padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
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
    var tint: MojTint = .brand
    @State private var shown: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let h = g.size.height * shown
            ZStack(alignment: .top) {
                WaveLayer(color: tint.foam, amplitude: 9, baseline: 0.45, period: 12, reversed: true, wavelength: 400)
                    .frame(height: 70).offset(y: -30)
                WaveLayer(color: tint.solid, amplitude: 9, baseline: 0.45, period: 7, wavelength: 400)
                    .frame(height: 70).offset(y: -20)
                Rectangle().fill(tint.solid).padding(.top, 22)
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
            if reduceMotion { shown = fraction } else { withAnimation(.spring(response: 1.6, dampingFraction: 0.75)) { shown = fraction } }
        }
    }
}

/// أزرار فوق الماء: أبيض مصمت أو بحد أبيض.
struct OnWaterStyle: ButtonStyle {
    var solid: Bool
    func makeBody(configuration: Configuration) -> some View { OnWaterBody(configuration: configuration, solid: solid) }
    private struct OnWaterBody: View {
        let configuration: Configuration
        let solid: Bool
        @Environment(\.mojTint) private var tint
        var body: some View {
        configuration.label
            .font(solid ? MojFont.display(18, .semibold) : MojFont.text(16))
            .foregroundStyle(solid ? tint.solid : .white)
            .padding(.horizontal, solid ? 32 : 26).frame(height: solid ? 56 : 54)
            .background(Capsule().fill(solid ? Color.white : Color.clear))
            .overlay(Capsule().strokeBorder(solid ? Color.clear : Color.white.opacity(0.75), lineWidth: 1.5))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.spring, value: configuration.isPressed)
        }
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

/// نجمة المفضلة لسؤال أو صفحة.
struct FavoriteStar: View {
    @Environment(AppModel.self) private var model
    let key: String
    var compact = false

    var body: some View {
        let on = model.isFavorite(key)
        Button { model.toggleFavorite(key) } label: {
            Group {
                if compact {
                    Image(systemName: on ? "star.fill" : "star").font(.system(size: 14))
                        .foregroundStyle(on ? Moj.warning.solid : Moj.muted)
                        .frame(width: 32, height: 32)
                } else {
                    Label(on ? "في المفضلة" : "أضف للمفضلة", systemImage: on ? "star.fill" : "star")
                        .mojText(13.5, .regular, on ? Moj.warning.text : Moj.inkSecondary)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(on ? Moj.warning.soft : Moj.surfaceSoft))
                }
            }
            .contentShape(Rectangle())
            .animation(Motion.spring, value: on)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .help(on ? "شيل من المفضلة" : "أضف للمفضلة")
        .accessibilityLabel(on ? "شيل من المفضلة" : "أضف للمفضلة")
    }
}

/// «اسأل ChatGPT عن هذا السؤال»: ينسخ السؤال وإجابتك والصحيحة ويفتح ChatGPT.
struct AskChatGPTButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("اسأل ChatGPT عنه", systemImage: "bubble.left.and.text.bubble.right")
                .mojText(13, .regular, Moj.tealText)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Moj.mint))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale(scale: 0.96))
        .help("ينسخ السؤال وإجابتك والإجابة الصحيحة، ويفتح ChatGPT")
    }
}

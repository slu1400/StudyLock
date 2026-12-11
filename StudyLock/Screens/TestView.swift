import SwiftUI

/// شاشة الاختبار: قائمة الأسئلة على الجنب، والسؤال في الوسط.
/// وضعين: «عادي» (تجاوب وتسلّم آخر شي) و«تصحيح فوري» (صح أو خطأ على طول وينقلك تلقائي).
struct TestView: View {
    @Environment(AppModel.self) private var model
    /// الانتقال التلقائي في التصحيح الفوري.
    @State private var autoTask: Task<Void, Never>?
    @State private var autoFor: String?
    @State private var autoFill = false
    @State private var autoDelay: Double = 2

    var body: some View {
        if let t = model.test {
            content(t)
                .onDisappear { cancelAuto() }
        }
    }

    private func content(_ t: TestSession) -> some View {
        let q = t.current
        let n = t.paper.questions.count
        let lessonRef = t.paper.lessonKey.flatMap { model.catalog?.lesson(key: $0) }
        let tint = t.paper.isReview ? MojTint.brand : SubjectStyle.tint(lessonRef?.subject.id)
        let flagged = t.flagged.contains(q.key)
        let check = t.checked[q.key]
        return HStack(spacing: 0) {
            QuestionSidebar(session: t, onSelect: { i in go(to: i) })
                .frame(width: 320)

            VStack(spacing: 14) {
                // فوق: البريك ووضع الاختبار
                HStack(spacing: 12) {
                    TestTimerChip()
                    Spacer()
                    Segmented(options: [(false, "عادي"), (true, "تصحيح فوري")], selection: Binding(
                        get: { t.instant },
                        set: { v in
                            UserDefaults.standard.set(v, forKey: TestSession.instantKey)
                            update { $0.instant = v }
                            if !v { cancelAuto() }
                        }
                    ))
                    .help("التصحيح الفوري: تضغط الإجابة ويطلع لك صح أو خطأ، وينقلك للسؤال اللي بعده")
                }

                // السؤال (داخل ZStack عشان السؤال القديم والجديد يتلاشون فوق بعض بدل ما ينرصّون ويقفز التصميم)
                ZStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("سؤال \(AR.n(t.index + 1)) من \(AR.n(n))، " + (q.question.type == .truefalse ? "صح أو خطأ" : "اختر الإجابة الصحيحة"))
                            .mojText(13.5, .regular, Moj.muted)
                            .contentTransition(.numericText())
                        Spacer()
                        FavoriteStar(key: q.key)
                        if check == nil {
                            Button {
                                update { s in if s.flagged.contains(q.key) { s.flagged.remove(q.key) } else { s.flagged.insert(q.key) } }
                            } label: {
                                Label(flagged ? "معلّم" : "علّمه للرجوع له", systemImage: flagged ? "flag.fill" : "flag")
                                    .mojText(13.5, .regular, flagged ? Moj.warning.text : Moj.inkSecondary)
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(Capsule().fill(flagged ? Moj.warning.soft : Moj.surfaceSoft))
                                    .contentShape(Capsule())
                                    .animation(Motion.spring, value: flagged)
                            }
                            .buttonStyle(PressScale(scale: 0.96))
                        }
                    }
                    Text(q.question.text).font(MojFont.text(19, .medium)).foregroundStyle(Moj.ink)
                        .lineSpacing(9)
                        .fixedSize(horizontal: false, vertical: true)
                    if let img = model.content?.image(q.question.image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(.horizontal, 32).padding(.vertical, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
                .mojCard(radius: 24)
                .id(q.key)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
                }

                ChoicesGrid(question: q, selected: t.answers[q.key], checked: check) { v in pick(q.key, v) }
                    .id("c-" + q.key)

                if let check {
                    FeedbackCard(check: check, question: q.question,
                                 autoText: autoText(t), autoActive: autoFor == q.key, autoFill: autoFill, autoDelay: autoDelay,
                                 onPause: { cancelAuto() },
                                 onNext: { advance() })
                        .id("f-" + q.key)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }

                // تحت
                HStack(spacing: 12) {
                    Text("1 إلى 4 للخيارات، الأسهم للتنقل، Enter للتالي").mojText(12.5, .regular, Moj.faint)
                    Spacer()
                    Button("السابق") { move(-1) }.buttonStyle(CardPillStyle()).disabled(t.index == 0)
                    Button("التالي") { move(1) }.buttonStyle(CardPillStyle()).disabled(t.index >= n - 1)
                        .keyboardShortcut(.return, modifiers: [])
                }
                .padding(.top, 2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: 820)
            .padding(.horizontal, 36).padding(.top, 24).padding(.bottom, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(Motion.out(0.45), value: t.index)
        .animation(Motion.out(0.35), value: t.checked.count)
        .environment(\.mojTint, tint)
        .reveal()
        .background(KeyCatcher { key in handleKey(key) })
        .overlay {
            if t.confirmSubmit {
                let flaggedCount = t.flagged.count
                let answered = t.answeredCount
                ConfirmCard(title: "تسلّم الاختبار؟", message: "جاوبت \(AR.n(answered)) من \(AR.n(n))" + (flaggedCount > 0 ? "، وفيه أسئلة معلّمة." : "."),
                            confirm: "سلّم", cancel: "رجوع", confirmKind: .tint,
                            onConfirm: { cancelAuto(); model.submitTest() }, onCancel: { update { $0.confirmSubmit = false } })
            } else if t.confirmExit {
                ConfirmCard(title: "تطلع من الاختبار؟", message: "المحاولة ما تنحسب، وإجاباتك تنمسح. تقدر ترجع وتبدأ من جديد في أي وقت.",
                            confirm: "اطلع", cancel: "كمّل الاختبار", confirmKind: .primary,
                            onConfirm: { cancelAuto(); model.abandonTest() }, onCancel: { update { $0.confirmExit = false } })
            }
        }
    }

    private func autoText(_ t: TestSession) -> String {
        if t.allAnswered { return "خلصت الأسئلة، سلّم وشوف نتيجتك" }
        guard let next = t.nextUnanswered else { return "" }
        return "ينقلك للسؤال \(AR.n(next + 1))"
    }

    private func update(_ f: (inout TestSession) -> Void) {
        guard var t = model.test else { return }
        f(&t)
        model.test = t
    }

    private func move(_ d: Int) {
        cancelAuto()
        update { t in t.index = max(0, min(t.paper.questions.count - 1, t.index + d)) }
        model.userActivity()
    }

    private func go(to i: Int) {
        cancelAuto()
        update { $0.index = i }
        model.userActivity()
    }

    /// اختيار إجابة. بالتصحيح الفوري: الإجابة تنقفل وينكشف الصح، ثم ينقلك تلقائي.
    private func pick(_ key: String, _ v: AnswerValue) {
        guard let t = model.test else { return }
        if t.instant {
            guard t.checked[key] == nil else { return }
            guard let c = model.checkAnswer(key, v) else { return }
            scheduleAuto(for: key, delay: c.isCorrect ? 1.4 : 3.2)
        } else {
            update { $0.answers[key] = v }
            model.userActivity()
        }
    }

    private func scheduleAuto(for key: String, delay: Double) {
        cancelAuto()
        guard let t = model.test, !t.allAnswered else { return }
        autoFor = key
        autoDelay = delay
        autoFill = false
        DispatchQueue.main.async { withAnimation(.linear(duration: delay)) { autoFill = true } }
        autoTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, model.test?.current.key == key else { return }
            advance()
        }
    }

    private func cancelAuto() {
        autoTask?.cancel()
        autoTask = nil
        autoFor = nil
        autoFill = false
    }

    /// للسؤال الفاضي اللي بعده، أو التسليم إذا خلصت.
    private func advance() {
        cancelAuto()
        guard let t = model.test else { return }
        if t.allAnswered { update { $0.confirmSubmit = true }; return }
        if let next = t.nextUnanswered { update { $0.index = next } }
        model.userActivity()
    }

    /// 1 إلى 4 للخيارات، والأسهم للتنقل، وEnter للتالي.
    private func handleKey(_ key: KeyCatcher.Key) {
        guard let t = model.test, !t.confirmExit, !t.confirmSubmit else { return }
        switch key {
        case .digit(let n):
            let q = t.current
            if q.question.type == .truefalse {
                if n == 1 { pick(q.key, .bool(true)) } else if n == 2 { pick(q.key, .bool(false)) }
            } else if let ch = q.question.choices, n >= 1, n <= ch.count {
                pick(q.key, .choice(ch[n - 1].id))
            }
        case .next: move(1)
        case .prev: move(-1)
        }
    }
}

/// قائمة الأسئلة على الجنب: كل سؤال سطر برقمه وبداية نصه وحالته. التسليم تحتها.
struct QuestionSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let session: TestSession
    let onSelect: (Int) -> Void

    var body: some View {
        let t = session
        let n = t.paper.questions.count
        let lessonRef = t.paper.lessonKey.flatMap { model.catalog?.lesson(key: $0) }
        let title: String = t.paper.isPractice == true ? "اختبار عشوائي" : t.paper.isReview ? "اختبار مراجعة من «أخطائي»"
            : "اختبار " + (lessonRef.map { "\($0.lesson.title)، \($0.subject.name)" } ?? "")
        let answered = t.answeredCount
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    if let ref = lessonRef { SubjectIcon(subjectId: ref.subject.id, size: 34) }
                    Text(title).mojText(13.5, .regular, tint.text).lineLimit(2)
                }
                Group {
                    if t.checked.isEmpty {
                        Text("جاوبت \(AR.n(answered)) من \(AR.n(n))")
                    } else {
                        Text("\(AR.n(t.rightCount)) صح، \(AR.n(t.wrongCount)) خطأ")
                    }
                }
                .mojDisplay(21, .semibold)
                .contentTransition(.numericText())
                .padding(.top, 8)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Moj.track)
                        Capsule().fill(tint.solid).frame(width: max(6, g.size.width * Double(answered) / Double(max(1, n))))
                    }
                }
                .frame(height: 6)
                .padding(.top, 8)
                .animation(Motion.slowSpring, value: answered)
                if !t.paper.isReview {
                    Text("النجاح فوق \(AR.n(Int(model.settings.passAbovePercent)))%").mojText(12.5, .regular, Moj.muted).padding(.top, 4)
                }
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(t.paper.questions.indices, id: \.self) { i in
                            row(i).id(i)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                }
                .scrollIndicators(.never)
                .onChange(of: t.index) { _, i in withAnimation(Motion.out(0.4)) { proxy.scrollTo(i, anchor: .center) } }
            }

            VStack(spacing: 8) {
                Button(t.allAnswered ? "سلّم الاختبار" : "سلّم الاختبار (باقي \(AR.n(n - answered)))") {
                    if var s = model.test { s.confirmSubmit = true; model.test = s }
                }
                .buttonStyle(SubmitStyle())
                .disabled(!t.allAnswered)
                Button {
                    if var s = model.test { s.confirmExit = true; model.test = s }
                } label: {
                    Label("رجوع للدرس", systemImage: "chevron.forward").mojText(14.5, .regular, Moj.muted)
                        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.96))
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 18)
            .overlay(alignment: .top) { Rectangle().fill(Moj.line).frame(height: 1) }
        }
        .frame(maxHeight: .infinity)
        .background(Moj.surface)
        .overlay(alignment: .trailing) { Rectangle().fill(Moj.line).frame(width: 1) }
    }

    private func row(_ i: Int) -> some View {
        let t = session
        let pq = t.paper.questions[i]
        let answered = t.answers[pq.key] != nil
        let flagged = t.flagged.contains(pq.key)
        let now = i == t.index
        let check = t.checked[pq.key]
        let state: MojTint? = check.map { $0.isCorrect ? Moj.success : Moj.error }
        return Button { onSelect(i) } label: {
            HStack(spacing: 12) {
                Text(AR.n(i + 1)).font(MojFont.text(13.5, .medium))
                    .foregroundStyle(now ? Color.white : state?.text ?? (answered ? tint.text : Moj.inkSecondary))
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(now ? (state?.solid ?? tint.solid) : state?.soft ?? (answered ? tint.soft : Color.clear)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(answered || now ? Color.clear : Moj.line, lineWidth: 1))
                Text(pq.question.text.replacingOccurrences(of: "\n", with: " "))
                    .mojText(13.5, now ? .medium : .regular, now ? Moj.ink : Moj.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let check {
                    Image(systemName: check.isCorrect ? "checkmark" : "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(check.isCorrect ? Moj.success.text : Moj.error.text)
                } else if flagged {
                    Image(systemName: "flag.fill").font(.system(size: 11)).foregroundStyle(Moj.warning.solid)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(now ? tint.soft : Color.clear))
            .contentShape(Rectangle())
            .animation(Motion.spring, value: now)
            .animation(Motion.spring, value: answered)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .accessibilityLabel("سؤال \(AR.n(i + 1))\(answered ? "، مجاوب" : "، فاضي")\(flagged ? "، معلّم" : "")")
    }
}

/// بطاقة التصحيح الفوري تحت الخيارات: صح أو خطأ، والشرح، وشريط الانتقال التلقائي.
private struct FeedbackCard: View {
    let check: CheckedAnswer
    let question: Question
    let autoText: String
    let autoActive: Bool
    let autoFill: Bool
    let autoDelay: Double
    let onPause: () -> Void
    let onNext: () -> Void

    var body: some View {
        let ok = check.isCorrect
        let tint = ok ? Moj.success : Moj.error
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(tint.solid)
                Image(systemName: ok ? "checkmark" : "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 6) {
                Text(ok ? "صح" : "خطأ، الصح «\(answerText(check.correct))»").mojDisplay(18, .semibold, tint.text)
                if let e = check.explanation, !e.isEmpty, !ok {
                    ScrollView {
                        Text(e).mojText(14, .regular, Moj.inkSecondary).lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                    .scrollIndicators(.never)
                }
                if !ok { Text("بينحفظ في «أخطائي» عشان يرجع لك").mojText(12.5, .regular, Moj.muted) }
                HStack(spacing: 12) {
                    Text(autoText).mojText(13, .regular, Moj.muted)
                    if autoActive {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(tint.solid.opacity(0.15))
                                Capsule().fill(tint.solid).frame(width: autoFill ? g.size.width : 0)
                            }
                        }
                        .frame(height: 5)
                        Button { onPause() } label: { Label("وقّف", systemImage: "pause.fill").mojText(13, .medium, Moj.ink) }
                            .buttonStyle(PressScale(scale: 0.95))
                    } else {
                        Spacer()
                    }
                    Button { onNext() } label: { Label("التالي", systemImage: "chevron.backward").mojText(13, .medium, Moj.ink) }
                        .buttonStyle(PressScale(scale: 0.95))
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(tint.soft))
    }

    private func answerText(_ v: AnswerValue) -> String {
        switch v {
        case .bool(let b): return b ? "صح" : "خطأ"
        case .choice(let id): return question.choices?.first { $0.id == id }?.text ?? id
        }
    }
}

/// صف يلتف لسطر ثاني لما ما يكفي.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > bounds.width { y += rowH + spacing; x = 0; rowH = 0 }
            v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// كبسولة البريك الصغيرة وقت الاختبار.
struct TestTimerChip: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let core = model.core
        let remaining = core?.breakRemaining ?? 0
        let due = model.state.breakDue || remaining <= 0
        Label(due ? "البريك يبدأ بعد التسليم" : "البريك بعد \(AR.clock(remaining))", systemImage: "cup.and.saucer")
            .mojText(13, .regular, Moj.muted)
            .monospacedDigit()
            .padding(.horizontal, 14).padding(.vertical, 6)
            .mojCard(radius: 999)
    }
}

/// زر أبيض بشكل كبسولة (السابق، التالي، ارجع للدرس).
struct CardPillStyle: ButtonStyle {
    var size: CGFloat = 15
    func makeBody(configuration: Configuration) -> some View { PillBody(configuration: configuration, size: size) }
    private struct PillBody: View {
        let configuration: Configuration
        let size: CGFloat
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(MojFont.text(size))
                .foregroundStyle(Moj.ink)
                .padding(.horizontal, 20).frame(height: 46)
                .mojCard(radius: 999)
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
        }
    }
}

/// «سلّم الاختبار»: بلون المادة، ورمادي إذا ما جاوب الكل. بدون ظل.
struct SubmitStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CTAStyle().makeBody(configuration: configuration) }
}

/// الخيارات: عمودين للقصيرة، وعمود للطويلة، وزرين لصح وخطأ.
struct ChoicesGrid: View {
    @Environment(AppModel.self) private var model
    let question: PaperQuestion
    let selected: AnswerValue?
    var checked: CheckedAnswer? = nil
    let onPick: (AnswerValue) -> Void

    var body: some View {
        if question.question.type == .truefalse {
            HStack(spacing: 12) {
                option(label: "صح", number: 1, value: .bool(true))
                option(label: "خطأ", number: 2, value: .bool(false))
            }
        } else {
            let choices = question.question.choices ?? []
            let long = choices.contains { $0.text.count > 40 || $0.image != nil }
            LazyVGrid(columns: long ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(choices.indices, id: \.self) { i in
                    option(label: choices[i].text, number: i + 1, value: .choice(choices[i].id), image: choices[i].image)
                }
            }
        }
    }

    private func option(label: String, number: Int, value: AnswerValue, image: String? = nil) -> some View {
        let mark: ChoiceMark = checked.map { c in
            value == c.correct ? .right : value == c.given ? .wrong : .dim
        } ?? .none
        return ChoiceOption(label: label, number: number, value: value, image: image, on: checked == nil && selected == value, mark: mark) { onPick(value) }
    }
}

/// حالة الخيار بعد التصحيح الفوري.
enum ChoiceMark { case none, right, wrong, dim }

/// خيار في الاختبار: بطاقة بحد رفيع. عند التحديد تتمدد تعبئة بلون المادة من وسط البطاقة، ثم ✓ بنابض.
private struct ChoiceOption: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let label: String
    let number: Int
    let value: AnswerValue
    let image: String?
    let on: Bool
    var mark: ChoiceMark = .none
    let action: () -> Void
    @State private var hover = false

    private var markTint: MojTint? { mark == .right ? Moj.success : mark == .wrong ? Moj.error : nil }

    var body: some View {
        let letters = ["أ", "ب", "ج", "د", "هـ", "و"]
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if mark == .right || mark == .wrong {
                        Image(systemName: mark == .right ? "checkmark" : "xmark").font(.system(size: 15, weight: .bold))
                    } else if case .bool(let b) = value {
                        Image(systemName: b ? "checkmark" : "xmark").font(.system(size: 15, weight: .semibold))
                    } else {
                        Text(number <= letters.count ? letters[number - 1] : AR.n(number)).font(MojFont.text(16, .semibold))
                    }
                }
                .foregroundStyle(on || markTint != nil ? Color.white : tint.text)
                .frame(width: 36, height: 36)
                .background(Circle().fill(markTint?.solid ?? (on ? Color.white.opacity(0.22) : tint.soft)))
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).mojText(16.5, markTint == nil ? .regular : .medium, on ? .white : markTint?.text ?? Moj.ink).multilineTextAlignment(.leading)
                    if let img = model.content?.image(image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                Spacer(minLength: 0)
                if mark == .right || mark == .wrong {
                    Text(mark == .right ? "الصح" : "إجابتك").mojText(13, .medium, markTint?.text ?? Moj.muted)
                }
                if on {
                    ZStack {
                        Circle().fill(Color.white)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(tint.solid)
                    }
                    .frame(width: 24, height: 24)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(minHeight: 72)
            .background {
                ZStack {
                    shape.fill(markTint?.soft ?? Moj.surface)
                    GeometryReader { g in
                        let d = max(g.size.width, g.size.height) * 2.3
                        Circle().fill(tint.solid)
                            .frame(width: d, height: d)
                            .scaleEffect(on ? 1 : 0.001)
                            .opacity(on ? 1 : 0)
                            .position(x: g.size.width / 2, y: g.size.height / 2)
                    }
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(markTint?.solid ?? (on ? Color.clear : (hover && mark == .none ? tint.solid.opacity(0.55) : Moj.line)), lineWidth: markTint == nil ? 1 : 2))
            .contentShape(shape)
            .opacity(mark == .dim ? 0.5 : 1)
            .offset(y: hover && !on && mark == .none ? -2 : 0)
            .animation(.easeOut(duration: 0.25), value: mark)
            .animation(.easeOut(duration: 0.32), value: on)
            .animation(.easeOut(duration: 0.18), value: hover)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
        .disabled(mark != .none)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ConfirmCard: View {
    var title: String
    var message: String
    var confirm: String
    var cancel: String
    var confirmKind: MojButtonStyle.Kind = .primary
    var onConfirm: () -> Void
    var onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: onCancel)
            VStack(spacing: 16) {
                Text(title).mojDisplay(30, .bold)
                Text(message).mojText(16, .regular, Moj.inkSecondary).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button(confirm, action: onConfirm).buttonStyle(.moj(confirmKind, expand: true)).keyboardShortcut(.defaultAction)
                    Button(cancel, action: onCancel).buttonStyle(.moj(.outline, expand: true)).keyboardShortcut(.cancelAction)
                }
            }
            .padding(32)
            .frame(width: 440)
            .mojCard()
            .transition(.scale(scale: 0.95).combined(with: .opacity))
            .reveal()
        }
    }
}

/// يلتقط الأرقام والأسهم بدون ما ياخذ التركيز من خانات النص.
struct KeyCatcher: NSViewRepresentable {
    enum Key { case digit(Int), next, prev }
    var onKey: (Key) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
            if NSApp.keyWindow?.firstResponder is NSTextView { return e }
            if let c = e.charactersIgnoringModifiers, let d = Int(c), (1...5).contains(d) { context.coordinator.onKey(.digit(d)); return nil }
            if let c = e.charactersIgnoringModifiers, let d = Int(AR.latinDigits(c)), (1...5).contains(d) { context.coordinator.onKey(.digit(d)); return nil }
            switch e.keyCode {
            case 123: context.coordinator.onKey(.next); return nil  // يسار = التالي (عربي)
            case 124: context.coordinator.onKey(.prev); return nil  // يمين = السابق
            default: return e
            }
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) { context.coordinator.onKey = onKey }
    func makeCoordinator() -> Coordinator { Coordinator(onKey: onKey) }
    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let m = coordinator.monitor { NSEvent.removeMonitor(m) }
    }

    final class Coordinator {
        var onKey: (Key) -> Void
        var monitor: Any?
        init(onKey: @escaping (Key) -> Void) { self.onKey = onKey }
    }
}

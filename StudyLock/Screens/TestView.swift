import SwiftUI

/// شاشة الاختبار: تركيز، والتبويبات مخفية.
struct TestView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let t = model.test {
            content(t)
        }
    }

    private func content(_ t: TestSession) -> some View {
        let q = t.current
        let n = t.paper.questions.count
        let answered = t.paper.questions.filter { t.answers[$0.key] != nil }.count
        let lessonRef = t.paper.lessonKey.flatMap { model.catalog?.lesson(key: $0) }
        let title: String = t.paper.isPractice == true ? "اختبار عشوائي" : t.paper.isReview ? "اختبار مراجعة من «أخطائي»"
            : "اختبار " + (lessonRef.map { "\($0.lesson.title)، \($0.subject.name)" } ?? "")
        let flagged = t.flagged.contains(q.key)
        let tint = t.paper.isReview ? MojTint.brand : SubjectStyle.tint(lessonRef?.subject.id)
        return VStack(spacing: 14) {
            // فوق
            HStack(alignment: .center, spacing: 14) {
                if let ref = lessonRef { SubjectIcon(subjectId: ref.subject.id, size: 40) }
                else { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 18)).foregroundStyle(tint.text).frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.soft)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).mojText(13.5, .regular, tint.text).lineLimit(1)
                    Text("سؤال \(AR.n(t.index + 1)) من \(AR.n(n))").mojDisplay(22, .semibold)
                        .contentTransition(.numericText())
                        .animation(Motion.spring, value: t.index)
                }
                Spacer()
                HStack(spacing: 10) {
                    Text("جاوبت \(AR.n(answered)) من \(AR.n(n))" + (t.paper.isReview ? "" : "، النجاح فوق \(AR.n(Int(model.settings.passAbovePercent)))%"))
                        .mojText(13, .regular, Moj.muted)
                    TestTimerChip()
                }
                .fixedSize()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Moj.track)
                    Capsule().fill(tint.solid).frame(width: max(6, g.size.width * Double(answered) / Double(max(1, n))))
                }
            }
            .frame(height: 6)
            .animation(Motion.slowSpring, value: answered)
            QuestionMap(session: t)

            // السؤال
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(q.question.type == .truefalse ? "صح أو خطأ" : "اختر الإجابة الصحيحة").mojText(13.5, .regular, Moj.muted)
                    Spacer()
                    FavoriteStar(key: q.key)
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
                Text(q.question.text).font(MojFont.text(19, .medium)).foregroundStyle(Moj.ink)
                    .lineSpacing(9)
                    .fixedSize(horizontal: false, vertical: true)
                if let img = model.content?.image(q.question.image) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mojCard(radius: 24)
            .id(q.key)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))

            ChoicesGrid(question: q, selected: t.answers[q.key]) { v in
                update { $0.answers[q.key] = v }
                model.userActivity()
            }
            .id("c-" + q.key)

            // تحت
            HStack(spacing: 12) {
                Button { update { $0.confirmExit = true } } label: {
                    Label("رجوع للدرس", systemImage: "chevron.forward").mojText(15, .regular, Moj.muted).padding(.horizontal, 16).padding(.vertical, 12).contentShape(Capsule())
                }
                .buttonStyle(PressScale(scale: 0.96))
                Spacer()
                Button("السابق") { move(-1) }.buttonStyle(CardPillStyle()).disabled(t.index == 0)
                Button("التالي") { move(1) }.buttonStyle(CardPillStyle()).disabled(t.index >= n - 1)
                    .keyboardShortcut(.return, modifiers: [])
                Button("سلّم الاختبار") { update { $0.confirmSubmit = true } }
                    .buttonStyle(SubmitStyle())
                    .disabled(!t.allAnswered)
            }
            .padding(.top, 2)
            Text("اختصارات: 1 إلى 4 للخيارات، الأسهم للتنقل، Enter للتالي").mojText(13, .regular, Moj.muted)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 820)
        .padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.out(0.45), value: t.index)
        .environment(\.mojTint, tint)
        .reveal()
        .background(KeyCatcher { key in handleKey(key) })
        .overlay {
            if t.confirmSubmit {
                let flaggedCount = t.flagged.count
                ConfirmCard(title: "تسلّم الاختبار؟", message: "جاوبت \(AR.n(answered)) من \(AR.n(n))" + (flaggedCount > 0 ? "، وفيه أسئلة معلّمة." : "."),
                            confirm: "سلّم", cancel: "رجوع", confirmKind: .tint,
                            onConfirm: { model.submitTest() }, onCancel: { update { $0.confirmSubmit = false } })
            } else if t.confirmExit {
                ConfirmCard(title: "تطلع من الاختبار؟", message: "المحاولة ما تنحسب، وإجاباتك تنمسح. تقدر ترجع وتبدأ من جديد في أي وقت.",
                            confirm: "اطلع", cancel: "كمّل الاختبار", confirmKind: .primary,
                            onConfirm: { model.abandonTest() }, onCancel: { update { $0.confirmExit = false } })
            }
        }
    }

    private func update(_ f: (inout TestSession) -> Void) {
        guard var t = model.test else { return }
        f(&t)
        model.test = t
    }

    private func move(_ d: Int) {
        update { t in t.index = max(0, min(t.paper.questions.count - 1, t.index + d)) }
        model.userActivity()
    }

    /// 1 إلى 4 للخيارات، والأسهم للتنقل، وEnter للتالي.
    private func handleKey(_ key: KeyCatcher.Key) {
        guard let t = model.test, !t.confirmExit, !t.confirmSubmit else { return }
        switch key {
        case .digit(let n):
            let q = t.current
            if q.question.type == .truefalse {
                if n == 1 { update { $0.answers[q.key] = .bool(true) } } else if n == 2 { update { $0.answers[q.key] = .bool(false) } }
            } else if let ch = q.question.choices, n >= 1, n <= ch.count {
                update { $0.answers[q.key] = .choice(ch[n - 1].id) }
            }
        case .next: move(1)
        case .prev: move(-1)
        }
    }
}

struct QuestionMap: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let session: TestSession

    var body: some View {
        FlowRow(spacing: 5) {
            ForEach(session.paper.questions.indices, id: \.self) { i in
                let key = session.paper.questions[i].key
                let answered = session.answers[key] != nil
                let flagged = session.flagged.contains(key)
                let now = i == session.index
                Button {
                    if var t = model.test { t.index = i; model.test = t }
                } label: {
                    Text(AR.n(i + 1)).font(MojFont.text(13.5, .medium))
                        .foregroundStyle(answered ? Color.white : Moj.inkSecondary)
                        .frame(width: 38, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(answered ? tint.solid : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(answered ? Color.clear : Moj.outline, lineWidth: 1))
                        .animation(Motion.spring, value: answered)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(now ? Moj.ink : Color.clear, lineWidth: 2.5).padding(-4))
                        .overlay(alignment: .topTrailing) {
                            if flagged {
                                Circle().fill(Moj.warning.solid).frame(width: 10, height: 10)
                                    .overlay(Circle().strokeBorder(Moj.background, lineWidth: 2))
                                    .offset(x: 3, y: -3)
                            }
                        }
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .accessibilityLabel("سؤال \(AR.n(i + 1))\(answered ? "، مجاوب" : "، فاضي")\(flagged ? "، معلّم" : "")")
            }
        }
        .padding(-4)
        .frame(maxWidth: .infinity, alignment: .leading)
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
        ChoiceOption(label: label, number: number, value: value, image: image, on: selected == value) { onPick(value) }
    }
}

/// خيار في الاختبار: بطاقة بحد رفيع. عند التحديد تتمدد تعبئة بلون المادة من وسط البطاقة، ثم ✓ بنابض.
private struct ChoiceOption: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let label: String
    let number: Int
    let value: AnswerValue
    let image: String?
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let letters = ["أ", "ب", "ج", "د", "هـ", "و"]
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if case .bool(let b) = value {
                        Image(systemName: b ? "checkmark" : "xmark").font(.system(size: 15, weight: .semibold))
                    } else {
                        Text(number <= letters.count ? letters[number - 1] : AR.n(number)).font(MojFont.text(16, .semibold))
                    }
                }
                .foregroundStyle(on ? Color.white : tint.text)
                .frame(width: 36, height: 36)
                .background(Circle().fill(on ? Color.white.opacity(0.22) : tint.soft))
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).mojText(16.5, .regular, on ? .white : Moj.ink).multilineTextAlignment(.leading)
                    if let img = model.content?.image(image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                Spacer(minLength: 0)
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
                    shape.fill(Moj.surface)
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
            .overlay(shape.strokeBorder(on ? Color.clear : (hover ? tint.solid.opacity(0.55) : Moj.line), lineWidth: 1))
            .contentShape(shape)
            .offset(y: hover && !on ? -2 : 0)
            .animation(.easeOut(duration: 0.32), value: on)
            .animation(.easeOut(duration: 0.18), value: hover)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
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

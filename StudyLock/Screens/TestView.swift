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
        let title: String = t.paper.isReview ? "اختبار مراجعة" : (t.paper.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.lesson.title } ?? "")
        return VStack(spacing: 18) {
            // فوق
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).mojDisplay(28, .bold)
                    Text("سؤال \(AR.n(t.index + 1)) من \(AR.n(t.paper.questions.count))").mojText(15, .regular, Moj.muted)
                }
                Spacer()
                QuestionMap(session: t)
                BreakCapsule()
            }
            .reveal()

            // السؤال
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        Text(q.question.text).mojText(22, .medium).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button {
                            update { s in if s.flagged.contains(q.key) { s.flagged.remove(q.key) } else { s.flagged.insert(q.key) } }
                        } label: {
                            Label(t.flagged.contains(q.key) ? "معلّم" : "علّمه", systemImage: t.flagged.contains(q.key) ? "flag.fill" : "flag")
                        }
                        .buttonStyle(.moj(t.flagged.contains(q.key) ? .sand : .outline, size: 14, height: 40))
                    }
                    if let img = model.content?.image(q.question.image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    }
                    ChoicesGrid(question: q, selected: t.answers[q.key]) { v in
                        update { $0.answers[q.key] = v }
                        model.userActivity()
                    }
                }
                .padding(30)
            }
            .frame(maxWidth: 1000, maxHeight: .infinity)
            .mojCard()
            .id(q.key)
            .transition(.opacity)

            // تحت
            HStack(spacing: 12) {
                Button("رجوع للدرس") { update { $0.confirmExit = true } }.buttonStyle(.moj(.ghost))
                Spacer()
                Button("السابق") { move(-1) }.buttonStyle(.mojOutline).disabled(t.index == 0)
                Button("التالي") { move(1) }.buttonStyle(.mojPrimary).disabled(t.index >= t.paper.questions.count - 1)
                    .keyboardShortcut(.return, modifiers: [])
                Button("سلّم") { update { $0.confirmSubmit = true } }.buttonStyle(.moj(.teal, height: 52))
                    .disabled(!t.allAnswered)
            }
            .frame(maxWidth: 1000)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Moj.background)
        .background(KeyCatcher { key in handleKey(key) })
        .overlay {
            if t.confirmSubmit {
                ConfirmCard(title: "تسلّم الاختبار؟", message: t.flagged.isEmpty ? "جاوبت كل الأسئلة." : "عندك \(AR.n(t.flagged.count)) معلّمة. تقدر ترجع لها قبل التسليم.",
                            confirm: "سلّم", cancel: "رجوع", confirmKind: .teal,
                            onConfirm: { model.submitTest() }, onCancel: { update { $0.confirmSubmit = false } })
            } else if t.confirmExit {
                ConfirmCard(title: "تطلع من الاختبار؟", message: "المحاولة ما تنحسب. تقدر ترجع وتبدأ من جديد في أي وقت.",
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

    /// ١ إلى ٤ للخيارات، والأسهم للتنقل، وEnter للتالي.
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
    let session: TestSession

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(session.paper.questions.indices, id: \.self) { i in
                    let key = session.paper.questions[i].key
                    let answered = session.answers[key] != nil
                    let flagged = session.flagged.contains(key)
                    Button {
                        if var t = model.test { t.index = i; model.test = t }
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Text(AR.n(i + 1)).font(MojFont.text(13, .semibold))
                                .foregroundStyle(i == session.index ? Moj.onPrimary : (answered ? Moj.tealDeep : Moj.inkSecondary))
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 10).fill(i == session.index ? Moj.primary : (answered ? Moj.mint : Moj.surface)))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(answered || i == session.index ? Color.clear : Moj.outline, lineWidth: 1.2))
                            if flagged { Circle().fill(Moj.amber).frame(width: 9, height: 9).offset(x: 3, y: -3) }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("سؤال \(AR.n(i + 1))\(answered ? "، مجاوب" : "، فاضي")\(flagged ? "، معلّم" : "")")
                }
            }
        }
        .frame(maxWidth: 520)
    }
}

/// الخيارات: عمودين للقصيرة، وعمود للطويلة، وزرين لصح وخطأ.
struct ChoicesGrid: View {
    @Environment(AppModel.self) private var model
    let question: PaperQuestion
    let selected: AnswerValue?
    let onPick: (AnswerValue) -> Void

    var body: some View {
        if question.question.type == .truefalse {
            HStack(spacing: 14) {
                option(label: "صح", number: 1, value: .bool(true))
                option(label: "خطأ", number: 2, value: .bool(false))
            }
        } else {
            let choices = question.question.choices ?? []
            let long = choices.contains { $0.text.count > 40 || $0.image != nil }
            LazyVGrid(columns: long ? [GridItem(.flexible())] : [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                ForEach(choices.indices, id: \.self) { i in
                    option(label: choices[i].text, number: i + 1, value: .choice(choices[i].id), image: choices[i].image)
                }
            }
        }
    }

    private func option(label: String, number: Int, value: AnswerValue, image: String? = nil) -> some View {
        let on = selected == value
        return Button { onPick(value) } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(on ? Moj.tealButton : Moj.surfaceSoft)
                    if on {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).transition(.scale)
                    } else {
                        Text(AR.n(number)).font(MojFont.text(14, .semibold)).foregroundStyle(Moj.inkSecondary)
                    }
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).mojText(17, on ? .semibold : .regular).multilineTextAlignment(.leading)
                    if let img = model.content?.image(image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 140)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(minHeight: 72)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(on ? Moj.mint : Moj.surface))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(on ? Moj.tealButton : Moj.line, lineWidth: on ? 2 : 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 24))
            .animation(Motion.out(0.6), value: on)
        }
        .buttonStyle(.plain)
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

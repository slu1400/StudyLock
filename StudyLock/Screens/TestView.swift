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
        let title: String = t.paper.isReview ? "اختبار مراجعة من «أخطائي»"
            : "اختبار " + (lessonRef.map { "\($0.lesson.title)، \($0.subject.name)" } ?? "")
        let flagged = t.flagged.contains(q.key)
        return VStack(spacing: 14) {
            // فوق
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).mojText(13.5, .regular, Moj.tealText).lineLimit(1)
                    Text("سؤال \(AR.n(t.index + 1)) من \(AR.n(n))").mojDisplay(22, .bold)
                }
                Spacer()
                HStack(spacing: 10) {
                    Text("جاوبت \(AR.n(answered)) من \(AR.n(n))" + (t.paper.isReview ? "" : "، النجاح فوق \(AR.n(Int(model.settings.passAbovePercent)))٪"))
                        .mojText(13, .regular, Moj.muted)
                    TestTimerChip()
                }
                .fixedSize()
            }
            QuestionMap(session: t)

            // السؤال
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(q.question.type == .truefalse ? "صح أو خطأ" : "اختر الإجابة الصحيحة").mojText(13.5, .regular, Moj.muted)
                    Spacer()
                    Button {
                        update { s in if s.flagged.contains(q.key) { s.flagged.remove(q.key) } else { s.flagged.insert(q.key) } }
                    } label: {
                        Text(flagged ? "معلّم ✓" : "علّمه للرجوع له")
                            .mojText(13.5, .regular, flagged ? Moj.mistakeText : Moj.inkSecondary)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(flagged ? Moj.mistakeBg : Moj.background))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Text(q.question.text).font(MojFont.display(26, .semibold)).foregroundStyle(Moj.ink)
                    .lineSpacing(10)
                    .fixedSize(horizontal: false, vertical: true)
                if let img = model.content?.image(q.question.image) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 32).padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mojCard(radius: 30)
            .id(q.key)
            .transition(.opacity)

            ChoicesGrid(question: q, selected: t.answers[q.key]) { v in
                update { $0.answers[q.key] = v }
                model.userActivity()
            }
            .id("c-" + q.key)

            // تحت
            HStack(spacing: 12) {
                Button { update { $0.confirmExit = true } } label: {
                    Text("رجوع للدرس").mojText(15, .regular, Moj.muted).padding(.horizontal, 16).padding(.vertical, 12).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Button("السابق") { move(-1) }.buttonStyle(CardPillStyle()).disabled(t.index == 0)
                Button("التالي") { move(1) }.buttonStyle(CardPillStyle()).disabled(t.index >= n - 1)
                    .keyboardShortcut(.return, modifiers: [])
                Button("سلّم الاختبار") { update { $0.confirmSubmit = true } }
                    .buttonStyle(SubmitStyle())
                    .disabled(!t.allAnswered)
            }
            .padding(.top, 2)
            Text("اختصارات: ١ إلى ٤ للخيارات، الأسهم للتنقل، Enter للتالي").mojText(13, .regular, Moj.muted)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 860)
        .padding(.horizontal, 30).padding(.top, 26).padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .reveal()
        .background(KeyCatcher { key in handleKey(key) })
        .overlay {
            if t.confirmSubmit {
                let flaggedCount = t.flagged.count
                ConfirmCard(title: "تسلّم الاختبار؟", message: "جاوبت \(AR.n(answered)) من \(AR.n(n))" + (flaggedCount > 0 ? "، وفيه أسئلة معلّمة." : "."),
                            confirm: "سلّم", cancel: "رجوع", confirmKind: .teal,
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
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(answered ? Moj.tealButton : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(answered ? Color.clear : Moj.outline, lineWidth: 1.5))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(now ? Moj.ink : Color.clear, lineWidth: 2.5).padding(-4))
                        .overlay(alignment: .topTrailing) {
                            if flagged {
                                Circle().fill(Moj.mistakeDot).frame(width: 10, height: 10)
                                    .overlay(Circle().strokeBorder(Moj.background, lineWidth: 2))
                                    .offset(x: 3, y: -3)
                            }
                        }
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        Text(due ? "البريك يبدأ بعد التسليم" : "البريك بعد \(AR.clock(remaining))")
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
                .animation(Motion.out(0.3), value: configuration.isPressed)
        }
    }
}

/// «سلّم الاختبار»: tealButton، ورمادي إذا ما جاوب الكل.
struct SubmitStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { SubmitBody(configuration: configuration) }
    private struct SubmitBody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(MojFont.display(18, .semibold))
                .foregroundStyle(enabled ? Color.white : Moj.inkSecondary)
                .padding(.horizontal, 30).frame(height: 54)
                .background(Capsule().fill(enabled ? Moj.tealButton : Moj.track))
                .shadow(color: enabled ? Color(nsColor: NSColor(hex: 0x0C7A6E, alpha: 0.6)) : .clear, radius: 14, y: 12)
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.out(0.3), value: configuration.isPressed)
        }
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
        let on = selected == value
        let letters = ["أ", "ب", "ج", "د", "هـ", "و"]
        let badge: String = {
            if case .bool(let b) = value { return b ? "✓" : "✕" }
            return number <= letters.count ? letters[number - 1] : AR.n(number)
        }()
        return Button { onPick(value) } label: {
            HStack(spacing: 14) {
                Text(badge).font(MojFont.text(16, .semibold))
                    .foregroundStyle(on ? Color(nsColor: NSColor(hex: 0x0B2E33)) : Moj.inkSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(on ? Moj.foam : Moj.background))
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).mojText(16.5, .regular, on ? Moj.onPrimary : Moj.ink).multilineTextAlignment(.leading)
                    if let img = model.content?.image(image) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxHeight: 140)
                    }
                }
                Spacer(minLength: 0)
                if on {
                    ZStack {
                        Circle().fill(Moj.foam)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Color(nsColor: NSColor(hex: 0x0B2E33)))
                    }
                    .frame(width: 24, height: 24)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(minHeight: 72)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Moj.primary)
                        .shadow(color: Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.6)), radius: 17, y: 18)
                }
            }
            .modifier(OptionCard(on: on))
            .contentShape(RoundedRectangle(cornerRadius: 24))
            .animation(Motion.out(0.6), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct OptionCard: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content } else { content.mojCard(radius: 24) }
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

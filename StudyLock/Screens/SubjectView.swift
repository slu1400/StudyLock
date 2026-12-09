import SwiftUI

/// تبويب المادة: قائمة الدروس، والمنهج أو الشروحات، وهدف الساعة، وزر الاختبار.
struct SubjectView: View {
    @Environment(AppModel.self) private var model
    let subject: Subject

    var body: some View {
        let key = model.currentLessonKey(subject: subject)
        HStack(alignment: .top, spacing: 20) {
            if !model.reading {
                LessonSidebar(subject: subject, currentKey: key)
                    .frame(width: 280)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            if let key, let ref = model.catalog?.lesson(key: key) {
                LessonPane(ref: ref).id(key)
            } else {
                Text("ما فيه دروس مختارة في هذي المادة").mojText(17, .regular, Moj.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(Motion.out(0.5), value: model.reading)
    }
}

struct LessonSidebar: View {
    @Environment(AppModel.self) private var model
    let subject: Subject
    let currentKey: String?

    var body: some View {
        let fraction = model.subjectFraction(subject)
        let groups = model.lessons(of: subject)
        let total = groups.reduce(0) { $0 + $1.1.count }
        let done = groups.reduce(0) { acc, g in acc + g.1.filter { model.progress(LessonKey.make(subject.id, $0.id)).status.isComplete }.count }
        VStack(spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                WaterTank(fraction: fraction, cornerRadius: 22)
                VStack(alignment: .leading, spacing: 2) {
                    CountUp(target: fraction * 100, suffix: "٪").font(MojFont.display(40, .bold))
                        .foregroundStyle(fraction > 0.45 ? Color.white : Moj.ink)
                    Text("\(AR.n(done)) من \(AR.lessonsWord(total))").mojText(14, .medium, fraction > 0.3 ? .white : Moj.inkSecondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 150)
            .padding(6)
            .mojCard()
            .reveal()

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(groups.indices, id: \.self) { gi in
                        let unit = groups[gi].0
                        let lessons = groups[gi].1
                        Text(unit.title).mojText(13, .semibold, Moj.muted)
                            .padding(.top, gi == 0 ? 4 : 14).padding(.horizontal, 10)
                        ForEach(lessons.indices, id: \.self) { li in
                            LessonRow(subject: subject, lesson: lessons[li], number: li + 1,
                                      selected: LessonKey.make(subject.id, lessons[li].id) == currentKey)
                        }
                    }
                }
                .padding(12)
            }
            .mojCard()
            .reveal(0.06)
        }
    }
}

struct LessonRow: View {
    @Environment(AppModel.self) private var model
    let subject: Subject
    let lesson: Lesson
    let number: Int
    let selected: Bool

    var body: some View {
        let key = LessonKey.make(subject.id, lesson.id)
        let p = model.progress(key)
        let isNext = model.core?.suggestedLesson(in: subject.id) == key && !p.status.isComplete
        Button { model.open(lessonKey: key) } label: {
            HStack(spacing: 12) {
                mark(p.status)
                Text(lesson.title)
                    .font(MojFont.text(15, selected ? .semibold : .regular))
                    .foregroundStyle(p.status == .exempt ? Moj.muted : Moj.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if p.status == .passed, let s = p.bestScore {
                    Text(AR.percent(s)).mojText(13, .medium, Moj.tealText)
                } else if isNext {
                    Chip(text: "التالي")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Moj.mint : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(lesson.title)، \(statusText(p.status))")
    }

    @ViewBuilder private func mark(_ s: LessonStatus) -> some View {
        ZStack {
            switch s {
            case .notStarted:
                Circle().strokeBorder(Moj.outline, lineWidth: 1.5)
                Text(AR.n(number)).font(MojFont.text(13, .semibold)).foregroundStyle(Moj.inkSecondary)
            case .passed, .done:
                Circle().fill(Moj.tealButton)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            case .exempt:
                Circle().fill(Moj.track)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Moj.muted)
            }
        }
        .frame(width: 30, height: 30)
        .overlay(selected && s == .notStarted ? Circle().strokeBorder(Moj.ink, lineWidth: 2) : nil)
    }

    private func statusText(_ s: LessonStatus) -> String {
        switch s { case .notStarted: return "ما خلص"; case .passed: return "ناجح"; case .done: return "خلص"; case .exempt: return "مُعفى" }
    }
}

/// محتوى الدرس.
struct LessonPane: View {
    @Environment(AppModel.self) private var model
    let ref: LessonRef
    @State private var pdf = PDFController()
    @State private var gate: WebGate?
    @State private var loadFailed = false

    var key: String { ref.key }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 14) {
            header
            if model.dueCount > 0 && !model.dueBannerHidden { dueBanner }
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if model.mode == .pdf { pdfPane } else { webPane }
                }
                HStack(alignment: .bottom, spacing: 14) {
                    if model.calcOpen { CalculatorPanel().transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity)) }
                    if model.notesOpen { ScratchpadPanel(lessonKey: key, title: ref.lesson.title).transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity)) }
                }
                .padding(16)
            }
            .animation(Motion.out(0.5), value: model.calcOpen)
            .animation(Motion.out(0.5), value: model.notesOpen)
            bottomBar
        }
        .onAppear(perform: setup)
        .onChange(of: model.mode) { _, m in
            model.markTransition()
            if m == .pdf { model.core?.reportPage(lessonKey: key, index: pdf.index) } else { model.core?.reportPage(lessonKey: nil, index: nil) }
        }
        .onDisappear { model.core?.reportPage(lessonKey: nil, index: nil) }
    }

    private func setup() {
        let doc = model.content?.lessonDocument(ref)
        loadFailed = doc == nil
        pdf.lesson = doc
        let start = min(model.progress(key).lastPage, max(0, (doc?.document.pageCount ?? 1) - 1))
        pdf.index = start
        pdf.onPage = { [weak model] i in model?.core?.reportPage(lessonKey: ref.key, index: i); model?.userActivity() }
        pdf.onActivity = { [weak model] in model?.userActivity() }
        if model.mode == .pdf { model.core?.reportPage(lessonKey: key, index: start) }
        if let catalog = model.catalog {
            let g = WebGate(navigationDomains: catalog.navigationDomains, resourceDomains: catalog.resourceDomains)
            g.onVideoActivity = { [weak model] in model?.videoActivity() }
            gate = g
        }
    }

    // MARK: الرأس

    private var header: some View {
        @Bindable var model = model
        let unitIndex = (ref.subject.units.firstIndex(of: ref.unit) ?? 0) + 1
        let lessonIndex = (ref.unit.lessons.firstIndex(of: ref.lesson) ?? 0) + 1
        let p = model.progress(key)
        return HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("الوحدة \(AR.n(unitIndex)): \(ref.unit.title)، الدرس \(AR.n(lessonIndex))").mojText(14, .regular, Moj.muted)
                HStack(spacing: 12) {
                    Text(ref.lesson.title).mojDisplay(30, .bold).lineLimit(1)
                    switch p.status {
                    case .passed: Chip(text: "ناجح \(p.bestScore.map(AR.percent) ?? "")")
                    case .done: Chip(text: "خلص")
                    case .exempt: Chip(text: "مُعفى", fill: Moj.track, color: Moj.inkSecondary)
                    case .notStarted: EmptyView()
                    }
                }
            }
            Spacer()
            HStack(spacing: 2) {
                Button("الحاسبة") { model.calcOpen.toggle(); model.markTransition() }.buttonStyle(.moj(model.calcOpen ? .soft : .ghost, size: 14, height: 38))
                Button("المسودة") { model.notesOpen.toggle(); model.markTransition() }.buttonStyle(.moj(model.notesOpen ? .soft : .ghost, size: 14, height: 38))
                Button(model.reading ? "إنهاء وضع القراءة" : "وضع القراءة") { model.reading.toggle(); model.markTransition() }
                    .buttonStyle(.moj(model.reading ? .soft : .ghost, size: 14, height: 38))
            }
            .padding(4)
            .mojCard(radius: 999)
            Segmented(options: [(AppModel.StudyMode.pdf, "المنهج"), (.web, "الشروحات")], selection: $model.mode)
        }
        .reveal()
    }

    private var dueBanner: some View {
        HStack(spacing: 12) {
            Circle().fill(Moj.mistakeDot).frame(width: 10, height: 10)
            Text("عندك \(AR.n(model.dueCount)) \(model.dueCount <= 10 && model.dueCount > 2 ? "أسئلة" : "سؤال") حان وقت مراجعتها في «أخطائي»").mojText(15, .medium, Moj.mistakeText)
            Spacer()
            Button("راجعها") { model.beginReview(all: false) }.buttonStyle(.moj(.primary, size: 14, height: 38))
            Button { model.dueBannerHidden = true } label: { Image(systemName: "xmark") }
                .buttonStyle(.mojGhost).accessibilityLabel("إخفاء")
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .background(Capsule().fill(Moj.mistakeBg))
        .reveal()
    }

    // MARK: المنهج

    private var pdfPane: some View {
        HStack(spacing: 0) {
            if !model.reading && pdf.pageCount > 0 {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(0..<pdf.pageCount, id: \.self) { i in
                                let secs = model.core?.secondsOnPage(lessonKey: key, index: i) ?? 0
                                let read = secs >= model.settings.secondsPerPage
                                Button { pdf.go(i) } label: {
                                    VStack(spacing: 2) {
                                        Text(pdf.label(i)).font(MojFont.text(14, i == pdf.index ? .bold : .regular))
                                        Circle().fill(read ? Moj.teal : Color.clear).frame(width: 5, height: 5)
                                    }
                                    .foregroundStyle(i == pdf.index ? Moj.onPrimary : Moj.inkSecondary)
                                    .frame(width: 52, height: 48)
                                    .background(RoundedRectangle(cornerRadius: 14).fill(i == pdf.index ? Moj.primary : Moj.surface))
                                }
                                .buttonStyle(.plain)
                                .id(i)
                                .accessibilityLabel("صفحة \(pdf.label(i))\(read ? "، مقروءة" : "")")
                            }
                        }
                        .padding(10)
                    }
                    .frame(width: 76)
                    .background(Moj.surfaceSoft)
                    .onChange(of: pdf.index) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
                }
            }
            VStack(spacing: 0) {
                if loadFailed {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.badge.exclamationmark").font(.system(size: 36)).foregroundStyle(Moj.muted)
                        Text("الملف ناقص").mojDisplay(24)
                        Text("ملف المنهج لهذا الدرس ما انقرا. باقي الدروس تشتغل.").mojText(15, .regular, Moj.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PDFLessonView(controller: pdf, startIndex: pdf.index)
                }
                pdfControls
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .mojCard()
        .reveal(0.06)
    }

    private var pdfControls: some View {
        @Bindable var pdf = pdf
        return HStack(spacing: 6) {
            Button { pdf.prev() } label: { Image(systemName: "chevron.right") }.buttonStyle(.mojGhost).accessibilityLabel("الصفحة السابقة")
                .keyboardShortcut(.leftArrow, modifiers: [])
            Text("صفحة \(pdf.printedLabel) \(AR.n(pdf.index + 1)) من \(AR.n(pdf.pageCount))")
                .mojText(14, .medium, Moj.inkSecondary).monospacedDigit()
            Button { pdf.next() } label: { Image(systemName: "chevron.left") }.buttonStyle(.mojGhost).accessibilityLabel("الصفحة التالية")
                .keyboardShortcut(.rightArrow, modifiers: [])
            Divider().frame(height: 22)
            Button { pdf.zoomOut() } label: { Image(systemName: "minus") }.buttonStyle(.mojGhost).accessibilityLabel("تصغير")
            Button { pdf.zoomIn() } label: { Image(systemName: "plus") }.buttonStyle(.mojGhost).accessibilityLabel("تكبير")
            Button("ملاءمة العرض") { pdf.fitWidth() }.buttonStyle(.moj(.ghost, size: 14, height: 36))
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Moj.muted)
                TextField("بحث في الدرس", text: $pdf.searchText)
                    .textFieldStyle(.plain)
                    .font(MojFont.text(14))
                    .frame(width: 160)
                    .onSubmit { pdf.search() }
                    .modifier(NoWritingTools())
                if !pdf.searchText.isEmpty {
                    Text(AR.n(pdf.searchHits)).mojText(13, .regular, Moj.muted)
                }
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Capsule().fill(Moj.surfaceSoft))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Moj.surface)
        .overlay(alignment: .top) { Rectangle().fill(Moj.line).frame(height: 1) }
    }

    // MARK: الشروحات

    private var webPane: some View {
        let lessonURL = (ref.lesson.explanationURL ?? ref.subject.explanationsURL).flatMap(URL.init(string:))
        return VStack(spacing: 0) {
            if let gate {
                HStack(spacing: 6) {
                    Button { gate.webView?.goBack() } label: { Image(systemName: "arrow.right") }.buttonStyle(.mojGhost)
                        .disabled(!gate.canGoBack).accessibilityLabel("رجوع")
                    Button { gate.webView?.goForward() } label: { Image(systemName: "arrow.left") }.buttonStyle(.mojGhost)
                        .disabled(!gate.canGoForward).accessibilityLabel("تقدم")
                    Button { gate.webView?.reload() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.mojGhost).accessibilityLabel("تحديث")
                    Button("صفحة الدرس") { if let u = lessonURL { gate.webView?.load(URLRequest(url: u)) } }
                        .buttonStyle(.moj(.soft, size: 14, height: 36)).disabled(lessonURL == nil)
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.system(size: 11))
                        Text(gate.currentHost.isEmpty ? (lessonURL?.host ?? "") : gate.currentHost).font(MojFont.text(13)).lineLimit(1)
                    }
                    .foregroundStyle(Moj.muted)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(Moj.surfaceSoft))
                    Spacer()
                    if let blocked = gate.blockedHost {
                        Text("\(blocked) مو مسموح").mojText(13, .medium, Moj.mistakeText)
                    } else {
                        Text("الموقع الوحيد المسموح").mojText(13, .regular, Moj.muted)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Moj.line).frame(height: 1) }
                if lessonURL == nil {
                    Text("ما فيه رابط شرح لهذا الدرس").mojText(16, .regular, Moj.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    WebGateView(gate: gate, startURL: lessonURL)
                }
            }
        }
        .background(Moj.surface)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .mojCard()
        .reveal(0.06)
    }

    // MARK: الشريط السفلي

    private var bottomBar: some View {
        let goal = model.state.hourGoal
        let p = model.progress(key)
        let hasTests = ref.subject.hasTests
        let remainingPages = hasTests ? 0 : model.pagesRemaining(key)
        let ready = hasTests || remainingPages == 0
        let label: String = {
            if !hasTests { return p.status.isComplete ? "خلص الدرس" : (remainingPages > 0 ? "باقي \(remainingPages == 1 ? "صفحة" : (remainingPages == 2 ? "صفحتين" : AR.n(remainingPages) + " صفحات"))" : "خلّصت الدرس") }
            return p.status == .passed ? "أعد الاختبار" : "جاهز للاختبار"
        }()
        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                if let g = goal {
                    HStack {
                        Text("هدف الساعة: \(AR.n(min(g.readPages, g.targetPages))) من \(AR.n(g.targetPages)) صفحات").mojText(15, .semibold)
                        if g.achieved { Image(systemName: "checkmark.seal.fill").foregroundStyle(Moj.tealText).transition(.scale) }
                    }
                    Text(goalText(g)).mojText(13, .regular, Moj.muted)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.track)
                            Capsule().fill(Moj.teal).frame(width: geo.size.width * min(1, Double(g.readPages) / Double(max(1, g.targetPages))))
                                .animation(.linear(duration: 1), value: g.readPages)
                        }
                    }
                    .frame(height: 8)
                    .environment(\.layoutDirection, .rightToLeft)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if hasTests { model.beginTest(lessonKey: key) } else { model.markDone(key) }
            } label: {
                HStack(spacing: 8) { Text(label); Image(systemName: "chevron.left") }
            }
            .buttonStyle(.moj(hasTests || !p.status.isComplete ? .teal : .soft, size: 17, height: 54))
            .disabled(!ready || (!hasTests && p.status.isComplete) || model.state.phase != .studying)
            .overlay(ShineOnce(active: ready && !p.status.isComplete))
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
        .mojCard()
        .reveal(0.12)
    }

    private func goalText(_ g: HourGoal) -> String {
        if g.achieved { return "حققت هدف هذي الساعة" }
        let name = g.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.lesson.title }
        return "اقرأ \(AR.n(g.targetPages)) صفحات" + (name.map { " من «\($0)»" } ?? "")
    }
}

/// لمعة زر «جاهز للاختبار»: مرة وحدة لما يصير جاهز.
struct ShineOnce: View {
    var active: Bool
    @State private var x: CGFloat = 1.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.4)
                .rotationEffect(.degrees(20))
                .offset(x: g.size.width * x)
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
        .onAppear { run() }
        .onChange(of: active) { _, _ in run() }
    }
    private func run() {
        guard active, !reduceMotion else { x = 1.3; return }
        x = 1.3
        withAnimation(.easeInOut(duration: 1.6)) { x = -0.6 }
    }
}

/// أدوات الكتابة (Writing Tools) مطفية في خانات النص.
struct NoWritingTools: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.writingToolsBehavior(.disabled)
        } else {
            content
        }
    }
}

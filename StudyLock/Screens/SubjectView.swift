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
        let suggested = model.core?.suggestedLesson(in: subject.id)
        VStack(spacing: 14) {
            ZStack {
                WaterTank(fraction: max(fraction, 0.04), cornerRadius: 28, background: Moj.surface)
                VStack(spacing: 2) {
                    CountUp(target: fraction * 100, suffix: "٪").font(MojFont.display(60, .bold))
                        .foregroundStyle(fraction >= 0.55 ? Color.white : Moj.ink)
                    Text("\(AR.n(done)) من \(AR.lessonsWord(total))")
                        .mojText(13.5, .regular, Moj.inkSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(Capsule().fill(Moj.surface))
                        .padding(.top, 4)
                }
            }
            .frame(height: 176)
            .mojCard()
            .reveal(0.1)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(groups.indices, id: \.self) { gi in
                        let unit = groups[gi].0
                        let lessons = groups[gi].1
                        Text(unit.title).mojText(13, .regular, Moj.muted)
                            .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 4)
                        ForEach(lessons.indices, id: \.self) { li in
                            let k = LessonKey.make(subject.id, lessons[li].id)
                            LessonRow(subject: subject, lesson: lessons[li], number: lessonNumber(lessons[li]),
                                      selected: k == currentKey, isNext: k == suggested)
                        }
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .mojCard()
            .reveal(0.1)
        }
    }

    private func lessonNumber(_ l: Lesson) -> Int {
        var n = 0
        for u in subject.units { for x in u.lessons { n += 1; if x.id == l.id { return n } } }
        return n
    }
}

struct LessonRow: View {
    @Environment(AppModel.self) private var model
    let subject: Subject
    let lesson: Lesson
    let number: Int
    let selected: Bool
    var isNext = false

    var body: some View {
        let key = LessonKey.make(subject.id, lesson.id)
        let p = model.progress(key)
        let done = p.status == .passed || p.status == .done
        let tag: String = {
            switch p.status {
            case .passed: return subject.hasTests ? (p.bestScore.map { AR.n(Int($0.rounded())) + "٪" } ?? "") : "خلص"
            case .done: return "خلص"
            case .exempt: return "مُعفى"
            case .notStarted: return isNext ? "التالي" : ""
            }
        }()
        Button { model.open(lessonKey: key) } label: {
            HStack(spacing: 12) {
                ZStack {
                    if done {
                        Circle().fill(Moj.tealButton)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    } else if p.status == .exempt {
                        Circle().fill(Moj.mint)
                        Circle().strokeBorder(Moj.tealDeep, lineWidth: 1.5)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Moj.tealDeep)
                    } else if selected {
                        Circle().fill(Moj.primary)
                        Text(AR.n(number)).font(MojFont.text(12.5, .semibold)).foregroundStyle(Moj.onPrimary)
                    } else {
                        Circle().strokeBorder(Moj.outline, lineWidth: 1.5)
                        Text(AR.n(number)).font(MojFont.text(12.5, .semibold)).foregroundStyle(Moj.inkSecondary)
                    }
                }
                .frame(width: 28, height: 28)
                Text(lesson.title)
                    .font(MojFont.text(14.5, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Moj.ink : Moj.inkSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !tag.isEmpty {
                    Text(tag).font(MojFont.text(13)).foregroundStyle(done || p.status == .exempt ? Moj.tealText : Moj.ink)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? Moj.mint : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(lesson.title)، \(statusText(p.status))")
    }

    private func statusText(_ s: LessonStatus) -> String {
        switch s { case .notStarted: return "ما خلص"; case .passed: return "ناجح"; case .done: return "خلص"; case .exempt: return "مُعفى" }
    }
}

/// زر بشكل كبسولة داخل شريط (الحاسبة، المنهج...). المختار mint.
struct PillButton: View {
    var title: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(MojFont.text(14, on ? .medium : .regular))
                .foregroundStyle(on ? Moj.tealDeep : Moj.muted)
                .lineLimit(1)
                .padding(.horizontal, 16).frame(height: 38)
                .background(Capsule().fill(on ? Moj.mint : Color.clear))
                .contentShape(Capsule())
                .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// محتوى الدرس.
struct LessonPane: View {
    @Environment(AppModel.self) private var model
    let ref: LessonRef
    @State private var pdf = PDFController()
    @State private var gate: WebGate?
    @State private var loadFailed = false
    @State private var searching = false

    var key: String { ref.key }

    var body: some View {
        VStack(spacing: 12) {
            header
            if model.dueCount > 0 && !model.dueBannerHidden && ref.subject.hasTests { dueBanner }
            Group {
                if model.mode == .pdf { pdfPane } else { webPane }
            }
            .frame(maxHeight: .infinity)
            bottomBar
        }
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: 12) {
                if model.calcOpen { CalculatorPanel().transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity)) }
                if model.notesOpen { ScratchpadPanel(lessonKey: key, title: ref.lesson.title).transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity)) }
            }
            .padding(.top, 70)
            .padding(.bottom, 80)
        }
        .animation(Motion.out(0.5), value: model.calcOpen)
        .animation(Motion.out(0.5), value: model.notesOpen)
        .onAppear(perform: setup)
        .onChange(of: model.mode) { _, m in
            model.markTransition()
            if m == .pdf { model.core?.reportPage(lessonKey: key, index: pdf.index) } else { model.core?.reportPage(lessonKey: key, index: -1) }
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
        if model.mode == .pdf { model.core?.reportPage(lessonKey: key, index: start) } else { model.core?.reportPage(lessonKey: key, index: -1) }
        if let catalog = model.catalog {
            let g = WebGate(navigationDomains: catalog.navigationDomains, resourceDomains: catalog.resourceDomains)
            g.onVideoActivity = { [weak model] in model?.videoActivity() }
            gate = g
        }
    }

    // MARK: الرأس

    private var meta: String {
        var parts = [ref.subject.name, ref.unit.title]
        if pdf.pageCount > 1 { parts.append("صفحات \(pdf.label(0)) إلى \(pdf.label(pdf.pageCount - 1))") }
        else if pdf.pageCount == 1 { parts.append("صفحة \(pdf.label(0))") }
        return parts.joined(separator: "، ")
    }

    private var chipText: String {
        let p = model.progress(key)
        let st = model.settings
        if ref.subject.hasTests {
            if p.status == .passed, let b = p.bestScore { return "نجحت فيه بـ\(AR.n(Int(b.rounded())))٪، تقدر تعيد الاختبار في أي وقت" }
            if p.status == .exempt { return "مُعفى من الشخص الثاني، تقدر تختبر لو تبي" }
            return "بعده اختبار، النجاح فوق \(AR.n(Int(st.passAbovePercent)))٪"
        }
        if p.status.isComplete { return "خلّصت هذا الدرس" }
        if let m = ref.subject.minLessonMinutes { return "مادة بدون اختبارات، اقعد في الدرس أكثر من \(AR.n(Int(m))) دقايق قبل ما تعلّمه" }
        return "مادة بدون اختبارات، اقعد \(AR.n(Int(st.secondsPerPage))) ثانية على كل صفحة"
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meta).mojText(13, .regular, Moj.muted).lineLimit(1)
                Text(ref.lesson.title).mojDisplay(30, .bold).lineLimit(1).minimumScaleFactor(0.7)
                Text(chipText).mojText(13, .regular, Moj.inkSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Capsule().fill(Moj.surface))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    PillButton(title: "الحاسبة", on: model.calcOpen) { model.calcOpen.toggle(); model.markTransition() }
                    PillButton(title: "المسودة", on: model.notesOpen) { model.notesOpen.toggle(); model.markTransition() }
                    PillButton(title: model.reading ? "إنهاء وضع القراءة" : "وضع القراءة", on: model.reading) {
                        withAnimation(Motion.out(0.5)) { model.reading.toggle() }
                        model.markTransition()
                    }
                }
                .padding(4)
                .mojCard(radius: 999)
                HStack(spacing: 2) {
                    PillButton(title: "المنهج", on: model.mode == .pdf) { withAnimation(Motion.tab) { model.mode = .pdf } }
                    PillButton(title: "الشروحات", on: model.mode == .web) { withAnimation(Motion.tab) { model.mode = .web } }
                }
                .padding(4)
                .mojCard(radius: 999)
            }
            .fixedSize()
        }
        .reveal(0.18)
    }

    private var dueBanner: some View {
        let n = model.dueCount
        let word = n == 1 ? "سؤال واحد" : n == 2 ? "سؤالين" : (n <= 10 ? "\(AR.n(n)) أسئلة" : "\(AR.n(n)) سؤال")
        return HStack(spacing: 12) {
            Circle().fill(Moj.mistakeDot).frame(width: 8, height: 8)
            Text("عندك \(word) حان وقت مراجعتها في «أخطائي»").mojText(14, .regular, Moj.mistakeText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.beginReview(all: false) } label: {
                Text("راجعها").mojText(13.5, .regular, Moj.mistakeText)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Capsule().fill(Moj.surface))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            Button { withAnimation(Motion.out(0.4)) { model.dueBannerHidden = true } } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Moj.mistakeText)
                    .frame(width: 32, height: 32).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("إخفاء")
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Moj.mistakeBg))
        .reveal()
    }

    // MARK: المنهج

    private var pdfPane: some View {
        HStack(spacing: 0) {
            if !model.reading && pdf.pageCount > 0 {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(0..<pdf.pageCount, id: \.self) { i in
                                PageThumb(pdf: pdf, index: i,
                                          read: (model.core?.secondsOnPage(lessonKey: key, index: i) ?? 0) >= model.settings.secondsPerPage)
                                    .id(i)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 14)
                    }
                    .scrollIndicators(.never)
                    .frame(width: 86)
                    .background(Moj.surfaceSoft)
                    .onChange(of: pdf.index) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            ZStack(alignment: .bottom) {
                if loadFailed {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.badge.exclamationmark").font(.system(size: 36)).foregroundStyle(Moj.muted)
                        Text("الملف ناقص").mojDisplay(24)
                        Text("ملف المنهج لهذا الدرس ما انقرا. باقي الدروس تشتغل.").mojText(15, .regular, Moj.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PDFLessonView(controller: pdf, startIndex: pdf.index)
                        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 64)
                }
                pdfControls.padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .mojCard()
        .reveal(0.24)
    }

    private var pdfControls: some View {
        @Bindable var pdf = pdf
        return HStack(spacing: 2) {
            ghostIcon("chevron.right", "الصفحة السابقة") { pdf.prev() }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Text("صفحة \(AR.n(pdf.index + 1)) من \(AR.n(pdf.pageCount)) في الدرس، ص \(pdf.printedLabel)")
                .mojText(13.5, .regular, Moj.inkSecondary).monospacedDigit().lineLimit(1)
                .padding(.horizontal, 6)
            ghostIcon("chevron.left", "الصفحة التالية") { pdf.next() }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Rectangle().fill(Moj.line).frame(width: 1, height: 20)
            ghostIcon("minus", "تصغير") { pdf.zoomOut() }
            ghostIcon("plus", "تكبير") { pdf.zoomIn() }
            Button { pdf.fitWidth() } label: {
                Text("ملاءمة العرض").mojText(13.5).padding(.horizontal, 10).frame(height: 36).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            if searching {
                HStack(spacing: 6) {
                    TextField("بحث في الدرس", text: $pdf.searchText)
                        .textFieldStyle(.plain)
                        .font(MojFont.text(13.5))
                        .frame(width: 140)
                        .onSubmit { pdf.search() }
                        .modifier(NoWritingTools())
                    if !pdf.searchText.isEmpty { Text(AR.n(pdf.searchHits)).mojText(13, .regular, Moj.muted) }
                }
                .padding(.horizontal, 12).frame(height: 32)
                .background(Capsule().fill(Moj.surfaceSoft))
            }
            ghostIcon(searching ? "xmark" : "magnifyingglass", "بحث في الدرس") {
                withAnimation(Motion.out(0.3)) {
                    searching.toggle()
                    if !searching { pdf.searchText = ""; pdf.search() }
                }
            }
        }
        .padding(4)
        .fixedSize()
        .mojCard(radius: 999)
    }

    private func ghostIcon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Moj.ink)
                .frame(width: 36, height: 36).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: الشروحات

    private var webPane: some View {
        let lessonURL = (ref.lesson.explanationURL ?? ref.subject.explanationsURL).flatMap(URL.init(string:))
        return VStack(spacing: 0) {
            if let gate {
                HStack(spacing: 6) {
                    ghostIcon("arrow.right", "رجوع") { gate.webView?.goBack() }.disabled(!gate.canGoBack).opacity(gate.canGoBack ? 1 : 0.4)
                    ghostIcon("arrow.left", "تقدم") { gate.webView?.goForward() }.disabled(!gate.canGoForward).opacity(gate.canGoForward ? 1 : 0.4)
                    ghostIcon("arrow.clockwise", "تحديث") { gate.webView?.reload() }
                    Button { if let u = lessonURL { gate.webView?.load(URLRequest(url: u)) } } label: {
                        Text("صفحة الدرس").mojText(13.5, .regular, Moj.tealDeep)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Moj.mint)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).disabled(lessonURL == nil)
                    Button { if let u = URL(string: "https://chatgpt.com") { gate.webView?.load(URLRequest(url: u)) } } label: {
                        Text("ChatGPT").mojText(13.5, .regular, Moj.tealDeep)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(Moj.mint)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 8) {
                        Image(systemName: "lock").font(.system(size: 12, weight: .semibold)).foregroundStyle(Moj.tealText)
                        Text(gate.currentHost.isEmpty ? (lessonURL?.host ?? "") : gate.currentHost)
                            .mojText(13.5, .regular, Moj.inkSecondary).lineLimit(1)
                            .environment(\.layoutDirection, .leftToRight)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Moj.surface))
                    if let blocked = gate.blockedHost {
                        Text("\(blocked) مو مسموح").mojText(13, .regular, Moj.mistakeText)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Moj.mistakeBg))
                    } else {
                        Text("الموقع الوحيد المسموح").mojText(13, .regular, Moj.tealDeep)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Moj.mint))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Moj.surfaceSoft)
                WebGateView(gate: gate, startURL: lessonURL ?? URL(string: "https://chatgpt.com"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        let timed = ref.subject.minLessonMinutes != nil
        let remainingSecs = (!hasTests && timed) ? model.lessonSecondsRemaining(key) : 0
        let remainingPages = (hasTests || timed) ? 0 : model.pagesRemaining(key)
        let ready = hasTests || (timed ? remainingSecs == 0 : remainingPages == 0)
        let label: String = {
            if !hasTests {
                if p.status.isComplete { return "خلّصته من قبل" }
                if remainingSecs > 0 { return "خلّصت الدرس، باقي \(AR.n(Int((Double(remainingSecs) / 60).rounded(.up)))) د" }
                if remainingPages > 0 { return "خلّصت الدرس، باقي \(remainingPages == 1 ? "صفحة" : (remainingPages == 2 ? "صفحتين" : AR.n(remainingPages) + " صفحات"))" }
                return "خلّصت الدرس"
            }
            return p.status == .passed ? "أعد الاختبار" : "جاهز للاختبار"
        }()
        let disabled = !ready || (!hasTests && p.status.isComplete) || model.state.phase != .studying
        let core = model.core
        let tide = (core?.isIdleForBreak ?? false) ? 0 : max(0, min(1, 1 - (core?.breakRemaining ?? 0) / max(1, core?.breakThreshold ?? 3000)))
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                if let g = goal {
                    HStack(spacing: 6) {
                        Text("هدف الساعة: \(AR.n(min(g.readPages, g.targetPages))) من \(AR.n(g.targetPages)) صفحات").mojText(13, .regular, Moj.muted)
                        if g.achieved { Image(systemName: "checkmark.seal.fill").font(.system(size: 12)).foregroundStyle(Moj.tealText).transition(.scale) }
                    }
                    Text(goalText(g)).mojText(15.5).lineLimit(1)
                } else {
                    Text("هدف الساعة").mojText(13, .regular, Moj.muted)
                    Text("اقرأ من «\(ref.lesson.title)»").mojText(15.5).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                if hasTests { model.beginTest(lessonKey: key) } else { model.markDone(key) }
            } label: {
                HStack(spacing: 10) {
                    Text(label)
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold))
                }
            }
            .buttonStyle(CTAStyle())
            .disabled(disabled)
            .overlay(ShineOnce(active: !disabled && !p.status.isComplete))
        }
        .padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 10)
        .background(alignment: .leading) {
            GeometryReader { g in
                Rectangle().fill(Moj.tide).frame(width: g.size.width * tide)
                    .animation(.linear(duration: 1), value: tide)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .clipShape(Capsule())
        .mojCard(radius: 999)
        .reveal(0.3)
    }

    private func goalText(_ g: HourGoal) -> String {
        if g.achieved { return "حققت هدف هذي الساعة" }
        let name = g.lessonKey.flatMap { model.catalog?.lesson(key: $0)?.lesson.title } ?? ref.lesson.title
        let n = g.targetPages
        return "اقرأ \(n == 1 ? "صفحة" : n == 2 ? "صفحتين" : AR.n(n) + " صفحات") من \(name)"
    }
}

/// صورة مصغّرة لصفحة في شريط الصفحات.
struct PageThumb: View {
    let pdf: PDFController
    let index: Int
    let read: Bool
    @State private var image: NSImage?

    var body: some View {
        let on = index == pdf.index
        Button { pdf.go(index) } label: {
            ZStack(alignment: .topTrailing) {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text(pdf.label(index)).font(MojFont.text(12)).foregroundStyle(Moj.muted)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(image == nil ? 0 : 0.85)))
                    .padding(6)
                if read {
                    Circle().fill(Moj.teal).frame(width: 6, height: 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(6)
                }
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.white : Moj.track))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? Moj.tealButton : Color.clear, lineWidth: 2))
            .shadow(color: on ? Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.25)) : .clear, radius: 7, y: 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("صفحة \(pdf.label(index))\(read ? "، مقروءة" : "")")
        .task(id: index) {
            guard image == nil, let page = pdf.lesson?.document.page(at: index) else { return }
            image = page.thumbnail(of: CGSize(width: 124, height: 168), for: .mediaBox)
        }
    }
}

/// زر الاختبار الكبير: El Messiri ١٨، خلفية الأزرار الرئيسية، ومعطّل = رمادي.
struct CTAStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CTABody(configuration: configuration) }
    private struct CTABody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .font(MojFont.display(18, .semibold))
                .foregroundStyle(enabled ? Moj.onPrimary : Moj.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, 26).frame(height: 54)
                .background(Capsule().fill(enabled ? Moj.primary : Moj.track))
                .shadow(color: enabled ? Color(nsColor: NSColor(hex: 0x0B2E33, alpha: 0.5)) : .clear, radius: 14, y: 12)
                .contentShape(Capsule())
                .fixedSize()
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.out(0.3), value: configuration.isPressed)
        }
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

import SwiftUI

/// تبويب المادة: قائمة الدروس مثبتة بجانب الشريط الجانبي، والمنهج أو الشروحات، والشريط السفلي.
struct SubjectView: View {
    @Environment(AppModel.self) private var model
    let subject: Subject
    var narrow = false

    var body: some View {
        let key = model.currentLessonKey(subject: subject)
        HStack(alignment: .top, spacing: 0) {
            if !narrow {
                // دايم موجودة وتنطوي في وضع التركيز (الإزالة بحركة كانت تعلق أحياناً).
                let shown = !model.reading
                LessonSidebar(subject: subject, currentKey: key)
                    .frame(width: 260)
                    .background(Moj.surfaceSoft)
                    .overlay(alignment: .trailing) { Rectangle().fill(Moj.line).frame(width: 1) }
                    .frame(width: shown ? 260 : 0, alignment: .leading)
                    .clipped()
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
                    .animation(Motion.out(0.5), value: shown)
            }
            Group {
                if let key, let ref = model.catalog?.lesson(key: key) {
                    LessonPane(ref: ref).id(key)
                } else {
                    VStack(spacing: 12) {
                        SubjectIcon(subjectId: subject.id, size: 56)
                        Text("ما فيه دروس مختارة في هذي المادة").mojText(17, .regular, Moj.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.mojTint, SubjectStyle.tint(subject.id))
    }
}

struct LessonSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let subject: Subject
    let currentKey: String?

    var body: some View {
        let fraction = model.subjectFraction(subject)
        let groups = model.lessons(of: subject)
        let total = groups.reduce(0) { $0 + $1.1.count }
        let done = groups.reduce(0) { acc, g in acc + g.1.filter { model.progress(LessonKey.make(subject.id, $0.id)).status.isComplete }.count }
        let suggested = model.core?.suggestedLesson(in: subject.id)
        VStack(spacing: 0) {
            // الرأس: خزان الماء بلون المادة
            HStack(spacing: 14) {
                ZStack {
                    WaterTank(fraction: max(fraction, 0.04), cornerRadius: 18)
                    CountUp(target: fraction * 100, suffix: "%").font(MojFont.display(20, .semibold))
                        .foregroundStyle(fraction >= 0.5 ? Color.white : tint.text)
                }
                .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(subject.name).mojDisplay(20, .semibold, tint.text)
                    Text("\(AR.n(done)) من \(AR.lessonsWord(total))").mojText(13, .regular, Moj.muted)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Moj.track)
                            Capsule().fill(tint.solid).frame(width: max(6, g.size.width * fraction))
                        }
                    }
                    .frame(height: 5)
                    .animation(Motion.slowSpring, value: fraction)
                }
            }
            .padding(16)
            .reveal(0.05)
            Rectangle().fill(Moj.line).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(groups.indices, id: \.self) { gi in
                            let unit = groups[gi].0
                            let lessons = groups[gi].1
                            Text(unit.title).mojText(13, .medium, Moj.muted)
                                .padding(.horizontal, 8).padding(.top, gi == 0 ? 4 : 14).padding(.bottom, 4)
                            ForEach(lessons.indices, id: \.self) { li in
                                let k = LessonKey.make(subject.id, lessons[li].id)
                                LessonRow(subject: subject, lesson: lessons[li], number: lessonNumber(lessons[li]),
                                          selected: k == currentKey, isNext: k == suggested)
                                    .id(k)
                                    .reveal(Motion.stagger(li, base: 0.08))
                            }
                        }
                    }
                    .padding(12)
                }
                .scrollIndicators(.never)
                .onAppear { if let currentKey { proxy.scrollTo(currentKey, anchor: .center) } }
            }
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
    @Environment(\.mojTint) private var tint
    let subject: Subject
    let lesson: Lesson
    let number: Int
    let selected: Bool
    var isNext = false
    @State private var hover = false

    var body: some View {
        let key = LessonKey.make(subject.id, lesson.id)
        let p = model.progress(key)
        let done = p.status == .passed || p.status == .done
        let tag: String = {
            switch p.status {
            case .passed: return subject.hasTests ? (p.bestScore.map { AR.n(Int($0.rounded())) + "%" } ?? "") : ""
            case .done: return ""
            case .exempt: return "مُعفى"
            case .notStarted: return ""
            }
        }()
        Button { withAnimation(Motion.spring) { model.open(lessonKey: key) } } label: {
            HStack(spacing: 10) {
                ZStack {
                    if done {
                        Circle().fill(tint.solid)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    } else if p.status == .exempt {
                        Circle().strokeBorder(tint.solid, lineWidth: 1.5)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(tint.text)
                    } else {
                        Circle().strokeBorder(selected ? tint.solid : Moj.outline, lineWidth: 1.5)
                        Text(AR.n(number)).font(MojFont.text(13, .medium)).foregroundStyle(selected ? tint.text : Moj.inkSecondary)
                    }
                }
                .frame(width: 26, height: 26)
                .scaleEffect(done ? 1 : 0.96)
                .animation(Motion.spring, value: done)
                Text(lesson.title)
                    .font(MojFont.text(14.5, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? tint.text : Moj.inkSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isNext && !done && p.status != .exempt {
                    Text("التالي").font(MojFont.text(13, .medium)).foregroundStyle(tint.text)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(selected ? Moj.surface : tint.soft))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if !tag.isEmpty {
                    Text(tag).font(MojFont.text(13)).foregroundStyle(tint.text).monospacedDigit()
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? tint.soft : (hover ? Moj.surface : Color.clear)))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: hover)
            .animation(Motion.spring, value: selected)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .onHover { hover = $0 }
        .accessibilityLabel("\(lesson.title)، \(statusText(p.status))")
    }

    private func statusText(_ s: LessonStatus) -> String {
        switch s { case .notStarted: return "ما خلص"; case .passed: return "ناجح"; case .done: return "خلص"; case .exempt: return "مُعفى" }
    }
}

/// زر بشكل كبسولة داخل شريط. المختار بلون المادة الخفيف.
struct PillButton: View {
    var title: String
    var on: Bool
    var action: () -> Void
    @Environment(\.mojTint) private var tint
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(MojFont.text(14, on ? .medium : .regular))
                .foregroundStyle(on ? tint.text : Moj.muted)
                .lineLimit(1)
                .padding(.horizontal, 16).frame(height: 36)
                .background(Capsule().fill(on ? tint.soft : Color.clear))
                .contentShape(Capsule())
                .fixedSize()
                .animation(Motion.spring, value: on)
        }
        .buttonStyle(PressScale(scale: 0.97))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// محتوى الدرس.
struct LessonPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let ref: LessonRef
    @State private var pdf = PDFController()
    @State private var gate: WebGate?
    @State private var loadFailed = false
    @State private var searching = false
    /// كان وضع التركيز شغال قبل ملء الشاشة؟ (عشان نرجعه زي ما كان)
    @State private var focusBeforeFullscreen: Bool?

    var key: String { ref.key }
    private var webFullscreen: Bool { model.mode == .web && (gate?.pageFullscreen ?? false) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                if !model.reading && !webFullscreen {
                    header
                    if model.dueCount > 0 && !model.dueBannerHidden && ref.subject.hasTests { dueBanner }
                }
                Group {
                    if model.mode == .pdf { pdfPane.transition(.opacity) } else { webPane.transition(.opacity) }
                }
                .frame(maxHeight: .infinity)
                .animation(Motion.out(0.4), value: model.mode)
            }
            .padding(.horizontal, webFullscreen ? 0 : (model.reading ? 12 : 24))
            .padding(.top, webFullscreen ? 0 : 4)
            .padding(.bottom, webFullscreen ? 0 : (model.reading ? 12 : 16))
            if !webFullscreen { bottomBar }
        }
        .animation(Motion.out(0.5), value: model.reading)
        .animation(Motion.out(0.35), value: webFullscreen)
        .onChange(of: jumpToken) { _, _ in applyJump() }
        .onChange(of: webFullscreen) { _, on in
            model.webFullscreen = on
            if on {
                // ملء الشاشة: يخفي القائمة والأشرطة، والفيديو ياخذ المكان كله.
                focusBeforeFullscreen = model.reading
                if !model.reading { model.focus = true }
            } else if let before = focusBeforeFullscreen {
                focusBeforeFullscreen = nil
                if !before && model.reading { model.focus = false }
            }
        }
        .onChange(of: model.reading) { _, r in
            // Esc أو زر «اطلع» يطلّع من ملء الشاشة بعد.
            if !r, webFullscreen { focusBeforeFullscreen = nil; gate?.exitPageFullscreen() }
        }
        .onAppear(perform: setup)
        .onChange(of: model.mode) { _, m in
            model.markTransition()
            if m == .pdf { model.core?.reportPage(lessonKey: key, index: pdf.index) } else { model.core?.reportPage(lessonKey: key, index: -1) }
        }
        .onDisappear {
            model.core?.reportPage(lessonKey: nil, index: nil)
            if model.webFullscreen { model.webFullscreen = false }
        }
    }

    private var jumpToken: String { model.pageJump.map { "\($0.lessonKey)@\($0.index)" } ?? "" }

    /// طلب فتح صفحة معيّنة والدرس مفتوح أصلاً.
    private func applyJump() {
        guard let j = model.pageJump, j.lessonKey == key else { return }
        model.pageJump = nil
        pdf.go(j.index)
    }

    private func setup() {
        let doc = model.content?.lessonDocument(ref)
        loadFailed = doc == nil
        pdf.lesson = doc
        var wanted = model.progress(key).lastPage
        if let j = model.pageJump, j.lessonKey == key { wanted = j.index; model.pageJump = nil }
        let start = min(wanted, max(0, (doc?.document.pageCount ?? 1) - 1))
        pdf.index = start
        pdf.onPage = { [weak model] i in model?.core?.reportPage(lessonKey: ref.key, index: i); model?.userActivity() }
        pdf.onActivity = { [weak model] in model?.userActivity() }
        if model.mode == .pdf { model.core?.reportPage(lessonKey: key, index: start) } else { model.core?.reportPage(lessonKey: key, index: -1) }
        if let catalog = model.catalog {
            let g = WebGate(navigationDomains: catalog.navigationDomains, resourceDomains: catalog.resourceDomains, openSiteDomains: catalog.openSiteDomains)
            g.onVideoActivity = { [weak model] in model?.videoActivity() }
            gate = g
        }
    }

    // MARK: الرأس

    private var chipText: String {
        let p = model.progress(key)
        let st = model.settings
        if ref.subject.hasTests {
            if p.status == .passed, let b = p.bestScore { return "نجحت فيه بـ\(AR.n(Int(b.rounded())))%، تقدر تعيد الاختبار في أي وقت" }
            if p.status == .exempt { return "مُعفى من الشخص الثاني، تقدر تختبر لو تبي" }
            return "بعده اختبار، النجاح فوق \(AR.n(Int(st.passAbovePercent)))%"
        }
        if p.status.isComplete { return "خلّصت هذا الدرس" }
        if let m = ref.subject.minLessonMinutes { return "مادة بدون اختبارات، اقعد في الدرس أكثر من \(AR.n(Int(m))) دقايق قبل ما تعلّمه" }
        return "مادة بدون اختبارات، اقعد \(AR.n(Int(st.secondsPerPage))) ثانية على كل صفحة"
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: ref.subject.hasTests ? "checkmark.seal" : "book").font(.system(size: 13, weight: .regular))
            Text(chipText).font(MojFont.text(13)).lineLimit(1)
            if pdf.pageCount > 0 {
                Text(pageRangeText).font(MojFont.text(13)).foregroundStyle(Moj.muted).lineLimit(1)
            }
        }
        .foregroundStyle(tint.text)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(Capsule().fill(tint.soft))
        .frame(maxWidth: .infinity, alignment: .leading)
        .reveal(0.1)
    }

    private var pageRangeText: String {
        pdf.pageCount > 1 ? "، صفحات \(pdf.label(0)) إلى \(pdf.label(pdf.pageCount - 1))" : "، صفحة \(pdf.label(0))"
    }

    private var dueBanner: some View {
        let n = model.dueCount
        let word = n == 1 ? "سؤال واحد" : n == 2 ? "سؤالين" : (n <= 10 ? "\(AR.n(n)) أسئلة" : "\(AR.n(n)) سؤال")
        return HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13)).foregroundStyle(Moj.mistakeText)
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
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.mistakeBg))
        .transition(.move(edge: .top).combined(with: .opacity))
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
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .mojCard()
        .reveal(0.16)
    }

    private var pdfControls: some View {
        @Bindable var pdf = pdf
        return HStack(spacing: 2) {
            ghostIcon("chevron.backward", "الصفحة السابقة") { pdf.prev() }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Text("صفحة \(AR.n(pdf.index + 1)) من \(AR.n(pdf.pageCount)) في الدرس، ص \(pdf.printedLabel)")
                .mojText(13.5, .regular, Moj.inkSecondary).monospacedDigit().lineLimit(1)
                .padding(.horizontal, 6)
            ghostIcon("chevron.forward", "الصفحة التالية") { pdf.next() }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Rectangle().fill(Moj.line).frame(width: 1, height: 20)
            ghostIcon("minus.magnifyingglass", "تصغير") { pdf.zoomOut() }
            ghostIcon("plus.magnifyingglass", "تكبير") { pdf.zoomIn() }
            ghostIcon("arrow.left.and.right", "ملاءمة العرض") { pdf.fitWidth() }
            let pageFav = model.isFavorite(FavoriteKey.page(key, pdf.index))
            Button { model.toggleFavorite(FavoriteKey.page(key, pdf.index)) } label: {
                Image(systemName: pageFav ? "star.fill" : "star").font(.system(size: 15, weight: .regular))
                    .foregroundStyle(pageFav ? Moj.warning.solid : Moj.ink)
                    .frame(width: 36, height: 36).contentShape(Circle())
            }
            .buttonStyle(PressScale())
            .help(pageFav ? "شيل الصفحة من المفضلة" : "أضف الصفحة للمفضلة")
            .accessibilityLabel(pageFav ? "شيل الصفحة من المفضلة" : "أضف الصفحة للمفضلة")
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
            Image(systemName: name).font(.system(size: 15, weight: .regular)).foregroundStyle(Moj.ink)
                .frame(width: 36, height: 36).contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .help(label)
        .accessibilityLabel(label)
    }

    // MARK: الشروحات

    private var webPane: some View {
        let lessonURL = (ref.lesson.explanationURL ?? ref.subject.explanationsURL).flatMap(URL.init(string:))
        let pool = WebPool.shared
        let chat = pool.showsChat("main")
        let full = webFullscreen
        return VStack(spacing: 0) {
            if let gate {
                if !full {
                HStack(spacing: 6) {
                    ghostIcon("arrow.right", "رجوع") { gate.webView?.goBack() }.disabled(!gate.canGoBack).opacity(gate.canGoBack ? 1 : 0.4)
                    ghostIcon("arrow.left", "تقدم") { gate.webView?.goForward() }.disabled(!gate.canGoForward).opacity(gate.canGoForward ? 1 : 0.4)
                    ghostIcon("arrow.clockwise", "تحديث") { gate.webView?.reload() }
                    if let lessonURL {
                        // الطريقة الوحيدة اللي ترجعك لصفحة الدرس: غير كذا الصفحة تبقى على آخر شي كنت فيه.
                        Button { pool.open(lessonURL, scope: "main", chat: false) } label: {
                            Label("صفحة الدرس", systemImage: "play.rectangle").mojText(13.5, .regular, tint.text)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(tint.soft)).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("يفتح صفحة هذا الدرس من البداية")
                    }
                    // ChatGPT في متصفح لحاله: ترجع للشرح وتلقاه على نفس الصفحة.
                    Button { withAnimation(Motion.out(0.3)) { pool.setChat(!chat, scope: "main") } } label: {
                        Label(chat ? "رجوع للشرح" : "ChatGPT", systemImage: chat ? "play.rectangle.on.rectangle" : "bubble.left.and.text.bubble.right")
                            .mojText(13.5, chat ? .medium : .regular, chat ? Color.white : tint.text)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(chat ? tint.solid : tint.soft)).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(chat ? "يرجعك للشرح على نفس الصفحة اللي كنت فيها" : "يفتح ChatGPT، والشرح يبقى على صفحته")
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
                .transition(.move(edge: .top).combined(with: .opacity))
                }
                WebGateView(gate: gate, scope: "main", chat: chat, startURL: lessonURL ?? WebPool.chatURL)
                    .overlay(alignment: .topLeading) {
                        if full {
                            Button { gate.exitPageFullscreen() } label: {
                                Label("اطلع من ملء الشاشة", systemImage: "arrow.down.right.and.arrow.up.left")
                                    .mojText(13, .regular, .white)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Capsule().fill(.black.opacity(0.45)))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .opacity(0.7)
                            .padding(12)
                            .help("أو اضغط Esc")
                            .transition(.opacity)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(full ? Color.black : Moj.surface)
        .clipShape(RoundedRectangle(cornerRadius: full ? 0 : 24, style: .continuous))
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
        let goalFraction: Double = goal.map { $0.targetPages > 0 ? min(1, Double($0.readPages) / Double($0.targetPages)) : 0 } ?? 0
        _ = goalFraction
        return HStack(spacing: 16) {
            Group {
                if !hasTests { lessonTimer(timed: timed, done: p.status.isComplete) }
                else if let g = goal { hourGoalChip(g) }
                else { Color.clear.frame(width: 1, height: 1) }
            }
            .frame(minWidth: 200, alignment: .leading)
            Spacer(minLength: 8)
            LessonToolDock(subjectId: ref.subject.id)
            Spacer(minLength: 8)
            Button {
                if hasTests { model.beginTest(lessonKey: key) } else { model.markDone(key) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal").font(.system(size: 16, weight: .regular))
                    Text(label)
                }
            }
            .buttonStyle(CTAStyle())
            .disabled(disabled)
            .background(PulseRing(active: !disabled && !p.status.isComplete, color: tint.solid))
        }
        .padding(.horizontal, 24)
        .frame(height: 80)
        .reveal(0.22)
    }

    private func hourGoalChip(_ g: HourGoal) -> some View {
        let f = g.targetPages > 0 ? min(1, Double(g.readPages) / Double(g.targetPages)) : 0
        return HStack(spacing: 10) {
            ZStack {
                Circle().stroke(Moj.track, lineWidth: 3)
                Circle().trim(from: 0, to: max(0.001, f)).stroke(tint.solid, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.slowSpring, value: f)
                if g.achieved { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(tint.text) }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: -1) {
                Text("هدف الساعة").mojText(12.5, .regular, Moj.muted)
                Text("\(AR.n(min(g.readPages, g.targetPages))) من \(AR.n(g.targetPages)) صفحات").font(MojFont.display(15, .semibold)).foregroundStyle(Moj.ink)
                    .contentTransition(.numericText())
            }
        }
        .help(goalText(g))
        .accessibilityElement(children: .combine)
    }

    /// عداد الوقت في الدرس (للمواد بدون اختبارات)، وزر تقييم الدرس بعد ما يخلص.
    @ViewBuilder private func lessonTimer(timed: Bool, done: Bool) -> some View {
        let spent = model.lessonSecondsSpent(key)
        let need = (ref.subject.minLessonMinutes ?? 0) * 60
        let reached = !timed || spent >= need
        if done {
            Button { withAnimation(Motion.out(0.5)) { model.lessonReportShown = key } } label: {
                Label("تقييم الدرس", systemImage: "chart.bar.doc.horizontal").mojText(14, .regular, tint.text)
                    .padding(.horizontal, 14).frame(height: 40)
                    .background(Capsule().fill(tint.soft)).contentShape(Capsule())
            }
            .buttonStyle(PressScale(scale: 0.96))
        } else {
            HStack(spacing: 8) {
                Image(systemName: reached ? "checkmark.circle" : "timer").font(.system(size: 14)).foregroundStyle(tint.text)
                VStack(alignment: .leading, spacing: -2) {
                    Text(timed ? (reached ? "وصلت الحد الأدنى" : "وقتك في الدرس، الحد \(AR.n(Int(need / 60))) د") : "وقتك في الدرس")
                        .mojText(13, .regular, Moj.muted).lineLimit(1)
                    Text(AR.clock(spent))
                        .font(MojFont.display(17, .semibold)).monospacedDigit().foregroundStyle(Moj.ink).lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background {
                GeometryReader { g in
                    Rectangle().fill(tint.soft)
                        .frame(width: timed ? g.size.width * min(1, spent / max(1, need)) : 0)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.linear(duration: 1), value: spent)
                }
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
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
    @Environment(\.mojTint) private var tint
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
                    Circle().fill(tint.solid).frame(width: 6, height: 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(6)
                }
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.white : Moj.track))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? tint.solid : Color.clear, lineWidth: 2))
            .scaleEffect(on ? 1.03 : 1)
            .animation(Motion.spring, value: on)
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

/// زر الإجراء الرئيسي (جاهز للاختبار، أعد الاختبار): كبسولة بلون المادة ونص أبيض، بدون ظل.
struct CTAStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { CTABody(configuration: configuration) }
    private struct CTABody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @Environment(\.mojTint) private var tint
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(MojFont.display(17, .semibold))
                .foregroundStyle(enabled ? Color.white : Moj.muted)
                .lineLimit(1)
                .padding(.horizontal, 24).frame(height: 50)
                .background(Capsule().fill(enabled ? tint.solid : Moj.track))
                .overlay(Capsule().fill(Color.white.opacity(hover && enabled ? 0.08 : 0)))
                .contentShape(Capsule())
                .fixedSize()
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(Motion.spring, value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hover)
                .onHover { hover = $0 }
        }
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


/// أدوات الدرس تحت الملف، كل زر عليه اسمه، والتركيز أولها.
struct LessonToolDock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mojTint) private var tint
    let subjectId: String

    var body: some View {
        let hasFormulas = !FormulaSheets.sections(for: subjectId).isEmpty
        HStack(spacing: 2) {
            DockButton(icon: model.reading ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       title: model.reading ? "اطلع" : "تركيز", on: model.reading, primary: true) {
                model.focus.toggle()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            Rectangle().fill(Moj.line).frame(width: 1, height: 30).padding(.horizontal, 4)
            tool(.calculator)
            tool(.notes)
            if hasFormulas { tool(.formulas) }
            tool(.music)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Moj.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Moj.line, lineWidth: 1))
        .shadow(color: Moj.ink.opacity(0.06), radius: 10, y: 4)
        .fixedSize()
    }

    private func tool(_ t: FloatTool) -> some View {
        let on = model.floats[t]?.open ?? false
        return DockButton(icon: t.icon, title: t.title, on: on) { model.toggleTool(t) }
    }
}

struct DockButton: View {
    let icon: String
    let title: String
    var on = false
    var primary = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .scaleEffect(hover ? 1.08 : 1)
                Text(title).font(MojFont.text(12, on || primary ? .medium : .regular)).lineLimit(1)
            }
            .foregroundStyle(primary ? Moj.onPrimary : (on ? Moj.tealDeep : Moj.inkSecondary))
            .frame(width: primary ? 76 : 70, height: 54)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(primary ? Moj.primary : (on ? Moj.mint : (hover ? Moj.surfaceSoft : Color.clear))))
            .overlay(alignment: .bottom) {
                if on && !primary { Capsule().fill(Moj.tealButton).frame(width: 16, height: 3).padding(.bottom, 3).transition(.scale.combined(with: .opacity)) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.94))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .animation(Motion.spring, value: on)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

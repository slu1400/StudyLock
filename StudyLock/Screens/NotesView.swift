import SwiftUI
import AppKit

/// وين تدور الملاحظات: الدرس المفتوح، أو مادته، أو كل شي.
enum NotesScope: String, CaseIterable, Identifiable {
    case lesson, subject, all
    var id: String { rawValue }
}

private struct ImageRef: Identifiable { let id: String }

/// الملاحظات: قائمة (بحث + هذا الدرس / المادة / الكل) ومحرر حقيقي.
/// في النافذة الصغيرة: القائمة أو الملاحظة. لما تتكبر: القائمة يمين والملاحظة جنبها.
struct NotesPanel: View {
    @Environment(AppModel.self) private var model
    @State private var store = NotesStore.shared
    @State private var editor = NoteEditorController()
    @State private var scope: NotesScope = .lesson
    @State private var scopeSet = false
    @State private var query = ""
    @State private var preview: ImageRef?
    @State private var sketching = false
    @State private var deleting: String?

    private var lesson: LessonRef? { model.displayLesson }
    private var subjectId: String? {
        if case .subject(let s) = model.tab { return s }
        return lesson?.subject.id
    }
    private var subjectName: String? {
        guard let id = subjectId else { return nil }
        return model.catalog?.subject(id: id)?.name
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 680
            Group {
                if wide {
                    HStack(spacing: 0) {
                        listPane
                            .frame(width: min(330, max(260, geo.size.width * 0.32)))
                        Rectangle().fill(Moj.line).frame(width: 1).padding(.bottom, 14)
                        Group {
                            if let n = store.note(store.openId) { editorPane(n, back: false) } else { emptyEditor }
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else if let n = store.note(store.openId) {
                    editorPane(n, back: true)
                        .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
                } else {
                    listPane.transition(.opacity)
                }
            }
            .animation(Motion.out(0.35), value: store.openId)
        }
        .onAppear {
            store.loadIfNeeded(catalog: model.catalog)
            if !scopeSet {
                scopeSet = true
                if lesson == nil { scope = subjectId == nil ? .all : .subject }
            }
            if let id = store.openId, store.note(id) == nil { store.openId = nil }
        }
        .sheet(item: $preview) { ref in
            VStack(spacing: 12) {
                if let img = NSImage(contentsOf: NotesStore.imageURL(ref.id)) {
                    Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 1000, maxHeight: 640)
                }
                HStack {
                    Spacer()
                    Button("تمام") { preview = nil }.buttonStyle(.moj(.primary, size: 14, height: 40)).keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .environment(\.layoutDirection, .rightToLeft)
        }
        .sheet(isPresented: $sketching) {
            SketchSheet { img in
                sketching = false
                if let img { add(image: img) }
            }
        }
        .confirmationDialog("تحذف الملاحظة؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("احذفها", role: .destructive) {
                if let id = deleting {
                    if store.openId == id { store.openId = nil }
                    withAnimation(Motion.out(0.3)) { store.delete(id) }
                }
                deleting = nil
            }
            Button("لا", role: .cancel) { deleting = nil }
        } message: {
            Text("الملاحظة وصورها تنحذف وما ترجع.")
        }
    }

    // MARK: - القائمة

    private var visible: [Note] {
        var ns = store.notes
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            switch scope {
            case .lesson: ns = ns.filter { $0.lessonKey != nil && $0.lessonKey == lesson?.key }
            case .subject: ns = ns.filter { $0.subjectId != nil && $0.subjectId == subjectId }
            case .all: break
            }
        } else {
            ns = ns.filter { $0.title.localizedStandardContains(q) || $0.plain.localizedStandardContains(q) || lessonLabel($0).localizedStandardContains(q) }
        }
        return ns.sorted { $0.updated > $1.updated }
    }

    private var listPane: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Moj.muted)
                    TextField("دوّر في ملاحظاتك", text: $query)
                        .textFieldStyle(.plain)
                        .font(MojFont.text(13.5))
                        .modifier(NoWritingTools())
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Moj.faint)
                        }
                        .buttonStyle(.plain).help("امسح البحث")
                    }
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(Capsule().fill(Moj.surfaceSoft))
                .overlay(Capsule().strokeBorder(Moj.line, lineWidth: 1))

                Button { newNote() } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Moj.onPrimary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Moj.tealButton))
                        .contentShape(Circle())
                }
                .buttonStyle(PressScale(scale: 0.92))
                .help("ملاحظة جديدة لهذا الدرس")
                .accessibilityLabel("ملاحظة جديدة")
            }

            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                scopePicker
            } else {
                Text("نتائج البحث في كل الملاحظات").mojText(12.5, .regular, Moj.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            let items = visible
            if items.isEmpty {
                emptyList
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(items) { n in row(n) }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.never)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
    }

    private var scopePicker: some View {
        HStack(spacing: 4) {
            scopeChip(.lesson, "هذا الدرس", enabled: lesson != nil)
            scopeChip(.subject, subjectName ?? "المادة", enabled: subjectId != nil)
            scopeChip(.all, "الكل", enabled: true)
        }
        .padding(3)
        .background(Capsule().fill(Moj.surfaceSoft))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func scopeChip(_ s: NotesScope, _ title: String, enabled: Bool) -> some View {
        let on = scope == s
        return Button { withAnimation(Motion.out(0.3)) { scope = s } } label: {
            Text(title).mojText(12.5, on ? .semibold : .regular, on ? Moj.tealText : Moj.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, 10).frame(height: 28)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(on ? Moj.surface : Color.clear))
                .shadow(color: Moj.ink.opacity(on ? 0.08 : 0), radius: 3, y: 1)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    private var emptyList: some View {
        VStack(spacing: 10) {
            Image(systemName: "note.text").font(.system(size: 26, weight: .light)).foregroundStyle(Moj.faint)
            Text(emptyText).mojText(13.5, .regular, Moj.muted).multilineTextAlignment(.center)
            if scope != .all, query.isEmpty, !store.notes.isEmpty {
                Button("اعرض كل الملاحظات (\(AR.n(store.notes.count)))") { withAnimation(Motion.out(0.3)) { scope = .all } }
                    .buttonStyle(.moj(.outline, size: 13, height: 34))
            }
            if query.isEmpty {
                Button { newNote() } label: { Label("ملاحظة جديدة", systemImage: "square.and.pencil") }
                    .buttonStyle(.moj(.primary, size: 13.5, height: 36))
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyText: String {
        if !query.isEmpty { return "ما لقيت شي فيه «\(query)»" }
        switch scope {
        case .lesson: return "ما فيه ملاحظات لهذا الدرس"
        case .subject: return "ما فيه ملاحظات لهذي المادة"
        case .all: return "ما عندك ملاحظات للحين"
        }
    }

    private func row(_ n: Note) -> some View {
        let selected = store.openId == n.id
        let checks = n.checkCounts
        return Button { open(n.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(n.displayTitle).mojText(14.5, .semibold).lineLimit(1)
                if !n.snippet.isEmpty {
                    Text(n.snippet).mojText(13, .regular, Moj.muted).lineLimit(2).multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    if n.subjectId != nil {
                        Circle().fill(SubjectStyle.tint(n.subjectId).solid).frame(width: 6, height: 6)
                    }
                    Text(lessonLabel(n)).mojText(12, .regular, Moj.faint).lineLimit(1)
                    Spacer(minLength: 4)
                    if checks.total > 0 {
                        Label("\(AR.n(checks.done))/\(AR.n(checks.total))", systemImage: "checklist")
                            .mojText(12, .medium, checks.done == checks.total ? Moj.tealText : Moj.faint)
                            .labelStyle(.titleAndIcon)
                    }
                    if !n.images.isEmpty {
                        Image(systemName: "photo").font(.system(size: 11)).foregroundStyle(Moj.faint)
                    }
                    Text(shortDate(n.updated)).mojText(12, .regular, Moj.faint).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? Moj.mint : Moj.surfaceSoft))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Moj.teal.opacity(0.35) : Color.clear, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.98))
        .contextMenu {
            Button("احذف الملاحظة", role: .destructive) { deleting = n.id }
        }
    }

    private func lessonLabel(_ n: Note) -> String {
        if let k = n.lessonKey, let l = model.catalog?.lesson(key: k)?.lesson { return l.title }
        if let s = n.subjectId, let sub = model.catalog?.subject(id: s) { return sub.name }
        return "عامة"
    }

    private func shortDate(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return AR.time(d) }
        if Calendar.current.isDateInYesterday(d) { return "أمس" }
        return AR.date(d, style: "d MMM")
    }

    // MARK: - المحرر

    private var emptyEditor: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.pencil").font(.system(size: 30, weight: .light)).foregroundStyle(Moj.faint)
            Text("اختر ملاحظة من القائمة، أو ابدأ وحدة جديدة").mojText(14, .regular, Moj.muted)
            Button { newNote() } label: { Label("ملاحظة جديدة", systemImage: "square.and.pencil") }
                .buttonStyle(.moj(.primary, size: 13.5, height: 36))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func editorPane(_ n: Note, back: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if back {
                    Button { close() } label: {
                        Label("الملاحظات", systemImage: "chevron.backward")
                            .mojText(13, .medium, Moj.tealText)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Capsule().fill(Moj.mint))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressScale(scale: 0.95))
                }
                linkMenu(n)
                Spacer(minLength: 4)
                Button { deleting = n.id } label: {
                    Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Moj.muted)
                        .frame(width: 30, height: 30).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("احذف الملاحظة")
            }

            TextField("العنوان", text: Binding(get: { store.note(n.id)?.title ?? "" },
                                               set: { v in store.update(n.id) { $0.title = v } }))
                .textFieldStyle(.plain)
                .font(MojFont.display(20, .bold))
                .modifier(NoWritingTools())
                .padding(.horizontal, 4)

            toolbar

            NoteEditor(noteId: n.id, controller: editor,
                       onOpenImage: { preview = ImageRef(id: $0) },
                       onPasteImage: { add(image: $0) })
                .overlay(alignment: .topLeading) {
                    if editor.isEmpty {
                        Text("اكتب ملاحظتك هنا…").mojText(15, .regular, Moj.faint)
                            .padding(.horizontal, 17).padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Moj.surfaceSoft))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
    }

    private func linkMenu(_ n: Note) -> some View {
        let tint = SubjectStyle.tint(n.subjectId)
        return Menu {
            if let l = lesson, n.lessonKey != l.key {
                Button("اربطها بدرس «\(l.lesson.title)»") { store.update(n.id) { $0.lessonKey = l.key; $0.subjectId = l.subject.id } }
            }
            if let s = subjectId, let name = subjectName, n.lessonKey != nil || n.subjectId != s {
                Button("اربطها بمادة \(name) بس") { store.update(n.id) { $0.lessonKey = nil; $0.subjectId = s } }
            }
            if n.lessonKey != nil || n.subjectId != nil {
                Button("خلها عامة") { store.update(n.id) { $0.lessonKey = nil; $0.subjectId = nil } }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: n.lessonKey != nil ? "book.closed" : n.subjectId != nil ? "folder" : "tray")
                    .font(.system(size: 11, weight: .semibold))
                Text(lessonLabel(n)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .mojText(12.5, .medium, n.subjectId == nil ? Moj.inkSecondary : tint.text)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(n.subjectId == nil ? Moj.surfaceSoft : tint.soft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("الملاحظة مربوطة بهذا. اضغط تغيّره")
    }

    private var toolbar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                tool("textformat.size", "عنوان", on: editor.kind == .heading) { editor.setKind(.heading) }
                tool("bold", "عريض (⌘B)", on: editor.bold) { editor.toggleBold() }
                tool("highlighter", "تظليل", on: editor.highlight) { editor.toggleHighlight() }
                divider
                tool("list.bullet", "نقاط", on: editor.kind == .bullet) { editor.setKind(.bullet) }
                tool("checklist", "مهام تنشطب", on: editor.kind == .check) { editor.setKind(.check) }
                divider
                tool("camera.viewfinder", "لقطة للشاشة اللي قدامك", on: false) { Task { await takeShot() } }
                tool("scribble.variable", "رسم", on: false) { sketching = true }
            }
            .padding(3)
        }
        .scrollIndicators(.never)
        .background(Capsule().fill(Moj.surfaceSoft))
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var divider: some View { Rectangle().fill(Moj.line).frame(width: 1, height: 18).padding(.horizontal, 3) }

    private func tool(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13.5, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Moj.tealText : Moj.inkSecondary)
                .frame(width: 32, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Moj.mint : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale(scale: 0.9))
        .help(label)
        .accessibilityLabel(label)
        .animation(Motion.out(0.2), value: on)
    }

    // MARK: - أفعال

    private func newNote() {
        query = ""
        let n = store.create(lessonKey: scope == .all ? nil : lesson?.key, subjectId: scope == .all ? nil : subjectId)
        if scope == .all, lesson != nil {
            // من «الكل» بعد نربطها بالدرس المفتوح، عشان تلقاها مكانها.
            store.update(n.id) { $0.lessonKey = lesson?.key; $0.subjectId = lesson?.subject.id }
        }
        open(n.id)
    }

    private func open(_ id: String) {
        withAnimation(Motion.out(0.35)) { store.openId = id }
    }

    private func close() {
        // ملاحظة فاضية ما لها داعي تبقى.
        if let id = store.openId, let n = store.note(id), n.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           n.title.trimmingCharacters(in: .whitespaces).isEmpty, n.images.isEmpty {
            store.delete(id)
        }
        withAnimation(Motion.out(0.35)) { store.openId = nil }
    }

    private func add(image: NSImage) {
        guard let id = NotesStore.storeImage(image) else { NSSound.beep(); return }
        if store.note(store.openId) != nil, editor.textView != nil {
            editor.insertImage(id)
        } else {
            let n = store.create(lessonKey: lesson?.key, subjectId: subjectId)
            store.update(n.id) { $0.paras = [NotePara(runs: [NoteRun(img: id)]), NotePara()] }
            open(n.id)
        }
    }

    /// يصوّر النافذة اللي قدام الطالب (بدون الأدوات العائمة)، والموقع لو مفتوح.
    @MainActor private func takeShot() async {
        model.floatsHidden = true
        try? await Task.sleep(for: .milliseconds(120))
        defer { model.floatsHidden = false }
        guard let image = await ScreenShot.capture(model: model) else { NSSound.beep(); return }
        add(image: image)
        model.showToast("انحطت اللقطة في الملاحظة")
    }
}

// MARK: - الرسم

/// لوحة رسم بسيطة، والرسم ينحط صورة داخل الملاحظة.
struct SketchSheet: View {
    var done: (NSImage?) -> Void
    @State private var strokes: [Stroke] = []
    @State private var current: Stroke?
    @State private var pen = 0
    private let size = CGSize(width: 620, height: 380)

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("رسم").mojDisplay(18, .bold)
                Spacer()
                ForEach(SketchInk.hexes.indices, id: \.self) { i in
                    Button { pen = i } label: {
                        Circle().fill(Color(nsColor: SketchInk.color(i))).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color(nsColor: SketchInk.color(i)), lineWidth: pen == i ? 2 : 0).padding(-4))
                            .frame(width: 30, height: 30).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Button { if !strokes.isEmpty { strokes.removeLast() } } label: {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 13)).frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Moj.muted).help("تراجع").disabled(strokes.isEmpty)
                Button { strokes = [] } label: {
                    Image(systemName: "trash").font(.system(size: 13)).frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Moj.muted).help("امسح الرسم").disabled(strokes.isEmpty)
            }
            Canvas { g, _ in
                for s in strokes + (current.map { [$0] } ?? []) {
                    var p = Path()
                    if let f = s.points.first { p.move(to: f) }
                    s.points.dropFirst().forEach { p.addLine(to: $0) }
                    g.stroke(p, with: .color(Color(nsColor: SketchInk.color(s.color))), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(width: size.width, height: size.height)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Moj.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if current == nil { current = Stroke(points: [], color: pen) }
                    current?.points.append(v.location)
                }
                .onEnded { _ in
                    if let c = current { strokes.append(c) }
                    current = nil
                })
            .environment(\.layoutDirection, .leftToRight)
            HStack {
                Button("إلغاء") { done(nil) }.buttonStyle(.moj(.outline, size: 14, height: 40)).keyboardShortcut(.cancelAction)
                Spacer()
                Button("حط الرسم في الملاحظة") { done(SketchInk.render(strokes, canvas: size)) }
                    .buttonStyle(.moj(.primary, size: 14, height: 40))
                    .disabled(strokes.isEmpty)
            }
        }
        .padding(20)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

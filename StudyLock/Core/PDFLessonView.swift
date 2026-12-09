import SwiftUI
import PDFKit
import Observation

/// PDFView بدون مخارج: الروابط ما تفتح، والزر اليمين قائمة مخصصة (بدون Look Up وServices ومشاركة).
final class LockedPDFView: PDFView {
    weak var controller: PDFController?

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle: "نسخ", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        m.addItem(.separator())
        let zi = NSMenuItem(title: "تكبير", action: #selector(zoomIn(_:)), keyEquivalent: "")
        zi.target = self
        m.addItem(zi)
        let zo = NSMenuItem(title: "تصغير", action: #selector(zoomOut(_:)), keyEquivalent: "")
        zo.target = self
        m.addItem(zo)
        return m
    }

    override func mouseDown(with event: NSEvent) {
        controller?.onActivity?()
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        controller?.onActivity?()
        super.scrollWheel(with: event)
    }
}

@MainActor
@Observable
final class PDFController {
    weak var view: LockedPDFView?
    var lesson: LessonDocument?
    var index = 0
    var searchText = ""
    var searchHits = 0
    var onPage: ((Int) -> Void)?
    var onActivity: (() -> Void)?

    var pageCount: Int { lesson?.document.pageCount ?? 0 }
    var printedLabel: String { label(index) }
    func label(_ i: Int) -> String { AR.digits(lesson?.printedLabels[safe: i] ?? String(i + 1)) }

    func go(_ i: Int) {
        guard let doc = lesson?.document, i >= 0, i < doc.pageCount, let page = doc.page(at: i) else { return }
        view?.go(to: page)
    }
    func next() { go(index + 1) }
    func prev() { go(index - 1) }
    func zoomIn() { view?.zoomIn(nil) }
    func zoomOut() { view?.zoomOut(nil) }
    func fitWidth() { view?.autoScales = true }

    func search() {
        guard let doc = lesson?.document, let view, !searchText.isEmpty else { searchHits = 0; view?.highlightedSelections = nil; return }
        let hits = doc.findString(searchText, withOptions: [.caseInsensitive, .diacriticInsensitive])
        searchHits = hits.count
        hits.forEach { $0.color = NSColor(hex: 0x7DD3C7, alpha: 0.6) }
        view.highlightedSelections = hits
        if let first = hits.first {
            view.setCurrentSelection(first, animate: false)
            view.go(to: first)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

struct PDFLessonView: NSViewRepresentable {
    let controller: PDFController
    let startIndex: Int

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeNSView(context: Context) -> LockedPDFView {
        let v = LockedPDFView()
        v.controller = controller
        v.delegate = context.coordinator
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.autoScales = true
        v.backgroundColor = .clear
        v.pageShadowsEnabled = true
        v.document = controller.lesson?.document
        controller.view = v
        if startIndex > 0, let p = v.document?.page(at: startIndex) { v.go(to: p) }
        context.coordinator.observe(v)
        Self.clearScrollBackground(v)
        return v
    }

    func updateNSView(_ v: LockedPDFView, context: Context) {
        if v.document !== controller.lesson?.document { v.document = controller.lesson?.document }
        Self.clearScrollBackground(v)
    }

    /// خلفية الـPDF شفافة حتى في الوضع الداكن، والسكرول يطفو فوق الصفحة.
    static func clearScrollBackground(_ v: PDFView) {
        DispatchQueue.main.async {
            guard let sv = v.documentView?.enclosingScrollView else { return }
            sv.drawsBackground = false
            sv.backgroundColor = .clear
            sv.contentView.drawsBackground = false
            sv.scrollerStyle = .overlay
        }
    }

    final class Coordinator: NSObject, PDFViewDelegate {
        let controller: PDFController
        private var token: Any?
        init(controller: PDFController) { self.controller = controller }

        func observe(_ v: PDFView) {
            token = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { [weak self] n in
                guard let self, let v = n.object as? PDFView, let page = v.currentPage, let doc = v.document else { return }
                let i = doc.index(for: page)
                MainActor.assumeIsolated {
                    self.controller.index = i
                    self.controller.onPage?(i)
                }
            }
        }

        deinit { if let token { NotificationCenter.default.removeObserver(token) } }

        // روابط داخل PDF ما تفتح أي شي برا التطبيق.
        func pdfViewWillClick(onLink sender: PDFView, with url: URL) {}
    }
}

import SwiftUI
import AppKit

// MARK: - مفاتيح التنسيق داخل النص

extension NSAttributedString.Key {
    static let noteKind = NSAttributedString.Key("moj.noteKind")
    static let noteDone = NSAttributedString.Key("moj.noteDone")
    static let noteMarker = NSAttributedString.Key("moj.noteMarker")
    static let noteBold = NSAttributedString.Key("moj.noteBold")
    static let noteHighlight = NSAttributedString.Key("moj.noteHighlight")
    static let noteImage = NSAttributedString.Key("moj.noteImage")
}

/// شكل النص في المحرر. الخطوط من MojFont مباشرة (Readex بوزنه الصحيح)، عشان كذا ما نحفظ RTF.
@MainActor
enum NoteStyle {
    static func dyn(_ l: UInt32, _ d: UInt32) -> NSColor { NSColor(name: nil) { $0.isDark ? NSColor(hex: d) : NSColor(hex: l) } }
    static let ink = dyn(0x0B2E33, 0xE6F2F0)
    static let muted = dyn(0x5E777B, 0x7A9592)
    static let teal = dyn(0x0B6B60, 0x5FD3C2)
    static let highlight = dyn(0xFBE7A1, 0x5C4B15)

    static var bodySize: CGFloat { (15.5 * MojFont.textScale).rounded() }

    static func font(_ k: NotePara.Kind, bold: Bool) -> NSFont {
        if k == .heading { return MojFont.nsFont(display: true, size: (19 * MojFont.textScale).rounded(), weight: .bold) }
        return MojFont.nsFont(display: false, size: bodySize, weight: bold ? .semibold : .regular)
    }

    static func paragraph(_ k: NotePara.Kind) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.baseWritingDirection = .rightToLeft
        p.alignment = .natural
        p.lineSpacing = 5
        switch k {
        case .heading:
            p.paragraphSpacingBefore = 10
            p.paragraphSpacing = 4
        case .bullet, .check:
            p.headIndent = 24
            p.paragraphSpacing = 4
        case .body:
            p.paragraphSpacing = 6
        }
        return p
    }

    /// الشكل الظاهر لقطعة نص.
    static func visual(_ k: NotePara.Kind, done: Bool, bold: Bool, highlight: Bool) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            .font: font(k, bold: bold),
            .foregroundColor: (k == .check && done) ? muted : ink,
            .paragraphStyle: paragraph(k),
        ]
        if highlight { a[.backgroundColor] = Self.highlight }
        if k == .check && done { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue; a[.strikethroughColor] = muted }
        return a
    }

    /// كل الصفات: الظاهرة + اللي نحفظ منها.
    static func attrs(_ k: NotePara.Kind, done: Bool = false, bold: Bool = false, highlight: Bool = false) -> [NSAttributedString.Key: Any] {
        var a = visual(k, done: done, bold: bold, highlight: highlight)
        a[.noteKind] = k.rawValue
        a[.noteDone] = done
        if bold { a[.noteBold] = true }
        if highlight { a[.noteHighlight] = true }
        return a
    }

    static func checkImage(_ done: Bool) -> NSImage {
        let name = done ? "checkmark.circle.fill" : "circle"
        let color: NSColor = done ? NSColor(hex: 0x0C7A6E) : muted
        let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium).applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: done ? "تم" : "ما تم")?.withSymbolConfiguration(cfg) ?? NSImage()
    }

    static let markerLength = 2

    /// بداية سطر النقطة أو المهمة: علامة + مسافة.
    static func marker(_ k: NotePara.Kind, done: Bool) -> NSAttributedString {
        var a = attrs(k, done: done)
        a.removeValue(forKey: .strikethroughStyle)
        a.removeValue(forKey: .strikethroughColor)
        a[.noteMarker] = true
        a[.foregroundColor] = teal
        let s = NSMutableAttributedString()
        if k == .check {
            let att = NSTextAttachment()
            att.image = checkImage(done)
            att.bounds = CGRect(x: 0, y: -3, width: 17, height: 17)
            let c = NSMutableAttributedString(attachment: att)
            c.addAttributes(a, range: NSRange(location: 0, length: c.length))
            s.append(c)
        } else {
            a[.font] = MojFont.nsFont(display: false, size: bodySize + 2, weight: .bold)
            s.append(NSAttributedString(string: "•", attributes: a))
        }
        s.append(NSAttributedString(string: " ", attributes: a))
        return s
    }

    static func fitted(_ size: CGSize, width: CGFloat) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let maxW = max(60, width - 10), maxH: CGFloat = 460
        let s = min(1, maxW / size.width, maxH / size.height)
        return CGRect(x: 0, y: 0, width: (size.width * s).rounded(), height: (size.height * s).rounded())
    }

    static func image(_ id: String, width: CGFloat) -> NSAttributedString {
        let att = NSTextAttachment()
        let img = NSImage(contentsOf: NotesStore.imageURL(id)) ?? NSImage(systemSymbolName: "photo", accessibilityDescription: nil) ?? NSImage()
        att.image = img
        att.bounds = fitted(img.size, width: width)
        let s = NSMutableAttributedString(attachment: att)
        var a = attrs(.body)
        a[.noteImage] = id
        s.addAttributes(a, range: NSRange(location: 0, length: s.length))
        return s
    }

    // MARK: من وإلى الشكل المحفوظ

    static func build(_ paras: [NotePara], width: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let list = paras.isEmpty ? [NotePara()] : paras
        for (i, p) in list.enumerated() {
            let done = p.done ?? false
            if p.k == .bullet || p.k == .check { out.append(marker(p.k, done: done)) }
            for r in p.runs {
                if let id = r.img { out.append(image(id, width: width)) }
                else if let t = r.t, !t.isEmpty {
                    out.append(NSAttributedString(string: t, attributes: attrs(p.k, done: done, bold: r.b ?? false, highlight: r.h ?? false)))
                }
            }
            if i < list.count - 1 { out.append(NSAttributedString(string: "\n", attributes: attrs(p.k, done: done))) }
        }
        return out
    }

    static func parse(_ s: NSAttributedString) -> [NotePara] {
        let ns = s.string as NSString
        var paras: [NotePara] = []
        var loc = 0
        repeat {
            let pr = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            var c = pr
            if c.length > 0, ns.character(at: NSMaxRange(c) - 1) == 10 { c.length -= 1 }
            var p = NotePara()
            if c.length > 0 {
                if let raw = s.attribute(.noteKind, at: c.location, effectiveRange: nil) as? String, let k = NotePara.Kind(rawValue: raw) { p.k = k }
                if p.k == .check { p.done = (s.attribute(.noteDone, at: c.location, effectiveRange: nil) as? Bool) ?? false }
                s.enumerateAttributes(in: c) { a, r, _ in
                    if a[.noteMarker] != nil { return }
                    if let id = a[.noteImage] as? String { p.runs.append(NoteRun(img: id)); return }
                    if a[.attachment] != nil { return }
                    let t = ns.substring(with: r).replacingOccurrences(of: "\u{FFFC}", with: "")
                    guard !t.isEmpty else { return }
                    let b = (a[.noteBold] as? Bool) == true, h = (a[.noteHighlight] as? Bool) == true
                    if let last = p.runs.last, last.img == nil, (last.b ?? false) == b, (last.h ?? false) == h {
                        p.runs[p.runs.count - 1].t = (last.t ?? "") + t
                    } else {
                        p.runs.append(NoteRun(t: t, b: b ? true : nil, h: h ? true : nil))
                    }
                }
            }
            paras.append(p)
            loc = NSMaxRange(pr)
        } while loc < ns.length
        if ns.length > 0, ns.character(at: ns.length - 1) == 10 { paras.append(NotePara()) }
        return paras
    }
}

// MARK: - المحرر

/// يوصل أزرار التنسيق (SwiftUI) بالمحرر (NSTextView)، ويعرض حالة التنسيق اللي عند المؤشر.
@MainActor @Observable
final class NoteEditorController {
    @ObservationIgnored weak var textView: NoteTextView?
    var kind: NotePara.Kind = .body
    var bold = false
    var highlight = false
    var isEmpty = true

    func toggleBold() { textView?.toggle(.noteBold); refocus() }
    func toggleHighlight() { textView?.toggle(.noteHighlight); refocus() }
    func setKind(_ k: NotePara.Kind) { textView?.setKind(k); refocus() }
    func insertImage(_ id: String) { textView?.insertImage(id); refocus() }
    func refocus() { if let tv = textView { tv.window?.makeFirstResponder(tv) } }
}

final class NoteTextView: NSTextView {
    var onEdited: (() -> Void)?
    var onState: (() -> Void)?
    var onOpenImage: ((String) -> Void)?
    var onPasteImage: ((NSImage) -> Void)?

    /// تعديلات من عندنا (ما نعيد ترتيب الأسطر وقتها).
    fileprivate var busy = false
    private var normalizing = false
    fileprivate var pending: NSRange?
    /// نوع السطر الفاضي اللي اختاره الطالب قبل ما يكتب فيه.
    private var emptyKind: (loc: Int, kind: NotePara.Kind)?
    private var lastWidth: CGFloat = 0

    private var ts: NSTextStorage { textStorage! }
    private var ns: NSString { string as NSString }

    // MARK: أسطر

    func paraRange(at loc: Int) -> NSRange { ns.paragraphRange(for: NSRange(location: min(max(0, loc), ns.length), length: 0)) }

    func content(_ pr: NSRange) -> NSRange {
        var c = pr
        if c.length > 0, ns.character(at: NSMaxRange(c) - 1) == 10 { c.length -= 1 }
        return c
    }

    func kind(of pr: NSRange) -> NotePara.Kind {
        let c = content(pr)
        if c.length > 0 {
            if let raw = ts.attribute(.noteKind, at: c.location, effectiveRange: nil) as? String, let k = NotePara.Kind(rawValue: raw) { return k }
            return .body
        }
        if let e = emptyKind, e.loc == c.location { return e.kind }
        return .body
    }

    func isDone(_ pr: NSRange) -> Bool {
        let c = content(pr)
        guard c.length > 0 else { return false }
        return (ts.attribute(.noteDone, at: c.location, effectiveRange: nil) as? Bool) ?? false
    }

    func markerLength(_ pr: NSRange) -> Int {
        let c = content(pr)
        var n = 0
        while n < c.length, ts.attribute(.noteMarker, at: c.location + n, effectiveRange: nil) != nil { n += 1 }
        return n
    }

    private func paragraphStarts(in r: NSRange) -> [Int] {
        var starts: [Int] = []
        var l = paraRange(at: r.location).location
        let end = min(NSMaxRange(r), ns.length)
        repeat {
            let pr = paraRange(at: l)
            starts.append(pr.location)
            l = NSMaxRange(pr)
        } while l < end && l < ns.length
        // المؤشر في سطر فاضي آخر الملف.
        if end == ns.length, ns.length > 0, ns.character(at: ns.length - 1) == 10, NSMaxRange(r) >= ns.length, starts.last != ns.length {
            starts.append(ns.length)
        }
        return starts
    }

    // MARK: تعديل

    /// يستبدل نص ويسجله في التراجع، ويعدّل المؤشر.
    private func replace(_ r: NSRange, _ s: NSAttributedString) {
        let sel = selectedRange()
        guard shouldChangeText(in: r, replacementString: s.string) else { return }
        ts.replaceCharacters(in: r, with: s)
        didChangeText()
        let delta = s.length - r.length
        var loc = sel.location
        if loc >= NSMaxRange(r) { loc += delta } else if loc > r.location { loc = r.location + s.length }
        setSelectedRange(NSRange(location: min(max(0, loc), ns.length), length: sel.location >= NSMaxRange(r) ? min(sel.length, ns.length - min(loc, ns.length)) : 0))
        if !normalizing { note(NSRange(location: r.location, length: s.length)) }
    }

    fileprivate func note(_ r: NSRange) {
        pending = pending.map { NSUnionRange($0, r) } ?? r
    }

    private func edit(_ body: () -> Void) {
        busy = true
        body()
        busy = false
        normalizePending()
        finish()
    }

    fileprivate func normalizePending() {
        guard var p = pending else { return }
        pending = nil
        p.location = min(p.location, ns.length)
        p.length = min(p.length, ns.length - p.location)
        busy = true; normalizing = true
        for s in paragraphStarts(in: p).reversed() { normalize(paraRange(at: s)) }
        busy = false; normalizing = false
    }

    fileprivate func finish() {
        fixTyping()
        onEdited?()
        onState?()
    }

    /// كل سطر: نوع واحد، وعلامة واحدة في أوله لو هو نقطة أو مهمة، وشكل موحّد.
    private func normalize(_ pr0: NSRange) {
        var pr = pr0
        let c = content(pr)
        guard c.length > 0 else { return }
        let k = kind(of: pr)
        let done = isDone(pr)
        let wantsMarker = k == .bullet || k == .check
        var markers: [NSRange] = []
        ts.enumerateAttribute(.noteMarker, in: c) { v, r, _ in if v != nil { markers.append(r) } }
        var ok = markers.isEmpty
        if wantsMarker, markers.count == 1, markers[0] == NSRange(location: c.location, length: NoteStyle.markerLength) {
            let first = ns.character(at: c.location)
            ok = (k == .check) == (first == 0xFFFC)
        } else if wantsMarker { ok = false }
        if !ok {
            for r in markers.reversed() { replace(r, NSAttributedString()) }
            if wantsMarker { replace(NSRange(location: pr.location, length: 0), NoteStyle.marker(k, done: done)) }
            pr = paraRange(at: pr.location)
        }
        restyle(pr, kind: k, done: done)
    }

    private func restyle(_ pr: NSRange, kind k: NotePara.Kind, done: Bool) {
        guard pr.length > 0 else { return }
        ts.addAttributes([.noteKind: k.rawValue, .noteDone: done, .paragraphStyle: NoteStyle.paragraph(k)], range: pr)
        ts.enumerateAttributes(in: pr) { a, r, _ in
            if a[.noteMarker] != nil || a[.attachment] != nil { return }
            let b = (a[.noteBold] as? Bool) == true, h = (a[.noteHighlight] as? Bool) == true
            ts.addAttributes(NoteStyle.visual(k, done: done, bold: b, highlight: h), range: r)
            if !h { ts.removeAttribute(.backgroundColor, range: r) }
            if !(k == .check && done) { ts.removeAttribute(.strikethroughStyle, range: r) }
        }
    }

    /// صفات الكتابة الجاية: من السطر اللي فيه المؤشر، بدون صفات العلامة أو الصورة.
    fileprivate func fixTyping() {
        let sel = selectedRange()
        let pr = paraRange(at: sel.location)
        let k = kind(of: pr)
        let done = k == .check && isDone(pr)
        let t = typingAttributes
        let empty = content(pr).length == 0
        let b = !empty && (t[.noteBold] as? Bool) == true
        let h = !empty && (t[.noteHighlight] as? Bool) == true
        let want = NoteStyle.attrs(k, done: done, bold: b, highlight: h)
        if NSDictionary(dictionary: t) != NSDictionary(dictionary: want) { typingAttributes = want }
    }

    // MARK: أوامر الأزرار

    func toggle(_ key: NSAttributedString.Key) {
        let sel = selectedRange()
        if sel.length == 0 {
            let on = !((typingAttributes[key] as? Bool) == true)
            let pr = paraRange(at: sel.location)
            let k = kind(of: pr)
            var b = (typingAttributes[.noteBold] as? Bool) == true, h = (typingAttributes[.noteHighlight] as? Bool) == true
            if key == .noteBold { b = on } else { h = on }
            typingAttributes = NoteStyle.attrs(k, done: k == .check && isDone(pr), bold: b, highlight: h)
            onState?()
            return
        }
        var all = true
        ts.enumerateAttributes(in: sel) { a, _, stop in
            if a[.noteMarker] != nil || a[.attachment] != nil { return }
            if (a[key] as? Bool) != true { all = false; stop.pointee = true }
        }
        edit {
            guard shouldChangeText(in: sel, replacementString: nil) else { return }
            if all { ts.removeAttribute(key, range: sel) } else { ts.addAttribute(key, value: true, range: sel) }
            didChangeText()
            note(sel)
        }
        if all { typingAttributes.removeValue(forKey: key) } else { typingAttributes[key] = true }
        onState?()
    }

    func setKind(_ k: NotePara.Kind) {
        let sel = selectedRange()
        let starts = paragraphStarts(in: sel)
        let target: NotePara.Kind = starts.allSatisfy({ kind(of: paraRange(at: $0)) == k }) ? .body : k
        edit {
            for s in starts.reversed() {
                var pr = paraRange(at: s)
                let ml = markerLength(pr)
                if ml > 0 { replace(NSRange(location: pr.location, length: ml), NSAttributedString()); pr = paraRange(at: s) }
                if content(pr).length > 0 {
                    if shouldChangeText(in: pr, replacementString: nil) {
                        ts.addAttributes([.noteKind: target.rawValue, .noteDone: false], range: pr)
                        didChangeText()
                    }
                }
                if target == .bullet || target == .check {
                    replace(NSRange(location: s, length: 0), NoteStyle.marker(target, done: false))
                    pr = paraRange(at: s)
                }
                if content(pr).length == 0 { emptyKind = (s, target) }
                note(paraRange(at: s))
            }
        }
    }

    func insertImage(_ id: String) {
        let sel = selectedRange()
        edit {
            let pr = paraRange(at: sel.location)
            let s = NSMutableAttributedString()
            if content(pr).length > 0 && sel.location > content(pr).location + markerLength(pr) {
                s.append(NSAttributedString(string: "\n", attributes: NoteStyle.attrs(.body)))
            }
            s.append(NoteStyle.image(id, width: textWidth))
            s.append(NSAttributedString(string: "\n", attributes: NoteStyle.attrs(.body)))
            replace(sel, s)
            setSelectedRange(NSRange(location: min(sel.location + s.length, ns.length), length: 0))
            emptyKind = nil
        }
        scrollRangeToVisible(selectedRange())
    }

    func toggleCheck(at i: Int) {
        let pr = paraRange(at: i)
        guard kind(of: pr) == .check else { return }
        let done = !isDone(pr)
        let sel = selectedRange()
        edit {
            guard shouldChangeText(in: pr, replacementString: nil) else { return }
            ts.addAttribute(.noteDone, value: done, range: pr)
            didChangeText()
            replace(NSRange(location: pr.location, length: markerLength(pr)), NoteStyle.marker(.check, done: done))
            note(paraRange(at: pr.location))
        }
        setSelectedRange(sel)
    }

    // MARK: Enter والحذف

    func handle(_ selector: Selector) -> Bool {
        let sel = selectedRange()
        guard sel.length == 0 else { return false }
        let pr = paraRange(at: sel.location)
        let k = kind(of: pr)
        let c = content(pr)
        let ml = markerLength(pr)
        switch selector {
        case #selector(insertNewline(_:)):
            if k == .bullet || k == .check {
                if c.length - ml == 0 { setKind(.body); return true }
                edit {
                    let s = NSMutableAttributedString(string: "\n", attributes: NoteStyle.attrs(k, done: isDone(pr)))
                    s.append(NoteStyle.marker(k, done: false))
                    replace(sel, s)
                    setSelectedRange(NSRange(location: sel.location + s.length, length: 0))
                }
                // السطر الجديد يبدأ بدون صح ولا تنسيق.
                typingAttributes = NoteStyle.attrs(k)
                return true
            }
            if k == .heading {
                edit {
                    replace(sel, NSAttributedString(string: "\n", attributes: NoteStyle.attrs(.heading)))
                    setSelectedRange(NSRange(location: sel.location + 1, length: 0))
                    emptyKind = nil
                }
                typingAttributes = NoteStyle.attrs(.body)
                return true
            }
            return false
        case #selector(deleteBackward(_:)):
            if ml > 0, sel.location > c.location, sel.location <= c.location + ml { setKind(.body); return true }
            if c.length == 0, k != .body { emptyKind = nil; fixTyping(); onState?(); return true }
            return false
        default:
            return false
        }
    }

    /// المؤشر ما يوقف داخل العلامة.
    func adjust(_ old: NSRange, _ new: NSRange) -> NSRange {
        guard new.length == 0, new.location <= ns.length else { return new }
        let pr = paraRange(at: new.location)
        let ml = markerLength(pr)
        guard ml > 0 else { return new }
        let c = content(pr)
        guard new.location >= c.location, new.location < c.location + ml else { return new }
        if old.length == 0, old.location == c.location + ml, new.location < old.location, c.location > 0 {
            return NSRange(location: c.location - 1, length: 0)
        }
        return NSRange(location: c.location + ml, length: 0)
    }

    // MARK: الماوس واللصق

    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if let i = charIndex(at: p) {
            if ts.attribute(.noteMarker, at: i, effectiveRange: nil) != nil, ns.character(at: i) == 0xFFFC {
                toggleCheck(at: i)
                return
            }
            if e.clickCount == 2, let id = ts.attribute(.noteImage, at: i, effectiveRange: nil) as? String {
                onOpenImage?(id)
                return
            }
        }
        super.mouseDown(with: e)
    }

    private func charIndex(at p: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, ns.length > 0 else { return nil }
        let pt = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        var frac: CGFloat = 0
        let g = lm.glyphIndex(for: pt, in: tc, fractionOfDistanceThroughGlyph: &frac)
        guard g < lm.numberOfGlyphs else { return nil }
        let r = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        guard r.insetBy(dx: -3, dy: -2).contains(pt) else { return nil }
        let i = lm.characterIndexForGlyph(at: g)
        return i < ns.length ? i : nil
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        if pb.string(forType: .string) == nil, let img = NSImage(pasteboard: pb) {
            onPasteImage?(img)
            return
        }
        pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if window?.firstResponder === self, f == .command, e.charactersIgnoringModifiers?.lowercased() == "b" {
            toggle(.noteBold)
            return true
        }
        return super.performKeyEquivalent(with: e)
    }

    // MARK: الصور على قد العرض

    var textWidth: CGFloat { (textContainer?.size.width ?? bounds.width) - (textContainer?.lineFragmentPadding ?? 5) * 2 }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if abs(newSize.width - lastWidth) > 1 {
            lastWidth = newSize.width
            fitImages()
        }
    }

    func fitImages() {
        guard let lm = layoutManager, ns.length > 0 else { return }
        let w = textWidth
        ts.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ns.length)) { v, r, _ in
            guard let att = v as? NSTextAttachment, ts.attribute(.noteImage, at: r.location, effectiveRange: nil) != nil, let img = att.image else { return }
            let b = NoteStyle.fitted(img.size, width: w)
            if att.bounds != b {
                att.bounds = b
                lm.invalidateLayout(forCharacterRange: r, actualCharacterRange: nil)
            }
        }
    }
}

struct NoteEditor: NSViewRepresentable {
    let noteId: String
    let controller: NoteEditorController
    var onOpenImage: (String) -> Void
    var onPasteImage: (NSImage) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let tv = NoteTextView(usingTextLayoutManager: false)
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.usesFontPanel = false
        tv.baseWritingDirection = .rightToLeft
        tv.alignment = .natural
        tv.insertionPointColor = NoteStyle.teal
        tv.selectedTextAttributes = [.backgroundColor: NSColor(hex: 0x0E9384, alpha: 0.22)]
        tv.textContainerInset = NSSize(width: 12, height: 14)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude)
        if #available(macOS 15.0, *) { tv.writingToolsBehavior = .none }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.documentView = tv

        let c = context.coordinator
        c.attach(tv)
        c.load(noteId)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.noteId != noteId { c.load(noteId) }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.flush()
        if let m = coordinator.monitor { NSEvent.removeMonitor(m) }
        coordinator.monitor = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditor
        var noteId: String?
        weak var tv: NoteTextView?
        var monitor: Any?
        private var saveWork: DispatchWorkItem?

        init(parent: NoteEditor) { self.parent = parent }

        func attach(_ tv: NoteTextView) {
            self.tv = tv
            tv.delegate = self
            parent.controller.textView = tv
            tv.onEdited = { [weak self] in self?.scheduleSave() }
            tv.onState = { [weak self] in self?.publishState() }
            tv.onOpenImage = { [weak self] id in self?.parent.onOpenImage(id) }
            tv.onPasteImage = { [weak self] img in self?.parent.onPasteImage(img) }
            // أزرار الصفحة (الأسهم والمسافة) ما تاخذ الكتابة من المحرر.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let tv = self?.tv, tv.window?.firstResponder === tv else { return e }
                let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if f.contains(.command) || f.contains(.control) { return e }
                if [123, 124, 125, 126, 49, 36, 76, 48, 51, 117].contains(e.keyCode) {
                    tv.keyDown(with: e)
                    return nil
                }
                return e
            }
        }

        func load(_ id: String) {
            flush()
            noteId = id
            guard let tv else { return }
            let paras = NotesStore.shared.note(id)?.paras ?? [NotePara()]
            tv.busy = true
            tv.textStorage?.setAttributedString(NoteStyle.build(paras, width: max(200, tv.textWidth)))
            tv.busy = false
            tv.undoManager?.removeAllActions()
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.fixTyping()
            publishState()
            DispatchQueue.main.async { [weak tv] in
                tv?.fitImages()
                if let tv { tv.window?.makeFirstResponder(tv) }
            }
        }

        private func scheduleSave() {
            saveWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.flush() }
            saveWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
        }

        func flush() {
            saveWork?.cancel()
            saveWork = nil
            guard let id = noteId, let ts = tv?.textStorage else { return }
            let paras = NoteStyle.parse(ts)
            NotesStore.shared.update(id) { $0.paras = paras }
        }

        private func publishState() {
            guard let tv else { return }
            let c = parent.controller
            let sel = tv.selectedRange()
            let pr = tv.paraRange(at: sel.location)
            let k = tv.kind(of: pr)
            var b = (tv.typingAttributes[.noteBold] as? Bool) == true
            var h = (tv.typingAttributes[.noteHighlight] as? Bool) == true
            if sel.length > 0, let ts = tv.textStorage {
                b = true; h = true
                ts.enumerateAttributes(in: sel) { a, _, _ in
                    if a[.noteMarker] != nil || a[.attachment] != nil { return }
                    if (a[.noteBold] as? Bool) != true { b = false }
                    if (a[.noteHighlight] as? Bool) != true { h = false }
                }
            }
            if c.kind != k { c.kind = k }
            if c.bold != b { c.bold = b }
            if c.highlight != h { c.highlight = h }
            let empty = (tv.string as NSString).length == 0
            if c.isEmpty != empty { c.isEmpty = empty }
        }

        // MARK: NSTextViewDelegate

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            guard let tv, !tv.busy else { return true }
            tv.note(NSRange(location: affectedCharRange.location, length: (replacementString as NSString?)?.length ?? affectedCharRange.length))
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let tv, !tv.busy else { return }
            if tv.hasMarkedText() { scheduleSave(); return }
            tv.normalizePending()
            tv.finish()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            tv?.handle(commandSelector) ?? false
        }

        func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange) -> NSRange {
            tv?.adjust(old, new) ?? new
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv, !tv.busy else { return }
            tv.fixTyping()
            publishState()
        }
    }
}

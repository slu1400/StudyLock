import SwiftUI
import WebKit
import Observation

/// متصفح الشروحات: قائمة نطاقات للتنقل، وقائمة للموارد، وكل شي غيرها مقفول.
@MainActor
@Observable
final class WebGate: NSObject {
    let navigationDomains: [String]
    let resourceDomains: [String]
    let openSiteDomains: [String]
    var canGoBack = false
    var canGoForward = false
    var currentHost = ""
    var blockedHost: String?
    weak var webView: WKWebView?
    var onVideoActivity: (() -> Void)?
    /// الفيديو (أو أي عنصر) طالب ملء الشاشة: يملا مساحة المتصفح كلها.
    var pageFullscreen = false

    /// يطلع من ملء الشاشة (من زر أو من وضع التركيز).
    func exitPageFullscreen() {
        webView?.evaluateJavaScript("window.__slfsExitAll && window.__slfsExitAll()")
    }

    init(navigationDomains: [String], resourceDomains: [String], openSiteDomains: [String] = []) {
        self.navigationDomains = navigationDomains.map { $0.lowercased() }
        self.resourceDomains = resourceDomains.map { $0.lowercased() }
        self.openSiteDomains = openSiteDomains.map { $0.lowercased() }
    }

    /// الصفحة الحالية في موقع شرح موثوق (موارده كلها مفتوحة)؟
    func isOpenSite(_ url: URL?) -> Bool {
        guard let h = url?.host else { return false }
        return Self.matches(h, openSiteDomains)
    }

    static func matches(_ host: String, _ domains: [String]) -> Bool {
        let h = host.lowercased()
        return domains.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    func isAllowedNavigation(_ url: URL) -> Bool {
        if ["about", "data", "blob"].contains(url.scheme ?? "") { return true }
        guard url.scheme == "https" || url.scheme == "http", let host = url.host else { return false }
        return Self.matches(host, navigationDomains)
    }

    /// قواعد WKContentRuleList: امنع كل شي، ثم اسمح بنطاقات التنقل والموارد.
    var ruleListJSON: String {
        func esc(_ d: String) -> String { d.replacingOccurrences(of: ".", with: "\\\\.") }
        var rules = [#"{"trigger":{"url-filter":".*"},"action":{"type":"block"}}"#,
                     #"{"trigger":{"url-filter":"^(data|blob|about):"},"action":{"type":"ignore-previous-rules"}}"#]
        for d in Set(navigationDomains + resourceDomains) {
            rules.append(#"{"trigger":{"url-filter":"^https?://([^/:]+\\.)?"# + esc(d) + #"[:/]"},"action":{"type":"ignore-previous-rules"}}"#)
        }
        // في مواقع الشرح الموثوقة: الفيديو والموارد من أي دومين أو IP.
        if !openSiteDomains.isEmpty {
            let doms = openSiteDomains.map { "\"*\($0)\"" }.joined(separator: ",")
            rules.append(#"{"trigger":{"url-filter":".*","if-domain":["# + doms + #"]},"action":{"type":"ignore-previous-rules"}}"#)
        }
        return "[" + rules.joined(separator: ",") + "]"
    }

    /// ملء الشاشة داخل الصفحة: نافذة القفل فوق كل شي، فملء الشاشة الأصلي في WebKit يفتح تحتها وما يبين.
    /// بداله العنصر اللي يطلب ملء الشاشة يتمدد على كامل المتصفح، والإطار (iframe) اللي فيه يتمدد على صفحته، لين فوق.
    /// Esc أو زر المشغل يرجعه. ينحقن في كل الإطارات قبل سكربتات الصفحة.
    static let fullscreenScript = """
    (function(){
      if (window.__slfsInstalled) return; window.__slfsInstalled = true;
      var D = Document.prototype, E = Element.prototype, V = window.HTMLVideoElement && HTMLVideoElement.prototype;
      var fsEl = null, marked = [], styleAdded = false, isTop = (window === window.top);
      var CSS = '[data-slfs]{position:fixed!important;inset:0!important;top:0!important;left:0!important;right:0!important;bottom:0!important;' +
        'width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;min-width:0!important;min-height:0!important;' +
        'margin:0!important;padding:0!important;border:0!important;border-radius:0!important;transform:none!important;' +
        'z-index:2147483647!important;background:#000!important;box-sizing:border-box!important;}' +
        '[data-slfs] video, video[data-slfs]{object-fit:contain!important;}' +
        '[data-slfs-anc]{transform:none!important;filter:none!important;perspective:none!important;contain:none!important;' +
        'will-change:auto!important;z-index:2147483647!important;clip-path:none!important;mask:none!important;}' +
        'html[data-slfs-root],html[data-slfs-root] body{overflow:hidden!important;}';
      function addStyle(){
        if (styleAdded) return;
        var st = document.createElement('style'); st.textContent = CSS;
        (document.head || document.documentElement).appendChild(st); styleAdded = true;
      }
      function fire(el){
        ['fullscreenchange','webkitfullscreenchange'].forEach(function(t){
          try { (el && el.isConnected ? el : document).dispatchEvent(new Event(t, {bubbles:true})); } catch(e){}
        });
      }
      function native(kind){ try { window.webkit.messageHandlers.fullscreen.postMessage(kind); } catch(e){} }
      function mark(el){
        addStyle();
        el.setAttribute('data-slfs','');
        marked.push(el);
        for (var a = el.parentElement; a && a !== document.documentElement; a = a.parentElement) {
          a.setAttribute('data-slfs-anc',''); marked.push(a);
        }
        document.documentElement.setAttribute('data-slfs-root','');
      }
      function unmarkAll(){
        marked.forEach(function(m){ m.removeAttribute('data-slfs'); m.removeAttribute('data-slfs-anc'); });
        marked = []; document.documentElement.removeAttribute('data-slfs-root');
      }
      function up(kind){ if (isTop) native(kind); else try { window.parent.postMessage({__slfs:kind}, '*'); } catch(e){} }
      function enter(el){
        if (fsEl === el) return;
        if (fsEl) unmarkAll();
        fsEl = el; mark(el); fire(el); up('enter');
      }
      // يطلع من هنا ولين تحت (الإطارات اللي جوا).
      function exitDown(){
        if (!fsEl) return;
        var el = fsEl;
        if (el.tagName === 'IFRAME' || el.tagName === 'FRAME') { try { el.contentWindow.postMessage({__slfs:'exitdown'}, '*'); } catch(e){} }
        fsEl = null; unmarkAll(); fire(el);
      }
      function exitAll(){
        if (isTop) { var was = !!fsEl; exitDown(); if (was) native('exit'); }
        else try { window.top.postMessage({__slfs:'exitall'}, '*'); } catch(e){}
      }
      window.__slfsExitAll = exitAll;
      function request(){ enter(this); return Promise.resolve(); }
      function exitP(){ exitAll(); return Promise.resolve(); }
      function def(o, n, f){ if (!o) return; try { Object.defineProperty(o, n, {value:f, configurable:true, writable:true}); } catch(e){} }
      function get(o, n, f){ if (!o) return; try { Object.defineProperty(o, n, {get:f, configurable:true}); } catch(e){} }
      ['requestFullscreen','webkitRequestFullscreen','webkitRequestFullScreen'].forEach(function(n){ def(E, n, request); });
      ['exitFullscreen','webkitExitFullscreen','webkitCancelFullScreen'].forEach(function(n){ def(D, n, exitP); });
      ['fullscreenElement','webkitFullscreenElement','webkitCurrentFullScreenElement'].forEach(function(n){ get(D, n, function(){ return fsEl; }); });
      ['fullscreenEnabled','webkitFullscreenEnabled','webkitFullScreenKeyboardInputAllowed'].forEach(function(n){ get(D, n, function(){ return true; }); });
      ['fullscreen','webkitIsFullScreen'].forEach(function(n){ get(D, n, function(){ return !!fsEl; }); });
      if (V) {
        ['webkitEnterFullscreen','webkitEnterFullScreen'].forEach(function(n){ def(V, n, function(){ enter(this); }); });
        ['webkitExitFullscreen','webkitExitFullScreen'].forEach(function(n){ def(V, n, function(){ exitAll(); }); });
        get(V, 'webkitSupportsFullscreen', function(){ return true; });
        get(V, 'webkitDisplayingFullscreen', function(){ return fsEl === this; });
        get(V, 'webkitPresentationMode', function(){ return fsEl === this ? 'fullscreen' : 'inline'; });
        def(V, 'webkitSupportsPresentationMode', function(m){ return m !== 'picture-in-picture'; });
        def(V, 'webkitSetPresentationMode', function(m){ if (m === 'fullscreen') enter(this); else if (m === 'inline' && fsEl === this) exitAll(); });
      }
      window.addEventListener('message', function(ev){
        var d = ev.data; if (!d || typeof d !== 'object' || !d.__slfs) return;
        if (d.__slfs === 'exitall') { if (isTop) exitAll(); return; }
        if (d.__slfs === 'exitdown') { if (ev.source === window.parent) exitDown(); return; }
        var frames = document.querySelectorAll('iframe,frame'), fr = null;
        for (var i = 0; i < frames.length; i++) { if (frames[i].contentWindow === ev.source) { fr = frames[i]; break; } }
        if (!fr) return;
        if (d.__slfs === 'enter') enter(fr);
        else if (d.__slfs === 'exit' && fsEl === fr) { fsEl = null; unmarkAll(); fire(fr); up('exit'); }
      });
      window.addEventListener('keydown', function(ev){
        if (ev.key === 'Escape' && fsEl) { ev.preventDefault(); ev.stopPropagation(); exitAll(); }
      }, true);
    })();
    """

    /// يمنع Picture in Picture، ويبلّغ إن الفيديو شغال (نشاط).
    static let userScript = """
    (function(){
      function lock(v){ try { v.disablePictureInPicture = true; v.setAttribute('disablepictureinpicture',''); } catch(e){} }
      function scan(){ document.querySelectorAll('video').forEach(lock); }
      new MutationObserver(scan).observe(document.documentElement, {childList:true, subtree:true});
      scan();
      setInterval(function(){
        var playing = Array.prototype.some.call(document.querySelectorAll('video'), function(v){ return !v.paused && !v.ended; });
        if (playing && window.webkit && window.webkit.messageHandlers.activity) { window.webkit.messageHandlers.activity.postMessage('video'); }
      }, 15000);
    })();
    """
}

final class LockedWebView: WKWebView {
    /// الزر اليمين: رجوع وتقدم وتحديث ونسخ بس.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        let keep: Set<String> = ["WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward", "WKMenuItemIdentifierReload",
                                 "WKMenuItemIdentifierCopy", "WKMenuItemIdentifierPaste", "WKMenuItemIdentifierCut"]
        for item in menu.items.reversed() {
            if let id = item.identifier?.rawValue, keep.contains(id) { continue }
            if item.isSeparatorItem { continue }
            menu.removeItem(item)
        }
        while menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        super.willOpenMenu(menu, with: event)
    }
}

/// المتصفحات تبقى عايشة طول ما التطبيق شغال: تغيير الدرس أو التبديل بين الملف والشرح أو فتح ChatGPT
/// ما يرجعك للصفحة الأم. لكل مكان متصفحين: الشرح ("site") وChatGPT ("chat"). آخر صفحة تنحفظ للتشغيل الجاي.
@MainActor
@Observable
final class WebPool {
    static let shared = WebPool()
    static let chatURL = URL(string: "https://chatgpt.com")!

    /// الأماكن اللي معروض فيها ChatGPT بدال الشرح (مثل "main" أو "screen.1").
    private(set) var chatScopes: Set<String> = []
    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var pending: [String: URL] = [:]

    final class Entry {
        let view: LockedWebView
        let coordinator: WebGateView.GateCoordinator
        var urlObservation: NSKeyValueObservation?
        init(view: LockedWebView, coordinator: WebGateView.GateCoordinator) { self.view = view; self.coordinator = coordinator }
    }

    static func key(_ scope: String, chat: Bool) -> String { scope + (chat ? ".chat" : ".site") }

    func showsChat(_ scope: String) -> Bool { chatScopes.contains(scope) }

    func setChat(_ on: Bool, scope: String) {
        if on { chatScopes.insert(scope) } else { chatScopes.remove(scope) }
    }

    /// يفتح رابط في متصفح معيّن (ينشئه لو ما انفتح لسا).
    func open(_ url: URL, scope: String, chat: Bool) {
        setChat(chat, scope: scope)
        let k = Self.key(scope, chat: chat)
        if let e = entries[k] { e.view.load(URLRequest(url: url)) } else { pending[k] = url }
    }

    private static func savedKey(_ k: String) -> String { "webLast.\(k)" }

    func entry(key k: String, gate: WebGate, startURL: URL?) -> Entry {
        if let e = entries[k] { return e }
        let coordinator = WebGateView.GateCoordinator(gate: gate)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // تسجيل الدخول ينحفظ
        // ملء الشاشة الأصلي ينفتح تحت نافذة القفل، فنستخدم بداله fullscreenScript.
        config.preferences.isElementFullscreenEnabled = false
        config.mediaTypesRequiringUserActionForPlayback = []
        // المتصفح يعرّف نفسه كـ Safari: بعض مشغلات الفيديو ما تعرف WKWebView وتختار صيغة ما تشتغل («صيغة الفيديو غير مدعومة»).
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: WebGate.fullscreenScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: WebGate.userScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        ucc.add(coordinator, name: "activity")
        ucc.add(coordinator, name: "fullscreen")
        config.userContentController = ucc
        let wv = LockedWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = coordinator
        wv.uiDelegate = coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = false
        wv.autoresizingMask = [.width, .height]
        let e = Entry(view: wv, coordinator: coordinator)
        // آخر صفحة (حتى لو الموقع يغيّر الرابط بدون تحميل) تنحفظ.
        e.urlObservation = wv.observe(\.url, options: [.new]) { wv, _ in
            MainActor.assumeIsolated {
                guard let u = wv.url, u.scheme == "https" || u.scheme == "http" else { return }
                UserDefaults.standard.set(u.absoluteString, forKey: Self.savedKey(k))
            }
        }
        entries[k] = e
        let saved = UserDefaults.standard.string(forKey: Self.savedKey(k)).flatMap(URL.init(string:))
        let first = pending.removeValue(forKey: k) ?? saved ?? startURL
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "studylock-gate", encodedContentRuleList: gate.ruleListJSON) { list, _ in
            MainActor.assumeIsolated {
                if let list { ucc.add(list) }
                let g = coordinator.gate
                if let first, g.isAllowedNavigation(first) { wv.load(URLRequest(url: first)) }
                else if let startURL, g.isAllowedNavigation(startURL) { wv.load(URLRequest(url: startURL)) }
            }
        }
        return e
    }
}

/// يعرض متصفح من WebPool. المتصفح نفسه ما ينبني من جديد، بس ينتقل للمكان الجديد.
struct WebGateView: NSViewRepresentable {
    let gate: WebGate
    /// مثل "main" للنافذة الرئيسية أو "screen.<id>" للشاشات الثانية.
    let scope: String
    let chat: Bool
    let startURL: URL?

    func makeNSView(context: Context) -> NSView {
        let host = NSView()
        attach(to: host)
        return host
    }

    func updateNSView(_ host: NSView, context: Context) { attach(to: host) }

    static func dismantleNSView(_ host: NSView, coordinator: Void) {
        // ما نشيله لو صار في مكان ثاني.
        for v in host.subviews where v is LockedWebView { v.removeFromSuperview() }
    }

    private func attach(to host: NSView) {
        let pool = WebPool.shared
        let e = pool.entry(key: WebPool.key(scope, chat: chat), gate: gate, startURL: chat ? WebPool.chatURL : startURL)
        e.coordinator.bind(gate, view: e.view)
        guard e.view.superview !== host else { return }
        for v in host.subviews where v is LockedWebView { v.removeFromSuperview() }
        e.view.removeFromSuperview()
        e.view.frame = host.bounds
        e.view.autoresizingMask = [.width, .height]
        host.addSubview(e.view)
    }

    @MainActor
    final class GateCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private(set) var gate: WebGate
        private var fullscreen = false
        init(gate: WebGate) { self.gate = gate }

        /// يربط المتصفح بـ WebGate الحالي (ينعاد إنشاؤه مع كل درس).
        func bind(_ g: WebGate, view: WKWebView) {
            gate = g
            if g.webView !== view { g.webView = view }
            refresh(view)
            if g.pageFullscreen != fullscreen { g.pageFullscreen = fullscreen }
        }

        private func refresh(_ wv: WKWebView) {
            guard gate.webView === wv else { return }
            if gate.canGoBack != wv.canGoBack { gate.canGoBack = wv.canGoBack }
            if gate.canGoForward != wv.canGoForward { gate.canGoForward = wv.canGoForward }
            let h = wv.url?.host ?? ""
            if gate.currentHost != h { gate.currentHost = h }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            if action.shouldPerformDownload { return decisionHandler(.cancel) }
            // الإطارات الفرعية (مثل مشغل الفيديو) تمشي على قواعد الموارد.
            if action.targetFrame?.isMainFrame == false {
                var ok = gate.isAllowedNavigation(url) || (url.host.map { WebGate.matches($0, gate.resourceDomains) } ?? false)
                // موقع شرح موثوق: مشغل الفيديو يجي من أي مكان، بس الضغط على روابط داخله ما يفتح مواقع ثانية.
                if !ok, gate.isOpenSite(webView.url), action.navigationType != .linkActivated { ok = true }
                return decisionHandler(ok ? .allow : .cancel)
            }
            if gate.isAllowedNavigation(url) {
                if gate.webView === webView { gate.blockedHost = nil }
                decisionHandler(.allow)
            } else {
                if gate.webView === webView { gate.blockedHost = url.host }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // التحميلات مقفلة.
            decisionHandler(response.canShowMIMEType ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { refresh(webView) }
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            refresh(webView)
            // صفحة جديدة: ملء الشاشة القديم راح معها.
            setFullscreen(false, webView)
        }

        // الروابط اللي تفتح نافذة جديدة تفتح في نفس المكان.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, gate.isAllowedNavigation(url) { webView.load(URLRequest(url: url)) }
            return nil
        }

        private func setFullscreen(_ on: Bool, _ wv: WKWebView?) {
            fullscreen = on
            if gate.webView === wv, gate.pageFullscreen != on { gate.pageFullscreen = on }
        }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "fullscreen":
                guard message.frameInfo.isMainFrame, let kind = message.body as? String else { return }
                setFullscreen(kind == "enter", message.webView)
            default:
                gate.onVideoActivity?()
            }
        }
    }
}

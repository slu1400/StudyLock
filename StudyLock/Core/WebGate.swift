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

    /// نفس حكم قواعد المحتوى على أي رابط (للسجل).
    func ruleDecision(_ url: URL) -> String {
        if ["about", "data", "blob"].contains(url.scheme ?? "") { return "ALLOW" }
        guard url.scheme == "https" || url.scheme == "http", let host = url.host else { return "BLOCK" }
        return Self.matches(host, navigationDomains + resourceDomains) ? "ALLOW" : "BLOCK"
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

    /// الباس كي (WebAuthn) ما يشتغل في متصفح داخل تطبيق: أبل تقفله إلا لتطبيقات المتصفحات المعتمدة
    /// (صلاحية web-browser.public-key-credential) أو لتطبيق الموقع نفسه، والتطبيق موقّع محلياً بدون حساب مطوّر.
    /// فبدال ما يطلع خطأ ما يفهمه أحد، صفحات تسجيل الدخول في ChatGPT تعرض شريط يوضح الطريقة البديلة،
    /// ويصير أحمر لو الموقع حاول الباس كي وفشل.
    static let passkeyHintScript = """
    (function(){
      var h = location.hostname;
      if (!/(^|\\.)(openai\\.com|chatgpt\\.com)$/.test(h)) return;
      if (window.__slpkInstalled) return; window.__slpkInstalled = true;
      var bar = null, dismissed = false;
      function show(failed){
        if (dismissed) return;
        if (!document.body) { document.addEventListener('DOMContentLoaded', function(){ show(failed); }); return; }
        if (!bar) {
          bar = document.createElement('div');
          bar.dir = 'rtl';
          bar.style.cssText = 'position:fixed;top:12px;left:50%;transform:translateX(-50%);z-index:2147483647;max-width:560px;width:calc(100% - 32px);' +
            'box-sizing:border-box;padding:12px 40px 12px 16px;border-radius:14px;font:14px/1.6 -apple-system,system-ui,sans-serif;' +
            'box-shadow:0 6px 24px rgba(0,0,0,.18);text-align:right;';
          var x = document.createElement('button');
          x.textContent = '×';
          x.style.cssText = 'position:absolute;top:6px;right:8px;border:0;background:none;font-size:20px;line-height:1;cursor:pointer;color:inherit;opacity:.6;';
          x.onclick = function(){ dismissed = true; bar.remove(); };
          bar.appendChild(x);
          bar.appendChild(document.createElement('span'));
          document.body.appendChild(bar);
        }
        bar.style.background = failed ? '#FDECEC' : '#EAF6F3';
        bar.style.color = failed ? '#8A1F1F' : '#14524A';
        bar.lastChild.innerHTML = (failed ? '<b>الباس كي ما يشتغل داخل StudyLock.</b> ' : '<b>الباس كي ما يشتغل هنا.</b> ') +
          'أبل تسمح فيه للمتصفحات المعتمدة بس. اختر <b>Try another method</b> أو <b>Other ways to log in</b> ' +
          'وسجّل برمز يوصل إيميلك، أو بـ Apple أو Google. تسجّل مرة وحدة والدخول ينحفظ.';
      }
      var authPage = /(^|\\.)auth\\.openai\\.com$/.test(h) || /^\\/(auth|log-?in|sign-?up)/.test(location.pathname);
      if (authPage) show(false);
      var c = navigator.credentials;
      if (!c) return;
      ['get','create'].forEach(function(n){
        var orig = c[n]; if (typeof orig !== 'function') return;
        try {
          c[n] = function(opts){
            var p = orig.apply(c, arguments);
            var quiet = opts && opts.mediation === 'conditional';
            if (opts && opts.publicKey && !quiet && p && p.catch) {
              p.catch(function(){ show(true); });
            }
            return p;
          };
        } catch(e){}
      });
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
        ucc.addUserScript(WKUserScript(source: WebGate.passkeyHintScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        ucc.add(coordinator, name: "activity")
        ucc.add(coordinator, name: "fullscreen")
        ucc.addUserScript(WKUserScript(source: NetLog.userScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.add(coordinator, name: "netlog")
        NetLog.shared.start(gate: gate, startURL: startURL)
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
            let isMain = action.targetFrame?.isMainFrame != false
            func note(_ ok: Bool, _ why: String = "") {
                NetLog.shared.write(source: isMain ? "nav-main" : "nav-frame", decision: ok ? "ALLOW" : "BLOCK",
                                    url: url.absoluteString, type: "navigation:\(action.navigationType.rawValue)",
                                    status: "", extra: why)
            }
            if action.shouldPerformDownload { note(false, "download"); return decisionHandler(.cancel) }
            // الإطارات الفرعية (مثل مشغل الفيديو) تمشي على قواعد الموارد.
            if !isMain {
                var ok = gate.isAllowedNavigation(url) || (url.host.map { WebGate.matches($0, gate.resourceDomains) } ?? false)
                var why = ""
                // موقع شرح موثوق: مشغل الفيديو يجي من أي مكان، بس الضغط على روابط داخله ما يفتح مواقع ثانية.
                if !ok, gate.isOpenSite(webView.url), action.navigationType != .linkActivated { ok = true; why = "open-site" }
                note(ok, why)
                return decisionHandler(ok ? .allow : .cancel)
            }
            if gate.isAllowedNavigation(url) {
                note(true)
                if gate.webView === webView { gate.blockedHost = nil }
                decisionHandler(.allow)
            } else {
                note(false)
                if gate.webView === webView { gate.blockedHost = url.host }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // التحميلات مقفلة.
            let http = response.response as? HTTPURLResponse
            NetLog.shared.write(source: response.isForMainFrame ? "response-main" : "response-frame",
                                decision: response.canShowMIMEType ? "ALLOW" : "BLOCK",
                                url: response.response.url?.absoluteString ?? "", type: response.response.mimeType ?? "",
                                status: http.map { String($0.statusCode) } ?? "", extra: "")
            decisionHandler(response.canShowMIMEType ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let e = error as NSError
            NetLog.shared.write(source: "nav-fail", decision: "", url: (e.userInfo[NSURLErrorFailingURLStringErrorKey] as? String) ?? webView.url?.absoluteString ?? "",
                                type: "provisional", status: "\(e.domain) \(e.code)", extra: e.localizedDescription)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let e = error as NSError
            NetLog.shared.write(source: "nav-fail", decision: "", url: webView.url?.absoluteString ?? "",
                                type: "committed", status: "\(e.domain) \(e.code)", extra: e.localizedDescription)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            NetLog.shared.write(source: "crash", decision: "", url: webView.url?.absoluteString ?? "", type: "web-process-terminated", status: "", extra: "")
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
            if let url = action.request.url {
                NetLog.shared.write(source: "popup", decision: gate.isAllowedNavigation(url) ? "ALLOW" : "BLOCK",
                                    url: url.absoluteString, type: "new-window", status: "", extra: "")
                if gate.isAllowedNavigation(url) { webView.load(URLRequest(url: url)) }
            }
            return nil
        }

        private func setFullscreen(_ on: Bool, _ wv: WKWebView?) {
            fullscreen = on
            if gate.webView === wv, gate.pageFullscreen != on { gate.pageFullscreen = on }
        }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "netlog":
                guard let d = message.body as? [String: Any] else { return }
                func str(_ k: String) -> String { d[k].map { "\($0)" } ?? "" }
                let u = str("url")
                let decision = URL(string: u).map { gate.ruleDecision($0) } ?? "?"
                let frame = message.frameInfo.isMainFrame ? "main" : "frame"
                let extra = [str("error"), str("size").isEmpty ? "" : "bytes=" + str("size"), str("ms").isEmpty ? "" : "ms=" + str("ms"),
                             "in=" + (message.frameInfo.request.url?.absoluteString ?? "")].filter { !$0.isEmpty }.joined(separator: " ")
                NetLog.shared.write(source: "js-\(frame)-" + str("kind"), decision: decision, url: u, type: str("type"),
                                    status: str("status"), extra: extra)
            case "fullscreen":
                guard message.frameInfo.isMainFrame, let kind = message.body as? String else { return }
                setFullscreen(kind == "enter", message.webView)
            default:
                gate.onVideoActivity?()
            }
        }
    }
}

/// سجل كل طلبات النت في متصفح الشروحات (يلو وغيره)، في ملف نصي:
/// ~/Library/Logs/StudyLock/network-log.txt
/// كل سطر: الوقت، المصدر، حكم البوابة (ALLOW/BLOCK)، الحالة، النوع، النطاق، الرابط، تفاصيل.
final class NetLog: @unchecked Sendable {
    static let shared = NetLog()
    let fileURL: URL
    private let queue = DispatchQueue(label: "studylock.netlog")
    private var handle: FileHandle?
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    private init() {
        let fm = FileManager.default
        let dir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/StudyLock", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("network-log.txt")
        // ما نخليه يكبر بلا حد: فوق ٢٠ ميقا ينقل لملف قديم ويبدأ من جديد.
        if let size = (try? fm.attributesOfItem(atPath: fileURL.path))?[.size] as? Int, size > 20_000_000 {
            let old = dir.appendingPathComponent("network-log-old.txt")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: fileURL, to: old)
        }
        if !fm.fileExists(atPath: fileURL.path) {
            fm.createFile(atPath: fileURL.path, contents: Data("time\tsource\tgate\tstatus\ttype\thost\turl\textra\n".utf8))
        }
        handle = try? FileHandle(forWritingTo: fileURL)
        _ = try? handle?.seekToEnd()
    }

    @MainActor
    func start(gate: WebGate, startURL: URL?) {
        let v = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
        write(source: "session-start", decision: "", url: startURL?.absoluteString ?? "", type: "app \(v)", status: "",
              extra: "nav=[\(gate.navigationDomains.joined(separator: ","))] res=[\(gate.resourceDomains.joined(separator: ","))]")
    }

    func write(source: String, decision: String, url: String, type: String, status: String, extra: String) {
        let now = Date()
        let host = URL(string: url)?.host ?? ""
        func clean(_ s: String) -> String { s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }
        queue.async {
            let line = [self.formatter.string(from: now), source, decision, status, type, host, url, extra].map(clean).joined(separator: "\t") + "\n"
            try? self.handle?.write(contentsOf: Data(line.utf8))
        }
    }

    /// ينحقن في كل الإطارات من أول الصفحة: يسجل الموارد، fetch، XHR، أخطاء العناصر، أحداث الفيديو، ومخالفات CSP.
    static let userScript = """
    (function(){
      if (window.__slNetLog) return; window.__slNetLog = 1;
      var H = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.netlog;
      if (!H) return;
      function send(o){ try { H.postMessage(o); } catch(e){} }
      function abs(u){ try { return new URL(u, location.href).href; } catch(e){ return String(u); } }
      send({kind:'page', url: location.href, type: document.referrer ? ('referrer ' + document.referrer) : 'document'});
      try {
        new PerformanceObserver(function(list){
          list.getEntries().forEach(function(e){
            send({kind:'resource', url:e.name, type:e.initiatorType, status:(e.responseStatus||''), size:(e.transferSize||0), ms:Math.round(e.duration)});
          });
        }).observe({type:'resource', buffered:true});
      } catch(e){ send({kind:'note', url:location.href, error:'no PerformanceObserver: ' + e}); }
      if (window.fetch) {
        var of = window.fetch;
        window.fetch = function(input, init){
          var u = abs((typeof input === 'string') ? input : (input && input.url) || input);
          var m = (init && init.method) || (input && input.method) || 'GET';
          return of.apply(this, arguments).then(function(r){
            send({kind:'fetch', url:u, type:'fetch ' + m, status:r.status}); return r;
          }, function(err){
            send({kind:'fetch-fail', url:u, type:'fetch ' + m, error:String(err)}); throw err;
          });
        };
      }
      var XO = XMLHttpRequest.prototype.open, XS = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(m, u){ this.__slu = abs(u); this.__slm = m; return XO.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(){
        var x = this;
        try { x.addEventListener('loadend', function(){
          send({kind: x.status ? 'xhr' : 'xhr-fail', url:x.__slu, type:'xhr ' + x.__slm, status:x.status});
        }); } catch(e){}
        return XS.apply(this, arguments);
      };
      function mediaErr(v){ return (v && v.error) ? ('media error code ' + v.error.code + ' ' + (v.error.message||'')) : ''; }
      window.addEventListener('error', function(ev){
        var t = ev.target; if (!t || t === window || !t.tagName) return;
        send({kind:'element-error', url:abs(t.currentSrc || t.src || t.href || ''), type:t.tagName.toLowerCase(), error:mediaErr(t)});
      }, true);
      ['loadstart','loadedmetadata','playing','waiting','stalled','abort','error','emptied'].forEach(function(n){
        document.addEventListener(n, function(ev){
          var v = ev.target; if (!v || !v.tagName || !/^(VIDEO|AUDIO|SOURCE)$/.test(v.tagName)) return;
          send({kind:'media-' + n, url:abs(v.currentSrc || v.src || ''), type:v.tagName.toLowerCase(), error:mediaErr(v)});
        }, true);
      });
      document.addEventListener('securitypolicyviolation', function(e){
        send({kind:'csp', url:e.blockedURI, type:e.violatedDirective, error:'blocked by page CSP'});
      }, true);
    })();
    """
}

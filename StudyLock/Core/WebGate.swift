import SwiftUI
import WebKit
import Observation

/// متصفح الشروحات: قائمة نطاقات للتنقل، وقائمة للموارد، وكل شي غيرها مقفول.
@MainActor
@Observable
final class WebGate: NSObject {
    let navigationDomains: [String]
    let resourceDomains: [String]
    var canGoBack = false
    var canGoForward = false
    var currentHost = ""
    var blockedHost: String?
    weak var webView: WKWebView?
    var onVideoActivity: (() -> Void)?

    init(navigationDomains: [String], resourceDomains: [String]) {
        self.navigationDomains = navigationDomains.map { $0.lowercased() }
        self.resourceDomains = resourceDomains.map { $0.lowercased() }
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

    /// نفس حكم قواعد المحتوى على أي رابط (للسجل).
    func ruleDecision(_ url: URL) -> String {
        if ["about", "data", "blob"].contains(url.scheme ?? "") { return "ALLOW" }
        guard url.scheme == "https" || url.scheme == "http", let host = url.host else { return "BLOCK" }
        return Self.matches(host, navigationDomains + resourceDomains) ? "ALLOW" : "BLOCK"
    }

    /// قواعد WKContentRuleList: امنع كل شي، ثم اسمح بنطاقات التنقل والموارد.
    var ruleListJSON: String {
        func esc(_ d: String) -> String { d.replacingOccurrences(of: ".", with: "\\\\.") }
        var rules = [#"{"trigger":{"url-filter":".*"},"action":{"type":"block"}}"#,
                     #"{"trigger":{"url-filter":"^(data|blob|about):"},"action":{"type":"ignore-previous-rules"}}"#]
        for d in Set(navigationDomains + resourceDomains) {
            rules.append(#"{"trigger":{"url-filter":"^https?://([^/:]+\\.)?"# + esc(d) + #"[:/]"},"action":{"type":"ignore-previous-rules"}}"#)
        }
        return "[" + rules.joined(separator: ",") + "]"
    }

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

struct WebGateView: NSViewRepresentable {
    let gate: WebGate
    let startURL: URL?

    func makeCoordinator() -> Coordinator { Coordinator(gate: gate) }

    func makeNSView(context: Context) -> LockedWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // تسجيل الدخول ينحفظ
        config.preferences.isElementFullscreenEnabled = false
        config.mediaTypesRequiringUserActionForPlayback = []
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: WebGate.userScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        ucc.add(context.coordinator, name: "activity")
        ucc.addUserScript(WKUserScript(source: NetLog.userScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.add(context.coordinator, name: "netlog")
        NetLog.shared.start(gate: gate, startURL: startURL)
        config.userContentController = ucc
        let wv = LockedWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = false
        gate.webView = wv
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "studylock-gate", encodedContentRuleList: gate.ruleListJSON) { list, _ in
            if let list { ucc.add(list) }
            if let startURL, gate.isAllowedNavigation(startURL) { wv.load(URLRequest(url: startURL)) }
        }
        return wv
    }

    func updateNSView(_ v: LockedWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let gate: WebGate
        init(gate: WebGate) { self.gate = gate }

        private func refresh(_ wv: WKWebView) {
            gate.canGoBack = wv.canGoBack
            gate.canGoForward = wv.canGoForward
            gate.currentHost = wv.url?.host ?? ""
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
                let ok = gate.isAllowedNavigation(url) || (url.host.map { WebGate.matches($0, gate.resourceDomains) } ?? false)
                note(ok)
                return decisionHandler(ok ? .allow : .cancel)
            }
            if gate.isAllowedNavigation(url) {
                note(true)
                gate.blockedHost = nil
                decisionHandler(.allow)
            } else {
                note(false)
                gate.blockedHost = url.host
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
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { refresh(webView) }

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

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "netlog" {
                guard let d = message.body as? [String: Any] else { return }
                func str(_ k: String) -> String { d[k].map { "\($0)" } ?? "" }
                let u = str("url")
                let decision = URL(string: u).map { gate.ruleDecision($0) } ?? "?"
                let frame = message.frameInfo.isMainFrame ? "main" : "frame"
                let extra = [str("error"), str("size").isEmpty ? "" : "bytes=" + str("size"), str("ms").isEmpty ? "" : "ms=" + str("ms"),
                             "in=" + (message.frameInfo.request.url?.absoluteString ?? "")].filter { !$0.isEmpty }.joined(separator: " ")
                NetLog.shared.write(source: "js-\(frame)-" + str("kind"), decision: decision, url: u, type: str("type"),
                                    status: str("status"), extra: extra)
                return
            }
            gate.onVideoActivity?()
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

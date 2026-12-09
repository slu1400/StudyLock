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
            if action.shouldPerformDownload { return decisionHandler(.cancel) }
            // الإطارات الفرعية (مثل مشغل الفيديو) تمشي على قواعد الموارد.
            if action.targetFrame?.isMainFrame == false {
                let ok = gate.isAllowedNavigation(url) || (url.host.map { WebGate.matches($0, gate.resourceDomains) } ?? false)
                return decisionHandler(ok ? .allow : .cancel)
            }
            if gate.isAllowedNavigation(url) {
                gate.blockedHost = nil
                decisionHandler(.allow)
            } else {
                gate.blockedHost = url.host
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            // التحميلات مقفلة.
            decisionHandler(response.canShowMIMEType ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { refresh(webView) }
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { refresh(webView) }

        // الروابط اللي تفتح نافذة جديدة تفتح في نفس المكان.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, gate.isAllowedNavigation(url) { webView.load(URLRequest(url: url)) }
            return nil
        }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            gate.onVideoActivity?()
        }
    }
}

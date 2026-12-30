import SwiftUI
import WebKit

/** C2's own screens, which the laptop serves */
struct Screens: UIViewRepresentable {
    let laptop: Laptop
    let pass: Pass

    func makeCoordinator() -> Guide { Guide(laptop, pass) }
    func makeUIView(context: Context) -> WKWebView {
        let guide = context.coordinator
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()
        c.allowsInlineMediaPlayback = true
        c.userContentController.add(Ear(guide), name: "c2")
        let web = WKWebView(frame: .zero, configuration: c)
        web.navigationDelegate = guide
        web.isOpaque = false
        web.backgroundColor = .clear
        web.allowsLinkPreview = false
        // The page scrolls its own parts, and leaves room for the notch itself
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.isScrollEnabled = false
        guide.web = web
        guide.start()
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {
        if context.coordinator.retry != laptop.retry { context.coordinator.retry = laptop.retry; context.coordinator.load() }
    }
    static func dismantleUIView(_ web: WKWebView, coordinator: Guide) { coordinator.stop() }
}

/** The web view holds on to whoever listens, so it gets this and not the guide */
private final class Ear: NSObject, WKScriptMessageHandler {
    weak var guide: Guide?
    init(_ g: Guide) { guide = g }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        // A page in the preview can't speak for C2
        if m.frameInfo.isMainFrame, let body = m.body as? [String: String] { guide?.hear(body) }
    }
}

@MainActor final class Guide: NSObject, WKNavigationDelegate {
    private let laptop: Laptop, pass: Pass
    weak var web: WKWebView?
    var retry = 0
    private var again: Task<Void, Never>?
    init(_ l: Laptop, _ p: Pass) { laptop = l; pass = p; retry = l.retry }

    func start() {
        let https = pass.base.scheme == "https"
        var about: [HTTPCookiePropertyKey: Any] = [.name: "c2", .value: pass.key, .domain: pass.base.host() ?? "", .path: "/", .sameSitePolicy: HTTPCookieStringPolicy.sameSiteStrict.rawValue, HTTPCookiePropertyKey("HttpOnly"): "TRUE"]
        if https { about[.secure] = "TRUE" }
        Task {
            if let cookie = HTTPCookie(properties: about) { await web?.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) }
            load()
        }
    }
    func load() {
        again?.cancel()
        web?.load(URLRequest(url: pass.base.appending(path: "/"), cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 10))
    }
    func stop() { again?.cancel() }
    private func away() {
        laptop.showing = .away
        again?.cancel()
        again = Task { [weak self] in try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { self?.load() } }
    }

    func hear(_ m: [String: String]) {
        switch m["kind"] {
        case "ready", "back": laptop.showing = .screens
        case "lost": laptop.showing = .away // the page keeps trying, and says when it's back
        case "unpaired": laptop.forget("This phone isn't connected any more. Scan a new code.")
        case "link": if let u = m["text"].flatMap({ URL(string: $0) }), ["http", "https"].contains(u.scheme) { UIApplication.shared.open(u) }
        case "copy": UIPasteboard.general.string = m["text"]
        case "file": if let path = m["path"] { Task { await laptop.open(file: path) } }
        default: break
        }
    }

    // Only the laptop's own pages load here. A link anywhere else opens in Safari.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = a.request.url else { return .cancel }
        let ours = url.host() == pass.base.host() && url.port == pass.base.port && url.scheme == pass.base.scheme
        if ours { return a.targetFrame?.isMainFrame == false || url.path() == "/" ? .allow : .cancel }
        if url.absoluteString == "about:blank" || url.absoluteString == "about:srcdoc" { return .allow }
        if a.navigationType == .linkActivated, ["http", "https"].contains(url.scheme) { await UIApplication.shared.open(url) }
        return .cancel
    }
    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard r.isForMainFrame, let status = (r.response as? HTTPURLResponse)?.statusCode else { return .allow }
        if status == 401 { laptop.forget("This phone isn't connected any more. Scan a new code."); return .cancel }
        if status >= 400 { away(); return .cancel }
        return .allow
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        let e = e as NSError
        if e.code != NSURLErrorCancelled && !(e.domain == "WebKitErrorDomain" && e.code == 102) { away() }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { if (e as NSError).code != NSURLErrorCancelled { away() } }
    // iOS can stop the page to save memory while the app is away
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { laptop.showing = .opening; load() }
}

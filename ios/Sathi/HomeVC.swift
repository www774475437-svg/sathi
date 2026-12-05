// سطحي — سطح المكتب: الصفحة الرئيسية نفسها التي في الأندرويد والموقع (web/index.html)،
// تُعرض هنا وتتصل بالتطبيق عبر جسر صغير لفتح المواقع داخله.
import UIKit
import WebKit

final class HomeVC: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private var web: WKWebView!

    private let bridgeJS = """
    window.SathiApp = {
      open: function(n, u, d){ webkit.messageHandlers.sathi.postMessage({a:'open', name:String(n||''), url:String(u||''), desktop:!!d}); },
      close: function(u){ webkit.messageHandlers.sathi.postMessage({a:'close', url:String(u||'')}); },
      saved: function(){ webkit.messageHandlers.sathi.postMessage({a:'saved'}); },
      downloads: function(){ webkit.messageHandlers.sathi.postMessage({a:'downloads'}); },
      fetch: function(u){ webkit.messageHandlers.sathi.postMessage({a:'fetch', url:String(u||'')}); },
      native: 'ios'
    };
    """

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = appBg

        let cfg = WKWebViewConfiguration()
        cfg.userContentController.addUserScript(WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController.add(WeakHandler(self), name: "sathi")

        web = WKWebView(frame: view.bounds, configuration: cfg)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = appBg
        web.scrollView.backgroundColor = appBg
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.semanticContentAttribute = .unspecified
        view.addSubview(web)

        if let dir = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true) {
            web.loadFileURL(dir.appendingPathComponent("index.html"), allowingReadAccessTo: dir)
        }
    }

    func reload() {}

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let action = m["a"] as? String else { return }
        switch action {
        case "open":
            guard let s = m["url"] as? String, let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { return }
            let name = (m["name"] as? String) ?? (url.host ?? "موقع")
            RootVC.shared.open(Site(id: s, name: name, url: s, desktop: (m["desktop"] as? Bool) ?? false))
        case "close":
            if let s = m["url"] as? String { RootVC.shared.close(id: s) }
        case "saved", "downloads":
            let nav = UINavigationController(rootViewController: SavedVC(showFiles: action == "downloads"))
            nav.overrideUserInterfaceStyle = .dark
            present(nav, animated: true)
        case "fetch":
            guard let s = m["url"] as? String, let url = Store.normalize(s), url.host != "www.google.com" || s.contains("google.") else {
                RootVC.shared.toast("الصق رابطاً صحيحاً"); return
            }
            let nav = UINavigationController(rootViewController: MediaVC(link: url))
            nav.overrideUserInterfaceStyle = .dark
            present(nav, animated: true)
        default:
            break
        }
    }

    // روابط الصفحة الرئيسية الخارجية (مثل «تواصل مع المطوّر») تُفتح خارج التطبيق
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, url.isFileURL || url.scheme == "about" {
            decisionHandler(.allow)
        } else {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}

/// يمنع بقاء الصفحة في الذاكرة بسبب الجسر.
final class WeakHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

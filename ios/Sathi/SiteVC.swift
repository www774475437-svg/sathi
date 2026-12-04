// سطحي — صفحة الموقع: متصفح كامل بمحرك سفاري، مع صوت في الخلفية وتنزيل ومحفوظات.
import UIKit
import WebKit

private let mobileAppName = "Version/17.4 Mobile/15E148 Safari/604.1"
private let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

/// يجعل الصفحة تظن أنها ظاهرة دائماً، فلا توقف الفيديو عند إطفاء الشاشة أو الخروج من التطبيق.
private let keepAliveJS = """
(function(){try{
  var d=document;
  ['hidden','webkitHidden'].forEach(function(k){try{Object.defineProperty(d,k,{get:function(){return false},configurable:true})}catch(e){}});
  ['visibilityState','webkitVisibilityState'].forEach(function(k){try{Object.defineProperty(d,k,{get:function(){return 'visible'},configurable:true})}catch(e){}});
  ['visibilitychange','webkitvisibilitychange'].forEach(function(n){
    d.addEventListener(n,function(e){e.stopImmediatePropagation()},true);
    window.addEventListener(n,function(e){e.stopImmediatePropagation()},true);
  });
  window.__sathiMark=function(){
    window.__sathiEl=null;
    var m=d.querySelectorAll('video,audio');
    for(var i=0;i<m.length;i++){if(!m[i].paused&&!m[i].ended){window.__sathiEl=m[i];break}}
    window.__sathiAt=Date.now();
  };
  window.__sathiResume=function(){
    var el=window.__sathiEl;
    if(el&&el.paused&&!el.ended&&Date.now()-window.__sathiAt<8000){try{var p=el.play();if(p&&p.catch)p.catch(function(){})}catch(e){}}
  };
}catch(e){}})();
"""

final class SiteVC: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private(set) var site: Site
    private let startURL: URL?
    private var web: WKWebView!
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let bar = UIToolbar()
    private var backItem: UIBarButtonItem!
    private var forwardItem: UIBarButtonItem!
    private var moreItem: UIBarButtonItem!
    private var observers: [NSKeyValueObservation] = []

    init(site: Site, startURL: URL?) {
        self.site = site
        self.startURL = startURL
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = appBg

        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.allowsAirPlayForMediaPlayback = true
        cfg.applicationNameForUserAgent = mobileAppName
        cfg.userContentController.addUserScript(WKUserScript(source: keepAliveJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsLinkPreview = true
        web.isOpaque = false
        web.backgroundColor = appBg
        web.scrollView.backgroundColor = appBg
        web.customUserAgent = site.desktop ? desktopUA : nil
        web.translatesAutoresizingMaskIntoConstraints = false
        // المواقع نفسها تحدد اتجاهها، فلا نفرض عليها اليمين
        web.semanticContentAttribute = .unspecified
        view.addSubview(web)

        progress.trackTintColor = .clear
        progress.progressTintColor = appTint
        progress.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progress)

        bar.barStyle = .black
        bar.isTranslucent = false
        bar.barTintColor = appBg
        bar.tintColor = .white
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        let homeItem = UIBarButtonItem(image: UIImage(systemName: "square.grid.2x2.fill"), style: .plain, target: self, action: #selector(goHome))
        backItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), style: .plain, target: self, action: #selector(goBack))
        forwardItem = UIBarButtonItem(image: UIImage(systemName: "chevron.forward"), style: .plain, target: self, action: #selector(goForward))
        let reloadItem = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain, target: self, action: #selector(reloadPage))
        moreItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: buildMenu())
        func flex() -> UIBarButtonItem { UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil) }
        bar.items = [homeItem, flex(), backItem, flex(), forwardItem, flex(), reloadItem, flex(), moreItem]

        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: bar.topAnchor),
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        observers = [
            web.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                guard let self = self else { return }
                self.progress.isHidden = w.estimatedProgress >= 1
                self.progress.setProgress(Float(w.estimatedProgress), animated: true)
            },
            web.observe(\.canGoBack, options: [.initial, .new]) { [weak self] w, _ in self?.backItem.isEnabled = w.canGoBack },
            web.observe(\.canGoForward, options: [.initial, .new]) { [weak self] w, _ in self?.forwardItem.isEnabled = w.canGoForward },
        ]

        if let url = startURL ?? URL(string: site.url) { web.load(URLRequest(url: url)) }
    }

    // MARK: من الحاوية
    func apply(_ newSite: Site) { site = newSite }

    func load(_ url: URL) {
        loadViewIfNeeded()
        web.load(URLRequest(url: url))
    }

    func shutdown() {
        observers.removeAll()
        web?.stopLoading()
        web?.loadHTMLString("", baseURL: nil)
    }

    func markPlaying() { web?.evaluateJavaScript("window.__sathiMark&&window.__sathiMark()", completionHandler: nil) }
    func resumeIfMarked() { web?.evaluateJavaScript("window.__sathiResume&&window.__sathiResume()", completionHandler: nil) }

    // MARK: الأزرار
    @objc private func goHome() { RootVC.shared.showHome() }
    @objc private func goBack() { web.goBack() }
    @objc private func goForward() { web.goForward() }
    @objc private func reloadPage() {
        if web.url == nil, let u = URL(string: site.url) { web.load(URLRequest(url: u)) } else { web.reload() }
    }

    private func buildMenu() -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] done in
                guard let self = self else { done([]); return }
                done([
                    UIAction(title: "حفظ الصفحة في المحفوظات", image: UIImage(systemName: "bookmark")) { _ in self.saveBookmark() },
                    UIAction(title: "تنزيل هذا الملف داخل التطبيق", image: UIImage(systemName: "arrow.down.circle")) { _ in self.downloadCurrent() },
                    UIAction(title: "مشاركة الرابط", image: UIImage(systemName: "square.and.arrow.up")) { _ in self.shareLink() },
                    UIAction(title: self.site.desktop ? "عرض بوضع الجوال" : "عرض بوضع الكمبيوتر", image: UIImage(systemName: self.site.desktop ? "iphone" : "desktopcomputer")) { _ in self.toggleDesktop() },
                    UIAction(title: "الرجوع إلى أول الموقع", image: UIImage(systemName: "house")) { _ in
                        if let u = URL(string: self.site.url) { self.web.load(URLRequest(url: u)) }
                    },
                    UIAction(title: "فتح في سفاري", image: UIImage(systemName: "safari")) { _ in
                        if let u = self.web.url { UIApplication.shared.open(u) }
                    },
                ])
            },
        ])
    }

    private func saveBookmark() {
        guard let url = web.url else { return }
        var all = Store.bookmarks
        all.removeAll { $0.url == url.absoluteString }
        let title = (web.title?.isEmpty == false ? web.title! : site.name)
        all.insert(Bookmark(title: title, url: url.absoluteString, date: Date()), at: 0)
        Store.bookmarks = all
        RootVC.shared.toast("حُفظت في المحفوظات")
    }

    private func downloadCurrent() {
        guard let url = web.url, url.scheme?.hasPrefix("http") == true else { return }
        web.startDownload(using: URLRequest(url: url)) { [weak self] d in d.delegate = self }
    }

    private func shareLink() {
        guard let url = web.url else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.barButtonItem = moreItem
        present(vc, animated: true)
    }

    private func toggleDesktop() {
        site.desktop.toggle()
        Store.update(site)
        web.customUserAgent = site.desktop ? desktopUA : nil
        web.reload()
    }

    // MARK: التنقل
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        preferences.preferredContentMode = site.desktop ? .desktop : .mobile
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow, preferences); return
        }
        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow, preferences)
        } else {
            // روابط التطبيقات الأخرى (اتصال، بريد…) تُفتح فقط إذا ضغطها المستخدم بنفسه
            if navigationAction.navigationType == .linkActivated { UIApplication.shared.open(url) }
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.canShowMIMEType { decisionHandler(.download); return }
        if let r = navigationResponse.response as? HTTPURLResponse,
           let cd = r.value(forHTTPHeaderField: "Content-Disposition"), cd.lowercased().hasPrefix("attachment") {
            decisionHandler(.download); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.code == NSURLErrorCancelled || e.code == 102 { return }
        RootVC.shared.toast("تعذّر فتح الصفحة — تحقّق من الاتصال ثم اضغط زر التحديث")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: التنزيل
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        completionHandler(Store.uniqueDownloadURL(suggestedFilename))
        RootVC.shared.toast("بدأ التنزيل…")
    }

    func downloadDidFinish(_ download: WKDownload) {
        RootVC.shared.toast("تم الحفظ — تجده في المحفوظات ← التنزيلات")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        RootVC.shared.toast("تعذّر التنزيل")
    }

    // MARK: النوافذ والتنبيهات والأذونات
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "حسناً", style: .default) { _ in completionHandler() })
        showAlert(a) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "موافق", style: .default) { _ in completionHandler(true) })
        showAlert(a) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText }
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "موافق", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        showAlert(a) { completionHandler(nil) }
    }

    /// يعرض التنبيه إن أمكن، وإلا يُكمل حتى لا تتعطل الصفحة.
    private func showAlert(_ alert: UIAlertController, otherwise: () -> Void) {
        if view.window != nil, !view.isHidden, presentedViewController == nil {
            present(alert, animated: true)
        } else {
            otherwise()
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }
}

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

/// يُبقي الفيديو يشتغل في مكانه داخل الصفحة، ولا يكبر إلى الشاشة الكاملة إلا إذا ضغط المستخدم زر التكبير.
private let inlineVideoJS = """
(function(){try{
  var lastFs=0;
  function mark(e){
    var t=e.target, n=0;
    while(t&&t!==document&&n<6){
      var s=((t.className&&t.className.baseVal!==undefined?t.className.baseVal:t.className)||'')+' '+((t.getAttribute&&(t.getAttribute('aria-label')||''))||'');
      if(/fullscreen|full-screen|ملء الشاشة/i.test(s)){ lastFs=Date.now(); return }
      t=t.parentNode; n++;
    }
  }
  document.addEventListener('touchend',mark,true);
  document.addEventListener('click',mark,true);
  function fix(v){ try{ if(!v.hasAttribute('playsinline')){ v.setAttribute('playsinline',''); v.setAttribute('webkit-playsinline','') } }catch(e){} }
  var proto=HTMLVideoElement.prototype;
  var enter=proto.webkitEnterFullscreen;
  if(enter){
    proto.webkitEnterFullscreen=function(){ if(Date.now()-lastFs<1500) return enter.apply(this,arguments) };
    proto.webkitEnterFullScreen=proto.webkitEnterFullscreen;
  }
  var play=HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play=function(){ if(this.tagName==='VIDEO') fix(this); return play.apply(this,arguments) };
  var create=document.createElement;
  document.createElement=function(name){ var el=create.apply(this,arguments); if(String(name).toLowerCase()==='video') fix(el); return el };
  new MutationObserver(function(list){
    for(var i=0;i<list.length;i++){ var a=list[i].addedNodes; for(var j=0;j<a.length;j++){ var n=a[j]; if(n.nodeType!==1) continue;
      if(n.tagName==='VIDEO') fix(n); else if(n.querySelectorAll){ var vs=n.querySelectorAll('video'); for(var k=0;k<vs.length;k++) fix(vs[k]) } } }
  }).observe(document.documentElement,{childList:true,subtree:true});
}catch(e){}})();
"""

/// يجعل المواقع ترى الموقع الجغرافي واللغة على أنهما اليمن (صنعاء). لا يغيّر عنوان الإنترنت (IP).
private let yemenJS = """
(function(){try{
  var pos={coords:{latitude:15.3694,longitude:44.1910,accuracy:50,altitude:null,altitudeAccuracy:null,heading:null,speed:null},timestamp:Date.now()};
  var g=navigator.geolocation;
  if(g){
    g.getCurrentPosition=function(ok){ pos.timestamp=Date.now(); if(ok) setTimeout(function(){ok(pos)},50) };
    g.watchPosition=function(ok){ pos.timestamp=Date.now(); if(ok) setTimeout(function(){ok(pos)},50); return 1 };
    g.clearWatch=function(){};
  }
  try{Object.defineProperty(navigator,'language',{get:function(){return 'ar-YE'},configurable:true})}catch(e){}
  try{Object.defineProperty(navigator,'languages',{get:function(){return ['ar-YE','ar']},configurable:true})}catch(e){}
  var tz=Intl.DateTimeFormat.prototype.resolvedOptions;
  Intl.DateTimeFormat.prototype.resolvedOptions=function(){ var o=tz.apply(this,arguments); try{o.timeZone='Asia/Aden'}catch(e){} return o };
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
    private let topBar = UIView()
    private let titleLabel = UILabel()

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
        cfg.userContentController.addUserScript(WKUserScript(source: inlineVideoJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cfg.userContentController.addUserScript(WKUserScript(source: yemenJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if #available(iOS 15.4, *) { cfg.preferences.isElementFullscreenEnabled = true }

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

        // الشريط العلوي: خروج، اسم الصفحة، زر التنزيل
        topBar.backgroundColor = appBg
        topBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBar)
        let line = UIView(); line.backgroundColor = appLine; line.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(line)

        var exitCfg = UIButton.Configuration.filled()
        exitCfg.image = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))
        exitCfg.imagePadding = 6
        exitCfg.baseBackgroundColor = appSoft
        exitCfg.baseForegroundColor = appInk
        exitCfg.cornerStyle = .capsule
        exitCfg.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 13, bottom: 7, trailing: 13)
        exitCfg.attributedTitle = AttributedString("خروج", attributes: AttributeContainer([.font: appFont(15, bold: true)]))
        let exitBtn = UIButton(configuration: exitCfg)
        exitBtn.addTarget(self, action: #selector(goHome), for: .touchUpInside)

        titleLabel.font = appFont(16, bold: true)
        titleLabel.textColor = appInk
        titleLabel.textAlignment = .center
        titleLabel.text = site.name
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var dlCfg = UIButton.Configuration.filled()
        dlCfg.image = UIImage(systemName: "arrow.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold))
        dlCfg.baseBackgroundColor = .systemRed
        dlCfg.baseForegroundColor = .white
        dlCfg.cornerStyle = .capsule
        dlCfg.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 9, bottom: 8, trailing: 9)
        let dlBtn = UIButton(configuration: dlCfg)
        dlBtn.accessibilityLabel = "تنزيل ملفات هذه الصفحة"
        dlBtn.addTarget(self, action: #selector(scanPage), for: .touchUpInside)

        let top = UIStackView(arrangedSubviews: [exitBtn, titleLabel, dlBtn])
        top.axis = .horizontal; top.alignment = .center; top.spacing = 10
        top.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(top)

        backItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), style: .plain, target: self, action: #selector(goBack))
        forwardItem = UIBarButtonItem(image: UIImage(systemName: "chevron.forward"), style: .plain, target: self, action: #selector(goForward))
        let reloadItem = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain, target: self, action: #selector(reloadPage))
        let markItem = UIBarButtonItem(image: UIImage(systemName: "bookmark"), style: .plain, target: self, action: #selector(saveBookmarkTap))
        moreItem = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: buildMenu())
        func flex() -> UIBarButtonItem { UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil) }
        bar.items = [backItem, flex(), forwardItem, flex(), reloadItem, flex(), markItem, flex(), moreItem]
        bar.tintColor = appInk

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 46),
            top.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 12),
            top.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -12),
            top.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -6),
            top.heightAnchor.constraint(equalToConstant: 34),
            line.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 1),
            web.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: bar.topAnchor),
            progress.topAnchor.constraint(equalTo: topBar.bottomAnchor),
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
            web.observe(\.title, options: [.new]) { [weak self] w, _ in
                guard let self = self else { return }
                self.titleLabel.text = (w.title?.isEmpty == false) ? w.title : self.site.name
            },
            web.observe(\.canGoForward, options: [.initial, .new]) { [weak self] w, _ in self?.forwardItem.isEnabled = w.canGoForward },
        ]

        if let url = startURL ?? URL(string: site.url) { web.load(Self.request(url)) }
    }

    /// طلب الصفحة بلغة عربية يمنية، ومع يوتيوب نطلب محتوى اليمن.
    static func request(_ url: URL) -> URLRequest {
        var u = url
        if let h = url.host?.lowercased(), h.hasSuffix("youtube.com"), url.path == "/" || url.path.isEmpty,
           var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            var q = (c.queryItems ?? []).filter { !["gl", "persist_gl", "hl", "persist_hl"].contains($0.name) }
            q += [URLQueryItem(name: "gl", value: "YE"), URLQueryItem(name: "persist_gl", value: "1"),
                  URLQueryItem(name: "hl", value: "ar"), URLQueryItem(name: "persist_hl", value: "1")]
            c.queryItems = q
            u = c.url ?? url
        }
        var r = URLRequest(url: u)
        r.setValue("ar-YE,ar;q=0.9", forHTTPHeaderField: "Accept-Language")
        return r
    }

    // MARK: من الحاوية
    func apply(_ newSite: Site) { site = newSite }

    func load(_ url: URL) {
        loadViewIfNeeded()
        web.load(Self.request(url))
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

    @objc private func saveBookmarkTap() { saveBookmark() }

    /// الزر الأحمر: يعرض ما تتيحه هذه الصفحة من ملفات للتنزيل.
    @objc private func scanPage() {
        web.evaluateJavaScript(mediaScanJS) { [weak self] result, _ in
            guard let self = self else { return }
            let nav = UINavigationController(rootViewController: MediaVC(found: result as? String, page: self.web.url))
            nav.overrideUserInterfaceStyle = .dark
            self.present(nav, animated: true)
        }
    }

    private func buildMenu() -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] done in
                guard let self = self else { done([]); return }
                done([
                    UIAction(title: "تنزيل الملف المفتوح الآن", image: UIImage(systemName: "arrow.down.circle")) { _ in self.downloadCurrent() },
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

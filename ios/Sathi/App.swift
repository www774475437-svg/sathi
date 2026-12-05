// سطحي — سطح مكتب للمواقع داخل تطبيق واحد. تطوير: أبو عبد الرحمن الأثري
import UIKit
import AVFoundation
import CoreText

// ألوان «منتقيات الشعر»: ورق دافئ داكن وحبر طيني
let appBg = UIColor(red: 0x15/255, green: 0x13/255, blue: 0x0F/255, alpha: 1)
let appCard = UIColor(red: 0x20/255, green: 0x1D/255, blue: 0x18/255, alpha: 1)
let appLine = UIColor(red: 0x33/255, green: 0x2E/255, blue: 0x27/255, alpha: 1)
let appInk = UIColor(red: 0xED/255, green: 0xE6/255, blue: 0xDA/255, alpha: 1)
let appMuted = UIColor(red: 0xA3/255, green: 0x9A/255, blue: 0x8C/255, alpha: 1)
let appSoft = UIColor(red: 0x2C/255, green: 0x26/255, blue: 0x20/255, alpha: 1)
let appTint = UIColor(red: 0xD9/255, green: 0x95/255, blue: 0x6A/255, alpha: 1)

/// خط «تجوّل» المضمَّن مع التطبيق، وإن تعذّر فخط النظام.
func appFont(_ size: CGFloat, bold: Bool = false) -> UIFont {
    UIFont(name: bold ? "Tajawal-Bold" : "Tajawal-Medium", size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .medium)
}

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // حتى يستمر الصوت والشاشة مطفأة أو التطبيق في الخلفية
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIView.appearance().semanticContentAttribute = .forceRightToLeft
        for name in ["Tajawal-Medium", "Tajawal-Bold"] {
            if let u = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "web/fonts") {
                CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)
            }
        }
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = appBg
        nav.shadowColor = appLine
        nav.titleTextAttributes = [.foregroundColor: appInk, .font: appFont(18, bold: true)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: appFont(16, bold: true)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: appFont(14, bold: true), .foregroundColor: appInk], for: .normal)
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = appBg
        w.tintColor = appTint
        w.overrideUserInterfaceStyle = .dark
        w.rootViewController = RootVC.shared
        w.makeKeyAndVisible()
        window = w
        return true
    }
}

/// الحاوية: تعرض سطح المكتب، وتُبقي المواقع المفتوحة حيّة خلفه حتى لا ينقطع صوتها ولا تُعاد من البداية.
final class RootVC: UIViewController {
    static let shared = RootVC()
    private let home = HomeVC()
    private var live: [String: SiteVC] = [:]
    private var order: [String] = []          // الأقدم أولاً
    private var current: SiteVC?
    private let maxLive = 6
    private let toastLabel = PaddedLabel()
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = appBg
        addChild(home)
        home.view.frame = view.bounds
        home.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(home.view)
        home.didMove(toParent: self)

        toastLabel.backgroundColor = UIColor(red: 0x2F/255, green: 0x6B/255, blue: 0x4F/255, alpha: 1)
        toastLabel.textColor = .white
        toastLabel.font = appFont(15)
        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 0
        toastLabel.layer.cornerRadius = 14
        toastLabel.layer.masksToBounds = true
        toastLabel.alpha = 0
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)
        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -70),
            toastLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
        ])

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(willResign), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    // MARK: فتح المواقع
    func open(_ site: Site, url: URL? = nil) {
        let vc: SiteVC
        if let existing = live[site.id] {
            vc = existing
            vc.apply(site)
            if let url = url { vc.load(url) }
        } else {
            vc = SiteVC(site: site, startURL: url)
            live[site.id] = vc
            addChild(vc)
            vc.view.frame = view.bounds
            vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(vc.view, belowSubview: toastLabel)
            vc.didMove(toParent: self)
        }
        order.removeAll { $0 == site.id }
        order.append(site.id)
        for (id, other) in live { other.view.isHidden = id != site.id }
        view.bringSubviewToFront(vc.view)
        view.bringSubviewToFront(toastLabel)
        current = vc
        trim()
    }

    /// يفتح عنواناً محفوظاً: في موقعه إن كان مضافاً، وإلا في صفحة مؤقتة.
    func open(url: URL, title: String) {
        if live[url.absoluteString] == nil { close(id: "tmp") }
        let id = live[url.absoluteString] != nil ? url.absoluteString : "tmp"
        open(Site(id: id, name: title, url: url.absoluteString, desktop: false), url: url)
    }

    func showHome() {
        for vc in live.values { vc.view.isHidden = true }
        current = nil
        home.reload()
    }

    func close(id: String) {
        guard let vc = live.removeValue(forKey: id) else { return }
        order.removeAll { $0 == id }
        if current === vc { current = nil }
        vc.shutdown()
        vc.willMove(toParent: nil)
        vc.view.removeFromSuperview()
        vc.removeFromParent()
    }

    private func trim() {
        while order.count > maxLive, let oldest = order.first(where: { $0 != current?.site.id }) {
            close(id: oldest)
        }
    }

    // MARK: إبقاء الصوت عند إطفاء الشاشة
    @objc private func willResign() {
        for vc in live.values { vc.markPlaying() }
    }

    @objc private func didBackground() {
        bgTask = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBg() }
        for delay in [0.3, 1.0, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, UIApplication.shared.applicationState != .active else { return }
                for vc in self.live.values { vc.resumeIfMarked() }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in self?.endBg() }
    }

    private func endBg() {
        if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask); bgTask = .invalid }
    }

    // MARK: رسالة قصيرة
    func toast(_ text: String) {
        toastLabel.text = text
        view.bringSubviewToFront(toastLabel)
        UIView.animate(withDuration: 0.2) { self.toastLabel.alpha = 1 }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideToast), object: nil)
        perform(#selector(hideToast), with: nil, afterDelay: 2.2)
    }

    @objc private func hideToast() {
        UIView.animate(withDuration: 0.3) { self.toastLabel.alpha = 0 }
    }
}

final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: 16, dy: 10)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 32, height: s.height + 20)
    }
}

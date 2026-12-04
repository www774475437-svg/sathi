// سطحي — سطح مكتب للمواقع داخل تطبيق واحد. تطوير: أبو عبد الرحمن الأثري
import UIKit
import AVFoundation

let appBg = UIColor(red: 0.051, green: 0.059, blue: 0.078, alpha: 1)
let appCard = UIColor(red: 0.105, green: 0.118, blue: 0.153, alpha: 1)
let appTint = UIColor(red: 0.30, green: 0.64, blue: 1.0, alpha: 1)

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // حتى يستمر الصوت والشاشة مطفأة أو التطبيق في الخلفية
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIView.appearance().semanticContentAttribute = .forceRightToLeft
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

        toastLabel.backgroundColor = UIColor(white: 0.15, alpha: 0.96)
        toastLabel.textColor = .white
        toastLabel.font = .systemFont(ofSize: 15, weight: .medium)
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
        let host = url.host?.replacingOccurrences(of: "www.", with: "")
        if let host = host, let s = Store.sites.first(where: { URL(string: $0.url)?.host?.replacingOccurrences(of: "www.", with: "").hasSuffix(host) == true
            || host.hasSuffix(URL(string: $0.url)?.host?.replacingOccurrences(of: "www.", with: "").replacingOccurrences(of: "m.", with: "") ?? "\u{0}") }) {
            open(s, url: url)
        } else {
            close(id: "tmp")
            open(Site(id: "tmp", name: title, url: url.absoluteString, desktop: false))
        }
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

// سطحي — التنزيل من رابط: يفحص الصفحة ويعرض ما تتيحه من ملفات صوتية وفيديو، ثم ينزّل المختار داخل التطبيق.
import UIKit
import WebKit

struct MediaItem {
    var url: URL
    var label: String
    var kind: String = "ملف"
    var size: Int64 = -1
    var state: String = ""      // نص التقدّم أو «تم»
}

/// يجمع من الصفحة روابط الملفات التي يعرضها الموقع نفسه (روابط مباشرة لملفات صوت وفيديو ومستندات).
let mediaScanJS = """
(function(){
  var ext=/\\.(mp3|m4a|aac|ogg|opus|wav|flac|mp4|m4v|mov|webm|mkv|pdf|zip|rar)(\\?|#|$)/i, out=[], seen={};
  function add(u,l){ try{ u=new URL(u,location.href).href }catch(e){ return }
    if(!/^https?:/i.test(u)||seen[u]) return; seen[u]=1; out.push({url:u,label:(l||'').replace(/\\s+/g,' ').trim().slice(0,120)}) }
  document.querySelectorAll('a[href]').forEach(function(a){ var h=a.getAttribute('href')||''; if(ext.test(h)||a.hasAttribute('download')) add(h,a.textContent||a.title) });
  document.querySelectorAll('audio,video,source').forEach(function(m){ var s=m.currentSrc||m.getAttribute('src'); if(s&&!/^(blob|data):/i.test(s)) add(s,document.title) });
  document.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"],meta[property="og:video:secure_url"],meta[property="og:audio"],meta[property="og:audio:url"]').forEach(function(m){ add(m.content,document.title) });
  var re=/https?:\\/\\/[^"'\\s<>\\\\]+?\\.(?:mp3|m4a|mp4|m4v|webm|ogg|opus|wav)(?:\\?[^"'\\s<>\\\\]*)?/gi, html=document.documentElement.innerHTML, m, n=0;
  while((m=re.exec(html))&&n<200){ add(m[0].replace(/&amp;/g,'&'),''); n++ }
  return JSON.stringify(out.slice(0,60));
})()
"""

/// المواقع التي تحمي ملفاتها من التنزيل: لا نعرض منها شيئاً.
func isProtectedMediaHost(_ url: URL?) -> Bool {
    guard let h = url?.host?.lowercased() else { return false }
    return ["youtube.com", "youtu.be", "googlevideo.com", "youtube-nocookie.com", "ytimg.com"].contains { h == $0 || h.hasSuffix("." + $0) }
}

final class MediaVC: UITableViewController, WKNavigationDelegate, URLSessionDownloadDelegate {
    private var items: [MediaItem] = []
    private var pageURL: URL?
    private var scanner: WKWebView?
    private var message = "جارٍ فحص الصفحة…"
    private var busy = true
    private var tasks: [Int: Int] = [:]          // taskIdentifier → index
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    private var settle: DispatchWorkItem?

    /// من رابط: يفتح الصفحة في الخلفية ويفحصها.
    init(link: URL) {
        pageURL = link
        super.init(style: .insetGrouped)
    }

    /// من صفحة مفتوحة: نتيجة الفحص جاهزة.
    init(found json: String?, page: URL?) {
        pageURL = page
        super.init(style: .insetGrouped)
        busy = false
        ingest(json)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "التنزيل"
        view.backgroundColor = appBg
        tableView.backgroundColor = appBg
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "إغلاق", style: .done, target: self, action: #selector(close))
        if busy { start() } else { finishScan() }
    }

    @objc private func close() {
        scanner?.stopLoading()
        dismiss(animated: true)
    }

    // MARK: الفحص
    private func start() {
        guard let url = pageURL else { return }
        if isProtectedMediaHost(url) { busy = false; finishScan(); return }
        showStatus()
        // هل الرابط نفسه ملف؟
        var req = URLRequest(url: url); req.httpMethod = "HEAD"; req.timeoutInterval = 12
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let type = (resp as? HTTPURLResponse)?.mimeType?.lowercased() ?? ""
                if type.hasPrefix("audio/") || type.hasPrefix("video/") || type == "application/pdf" || type == "application/octet-stream" || type == "application/zip" {
                    var it = MediaItem(url: url, label: resp?.suggestedFilename ?? url.lastPathComponent)
                    it.size = resp?.expectedContentLength ?? -1
                    it.kind = Self.kind(type: type, url: url)
                    self.items = [it]; self.busy = false; self.finishScan()
                } else {
                    self.loadPage(url)
                }
            }
        }.resume()
    }

    private func loadPage(_ url: URL) {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = .all
        cfg.applicationNameForUserAgent = "Version/17.4 Mobile/15E148 Safari/604.1"
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: cfg)
        w.navigationDelegate = self
        w.isHidden = true
        view.addSubview(w)
        scanner = w
        w.load(URLRequest(url: url, timeoutInterval: 25))
        // حدّ أقصى للانتظار
        DispatchQueue.main.asyncAfter(deadline: .now() + 22) { [weak self] in self?.collect() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.collect() }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard busy else { return }
        busy = false; message = "تعذّر فتح الرابط. تحقّق منه ومن الاتصال."; scanner = nil; finishScan()
    }

    private func collect() {
        guard busy, let w = scanner else { return }
        busy = false
        w.evaluateJavaScript(mediaScanJS) { [weak self] result, _ in
            guard let self = self else { return }
            self.pageURL = w.url ?? self.pageURL
            self.ingest(result as? String)
            w.stopLoading(); w.removeFromSuperview(); self.scanner = nil
            self.finishScan()
        }
    }

    private func ingest(_ json: String?) {
        guard let data = json?.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else { return }
        for d in arr {
            guard let s = d["url"], let u = URL(string: s), !isProtectedMediaHost(u) else { continue }
            let name = u.lastPathComponent.removingPercentEncoding ?? u.lastPathComponent
            let label = (d["label"] ?? "").isEmpty ? name : d["label"]!
            items.append(MediaItem(url: u, label: label, kind: Self.kind(type: "", url: u)))
        }
    }

    private func finishScan() {
        tableView.backgroundView = nil
        if isProtectedMediaHost(pageURL) {
            items = []
            message = "هذا الموقع يحمي ملفاته من التنزيل، فلا يعرض التطبيق منه شيئاً.\nيمكنك حفظ رابط المقطع في المحفوظات."
        } else if items.isEmpty, message.hasPrefix("جارٍ") {
            message = "لم أجد في هذه الصفحة ملفات متاحة للتنزيل."
        }
        if items.isEmpty { showStatus(spinner: false) }
        tableView.reloadData()
        // حجم ونوع كل ملف
        for (i, it) in items.enumerated() where it.size < 0 {
            var req = URLRequest(url: it.url); req.httpMethod = "HEAD"; req.timeoutInterval = 10
            if let p = pageURL { req.setValue(p.absoluteString, forHTTPHeaderField: "Referer") }
            URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
                DispatchQueue.main.async {
                    guard let self = self, i < self.items.count, let r = resp as? HTTPURLResponse, r.statusCode < 400 else { return }
                    self.items[i].size = r.expectedContentLength
                    if let t = r.mimeType { self.items[i].kind = Self.kind(type: t.lowercased(), url: it.url) }
                    self.tableView.reloadRows(at: [IndexPath(row: i, section: 0)], with: .none)
                }
            }.resume()
        }
    }

    private func showStatus(spinner: Bool = true) {
        let stack = UIStackView()
        stack.axis = .vertical; stack.alignment = .center; stack.spacing = 14
        if spinner { let s = UIActivityIndicatorView(style: .large); s.color = appTint; s.startAnimating(); stack.addArrangedSubview(s) }
        let l = UILabel()
        l.text = message; l.numberOfLines = 0; l.textAlignment = .center
        l.textColor = appMuted; l.font = appFont(16)
        stack.addArrangedSubview(l)
        let box = UIView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: box.centerYAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -32),
        ])
        tableView.backgroundView = box
    }

    static func kind(type: String, url: URL) -> String {
        let e = url.pathExtension.lowercased()
        if type.hasPrefix("audio/") || ["mp3", "m4a", "aac", "ogg", "opus", "wav", "flac"].contains(e) { return "صوت" }
        if type.hasPrefix("video/") || ["mp4", "m4v", "mov", "webm", "mkv"].contains(e) { return "فيديو" }
        if type == "application/pdf" || e == "pdf" { return "كتاب PDF" }
        return "ملف"
    }

    // MARK: القائمة
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        items.isEmpty ? nil : "اختر ما تريد تنزيله (\(items.count))"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath)
        let it = items[indexPath.row]
        var c = UIListContentConfiguration.subtitleCell()
        c.text = it.label
        c.textProperties.numberOfLines = 2
        c.textProperties.font = appFont(16, bold: true)
        c.textProperties.color = appInk
        var detail = it.kind
        if it.size > 0 { detail += " · " + ByteCountFormatter.string(fromByteCount: it.size, countStyle: .file) }
        let ext = it.url.pathExtension.lowercased()
        if !ext.isEmpty { detail += " · " + ext }
        if !it.state.isEmpty { detail += " · " + it.state }
        c.secondaryText = detail
        c.secondaryTextProperties.font = appFont(13)
        c.secondaryTextProperties.color = it.state == "تم الحفظ" ? UIColor.systemGreen : appMuted
        let symbol = it.state == "تم الحفظ" ? "checkmark.circle.fill" : (it.kind == "صوت" ? "music.note" : it.kind == "فيديو" ? "play.rectangle.fill" : "doc.fill")
        c.image = UIImage(systemName: symbol)
        c.imageProperties.tintColor = appTint
        cell.contentConfiguration = c
        cell.backgroundColor = appCard
        cell.accessoryView = it.state.isEmpty ? UIImageView(image: UIImage(systemName: "arrow.down.circle.fill")) : nil
        cell.accessoryView?.tintColor = .systemRed
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let i = indexPath.row
        guard items[i].state.isEmpty || items[i].state == "تعذّر التنزيل" else { return }
        var req = URLRequest(url: items[i].url)
        if let p = pageURL { req.setValue(p.absoluteString, forHTTPHeaderField: "Referer") }
        let task = session.downloadTask(with: req)
        tasks[task.taskIdentifier] = i
        items[i].state = "جارٍ التنزيل…"
        tableView.reloadRows(at: [indexPath], with: .none)
        task.resume()
    }

    // MARK: التنزيل
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let i = tasks[downloadTask.taskIdentifier], i < items.count else { return }
        let state = totalBytesExpectedToWrite > 0
            ? "جارٍ التنزيل \(Int(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) * 100))٪"
            : "جارٍ التنزيل " + ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file)
        if state != items[i].state {
            items[i].state = state
            tableView.reloadRows(at: [IndexPath(row: i, section: 0)], with: .none)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let i = tasks[downloadTask.taskIdentifier], i < items.count else { return }
        let http = downloadTask.response as? HTTPURLResponse
        guard (http?.statusCode ?? 200) < 400 else { items[i].state = "تعذّر التنزيل"; return }
        var name = downloadTask.response?.suggestedFilename ?? items[i].url.lastPathComponent
        if name.isEmpty || name == "/" { name = "ملف" }
        let dest = Store.uniqueDownloadURL(name)
        do { try FileManager.default.moveItem(at: location, to: dest); items[i].state = "تم الحفظ" }
        catch { items[i].state = "تعذّر التنزيل" }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let i = tasks.removeValue(forKey: task.taskIdentifier), i < items.count else { return }
        if error != nil { items[i].state = "تعذّر التنزيل" }
        tableView.reloadRows(at: [IndexPath(row: i, section: 0)], with: .none)
        if items[i].state == "تم الحفظ" { RootVC.shared.toast("تم الحفظ — تجده في «التنزيلات»") }
    }
}

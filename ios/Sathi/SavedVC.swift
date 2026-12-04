// سطحي — المحفوظات (روابط) والتنزيلات (ملفات داخل التطبيق).
import UIKit
import AVKit
import QuickLook

final class SavedVC: UITableViewController, QLPreviewControllerDataSource {
    private let tabs = UISegmentedControl(items: ["المحفوظات", "التنزيلات"])
    private var marks: [Bookmark] = []
    private var files: [URL] = []
    private var previewURL: URL?
    private var showingFiles: Bool { tabs.selectedSegmentIndex == 1 }

    override func viewDidLoad() {
        super.viewDidLoad()
        tabs.selectedSegmentIndex = 0
        tabs.addTarget(self, action: #selector(reload), for: .valueChanged)
        navigationItem.titleView = tabs
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "إغلاق", style: .done, target: self, action: #selector(close))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        reload()
    }

    @objc private func close() { dismiss(animated: true) }

    @objc private func reload() {
        marks = Store.bookmarks
        files = Store.downloads
        tableView.reloadData()
        let empty = showingFiles ? files.isEmpty : marks.isEmpty
        if empty {
            let l = UILabel()
            l.text = showingFiles ? "لا توجد تنزيلات بعد.\nمن داخل أي موقع: زر النقاط ← تنزيل هذا الملف." : "لا توجد محفوظات بعد.\nمن داخل أي موقع: زر النقاط ← حفظ الصفحة."
            l.numberOfLines = 0
            l.textAlignment = .center
            l.textColor = .secondaryLabel
            tableView.backgroundView = l
        } else {
            tableView.backgroundView = nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { showingFiles ? files.count : marks.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath)
        var c = cell.defaultContentConfiguration()
        if showingFiles {
            let f = files[indexPath.row]
            c.text = f.lastPathComponent
            c.image = UIImage(systemName: isMedia(f) ? "play.circle.fill" : "doc.fill")
        } else {
            let m = marks[indexPath.row]
            c.text = m.title
            c.secondaryText = URL(string: m.url)?.host
            c.image = UIImage(systemName: "bookmark.fill")
        }
        c.textProperties.numberOfLines = 2
        cell.contentConfiguration = c
        return cell
    }

    private func isMedia(_ url: URL) -> Bool {
        ["mp3", "m4a", "aac", "wav", "ogg", "opus", "mp4", "mov", "m4v", "webm"].contains(url.pathExtension.lowercased())
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if showingFiles {
            let f = files[indexPath.row]
            if isMedia(f) {
                let p = AVPlayerViewController()
                p.player = AVPlayer(url: f)
                p.allowsPictureInPicturePlayback = true
                present(p, animated: true) { p.player?.play() }
            } else {
                previewURL = f
                let q = QLPreviewController()
                q.dataSource = self
                present(q, animated: true)
            }
        } else {
            let m = marks[indexPath.row]
            guard let url = URL(string: m.url) else { return }
            dismiss(animated: true) { RootVC.shared.open(url: url, title: m.title) }
        }
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let delete = UIContextualAction(style: .destructive, title: "حذف") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            if self.showingFiles {
                try? FileManager.default.removeItem(at: self.files[indexPath.row])
            } else {
                var all = Store.bookmarks
                let target = self.marks[indexPath.row].url
                all.removeAll { $0.url == target }
                Store.bookmarks = all
            }
            self.reload()
            done(true)
        }
        let share = UIContextualAction(style: .normal, title: "مشاركة") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            let item: Any? = self.showingFiles ? self.files[indexPath.row] : URL(string: self.marks[indexPath.row].url)
            if let item = item {
                let vc = UIActivityViewController(activityItems: [item], applicationActivities: nil)
                vc.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
                self.present(vc, animated: true)
            }
            done(true)
        }
        share.backgroundColor = appTint
        return UISwipeActionsConfiguration(actions: [delete, share])
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewURL == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { previewURL! as NSURL }
}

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
    private let startOnFiles: Bool

    init(showFiles: Bool = false) {
        startOnFiles = showFiles
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tabs.selectedSegmentIndex = startOnFiles ? 1 : 0
        tabs.selectedSegmentTintColor = appTint
        view.backgroundColor = appBg
        tableView.backgroundColor = appBg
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
            l.text = showingFiles ? "لا توجد تنزيلات بعد.\nالصق رابطاً في خانة «تنزيل من رابط»، أو اضغط الزر الأحمر أعلى أي موقع." : "لا توجد محفوظات بعد.\nمن داخل أي موقع اضغط علامة الحفظ في الشريط السفلي."
            l.numberOfLines = 0
            l.textAlignment = .center
            l.textColor = appMuted
            l.font = appFont(16)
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
        c.textProperties.font = appFont(16, bold: true)
        c.textProperties.color = appInk
        c.secondaryTextProperties.font = appFont(13)
        c.secondaryTextProperties.color = appMuted
        c.imageProperties.tintColor = appTint
        if showingFiles, let size = try? files[indexPath.row].resourceValues(forKeys: [.fileSizeKey]).fileSize {
            c.secondaryText = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }
        cell.contentConfiguration = c
        cell.backgroundColor = appCard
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
        guard showingFiles else { return UISwipeActionsConfiguration(actions: [delete, share]) }
        let rename = UIContextualAction(style: .normal, title: "تسمية") { [weak self] _, _, done in
            guard let self = self else { done(false); return }
            let file = self.files[indexPath.row]
            let alert = UIAlertController(title: "تغيير الاسم", message: nil, preferredStyle: .alert)
            alert.addTextField { $0.text = file.deletingPathExtension().lastPathComponent; $0.textAlignment = .right }
            alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
            alert.addAction(UIAlertAction(title: "حفظ", style: .default) { _ in
                let name = (alert.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
                guard !name.isEmpty else { return }
                let ext = file.pathExtension
                let dest = Store.uniqueDownloadURL(ext.isEmpty ? name : name + "." + ext)
                try? FileManager.default.moveItem(at: file, to: dest)
                self.reload()
            })
            self.present(alert, animated: true)
            done(true)
        }
        rename.backgroundColor = appSoft
        return UISwipeActionsConfiguration(actions: [delete, share, rename])
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewURL == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { previewURL! as NSURL }
}

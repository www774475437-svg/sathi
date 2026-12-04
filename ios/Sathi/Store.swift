// سطحي — البيانات المحفوظة: المواقع، المحفوظات، التنزيلات. تطوير: أبو عبد الرحمن الأثري
import UIKit

struct Site: Codable, Equatable {
    var id: String
    var name: String
    var url: String
    var desktop: Bool
}

struct Bookmark: Codable {
    var title: String
    var url: String
    var date: Date
}

enum Store {
    private static let sitesKey = "sites.v1"
    private static let marksKey = "bookmarks.v1"

    static let defaultSites: [Site] = [
        Site(id: "youtube", name: "يوتيوب", url: "https://m.youtube.com/", desktop: false),
        Site(id: "whatsapp", name: "واتساب", url: "https://web.whatsapp.com/", desktop: true),
        Site(id: "telegram", name: "تيليجرام", url: "https://web.telegram.org/a/", desktop: false),
        Site(id: "facebook", name: "فيسبوك", url: "https://m.facebook.com/", desktop: false),
        Site(id: "instagram", name: "إنستغرام", url: "https://www.instagram.com/", desktop: false),
        Site(id: "x", name: "إكس", url: "https://x.com/", desktop: false),
        Site(id: "gmail", name: "جيميل", url: "https://mail.google.com/", desktop: false),
        Site(id: "translate", name: "ترجمة جوجل", url: "https://translate.google.com/?sl=auto&tl=ar", desktop: false),
    ]

    static var sites: [Site] {
        get {
            if let d = UserDefaults.standard.data(forKey: sitesKey), let s = try? JSONDecoder().decode([Site].self, from: d) { return s }
            return defaultSites
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: sitesKey) }
    }

    static var bookmarks: [Bookmark] {
        get {
            if let d = UserDefaults.standard.data(forKey: marksKey), let s = try? JSONDecoder().decode([Bookmark].self, from: d) { return s }
            return []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: marksKey) }
    }

    static func update(_ site: Site) {
        var all = sites
        if let i = all.firstIndex(where: { $0.id == site.id }) { all[i] = site; sites = all }
    }

    // MARK: التنزيلات
    static var downloadsDir: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func uniqueDownloadURL(_ suggested: String) -> URL {
        var name = suggested.replacingOccurrences(of: "/", with: "-")
        if name.isEmpty { name = "ملف" }
        var url = downloadsDir.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = downloadsDir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    static var downloads: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: downloadsDir, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        return files.sorted { date($0) > date($1) }
    }

    // MARK: العناوين
    /// يحوّل ما يكتبه المستخدم إلى عنوان صحيح، أو إلى بحث في جوجل إن لم يكن عنواناً.
    static func normalize(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if t.contains(" ") || !t.contains(".") {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: t)]
            return c.url
        }
        let full = t.contains("://") ? t : "https://" + t
        return URL(string: full) ?? URL(string: full.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "")
    }
}

/// يجلب أيقونة الموقع ويحفظها حتى لا تُجلب كل مرة.
enum Favicons {
    private static let cache = NSCache<NSString, UIImage>()
    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func load(for site: Site, done: @escaping (UIImage?) -> Void) {
        guard let host = URL(string: site.url)?.host else { done(nil); return }
        if let img = cache.object(forKey: host as NSString) { done(img); return }
        let file = dir.appendingPathComponent(host + ".png")
        if let d = try? Data(contentsOf: file), let img = UIImage(data: d) {
            cache.setObject(img, forKey: host as NSString); done(img); return
        }
        guard let url = URL(string: "https://www.google.com/s2/favicons?sz=128&domain=\(host)") else { done(nil); return }
        URLSession.shared.dataTask(with: url) { data, resp, _ in
            var img: UIImage?
            if let data = data, (resp as? HTTPURLResponse)?.statusCode == 200, let i = UIImage(data: data), i.size.width >= 32 {
                img = i
                try? data.write(to: file)
                cache.setObject(i, forKey: host as NSString)
            }
            DispatchQueue.main.async { done(img) }
        }.resume()
    }
}

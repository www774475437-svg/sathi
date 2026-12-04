// سطحي — سطح المكتب: شبكة أيقونات المواقع، مع الإضافة والتعديل والحذف.
import UIKit

final class SiteCell: UICollectionViewCell {
    let icon = UIImageView()
    let letter = UILabel()
    let name = UILabel()
    var siteID = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.contentMode = .scaleAspectFit
        icon.backgroundColor = appCard
        icon.layer.cornerRadius = 16
        icon.layer.masksToBounds = true
        icon.translatesAutoresizingMaskIntoConstraints = false
        letter.font = .systemFont(ofSize: 28, weight: .bold)
        letter.textColor = .white
        letter.textAlignment = .center
        letter.translatesAutoresizingMaskIntoConstraints = false
        name.font = .systemFont(ofSize: 12, weight: .medium)
        name.textColor = UIColor(white: 0.92, alpha: 1)
        name.textAlignment = .center
        name.numberOfLines = 2
        name.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(icon); contentView.addSubview(letter); contentView.addSubview(name)
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            icon.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 62),
            icon.heightAnchor.constraint(equalToConstant: 62),
            letter.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
            letter.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            name.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 6),
            name.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            name.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ site: Site) {
        siteID = site.id
        name.text = site.name
        icon.image = nil
        icon.tintColor = nil
        icon.contentMode = .scaleAspectFit
        icon.backgroundColor = appCard
        letter.text = String(site.name.prefix(1))
        Favicons.load(for: site) { [weak self] img in
            guard let self = self, self.siteID == site.id, let img = img else { return }
            self.icon.image = img
            self.icon.backgroundColor = .white
            self.letter.text = nil
        }
    }

    func showAdd() {
        siteID = "+"
        name.text = "إضافة موقع"
        letter.text = nil
        icon.backgroundColor = appCard
        icon.contentMode = .center
        icon.tintColor = appTint
        icon.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold))
    }
}

final class HomeVC: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private var sites: [Site] = []
    private var grid: UICollectionView!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = appBg
        sites = Store.sites

        let title = UILabel()
        title.text = "سطحي"
        title.font = .systemFont(ofSize: 30, weight: .heavy)
        title.textColor = .white

        let saved = barButton("bookmark.fill", #selector(openSaved))
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
        more.tintColor = .white
        more.showsMenuAsPrimaryAction = true
        more.menu = UIMenu(children: [
            UIAction(title: "تواصل مع المطوّر", image: UIImage(systemName: "paperplane")) { _ in
                if let u = URL(string: "https://t.me/alhsaar4") { UIApplication.shared.open(u) }
            },
            UIAction(title: "استرجاع المواقع الأساسية", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in self?.restoreDefaults() },
            UIAction(title: "تطوير: أبو عبد الرحمن الأثري", attributes: .disabled) { _ in },
        ])

        let spacer = UIView()
        let header = UIStackView(arrangedSubviews: [title, spacer, saved, more])
        header.axis = .horizontal
        header.spacing = 18
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 18
        layout.sectionInset = UIEdgeInsets(top: 14, left: 16, bottom: 30, right: 16)
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        grid.backgroundColor = .clear
        grid.alwaysBounceVertical = true
        grid.dataSource = self
        grid.delegate = self
        grid.register(SiteCell.self, forCellWithReuseIdentifier: "c")
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            header.heightAnchor.constraint(equalToConstant: 44),
            grid.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func barButton(_ symbol: String, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol), for: .normal)
        b.tintColor = .white
        b.addTarget(self, action: action, for: .touchUpInside)
        return b
    }

    func reload() {
        sites = Store.sites
        grid?.reloadData()
    }

    // MARK: الشبكة
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sites.count + 1 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "c", for: indexPath) as! SiteCell
        if indexPath.item < sites.count { cell.show(sites[indexPath.item]) } else { cell.showAdd() }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        let columns: CGFloat = collectionView.bounds.width > 600 ? 6 : 4
        let w = floor((collectionView.bounds.width - 32 - 8 * (columns - 1)) / columns)
        return CGSize(width: w, height: 108)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if indexPath.item < sites.count { RootVC.shared.open(sites[indexPath.item]) } else { editSite(nil) }
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard indexPath.item < sites.count else { return nil }
        let site = sites[indexPath.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "تعديل", image: UIImage(systemName: "pencil")) { _ in self?.editSite(site) },
                UIAction(title: site.desktop ? "عرض بوضع الجوال" : "عرض بوضع الكمبيوتر", image: UIImage(systemName: site.desktop ? "iphone" : "desktopcomputer")) { _ in
                    var s = site; s.desktop.toggle()
                    Store.update(s)
                    RootVC.shared.close(id: s.id)
                    self?.reload()
                },
                UIAction(title: "تقديم إلى الأول", image: UIImage(systemName: "arrow.up.to.line")) { _ in
                    var all = Store.sites
                    all.removeAll { $0.id == site.id }
                    all.insert(site, at: 0)
                    Store.sites = all
                    self?.reload()
                },
                UIAction(title: "حذف", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in
                    Store.sites = Store.sites.filter { $0.id != site.id }
                    RootVC.shared.close(id: site.id)
                    self?.reload()
                },
            ])
        }
    }

    // MARK: إضافة وتعديل
    private func editSite(_ site: Site?) {
        let alert = UIAlertController(title: site == nil ? "إضافة موقع" : "تعديل الموقع", message: nil, preferredStyle: .alert)
        alert.addTextField { f in
            f.placeholder = "الاسم (مثل: دروس الشيخ)"
            f.text = site?.name
            f.textAlignment = .right
        }
        alert.addTextField { f in
            f.placeholder = "العنوان (مثل: example.com)"
            f.text = site?.url
            f.keyboardType = .URL
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
            f.textAlignment = .left
        }
        alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
        alert.addAction(UIAlertAction(title: "حفظ", style: .default) { [weak self] _ in
            let rawName = alert.textFields?[0].text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let url = Store.normalize(alert.textFields?[1].text ?? "") else {
                RootVC.shared.toast("اكتب عنوان الموقع"); return
            }
            let name = rawName.isEmpty ? (url.host?.replacingOccurrences(of: "www.", with: "") ?? "موقع") : rawName
            var all = Store.sites
            if var s = site, let i = all.firstIndex(where: { $0.id == s.id }) {
                s.name = name; s.url = url.absoluteString
                all[i] = s
                RootVC.shared.close(id: s.id)
            } else {
                all.append(Site(id: UUID().uuidString, name: name, url: url.absoluteString, desktop: false))
            }
            Store.sites = all
            self?.reload()
        })
        present(alert, animated: true)
    }

    private func restoreDefaults() {
        var all = Store.sites
        for d in Store.defaultSites where !all.contains(where: { $0.id == d.id }) { all.append(d) }
        Store.sites = all
        reload()
        RootVC.shared.toast("أُعيدت المواقع الأساسية")
    }

    @objc private func openSaved() {
        let nav = UINavigationController(rootViewController: SavedVC())
        nav.overrideUserInterfaceStyle = .dark
        present(nav, animated: true)
    }
}

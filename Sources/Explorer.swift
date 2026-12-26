import AppKit
import Combine
import QuickLookUI

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "The Explorer"
let computer = l("This PC", "Bu Bilgisayar")
let homeURL = FileManager.default.homeDirectoryForCurrentUser

struct Place: Identifiable {
    var id: String { url.path }
    let name: String
    let symbol: String
    let url: URL
    init(_ name: String, _ symbol: String, _ url: URL) {
        self.name = name
        self.symbol = symbol
        self.url = url
    }
    static let builtIn = [
        Place(l("Home", "Ana klasör"), "house", homeURL),
        Place(l("Desktop", "Masaüstü"), "desktopcomputer", homeURL.appending(path: "Desktop")),
        Place(l("Downloads", "İndirilenler"), "arrow.down.to.line", homeURL.appending(path: "Downloads")),
        Place(l("Documents", "Belgeler"), "doc", homeURL.appending(path: "Documents")),
        Place(l("Pictures", "Resimler"), "photo", homeURL.appending(path: "Pictures")),
        Place(l("Movies", "Videolar"), "video", homeURL.appending(path: "Movies")),
        Place(l("Music", "Müzik"), "music.note", homeURL.appending(path: "Music")),
        Place(l("Applications", "Uygulamalar"), "square.grid.2x2", URL(filePath: "/Applications")),
    ]
}

struct Location {
    var url: URL?
    var selection = Set<String>()
    var search = ""
    var recursive = false
}

struct Tab: Identifiable {
    let id = UUID()
    var current = Location()
    var back: [Location] = []
    var forward: [Location] = []
    var grid = false
    var order = Ordering()
}

enum Field: Hashable { case address, search }

@MainActor
final class Explorer: NSObject, ObservableObject {
    @Published var drives: [Drive] = []
    @Published var pins = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    @Published var tabs = [Tab()]
    @Published var active = 0
    @Published var rows: [Entry] = []
    @Published var sizeMetric: SizeMetric = .allocated {
        didSet { if oldValue != sizeMetric { updateRows() } }
    }
    @Published var issues: [Issue] = []
    @Published var showIssues = false
    @Published var preview: URL?
    var gridColumns = 5
    @Published var failed = false
    @Published var loading: String?
    @Published var operation: String?
    @Published var hidden = false
    @Published var focusRequest: Field?
    @Published var revision = 0
    @Published var treeRevision = 0
    @Published var autoSizes = UserDefaults.standard.object(forKey: "autoSizes") as? Bool ?? true
    @Published var measuring = false
    @Published var limited = false
    @Published var ejecting: String?
    @Published var cut = Set<String>()
    weak var window: NSWindow?
    var cutCount: Int?
    private var raw: [Entry] = []
    private var loadTask: Task<Void, Never>?
    private var volumesTask: Task<Void, Never>?
    private var watcher: DispatchSourceFileSystemObject?
    private var pendingChange: Task<Void, Never>?
    private var refreshing = false
    private var dirty = false
    private var sizeTask: Task<Void, Never>?

    var tab: Tab { tabs[active] }
    var location: Location { tab.current }
    var folder: URL? { location.url }
    var selection: Set<String> {
        get { location.selection }
        set {
            if location.selection != newValue { tabs[active].current.selection = newValue }
        }
    }
    var selected: [Entry] { rows.filter { selection.contains($0.id) } }
    var query: String { location.search }
    var favorites: [Place] {
        pins.map { Place(($0 as NSString).lastPathComponent, "pin", URL(filePath: $0)) }
    }
    var drive: Drive? {
        guard let folder else { return nil }
        return drives.filter { $0.contains(folder) }.max { $0.id.count < $1.id.count }
    }
    var canWrite: Bool { folder != nil && !failed && operation == nil && drive?.readOnly != true }
    var canMeasure: Bool { folder != nil && !failed && !location.recursive && loading == nil }
    var clipboardHasFiles: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ] {
            center.addObserver(self, selector: #selector(volumeChange), name: name, object: nil)
        }
        volumesTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshDrives()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @objc func volumeChange() {
        refreshDrives(force: true)
        treeRevision += 1
        if folder != nil && !location.recursive { reload() }
    }
    private var volumeVersion = 0
    func refreshDrives(force: Bool = false) {
        if refreshing && !force { return }
        refreshing = true
        volumeVersion += 1
        let version = volumeVersion
        Task {
            let result = await Task.detached(priority: .utility) { Drive.mounted() }.value
            guard version == volumeVersion else { return }
            if result != drives { drives = result }
            refreshing = false
        }
    }

    func title(_ url: URL?) -> String {
        guard let url else { return computer }
        return drives.first { $0.id == url.path }?.name ?? Place.builtIn.first { $0.id == url.path }?.name
            ?? url.lastPathComponent
    }

    func pin(_ url: URL) {
        if let i = pins.firstIndex(of: url.path) { pins.remove(at: i) } else { pins.append(url.path) }
        UserDefaults.standard.set(pins, forKey: "favorites")
    }
    func navigate(_ url: URL?, select: Set<String> = []) {
        if folder?.path != url?.path || !query.isEmpty {
            let previous = location
            tabs[active].back.append(previous)
            tabs[active].forward = []
        }
        tabs[active].current = Location(url: url, selection: select)
        changedLocation()
    }

    func history(back: Bool) {
        var t = tab
        if back {
            guard let previous = t.back.popLast() else { return }
            t.forward.append(t.current)
            t.current = previous
        } else {
            guard let next = t.forward.popLast() else { return }
            t.back.append(t.current)
            t.current = next
        }
        tabs[active] = t
        changedLocation()
    }

    func up() {
        guard let folder else { return }
        if !query.isEmpty {
            clearSearch()
            return
        }
        if drives.contains(where: { $0.id == folder.path }) || folder.path == "/" {
            navigate(nil)
        } else {
            navigate(folder.deletingLastPathComponent(), select: [folder.path])
        }
    }

    func newTab(_ url: URL? = nil) {
        var t = Tab()
        t.current.url = url
        t.grid = tab.grid
        tabs.append(t)
        activate(tabs.count - 1)
    }
    func activate(_ index: Int) {
        guard tabs.indices.contains(index), index != active else { return }
        active = index
        changedLocation()
    }
    func closeTab(_ index: Int) {
        if tabs.count == 1 {
            window?.performClose(nil)
            return
        }
        let current = active
        if index < active || active == tabs.count - 1 { active -= 1 }
        tabs.remove(at: index)
        if index == current { changedLocation() }
    }

    func changedLocation() {
        focusRequest = nil
        window?.makeFirstResponder(nil)
        window?.title = "\(title(folder)) — \(appName)"
        watcher?.cancel()
        watcher = nil
        pendingChange?.cancel()
        raw = []
        rows = []
        issues = []
        failed = false
        reload()
    }

    func go(_ address: String) {
        guard !address.isEmpty else { return }
        let path = (address as NSString).expandingTildeInPath
        let target = URL(filePath: path, relativeTo: folder ?? homeURL).absoluteURL.standardizedFileURL
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &directory), !directory.boolValue {
            navigate(target.deletingLastPathComponent(), select: [target.path])
        } else {
            navigate(target)
        }
    }
    func open(_ entry: Entry) {
        if entry.link {
            let dest = entry.url.resolvingSymlinksInPath()
            if (try? dest.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                navigate(dest)
                return
            }
        }
        if entry.navigable {
            navigate(entry.url)
        } else if !NSWorkspace.shared.open(entry.url) {
            report([Issue(entry.url, message: l("Could not open this file.", "Dosya açılamadı."))])
        }
    }

    func editSearch(_ string: String) {
        let recursive = location.recursive
        tabs[active].current.search = string
        tabs[active].current.recursive = false
        selection = []
        if recursive {
            raw = []
            rows = []
            reload()
        } else if folder != nil {
            updateRows()
        }
    }
    func clearSearch() {
        editSearch("")
        window?.makeFirstResponder(nil)
    }
    func search() {
        guard !query.isEmpty, folder != nil else { return }
        tabs[active].current.recursive = true
        window?.makeFirstResponder(nil)
        reload()
    }
    func sort(_ key: SortKey, ascending: Bool? = nil) {
        let direction = ascending ?? (key == tab.order.key ? !tab.order.ascending : key != .size && key != .date)
        tabs[active].order = Ordering(key: key, ascending: direction)
        updateRows()
    }
    func updateRows() {
        let text = query
        let entries = text.isEmpty || location.recursive ? raw : raw.filter { $0.name.localizedStandardContains(text) }
        rows = tab.order.sorted(entries, metric: sizeMetric)
        selection = selection.intersection(rows.map(\.id))
        revision += 1
    }
    func toggleHidden() {
        hidden.toggle()
        treeRevision += 1
        reload()
    }
    func refresh() {
        treeRevision += 1
        refreshDrives(force: true)
        reload()
    }
    func reload(measure: Bool = false) {
        loadTask?.cancel()
        loading = nil
        sizeTask?.cancel()
        measuring = false
        limited = false
        dirty = false
        guard let folder else {
            refreshDrives()
            return
        }
        let hidden = hidden
        let search = location.recursive ? query : ""
        loading = search.isEmpty ? l("Reading…", "Okunuyor…") : l("Searching…", "Aranıyor…")
        let job = Task.detached(priority: .userInitiated) {
            Storage.list(folder, hidden: hidden, query: search)
        }
        loadTask = Task {
            let result = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled else { return }
            raw = result.entries
            issues = result.issues
            failed = result.failed
            if measure { tabs[active].order = Ordering(key: .size, ascending: false) }
            updateRows()
            loading = nil
            if !failed && watcher == nil { watch(folder) }
            if dirty {
                fileChanged()
            } else if !failed, search.isEmpty, measure || autoSizes {
                measureSizes(full: measure, only: nil)
            }
        }
    }
    func measureSelection() {
        guard canMeasure else { return }
        let paths = Set(selected.filter { $0.folder && !$0.link }.map(\.id))
        guard !paths.isEmpty else { return }
        sizeTask?.cancel()
        for i in raw.indices where paths.contains(raw[i].id) {
            raw[i].limited = false
            raw[i].partial = false
        }
        issues.removeAll { issue in paths.contains { issue.url.path.hasPrefix($0 + "/") || issue.url.path == $0 } }
        measureSizes(full: true, only: paths)
    }
    private func measureSizes(full: Bool, only targets: Set<String>?) {
        let folders = raw.enumerated().filter {
            $0.element.folder && !$0.element.link && !$0.element.partial && (targets?.contains($0.element.id) ?? true)
        }
        guard !folders.isEmpty else { return }
        measuring = true
        sizeTask = Task {
            if !full { try? await Task.sleep(for: .milliseconds(300)) }
            let external = drive?.external == true || drive?.network == true
            let budget = external ? 5_000 : 60_000
            var lastUpdate = ContinuousClock.now
            for (index, entry) in folders {
                if Task.isCancelled { return }
                let job = Task.detached(priority: .utility) {
                    Storage.measure(
                        [entry], limit: full ? nil : budget,
                        until: full ? nil : .now.advanced(by: .milliseconds(800)))
                }
                let result = await withTaskCancellationHandler {
                    await job.value
                } onCancel: {
                    job.cancel()
                }
                guard !Task.isCancelled else { return }
                raw[index] = result.entries[0]
                if result.entries[0].limited {
                    limited = true
                    try? await Task.sleep(for: .milliseconds(60))
                    if Task.isCancelled { return }
                }
                if !result.issues.isEmpty { issues += result.issues }
                if lastUpdate.duration(to: .now) > .milliseconds(200) {
                    updateRows()
                    lastUpdate = .now
                }
            }
            guard !Task.isCancelled else { return }
            measuring = false
            limited = raw.contains { $0.limited }
            updateRows()
            if dirty { fileChanged() }
        }
    }
    func toggleAutoSizes() {
        autoSizes.toggle()
        UserDefaults.standard.set(autoSizes, forKey: "autoSizes")
        reload()
    }
    func cancelLoad() {
        if measuring {
            sizeTask?.cancel()
            measuring = false
            limited = true
            return
        }
        loadTask?.cancel()
        loading = nil
        if location.recursive {
            clearSearch()
        } else if raw.isEmpty {
            failed = true
            if let folder { issues = [Issue(folder, message: l("Reading cancelled", "Okuma durduruldu"))] }
        }
    }
    private func watch(_ url: URL) {
        let fd = Darwin.open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .revoke], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self, self.folder?.path == url.path else { return }
            self.fileChanged()
        }
        source.setCancelHandler { Darwin.close(fd) }
        watcher = source
        source.resume()
    }
    private func fileChanged() {
        dirty = true
        pendingChange?.cancel()
        pendingChange = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, loading == nil, operation == nil else { return }
            if !location.recursive && !measuring { reload() }
            treeRevision += 1
        }
    }
    func eject(_ disk: Drive) {
        guard disk.canEject, operation == nil, ejecting == nil else { return }
        let alert = NSAlert()
        alert.messageText = l("Eject “\(disk.name)”?", "“\(disk.name)” çıkarılsın mı?")
        alert.informativeText =
            l(
                "Finish all work on this drive first. macOS will not force an eject.",
                "Önce bu diskteki işlerin bitmesini bekle. Disk zorla çıkarılmayacak.") + "\n" + disk.id
        alert.addButton(withTitle: l("Cancel", "Vazgeç")).keyEquivalent = "\r"
        alert.addButton(withTitle: l("Eject", "Çıkar"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        ejecting = disk.id
        operation = l("Ejecting…", "Çıkarılıyor…")
        if let folder, disk.contains(folder) { navigate(nil) }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    guard
                        Drive.mounted().contains(where: {
                            $0.canEject && $0.id == disk.id && $0.name == disk.name && $0.total == disk.total
                        })
                    else { throw OperationFailure(l("Drive changed", "Disk değişti")) }
                    try NSWorkspace.shared.unmountAndEjectDevice(at: disk.url)
                }.value
                for i in tabs.indices {
                    if let url = tabs[i].current.url, disk.contains(url) { tabs[i].current = Location() }
                    tabs[i].back.removeAll { $0.url.map(disk.contains) == true }
                    tabs[i].forward.removeAll { $0.url.map(disk.contains) == true }
                }
            } catch { report([Issue(disk.url, error)]) }
            ejecting = nil
            operation = nil
            refreshDrives(force: true)
        }
    }
    func report(_ errors: [Issue]) {
        guard !errors.isEmpty else { return }
        issues.append(contentsOf: errors)
        showIssues = true
    }
}

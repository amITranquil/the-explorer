import AppKit
import SwiftUI

@MainActor
final class Command: NSMenuItem {
    let perform: @MainActor () -> Void
    init(
        _ title: String, key: String, modifiers: NSEvent.ModifierFlags, enabled: Bool,
        perform: @escaping @MainActor () -> Void
    ) {
        self.perform = perform
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
        isEnabled = enabled
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { perform() }
}
@MainActor extension NSMenu {
    func item(
        _ title: String, _ key: String = "", _ flags: NSEvent.ModifierFlags = .command,
        enabled: Bool = true, action: @escaping @MainActor () -> Void
    ) {
        addItem(Command(title, key: key, modifiers: flags, enabled: enabled, perform: action))
    }
    func section(_ title: String) -> NSMenu {
        let menu = NSMenu(title: title)
        let item = NSMenuItem()
        addItem(item)
        item.submenu = menu
        return menu
    }
    func divider() { addItem(.separator()) }
}
extension Explorer {
    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let item = selected.first {
            menu.item(l("Open", "Aç")) { self.open(item) }
            if item.folder && !item.link {
                menu.item(
                    l("Calculate Selected Folder Sizes", "Seçili klasörlerin boyutunu hesapla"), enabled: canMeasure
                ) { self.measureSelection() }
            }
            if item.navigable {
                menu.item(l("Open in New Tab", "Yeni sekmede aç")) { self.newTab(item.url) }
                menu.item(
                    pins.contains(item.id)
                        ? l("Unpin", "Sabitlemeyi kaldır") : l("Pin to Quick Access", "Hızlı erişime sabitle")
                ) { self.pin(item.url) }
            } else {
                menu.item(l("Open With…", "Birlikte aç…")) { self.openWith() }
                if item.package {
                    menu.item(l("Show Package Contents", "Paket içeriğini göster")) { self.navigate(item.url) }
                }
            }
            if location.recursive {
                menu.item(l("Open File Location", "Dosya konumunu aç")) {
                    self.navigate(item.url.deletingLastPathComponent(), select: [item.id])
                }
            }
            menu.item(l("Quick Look", "Hızlı Bakış")) { self.previewSelected() }
            menu.divider()
            menu.item(l("Cut", "Kes"), "x", enabled: canWrite) { self.copy(cutting: true) }
            menu.item(l("Copy", "Kopyala"), "c") { self.copy() }
            menu.item(l("Copy Path", "Yolu kopyala"), "c", [.command, .option]) { self.copyPath() }
            menu.item(l("Rename…", "Yeniden adlandır…"), enabled: canWrite && selection.count == 1) { self.rename() }
            menu.item(l("Move to Trash…", "Çöp Sepeti’ne taşı…"), enabled: canWrite) { self.trash() }
            menu.divider()
            menu.item(l("Get Info", "Bilgi ver"), "i") { self.properties() }
        } else {
            menu.item(l("New Folder…", "Yeni klasör…"), enabled: canWrite) { self.create(folder: true) }
            menu.item(l("New File…", "Yeni dosya…"), enabled: canWrite) { self.create(folder: false) }
            menu.item(l("Paste", "Yapıştır"), "v", enabled: canWrite && clipboardHasFiles) { self.paste() }
            menu.item(l("Calculate Folder Sizes", "Klasör boyutlarını hesapla"), enabled: canMeasure) {
                self.reload(measure: true)
            }
            menu.item(l("Refresh", "Yenile"), "r") { self.refresh() }
        }
        return menu
    }
    func installMenus() {
        let bar = NSMenu()
        let app = bar.section(appName)
        app.addItem(
            withTitle: l("About ", "Hakkında · ") + appName,
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.divider()
        app.addItem(withTitle: l("Hide", "Gizle"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: l("Quit", "Çık"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = bar.section(l("File", "Dosya"))
        file.item(l("New Tab", "Yeni sekme"), "t") { self.newTab() }
        file.item(l("Close Tab", "Sekmeyi kapat"), "w") { self.closeTab(self.active) }
        file.divider()
        file.item(l("New Folder…", "Yeni klasör…"), "n", [.command, .shift]) { self.create(folder: true) }
        file.item(l("New File…", "Yeni dosya…")) { self.create(folder: false) }
        file.item(l("Open", "Aç"), "o") { if let e = self.selected.first { self.open(e) } }
        file.item(l("Rename…", "Yeniden adlandır…")) { self.rename() }
        file.item(l("Get Info", "Bilgi ver"), "i") { self.properties() }
        file.item(l("Move to Trash…", "Çöp Sepeti’ne taşı…")) { self.trash() }
        let edit = bar.section(l("Edit", "Düzen"))
        edit.addItem(withTitle: l("Undo Typing", "Yazmayı geri al"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.divider()
        for (title, code, action, work) in [
            (l("Cut", "Kes"), "x", #selector(NSText.cut(_:)), { self.copy(cutting: true) }),
            (l("Copy", "Kopyala"), "c", #selector(NSText.copy(_:)), { self.copy() }),
            (l("Paste", "Yapıştır"), "v", #selector(NSText.paste(_:)), { self.paste() }),
            (
                l("Select All", "Tümünü seç"), "a", #selector(NSText.selectAll(_:)),
                { self.selection = Set(self.rows.map(\.id)) }
            ),
        ] {
            edit.item(title, code) {
                if NSApp.keyWindow?.firstResponder is NSTextView {
                    NSApp.sendAction(action, to: nil, from: nil)
                } else {
                    work()
                }
            }
        }
        edit.item(l("Copy Path", "Yolu kopyala"), "c", [.command, .option]) { self.copyPath() }
        let view = bar.section(l("View", "Görünüm"))
        view.item(l("Details", "Ayrıntılar"), "1") { self.tabs[self.active].grid = false }
        view.item(l("Icons", "Simgeler"), "2") { self.tabs[self.active].grid = true }
        view.item(l("Toggle Hidden Files", "Gizli dosyaları göster/gizle"), ".", [.command, .shift]) {
            self.toggleHidden()
        }
        view.item(l("Refresh", "Yenile"), "r") { self.refresh() }
        let go = bar.section(l("Go", "Git"))
        go.item(computer) { self.navigate(nil) }
        go.item(l("Back", "Geri"), "[") { self.history(back: true) }
        go.item(l("Forward", "İleri"), "]") { self.history(back: false) }
        go.item(l("Up", "Üst klasör")) { self.up() }
        go.item(l("Go to Folder", "Klasöre git"), "l") { self.focusRequest = .address }
        go.item(l("Search", "Ara"), "f") { self.focusRequest = .search }
        NSApp.mainMenu = bar
    }
}

@main
@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let explorer = Explorer()
    var window: NSWindow!
    var monitor: Any?
    static func main() {
        let app = NSApplication.shared
        let delegate = Application()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1152, height: 716),
            styleMask: [.titled, .resizable, .miniaturizable, .closable, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "\(computer) — \(appName)"
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: 900, height: 538)
        let content = NSHostingView(rootView: Shell().environmentObject(explorer).preferredColorScheme(.dark))
        content.safeAreaRegions = []
        content.sizingOptions = []
        window.contentView = content
        explorer.window = window
        explorer.installMenus()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.explorer.handle(event) == true ? nil : event
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        explorer.start()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if explorer.operation != nil {
            NSSound.beep()
            return false
        }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        explorer.operation == nil ? .terminateNow : .terminateCancel
    }
}

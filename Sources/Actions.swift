import AppKit

extension Explorer {
    func prompt(_ title: String, initial: String, keepExtension: Bool = false) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(string: initial)
        field.frame = NSRect(x: 0, y: 0, width: 340, height: 25)
        alert.accessoryView = field
        alert.addButton(withTitle: l("OK", "Tamam"))
        alert.addButton(withTitle: l("Cancel", "Vazgeç"))
        alert.window.initialFirstResponder = field
        let length = (keepExtension ? (initial as NSString).deletingPathExtension : initial).utf16.count
        DispatchQueue.main.async {
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
    func create(folder isFolder: Bool) {
        guard canWrite, let folder else { return }
        let title = isFolder ? l("New Folder", "Yeni klasör") : l("New File", "Yeni dosya")
        guard let name = prompt(title, initial: isFolder ? title : title + ".txt", keepExtension: !isFolder) else {
            return
        }
        perform(title) {
            do { return Changes(targets: [try Files.create(in: folder, name: name, folder: isFolder)]) } catch {
                return Changes(issues: [Issue(folder, error)])
            }
        }
    }
    func rename() {
        guard canWrite, selected.count == 1, let entry = selected.first else { return }
        let title = l("Rename", "Yeniden adlandır")
        guard let name = prompt(title, initial: entry.name, keepExtension: !entry.folder) else { return }
        perform(title) {
            do { return Changes(targets: [try Files.rename(entry.url, name: name)]) } catch {
                return Changes(issues: [Issue(entry.url, error)])
            }
        }
    }
    func trash() {
        guard canWrite, !selection.isEmpty else { return }
        let urls = selected.map(\.url)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = l(
            "Move \(urls.count) item(s) to the Trash?", "\(urls.count) öğe Çöp Sepeti’ne taşınsın mı?")
        alert.informativeText = urls.prefix(6).map(\.path).joined(separator: "\n") + (urls.count > 6 ? "\n…" : "")
        alert.addButton(withTitle: l("Cancel", "Vazgeç")).keyEquivalent = "\r"
        alert.addButton(withTitle: l("Move to Trash", "Çöp Sepeti’ne taşı")).hasDestructiveAction = true
        let confirmed = alert.runModal() == .alertSecondButtonReturn
        guard confirmed else { return }
        perform(l("Moving to Trash…", "Çöp Sepeti’ne taşınıyor…")) { Files.trash(urls, confirmed: confirmed) }
    }

    private func perform(_ description: String, work: @Sendable @escaping () -> Changes) {
        guard operation == nil else { return }
        operation = description
        let original = folder?.path
        Task {
            let changes = await Task.detached(priority: .userInitiated, operation: work).value
            operation = nil
            treeRevision += 1
            refreshDrives()
            if let folder, folder.path == original {
                let targets = changes.targets.filter { $0.deletingLastPathComponent().path == folder.path }
                if !targets.isEmpty {
                    tabs[active].current.search = ""
                    tabs[active].current.recursive = false
                    selection = Set(targets.map(\.path))
                }
                reload()
            }
            if !changes.issues.isEmpty {
                let alert = NSAlert()
                alert.messageText = l("Some items could not be processed", "Bazı öğeler işlenemedi")
                alert.informativeText = changes.issues.prefix(6).map { $0.url.path + "\n" + $0.reason }.joined(
                    separator: "\n\n")
                alert.runModal()
            }
        }
    }

    func copy(cutting: Bool = false) {
        guard !selection.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(selected.map { $0.url as NSURL })
        cut = cutting ? selection : []
        cutCount = cutting ? pb.changeCount : nil
    }
    func copyPath(_ urls: [URL]? = nil) {
        let list = urls ?? (selection.isEmpty ? [folder].compactMap { $0 } : selected.map(\.url))
        guard !list.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(list.map(\.path).joined(separator: "\n"), forType: .string)
        cut = []
        cutCount = nil
    }
    func paste(move: Bool = false) {
        let pb = NSPasteboard.general
        guard canWrite, let folder,
            let urls = pb.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL]
        else { return }
        let wasCut = cutCount == pb.changeCount && Set(urls.map(\.path)) == cut
        transfer(urls, into: folder, move: wasCut || move)
        cutCount = nil
        cut = []
    }
    func transfer(_ urls: [URL], into target: URL, move: Bool) {
        guard !urls.isEmpty, urls.allSatisfy(\.isFileURL), operation == nil else { return }
        perform(move ? l("Moving…", "Taşınıyor…") : l("Copying…", "Kopyalanıyor…")) {
            Files.transfer(urls, into: target, move: move)
        }
    }

    func properties() {
        guard let entry = selected.first else { return }
        let alert = NSAlert()
        alert.icon = NSWorkspace.shared.icon(forFile: entry.id)
        alert.messageText = entry.name
        let size =
            entry.folder && entry.logicalSize == nil && !entry.partial && !entry.limited
            ? l("Use Calculate Folder Sizes", "Klasör boyutlarını hesapla") : entry.sizeDetails
        alert.informativeText = [entry.type, size, entry.date?.formatted(), entry.id].compactMap { $0 }.joined(
            separator: "\n")
        alert.addButton(withTitle: l("Close", "Kapat"))
        alert.addButton(withTitle: l("Copy Path", "Yolu kopyala"))
        if alert.runModal() == .alertSecondButtonReturn { copyPath([entry.url]) }
    }
    func openWith() {
        guard let file = selected.first?.url else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        guard panel.runModal() == .OK, let app = panel.url else { return }
        Task {
            do {
                try await NSWorkspace.shared.open(
                    [file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } catch { report([Issue(file, error)]) }
        }
    }
    func previewSelected() {
        if let url = selected.first?.url { preview = url }
    }

    func handle(_ event: NSEvent) -> Bool {
        guard window?.isKeyWindow == true, window?.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        let editing = window?.firstResponder is NSTextView
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command {
            switch key {
            case "l": focusRequest = .address
            case "f": focusRequest = .search
            case "t": newTab()
            case "w": closeTab(active)
            case "r": refresh()
            case "[": history(back: true)
            case "]": history(back: false)
            case "1": tabs[active].grid = false
            case "2": tabs[active].grid = true
            case "a" where !editing: selection = Set(rows.map(\.id))
            case "c" where !editing: copy()
            case "x" where !editing: copy(cutting: true)
            case "v" where !editing: paste()
            case "i" where !editing: properties()
            case "o" where !editing: if let item = selected.first { open(item) }
            default:
                if event.keyCode == 126 {
                    up()
                } else if event.keyCode == 51 && !editing {
                    trash()
                } else {
                    return false
                }
            }
        } else if flags == [.command, .shift] && key == "n" {
            create(folder: true)
        } else if flags == [.command, .shift] && event.keyCode == 47 {
            toggleHidden()
        } else if flags == [.command, .option] && key == "c" {
            copyPath()
        } else if flags == [.command, .option] && key == "v" && !editing {
            paste(move: true)
        } else if flags == .option && event.keyCode == 123 {
            history(back: true)
        } else if flags == .option && event.keyCode == 124 {
            history(back: false)
        } else if flags == .option && event.keyCode == 126 {
            up()
        } else if (flags == .control || flags == [.control, .shift]) && event.keyCode == 48 {
            activate((active + (flags.contains(.shift) ? -1 : 1) + tabs.count) % tabs.count)
        } else if flags.isEmpty && !editing {
            switch event.keyCode {
            case 36, 76: if let item = selected.first { open(item) } else { return false }
            case 49: previewSelected()
            case 51: up()
            case 117: trash()
            case 120: rename()
            case 96: refresh()
            case 53:
                if loading != nil || measuring {
                    cancelLoad()
                } else if !query.isEmpty {
                    clearSearch()
                } else {
                    selection = []
                }
            case 123...126 where tab.grid:
                let i = rows.firstIndex { selection.contains($0.id) } ?? -1
                let step = [123: -1, 124: 1, 125: gridColumns, 126: -gridColumns][Int(event.keyCode)] ?? 1
                if !rows.isEmpty { selection = [rows[min(rows.count - 1, max(0, i < 0 ? 0 : i + step))].id] }
            default: return false
            }
        } else {
            return false
        }
        return true
    }
}

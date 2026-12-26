import QuickLook
import QuickLookUI
import SwiftUI
import _QuickLook_SwiftUI

struct DragArea: NSViewRepresentable {
    final class Area: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ nsView: Area, context: Context) {}
}

struct Tabs: View {
    @EnvironmentObject var model: Explorer
    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 3) {
                        ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                            HStack(spacing: 0) {
                                Button {
                                    model.activate(index)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: tab.current.url == nil ? "desktopcomputer" : "folder.fill")
                                            .foregroundStyle(Paint.blue)
                                        Text(model.title(tab.current.url)).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 1)
                                    }.padding(.leading, 13).frame(maxWidth: .infinity, minHeight: 38)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button {
                                    model.closeTab(index)
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Paint.muted).frame(width: 23, height: 23)
                                }.buttonStyle(Hover()).help(l("Close Tab", "Sekmeyi kapat") + "  ⌘W")
                            }.padding(.trailing, 9).frame(width: model.tabs.count > 3 ? 162 : 219, height: 42)
                                .background(
                                    model.active == index ? Paint.base : .clear,
                                    in: UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10)
                                )
                                .id(tab.id)
                                .help(tab.current.url?.path ?? computer)
                        }
                        ActionIcon("plus", l("New Tab", "Yeni sekme") + "  ⌘T") { model.newTab() }
                    }
                }.scrollIndicators(.hidden)
                    .onChange(of: model.tab.id) { _, id in reader.scrollTo(id) }
                    .frame(maxWidth: CGFloat(model.tabs.count * (model.tabs.count > 3 ? 165 : 222) + 45))
            }
            DragArea().frame(minWidth: 55, maxWidth: .infinity)
            if model.tabs.count > 3 {
                Menu {
                    ForEach(Array(model.tabs.enumerated()), id: \.element.id) { index, tab in
                        Button(model.title(tab.current.url)) { model.activate(index) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }.menuStyle(.borderlessButton).fixedSize()
            }
        }.frame(height: 42).padding(.horizontal, 9).padding(.top, 7).background(Paint.side)
    }
}

struct AddressBar: View {
    @EnvironmentObject var model: Explorer
    @State private var address = ""
    @State private var editing = false
    @FocusState private var focus: Field?
    private var crumbs: [URL] {
        guard var path = model.folder else { return [] }
        var result = [URL]()
        while true {
            result.append(path)
            if path.path == "/" || path.path == model.drive?.id { break }
            let parent = path.deletingLastPathComponent()
            if parent.path == path.path { break }
            path = parent
        }
        return result.reversed()
    }
    func beginEdit() {
        address = model.folder?.path ?? ""
        editing = true
        DispatchQueue.main.async {
            focus = .address
            DispatchQueue.main.async { (model.window?.firstResponder as? NSTextView)?.selectAll(nil) }
        }
    }
    @ViewBuilder var pathContents: some View {
        if editing {
            TextField(l("Go to folder…", "Klasöre git…"), text: $address)
                .textFieldStyle(.plain).focused($focus, equals: .address)
                .onSubmit {
                    editing = false
                    focus = nil
                    model.go(address)
                }
                .onExitCommand {
                    editing = false
                    focus = nil
                }
                .padding(.horizontal, 12)
        } else {
            HStack(spacing: 3) {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: 1) {
                            Button {
                                model.navigate(nil)
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "desktopcomputer").foregroundStyle(Paint.muted)
                                    Text(computer)
                                }.padding(.horizontal, 6).frame(height: 24)
                            }.buttonStyle(Hover())
                            ForEach(crumbs, id: \.path) { crumb in
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(Paint.muted)
                                Button {
                                    model.navigate(crumb)
                                } label: {
                                    Text(model.title(crumb)).lineLimit(1).truncationMode(.middle)
                                        .frame(maxWidth: 210).padding(.horizontal, 5).frame(height: 24)
                                }.buttonStyle(Hover()).id(crumb.path).help(crumb.path)
                                    .contextMenu { FolderMenu(url: crumb) }
                            }
                        }.frame(height: 34)
                    }.scrollIndicators(.hidden)
                        .onChange(of: model.folder, initial: true) { _, url in
                            if let url { DispatchQueue.main.async { reader.scrollTo(url.path, anchor: .trailing) } }
                        }
                }
                Button(action: beginEdit) {
                    Image(systemName: "pencil").font(.system(size: 12)).foregroundStyle(Paint.muted)
                        .frame(width: 23, height: 25)
                }.buttonStyle(Hover()).help(l("Edit Path", "Adresi düzenle") + "  ⌘L")
            }.padding(.horizontal, 6).contentShape(Rectangle()).onTapGesture { beginEdit() }
        }
    }
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                ActionIcon("arrow.left", l("Back", "Geri")) { model.history(back: true) }.disabled(
                    model.tab.back.isEmpty)
                ActionIcon("arrow.right", l("Forward", "İleri")) { model.history(back: false) }.disabled(
                    model.tab.forward.isEmpty)
                ActionIcon("arrow.up", l("Up", "Üst klasör")) { model.up() }.disabled(model.folder == nil)
                ActionIcon("arrow.clockwise", l("Refresh", "Yenile") + "  ⌘R") { model.refresh() }
            }
            pathContents.frame(maxWidth: .infinity).frame(height: 34)
                .background(Paint.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(editing ? Paint.blue : Paint.stroke))
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Paint.muted)
                TextField(
                    model.folder == nil
                        ? l("Search drives or folders", "Disk veya klasör ara")
                        : l("Search this folder", "Klasörde ara"),
                    text: Binding(get: { model.query }, set: { model.editSearch($0) })
                )
                .focused($focus, equals: .search)
                .textFieldStyle(.plain).onSubmit { model.search() }
                .onExitCommand {
                    focus = nil
                    model.clearSearch()
                }
                if !model.query.isEmpty {
                    Button {
                        model.clearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Paint.muted)
                    }
                    .buttonStyle(.plain)
                }
            }.padding(.horizontal, 11).frame(minWidth: 167, idealWidth: 225, maxWidth: 225).frame(height: 34)
                .background(Paint.panel, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(focus == .search ? Paint.blue : Paint.stroke))
                .help(l("Press Return to search subfolders", "Alt klasörlerde de aramak için Enter’a bas") + "  ⌘F")
        }.padding(.horizontal, 14).frame(height: 54)
            .onChange(of: focus) { _, value in if value != .address { editing = false } }
            .onChange(of: model.focusRequest) { _, value in
                if value == .address { beginEdit() }
                if value == .search { focus = .search }
                model.focusRequest = nil
            }
    }
}

struct CommandsBar: View {
    @EnvironmentObject var model: Explorer
    var divider: some View { Divider().frame(height: 21).padding(.horizontal, 4) }
    var body: some View {
        HStack(spacing: 3) {
            Menu {
                Button(l("Folder", "Klasör")) { model.create(folder: true) }
                Button(l("File", "Dosya")) { model.create(folder: false) }
            } label: {
                Label(l("New", "Yeni"), systemImage: "plus.circle")
            }
            .menuStyle(.borderlessButton).fixedSize().disabled(!model.canWrite)
            divider
            Group {
                ActionIcon("scissors", l("Cut", "Kes") + "  ⌘X") { model.copy(cutting: true) }.disabled(!model.canWrite)
                ActionIcon("doc.on.doc", l("Copy", "Kopyala") + "  ⌘C") { model.copy() }
            }.disabled(model.selection.isEmpty)
            ActionIcon("doc.on.clipboard", l("Paste", "Yapıştır") + "  ⌘V") { model.paste() }.disabled(!model.canWrite)
            ActionIcon("pencil", l("Rename", "Yeniden adlandır") + "  F2") { model.rename() }
                .disabled(model.selection.count != 1 || !model.canWrite)
            ActionIcon("trash", l("Move to Trash", "Çöp Sepeti’ne taşı") + "  ⌘⌫") { model.trash() }
                .disabled(!model.canWrite || model.selection.isEmpty)
            divider
            ActionIcon("eye", l("Quick Look", "Hızlı Bakış")) { model.previewSelected() }.disabled(
                model.selection.isEmpty)
            Button {
                model.reload(measure: true)
            } label: {
                Label(l("Folder sizes", "Boyutları hesapla"), systemImage: "chart.bar.xaxis").padding(.horizontal, 7)
                    .frame(height: 30)
            }.buttonStyle(Hover()).disabled(!model.canMeasure).help(l("Include hidden files", "Gizli dosyalar dahil"))
            Spacer(minLength: 2)
            Menu {
                ForEach(SortKey.allCases, id: \.self) { key in
                    let title = key == .size ? model.sizeMetric.label : key.label
                    Button {
                        model.sort(key)
                    } label: {
                        if model.tab.order.key == key {
                            Label(title, systemImage: model.tab.order.ascending ? "arrow.up" : "arrow.down")
                        } else {
                            Text(title)
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }.menuStyle(.borderlessButton)
                .fixedSize().help(l("Sort", "Sırala"))
            divider
            ActionIcon("list.bullet", l("Details", "Ayrıntılar") + "  ⌘1", on: !model.tab.grid) {
                model.tabs[model.active].grid = false
            }
            ActionIcon("square.grid.2x2", l("Icons", "Simgeler") + "  ⌘2", on: model.tab.grid) {
                model.tabs[model.active].grid = true
            }
            Menu {
                Button {
                    model.toggleHidden()
                } label: {
                    Label(
                        l("Show Hidden Files", "Gizli dosyaları göster"),
                        systemImage: model.hidden ? "checkmark" : "eye.slash")
                }
                Button {
                    model.toggleAutoSizes()
                } label: {
                    Label(
                        l("Automatic Folder Sizes", "Klasör boyutlarını otomatik hesapla"),
                        systemImage: model.autoSizes ? "checkmark" : "folder")
                }
                Picker(l("Size column", "Boyut sütunu"), selection: $model.sizeMetric) {
                    ForEach(SizeMetric.allCases, id: \.self) { metric in
                        Text(metric.label).tag(metric)
                    }
                }
                if !model.selection.isEmpty {
                    Button(l("Copy Selected Paths", "Seçili yolları kopyala")) { model.copyPath() }
                }
                if let folder = model.folder { FolderMenu(url: folder) }
                Button(l("Get Info", "Bilgi ver")) { model.properties() }.disabled(model.selection.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }.padding(.horizontal, 16).frame(height: 44)
    }
}

struct Warnings: View {
    @EnvironmentObject var model: Explorer
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(l("Access and file errors", "Erişim ve dosya hataları")).font(.title2.bold())
            Text(
                l(
                    "Unavailable items are not counted as empty. Check Privacy & Security → Files and Folders in System Settings.",
                    "Okunamayan öğeler boş sayılmadı. Sistem Ayarları → Gizlilik ve Güvenlik → Dosyalar ve Klasörler bölümünü kontrol et."
                )
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(model.issues) { issue in
                VStack(alignment: .leading, spacing: 4) {
                    Text(issue.url.path).fontWeight(.medium).textSelection(.enabled)
                    Text(issue.reason).foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(.vertical, 4)
            }
            HStack {
                Button(l("Copy Paths", "Yolları kopyala")) { model.copyPath(model.issues.map(\.url)) }
                Spacer()
                Button(l("Close", "Kapat")) { model.showIssues = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 600, height: 400)
    }
}

struct BrowserPane: View {
    @EnvironmentObject var model: Explorer
    let directory: URL
    var body: some View {
        CommandsBar()
        Divider()
        if !model.query.isEmpty {
            HStack {
                Image(systemName: "magnifyingglass")
                Text(
                    model.location.recursive
                        ? l("Including subfolders", "Alt klasörler dahil")
                        : l("Press Return to search subfolders", "Alt klasörlerde de aramak için Enter’a bas"))
                Spacer()
                Button(l("Clear", "Temizle")) { model.clearSearch() }.buttonStyle(.plain)
            }.padding(.horizontal, 16).frame(height: 31).background(Color.blue.opacity(0.11))
        }
        if let issue = model.issues.first {
            Button {
                model.showIssues = true
            } label: {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(l("Unreadable", "Okunamadı") + "  ·  " + issue.url.path).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(l("Details", "Ayrıntılar") + " (\(model.issues.count))")
                }.padding(.horizontal, 16).frame(height: 36).foregroundStyle(.orange)
                    .background(Color.orange.opacity(0.1))
            }.buttonStyle(.plain)
        }
        ZStack {
            if model.tab.grid { Icons(directory: directory) } else { Details() }
            if model.rows.isEmpty {
                if model.failed {
                    VStack(spacing: 12) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.largeTitle)
                        Text(l("Unable to read this folder", "Klasör okunamadı")).font(.headline)
                        Text(model.issues.first?.reason ?? "").foregroundStyle(Paint.muted)
                        Button(l("Retry", "Yeniden dene")) { model.refresh() }
                    }.padding()
                } else if model.loading == nil {
                    VStack(spacing: 10) {
                        Image(systemName: model.query.isEmpty ? "folder" : "magnifyingglass").font(.largeTitle)
                        Text(
                            model.query.isEmpty
                                ? l("This folder is empty", "Bu klasör boş") : l("No results", "Sonuç yok"))
                    }.allowsHitTesting(false).foregroundStyle(Paint.muted)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Footer: View {
    @EnvironmentObject var model: Explorer
    var summary: String {
        if model.folder == nil { return "\(model.drives.count)" + l(" drives  ·  6 folders", " disk  ·  6 klasör") }
        if model.selection.isEmpty { return "\(model.rows.count)" + l(" items", " öğe") }
        let items = model.selected
        var text = "\(items.count)" + l(" selected", " seçili")
        let metric = model.sizeMetric
        if items.allSatisfy({ $0.size(metric) != nil && !$0.partial }) {
            text += "  ·  " + metric.label + " " + bytes(items.reduce(0) { $0 + ($1.size(metric) ?? 0) })
        }
        return text
    }
    var body: some View {
        HStack(spacing: 10) {
            if let message = model.operation ?? model.loading
                ?? (model.measuring ? l("Calculating sizes…", "Boyutlar hesaplanıyor…") : nil)
            {
                ProgressView().controlSize(.small)
                Text(message)
                if model.operation == nil {
                    Button(l("Cancel", "Durdur")) { model.cancelLoad() }.buttonStyle(.plain).foregroundStyle(Paint.blue)
                }
            } else {
                Text(summary)
                if model.limited {
                    Button(l("Incomplete sizes · Finish", "Eksik boyutlar · Tamamla")) { model.reload(measure: true) }
                        .buttonStyle(.plain).foregroundStyle(.orange)
                }
            }
            Spacer()
            if let drive = model.drive {
                Text(drive.name + "  ·  " + drive.freeText).lineLimit(1)
            } else {
                Text(l("Auto-refresh on", "Otomatik yenileme açık"))
            }
        }.font(.system(size: 12)).foregroundStyle(Paint.muted).padding(.horizontal, 18).frame(height: 36)
    }
}

struct Shell: View {
    @EnvironmentObject var model: Explorer
    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 232)
            Divider()
            VStack(spacing: 0) {
                Tabs()
                AddressBar()
                Divider()
                if let folder = model.folder { BrowserPane(directory: folder) } else { Overview() }
                Divider()
                Footer()
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Paint.base)
        }.foregroundStyle(Paint.text).background(Paint.side).ignoresSafeArea()
            .sheet(isPresented: $model.showIssues) { Warnings().environmentObject(model) }
            .quickLookPreview($model.preview)
    }
}

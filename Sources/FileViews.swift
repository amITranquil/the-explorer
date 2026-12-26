import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class FileTable: NSTableView {
    weak var model: Explorer?
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model else { return nil }
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index >= 0 {
            if !selectedRowIndexes.contains(index) { selectRowIndexes([index], byExtendingSelection: false) }
        } else {
            deselectAll(nil)
        }
        return model.contextMenu()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 {
            if let entry = model?.selected.first { model?.open(entry) }
        } else {
            super.keyDown(with: event)
        }
    }
}

struct Details: NSViewRepresentable {
    @EnvironmentObject var model: Explorer

    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let table = FileTable()
        table.model = model
        table.style = .inset
        table.rowHeight = 31
        table.intercellSpacing = NSSize(width: 12, height: 2)
        table.backgroundColor = NSColor(red: 0.125, green: 0.137, blue: 0.157, alpha: 1)
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.usesAlternatingRowBackgroundColors = false
        table.focusRingType = .none
        for (key, width) in [(SortKey.name, 300.0), (.date, 156), (.type, 145), (.size, 136), (.path, 220)] {
            let column = NSTableColumn(identifier: .init(key.rawValue))
            column.title = key.label
            column.width = width
            column.minWidth = key == .name ? 182 : 82
            column.resizingMask = key == .name ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            column.sortDescriptorPrototype = NSSortDescriptor(
                key: key.rawValue, ascending: key != .size && key != .date)
            if key == .size { column.headerCell.alignment = .right }
            column.isHidden = key == .path && !model.location.recursive
            table.addTableColumn(column)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClick(_:))
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = table
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? FileTable else { return }
        let c = context.coordinator
        c.updating = true
        defer { c.updating = false }
        let changed = c.path != model.folder?.path
        let refresh = changed || c.revision != model.revision || c.cut != model.cut
        if refresh {
            c.items = model.rows
            c.path = model.folder?.path
            c.revision = model.revision
            c.cut = model.cut
            table.tableColumn(withIdentifier: .init("path"))?.isHidden = !model.location.recursive
            table.tableColumn(withIdentifier: .init("size"))?.title = model.sizeMetric.label
            table.sortDescriptors = [
                NSSortDescriptor(key: model.tab.order.key.rawValue, ascending: model.tab.order.ascending)
            ]
            table.reloadData()
            if changed { scroll.contentView.scroll(to: .zero) }
        }
        let selection = model.selection
        if refresh || selection != c.selection {
            let indexes = IndexSet(c.items.indices.filter { selection.contains(c.items[$0].id) })
            table.selectRowIndexes(indexes, byExtendingSelection: false)
            if let index = indexes.first, selection != c.selection || changed { table.scrollRowToVisible(index) }
            c.selection = selection
        }
        if changed || c.needsFocus {
            c.needsFocus = false
            DispatchQueue.main.async { [weak table] in
                guard let table, let window = table.window, !(window.firstResponder is NSTextView) else { return }
                window.makeFirstResponder(table)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let model: Explorer
        var items: [Entry] = []
        var revision = -1
        var path: String?
        var selection = Set<String>()
        var cut = Set<String>()
        var updating = false
        var needsFocus = true
        let date = DateFormatter()
        init(_ model: Explorer) {
            self.model = model
            date.dateStyle = .medium
            date.timeStyle = .short
        }
        func numberOfRows(in tableView: NSTableView) -> Int { items.count }
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !updating, let table = notification.object as? NSTableView else { return }
            selection = Set(table.selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].id : nil })
            model.selection = selection
        }
        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !updating, let sort = tableView.sortDescriptors.first, let key = sort.key.flatMap(SortKey.init) else {
                return
            }
            model.sort(key, ascending: sort.ascending)
        }
        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            items.indices.contains(row) ? items[row].name : nil
        }
        @objc func doubleClick(_ table: NSTableView) {
            if items.indices.contains(table.clickedRow) { model.open(items[table.clickedRow]) }
        }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard items.indices.contains(row), let id = tableColumn?.identifier,
                let key = SortKey(rawValue: id.rawValue)
            else { return nil }
            let e = items[row]
            let cell: NSTableCellView
            if let old = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView {
                cell = old
            } else {
                cell = NSTableCellView()
                cell.identifier = id
                let label = NSTextField(labelWithString: "")
                label.font = .systemFont(ofSize: key == .name ? 13 : 12)
                label.alignment = key == .size ? .right : .left
                label.lineBreakMode = .byTruncatingMiddle
                label.translatesAutoresizingMaskIntoConstraints = false
                label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                cell.addSubview(label)
                cell.textField = label
                NSLayoutConstraint.activate([
                    label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: key == .name ? 31 : 1),
                    label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -3),
                    label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
                if key == .name {
                    let icon = NSImageView()
                    icon.translatesAutoresizingMaskIntoConstraints = false
                    cell.addSubview(icon)
                    cell.imageView = icon
                    NSLayoutConstraint.activate([
                        icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                        icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                        icon.widthAnchor.constraint(equalToConstant: 22),
                        icon.heightAnchor.constraint(equalToConstant: 22),
                    ])
                }
            }
            var value: String
            switch key {
            case .name:
                value = e.name
                cell.imageView?.image = NSWorkspace.shared.icon(forFile: e.id)
            case .size: value = e.sizeLabel(model.sizeMetric)
            case .type: value = e.type
            case .date: value = e.date.map(date.string(from:)) ?? "—"
            case .path: value = e.url.deletingLastPathComponent().path
            }
            cell.textField?.stringValue = value
            cell.textField?.textColor =
                e.partial && key == .size ? .systemOrange : key == .name ? .labelColor : .secondaryLabelColor
            cell.alphaValue = cut.contains(e.id) ? 0.5 : 1
            cell.toolTip = key == .size ? e.sizeDetails : key == .name ? e.id : value
            return cell
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            items[row].url as NSURL
        }
        func tableView(
            _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard model.canWrite else { return [] }
            let into = items.indices.contains(row) && items[row].navigable && dropOperation == .on
            if !into { tableView.setDropRow(-1, dropOperation: .on) }
            if let source = info.draggingSource as? NSTableView, source === tableView,
                !NSEvent.modifierFlags.contains(.option)
            {
                return into && !source.selectedRowIndexes.contains(row) ? .move : []
            }
            return .copy
        }
        func tableView(
            _ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard let folder = model.folder,
                let urls = info.draggingPasteboard.readObjects(
                    forClasses: [NSURL.self],
                    options: [.urlReadingFileURLsOnly: true]) as? [URL]
            else { return false }
            let into = items.indices.contains(row) && items[row].navigable && dropOperation == .on
            let target = into ? items[row].url : folder
            let moving =
                into && (info.draggingSource as? NSTableView) === tableView && !NSEvent.modifierFlags.contains(.option)
            model.transfer(urls, into: target, move: moving)
            return true
        }
    }
}

struct Icons: View {
    @EnvironmentObject var model: Explorer
    let directory: URL
    @State private var anchor: String?
    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], spacing: 8) {
                        ForEach(model.rows) { entry in
                            if entry.navigable {
                                cell(entry).modifier(DropFolder(url: entry.url))
                            } else {
                                cell(entry)
                            }
                        }
                    }.padding(12).frame(minHeight: geometry.size.height, alignment: .top)
                        .contentShape(Rectangle()).onTapGesture { model.selection = [] }
                }.onChange(of: model.selection) { _, ids in
                    if ids.count == 1, let id = ids.first { reader.scrollTo(id) }
                }
            }.onChange(of: geometry.size.width, initial: true) { _, width in
                model.gridColumns = max(1, Int((width - 18) / 118))
            }
        }.modifier(DropFolder(url: directory))
    }
    func cell(_ item: Entry) -> some View {
        VStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.id)).resizable().aspectRatio(contentMode: .fit)
                .frame(width: 54, height: 54)
            Text(item.name).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                .frame(height: 34, alignment: .top)
            Text(
                item.size(model.sizeMetric) == nil && !item.partial && !item.limited
                    ? "" : item.sizeLabel(model.sizeMetric)
            )
            .font(.caption).foregroundStyle(item.partial ? .orange : Paint.muted)
        }.padding(7).frame(maxWidth: .infinity)
            .background(
                model.selection.contains(item.id) ? Color.blue.opacity(0.3) : Color.clear,
                in: RoundedRectangle(cornerRadius: 9)
            )
            .opacity(model.cut.contains(item.id) ? 0.5 : 1)
            .contentShape(Rectangle()).help(item.id + "\n" + item.sizeDetails)
            .onTapGesture(count: 2) { model.open(item) }
            .onTapGesture {
                model.window?.makeFirstResponder(nil)
                if NSEvent.modifierFlags.contains(.command) {
                    model.selection.formSymmetricDifference([item.id])
                } else if NSEvent.modifierFlags.contains(.shift), let anchor,
                    let a = model.rows.firstIndex(where: { $0.id == anchor }),
                    let b = model.rows.firstIndex(where: { $0.id == item.id })
                {
                    model.selection = Set(model.rows[min(a, b)...max(a, b)].map(\.id))
                } else {
                    model.selection = [item.id]
                }
                anchor = item.id
            }
            .onDrag { NSItemProvider(object: item.url as NSURL) }
            .contextMenu {
                Button(l("Open", "Aç")) { model.open(item) }
                if item.navigable { FolderMenu(url: item.url) }
                if item.folder && !item.link && model.canMeasure {
                    Button(l("Calculate Selected Folder Sizes", "Seçili klasörlerin boyutunu hesapla")) {
                        select(item)
                        model.measureSelection()
                    }
                }
                Divider()
                Button(l("Copy", "Kopyala")) {
                    select(item)
                    model.copy()
                }
                Button(l("Cut", "Kes")) {
                    select(item)
                    model.copy(cutting: true)
                }
                Button(l("Rename", "Yeniden adlandır")) {
                    model.selection = [item.id]
                    model.rename()
                }
                Button(l("Get Info", "Bilgi ver")) {
                    model.selection = [item.id]
                    model.properties()
                }
                Button(l("Move to Trash", "Çöp Sepeti’ne taşı"), role: .destructive) {
                    select(item)
                    model.trash()
                }
            }
    }
    func select(_ item: Entry) {
        if !model.selection.contains(item.id) { model.selection = [item.id] }
    }
}

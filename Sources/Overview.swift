import SwiftUI

enum Paint {
    static let side = Color(red: 0.099, green: 0.11, blue: 0.13)
    static let base = Color(red: 0.125, green: 0.137, blue: 0.157)
    static let panel = Color(red: 0.157, green: 0.173, blue: 0.196)
    static let stroke = Color.white.opacity(0.105)
    static let text = Color(red: 0.93, green: 0.95, blue: 0.98)
    static let muted = Color(red: 0.67, green: 0.71, blue: 0.77)
    static let blue = Color(red: 0.39, green: 0.68, blue: 1)
    static let teal = Color(red: 0.14, green: 0.77, blue: 0.68)
}

extension Drive {
    var color: Color {
        if low { return (used ?? 0) >= 0.97 ? .red : .orange }
        return external || network ? Paint.teal : Color(red: 0.31, green: 0.62, blue: 0.98)
    }
    var freeText: String { free == nil ? l("Space unavailable", "Alan bilgisi yok") : bytes(free) + l(" free", " boş") }
    var hint: String {
        url.path + "\n"
            + l(
                "Available space reported by macOS. Estimates including purgeable space can differ.",
                "macOS’un bildirdiği boş alan. Silinebilir alanı dahil eden araçlarda farklı görünebilir.")
    }
}

struct Hover: ButtonStyle {
    var radius: CGFloat = 7
    var selected = false
    func makeBody(configuration: Configuration) -> some View {
        HoverContent(configuration: configuration, radius: radius, selected: selected)
    }
    struct HoverContent: View {
        let configuration: Configuration
        let radius: CGFloat
        let selected: Bool
        @Environment(\.isEnabled) var enabled
        @State var over = false
        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .background(
                    selected
                        ? Color.blue.opacity(0.23)
                        : Color.white.opacity(
                            configuration.isPressed ? 0.13 : over && enabled ? 0.065 : 0),
                    in: RoundedRectangle(cornerRadius: radius)
                )
                .foregroundStyle(selected ? Paint.blue : Paint.text)
                .opacity(enabled ? 1 : 0.36)
                .onHover { over = $0 }
        }
    }
}

struct ActionIcon: View {
    let symbol: String
    let title: String
    var on = false
    let action: () -> Void
    init(_ symbol: String, _ title: String, on: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.on = on
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 31, height: 30)
        }.buttonStyle(Hover(selected: on)).help(title).accessibilityLabel(title)
    }
}

struct SpaceBar: View {
    let drive: Drive
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                if let used = drive.used {
                    Capsule().fill(drive.color).frame(width: proxy.size.width * used)
                }
            }
        }.accessibilityLabel(l("Used", "Dolu") + " " + drive.percent)
    }
}

struct FolderMenu: View {
    @EnvironmentObject var model: Explorer
    let url: URL
    var body: some View {
        Button(l("Open in New Tab", "Yeni sekmede aç")) { model.newTab(url) }
        Button(
            model.pins.contains(url.path)
                ? l("Unpin", "Sabitlemeyi kaldır") : l("Pin to Quick Access", "Hızlı erişime sabitle")
        ) { model.pin(url) }
        Button(l("Copy Path", "Yolu kopyala")) { model.copyPath([url]) }
    }
}

struct DropFolder: ViewModifier {
    @EnvironmentObject var model: Explorer
    let url: URL
    @State var targeted = false
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: 8).stroke(targeted ? Paint.blue : .clear, lineWidth: 2))
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.allSatisfy(\.isFileURL), !urls.isEmpty else { return false }
                model.transfer(urls, into: url, move: false)
                return true
            } isTargeted: {
                targeted = $0
            }
    }
}

struct DriveTile: View {
    @EnvironmentObject var model: Explorer
    let disk: Drive
    var compact = false
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                model.navigate(disk.url)
            } label: {
                VStack(alignment: .leading, spacing: compact ? 10 : 18) {
                    HStack(spacing: compact ? 9 : 13) {
                        Image(systemName: disk.network ? "network" : disk.external ? "externaldrive" : "internaldrive")
                            .font(.system(size: compact ? 16 : 25, weight: .medium))
                            .foregroundStyle(disk.color)
                            .frame(width: compact ? 18 : 44, height: compact ? 18 : 44)
                            .background(disk.color.opacity(compact ? 0 : 0.15), in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(disk.name).font(.system(size: compact ? 13 : 16, weight: .semibold)).lineLimit(1)
                            if !compact {
                                Text(
                                    [disk.typeName, disk.format, disk.readOnly ? l("Read-only", "Salt okunur") : ""]
                                        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                                )
                                .font(.system(size: 12)).foregroundStyle(Paint.muted).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 2)
                        if disk.low { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(disk.color) }
                        Text(disk.percent).font(.system(size: compact ? 12 : 22, weight: compact ? .medium : .semibold))
                            .foregroundStyle(compact && !disk.low ? Paint.muted : disk.color).monospacedDigit()
                        if disk.canEject { Color.clear.frame(width: compact ? 16 : 22, height: 16) }
                    }
                    SpaceBar(drive: disk).frame(height: compact ? 6 : 10)
                    HStack(spacing: 4) {
                        Text(disk.freeText)
                            .foregroundStyle(compact ? Paint.muted : Paint.text)
                            .fontWeight(compact ? .regular : .semibold)
                        if compact { Text("/") } else { Spacer() }
                        Text(bytes(disk.total) + (compact ? "" : l(" total", " toplam")))
                    }.font(.system(size: compact ? 12 : 14)).foregroundStyle(Paint.muted)
                        .lineLimit(1).minimumScaleFactor(0.78)
                }
                .padding(compact ? 11 : 21)
                .background(compact ? Color.clear : Paint.panel, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(compact ? .clear : Paint.stroke))
            }
            .buttonStyle(Hover(radius: compact ? 8 : 14, selected: compact && model.folder?.path == disk.id))
            .help(disk.hint)
            .contextMenu {
                FolderMenu(url: disk.url)
                if disk.canEject {
                    Divider()
                    Button(l("Eject…", "Çıkar…")) { model.eject(disk) }.disabled(model.operation != nil)
                }
            }
            .modifier(DropFolder(url: disk.url))
            if disk.canEject {
                Button {
                    model.eject(disk)
                } label: {
                    Image(systemName: "eject.fill").font(.system(size: compact ? 12 : 14))
                        .foregroundStyle(Paint.muted).frame(width: 25, height: 25)
                }.buttonStyle(Hover()).disabled(model.operation != nil)
                    .help(l("Eject ", "Diski çıkar · ") + disk.name)
                    .accessibilityLabel(l("Eject ", "Diski çıkar · ") + disk.name)
                    .padding(.trailing, compact ? 5 : 18).padding(.top, compact ? 7 : 30)
            }
        }
    }
}

struct LocationRow: View {
    @EnvironmentObject var model: Explorer
    let place: Place
    var body: some View {
        Button {
            model.navigate(place.url)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: place.symbol).font(.system(size: 15)).foregroundStyle(Paint.blue).frame(width: 20)
                Text(place.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }.font(.system(size: 14)).padding(.horizontal, 11).frame(height: 35)
        }.buttonStyle(Hover(selected: place.id == model.folder?.path))
            .help(place.id).contextMenu { FolderMenu(url: place.url) }.modifier(DropFolder(url: place.url))
    }
}

struct TreeBranch: View {
    @EnvironmentObject var model: Explorer
    let url: URL
    var depth: Int
    @State private var expanded = false
    @State private var children: [Entry] = []
    @State private var errors: [Issue] = []
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(expanded ? 90 : 0)).frame(width: 21, height: 28)
                }.buttonStyle(Hover())
                Button {
                    model.navigate(url)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: depth == 0 ? "externaldrive" : "folder").foregroundStyle(Paint.blue)
                        Text(model.title(url)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.frame(height: 28)
                }.buttonStyle(Hover(selected: model.folder?.path == url.path))
                    .contextMenu { FolderMenu(url: url) }.modifier(DropFolder(url: url))
            }.padding(.leading, CGFloat(min(depth, 6)) * 12)
            if expanded {
                if busy { ProgressView().controlSize(.small).padding(.leading, 24) }
                if !errors.isEmpty {
                    Button(l("Unreadable items", "Okunamayan öğeler")) { model.report(errors) }
                        .foregroundStyle(.orange).buttonStyle(.plain).padding(.leading, 20)
                } else if children.isEmpty && !busy {
                    Text(l("No subfolders", "Alt klasör yok")).foregroundStyle(Paint.muted).padding(.leading, 24)
                }
                ForEach(children) { item in
                    TreeBranch(url: item.url, depth: depth + 1)
                }
            }
        }
        .task(id: expanded ? model.treeRevision : -1) {
            guard expanded else { return }
            busy = true
            let hidden = model.hidden
            let job = Task.detached(priority: .utility) {
                let listing = Storage.list(url, hidden: hidden)
                return Listing(
                    entries: Ordering().sorted(listing.entries.filter { $0.navigable && !$0.link }),
                    issues: listing.issues)
            }
            let result = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled else { return }
            children = result.entries
            errors = result.issues
            busy = false
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: Explorer
    func heading(_ label: String) -> some View {
        Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(Paint.muted)
            .padding(.leading, 10).padding(.top, 18).padding(.bottom, 6)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(appName).font(.system(size: 14, weight: .semibold)).padding(.leading, 85)
                .frame(height: 49).lineLimit(1)
            Button {
                model.navigate(nil)
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "desktopcomputer").frame(width: 20).foregroundStyle(Paint.blue)
                    Text(computer).fontWeight(.semibold)
                    Spacer()
                }.font(.system(size: 14)).frame(height: 35).padding(.horizontal, 11)
            }.buttonStyle(Hover(selected: model.folder == nil)).padding(.top, 9)
            heading(l("Drives", "Diskler"))
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.drives) { DriveTile(disk: $0, compact: true) }
                }
            }.frame(height: min(CGFloat(model.drives.count) * 84, 265))
            Divider().padding(.horizontal, 10).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    heading(l("Quick access", "Hızlı erişim"))
                    ForEach(model.favorites) { LocationRow(place: $0) }
                    ForEach(Place.builtIn) { LocationRow(place: $0) }
                    heading(l("Folder tree", "Klasör ağacı"))
                    ForEach(model.drives) { TreeBranch(url: $0.url, depth: 0) }
                }.padding(.bottom, 18)
            }
        }.padding(.horizontal, 12).background(Paint.side)
    }
}

struct Overview: View {
    @EnvironmentObject var model: Explorer
    var places: [Place] {
        let all = Array(Place.builtIn[1...6])
        return model.query.isEmpty ? all : all.filter { $0.name.localizedStandardContains(model.query) }
    }
    var drives: [Drive] {
        let q = model.query
        return q.isEmpty
            ? model.drives
            : model.drives.filter { $0.name.localizedStandardContains(q) || $0.format.localizedStandardContains(q) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(computer).font(.system(size: 26, weight: .semibold)).padding(.bottom, 26)
                if !drives.isEmpty {
                    Text(l("Devices and drives", "Aygıtlar ve sürücüler"))
                        .font(.system(size: 16, weight: .semibold)).padding(.bottom, 13)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 312, maximum: 520), spacing: 18)],
                        alignment: .leading, spacing: 16
                    ) {
                        ForEach(drives) { DriveTile(disk: $0) }
                    }.padding(.bottom, 36)
                }
                if !places.isEmpty {
                    Text(l("Folders", "Klasörler")).font(.system(size: 16, weight: .semibold)).padding(.bottom, 14)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 228), spacing: 17)], spacing: 15) {
                        ForEach(places) { place in
                            Button {
                                model.navigate(place.url)
                            } label: {
                                HStack(spacing: 15) {
                                    Image(systemName: "folder.fill").font(.system(size: 33))
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [Color.cyan, Paint.blue, .blue],
                                                startPoint: .top, endPoint: .bottom))
                                    Text(place.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").foregroundStyle(Paint.muted).font(.caption)
                                }.padding(.horizontal, 18).frame(height: 75)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Paint.stroke))
                            }.buttonStyle(Hover(radius: 10)).contextMenu { FolderMenu(url: place.url) }
                                .modifier(DropFolder(url: place.url))
                        }
                    }
                }
                if drives.isEmpty && places.isEmpty { Text(l("No results", "Sonuç yok")).foregroundStyle(Paint.muted) }
            }.padding(32).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

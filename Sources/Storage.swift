import Darwin
import Foundation

let turkish = Locale.preferredLanguages.first?.hasPrefix("tr") == true
func l(_ english: String, _ tr: String) -> String { turkish ? tr : english }
func bytes(_ value: Int64?) -> String {
    guard let value else { return "—" }
    return value == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount: value, countStyle: .decimal)
}

struct Drive: Identifiable, Equatable, Sendable {
    var id: String { url.path }
    let url: URL
    let name: String
    let format: String
    let external: Bool
    let network: Bool
    let readOnly: Bool
    let free: Int64?
    let total: Int64?

    var canEject: Bool { external && !network && id.hasPrefix("/Volumes/") }
    var used: Double? {
        guard let total, total > 0, let free else { return nil }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }
    var percent: String {
        guard let used else { return "—" }
        let number = Int((used * 100).rounded())
        return l("\(number)%", "%\(number)")
    }
    var typeName: String {
        network ? l("Network", "Ağ") : external ? l("External", "Harici") : l("Internal", "Dahili")
    }
    var low: Bool { (used ?? 0) >= 0.9 }
    func contains(_ other: URL) -> Bool {
        id == "/" || other.path == id || other.path.hasPrefix(id + "/")
    }
    static func mounted() -> [Drive] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeIsInternalKey, .volumeIsLocalKey,
            .volumeIsReadOnlyKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
        ]
        var roots =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: nil,
                options: .skipHiddenVolumes) ?? []
        if !roots.contains(where: { $0.path == "/" }) { roots.insert(URL(filePath: "/"), at: 0) }
        return roots.map { url in
            let v = try? url.resourceValues(forKeys: keys)
            var info = statfs()
            var format = ""
            if statfs(url.path, &info) == 0 {
                let type = withUnsafeBytes(of: &info.f_fstypename) {
                    String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
                }
                format = type == "exfat" ? "exFAT" : type.uppercased()
            }
            return Drive(
                url: url, name: v?.volumeName ?? url.lastPathComponent,
                format: format, external: !(v?.volumeIsInternal ?? (url.path == "/")),
                network: v?.volumeIsLocal == false, readOnly: url.path != "/" && v?.volumeIsReadOnly == true,
                free: v?.volumeAvailableCapacity.map(Int64.init),
                total: v?.volumeTotalCapacity.map(Int64.init))
        }.sorted {
            if $0.id == $1.id { return false }
            return $0.id == "/" || ($1.id != "/" && $0.name.localizedStandardCompare($1.name) == .orderedAscending)
        }
    }
}

struct Issue: Identifiable, Sendable, Hashable {
    let id = UUID()
    let url: URL
    let reason: String
    init(_ url: URL, _ error: Error) {
        self.url = url
        reason = error.localizedDescription
    }
    init(_ url: URL, message: String) {
        self.url = url
        reason = message
    }
}

enum SizeMetric: CaseIterable, Sendable {
    case allocated, logical
    var label: String {
        switch self {
        case .allocated: l("Size on disk", "Diskteki boyut")
        case .logical: l("Logical size", "Mantıksal boyut")
        }
    }
}

struct Entry: Identifiable, Sendable {
    var id: String { url.path }
    let url: URL
    let folder: Bool
    let package: Bool
    let link: Bool
    let date: Date?
    let type: String
    var allocatedSize: Int64?
    var logicalSize: Int64?
    var partial = false
    var limited = false
    var name: String { url.lastPathComponent }
    var navigable: Bool { folder && !package }
    func size(_ metric: SizeMetric) -> Int64? {
        metric == .allocated ? allocatedSize : logicalSize
    }
    func sizeLabel(_ metric: SizeMetric) -> String {
        let size = size(metric)
        if limited && size == nil { return l("Not finished", "Tamamlanmadı") }
        if partial { return (size ?? 0) > 0 ? "≥ " + bytes(size) : l("Unknown", "Bilinmiyor") }
        return bytes(size)
    }
    var sizeDetails: String {
        SizeMetric.allCases.map { $0.label + "   " + sizeLabel($0) }.joined(separator: "\n")
    }

    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
        .contentModificationDateKey, .fileSizeKey,
    ]
    init(_ url: URL, values: URLResourceValues?) {
        self.url = url
        link = values?.isSymbolicLink ?? false
        folder = values?.isDirectory ?? url.hasDirectoryPath
        package = values?.isPackage ?? false
        date = values?.contentModificationDate
        logicalSize = folder ? nil : values?.fileSize.map(Int64.init)
        partial = values == nil
        if link {
            type = l("Symbolic link", "Sembolik bağlantı")
        } else if folder && !package {
            type = l("Folder", "Klasör")
        } else {
            type =
                (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription)
                ?? l("File", "Dosya")
        }
    }
}

enum SortKey: String, Sendable, CaseIterable {
    case name, date, type, size, path
    var label: String {
        switch self {
        case .name: l("Name", "Ad")
        case .date: l("Date modified", "Değiştirilme tarihi")
        case .type: l("Kind", "Tür")
        case .size: l("Size", "Boyut")
        case .path: l("Location", "Konum")
        }
    }
}
struct Ordering: Sendable, Equatable {
    var key: SortKey = .name
    var ascending = true
    func sorted(_ entries: [Entry], metric: SizeMetric = .allocated) -> [Entry] {
        entries.sorted { a, b in
            if key != .size && a.navigable != b.navigable { return a.navigable }
            var order = ComparisonResult.orderedSame
            switch key {
            case .name: break
            case .size:
                let left = a.size(metric)
                let right = b.size(metric)
                if (left == nil) != (right == nil) { return right == nil }
                if let x = left, let y = right, x != y { return ascending ? x < y : x > y }
            case .date: order = (a.date ?? .distantPast).compare(b.date ?? .distantPast)
            case .type: order = a.type.localizedStandardCompare(b.type)
            case .path: order = a.id.localizedStandardCompare(b.id)
            }
            if order == .orderedSame { order = a.name.localizedStandardCompare(b.name) }
            if order == .orderedSame { return a.id < b.id }
            return order == (ascending ? .orderedAscending : .orderedDescending)
        }
    }
}

struct Listing: Sendable {
    var entries: [Entry] = []
    var issues: [Issue] = []
    var failed = false
}

enum Storage {
    static func list(_ root: URL, hidden: Bool, query: String = "") -> Listing {
        var result = Listing()
        var stack = [root]
        while let folder = stack.popLast(), !Task.isCancelled {
            do {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: Array(Entry.keys),
                    options: hidden ? [] : [.skipsHiddenFiles])
                for url in contents {
                    if Task.isCancelled { break }
                    var values: URLResourceValues?
                    do { values = try url.resourceValues(forKeys: Entry.keys) } catch {
                        result.issues.append(Issue(url, error))
                    }
                    var entry = Entry(url, values: values)
                    if !query.isEmpty, entry.navigable, !entry.link, !entry.partial, !mountPoint(url) {
                        stack.append(url)
                    }
                    if query.isEmpty || entry.name.localizedStandardContains(query) {
                        if !entry.folder && !entry.partial {
                            var info = stat()
                            if lstat(url.path, &info) == 0 {
                                entry.allocatedSize = info.allocatedBytes
                                entry.logicalSize = info.st_size
                            } else {
                                let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                                result.issues.append(Issue(url, error))
                                entry.partial = true
                            }
                        }
                        result.entries.append(entry)
                    }
                }
            } catch {
                result.issues.append(Issue(folder, error))
                if folder.path == root.path { result.failed = true }
            }
        }
        return result
    }

    private static func mountPoint(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
    }

}

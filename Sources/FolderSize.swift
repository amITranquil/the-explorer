import Darwin
import Foundation

extension stat {
    // Darwin reports st_blocks in S_BLKSIZE units, independent of the volume's I/O size.
    var allocatedBytes: Int64 { st_blocks * Int64(S_BLKSIZE) }
}

extension Storage {
    // Collect both metrics without reading file contents or following links.
    static func measure(_ entries: [Entry], limit: Int? = nil, until: ContinuousClock.Instant? = nil) -> Listing {
        var result = Listing(entries: entries)
        for (index, entry) in entries.enumerated() where entry.folder && !entry.link && !entry.partial {
            if Task.isCancelled { break }
            var scan = SizeScan(limit: limit, deadline: until)
            scan.walk(entry.url)
            let partial = scan.limited || !scan.issues.isEmpty || Task.isCancelled
            result.entries[index].limited = scan.limited
            result.entries[index].partial = partial
            result.entries[index].allocatedSize = partial && scan.allocated == 0 ? nil : scan.allocated
            result.entries[index].logicalSize = partial && scan.logical == 0 ? nil : scan.logical
            result.issues.append(contentsOf: scan.issues)
        }
        return result
    }
}

private struct SizeScan {
    let limit: Int?
    let deadline: ContinuousClock.Instant?
    var logical: Int64 = 0
    var allocated: Int64 = 0
    private var linkedFiles = Set<ino_t>()
    var limited = false
    var issues: [Issue] = []
    private var visited = 0
    private var device: dev_t?
    private var pending: [URL] = []

    init(limit: Int?, deadline: ContinuousClock.Instant?) {
        self.limit = limit
        self.deadline = deadline
    }

    mutating func walk(_ root: URL) {
        pending.append(root)
        while let folder = pending.popLast(), !Task.isCancelled, !limited {
            if let deadline, .now > deadline {
                limited = true
                break
            }
            read(folder)
        }
    }

    mutating func record(_ error: Int32, _ url: URL) {
        issues.append(Issue(url, NSError(domain: NSPOSIXErrorDomain, code: Int(error))))
    }

    mutating func read(_ folder: URL) {
        let fd = Darwin.open(folder.path, O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            record(errno, folder)
            return
        }
        guard let dir = fdopendir(fd) else {
            let error = errno
            close(fd)
            record(error, folder)
            return
        }
        defer { closedir(dir) }
        var metadata = stat()
        guard fstat(fd, &metadata) == 0 else {
            record(errno, folder)
            return
        }
        if device == nil { device = metadata.st_dev }
        guard device == metadata.st_dev else { return }
        while !Task.isCancelled {
            errno = 0
            guard let next = readdir(dir) else {
                if errno != 0 { record(errno, folder) }
                return
            }
            let length = Int(next.pointee.d_namlen)
            if next.pointee.d_name.0 == 46 && (length == 1 || (length == 2 && next.pointee.d_name.1 == 46)) { continue }
            if let limit, visited >= limit {
                limited = true
                return
            }
            if let deadline, visited % 64 == 0, .now > deadline {
                limited = true
                return
            }
            visited += 1
            withUnsafeBytes(of: &next.pointee.d_name) { raw in
                let name = raw.baseAddress!.assumingMemoryBound(to: CChar.self)
                if fstatat(fd, name, &metadata, AT_SYMLINK_NOFOLLOW) != 0 {
                    let code = errno
                    record(code, folder.appendingPathComponent(String(cString: name), isDirectory: false))
                    return
                }
                switch metadata.st_mode & S_IFMT {
                case S_IFDIR where metadata.st_dev == device:
                    guard let component = String(validatingCString: name) else {
                        record(EILSEQ, folder)
                        return
                    }
                    pending.append(folder.appendingPathComponent(component, isDirectory: true))
                case S_IFREG where metadata.st_dev == device:
                    logical += metadata.st_size
                    // A scan stays on one device. Multiple names for an inode use the same storage.
                    if metadata.st_nlink <= 1 || linkedFiles.insert(metadata.st_ino).inserted {
                        allocated += metadata.allocatedBytes
                    }
                default: break
                }
            }
        }
    }
}

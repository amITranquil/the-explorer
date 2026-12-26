import Foundation

@main struct Tests {
    static func main() throws {
        var count = 0
        func check(_ ok: Bool, _ name: String) {
            guard ok else {
                print("FAILED", name)
                exit(1)
            }
            count += 1
            print("PASS \(name)")
        }
        let fm = FileManager.default
        let root = URL(filePath: fm.currentDirectoryPath).appending(
            path: ".build/tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let small = try Files.create(in: root, name: "Folder 2", folder: true)
        let large = try Files.create(in: root, name: "Folder 10", folder: true)
        let empty = try Files.create(in: root, name: "Empty", folder: true)
        let file = try Files.create(in: small, name: "şablon.txt", folder: false)
        try Data(repeating: 65, count: 128).write(to: file)
        let hidden = try Files.create(in: small, name: ".hidden", folder: false)
        try Data(repeating: 66, count: 9).write(to: hidden)
        let nested = try Files.create(in: large, name: "Nested", folder: true)
        let deep = try Files.create(in: nested, name: "Needle.txt", folder: false)
        try Data(repeating: 67, count: 1024).write(to: deep)
        let loop = small.appendingPathComponent("loop", isDirectory: false)
        try fm.createSymbolicLink(at: loop, withDestinationURL: root)
        check(Storage.list(small, hidden: false).entries.count == 2, "skip hidden")
        check(Storage.list(small, hidden: true).entries.count == 3, "show hidden")
        let search = Storage.list(root, hidden: false, query: "needle")
        check(search.entries.map(\.id) == [deep.path], "recursive search does not follow cycles")
        let list = Storage.list(root, hidden: false)
        check(Ordering().sorted(list.entries).map(\.name) == ["Empty", "Folder 2", "Folder 10"], "natural order")
        let measured = Storage.measure(list.entries)
        let bySize = Ordering(key: .size, ascending: false)
        let sorted = bySize.sorted(measured.entries, metric: .logical)
        check(
            sorted.map(\.logicalSize) == [1024, 137, 0] && measured.issues.isEmpty,
            "logical sizes include hidden files and exclude symlinks")
        check(sorted.first?.id == large.path, "largest first")
        func allocated(_ url: URL) throws -> Int64 {
            let values = try url.resourceValues(forKeys: [.fileAllocatedSizeKey])
            return Int64(values.fileAllocatedSize!)
        }
        let onDisk = try [allocated(deep), allocated(file) + allocated(hidden), 0]
        check(sorted.map(\.allocatedSize) == onDisk, "allocation matches filesystem, including hidden files")
        check(bySize.sorted(measured.entries).map(\.allocatedSize) == onDisk.sorted(by: >), "default disk space order")
        let budget = Storage.measure(list.entries, limit: 1)
        check(budget.entries.first(where: { $0.id == small.path })?.limited == true, "incomplete scan marked")
        check(budget.entries.first(where: { $0.id == empty.path })?.allocatedSize == 0, "legitimate empty directory")
        let sparseDir = try Files.create(in: root, name: "Sparse", folder: true)
        let sparse = try Files.create(in: sparseDir, name: "disk.img", folder: false)
        let handle = try FileHandle(forWritingTo: sparse)
        let length: Int64 = 32 * 1024 * 1024
        try handle.seek(toOffset: UInt64(length - 1))
        try handle.write(contentsOf: Data([1]))
        try handle.close()
        let single = Storage.list(sparseDir, hidden: false).entries[0]
        let used = try allocated(sparse)
        print("Sparse file: \(length) logical bytes, \(used) allocated bytes")
        check(single.logicalSize == length && single.allocatedSize == used && used < length, "sparse file metrics")
        let subdir = try Files.create(in: sparseDir, name: "Sub", folder: true)
        try fm.linkItem(at: sparse, to: subdir.appendingPathComponent("another-name"))
        let dir = Storage.list(root, hidden: false).entries.first { $0.id == sparseDir.path }!
        let scan = Storage.measure([dir]).entries[0]
        check(scan.allocatedSize == used && !scan.partial, "one allocation per hard-linked inode across subfolders")
        check(scan.logicalSize == 2 * length, "logical lengths still count each path")
        check(scan.sizeLabel(.allocated) != scan.sizeLabel(.logical), "size labels distinguish sparse regions")
        let noAccess = try Files.create(in: small, name: "Denied", folder: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: noAccess.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: noAccess.path) }
        let denied = Storage.list(noAccess, hidden: false)
        check(denied.failed && denied.issues.first?.url.path == noAccess.path, "unreadable folder has a path")
        let unreadable = Storage.list(small, hidden: true).entries.first { $0.id == noAccess.path }!
        let missing = Storage.measure([unreadable]).entries[0]
        check(missing.partial && missing.allocatedSize == nil && missing.logicalSize == nil, "unknown is not zero")
        let partial = Storage.measure(list.entries)
        check(partial.entries.first(where: { $0.id == small.path })?.partial == true, "partial sizes marked")
        check(partial.issues.contains(where: { $0.url.path == noAccess.path }), "nested permission error visible")
        check(
            Storage.list(root, hidden: true, query: "never").issues.contains(where: { $0.url.path == noAccess.path }),
            "search reports unreadable paths")
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: noAccess.path)
        for bad in ["/abc", "a/b", "..", ".", " ", "bad\0name"] {
            check((try? Files.destination(in: root, name: bad)) == nil, "reject invalid name")
        }
        check(
            (try? Files.create(in: small, name: file.lastPathComponent, folder: false)) == nil,
            "new file cannot overwrite existing file")
        let duplicate = Files.transfer([file], into: small, move: false)
        check(duplicate.targets.first?.lastPathComponent == "şablon (2).txt", "keep both copies")
        let copied = Files.transfer([file], into: empty, move: false)
        check(copied.targets.count == 1 && Files.exists(file), "copy retains source")
        let blocked = Files.transfer([file], into: empty, move: true)
        check(blocked.issues.count == 1 && Files.exists(file), "move collision leaves source in place")
        check(Files.transfer([large], into: nested, move: false).issues.count == 1, "prevent recursive copy")
        check(Files.transfer([root], into: loop, move: true).issues.count == 1, "reject self via symlink")
        let renamed = try Files.rename(file, name: "renamed.txt")
        check(Files.exists(renamed) && !Files.exists(file), "rename")
        let move = Files.transfer([renamed], into: empty, move: true)
        check(!Files.exists(renamed) && move.targets.count == 1, "move")
        let moved = move.targets[0]
        let content = try Data(contentsOf: moved)
        check(content.count == 128, "content preserved")
        let refused = Files.trash([moved], confirmed: false)
        check(refused.issues.isEmpty && Files.exists(moved), "trash requires confirmation")

        func drive(_ path: String, external: Bool, network: Bool = false, free: Int64? = 25, total: Int64? = 100)
            -> Drive
        {
            Drive(
                url: URL(filePath: path), name: "Test", format: "exFAT", external: external,
                network: network, readOnly: false, free: free, total: total)
        }
        let ext = drive("/Volumes/Test", external: true)
        check(ext.canEject && ext.used == 0.75, "external drive usage and eject state")
        check(
            !drive("/", external: true).canEject && !drive("/Volumes/Internal", external: false).canEject,
            "system and internal drives protected")
        check(!drive("/Volumes/Network", external: true, network: true).canEject, "network drive protected")
        check(
            drive("/", external: false, free: nil).used == nil && drive("/", external: false, total: 0).used == nil,
            "unknown space distinct from zero")
        check(drive("/", external: false, free: 5).low, "low space warning")
        check(
            ext.contains(URL(filePath: "/Volumes/Test/a")) && !ext.contains(URL(filePath: "/Volumes/Test2")),
            "mount boundary")
        print("\(count) checks passed")
    }
}

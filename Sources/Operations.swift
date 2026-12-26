import Foundation

struct OperationFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

struct Changes: Sendable {
    var targets: [URL] = []
    var issues: [Issue] = []
}

enum Files {
    private static var fm: FileManager { .default }

    static func destination(in parent: URL, name: String) throws -> URL {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            ![".", ".."].contains(name), !name.contains("/"), !name.contains("\0")
        else {
            throw OperationFailure(l("Invalid name.", "Geçersiz ad."))
        }
        return parent.appendingPathComponent(name, isDirectory: false)
    }

    static func create(in parent: URL, name: String, folder: Bool) throws -> URL {
        let target = try destination(in: parent, name: name)
        if folder {
            try fm.createDirectory(at: target, withIntermediateDirectories: false)
        } else {
            try Data().write(to: target, options: [.withoutOverwriting])
        }
        return target
    }

    static func rename(_ source: URL, name: String) throws -> URL {
        let target = try destination(in: source.deletingLastPathComponent(), name: name)
        if target.path != source.path { try fm.moveItem(at: source, to: target) }
        return target
    }

    static func exists(_ url: URL) -> Bool {
        fm.fileExists(atPath: url.path) || (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    static func transfer(_ sources: [URL], into parent: URL, move: Bool) -> Changes {
        var result = Changes()
        let resolved = parent.resolvingSymlinksInPath().standardizedFileURL.path
        for source in sources {
            do {
                let root = source.resolvingSymlinksInPath().standardizedFileURL.path
                if root == "/" || resolved == root || resolved.hasPrefix(root + "/") {
                    throw OperationFailure(
                        l("Cannot place a folder inside itself.", "Klasör kendi içine yerleştirilemez."))
                }
                var target = try destination(in: parent, name: source.lastPathComponent)
                if move && source.standardizedFileURL.path == target.standardizedFileURL.path { continue }
                if !move && exists(target) {
                    let name = source.lastPathComponent as NSString
                    let ext = name.pathExtension.isEmpty ? "" : "." + name.pathExtension
                    var i = 2
                    repeat {
                        target = try destination(in: parent, name: "\(name.deletingPathExtension) (\(i))\(ext)")
                        i += 1
                    } while exists(target)
                }
                if move { try fm.moveItem(at: source, to: target) } else { try fm.copyItem(at: source, to: target) }
                result.targets.append(target)
            } catch { result.issues.append(Issue(source, error)) }
        }
        return result
    }

    static func trash(_ urls: [URL], confirmed: Bool) -> Changes {
        var result = Changes()
        guard confirmed else { return result }
        for url in urls {
            do { try fm.trashItem(at: url, resultingItemURL: nil) } catch { result.issues.append(Issue(url, error)) }
        }
        return result
    }
}

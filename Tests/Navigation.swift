import Foundation

@main struct NavigationTests {
    @MainActor static func main() async throws {
        let root = URL(filePath: FileManager.default.currentDirectoryPath)
            .appending(path: ".build/navigation-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let a = try Files.create(in: root, name: "A", folder: true)
        let b = try Files.create(in: root, name: "B", folder: true)
        let c = try Files.create(in: root, name: "C", folder: true)
        let textFile = try Files.create(in: b, name: "sample.txt", folder: false)
        try Data(repeating: 5, count: 8000).write(to: textFile)
        let allocated = try textFile.resourceValues(forKeys: [.fileAllocatedSizeKey]).fileAllocatedSize!
        let model = Explorer()
        model.autoSizes = true
        func wait() async throws {
            for _ in 0..<150 {
                if model.loading == nil && !model.measuring { return }
                try await Task.sleep(for: .milliseconds(40))
            }
            fatalError("timeout")
        }
        model.navigate(root)
        try await wait()
        precondition(model.rows.count == 3 && model.rows[1].size(model.sizeMetric) == Int64(allocated))
        precondition(model.sizeMetric == .allocated)
        model.sizeMetric = .logical
        precondition(model.rows[1].size(model.sizeMetric) == 8000 && !model.measuring)
        model.sizeMetric = .allocated
        model.sort(.size)
        precondition(model.rows[0].id == b.path)
        model.selection = [a.path]
        model.navigate(a)
        model.history(back: true)
        try await wait()
        precondition(model.folder?.path == root.path && model.selection == [a.path])
        model.history(back: false)
        precondition(model.folder?.path == a.path)
        model.up()
        try await wait()
        precondition(model.selection == [a.path])
        model.newTab(c)
        model.newTab(b)
        model.closeTab(1)
        precondition(model.active == 1 && model.folder?.path == b.path)
        model.closeTab(1)
        try await wait()
        precondition(model.tabs.count == 1 && model.folder?.path == root.path)
        model.editSearch("sample")
        precondition(model.rows.isEmpty)
        model.search()
        try await wait()
        precondition(model.rows.map(\.id) == [textFile.path])
        model.clearSearch()
        model.navigate(b)
        model.navigate(c)
        model.navigate(root)
        model.reload(measure: true)
        try await wait()
        precondition(model.rows.count == 3 && model.rows.first?.allocatedSize == Int64(allocated) && !model.limited)
        model.selection = [b.path]
        model.measureSelection()
        try await wait()
        precondition(
            model.selected.first?.logicalSize == 8000 && model.selected.first?.allocatedSize == Int64(allocated))
        model.go(textFile.path)
        try await wait()
        precondition(model.selection == [textFile.path])
        print("14 navigation checks passed")
    }
}

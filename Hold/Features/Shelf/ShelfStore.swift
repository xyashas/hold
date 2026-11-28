import AppKit
import QuickLookThumbnailing

/// Files held on the notch shelf. Stored as bookmarks, so nothing is copied or moved.
@MainActor final class ShelfStore: ObservableObject {
    @Published private(set) var files: [ShelfFile] = []
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]

    private let fileURL = AppPaths.support.appendingPathComponent("shelf.json")

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([ShelfFile].self, from: data) {
            files = decoded
        }
        files.forEach(loadThumbnail)
    }

    /// Adds files (newest first). Returns how many were new.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        let existing = Set(files.compactMap { url(for: $0)?.standardizedFileURL.path })
        var added = 0
        for u in urls.reversed() where !existing.contains(u.standardizedFileURL.path) {
            guard let mark = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { continue }
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey]))
                .flatMap { v -> Int64? in (v.fileSize ?? v.totalFileAllocatedSize).map { Int64($0) } } ?? 0
            let f = ShelfFile(bookmark: mark, name: u.lastPathComponent, byteSize: size)
            files.insert(f, at: 0)
            loadThumbnail(f)
            added += 1
        }
        save()
        return added
    }

    func remove(_ id: UUID) {
        files.removeAll { $0.id == id }
        thumbnails[id] = nil
        save()
    }

    func clear() {
        files.removeAll()
        thumbnails.removeAll()
        save()
    }

    func url(for file: ShelfFile) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: file.bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    func isMissing(_ file: ShelfFile) -> Bool {
        guard let u = url(for: file) else { return true }
        return !FileManager.default.fileExists(atPath: u.path)
    }

    func icon(for file: ShelfFile) -> NSImage {
        if let t = thumbnails[file.id] { return t }
        if let u = url(for: file) { return NSWorkspace.shared.icon(forFile: u.path) }
        return NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage()
    }

    private func loadThumbnail(_ file: ShelfFile) {
        guard let u = url(for: file) else { return }
        let id = file.id
        let request = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: 128, height: 128),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            guard let cg = rep?.cgImage else { return }
            let size = CGSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.thumbnails[id] = NSImage(cgImage: cg, size: size)
                }
            }
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(files) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// OWNER: Gemini task 1 (this is Claude's working stub — replace the body, keep every public signature).
import AppKit

/// Holds clipboard history, persists it, and writes items back to the pasteboard.
@MainActor final class ClipboardStore: ObservableObject {
    /// Newest first.
    @Published private(set) var items: [ClipItem] = []

    /// Max unpinned items kept. 0 = unlimited.
    var limit: Int = 500 { didSet { trim(); save() } }

    private let fileURL: URL
    private var imageCache: [String: NSImage] = [:]

    init(directory: URL = AppPaths.support) {
        fileURL = directory.appendingPathComponent("clipboard.json")
        load()
    }

    /// Adds an item. If an item with the same `contentHash` exists, it moves to the top instead
    /// (keeping its id and pinned state).
    func add(_ item: ClipItem) {
        var new = item
        if !item.contentHash.isEmpty, let i = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            new.id = items[i].id
            new.pinned = items[i].pinned
            items.remove(at: i)
        }
        items.insert(new, at: 0)
        trim()
        save()
    }

    func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let gone = items.remove(at: i)
        deleteBlob(of: gone)
        save()
    }

    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        save()
    }

    func clear(keepPinned: Bool = true) {
        let (keep, drop) = (items.filter { keepPinned && $0.pinned }, items.filter { !(keepPinned && $0.pinned) })
        drop.forEach(deleteBlob)
        items = keep
        save()
    }

    func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return AppPaths.images.appendingPathComponent(name)
    }

    func image(for item: ClipItem) -> NSImage? {
        guard let name = item.imageFileName else { return nil }
        if let hit = imageCache[name] { return hit }
        guard let url = imageURL(for: item), let img = NSImage(contentsOf: url) else { return nil }
        imageCache[name] = img
        return img
    }

    func fileURLs(for item: ClipItem) -> [URL] {
        item.fileBookmarks.compactMap { data in
            var stale = false
            return try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
    }

    /// Writes the item to the pasteboard, tagged `.holdInternal`. Returns the changeCount after writing.
    @discardableResult
    func write(_ item: ClipItem, to pasteboard: NSPasteboard = .general) -> Int {
        pasteboard.clearContents()
        switch item.kind {
        case .text, .link:
            let p = NSPasteboardItem()
            p.setString(item.text ?? "", forType: .string)
            if item.kind == .link, let s = item.text { p.setString(s, forType: .URL) }
            p.setString("1", forType: .holdInternal)
            pasteboard.writeObjects([p])
        case .image:
            if let img = image(for: item) { pasteboard.writeObjects([img]) }
        case .file:
            pasteboard.writeObjects(fileURLs(for: item) as [NSURL])
        }
        return pasteboard.changeCount
    }

    // MARK: private

    private func trim() {
        guard limit > 0 else { return }
        var unpinned = 0
        var kept: [ClipItem] = []
        for it in items {
            if it.pinned { kept.append(it); continue }
            unpinned += 1
            if unpinned <= limit { kept.append(it) } else { deleteBlob(of: it) }
        }
        items = kept
    }

    private func deleteBlob(of item: ClipItem) {
        if let url = imageURL(for: item) { try? FileManager.default.removeItem(at: url) }
        if let n = item.imageFileName { imageCache[n] = nil }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

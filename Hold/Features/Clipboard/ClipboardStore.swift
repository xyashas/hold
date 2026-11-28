// OWNER: Gemini task 1. Integrated by Claude (terminate observer switched to a block, since
// this class isn't an NSObject and can't be a #selector target).
import AppKit
import ImageIO
import os

/// Holds clipboard history, persists it, and writes items back to the pasteboard.
@MainActor final class ClipboardStore: ObservableObject {
    /// Newest first.
    @Published private(set) var items: [ClipItem] = []

    /// Max unpinned items kept. 0 = unlimited.
    var limit: Int = 500 {
        didSet {
            guard limit != oldValue else { return }
            trim()
            scheduleSave()
        }
    }

    private static let cacheByteLimit = 60 * 1024 * 1024
    private static let syncImageLoadLimitBytes = 2 * 1024 * 1024
    private static let saveDebounceInterval: TimeInterval = 0.35

    private let logger = Logger(subsystem: "app.hold.Hold", category: "ClipboardStore")
    private let directory: URL
    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "app.hold.Hold.clipboardStore.io", qos: .utility)

    private var pendingSaveWorkItem: DispatchWorkItem?
    private var knownHashes: Set<String> = []
    private var loadingImages: Set<String> = []
    private var terminateObserver: NSObjectProtocol?

    private let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = ClipboardStore.cacheByteLimit
        return cache
    }()

    init(directory: URL = AppPaths.support) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("clipboard.json")
        load()
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushPendingSave() }
        }
    }

    /// Adds an item. If an item with the same `contentHash` exists, it moves to the top instead
    /// (keeping its id and pinned state).
    func add(_ item: ClipItem) {
        var updated = item

        if !item.contentHash.isEmpty,
           knownHashes.contains(item.contentHash),
           let existingIndex = items.firstIndex(where: { $0.contentHash == item.contentHash }) {
            let existing = items.remove(at: existingIndex)
            updated.id = existing.id
            updated.pinned = existing.pinned

            // Reuse existing image file if available so cache stays warm and no orphan is left behind.
            if updated.kind == .image,
               let existingName = existing.imageFileName,
               let newName = updated.imageFileName,
               existingName != newName {
                let existingCached = imageCache.object(forKey: existingName as NSString) != nil
                let existingPath = AppPaths.images.appendingPathComponent(existingName).path
                if existingCached || FileManager.default.fileExists(atPath: existingPath) {
                    updated.imageFileName = existingName
                    deleteBlobFiles(named: [newName])
                } else {
                    imageCache.removeObject(forKey: existingName as NSString)
                    deleteBlobFiles(named: [existingName])
                }
            }
        } else if !item.contentHash.isEmpty {
            knownHashes.insert(item.contentHash)
        }

        if let first = items.first, updated.createdAt < first.createdAt {
            let insertIndex = items.firstIndex(where: { $0.createdAt <= updated.createdAt }) ?? items.endIndex
            items.insert(updated, at: insertIndex)
        } else {
            items.insert(updated, at: 0)
        }

        trim()
        scheduleSave()
    }

    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        removeHashIfUnused(removed.contentHash)
        deleteBlob(of: removed)
        scheduleSave()
    }

    func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
        if !items[index].pinned {
            trim()
        }
        scheduleSave()
    }

    func clear(keepPinned: Bool = true) {
        var kept: [ClipItem] = []
        var droppedImageNames: [String] = []
        kept.reserveCapacity(keepPinned ? items.count : 0)

        for item in items {
            if keepPinned && item.pinned {
                kept.append(item)
            } else {
                if let name = item.imageFileName {
                    imageCache.removeObject(forKey: name as NSString)
                    loadingImages.remove(name)
                    droppedImageNames.append(name)
                }
            }
        }

        items = kept
        knownHashes = Set(kept.compactMap { $0.contentHash.isEmpty ? nil : $0.contentHash })

        let referencedNames = Set(kept.compactMap(\.imageFileName))
        deleteBlobFiles(named: droppedImageNames)
        purgeOrphanedImages(keeping: referencedNames)
        scheduleSave()
    }

    func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return AppPaths.images.appendingPathComponent(name)
    }

    func image(for item: ClipItem) -> NSImage? {
        guard let name = item.imageFileName else { return nil }
        let key = name as NSString
        if let hit = imageCache.object(forKey: key) {
            return hit
        }
        guard let url = imageURL(for: item) else { return nil }

        guard let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            return nil
        }

        if fileSize < Self.syncImageLoadLimitBytes {
            guard let img = NSImage(contentsOf: url) else { return nil }
            imageCache.setObject(img, forKey: key, cost: Self.estimatedMemoryCost(of: img))
            return img
        }

        loadImageAsync(named: name, from: url)
        return nil
    }

    func fileURLs(for item: ClipItem) -> [URL] {
        item.fileBookmarks.compactMap { data in
            var stale = false
            return try? URL(
                resolvingBookmarkData: data,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
        }
    }

    /// Writes the item to the pasteboard, tagged `.holdInternal`. Returns the changeCount after writing.
    @discardableResult
    func write(_ item: ClipItem, to pasteboard: NSPasteboard = .general) -> Int {
        pasteboard.clearContents()

        switch item.kind {
        case .text:
            let pbItem = NSPasteboardItem()
            pbItem.setString(item.text ?? "", forType: .string)
            pbItem.setString("1", forType: .holdInternal)
            pasteboard.writeObjects([pbItem])

        case .link:
            let pbItem = NSPasteboardItem()
            let urlString = item.text ?? ""
            pbItem.setString(urlString, forType: .string)
            pbItem.setString(urlString, forType: .URL)
            pbItem.setString("1", forType: .holdInternal)
            pasteboard.writeObjects([pbItem])

        case .image:
            let pbItem = NSPasteboardItem()
            var pngData: Data?
            var tiffData: Data?

            if let url = imageURL(for: item) {
                pngData = try? Data(contentsOf: url)
            }
            if let name = item.imageFileName, let cached = imageCache.object(forKey: name as NSString) {
                tiffData = cached.tiffRepresentation
                if pngData == nil, let tiff = tiffData {
                    pngData = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                }
            } else if let png = pngData, let img = NSImage(data: png) {
                tiffData = img.tiffRepresentation
            }

            if let pngData {
                pbItem.setData(pngData, forType: .png)
            }
            if let tiffData {
                pbItem.setData(tiffData, forType: .tiff)
            }
            pbItem.setString("1", forType: .holdInternal)
            pasteboard.writeObjects([pbItem])

        case .file:
            let existingURLs = fileURLs(for: item).filter { FileManager.default.fileExists(atPath: $0.path) }
            if existingURLs.isEmpty {
                let pbItem = NSPasteboardItem()
                pbItem.setString("1", forType: .holdInternal)
                pasteboard.writeObjects([pbItem])
                logger.warning("Skipped writing file item \(item.id.uuidString, privacy: .public): no referenced files exist on disk.")
            } else {
                let pbItems: [NSPasteboardItem] = existingURLs.map { url in
                    let pbItem = NSPasteboardItem()
                    pbItem.setString(url.absoluteString, forType: .fileURL)
                    pbItem.setString("1", forType: .holdInternal)
                    return pbItem
                }
                pasteboard.writeObjects(pbItems)
            }
        }

        return pasteboard.changeCount
    }

    // MARK: - Private

    private func trim() {
        guard limit > 0, items.count > limit else { return }

        var unpinnedCount = 0
        var needsTrim = false
        for item in items where !item.pinned {
            unpinnedCount += 1
            if unpinnedCount > limit {
                needsTrim = true
                break
            }
        }
        guard needsTrim else { return }

        var kept: [ClipItem] = []
        var droppedImageNames: [String] = []
        kept.reserveCapacity(items.count)

        var keptUnpinned = 0
        for item in items {
            if item.pinned {
                kept.append(item)
            } else if keptUnpinned < limit {
                keptUnpinned += 1
                kept.append(item)
            } else {
                if let name = item.imageFileName {
                    imageCache.removeObject(forKey: name as NSString)
                    loadingImages.remove(name)
                    droppedImageNames.append(name)
                }
            }
        }

        items = kept
        knownHashes = Set(kept.compactMap { $0.contentHash.isEmpty ? nil : $0.contentHash })
        deleteBlobFiles(named: droppedImageNames)
    }

    private func removeHashIfUnused(_ hash: String) {
        guard !hash.isEmpty else { return }
        if !items.contains(where: { $0.contentHash == hash }) {
            knownHashes.remove(hash)
        }
    }

    private func deleteBlob(of item: ClipItem) {
        guard let name = item.imageFileName else { return }
        imageCache.removeObject(forKey: name as NSString)
        loadingImages.remove(name)
        deleteBlobFiles(named: [name])
    }

    private func deleteBlobFiles(named names: [String]) {
        guard !names.isEmpty else { return }
        let imagesDir = AppPaths.images
        let logger = self.logger
        ioQueue.async {
            let fm = FileManager.default
            for name in names {
                let url = imagesDir.appendingPathComponent(name)
                do {
                    if fm.fileExists(atPath: url.path) {
                        try fm.removeItem(at: url)
                    }
                } catch {
                    logger.error("Failed to delete image blob \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private func purgeOrphanedImages(keeping referencedNames: Set<String>) {
        let imagesDir = AppPaths.images
        let logger = self.logger
        ioQueue.async {
            let fm = FileManager.default
            guard let contents = try? fm.contentsOfDirectory(
                at: imagesDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return }

            for fileURL in contents where fileURL.pathExtension.lowercased() == "png" {
                let name = fileURL.lastPathComponent
                if !referencedNames.contains(name) {
                    do {
                        try fm.removeItem(at: fileURL)
                    } catch {
                        logger.error("Failed to delete orphaned image \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
        }
    }

    private func loadImageAsync(named name: String, from url: URL) {
        guard !loadingImages.contains(name) else { return }
        loadingImages.insert(name)
        let logger = self.logger

        Task.detached(priority: .userInitiated) { [weak self] in
            let cgImage: CGImage? = {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(source, 0, nil)
            }()

            await MainActor.run {
                guard let self else { return }
                self.loadingImages.remove(name)

                guard let cgImage else {
                    logger.warning("Failed to decode cached image \(name, privacy: .public).")
                    return
                }
                guard self.items.contains(where: { $0.imageFileName == name }) else { return }

                let img = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                let cost = max(1, cgImage.bytesPerRow * cgImage.height)
                self.imageCache.setObject(img, forKey: name as NSString, cost: cost)
                self.objectWillChange.send()
            }
        }
    }

    private static func estimatedMemoryCost(of image: NSImage) -> Int {
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return max(1, rep.pixelsWide * rep.pixelsHigh * 4)
        }
        return max(1, Int(image.size.width * image.size.height * 4))
    }

    private func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            items = []
            knownHashes = []
            return
        }

        do {
            let data = try Data(contentsOf: fileURL)
            var decoded = try JSONDecoder().decode([ClipItem].self, from: data)
            decoded.sort { $0.createdAt > $1.createdAt }
            items = decoded
            knownHashes = Set(decoded.compactMap { $0.contentHash.isEmpty ? nil : $0.contentHash })
        } catch {
            logger.error("Corrupt clipboard store at \(self.fileURL.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            quarantineCorruptFile()
            items = []
            knownHashes = []
        }
    }

    private func quarantineCorruptFile() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss'Z'"
        let stamp = formatter.string(from: Date())
        let backupURL = directory.appendingPathComponent("clipboard.corrupt-\(stamp).json")

        do {
            try FileManager.default.moveItem(at: fileURL, to: backupURL)
            logger.info("Moved corrupt clipboard store to \(backupURL.lastPathComponent, privacy: .public).")
        } catch {
            logger.error("Failed to quarantine corrupt clipboard store: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func scheduleSave() {
        pendingSaveWorkItem?.cancel()

        let snapshot = items
        let targetURL = fileURL
        let dirURL = directory
        let logger = self.logger

        let workItem = DispatchWorkItem {
            Self.writeSnapshot(snapshot, to: targetURL, directory: dirURL, logger: logger)
        }
        pendingSaveWorkItem = workItem
        ioQueue.asyncAfter(deadline: .now() + Self.saveDebounceInterval, execute: workItem)
    }

    /// Writes any debounced save synchronously so recent copies survive quitting.
    private func flushPendingSave() {
        guard let pending = pendingSaveWorkItem, !pending.isCancelled else { return }
        pending.cancel()
        pendingSaveWorkItem = nil

        let snapshot = items
        let targetURL = fileURL
        let dirURL = directory
        let logger = self.logger
        ioQueue.sync {
            Self.writeSnapshot(snapshot, to: targetURL, directory: dirURL, logger: logger)
        }
    }

    private nonisolated static func writeSnapshot(
        _ snapshot: [ClipItem],
        to fileURL: URL,
        directory: URL,
        logger: Logger
    ) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Failed to persist clipboard store: \(error.localizedDescription, privacy: .public)")
        }
    }
}

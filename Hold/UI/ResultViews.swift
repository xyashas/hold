import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Clean, spacious window card: live thumbnail, crisp app + title, and ONLY a subtle
/// macOS-style ✕ close dot on hover (Quit & Preview stay in right-click / shortcuts).
struct WindowCard: View, Equatable {
    let window: WindowInfo
    let thumbnail: NSImage?
    let icon: NSImage
    let selected: Bool
    var query = ""
    var onClose: () -> Void = {}
    @State private var hovering = false

    static func == (a: WindowCard, b: WindowCard) -> Bool {
        a.window == b.window && a.thumbnail === b.thumbnail && a.icon === b.icon && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.042))
                if let t = thumbnail {
                    Image(nsImage: t)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(selected ? 1.05 : (hovering ? 1.02 : 1))
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.4), value: selected)
                        .animation(.easeOut(duration: 0.2), value: hovering)
                        .transition(.opacity)
                } else {
                    RadialGradient(
                        colors: [Theme.accent.opacity(0.14), .clear],
                        center: .center,
                        startRadius: 2,
                        endRadius: 90
                    )
                    Shimmer()
                    Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                }
            }
            .animation(.easeOut(duration: 0.25), value: thumbnail != nil)
            .overlay(alignment: .topLeading) {
                if hovering {
                    IconActionButton(
                        symbol: "xmark",
                        help: "Close window (⌘W)",
                        tint: Theme.label1,
                        hoverFill: Theme.danger,
                        size: 22,
                        action: onClose
                    )
                    .background(Circle().fill(Color.black.opacity(0.65)))
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    .padding(8)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .frame(height: 124)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        selected
                            ? Theme.selection
                            : Color.white.opacity(hovering ? 0.22 : 0.085),
                        lineWidth: selected ? 2 : 1
                    )
            )
            .shadow(color: selected ? Theme.selection.opacity(0.42) : .clear, radius: 14, y: 5)

            HStack(spacing: 8) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Highlight.text(window.appName, query: query)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Highlight.text(window.title, query: query)
                        .font(.system(size: 11))
                        .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .scaleEffect(selected ? 1.02 : (hovering ? 1.008 : 1))
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Ultra-clean Fit-style Clipboard tile (zero hover button clutter; full live preview &
/// big obvious actions live in `ClipHeroCard` on the left!).
struct ClipRow: View, Equatable {
    let item: ClipItem
    let image: NSImage?
    let selected: Bool
    var query = ""

    static func == (a: ClipRow, b: ClipRow) -> Bool {
        a.item == b.item && a.image === b.image && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        HStack(spacing: 13) {
            leading
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(selected ? 0.22 : 0.1), lineWidth: 0.85)
                )

            VStack(alignment: .leading, spacing: 2.5) {
                Highlight.text(primary, query: query)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(meta)
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accentTop)
                    .rotationEffect(.degrees(30))
            }

            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 19, height: 19).opacity(selected ? 1 : 0.72)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 66)
        .animation(Theme.Motion.select, value: selected)
    }

    private var tint: Color {
        switch item.kind {
        case .text: return Color.white
        case .link: return Theme.selection
        case .image: return Color(hex: 0xFF7AC8)
        case .file: return Theme.accent
        }
    }

    private var primary: String {
        if item.kind == .link, let u = URL(string: item.text ?? ""), let host = u.host {
            let path = u.path.count > 1 ? u.path : ""
            return host.replacingOccurrences(of: "www.", with: "") + path
        }
        return item.title.isEmpty ? " " : item.title
    }

    @ViewBuilder private var leading: some View {
        if let swatch = SmartActions.swatch(for: item) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: swatch))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                .shadow(color: Color(nsColor: swatch).opacity(0.55), radius: 6)
                .padding(4)
        } else if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(item.kind == .text ? Theme.label2 : tint)
        }
    }

    private var symbol: String {
        switch item.kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc.fill"
        }
    }

    private var meta: String {
        var parts: [String] = []
        switch item.kind {
        case .link: parts.append("Link")
        case .text:
            let count = (item.text ?? "").count
            parts.append(count == 1 ? "1 char" : "\(count) chars")
        case .image: parts.append("Image")
        case .file: parts.append(item.fileNames.count == 1 ? "File" : "\(item.fileNames.count) files")
        }
        if let app = item.sourceAppName { parts.append(app) }
        parts.append(Self.relative.localizedString(for: item.createdAt, relativeTo: Date()))
        return parts.joined(separator: " · ")
    }

    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}

/// Fit-style Left Hero Card for the Clipboard tab: shows a rich live preview of the selected
/// clip (text, image, glowing hex swatch, link, JSON) plus big, effortless 1-click actions.
struct ClipHeroCard: View {
    let item: ClipItem
    let image: NSImage?
    let smartActions: [SmartAction]
    let copied: Bool
    let fitEnabled: Bool
    let onPaste: () -> Void
    let onCopy: () -> Void
    let onPin: () -> Void
    var onFit: (() -> Void)? = nil
    var onReveal: (() -> Void)? = nil
    let onDelete: () -> Void
    let onSmartAction: (SmartAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top source header
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                } else {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accentTop)
                }
                Text(item.sourceAppName ?? kindLabel)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Spacer()
                Text(ClipRow.relative.localizedString(for: item.createdAt, relativeTo: Date()))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.label3)
                IconActionButton(
                    symbol: item.pinned ? "pin.fill" : "pin",
                    help: item.pinned ? "Unpin (⌘P)" : "Pin (⌘P)",
                    tint: Theme.label2,
                    active: item.pinned,
                    size: 24,
                    action: onPin
                )
            }

            // Live rich preview stage
            previewStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Detected smart action pills (if any)
            if !smartActions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(smartActions.prefix(2)) { a in
                        Button { onSmartAction(a) } label: { ActionChip(action: a, prominent: false, compact: true) }
                            .buttonStyle(PressableStyle())
                    }
                    Spacer(minLength: 0)
                }
            }

            // Clean primary action bar
            HStack(spacing: 7) {
                Button(action: onPaste) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard.fill").font(.system(size: 11, weight: .bold))
                        Text("Paste").font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(Capsule().fill(Theme.accentGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.26), lineWidth: 0.75))
                    .shadow(color: Theme.accent.opacity(0.42), radius: 9, y: 2)
                }
                .buttonStyle(PressableStyle())

                Button(action: onCopy) {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .bold))
                        Text(copied ? "Copied" : "Copy").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(copied ? .white : Theme.label1)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(copied ? AnyShapeStyle(Theme.successGradient) : AnyShapeStyle(Theme.cardGradient)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                }
                .buttonStyle(PressableStyle())

                if fitEnabled, let onFit {
                    IconActionButton(symbol: "arrow.down.right.and.arrow.up.left", help: "Fit to app limit", tint: Theme.accentTop, hoverFill: Theme.accent, size: 32, action: onFit)
                }

                IconActionButton(symbol: "trash", help: "Delete (⌘⌫)", tint: Theme.label2, hoverFill: Theme.danger, size: 32, action: onDelete)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.052), Color.white.opacity(0.022)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.085), lineWidth: 1)
        )
    }

    private var kindLabel: String {
        switch item.kind {
        case .text: return "Text"
        case .link: return "Link"
        case .image: return "Image"
        case .file: return "Files"
        }
    }

    @ViewBuilder
    private var previewStage: some View {
        if let swatch = SmartActions.swatch(for: item) {
            let srgb = swatch.usingColorSpace(.sRGB) ?? swatch
            let r = Int((srgb.redComponent * 255).rounded())
            let g = Int((srgb.greenComponent * 255).rounded())
            let b = Int((srgb.blueComponent * 255).rounded())
            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: swatch))
                    .frame(maxWidth: .infinity, maxHeight: 150)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 1.2))
                    .shadow(color: Color(nsColor: swatch).opacity(0.5), radius: 18, y: 6)
                VStack(spacing: 3) {
                    Text((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.label1)
                    Text("rgb(\(r), \(g), \(b))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.label3)
                }
            }
        } else if item.kind == .image, let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
        } else if item.kind == .link {
            let host = URL(string: item.text ?? "")?.host?.replacingOccurrences(of: "www.", with: "") ?? "Link"
            VStack(spacing: 12) {
                Spacer(minLength: 4)
                ZStack {
                    Circle().fill(Theme.selection.opacity(0.18)).frame(width: 68, height: 68)
                    Image(systemName: "globe")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Theme.selection)
                }
                Text(host)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text(item.text ?? "")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.label2)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.045)))
                Spacer(minLength: 4)
            }
        } else {
            let raw = String((item.text ?? item.title).prefix(3000))
            let pretty = SmartDetector.prettyJSON(raw)
            ScrollView(.vertical, showsIndicators: false) {
                Text(pretty ?? raw)
                    .font(pretty != nil ? .system(size: 11.5, design: .monospaced) : .system(size: 13.5))
                    .foregroundStyle(Theme.label1)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8))
        }
    }
}

/// Fit-style Left Hero Card for the Files tab: large file preview inside a glowing ring,
/// filename, size, and effortless 1-click Fit / Drag out / Open / Finder / Remove buttons.
struct FileHeroCard: View {
    let file: ShelfFile?
    let icon: NSImage?
    let url: URL?
    let missing: Bool
    let fitEnabled: Bool
    var onFit: (() -> Void)? = nil
    var onOpen: (() -> Void)? = nil
    var onReveal: (() -> Void)? = nil
    var onCopy: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    let onAddFiles: () -> Void
    let onDropURLs: ([URL]) -> Void

    @State private var dropTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            if let file, let icon {
                Spacer(minLength: 2)
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Theme.selection.opacity(0.18), .clear], center: .center, startRadius: 16, endRadius: 82))
                        .frame(width: 152, height: 152)
                    Circle()
                        .stroke(
                            AngularGradient(
                                colors: [Theme.selection, Theme.accent, Theme.accentTop, Theme.selection],
                                center: .center
                            ),
                            lineWidth: 4.5
                        )
                        .frame(width: 134, height: 134)
                        .opacity(missing ? 0.35 : 0.85)
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 72, height: 72)
                        .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
                }
                .contentShape(Circle())
                .onDrag { url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
                .help("Drag straight out into any app")

                Text(file.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(missing ? "File missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(missing ? Theme.danger : Theme.label1)

                if let folder = url?.deletingLastPathComponent().lastPathComponent, !missing {
                    Text("in \(folder)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    if fitEnabled, !missing, let onFit {
                        Button(action: onFit) {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .bold))
                                Text("Fit").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(Capsule().fill(Theme.accentGradient))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.26), lineWidth: 0.75))
                            .shadow(color: Theme.accent.opacity(0.42), radius: 8, y: 2)
                        }
                        .buttonStyle(PressableStyle())
                    }

                    if !missing, let onOpen {
                        Button(action: onOpen) {
                            Text("Open")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.label1)
                                .padding(.horizontal, 12).frame(height: 32)
                                .background(Capsule().fill(Theme.cardGradient))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    if !missing, let onReveal {
                        IconActionButton(symbol: "folder", help: "Show in Finder", tint: Theme.label2, size: 32, action: onReveal)
                    }
                    if let onRemove {
                        IconActionButton(symbol: "trash", help: "Remove from Shelf", tint: Theme.label2, hoverFill: Theme.danger, size: 32, action: onRemove)
                    }
                }
            } else {
                Spacer(minLength: 4)
                ZStack {
                    Circle()
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                        .foregroundStyle(dropTargeted ? Theme.accentTop : Theme.accent.opacity(0.6))
                        .frame(width: 126, height: 126)
                        .background(Circle().fill(Theme.accent.opacity(dropTargeted ? 0.2 : 0.08)))
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Theme.brandGradient)
                }
                Text("Drop files to hold")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                Text("Drag them back out into any app anytime")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label3)
                    .multilineTextAlignment(.center)
                Button(action: onAddFiles) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 12, weight: .semibold))
                        Text("Choose files…").font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 32)
                    .background(Capsule().fill(Theme.accentGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.75))
                }
                .buttonStyle(PressableStyle())
                Spacer(minLength: 4)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(dropTargeted ? 0.09 : 0.052), Color.white.opacity(0.022)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(dropTargeted ? Theme.accent : Color.white.opacity(0.085), lineWidth: dropTargeted ? 1.8 : 1)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            var collected: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data, let u = URL(dataRepresentation: data, relativeTo: nil) {
                        collected.append(u)
                    } else if let u = item as? URL {
                        collected.append(u)
                    }
                }
            }
            group.notify(queue: .main) {
                guard !collected.isEmpty else { return }
                onDropURLs(collected)
            }
            return !providers.isEmpty
        }
        .animation(Theme.Motion.select, value: dropTargeted)
    }
}

/// Fit-style 2-column File Tile (exact same 76pt rounded-15 tile aesthetic as Fit's app tiles!
/// Zero overlapping corner buttons — full actions live calmly in `FileHeroCard` on the left).
struct FileTile: View, Equatable {
    let file: ShelfFile
    let icon: NSImage
    let missing: Bool
    let selected: Bool
    var query = ""
    @State private var hovering = false

    static func == (a: FileTile, b: FileTile) -> Bool {
        a.file == b.file && a.icon === b.icon && a.missing == b.missing && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.45), radius: 5, y: 2)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 2.5) {
                Highlight.text(file.name, query: query)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(missing ? "Missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(missing ? Theme.danger : (selected ? Theme.label2 : Theme.label3))
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 13)
        .frame(height: 76)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(missing ? 0.5 : 1)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    selected
                        ? AnyShapeStyle(Theme.selectionGradient)
                        : (hovering ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    selected ? Theme.selection : Color.white.opacity(hovering ? 0.22 : 0.085),
                    lineWidth: selected ? 1.8 : 1
                )
        )
        .shadow(color: selected ? Theme.selection.opacity(0.32) : .clear, radius: 12, y: 2)
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Space-bar preview sheet with a clean 2-control action bar.
struct PreviewPane: View {
    let result: HoldResult
    var smartActions: [SmartAction] = []
    var fitEnabled: Bool = true
    var onClose: () -> Void = {}
    var onPerform: (CellAction) -> Void = { _ in }
    var onSmartAction: (SmartAction) -> Void = { _ in }

    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                headerIcon.frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer()
                IconActionButton(
                    symbol: "xmark",
                    help: "Close preview (Space or Esc)",
                    tint: Theme.label2,
                    hoverFill: Color.white.opacity(0.18),
                    size: 26,
                    action: onClose
                )
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(Theme.separator).frame(height: 1)

            actionBar
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.surfaceElevated)
                .shadow(color: .black.opacity(0.65), radius: 34, y: 18)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.specularBorder, lineWidth: 1)
        )
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var actionBar: some View {
        HStack(spacing: 8) {
            primaryActionButton
            ForEach(smartActions.prefix(2)) { a in
                Button { onSmartAction(a) } label: { ActionChip(action: a, prominent: false) }
                    .buttonStyle(PressableStyle())
            }
            Spacer()
            overflowMenu
        }
    }

    private var primaryActionButton: some View {
        let (title, symbol): (String, String) = {
            switch result {
            case .window: return ("Switch to Window", "arrow.up.forward.app.fill")
            case .clip: return ("Paste", "doc.on.clipboard.fill")
            case .file: return ("Open", "arrow.up.forward.square.fill")
            case .session: return ("Restore Session", "arrow.uturn.backward")
            }
        }()
        return Button { onPerform(.activate) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 31)
            .background(Capsule().fill(Theme.accentGradient))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
            .shadow(color: Theme.accent.opacity(0.45), radius: 10, y: 2)
        }
        .buttonStyle(PressableStyle())
    }

    private var overflowMenu: some View {
        Menu {
            switch result {
            case .window(let w):
                Button("Copy Title") { onPerform(.copy) }
                Divider()
                Button("Close Window") { onPerform(.close) }
                Button("Quit \(w.appName)", role: .destructive) { onPerform(.quit) }
            case .clip(let c):
                Button("Copy") { onPerform(.copy) }
                Button(c.pinned ? "Unpin" : "Pin") { onPerform(.pin) }
                if c.kind == .file || c.kind == .image {
                    if fitEnabled { Button("Fit to App Limit…") { onPerform(.fit) } }
                    Button("Show in Finder") { onPerform(.reveal) }
                }
                Divider()
                Button("Delete", role: .destructive) { onPerform(.remove) }
            case .file:
                if fitEnabled { Button("Fit to App Limit…") { onPerform(.fit) } }
                Button("Copy") { onPerform(.copy) }
                Button("Show in Finder") { onPerform(.reveal) }
                Divider()
                Button("Remove from Shelf", role: .destructive) { onPerform(.remove) }
            case .session:
                Button("Copy All Links") { onPerform(.copy) }
                Button("Rename…") { onPerform(.rename) }
                Divider()
                Button("Delete Session", role: .destructive) { onPerform(.remove) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold))
                Text("More").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.label1)
            .padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder private var headerIcon: some View {
        switch result {
        case .window(let w): Image(nsImage: windows.appIcon(for: w)).resizable()
        case .clip(let c):
            if let sw = SmartActions.swatch(for: c) {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: sw))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
            } else if let i = AppIcons.icon(bundleID: c.sourceBundleID) {
                Image(nsImage: i).resizable()
            } else {
                Image(systemName: "doc.on.clipboard").foregroundStyle(Theme.accentTop)
            }
        case .file(let f): Image(nsImage: shelf.icon(for: f)).resizable()
        case .session: Image(systemName: "square.stack.3d.up.fill").foregroundStyle(Theme.accentTop)
        }
    }

    private var title: String {
        switch result {
        case .window(let w): return w.title
        case .clip(let c):
            if SmartActions.swatch(for: c) != nil { return (c.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            return c.kind == .text ? "Clipboard Text" : c.title
        case .file(let f): return f.name
        case .session(let s): return s.name
        }
    }

    private var subtitle: String {
        switch result {
        case .window(let w): return w.appName
        case .clip(let c):
            return [c.sourceAppName, ClipRow.relative.localizedString(for: c.createdAt, relativeTo: Date())]
                .compactMap { $0 }.joined(separator: " · ")
        case .file(let f): return ByteCountFormatter.string(fromByteCount: f.byteSize, countStyle: .file)
        case .session(let s): return s.summary
        }
    }

    @ViewBuilder private var content: some View {
        switch result {
        case .window(let w):
            if let t = windows.thumbnails[w.id] {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            } else {
                Image(nsImage: windows.appIcon(for: w)).resizable().frame(width: 96, height: 96)
            }
        case .clip(let c):
            switch c.kind {
            case .image:
                if let img = clipboard.image(for: c) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }
            case .link:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "globe")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.selection)
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.selection.opacity(0.18)))
                        Text(URL(string: c.text ?? "")?.host?.replacingOccurrences(of: "www.", with: "") ?? "Link")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.label1)
                    }
                    Text(c.text ?? "")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.selection)
                        .textSelection(.enabled)
                        .lineLimit(5)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .file:
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(clipboard.fileURLs(for: c).prefix(10).enumerated()), id: \.offset) { _, u in
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(u.lastPathComponent).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.label1)
                                    Text(u.deletingLastPathComponent().path).font(.system(size: 11)).foregroundStyle(Theme.label3).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
                        }
                    }
                }
            case .text:
                if let sw = SmartActions.swatch(for: c) {
                    colorPreview(swatch: sw, raw: c.text ?? "")
                } else {
                    let raw = String((c.text ?? "").prefix(12_000))
                    let formattedJSON = SmartDetector.prettyJSON(raw)
                    ScrollView {
                        Text(formattedJSON ?? raw)
                            .font(formattedJSON != nil ? .system(size: 13, design: .monospaced) : .system(size: 14.5))
                            .foregroundStyle(Theme.label1)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                }
            }
        case .file(let f):
            VStack(spacing: 14) {
                Image(nsImage: shelf.icon(for: f)).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 180, maxHeight: 180)
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                Text(shelf.url(for: f)?.deletingLastPathComponent().path ?? "")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.label3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        case .session(let s):
            SessionPreview(session: s)
        }
    }

    private func colorPreview(swatch: NSColor, raw: String) -> some View {
        let srgb = swatch.usingColorSpace(.sRGB) ?? swatch
        let r = Int((srgb.redComponent * 255).rounded())
        let g = Int((srgb.greenComponent * 255).rounded())
        let b = Int((srgb.blueComponent * 255).rounded())
        let hex = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: swatch))
                .frame(maxWidth: .infinity, maxHeight: 170)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1.5)
                )
                .shadow(color: Color(nsColor: swatch).opacity(0.45), radius: 24, y: 8)
            HStack(spacing: 12) {
                colorStat(label: "HEX", value: hex)
                colorStat(label: "RGB", value: "rgb(\(r), \(g), \(b))")
            }
            Spacer(minLength: 0)
        }
    }

    private func colorStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Theme.label3)
            Text(value).font(.system(size: 13.5, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.label1).textSelection(.enabled)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

/// Fit-style 2-column Saved Session card: fanned app icons, clean name & count,
/// ONE prominent Restore button, and a quiet `•••` menu for secondary actions.
struct SessionRow: View, Equatable {
    let session: WindowSession
    let selected: Bool
    var query = ""
    var onRestore: () -> Void = {}
    var onPreview: () -> Void = {}
    var onRename: () -> Void = {}
    var onCopyLinks: () -> Void = {}
    var onDelete: () -> Void = {}
    @State private var hovering = false

    static func == (a: SessionRow, b: SessionRow) -> Bool {
        a.session == b.session && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                ForEach(Array(session.bundleIDs.prefix(4).enumerated()), id: \.offset) { i, b in
                    if let icon = AppIcons.icon(bundleID: b) {
                        Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                            .shadow(color: .black.opacity(0.55), radius: 4, x: 1, y: 1)
                            .offset(x: CGFloat(i) * ((selected || hovering) ? 13 : 9))
                            .zIndex(Double(10 - i))
                    }
                }
            }
            .frame(width: 66, height: 36, alignment: .leading)
            .animation(Theme.Motion.select, value: selected || hovering)

            VStack(alignment: .leading, spacing: 2.5) {
                Highlight.text(session.name, query: query)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text("\(session.summary) · \(ClipRow.relative.localizedString(for: session.createdAt, relativeTo: Date()))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if selected || hovering {
                HStack(spacing: 5) {
                    Button(action: onRestore) {
                        Text("Restore")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11).frame(height: 26)
                            .background(Capsule().fill(Theme.accentGradient))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
                            .shadow(color: Theme.accent.opacity(0.45), radius: 8)
                    }
                    .buttonStyle(PressableStyle())

                    Menu {
                        Button("Preview") { onPreview() }
                        Button("Rename…") { onRename() }
                        Button("Copy All Links") { onCopyLinks() }
                        Divider()
                        Button("Delete Session", role: .destructive) { onDelete() }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.label2)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 74)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    selected
                        ? AnyShapeStyle(Theme.selectionGradient)
                        : (hovering ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    selected ? Theme.selection : Color.white.opacity(hovering ? 0.22 : 0.085),
                    lineWidth: selected ? 1.8 : 1
                )
        )
        .shadow(color: selected ? Theme.selection.opacity(0.32) : .clear, radius: 12, y: 2)
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Space-bar preview of a session: every app with its windows, and the tabs per browser.
struct SessionPreview: View {
    let session: WindowSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(session.bundleIDs, id: \.self) { b in
                    let wins = session.windows.filter { $0.bundleID == b }
                    let tabs = session.browserWindows.filter { $0.bundleID == b }.flatMap(\.tabs)
                    HStack(alignment: .top, spacing: 12) {
                        if let icon = AppIcons.icon(bundleID: b) {
                            Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(wins.first?.appName ?? b)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.label1)
                                let count = tabs.isEmpty ? wins.count : tabs.count
                                Text(tabs.isEmpty ? "\(count) win" : "\(count) tabs")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.accentTop)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Capsule().fill(Theme.accent.opacity(0.18)))
                            }
                            ForEach(Array((tabs.isEmpty ? wins.map(\.title) : tabs.map(\.title)).prefix(6).enumerated()), id: \.offset) { _, t in
                                Text(t.isEmpty ? "Untitled" : t)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.label2)
                                    .lineLimit(1)
                            }
                            let total = tabs.isEmpty ? wins.count : tabs.count
                            if total > 6 {
                                Text("+ \(total - 6) more").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.label3)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.045)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

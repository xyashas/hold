import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Live window card: crisp macOS window thumbnail, subtle hover close dot,
/// and a razor-clean Apple white focus ring when selected (zero neon glow).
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
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface1)
                if let t = thumbnail {
                    Image(nsImage: t)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .scaleEffect(selected ? 1.03 : (hovering ? 1.015 : 1))
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34), value: selected)
                        .animation(.easeOut(duration: 0.16), value: hovering)
                        .transition(.opacity)
                } else {
                    Shimmer()
                    Image(nsImage: icon).resizable().frame(width: 42, height: 42)
                        .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                }
            }
            .animation(.easeOut(duration: 0.22), value: thumbnail != nil)
            .overlay(alignment: .topLeading) {
                if hovering {
                    IconActionButton(
                        symbol: "xmark",
                        help: "Close window (⌘W)",
                        tint: Theme.label1,
                        hoverFill: Theme.danger,
                        size: 20,
                        action: onClose
                    )
                    .background(Circle().fill(Color.black.opacity(0.78)))
                    .padding(7)
                    .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
            }
            .frame(height: 112)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        selected
                            ? Color.white.opacity(0.88)
                            : Color.white.opacity(hovering ? 0.24 : 0.09),
                        lineWidth: selected ? 1.5 : 0.75
                    )
            )

            HStack(spacing: 7) {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Highlight.text(window.appName, query: query)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Highlight.text(window.title, query: query)
                        .font(.system(size: 10.5))
                        .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .scaleEffect(selected ? 1.015 : (hovering ? 1.006 : 1))
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hovering = h } }
    }
}

/// Clean Apple Spotlight-style Clipboard row; rich live preview & primary actions live in `ClipHeroCard`.
struct ClipRow: View, Equatable {
    let item: ClipItem
    let image: NSImage?
    let selected: Bool
    var query = ""

    static func == (a: ClipRow, b: ClipRow) -> Bool {
        a.item == b.item && a.image === b.image && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        HStack(spacing: 11) {
            leading
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? Theme.surface3 : Theme.surface2)
                )
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(selected ? 0.16 : 0.08), lineWidth: 0.6)
                )

            VStack(alignment: .leading, spacing: 2) {
                Highlight.text(primary, query: query)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(meta)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .rotationEffect(.degrees(30))
            }

            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 17, height: 17).opacity(selected ? 1 : 0.65)
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 12)
        .frame(height: 58)
        .animation(Theme.Motion.select, value: selected)
    }

    private var iconTint: Color {
        switch item.kind {
        case .link: return Theme.systemBlue
        default: return selected ? Theme.label1 : Theme.label2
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
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: swatch))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
                .padding(3.5)
        } else if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(iconTint)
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

/// Matte graphite Left Hero Card for Clipboard: live preview + crisp pure-white Paste CTA.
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
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                    Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                } else {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.label2)
                }
                Text(item.sourceAppName ?? kindLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Spacer()
                Text(ClipRow.relative.localizedString(for: item.createdAt, relativeTo: Date()))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.label3)
                IconActionButton(
                    symbol: item.pinned ? "pin.fill" : "pin",
                    help: item.pinned ? "Unpin (⌘P)" : "Pin (⌘P)",
                    tint: Theme.label2,
                    active: item.pinned,
                    size: 22,
                    action: onPin
                )
            }

            previewStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !smartActions.isEmpty {
                HStack(spacing: 5) {
                    ForEach(smartActions.prefix(2)) { a in
                        Button { onSmartAction(a) } label: { ActionChip(action: a, prominent: false, compact: true) }
                            .buttonStyle(PressableStyle())
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: 6) {
                Button(action: onPaste) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard.fill").font(.system(size: 10.5, weight: .semibold))
                        Text("Paste").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Theme.primaryLabel)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(Capsule().fill(Theme.primaryFill))
                }
                .buttonStyle(PressableStyle())

                Button(action: onCopy) {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.system(size: 10, weight: .semibold))
                        Text(copied ? "Copied" : "Copy").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(copied ? Color.white : Theme.label1)
                    .padding(.horizontal, 11).frame(height: 30)
                    .background(Capsule().fill(copied ? Theme.success : Theme.surface2))
                    .overlay(Capsule().strokeBorder(copied ? Theme.success : Theme.hairlineHover, lineWidth: 0.6))
                }
                .buttonStyle(PressableStyle())

                if fitEnabled, let onFit {
                    IconActionButton(symbol: "arrow.down.right.and.arrow.up.left", help: "Fit to app limit", tint: Theme.label2, hoverFill: Theme.surface3, size: 30, action: onFit)
                }

                IconActionButton(symbol: "trash", help: "Delete (⌘⌫)", tint: Theme.label2, hoverFill: Theme.danger, size: 30, action: onDelete)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.surface1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.75)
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
            VStack(spacing: 11) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color(nsColor: swatch))
                    .frame(maxWidth: .infinity, maxHeight: 136)
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
                VStack(spacing: 2) {
                    Text((item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.label1)
                    Text("rgb(\(r), \(g), \(b))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.label3)
                }
            }
        } else if item.kind == .image, let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
        } else if item.kind == .link {
            let host = URL(string: item.text ?? "")?.host?.replacingOccurrences(of: "www.", with: "") ?? "Link"
            VStack(spacing: 10) {
                Spacer(minLength: 4)
                ZStack {
                    Circle().fill(Theme.surface2).frame(width: 56, height: 56)
                        .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.6))
                    Image(systemName: "globe")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(Theme.systemBlue)
                }
                Text(host)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text(item.text ?? "")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.label2)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .padding(9)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.45)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
                Spacer(minLength: 4)
            }
        } else {
            let raw = String((item.text ?? item.title).prefix(3000))
            let pretty = SmartDetector.prettyJSON(raw)
            ScrollView(.vertical, showsIndicators: false) {
                Text(pretty ?? raw)
                    .font(pretty != nil ? .system(size: 11.5, design: .monospaced) : .system(size: 13))
                    .foregroundStyle(Theme.label1)
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
            }
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.black.opacity(0.45)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
        }
    }
}

/// Matte graphite Left Hero Card for Files: precision monochrome hardware ring, tabular size,
/// and pure-white Fit CTA.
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
        VStack(spacing: 10) {
            if let file, let icon {
                Spacer(minLength: 2)
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.08), lineWidth: 3)
                        .frame(width: 120, height: 120)
                    Circle()
                        .stroke(
                            missing ? Theme.danger.opacity(0.6) : Color.white.opacity(0.82),
                            lineWidth: 3
                        )
                        .frame(width: 120, height: 120)
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 64, height: 64)
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                }
                .contentShape(Circle())
                .onDrag { url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
                .help("Drag straight out into any app")

                Text(file.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(missing ? "File missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(missing ? Theme.danger : Theme.label1)

                if let folder = url?.deletingLastPathComponent().lastPathComponent, !missing {
                    Text("in \(folder)")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    if fitEnabled, !missing, let onFit {
                        Button(action: onFit) {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10, weight: .bold))
                                Text("Fit").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Theme.primaryLabel)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(Capsule().fill(Theme.primaryFill))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    if !missing, let onOpen {
                        Button(action: onOpen) {
                            Text("Open")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.label1)
                                .padding(.horizontal, 11).frame(height: 30)
                                .background(Capsule().fill(Theme.surface2))
                                .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    if !missing, let onReveal {
                        IconActionButton(symbol: "folder", help: "Show in Finder", tint: Theme.label2, size: 30, action: onReveal)
                    }
                    if let onRemove {
                        IconActionButton(symbol: "trash", help: "Remove from Shelf", tint: Theme.label2, hoverFill: Theme.danger, size: 30, action: onRemove)
                    }
                }
            } else {
                Spacer(minLength: 4)
                ZStack {
                    Circle()
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.4, dash: [6, 5]))
                        .foregroundStyle(dropTargeted ? Color.white : Color.white.opacity(0.24))
                        .frame(width: 110, height: 110)
                        .background(Circle().fill(dropTargeted ? Theme.surface2 : Color.white.opacity(0.03)))
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(dropTargeted ? Color.white : Theme.label2)
                }
                Text("Drop files to hold")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                Text("Drag them back out into any app anytime")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
                    .multilineTextAlignment(.center)
                Button(action: onAddFiles) {
                    HStack(spacing: 5.5) {
                        Image(systemName: "plus").font(.system(size: 11.5, weight: .bold))
                        Text("Choose files…").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Theme.primaryLabel)
                    .padding(.horizontal, 15).frame(height: 30)
                    .background(Capsule().fill(Theme.primaryFill))
                }
                .buttonStyle(PressableStyle())
                Spacer(minLength: 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(dropTargeted ? Theme.surface2 : Theme.surface1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(dropTargeted ? Color.white : Theme.hairline, lineWidth: dropTargeted ? 1.4 : 0.75)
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

/// Clean matte 2-column File Tile with crisp monochrome selection.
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
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Theme.surface3 : Theme.surface2)
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 26, height: 26)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Highlight.text(file.name, query: query)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(missing ? "Missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(missing ? Theme.danger : (selected ? Theme.label2 : Theme.label3))
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 12)
        .frame(height: 68)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(missing ? 0.5 : 1)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(selected ? Theme.surface2 : (hovering ? Theme.hoverFill : Theme.surface1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    selected ? Color.white.opacity(0.8) : (hovering ? Theme.hairlineHover : Theme.hairline),
                    lineWidth: selected ? 1.25 : 0.7
                )
        )
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hovering = h } }
    }
}

/// Space-bar Quick Look preview sheet inside the notch.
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                headerIcon.frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }
                Spacer()
                IconActionButton(
                    symbol: "xmark",
                    help: "Close preview (Space or Esc)",
                    tint: Theme.label2,
                    hoverFill: Theme.surface3,
                    size: 24,
                    action: onClose
                )
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(Theme.separator).frame(height: 0.75)

            actionBar
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surfaceElevated)
                .shadow(color: .black.opacity(0.7), radius: 28, y: 14)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.hairlineHover, lineWidth: 0.75)
        )
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var actionBar: some View {
        HStack(spacing: 7) {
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
            HStack(spacing: 5.5) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.primaryLabel)
            .padding(.horizontal, 13)
            .frame(height: 29)
            .background(Capsule().fill(Theme.primaryFill))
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
            HStack(spacing: 4.5) {
                Image(systemName: "ellipsis").font(.system(size: 11.5, weight: .bold))
                Text("More").font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(Theme.label1)
            .padding(.horizontal, 11).frame(height: 29)
            .background(Capsule().fill(Theme.surface2))
            .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.65))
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
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(nsColor: sw))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
            } else if let i = AppIcons.icon(bundleID: c.sourceBundleID) {
                Image(nsImage: i).resizable()
            } else {
                Image(systemName: "doc.on.clipboard").foregroundStyle(Theme.label2)
            }
        case .file(let f): Image(nsImage: shelf.icon(for: f)).resizable()
        case .session: Image(systemName: "square.stack.3d.up").foregroundStyle(Theme.label1)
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
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
            } else {
                Image(nsImage: windows.appIcon(for: w)).resizable().frame(width: 84, height: 84)
            }
        case .clip(let c):
            switch c.kind {
            case .image:
                if let img = clipboard.image(for: c) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.75))
                }
            case .link:
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 10) {
                        Image(systemName: "globe")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Theme.systemBlue)
                            .frame(width: 36, height: 36)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.surface2))
                        Text(URL(string: c.text ?? "")?.host?.replacingOccurrences(of: "www.", with: "") ?? "Link")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.label1)
                    }
                    Text(c.text ?? "")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.systemBlue)
                        .textSelection(.enabled)
                        .lineLimit(5)
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.45)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .file:
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(clipboard.fileURLs(for: c).prefix(10).enumerated()), id: \.offset) { _, u in
                            HStack(spacing: 10) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 26, height: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(u.lastPathComponent).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.label1)
                                    Text(u.deletingLastPathComponent().path).font(.system(size: 10.5)).foregroundStyle(Theme.label3).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.black.opacity(0.35)))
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
                            .font(formattedJSON != nil ? .system(size: 12.5, design: .monospaced) : .system(size: 14))
                            .foregroundStyle(Theme.label1)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.black.opacity(0.45)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
                }
            }
        case .file(let f):
            VStack(spacing: 12) {
                Image(nsImage: shelf.icon(for: f)).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 164, maxHeight: 164)
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                Text(shelf.url(for: f)?.deletingLastPathComponent().path ?? "")
                    .font(.system(size: 11.5, design: .monospaced))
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
        return VStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: swatch))
                .frame(maxWidth: .infinity, maxHeight: 160)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
            HStack(spacing: 10) {
                colorStat(label: "HEX", value: hex)
                colorStat(label: "RGB", value: "rgb(\(r), \(g), \(b))")
            }
            Spacer(minLength: 0)
        }
    }

    private func colorStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label).font(.system(size: 9.5, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.label3)
            Text(value).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.label1).textSelection(.enabled)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
    }
}

/// Clean matte 2-column Saved Moment card with fanned app icons and crisp white Restore pill.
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
        HStack(spacing: 11) {
            ZStack(alignment: .leading) {
                ForEach(Array(session.bundleIDs.prefix(4).enumerated()), id: \.offset) { i, b in
                    if let icon = AppIcons.icon(bundleID: b) {
                        Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                            .shadow(color: .black.opacity(0.55), radius: 3, x: 1, y: 1)
                            .offset(x: CGFloat(i) * ((selected || hovering) ? 12 : 8.5))
                            .zIndex(Double(10 - i))
                    }
                }
            }
            .frame(width: 60, height: 34, alignment: .leading)
            .animation(Theme.Motion.select, value: selected || hovering)

            VStack(alignment: .leading, spacing: 2) {
                Highlight.text(session.name, query: query)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text("\(session.summary) · \(ClipRow.relative.localizedString(for: session.createdAt, relativeTo: Date()))")
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if selected || hovering {
                HStack(spacing: 5) {
                    Button(action: onRestore) {
                        Text("Restore")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.primaryLabel)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().fill(Theme.primaryFill))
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
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.label2)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Theme.surface3))
                            .overlay(Circle().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 66)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(selected ? Theme.surface2 : (hovering ? Theme.hoverFill : Theme.surface1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    selected ? Color.white.opacity(0.8) : (hovering ? Theme.hairlineHover : Theme.hairline),
                    lineWidth: selected ? 1.25 : 0.7
                )
        )
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hovering = h } }
    }
}

/// Space-bar preview of a session: every app with its windows and browser tabs.
struct SessionPreview: View {
    let session: WindowSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(session.bundleIDs, id: \.self) { b in
                    let wins = session.windows.filter { $0.bundleID == b }
                    let tabs = session.browserWindows.filter { $0.bundleID == b }.flatMap(\.tabs)
                    HStack(alignment: .top, spacing: 11) {
                        if let icon = AppIcons.icon(bundleID: b) {
                            Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                        }
                        VStack(alignment: .leading, spacing: 3.5) {
                            HStack(spacing: 6) {
                                Text(wins.first?.appName ?? b)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Theme.label1)
                                let count = tabs.isEmpty ? wins.count : tabs.count
                                Text(tabs.isEmpty ? "\(count) win" : "\(count) tabs")
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.label2)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Capsule().fill(Theme.surface2))
                            }
                            ForEach(Array((tabs.isEmpty ? wins.map(\.title) : tabs.map(\.title)).prefix(6).enumerated()), id: \.offset) { _, t in
                                Text(t.isEmpty ? "Untitled" : t)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.label2)
                                    .lineLimit(1)
                            }
                            let total = tabs.isEmpty ? wins.count : tabs.count
                            if total > 6 {
                                Text("+ \(total - 6) more").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.label3)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.black.opacity(0.35)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.65))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

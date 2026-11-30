import AppKit
import SwiftUI

struct WindowCard: View, Equatable {
    let window: WindowInfo
    let thumbnail: NSImage?
    let icon: NSImage
    let selected: Bool
    var query = ""
    var onClose: () -> Void = {}
    var onQuit: () -> Void = {}
    @State private var hovering = false

    static func == (a: WindowCard, b: WindowCard) -> Bool {
        a.window == b.window && a.thumbnail === b.thumbnail && a.icon === b.icon && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.cardGradient)
                if let t = thumbnail {
                    Image(nsImage: t)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // A subtle camera push-in on the selected window.
                        .scaleEffect(selected ? 1.06 : (hovering ? 1.025 : 1))
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.42), value: selected)
                        .animation(.easeOut(duration: 0.2), value: hovering)
                        .transition(.opacity)

                    // Subtle bottom scrim so overlays stay legible on bright windows.
                    LinearGradient(
                        colors: [.clear, .clear, Color.black.opacity(0.32)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                } else {
                    RadialGradient(
                        colors: [Theme.accent.opacity(0.16), .clear],
                        center: .center,
                        startRadius: 2,
                        endRadius: 90
                    )
                    Shimmer()
                    Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                }
            }
            .animation(.easeOut(duration: 0.25), value: thumbnail != nil)
            .overlay(alignment: .topLeading) {
                // Close & Quit quick controls: appear cleanly on hover or selection.
                if hovering || selected {
                    HStack(spacing: 4) {
                        IconActionButton(
                            symbol: "xmark",
                            help: "Close window (⌘W)",
                            tint: Theme.label1,
                            hoverFill: Theme.danger,
                            size: 21,
                            action: onClose
                        )
                        IconActionButton(
                            symbol: "power",
                            help: "Quit \(window.appName) (⌘Q)",
                            tint: Theme.label2,
                            hoverFill: Theme.danger.opacity(0.9),
                            size: 21,
                            action: onQuit
                        )
                    }
                    .padding(3)
                    .background(Capsule().fill(Color.black.opacity(0.68)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                    .padding(7)
                    .transition(.scale(scale: 0.7, anchor: .topLeading).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if selected {
                    HStack(spacing: 3) {
                        Text("Switch")
                            .font(.system(size: 10, weight: .semibold))
                        Text("↩")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(Capsule().fill(Color.black.opacity(0.72)))
                    .overlay(Capsule().strokeBorder(Theme.selection.opacity(0.7), lineWidth: 0.75))
                    .padding(7)
                    .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
                }
            }
            .frame(height: 116)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        selected
                            ? AnyShapeStyle(LinearGradient(colors: [Theme.selection, Theme.accentTop], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(hovering ? Color.white.opacity(0.22) : Color.white.opacity(0.09)),
                        lineWidth: selected ? 2.5 : 1
                    )
            )
            // One shadow, only on the selected card so fast cursor sweeps stay silky smooth.
            .shadow(color: selected ? Theme.selection.opacity(0.48) : .clear, radius: 16, y: 6)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    Highlight.text(window.appName, query: query)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                }
                Highlight.text(window.title, query: query)
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .scaleEffect(selected ? 1.028 : (hovering ? 1.01 : 1))
        .offset(y: selected ? -1.5 : 0)
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

struct ClipRow: View, Equatable {
    let item: ClipItem
    let image: NSImage?
    let selected: Bool
    var query = ""
    /// Smart actions, passed only for the selected row.
    var actions: [SmartAction] = []
    var onAction: (SmartAction) -> Void = { _ in }
    var onCopy: () -> Void = {}
    var onPin: () -> Void = {}
    var onPreview: () -> Void = {}
    var onDelete: () -> Void = {}
    @State private var hovering = false

    static func == (a: ClipRow, b: ClipRow) -> Bool {
        a.item == b.item && a.image === b.image && a.selected == b.selected && a.query == b.query && a.actions == b.actions
    }

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                )
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(selected ? 0.18 : 0.09), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 3) {
                Highlight.text(primary, query: query)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(item.kind == .text ? 2 : 1)
                    .truncationMode(.tail)
                Text(meta)
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if !actions.isEmpty {
                HStack(spacing: 5) {
                    ForEach(actions.prefix(2)) { a in
                        Button { onAction(a) } label: { ActionChip(action: a, prominent: a.id == actions.first?.id, compact: true) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .transition(.opacity.combined(with: .offset(x: 8)))
            }

            if selected || hovering {
                HStack(spacing: 4) {
                    IconActionButton(
                        symbol: "doc.on.doc",
                        help: "Copy (⌘C)",
                        tint: Theme.label2,
                        hoverFill: Theme.accent.opacity(0.32),
                        size: 24,
                        action: onCopy
                    )
                    IconActionButton(
                        symbol: item.pinned ? "pin.fill" : "pin",
                        help: item.pinned ? "Unpin (⌘P)" : "Pin (⌘P)",
                        tint: Theme.label2,
                        hoverFill: Theme.accent.opacity(0.32),
                        active: item.pinned,
                        size: 24,
                        action: onPin
                    )
                    IconActionButton(
                        symbol: "eye",
                        help: "Preview (Space)",
                        tint: Theme.label2,
                        hoverFill: Color.white.opacity(0.18),
                        size: 24,
                        action: onPreview
                    )
                    IconActionButton(
                        symbol: "trash",
                        help: "Delete (⌘⌫)",
                        tint: Theme.label2,
                        hoverFill: Theme.danger.opacity(0.85),
                        size: 24,
                        action: onDelete
                    )
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            } else if item.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accentTop)
                    .rotationEffect(.degrees(30))
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.2).combined(with: .offset(y: -10)).combined(with: .opacity),
                        removal: .scale(scale: 0.5).combined(with: .opacity)
                    ))
            }

            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 19, height: 19).opacity(selected ? 1 : 0.78)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        // The selected background is drawn by the panel so it can glide between rows.
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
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
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: swatch))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                .shadow(color: Color(nsColor: swatch).opacity(0.55), radius: 6)
                .padding(5)
        } else if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .semibold))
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
            parts.append(count == 1 ? "1 character" : "\(count) characters")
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

struct FileTile: View, Equatable {
    let file: ShelfFile
    let icon: NSImage
    let missing: Bool
    let selected: Bool
    var query = ""
    var fitEnabled = true
    var onFit: () -> Void = {}
    var onReveal: () -> Void = {}
    var onRemove: () -> Void = {}
    @State private var hovering = false

    static func == (a: FileTile, b: FileTile) -> Bool {
        a.file == b.file && a.icon === b.icon && a.missing == b.missing && a.selected == b.selected && a.query == b.query && a.fitEnabled == b.fitEnabled
    }

    var body: some View {
        VStack(spacing: 7) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 58, height: 58)
                .shadow(color: .black.opacity(selected ? 0.65 : 0.45), radius: selected ? 14 : 7, y: selected ? 8 : 4)
                .offset(y: selected ? -3 : (hovering ? -1.5 : 0))
                .rotationEffect(.degrees(selected ? -3 : 0))
            Highlight.text(file.name, query: query)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.label1)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(missing ? "Missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(missing ? Theme.danger : Theme.label3)
        }
        .padding(11)
        .frame(width: 118)
        .opacity(missing ? 0.5 : 1)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(selected ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(hovering ? Theme.cardHoverGradient : Theme.cardGradient))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    selected ? Theme.selection : Color.white.opacity(hovering ? 0.18 : 0.08),
                    lineWidth: selected ? 1.5 : 1
                )
        )
        .overlay(alignment: .topTrailing) {
            if hovering || selected {
                HStack(spacing: 3) {
                    if !missing && fitEnabled {
                        IconActionButton(
                            symbol: "arrow.down.right.and.arrow.up.left",
                            help: "Fit to app size limit",
                            tint: Theme.accentTop,
                            hoverFill: Theme.accent,
                            size: 19,
                            action: onFit
                        )
                    }
                    if !missing {
                        IconActionButton(
                            symbol: "folder",
                            help: "Show in Finder",
                            tint: Theme.label2,
                            hoverFill: Theme.accent.opacity(0.35),
                            size: 19,
                            action: onReveal
                        )
                    }
                    IconActionButton(
                        symbol: "xmark",
                        help: "Remove from Shelf",
                        tint: Theme.label2,
                        hoverFill: Theme.danger,
                        size: 19,
                        action: onRemove
                    )
                }
                .padding(5)
                .transition(.scale(scale: 0.7, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .shadow(color: selected ? Theme.selection.opacity(0.32) : .clear, radius: 12, y: 4)
        .scaleEffect(selected ? 1.03 : 1)
        .animation(Theme.Motion.select, value: selected)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Space-bar (or eye-button) preview of the selected item, with direct one-click actions.
struct PreviewPane: View {
    let result: HoldResult
    var smartActions: [SmartAction] = []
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
            secondaryActions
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
                Text(title).font(.system(size: 12, weight: .semibold))
                Keycap(label: "↩", size: 17, lit: true)
            }
            .foregroundStyle(.white)
            .padding(.leading, 12).padding(.trailing, 5)
            .frame(height: 30)
            .background(Capsule().fill(Theme.accentGradient))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
            .shadow(color: Theme.accent.opacity(0.45), radius: 10, y: 2)
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder
    private var secondaryActions: some View {
        switch result {
        case .window(let w):
            IconActionButton(symbol: "doc.on.doc", help: "Copy Title", size: 28) { onPerform(.copy) }
            IconActionButton(symbol: "xmark", help: "Close Window (⌘W)", hoverFill: Theme.danger, size: 28) { onPerform(.close) }
            IconActionButton(symbol: "power", help: "Quit \(w.appName) (⌘Q)", hoverFill: Theme.danger, size: 28) { onPerform(.quit) }
        case .clip(let c):
            if c.kind == .file || c.kind == .image {
                IconActionButton(symbol: "arrow.down.right.and.arrow.up.left", help: "Fit to App Limit", tint: Theme.accentTop, hoverFill: Theme.accent, size: 28) { onPerform(.fit) }
            }
            IconActionButton(symbol: "doc.on.doc", help: "Copy (⌘C)", size: 28) { onPerform(.copy) }
            IconActionButton(symbol: c.pinned ? "pin.fill" : "pin", help: c.pinned ? "Unpin (⌘P)" : "Pin (⌘P)", active: c.pinned, size: 28) { onPerform(.pin) }
            if c.kind == .file || c.kind == .image {
                IconActionButton(symbol: "folder", help: "Show in Finder", size: 28) { onPerform(.reveal) }
            }
            IconActionButton(symbol: "trash", help: "Delete (⌘⌫)", hoverFill: Theme.danger, size: 28) { onPerform(.remove) }
        case .file:
            IconActionButton(symbol: "arrow.down.right.and.arrow.up.left", help: "Fit to App Limit", tint: Theme.accentTop, hoverFill: Theme.accent, size: 28) { onPerform(.fit) }
            IconActionButton(symbol: "doc.on.doc", help: "Copy (⌘C)", size: 28) { onPerform(.copy) }
            IconActionButton(symbol: "folder", help: "Show in Finder", size: 28) { onPerform(.reveal) }
            IconActionButton(symbol: "trash", help: "Remove from Shelf", hoverFill: Theme.danger, size: 28) { onPerform(.remove) }
        case .session:
            IconActionButton(symbol: "link", help: "Copy All Links (⌘C)", size: 28) { onPerform(.copy) }
            IconActionButton(symbol: "pencil", help: "Rename Session", size: 28) { onPerform(.rename) }
            IconActionButton(symbol: "trash", help: "Delete Session", hoverFill: Theme.danger, size: 28) { onPerform(.remove) }
        }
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

/// A saved window session in the results: overlapping app icons, name, summary, and quick controls.
struct SessionRow: View, Equatable {
    let session: WindowSession
    let selected: Bool
    var query = ""
    var onRestore: () -> Void = {}
    var onPreview: () -> Void = {}
    var onRename: () -> Void = {}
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
                            .offset(x: CGFloat(i) * ((selected || hovering) ? 14 : 10))
                            .zIndex(Double(10 - i))
                    }
                }
            }
            .frame(width: 72, height: 38, alignment: .leading)
            .animation(Theme.Motion.select, value: selected || hovering)

            VStack(alignment: .leading, spacing: 3) {
                Highlight.text(session.name, query: query)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text("\(session.summary) · \(ClipRow.relative.localizedString(for: session.createdAt, relativeTo: Date()))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if selected || hovering {
                HStack(spacing: 5) {
                    IconActionButton(symbol: "eye", help: "Preview windows & tabs (Space)", tint: Theme.label2, size: 24, action: onPreview)
                    IconActionButton(symbol: "pencil", help: "Rename session", tint: Theme.label2, size: 24, action: onRename)
                    IconActionButton(symbol: "trash", help: "Delete session (⌘⌫)", tint: Theme.label2, hoverFill: Theme.danger, size: 24, action: onDelete)
                    Button(action: onRestore) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .bold))
                            Text("Restore").font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11).frame(height: 25)
                        .background(Capsule().fill(Theme.accentGradient))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
                        .shadow(color: Theme.accent.opacity(0.45), radius: 8)
                    }
                    .buttonStyle(PressableStyle())
                }
                .transition(.opacity.combined(with: .offset(x: 8)))
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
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

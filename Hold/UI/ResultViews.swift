import AppKit
import SwiftUI

struct WindowCard: View, Equatable {
    let window: WindowInfo
    let thumbnail: NSImage?
    let icon: NSImage
    let selected: Bool
    var query = ""
    var onClose: () -> Void = {}
    @State private var hovering = false
    @State private var hoverX = false

    static func == (a: WindowCard, b: WindowCard) -> Bool {
        a.window == b.window && a.thumbnail === b.thumbnail && a.icon === b.icon && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.cardGradient)
                if let t = thumbnail {
                    Image(nsImage: t)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // A slow push-in on the selected window, like a camera leaning closer.
                        .scaleEffect(selected ? 1.06 : 1)
                        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.45), value: selected)
                        .transition(.opacity)
                } else {
                    Shimmer()
                    Image(nsImage: icon).resizable().frame(width: 46, height: 46)
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                }
            }
            .animation(.easeOut(duration: 0.25), value: thumbnail != nil)
            .overlay(alignment: .topLeading) {
                // Close, like the red dot: shown on hover or when selected.
                if hovering || selected {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(hoverX ? Color.white : Theme.label1)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(hoverX ? Theme.danger : Color.black.opacity(0.72)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    }
                    .buttonStyle(PressableStyle())
                    .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverX = h } }
                    .help("Close window (⌘W)")
                    .padding(7)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(height: 116)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.selection : Color.white.opacity(0.08), lineWidth: selected ? 3 : 1)
            )
            // One shadow, and only on the selected card: cheap to draw while the pointer sweeps.
            .shadow(color: selected ? Theme.selection.opacity(0.45) : .clear, radius: 14, y: 6)

            HStack(spacing: 7) {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                Highlight.text(window.appName, query: query)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
            }
            Highlight.text(window.title, query: query)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.label2)
                .lineLimit(1)
        }
        .scaleEffect(selected ? 1.03 : 1)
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

    static func == (a: ClipRow, b: ClipRow) -> Bool {
        a.item == b.item && a.image === b.image && a.selected == b.selected && a.query == b.query && a.actions == b.actions
    }

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.16)))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                Highlight.text(primary, query: query)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(item.kind == .text ? 2 : 1)
                    .truncationMode(.tail)
                Text(meta)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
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
            if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accentTop)
                    .rotationEffect(.degrees(30))
                    .transition(.asymmetric(insertion: .scale(scale: 0.2).combined(with: .offset(y: -10)).combined(with: .opacity),
                                            removal: .scale(scale: 0.5).combined(with: .opacity)))
            }
            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18).opacity(selected ? 1 : 0.8)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        // The selected background is drawn by the panel so it can slide between rows.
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
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: swatch))
                .padding(6)
        } else if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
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
        case .text: parts.append("\((item.text ?? "").count) characters")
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

    static func == (a: FileTile, b: FileTile) -> Bool {
        a.file == b.file && a.icon === b.icon && a.missing == b.missing && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        VStack(spacing: 7) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 60, height: 60)
                .shadow(color: .black.opacity(selected ? 0.6 : 0.45), radius: selected ? 12 : 7, y: selected ? 8 : 4)
                .offset(y: selected ? -3 : 0)
                .rotationEffect(.degrees(selected ? -3 : 0))
            Highlight.text(file.name, query: query)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.label1)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(missing ? "Missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                .font(.system(size: 10.5))
                .foregroundStyle(missing ? Theme.danger : Theme.label3)
        }
        .padding(11)
        .frame(width: 118)
        .opacity(missing ? 0.5 : 1)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(Theme.cardGradient))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Theme.selection : Color.white.opacity(0.07), lineWidth: selected ? 1.5 : 1)
        )
        .scaleEffect(selected ? 1.03 : 1)
        .animation(Theme.Motion.select, value: selected)
    }
}

/// Space bar preview of the selected item, drawn over the results.
struct PreviewPane: View {
    let result: HoldResult
    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                headerIcon.frame(width: 22, height: 22)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.label1).lineLimit(1)
                Spacer()
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.label3).lineLimit(1)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x1A1824), Color(hex: 0x111018)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.55), radius: 30, y: 16)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .padding(.vertical, 12)
    }

    @ViewBuilder private var headerIcon: some View {
        switch result {
        case .window(let w): Image(nsImage: windows.appIcon(for: w)).resizable()
        case .clip(let c): if let i = AppIcons.icon(bundleID: c.sourceBundleID) { Image(nsImage: i).resizable() } else { Image(systemName: "doc.on.clipboard").foregroundStyle(Theme.accentTop) }
        case .file(let f): Image(nsImage: shelf.icon(for: f)).resizable()
        case .session: Image(systemName: "square.stack.3d.up.fill").foregroundStyle(Theme.accentTop)
        }
    }

    private var title: String {
        switch result {
        case .window(let w): return w.title
        case .clip(let c): return c.kind == .text ? "Text" : c.title
        case .file(let f): return f.name
        case .session(let s): return s.name
        }
    }

    private var subtitle: String {
        switch result {
        case .window(let w): return w.appName
        case .clip(let c): return [c.sourceAppName, ClipRow.relative.localizedString(for: c.createdAt, relativeTo: Date())].compactMap { $0 }.joined(separator: " · ")
        case .file(let f): return ByteCountFormatter.string(fromByteCount: f.byteSize, countStyle: .file)
        case .session(let s): return s.summary
        }
    }

    @ViewBuilder private var content: some View {
        switch result {
        case .window(let w):
            if let t = windows.thumbnails[w.id] {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(nsImage: windows.appIcon(for: w)).resizable().frame(width: 96, height: 96)
            }
        case .clip(let c):
            switch c.kind {
            case .image:
                if let img = clipboard.image(for: c) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            case .link:
                VStack(alignment: .leading, spacing: 10) {
                    Text(URL(string: c.text ?? "")?.host ?? "Link").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.label1)
                    Text(c.text ?? "").font(.system(size: 13, design: .monospaced)).foregroundStyle(Theme.selection).lineLimit(4)
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .file:
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(clipboard.fileURLs(for: c).prefix(8).enumerated()), id: \.offset) { _, u in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 28, height: 28)
                            Text(u.lastPathComponent).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.label1)
                            Spacer()
                        }
                    }
                    Spacer()
                }
            case .text:
                ScrollView {
                    Text(String((c.text ?? "").prefix(12_000)))
                        .font(.system(size: 14.5))
                        .foregroundStyle(Theme.label1)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .file(let f):
            VStack(spacing: 14) {
                Image(nsImage: shelf.icon(for: f)).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 220, maxHeight: 220)
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                Text(shelf.url(for: f)?.deletingLastPathComponent().path ?? "")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.label3).lineLimit(1).truncationMode(.middle)
            }
        case .session(let s):
            SessionPreview(session: s)
        }
    }
}

/// A saved window session in the results: overlapping app icons, name, what's in it.
struct SessionRow: View, Equatable {
    let session: WindowSession
    let selected: Bool
    var query = ""

    static func == (a: SessionRow, b: SessionRow) -> Bool {
        a.session == b.session && a.selected == b.selected && a.query == b.query
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                ForEach(Array(session.bundleIDs.prefix(4).enumerated()), id: \.offset) { i, b in
                    if let icon = AppIcons.icon(bundleID: b) {
                        Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                            .shadow(color: .black.opacity(0.5), radius: 3, x: 1)
                            .offset(x: CGFloat(i) * (selected ? 13 : 10))
                            .zIndex(Double(10 - i))
                    }
                }
            }
            .frame(width: 66, height: 38, alignment: .leading)
            .animation(Theme.Motion.select, value: selected)

            VStack(alignment: .leading, spacing: 3) {
                Highlight.text(session.name, query: query)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text("\(session.summary) · \(ClipRow.relative.localizedString(for: session.createdAt, relativeTo: Date()))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if selected {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .bold))
                    Text("Restore").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(Theme.accentGradient))
                .transition(.opacity.combined(with: .offset(x: 8)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .animation(Theme.Motion.select, value: selected)
    }
}

/// Space-bar preview of a session: every app with its windows, and the tabs per browser.
struct SessionPreview: View {
    let session: WindowSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(session.bundleIDs, id: \.self) { b in
                    let wins = session.windows.filter { $0.bundleID == b }
                    let tabs = session.browserWindows.filter { $0.bundleID == b }.flatMap(\.tabs)
                    HStack(alignment: .top, spacing: 12) {
                        if let icon = AppIcons.icon(bundleID: b) {
                            Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(wins.first?.appName ?? b).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.label1)
                            ForEach(Array((tabs.isEmpty ? wins.map(\.title) : tabs.map(\.title)).prefix(6).enumerated()), id: \.offset) { _, t in
                                Text(t.isEmpty ? "Untitled" : t).font(.system(size: 12)).foregroundStyle(Theme.label2).lineLimit(1)
                            }
                            let total = tabs.isEmpty ? wins.count : tabs.count
                            if total > 6 {
                                Text("+ \(total - 6) more").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.label3)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

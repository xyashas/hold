import AppKit
import SwiftUI

/// The full panel: search field, tabs, results (or a large preview), context-aware hints.
struct PanelView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var settings: AppSettings
    /// The selection highlight glides between clipboard rows instead of blinking.
    @Namespace private var selectionNS

    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $c.query, focusToken: c.focusToken, trigger: settings.trigger)
                .padding(.top, c.geometry.notchSize.height + 12)
                .modifier(StaggerIn(index: 0, on: c.contentVisible))

            TabBar(tab: $c.tab, counts: counts, collecting: collect.isActive, collectCount: collect.tray.count,
                   onCollect: { collect.toggle() }, onGrab: { c.app.grab.start() }, lit: c.litKey)
                .padding(.top, 12)
                .modifier(StaggerIn(index: 1, on: c.contentVisible))

            ZStack {
                results
                    .id(c.tab)
                    .transition(.asymmetric(insertion: .offset(x: c.tabForward ? 34 : -34).combined(with: .opacity),
                                            removal: .offset(x: c.tabForward ? -20 : 20).combined(with: .opacity)))
                    .opacity(c.previewing ? 0.25 : 1)
                    .blur(radius: c.previewing ? 6 : 0)
                    .scaleEffect(c.previewing ? 0.985 : 1)
                if c.previewing, let r = c.selectedResult {
                    PreviewPane(result: r)
                        .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity).combined(with: .offset(y: 10)),
                                                removal: .scale(scale: 0.96).combined(with: .opacity)))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.8), value: c.previewing)

            Rectangle().fill(Theme.separator).frame(height: 1)
            FooterHints(hints: c.footerHints, lit: c.litKey)
                .frame(height: 42)
                .animation(Theme.Motion.select, value: c.selectedID)
        }
        .padding(.horizontal, 24)
    }

    private var counts: [PanelTab: Int] {
        [.windows: windows.windows.count, .clipboard: clipboard.items.count, .files: shelf.files.count]
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if c.sections.isEmpty {
                        EmptyState(query: c.query, tab: c.tab)
                            .modifier(StaggerIn(index: 2, on: c.contentVisible))
                    }
                    ForEach(Array(c.sections.enumerated()), id: \.element.id) { i, section in
                        sectionView(section)
                            .modifier(StaggerIn(index: i + 2, on: c.contentVisible))
                    }
                }
                .padding(.vertical, 14)
            }
            .onChange(of: c.selection) { _, _ in
                guard let id = c.selectedID else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ s: ResultSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(s.title.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.label3)
                Text("\(s.results.count)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label3)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                if s.id == "windows" {
                    Spacer()
                    Button { c.saveSession(clear: false) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.stack.3d.down.right").font(.system(size: 10.5, weight: .bold))
                            Text("Save as session").font(.system(size: 11.5, weight: .semibold))
                            Keycap(label: "⌘S", size: 16, lit: c.litKey == "⌘S")
                        }
                        .foregroundStyle(Theme.label2)
                        .padding(.leading, 9).padding(.trailing, 4).frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(PressableStyle())
                    .help("Save every open window and browser tab. ⌘⇧S also clears your desktop.")
                }
            }
            .padding(.leading, 4)
            switch s.style {
            case .cards:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 182, maximum: 210), spacing: 14)], alignment: .leading, spacing: 16) {
                    ForEach(s.results) { r in cell(r) }
                }
            case .rows:
                VStack(spacing: 3) { ForEach(s.results) { r in cell(r) } }
            case .tiles:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118, maximum: 130), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(s.results) { r in cell(r) }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ r: HoldResult) -> some View {
        let selected = c.selectedID == r.id
        Group {
            switch r {
            case .window(let w):
                // Equatable: only the cards whose inputs changed are re-rendered while you move.
                WindowCard(window: w, thumbnail: windows.thumbnails[w.id], icon: windows.appIcon(for: w), selected: selected,
                           query: c.query, onClose: { c.perform(.close, r.id) })
                    .equatable()
            case .clip(let item):
                ClipRow(item: item, image: item.kind == .image ? clipboard.image(for: item) : nil, selected: selected,
                        query: c.query, actions: selected ? c.actions(for: r) : [], onAction: { c.run($0) })
                    .equatable()
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.selectionGradient)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.selection.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: Theme.selection.opacity(0.25), radius: 10)
                                .matchedGeometryEffect(id: "clipSelection", in: selectionNS)
                        }
                    }
                    .onDrag { dragProvider(for: item) }
            case .session(let s):
                SessionRow(session: s, selected: selected, query: c.query)
                    .equatable()
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.selectionGradient)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.selection.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: Theme.selection.opacity(0.25), radius: 10)
                                .matchedGeometryEffect(id: "clipSelection", in: selectionNS)
                        }
                    }
            case .file(let f):
                FileTile(file: f, icon: shelf.icon(for: f), missing: shelf.isMissing(f), selected: selected, query: c.query)
                    .equatable()
                    .onDrag { shelf.url(for: f).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
            }
        }
        // Pressed: a quick dip and glow before the action runs.
        .scaleEffect(c.firingID == r.id ? 0.965 : 1)
        .brightness(c.firingID == r.id ? 0.07 : 0)
        .animation(.spring(response: 0.14, dampingFraction: 0.6), value: c.firingID == r.id)
        .overlay(alignment: .topTrailing) {
            if c.copiedID == r.id {
                CopiedTag()
                    .offset(x: -8, y: 8)
                    .transition(.scale(scale: 0.4, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                removal: .opacity.combined(with: .offset(x: -28)).combined(with: .scale(scale: 0.96))))
        .id(r.id)
        .contentShape(Rectangle())
        .onHover { inside in if inside { c.hoverSelect(r.id) } }
        .onTapGesture { c.activate(r.id) }
        .contextMenu { menu(for: r) }
    }

    @ViewBuilder
    private func menu(for r: HoldResult) -> some View {
        switch r {
        case .window(let w):
            Button("Switch to Window") { c.perform(.activate, r.id) }
            Button("Copy Title") { c.perform(.copy, r.id) }
            Divider()
            Button("Close Window") { c.perform(.close, r.id) }
            Button("Quit \(w.appName)") { c.perform(.quit, r.id) }
        case .clip(let item):
            Button("Paste") { c.perform(.activate, r.id) }
            Button("Copy") { c.perform(.copy, r.id) }
            Button(item.pinned ? "Unpin" : "Pin") { c.perform(.pin, r.id) }
            if item.kind == .file || item.kind == .image { Button("Show in Finder") { c.perform(.reveal, r.id) } }
            Divider()
            Button("Delete", role: .destructive) { c.perform(.remove, r.id) }
        case .session:
            Button("Restore") { c.perform(.activate, r.id) }
            Button("Rename…") { c.perform(.rename, r.id) }
            Button("Copy All Links") { c.perform(.copy, r.id) }
            Divider()
            Button("Delete Session", role: .destructive) { c.perform(.remove, r.id) }
        case .file:
            Button("Open") { c.perform(.activate, r.id) }
            Button("Copy") { c.perform(.copy, r.id) }
            Button("Show in Finder") { c.perform(.reveal, r.id) }
            Divider()
            Button("Remove from Shelf", role: .destructive) { c.perform(.remove, r.id) }
        }
    }

    private func dragProvider(for item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .text, .link: return NSItemProvider(object: (item.text ?? "") as NSString)
        case .image: return clipboard.imageURL(for: item).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        case .file: return clipboard.fileURLs(for: item).first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    let focusToken: Int
    let trigger: TriggerKeys
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(text.isEmpty ? Theme.label2 : Theme.accentTop)
                .symbolEffect(.bounce, value: text.isEmpty)
            TextField("", text: $text, prompt: Text("Search windows, clipboard and files").foregroundColor(Theme.label3))
                .textFieldStyle(.plain)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Theme.label1)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.label3)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }
            HStack(spacing: 4) {
                ForEach(trigger.symbols, id: \.self) { Keycap(label: $0, size: 24) }
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 56)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.095), Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(text.isEmpty ? Color.white.opacity(0.07) : Theme.accent.opacity(0.7), lineWidth: text.isEmpty ? 1 : 1.5)
        )
        .shadow(color: Theme.accent.opacity(text.isEmpty ? 0 : 0.25), radius: 14)
        .animation(Theme.Motion.select, value: text.isEmpty)
        .onChange(of: focusToken) { _, _ in focused = true }
        .onAppear { focused = true }
    }
}

struct TabBar: View {
    @Binding var tab: PanelTab
    let counts: [PanelTab: Int]
    let collecting: Bool
    var collectCount = 0
    let onCollect: () -> Void
    var onGrab: () -> Void = {}
    var lit: String? = nil
    @Namespace private var ns

    private func symbol(_ t: PanelTab) -> String {
        switch t {
        case .all: return "sparkles"
        case .windows: return "square.grid.2x2"
        case .clipboard: return "doc.on.clipboard"
        case .files: return "folder"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(PanelTab.allCases.enumerated()), id: \.element) { i, t in
                HStack(spacing: 7) {
                    Image(systemName: symbol(t)).font(.system(size: 12, weight: .semibold))
                    Text(t.rawValue).font(.system(size: 13, weight: .semibold))
                    if let n = counts[t], n > 0 {
                        Text("\(n)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(tab == t ? Theme.label2 : Theme.label3)
                            .contentTransition(.numericText(value: Double(n)))
                            .animation(Theme.Motion.pop, value: n)
                    }
                }
                .foregroundStyle(tab == t ? Theme.label1 : Theme.label2)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background {
                    if tab == t {
                        Capsule()
                            .fill(LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                            .matchedGeometryEffect(id: "tab", in: ns)
                    }
                }
                .contentShape(Capsule())
                .onTapGesture { withAnimation(Theme.Motion.select) { tab = t } }
                .help("⌘\(i + 1)")
            }
            Spacer()
            Button(action: onGrab) {
                HStack(spacing: 7) {
                    Image(systemName: "text.viewfinder").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accentTop)
                    Text("Grab")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Keycap(label: "⌘G", size: 18, lit: lit == "⌘G")
                }
                .padding(.leading, 11).padding(.trailing, 5)
                .frame(height: 30)
                .background(Capsule().fill(Theme.cardGradient))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
            .help("Drag a box over any text on screen to copy it")

            Button(action: onCollect) {
                HStack(spacing: 7) {
                    Circle().fill(collecting ? Color.white : Theme.accent).frame(width: 7, height: 7)
                        .shadow(color: Theme.accent, radius: collecting ? 0 : 4)
                    Text(collecting ? (collectCount > 0 ? "Collecting · \(collectCount)" : "Collecting") : "Collect")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(collecting ? Color.white : Theme.label1)
                        .contentTransition(.numericText())
                    Keycap(label: "⌘K", size: 18, lit: lit == "⌘K")
                }
                .padding(.leading, 11).padding(.trailing, 5)
                .frame(height: 30)
                .background(Capsule().fill(collecting ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.cardGradient)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                .shadow(color: Theme.accent.opacity(collecting ? 0.45 : 0), radius: 10)
            }
            .buttonStyle(PressableStyle())
            .help("Copy several things, then paste them in order with ⌘V. Starts by itself when you copy a few things in a row.")
            .animation(Theme.Motion.select, value: collecting)
        }
    }
}

struct FooterHints: View {
    let hints: [(String, String)]
    var lit: String? = nil

    var body: some View {
        HStack(spacing: 16) {
            ForEach(hints, id: \.0) { h in hint(h.0, h.1) }
            Spacer()
            hint("esc", "Close")
        }
    }

    private func hint(_ k: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Keycap(label: k, size: 18, lit: lit == k)
            Text(label).font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(lit == k ? Theme.label1 : Theme.label3)
                .contentTransition(.interpolate)
        }
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
        .animation(.easeOut(duration: 0.15), value: lit == k)
    }
}

/// The little "Copied" tag that pops onto a result after ⌘C.
struct CopiedTag: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark").font(.system(size: 9.5, weight: .heavy))
            Text("Copied").font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).frame(height: 22)
        .background(Capsule().fill(Theme.success))
        .shadow(color: Theme.success.opacity(0.55), radius: 10)
    }
}

struct EmptyState: View {
    let query: String
    let tab: PanelTab
    @State private var float = false

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.14)).frame(width: 64, height: 64)
                Circle().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1).frame(width: 64, height: 64)
                Image(systemName: query.isEmpty ? symbol : "magnifyingglass")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.accentTop)
                    .contentTransition(.symbolEffect(.replace))
            }
            .offset(y: float ? -4 : 2)
            .shadow(color: Theme.accent.opacity(float ? 0.45 : 0.15), radius: float ? 18 : 8)
            .padding(.bottom, 4)
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { float = true }
            }
            Text(query.isEmpty ? emptyTitle : "Nothing matches \u{201C}\(query)\u{201D}")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.label1)
            Text(query.isEmpty ? emptyDetail : "Try fewer letters, or another tab.")
                .font(.system(size: 12.5)).foregroundStyle(Theme.label2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
    }

    private var symbol: String {
        switch tab {
        case .files: return "tray.and.arrow.down"
        case .clipboard: return "doc.on.clipboard"
        case .windows: return "square.grid.2x2"
        case .all: return "sparkles"
        }
    }

    private var emptyTitle: String {
        switch tab {
        case .files: return "Drop files on the notch to hold them"
        case .clipboard: return "Copy anything. Hold keeps it."
        case .windows: return "No windows open"
        case .all: return "Hold is ready"
        }
    }

    private var emptyDetail: String {
        switch tab {
        case .files: return "Then drag them out into any app."
        case .clipboard: return "Copy a few things in a row and Hold lines them up for ⌘V."
        case .windows: return "Open an app and it shows up here."
        case .all: return "Copy something, drop a file on the notch, or press ⌘G to grab text."
        }
    }
}

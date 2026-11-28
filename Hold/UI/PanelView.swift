import SwiftUI

/// The full panel: search field, tabs, results, footer hints.
struct PanelView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $c.query, focusToken: c.focusToken, trigger: settings.trigger)
                .padding(.top, c.geometry.notchSize.height + 10)
                .modifier(StaggerIn(index: 0, on: c.contentVisible))

            TabBar(tab: $c.tab, collecting: collect.isActive) { collect.toggle() }
                .padding(.top, 12)
                .modifier(StaggerIn(index: 1, on: c.contentVisible))

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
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

            Rectangle().fill(Theme.separator).frame(height: 1)
            FooterHints()
                .frame(height: 40)
        }
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private func sectionView(_ s: ResultSection) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(s.title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(Theme.label3)
                .padding(.leading, 4)
            switch s.style {
            case .cards:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 172, maximum: 200), spacing: 12)], alignment: .leading, spacing: 14) {
                    ForEach(s.results) { r in cell(r) }
                }
            case .rows:
                VStack(spacing: 2) { ForEach(s.results) { r in cell(r) } }
            case .tiles:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 124), spacing: 10)], alignment: .leading, spacing: 10) {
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
                WindowCard(window: w, thumbnail: windows.thumbnails[w.id], icon: windows.appIcon(for: w), selected: selected)
            case .clip(let item):
                ClipRow(item: item, image: item.kind == .image ? clipboard.image(for: item) : nil, selected: selected)
                    .onDrag { dragProvider(for: item) }
            case .file(let f):
                FileTile(file: f, icon: shelf.icon(for: f), missing: shelf.isMissing(f), selected: selected)
                    .onDrag { shelf.url(for: f).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
            }
        }
        .id(r.id)
        .contentShape(Rectangle())
        .onHover { inside in if inside { c.select(r.id) } }
        .onTapGesture { c.activate(r.id) }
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
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.label2)
            TextField("", text: $text, prompt: Text("Search windows, clipboard and files").foregroundColor(Theme.label3))
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.label1)
                .focused($focused)
            HStack(spacing: 4) {
                ForEach(trigger.symbols, id: \.self) { Keycap(label: $0, size: 24) }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.fieldFill))
        .onChange(of: focusToken) { _, _ in focused = true }
        .onAppear { focused = true }
    }
}

struct TabBar: View {
    @Binding var tab: PanelTab
    let collecting: Bool
    let onCollect: () -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PanelTab.allCases) { t in
                Text(t.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tab == t ? Theme.label1 : Theme.label2)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background {
                        if tab == t {
                            Capsule().fill(Theme.tabFill)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                                .matchedGeometryEffect(id: "tab", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { tab = t } }
            }
            Spacer()
            Button(action: onCollect) {
                HStack(spacing: 7) {
                    Circle().fill(collecting ? Color.white : Theme.accent).frame(width: 7, height: 7)
                    Text(collecting ? "Collecting" : "Collect")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(collecting ? Color.white : Theme.label1)
                    Keycap(label: "⌘K", size: 18)
                }
                .padding(.leading, 11).padding(.trailing, 5)
                .frame(height: 28)
                .background(Capsule().fill(collecting ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.cardFill)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}

struct FooterHints: View {
    var body: some View {
        HStack(spacing: 16) {
            hint("↑↓", "Navigate")
            hint("↩", "Open")
            hint("⌘C", "Copy")
            hint("⌘P", "Pin")
            hint("⌘⌫", "Remove")
            Spacer()
            hint("esc", "Close")
        }
    }

    private func hint(_ k: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Keycap(label: k, size: 18)
            Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.label3)
        }
    }
}

struct EmptyState: View {
    let query: String
    let tab: PanelTab

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: query.isEmpty ? "sparkles" : "magnifyingglass")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(Theme.accent)
            Text(query.isEmpty ? emptyTitle : "Nothing matches \u{201C}\(query)\u{201D}")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.label1)
            Text(query.isEmpty ? emptyDetail : "Try fewer letters, or another tab.")
                .font(.system(size: 12.5)).foregroundStyle(Theme.label2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private var emptyTitle: String {
        switch tab {
        case .files: return "Drop files on the notch to hold them"
        case .clipboard: return "Copy anything. Hold keeps it."
        default: return "Hold is ready"
        }
    }

    private var emptyDetail: String {
        switch tab {
        case .files: return "Then drag them out into any app."
        case .clipboard: return "Text, links, images and files show up here."
        default: return "Copy something, or drop a file on the notch."
        }
    }
}

import AppKit
import SwiftUI

/// The full panel: search field, tabs, results (or a rich preview), and interactive hints.
struct PanelView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var settings: AppSettings
    /// The selection highlight glides between rows instead of blinking.
    @Namespace private var selectionNS

    var body: some View {
        VStack(spacing: 0) {
            SearchField(
                text: $c.query,
                focusToken: c.focusToken,
                trigger: settings.trigger,
                placeholder: c.tab == .fit ? "Search 27 apps or type a custom MB (e.g. 15)" : "Search windows, clipboard, sessions and files",
                matchCount: (c.query.isEmpty || c.tab == .fit) ? nil : c.flat.count
            )
            .padding(.top, c.geometry.notchSize.height + 12)
            .modifier(StaggerIn(index: 0, on: c.contentVisible))

            TabBar(
                tab: $c.tab,
                counts: counts,
                fitEnabled: settings.fitEnabled,
                collecting: collect.isActive,
                collectCount: collect.tray.count,
                onCollect: { collect.toggle() },
                onGrab: { c.app.grab.start() },
                lit: c.litKey
            )
            .padding(.top, 12)
            .modifier(StaggerIn(index: 1, on: c.contentVisible))

            ZStack {
                Group {
                    if c.tab == .fit {
                        FitScreenView(query: c.query, onClearQuery: { c.query = "" })
                    } else {
                        results
                    }
                }
                .id(c.tab)
                .transition(.asymmetric(
                    insertion: .offset(x: c.tabForward ? 32 : -32).combined(with: .opacity),
                    removal: .offset(x: c.tabForward ? -20 : 20).combined(with: .opacity)
                ))
                .opacity(c.previewing ? 0.22 : 1)
                .blur(radius: c.previewing ? 7 : 0)
                .scaleEffect(c.previewing ? 0.985 : 1)
                .allowsHitTesting(!c.previewing)

                if c.previewing, let r = c.selectedResult {
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture { c.togglePreview() }

                    PreviewPane(
                        result: r,
                        smartActions: c.actions(for: r),
                        onClose: { c.togglePreview() },
                        onPerform: { action in
                            if action == .activate || action == .copy || action == .reveal || action == .rename || action == .fit {
                                c.previewing = false
                            }
                            c.perform(action, r.id)
                            if action == .remove || action == .close || action == .quit {
                                c.previewing = false
                            }
                        },
                        onSmartAction: { action in
                            c.previewing = false
                            c.run(action)
                        }
                    )
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.93).combined(with: .opacity).combined(with: .offset(y: 12)),
                        removal: .scale(scale: 0.96).combined(with: .opacity)
                    ))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.8), value: c.previewing)

            Rectangle()
                .fill(LinearGradient(colors: [.clear, Theme.separator, Theme.separator, .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: 1)

            FooterHints(
                hints: c.footerHints,
                lit: c.litKey,
                onHint: { c.triggerHint($0) },
                onSettings: { c.openSettings() }
            )
            .frame(height: 44)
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
                        EmptyState(
                            query: c.query,
                            tab: c.tab,
                            onGrab: { c.app.grab.start() },
                            onCollect: { collect.toggle() }
                        )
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
                    .tracking(0.9)
                    .foregroundStyle(Theme.label3)
                Text("\(s.results.count)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label2)
                    .padding(.horizontal, 6.5).padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6))
                if s.id == "windows" {
                    Spacer()
                    SectionPillButton(
                        symbol: "square.stack.3d.down.right",
                        title: "Save",
                        keycap: "⌘S",
                        lit: c.litKey == "⌘S",
                        prominent: false,
                        help: "Save every open window and browser tab as a session (⌘S)"
                    ) {
                        c.saveSession(clear: false)
                    }
                    SectionPillButton(
                        symbol: "arrow.up.to.line.compact",
                        title: "Save & Clear",
                        keycap: "⌘⇧S",
                        lit: c.litKey == "⌘S",
                        prominent: true,
                        help: "Save this session and pull all windows into the notch (⌘⇧S)"
                    ) {
                        c.saveSession(clear: true)
                    }
                }
            }
            .padding(.leading, 4)
            switch s.style {
            case .cards:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 182, maximum: 210), spacing: 14)], alignment: .leading, spacing: 16) {
                    ForEach(s.results) { r in cell(r) }
                }
            case .rows:
                VStack(spacing: 4) { ForEach(s.results) { r in cell(r) } }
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
                WindowCard(
                    window: w,
                    thumbnail: windows.thumbnails[w.id],
                    icon: windows.appIcon(for: w),
                    selected: selected,
                    query: c.query,
                    onClose: { c.perform(.close, r.id) },
                    onQuit: { c.perform(.quit, r.id) }
                )
                .equatable()
            case .clip(let item):
                ClipRow(
                    item: item,
                    image: item.kind == .image ? clipboard.image(for: item) : nil,
                    selected: selected,
                    query: c.query,
                    actions: selected ? c.actions(for: r) : [],
                    onAction: { c.run($0) },
                    onCopy: { c.perform(.copy, r.id) },
                    onPin: { c.perform(.pin, r.id) },
                    onPreview: { c.togglePreview(r.id) },
                    onDelete: { c.perform(.remove, r.id) }
                )
                .equatable()
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Theme.selectionGradient)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Theme.selection.opacity(0.95), Theme.accent.opacity(0.55)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.4
                                    )
                            )
                            .shadow(color: Theme.selection.opacity(0.28), radius: 12, y: 2)
                            .matchedGeometryEffect(id: "clipSelection", in: selectionNS)
                    }
                }
                .onDrag { dragProvider(for: item) }
            case .session(let s):
                SessionRow(
                    session: s,
                    selected: selected,
                    query: c.query,
                    onRestore: { c.perform(.activate, r.id) },
                    onPreview: { c.togglePreview(r.id) },
                    onRename: { c.perform(.rename, r.id) },
                    onDelete: { c.perform(.remove, r.id) }
                )
                .equatable()
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Theme.selectionGradient)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Theme.selection.opacity(0.95), Theme.accent.opacity(0.55)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.4
                                    )
                            )
                            .shadow(color: Theme.selection.opacity(0.28), radius: 12, y: 2)
                            .matchedGeometryEffect(id: "clipSelection", in: selectionNS)
                    }
                }
            case .file(let f):
                FileTile(
                    file: f,
                    icon: shelf.icon(for: f),
                    missing: shelf.isMissing(f),
                    selected: selected,
                    query: c.query,
                    fitEnabled: settings.fitEnabled,
                    onFit: { c.perform(.fit, r.id) },
                    onReveal: { c.perform(.reveal, r.id) },
                    onRemove: { c.perform(.remove, r.id) }
                )
                .equatable()
                .onDrag { shelf.url(for: f).flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
            }
        }
        // Pressed: a quick dip and glow before the action runs.
        .scaleEffect(c.firingID == r.id ? 0.965 : 1)
        .brightness(c.firingID == r.id ? 0.08 : 0)
        .animation(.spring(response: 0.14, dampingFraction: 0.6), value: c.firingID == r.id)
        .overlay(alignment: .topTrailing) {
            if c.copiedID == r.id {
                CopiedTag()
                    .offset(x: -10, y: 8)
                    .transition(.scale(scale: 0.4, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.97)),
            removal: .opacity.combined(with: .offset(x: -28)).combined(with: .scale(scale: 0.96))
        ))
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
            Button("Preview") { c.togglePreview(r.id) }
            Button("Copy Title") { c.perform(.copy, r.id) }
            Divider()
            Button("Close Window") { c.perform(.close, r.id) }
            Button("Quit \(w.appName)") { c.perform(.quit, r.id) }
        case .clip(let item):
            Button("Paste") { c.perform(.activate, r.id) }
            Button("Copy") { c.perform(.copy, r.id) }
            Button("Preview") { c.togglePreview(r.id) }
            Button(item.pinned ? "Unpin" : "Pin") { c.perform(.pin, r.id) }
            if item.kind == .file || item.kind == .image {
                if settings.fitEnabled { Button("Fit to App Limit…") { c.perform(.fit, r.id) } }
                Button("Show in Finder") { c.perform(.reveal, r.id) }
            }
            Divider()
            Button("Delete", role: .destructive) { c.perform(.remove, r.id) }
        case .session:
            Button("Restore") { c.perform(.activate, r.id) }
            Button("Preview") { c.togglePreview(r.id) }
            Button("Rename…") { c.perform(.rename, r.id) }
            Button("Copy All Links") { c.perform(.copy, r.id) }
            Divider()
            Button("Delete Session", role: .destructive) { c.perform(.remove, r.id) }
        case .file:
            Button("Open") { c.perform(.activate, r.id) }
            if settings.fitEnabled { Button("Fit to App Limit…") { c.perform(.fit, r.id) } }
            Button("Preview") { c.togglePreview(r.id) }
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

/// Crisp capsule action pill used in section headers (Save / Save & Clear).
private struct SectionPillButton: View {
    let symbol: String
    let title: String
    let keycap: String
    var lit: Bool = false
    var prominent: Bool = false
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(prominent ? .white : Theme.accentTop)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(prominent ? .white : Theme.label1)
                Keycap(label: keycap, size: 16, lit: lit)
            }
            .padding(.leading, 10).padding(.trailing, 4)
            .frame(height: 26)
            .background(
                Capsule().fill(
                    prominent
                        ? AnyShapeStyle(Theme.accentGradient)
                        : AnyShapeStyle(hover ? Theme.cardHoverGradient : Theme.cardGradient)
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    Color.white.opacity(prominent ? (hover ? 0.35 : 0.22) : (hover ? 0.2 : 0.09)),
                    lineWidth: 0.75
                )
            )
            .shadow(color: Theme.accent.opacity(prominent ? (hover ? 0.55 : 0.3) : 0), radius: hover ? 10 : 6)
            .brightness(hover ? 0.05 : 0)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help(help)
    }
}

struct SearchField: View {
    @Binding var text: String
    let focusToken: Int
    let trigger: TriggerKeys
    var placeholder: String = "Search windows, clipboard, sessions and files"
    var matchCount: Int? = nil
    @FocusState private var focused: Bool
    @State private var hoverClear = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(text.isEmpty ? Theme.label2 : Theme.accentTop)
                .symbolEffect(.bounce, value: text.isEmpty)

            TextField("", text: $text, prompt: Text(placeholder).foregroundColor(Theme.label3))
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.label1)
                .focused($focused)

            if let count = matchCount {
                Text(count == 1 ? "1 match" : "\(count) matches")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(count == 0 ? Theme.label3 : Theme.accentTop)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Capsule().fill(count == 0 ? Color.white.opacity(0.06) : Theme.accent.opacity(0.18)))
                    .overlay(Capsule().strokeBorder(count == 0 ? Color.white.opacity(0.08) : Theme.accent.opacity(0.35), lineWidth: 0.7))
                    .contentTransition(.numericText())
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(hoverClear ? Theme.label1 : Theme.label3)
                }
                .buttonStyle(PressableStyle())
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverClear = h } }
                .transition(.scale.combined(with: .opacity))
                .help("Clear search")
            }

            HStack(spacing: 4) {
                ForEach(trigger.symbols, id: \.self) { Keycap(label: $0, size: 24) }
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.055)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    text.isEmpty
                        ? AnyShapeStyle(Theme.specularBorder)
                        : AnyShapeStyle(LinearGradient(colors: [Theme.accentTop.opacity(0.85), Theme.accent.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)),
                    lineWidth: text.isEmpty ? 1 : 1.5
                )
        )
        .shadow(color: Theme.accent.opacity(text.isEmpty ? 0 : 0.28), radius: 16, y: 2)
        .animation(Theme.Motion.select, value: text.isEmpty)
        .onChange(of: focusToken) { _, _ in focused = true }
        .onAppear { focused = true }
    }
}

struct TabBar: View {
    @Binding var tab: PanelTab
    let counts: [PanelTab: Int]
    var fitEnabled: Bool = true
    let collecting: Bool
    var collectCount = 0
    let onCollect: () -> Void
    var onGrab: () -> Void = {}
    var lit: String? = nil
    @Namespace private var ns
    @State private var hoveredTab: PanelTab?
    @State private var hoverGrab = false
    @State private var hoverCollect = false
    @State private var collectPulse = false

    private var visibleTabs: [PanelTab] {
        fitEnabled ? PanelTab.allCases : PanelTab.allCases.filter { $0 != .fit }
    }

    private func symbol(_ t: PanelTab) -> String {
        switch t {
        case .all: return "sparkles"
        case .windows: return "square.grid.2x2"
        case .clipboard: return "doc.on.clipboard"
        case .files: return "folder"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(visibleTabs.enumerated()), id: \.element) { i, t in
                let isSelected = tab == t
                let isHovering = hoveredTab == t && !isSelected
                HStack(spacing: 7) {
                    Image(systemName: symbol(t))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accentTop : (isHovering ? Theme.label1 : Theme.label2))
                    Text(t.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                    if let n = counts[t], n > 0 {
                        Text("\(n)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? Theme.label1 : Theme.label3)
                            .padding(.horizontal, 5.5).padding(.vertical, 1)
                            .background(Capsule().fill(isSelected ? Theme.accent.opacity(0.28) : Color.white.opacity(0.06)))
                            .contentTransition(.numericText(value: Double(n)))
                            .animation(Theme.Motion.pop, value: n)
                    }
                }
                .foregroundStyle(isSelected ? Theme.label1 : (isHovering ? Theme.label1 : Theme.label2))
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(LinearGradient(colors: [Color.white.opacity(0.15), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                            .overlay(Capsule().strokeBorder(Theme.specularBorder, lineWidth: 1))
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                            .matchedGeometryEffect(id: "tab", in: ns)
                    } else if isHovering {
                        Capsule()
                            .fill(Color.white.opacity(0.07))
                    }
                }
                .contentShape(Capsule())
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoveredTab = h ? t : (hoveredTab == t ? nil : hoveredTab) } }
                .onTapGesture {
                    Feel.soft()
                    withAnimation(Theme.Motion.select) { tab = t }
                }
                .help("\(t.rawValue) (⌘\(i + 1))")
            }

            Spacer()

            Button(action: onGrab) {
                HStack(spacing: 7) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.accentTop)
                    Text("Grab")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Keycap(label: "⌘G", size: 18, lit: lit == "⌘G")
                }
                .padding(.leading, 12).padding(.trailing, 5)
                .frame(height: 32)
                .background(Capsule().fill(hoverGrab ? Theme.cardHoverGradient : Theme.cardGradient))
                .overlay(Capsule().strokeBorder(Color.white.opacity(hoverGrab ? 0.22 : 0.1), lineWidth: 1))
                .shadow(color: Theme.accent.opacity(hoverGrab ? 0.22 : 0), radius: 8)
            }
            .buttonStyle(PressableStyle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverGrab = h } }
            .help("Drag over any pixels on screen to OCR text or read QR codes (⌘G)")

            Button(action: onCollect) {
                HStack(spacing: 7) {
                    ZStack {
                        if collecting && !Theme.Motion.reduce {
                            Circle()
                                .stroke(Color.white.opacity(collectPulse ? 0 : 0.8), lineWidth: 1.5)
                                .frame(width: 11, height: 11)
                                .scaleEffect(collectPulse ? 1.8 : 0.7)
                        }
                        Circle()
                            .fill(collecting ? Color.white : Theme.accentTop)
                            .frame(width: 7, height: 7)
                            .shadow(color: Theme.accent, radius: collecting ? 2 : 5)
                    }
                    Text(collecting ? (collectCount > 0 ? "Collecting · \(collectCount)" : "Collecting") : "Collect")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(collecting ? Color.white : Theme.label1)
                        .contentTransition(.numericText())
                    Keycap(label: "⌘K", size: 18, lit: lit == "⌘K")
                }
                .padding(.leading, 12).padding(.trailing, 5)
                .frame(height: 32)
                .background(
                    Capsule().fill(
                        collecting
                            ? AnyShapeStyle(Theme.accentGradient)
                            : AnyShapeStyle(hoverCollect ? Theme.cardHoverGradient : Theme.cardGradient)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        Color.white.opacity(collecting ? 0.3 : (hoverCollect ? 0.22 : 0.1)),
                        lineWidth: 1
                    )
                )
                .shadow(color: Theme.accent.opacity(collecting ? 0.5 : (hoverCollect ? 0.2 : 0)), radius: 11)
            }
            .buttonStyle(PressableStyle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverCollect = h } }
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { collectPulse = true }
            }
            .help("Copy several things, then paste them in order with ⌘V (⌘K)")
            .animation(Theme.Motion.select, value: collecting)
        }
    }
}

struct FooterHints: View {
    let hints: [(String, String)]
    var lit: String? = nil
    var onHint: (String) -> Void = { _ in }
    var onSettings: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            ForEach(hints, id: \.0) { h in
                FooterHintButton(key: h.0, label: h.1, lit: lit == h.0) {
                    onHint(h.0)
                }
            }
            Spacer()
            FooterHintButton(key: "esc", label: "Close", lit: lit == "esc") {
                onHint("esc")
            }
            IconActionButton(
                symbol: "gearshape.fill",
                help: "Settings (⌘,)",
                tint: Theme.label2,
                hoverFill: Color.white.opacity(0.14),
                size: 26,
                action: onSettings
            )
        }
    }
}

private struct FooterHintButton: View {
    let key: String
    let label: String
    let lit: Bool
    let action: () -> Void
    @State private var hover = false

    private var clickable: Bool { key != "←↑↓→" }

    var body: some View {
        Group {
            if clickable {
                Button(action: action) { pill }
                    .buttonStyle(PressableStyle())
            } else {
                pill
            }
        }
        .onHover { h in if clickable { withAnimation(.easeOut(duration: 0.12)) { hover = h } } }
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
        .animation(.easeOut(duration: 0.15), value: lit)
    }

    private var pill: some View {
        HStack(spacing: 5) {
            Keycap(label: key, size: 18, lit: lit || hover)
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle((lit || hover) ? Theme.label1 : Theme.label3)
                .contentTransition(.interpolate)
        }
        .padding(.horizontal, clickable ? 5 : 0)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hover ? Color.white.opacity(0.08) : .clear)
        )
    }
}

/// The gleaming "Copied" badge that pops onto a result after ⌘C or clicking Copy.
struct CopiedTag: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark").font(.system(size: 9.5, weight: .black))
            Text("Copied").font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10).frame(height: 23)
        .background(Capsule().fill(Theme.successGradient))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.75))
        .shadow(color: Theme.success.opacity(0.6), radius: 12, y: 2)
    }
}

struct EmptyState: View {
    let query: String
    let tab: PanelTab
    var onGrab: () -> Void = {}
    var onCollect: () -> Void = {}
    @State private var float = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(float ? 0.24 : 0.12))
                    .frame(width: 82, height: 82)
                    .blur(radius: 16)
                Circle()
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.22), Theme.accent.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 66, height: 66)
                Circle()
                    .strokeBorder(Theme.accentTop.opacity(0.42), lineWidth: 1)
                    .frame(width: 66, height: 66)
                Image(systemName: query.isEmpty ? symbol : "magnifyingglass")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.brandGradient)
                    .contentTransition(.symbolEffect(.replace))
            }
            .offset(y: float ? -4 : 2)
            .padding(.bottom, 2)
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { float = true }
            }

            Text(query.isEmpty ? emptyTitle : "Nothing matches \u{201C}\(query)\u{201D}")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(Theme.label1)

            Text(query.isEmpty ? emptyDetail : "Try fewer letters, or switch tabs.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.label2)

            if query.isEmpty && (tab == .all || tab == .clipboard) {
                HStack(spacing: 10) {
                    SectionPillButton(symbol: "text.viewfinder", title: "Grab text", keycap: "⌘G", prominent: true, action: onGrab)
                    SectionPillButton(symbol: "rectangle.stack", title: "Start Collect", keycap: "⌘K", prominent: false, action: onCollect)
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    private var symbol: String {
        switch tab {
        case .files: return "tray.and.arrow.down"
        case .clipboard: return "doc.on.clipboard"
        case .windows: return "square.grid.2x2"
        case .all: return "sparkles"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        }
    }

    private var emptyTitle: String {
        switch tab {
        case .files: return "Drop files on the notch to hold them"
        case .clipboard: return "Copy anything. Hold keeps it."
        case .windows: return "No windows open"
        case .all: return "Hold is ready"
        case .fit: return "Drop any file to Fit"
        }
    }

    private var emptyDetail: String {
        switch tab {
        case .files: return "Drag them right back out into any app whenever you need them."
        case .clipboard: return "Copy a few things in a row and Hold lines them up for ⌘V."
        case .windows: return "Open an app and its live card appears right here."
        case .all: return "Copy something, drop a file on the notch, or press ⌘G to grab text."
        case .fit: return "Pick an app limit and Hold shrinks it on-device."
        }
    }
}

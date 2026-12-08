import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The full notch panel: clean global search across all 4 tabs, 4 focused tabs
/// (Windows, Clipboard, Files, Fit) unified by Fit's calm two-column obsidian card aesthetic,
/// and a sleek bottom utility bar with clickable tools + quiet shortcuts.
struct PanelView: View {
    @ObservedObject var c: NotchController
    @EnvironmentObject var windows: WindowService
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var fit: FitController
    @EnvironmentObject var ask: AskController
    @EnvironmentObject var settings: AppSettings
    @Namespace private var selectionNS

    private var isSearching: Bool {
        !c.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matchingFitPresets: [FitPreset] {
        guard isSearching, settings.fitEnabled else { return [] }
        let q = c.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var matches = FitPreset.all.filter { p in
            p.name.lowercased().contains(q)
                || p.subtitle.lowercased().contains(q)
                || p.shortLimit.lowercased().contains(q)
        }
        let cleanedNum = q.replacingOccurrences(of: "mb", with: "").replacingOccurrences(of: "m", with: "").trimmingCharacters(in: .whitespaces)
        if let mb = Double(cleanedNum), mb >= 0.5, mb <= 4096 {
            matches.insert(FitPreset.custom(mb: mb), at: 0)
        }
        return Array(matches.prefix(6))
    }

    var body: some View {
        VStack(spacing: 0) {
            SearchField(
                text: $c.query,
                focusToken: c.focusToken,
                autoFocus: c.tab != .ask,
                placeholder: searchPlaceholder,
                matchCount: isSearching ? (c.flat.count + matchingFitPresets.count) : nil
            )
            .padding(.top, c.geometry.notchSize.height + 12)
            .modifier(StaggerIn(index: 0, on: c.contentVisible))

            TabBar(
                tab: $c.tab,
                clipFilter: $c.clipFilter,
                counts: counts,
                fitEnabled: settings.fitEnabled,
                askEnabled: settings.askEnabled,
                isSearching: isSearching,
                onSelectTab: { newTab in
                    if isSearching { c.query = "" }
                    withAnimation(Theme.Motion.select) { c.tab = newTab }
                }
            )
            .padding(.top, 12)
            .modifier(StaggerIn(index: 1, on: c.contentVisible))

            ZStack {
                Group {
                    if isSearching {
                        results
                    } else {
                        switch c.tab {
                        case .windows: results
                        case .clipboard: clipboardSplitStage
                        case .files: filesSplitStage
                        case .fit: FitScreenView(query: "", onClearQuery: { c.query = "" })
                        case .ask: AskView(onOpenSettings: { c.openSettings() })
                        }
                    }
                }
                .id(isSearching ? "search" : c.tab.rawValue)
                .transition(.asymmetric(
                    insertion: .offset(x: c.tabForward ? 26 : -26).combined(with: .opacity),
                    removal: .offset(x: c.tabForward ? -16 : 16).combined(with: .opacity)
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
                        fitEnabled: settings.fitEnabled,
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

            BottomUtilityBar(
                hints: c.footerHints,
                lit: c.litKey,
                collecting: collect.isActive,
                collectCount: collect.tray.count,
                onGrab: { c.app.grab.start() },
                onCollect: { collect.toggle() },
                onHint: { c.triggerHint($0) },
                onSettings: { c.openSettings() }
            )
            .frame(height: 46)
            .animation(Theme.Motion.select, value: c.selectedID)
        }
        .padding(.horizontal, 24)
    }

    private var searchPlaceholder: String {
        switch c.tab {
        case .fit: return "Search everything, or type an app / custom MB to Fit…"
        case .ask: return "Search windows, clipboard, files, or Fit apps…"
        default: return "Search windows, clipboard, files, Fit apps, or ask a question…"
        }
    }

    private var counts: [PanelTab: Int] {
        [.windows: windows.windows.count, .clipboard: clipboard.items.count, .files: shelf.files.count]
    }

    // MARK: - Fit-Inspired Two-Column Clipboard Stage

    private var clipboardSplitStage: some View {
        let clipResults = c.sections.first(where: { $0.id == "clipboard" })?.results ?? []
        let focusedClip: (HoldResult, ClipItem)? = {
            if case .clip(let item)? = c.selectedResult, let r = c.selectedResult {
                return (r, item)
            }
            if let first = clipResults.first, case .clip(let item) = first {
                return (first, item)
            }
            return nil
        }()

        return Group {
            if clipResults.isEmpty {
                EmptyState(
                    query: "",
                    tab: .clipboard,
                    clipFilter: c.clipFilter,
                    triggerLabel: settings.trigger.label,
                    onResetFilter: { c.clipFilter = .all },
                    onGrab: { c.app.grab.start() },
                    onAddFiles: { c.pickFilesForShelf() }
                )
            } else {
                HStack(spacing: 14) {
                    if let (result, item) = focusedClip {
                        ClipHeroCard(
                            item: item,
                            image: item.kind == .image ? clipboard.image(for: item) : nil,
                            smartActions: c.actions(for: result),
                            copied: c.copiedID == result.id,
                            fitEnabled: settings.fitEnabled,
                            onPaste: { c.perform(.activate, result.id) },
                            onCopy: { c.perform(.copy, result.id) },
                            onPin: { c.perform(.pin, result.id) },
                            onFit: (item.kind == .file || item.kind == .image) ? { c.perform(.fit, result.id) } : nil,
                            onReveal: (item.kind == .file || item.kind == .image) ? { c.perform(.reveal, result.id) } : nil,
                            onDelete: { c.perform(.remove, result.id) },
                            onSmartAction: { c.run($0) }
                        )
                        .frame(width: 288)
                    }

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 8) {
                                ForEach(clipResults) { r in
                                    cleanClipCell(r)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .onChange(of: c.selection) { _, _ in
                            guard let id = c.selectedID else { return }
                            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.vertical, 14)
            }
        }
    }

    @ViewBuilder
    private func cleanClipCell(_ r: HoldResult) -> some View {
        let selected = c.selectedID == r.id
        if case .clip(let item) = r {
            ClipRow(
                item: item,
                image: item.kind == .image ? clipboard.image(for: item) : nil,
                selected: selected,
                query: c.query
            )
            .equatable()
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Theme.selectionGradient)
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Theme.selection, lineWidth: 1.8)
                        )
                        .shadow(color: Theme.selection.opacity(0.32), radius: 12, y: 2)
                        .matchedGeometryEffect(id: "clipSelection", in: selectionNS)
                } else {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white.opacity(0.042))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.085), lineWidth: 1)
                        )
                }
            }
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
            .onDrag { dragProvider(for: item) }
            .id(r.id)
            .contentShape(Rectangle())
            .onHover { inside in if inside { c.hoverSelect(r.id) } }
            .onTapGesture { c.activate(r.id) }
            .contextMenu { menu(for: r) }
        }
    }

    // MARK: - Fit-Inspired Two-Column Files Stage

    private var filesSplitStage: some View {
        let fileResults = c.sections.first(where: { $0.id == "files" })?.results ?? []
        let focusedFile: (HoldResult, ShelfFile)? = {
            if case .file(let f)? = c.selectedResult, let r = c.selectedResult {
                return (r, f)
            }
            if let first = fileResults.first, case .file(let f) = first {
                return (first, f)
            }
            return nil
        }()

        return HStack(spacing: 14) {
            FileHeroCard(
                file: focusedFile?.1,
                icon: focusedFile.map { shelf.icon(for: $0.1) },
                url: focusedFile.flatMap { shelf.url(for: $0.1) },
                missing: focusedFile.map { shelf.isMissing($0.1) } ?? false,
                fitEnabled: settings.fitEnabled,
                onFit: focusedFile.map { pair in { c.perform(.fit, pair.0.id) } },
                onOpen: focusedFile.map { pair in { c.perform(.activate, pair.0.id) } },
                onReveal: focusedFile.map { pair in { c.perform(.reveal, pair.0.id) } },
                onCopy: focusedFile.map { pair in { c.perform(.copy, pair.0.id) } },
                onRemove: focusedFile.map { pair in { c.perform(.remove, pair.0.id) } },
                onAddFiles: { c.pickFilesForShelf() },
                onDropURLs: { urls in
                    c.app.shelf.add(urls)
                    Feel.engage()
                }
            )
            .frame(width: 288)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(fileResults) { r in
                            cell(r)
                        }
                        AddFileTile(onPick: { c.pickFilesForShelf() }) { urls in
                            c.app.shelf.add(urls)
                            Feel.engage()
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: c.selection) { _, _ in
                    guard let id = c.selectedID else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 14)
    }

    // MARK: - Windows & Global Search Results

    private var results: some View {
        let showAskQuickCard = isSearching && settings.askEnabled && (AskPrompts.looksLikeQuestion(c.query) || (c.sections.isEmpty && matchingFitPresets.isEmpty))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if showAskQuickCard {
                        AskSearchCard(prompt: c.query.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            let q = c.query.trimmingCharacters(in: .whitespacesAndNewlines)
                            c.query = ""
                            ask.startFromScreen(initialPrompt: q)
                        }
                        .modifier(StaggerIn(index: 2, on: c.contentVisible))
                    }

                    if c.sections.isEmpty && matchingFitPresets.isEmpty && !showAskQuickCard {
                        EmptyState(
                            query: c.query,
                            tab: c.tab,
                            clipFilter: c.clipFilter,
                            triggerLabel: settings.trigger.label,
                            onResetFilter: { c.clipFilter = .all },
                            onGrab: { c.app.grab.start() },
                            onAddFiles: { c.pickFilesForShelf() }
                        )
                        .modifier(StaggerIn(index: 2, on: c.contentVisible))
                    }

                    ForEach(Array(c.sections.enumerated()), id: \.element.id) { i, section in
                        sectionView(section)
                            .modifier(StaggerIn(index: i + 2, on: c.contentVisible))
                    }

                    if !matchingFitPresets.isEmpty {
                        fitSearchSection(matchingFitPresets)
                            .modifier(StaggerIn(index: c.sections.count + 2, on: c.contentVisible))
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

    private func fitSearchSection(_ presets: [FitPreset]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("FIT FOR APP")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.label3)
                Text("\(presets.count)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label2)
                    .padding(.horizontal, 6.5).padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .padding(.leading, 4)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(presets) { preset in
                    FitQuickResultTile(preset: preset) {
                        c.query = ""
                        if fit.sourceURL != nil {
                            fit.selectPreset(preset)
                            c.openFit()
                        } else {
                            fit.pickFile(preferredPreset: preset)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ s: ResultSection) -> some View {
        VStack(alignment: .leading, spacing: 11) {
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
                        symbol: "arrow.up.to.line.compact",
                        title: "Save & Clear",
                        keycap: "⌘⇧S",
                        lit: c.litKey == "⌘S",
                        prominent: true,
                        help: "Save all open windows & browser tabs and pull them into the notch (⌘⇧S). Right-click or press ⌘S to save without clearing."
                    ) {
                        c.saveSession(clear: true)
                    }
                    .contextMenu {
                        Button("Save & Clear Desktop (⌘⇧S)") { c.saveSession(clear: true) }
                        Button("Save Session Only (⌘S)") { c.saveSession(clear: false) }
                    }
                }
            }
            .padding(.leading, 4)

            switch s.style {
            case .cards:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 196, maximum: 230), spacing: 14)], alignment: .leading, spacing: 16) {
                    ForEach(s.results) { r in cell(r) }
                }
            case .sessionCards, .tiles:
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(s.results) { r in cell(r) }
                }
            case .rows:
                VStack(spacing: 8) {
                    ForEach(s.results) { r in cleanClipCell(r) }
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
                WindowCard(
                    window: w,
                    thumbnail: windows.thumbnails[w.id],
                    icon: windows.appIcon(for: w),
                    selected: selected,
                    query: c.query,
                    onClose: { c.perform(.close, r.id) }
                )
                .equatable()

            case .clip:
                cleanClipCell(r)

            case .session(let s):
                SessionRow(
                    session: s,
                    selected: selected,
                    query: c.query,
                    onRestore: { c.perform(.activate, r.id) },
                    onPreview: { c.togglePreview(r.id) },
                    onRename: { c.perform(.rename, r.id) },
                    onCopyLinks: { c.perform(.copy, r.id) },
                    onDelete: { c.perform(.remove, r.id) }
                )
                .equatable()

            case .file(let f):
                FileTile(
                    file: f,
                    icon: shelf.icon(for: f),
                    missing: shelf.isMissing(f),
                    selected: selected,
                    query: c.query
                )
                .equatable()
                .onDrag { shelf.url(for: f).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
            }
        }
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
            removal: .opacity.combined(with: .offset(x: -24)).combined(with: .scale(scale: 0.96))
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
            if settings.askEnabled { Button("Ask Hold about this Window…") { c.perform(.ask, r.id) } }
            Button("Preview") { c.togglePreview(r.id) }
            Button("Copy Title") { c.perform(.copy, r.id) }
            Divider()
            Button("Close Window") { c.perform(.close, r.id) }
            Button("Quit \(w.appName)") { c.perform(.quit, r.id) }
        case .clip(let item):
            Button("Paste") { c.perform(.activate, r.id) }
            Button("Copy") { c.perform(.copy, r.id) }
            if settings.askEnabled { Button("Ask Hold about this…") { c.perform(.ask, r.id) } }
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
            if settings.askEnabled { Button("Ask Hold about this File…") { c.perform(.ask, r.id) } }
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
        case .image: return clipboard.imageURL(for: item).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        case .file: return clipboard.fileURLs(for: item).first.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        }
    }
}

/// Sleek 1-click "Ask Hold" card shown in global search when the user types a question.
private struct AskSearchCard: View {
    let prompt: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.accentGradient)
                        .shadow(color: Theme.accent.opacity(hover ? 0.55 : 0.3), radius: 10, y: 2)
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask Hold about your screen")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text("\u{201C}\(prompt)\u{201D}")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label2)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 5) {
                    Text("Ask")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(Theme.accentGradient))
            }
            .padding(.horizontal, 14)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(hover ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(Color.white.opacity(0.05)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.accentTop.opacity(hover ? 0.55 : 0.28), lineWidth: 1.1)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

/// Compact Fit app tile shown inside global search results.
private struct FitQuickResultTile: View {
    let preset: FitPreset
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: preset.accentHex))
                    Image(systemName: preset.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(preset.darkGlyph ? Color(hex: 0x111116) : .white)
                }
                .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text(preset.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label3)
                }
                Spacer()
                Text("Fit →")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accentTop)
            }
            .padding(.horizontal, 13)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.white.opacity(hover ? 0.22 : 0.085), lineWidth: 1)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

/// Fit-style "+ Add files" tile inside the 2-column Files grid (matches Fit's "More apps" tile).
private struct AddFileTile: View {
    let onPick: () -> Void
    let onDropURLs: ([URL]) -> Void
    @State private var hover = false
    @State private var targeted = false

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.accentGradient)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                        )
                        .shadow(color: Theme.accent.opacity(hover || targeted ? 0.55 : 0.28), radius: 8, y: 2)
                    Image(systemName: targeted ? "tray.and.arrow.down.fill" : "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(targeted ? "Drop to Hold" : "Add files")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Text("Click or drop here")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.label3)
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .frame(height: 76)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        targeted
                            ? AnyShapeStyle(Theme.accent.opacity(0.18))
                            : (hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.032)))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        style: StrokeStyle(lineWidth: targeted ? 1.8 : 1.1, dash: [6, 5])
                    )
                    .foregroundStyle(targeted ? Theme.accentTop : Color.white.opacity(hover ? 0.26 : 0.12))
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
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
    }
}

/// Crisp capsule action pill used in section headers (Save & Clear).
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
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(prominent ? .white : Theme.label1)
                Keycap(label: keycap, size: 16, lit: lit)
            }
            .padding(.leading, 11).padding(.trailing, 5)
            .frame(height: 28)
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
    var autoFocus: Bool = true
    var placeholder: String = "Search windows, clipboard, files, or Fit apps…"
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
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.label1)
                .focused($focused)

            if let count = matchCount {
                Text(count == 1 ? "1 match" : "\(count) matches")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(count == 0 ? Theme.label3 : Theme.accentTop)
                    .padding(.horizontal, 8.5).frame(height: 22)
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
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.095), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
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
        .shadow(color: Theme.accent.opacity(text.isEmpty ? 0 : 0.25), radius: 14, y: 2)
        .animation(Theme.Motion.select, value: text.isEmpty)
        .onChange(of: focusToken) { _, _ in if autoFocus { focused = true } }
        .onAppear { if autoFocus { focused = true } }
    }
}

struct TabBar: View {
    @Binding var tab: PanelTab
    @Binding var clipFilter: ClipFilter
    let counts: [PanelTab: Int]
    var fitEnabled: Bool = true
    var askEnabled: Bool = true
    var isSearching: Bool = false
    let onSelectTab: (PanelTab) -> Void

    @Namespace private var ns
    @State private var hoveredTab: PanelTab?

    private var visibleTabs: [PanelTab] {
        PanelTab.allCases.filter { t in
            if t == .fit && !fitEnabled { return false }
            if t == .ask && !askEnabled { return false }
            return true
        }
    }

    private func symbol(_ t: PanelTab) -> String {
        switch t {
        case .windows: return "square.grid.2x2"
        case .clipboard: return "doc.on.clipboard"
        case .files: return "folder"
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .ask: return "sparkles"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(visibleTabs.enumerated()), id: \.element) { i, t in
                let isSelected = !isSearching && tab == t
                let isHovering = hoveredTab == t && !isSelected
                HStack(spacing: 7) {
                    Image(systemName: symbol(t))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Theme.accentTop : (isHovering ? Theme.label1 : Theme.label2))
                    Text(t.rawValue)
                        .font(.system(size: 13.5, weight: .semibold))
                    if let n = counts[t], n > 0 {
                        Text("\(n)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? Theme.label1 : Theme.label3)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(isSelected ? Theme.accent.opacity(0.28) : Color.white.opacity(0.06)))
                            .contentTransition(.numericText(value: Double(n)))
                            .animation(Theme.Motion.pop, value: n)
                    }
                }
                .foregroundStyle(isSelected ? Theme.label1 : (isHovering ? Theme.label1 : Theme.label2))
                .padding(.horizontal, 13)
                .frame(height: 33)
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
                    onSelectTab(t)
                }
                .help("\(t.rawValue) (⌘\(i + 1))")
            }

            Spacer()

            if isSearching {
                Text("Searching all tabs")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.accentTop)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill(Theme.accent.opacity(0.14)))
                    .transition(.opacity)
            } else if tab == .clipboard {
                HStack(spacing: 4) {
                    ForEach(ClipFilter.allCases) { f in
                        let active = clipFilter == f
                        Button {
                            Feel.soft()
                            clipFilter = f
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? .white : Theme.label2)
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(
                                    Capsule().fill(
                                        active
                                            ? AnyShapeStyle(Theme.accent.opacity(0.32))
                                            : AnyShapeStyle(Color.white.opacity(0.055))
                                    )
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        active ? Theme.accentTop.opacity(0.6) : Color.white.opacity(0.08),
                                        lineWidth: 0.75
                                    )
                                )
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .transition(.opacity.combined(with: .offset(x: 8)))
            }
        }
        .animation(Theme.Motion.select, value: tab)
        .animation(Theme.Motion.select, value: isSearching)
    }
}

/// Calm bottom utility bar: plain-English clickable tool buttons on the left (Grab text, Collect),
/// quiet essential shortcuts + Settings on the right.
struct BottomUtilityBar: View {
    let hints: [(String, String)]
    var lit: String? = nil
    let collecting: Bool
    var collectCount = 0
    let onGrab: () -> Void
    let onCollect: () -> Void
    var onHint: (String) -> Void = { _ in }
    var onSettings: () -> Void = {}

    @State private var hoverGrab = false
    @State private var hoverCollect = false
    @State private var collectPulse = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onGrab) {
                HStack(spacing: 6) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accentTop)
                    Text("Grab text")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                    Keycap(label: "⌘G", size: 17, lit: lit == "⌘G")
                }
                .padding(.leading, 11).padding(.trailing, 5)
                .frame(height: 29)
                .background(Capsule().fill(hoverGrab ? Theme.cardHoverGradient : Theme.cardGradient))
                .overlay(Capsule().strokeBorder(Color.white.opacity(hoverGrab ? 0.2 : 0.09), lineWidth: 0.8))
            }
            .buttonStyle(PressableStyle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverGrab = h } }
            .help("Drag over any text or QR code on screen (⌘G)")

            Button(action: onCollect) {
                HStack(spacing: 6) {
                    ZStack {
                        if collecting && !Theme.Motion.reduce {
                            Circle()
                                .stroke(Color.white.opacity(collectPulse ? 0 : 0.8), lineWidth: 1.5)
                                .frame(width: 10, height: 10)
                                .scaleEffect(collectPulse ? 1.8 : 0.7)
                        }
                        Circle()
                            .fill(collecting ? Color.white : Theme.accentTop)
                            .frame(width: 6.5, height: 6.5)
                    }
                    Text(collecting ? (collectCount > 0 ? "Collecting · \(collectCount)" : "Collecting") : "Collect")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(collecting ? .white : Theme.label1)
                        .contentTransition(.numericText())
                    Keycap(label: "⌘K", size: 17, lit: lit == "⌘K")
                }
                .padding(.leading, 11).padding(.trailing, 5)
                .frame(height: 29)
                .background(
                    Capsule().fill(
                        collecting
                            ? AnyShapeStyle(Theme.accentGradient)
                            : AnyShapeStyle(hoverCollect ? Theme.cardHoverGradient : Theme.cardGradient)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        Color.white.opacity(collecting ? 0.28 : (hoverCollect ? 0.2 : 0.09)),
                        lineWidth: 0.8
                    )
                )
                .shadow(color: Theme.accent.opacity(collecting ? 0.45 : 0), radius: 10)
            }
            .buttonStyle(PressableStyle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverCollect = h } }
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) { collectPulse = true }
            }
            .help("Copy several things, then paste them in order with ⌘V (⌘K)")
            .animation(Theme.Motion.select, value: collecting)

            Spacer()

            HStack(spacing: 12) {
                ForEach(hints, id: \.0) { h in
                    FooterHintButton(key: h.0, label: h.1, lit: lit == h.0) {
                        onHint(h.0)
                    }
                }
                FooterHintButton(key: "esc", label: "Close", lit: lit == "esc") {
                    onHint("esc")
                }
                IconActionButton(
                    symbol: "gearshape.fill",
                    help: "Settings (⌘,)",
                    tint: Theme.label2,
                    hoverFill: Color.white.opacity(0.14),
                    size: 27,
                    action: onSettings
                )
            }
        }
    }
}

private struct FooterHintButton: View {
    let key: String
    let label: String
    let lit: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Keycap(label: key, size: 17, lit: lit || hover)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle((lit || hover) ? Theme.label1 : Theme.label3)
                    .contentTransition(.interpolate)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hover ? Color.white.opacity(0.08) : .clear)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 4)), removal: .opacity))
        .animation(.easeOut(duration: 0.15), value: lit)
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
    var clipFilter: ClipFilter = .all
    var triggerLabel: String = "⌥⌘"
    var onResetFilter: () -> Void = {}
    var onGrab: () -> Void = {}
    var onAddFiles: () -> Void = {}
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

            Text(emptyTitle)
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(Theme.label1)

            Text(emptyDetail)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.label2)

            if query.isEmpty {
                if tab == .clipboard && clipFilter != .all {
                    Button(action: onResetFilter) {
                        Text("Show all clipboard items")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 30)
                            .background(Capsule().fill(Theme.accentGradient))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 4)
                } else if tab == .clipboard {
                    Button(action: onGrab) {
                        HStack(spacing: 6) {
                            Image(systemName: "text.viewfinder").font(.system(size: 11.5, weight: .bold))
                            Text("Grab text from screen").font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 30)
                        .background(Capsule().fill(Theme.accentGradient))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 4)
                }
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
        case .fit: return "arrow.down.right.and.arrow.up.left"
        case .ask: return "sparkles"
        }
    }

    private var emptyTitle: String {
        if !query.isEmpty { return "Nothing matches \u{201C}\(query)\u{201D}" }
        if tab == .clipboard && clipFilter != .all { return "No \(clipFilter.rawValue.lowercased()) items yet" }
        switch tab {
        case .files: return "Drop files on the notch to hold them"
        case .clipboard: return "Copy anything. Hold keeps it."
        case .windows: return "No windows open"
        case .fit: return "Drop any file to Fit"
        case .ask: return "Ask anything on your screen"
        }
    }

    private var emptyDetail: String {
        if !query.isEmpty { return "Try a shorter word or check another spelling." }
        if tab == .clipboard && clipFilter != .all { return "Pin items, copy links, or take screenshots and they\u{2019}ll show up here." }
        switch tab {
        case .files: return "Drag them right back out into any app whenever you need them."
        case .clipboard: return "Copy a few things in a row and Hold lines them up for ⌘V."
        case .windows: return "Open an app and its live card appears right here."
        case .fit: return "Pick an app limit and Hold shrinks it on-device."
        case .ask: return "Press \(triggerLabel)A from any app to ask about what you see."
        }
    }
}

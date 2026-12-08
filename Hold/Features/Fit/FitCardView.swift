import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Hold's full two-column Fit screen inside the notch panel:
/// Left column: hero circular progress ring, file preview, bold size readout, drag-out & actions.
/// Right column: 2-column grid of flagship app tiles + "More apps" tile expanding to all 27 apps + custom MB.
struct FitScreenView: View {
    let query: String
    var onClearQuery: () -> Void = {}

    @EnvironmentObject var fit: FitController
    @EnvironmentObject var shelf: ShelfStore

    @State private var selectedCategory: FitCategory? = nil
    @State private var customMBText: String = ""
    @State private var copiedFeedback = false
    @State private var dropTargeted = false
    @State private var pulseRing = false

    private var isDone: Bool {
        if case .done = fit.state { return true }
        return false
    }

    private var isOver: Bool {
        if case .tooLarge = fit.state { return true }
        return false
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var customMBFromQuery: Double? {
        guard !trimmedQuery.isEmpty else { return nil }
        let cleaned = trimmedQuery
            .lowercased()
            .replacingOccurrences(of: "mb", with: "")
            .replacingOccurrences(of: "m", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let v = Double(cleaned), v >= 0.5, v <= 4096 else { return nil }
        return v
    }

    var body: some View {
        HStack(spacing: 14) {
            leftHeroCard
                .frame(width: 288)
            rightAppsColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 14)
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .onChange(of: isDone) { _, done in
            guard done, !Theme.Motion.reduce else { return }
            pulseRing = false
            withAnimation(.easeOut(duration: 0.7)) { pulseRing = true }
        }
    }

    // MARK: - Left Hero Card (Circular Ring + File + Huge Size Readout)

    private var leftHeroCard: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                if fit.sourceURL != nil {
                    loadedFileHero
                } else {
                    emptyDropHero
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(dropTargeted ? 0.09 : 0.048), Color.white.opacity(0.022)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        dropTargeted
                            ? Theme.accent
                            : (isDone ? Theme.success.opacity(0.45) : Color.white.opacity(0.085)),
                        lineWidth: dropTargeted ? 1.8 : 1
                    )
            )

            if fit.sourceURL != nil {
                HStack(spacing: 5) {
                    IconActionButton(
                        symbol: "folder.badge.plus",
                        help: "Choose a different file",
                        tint: Theme.label2,
                        size: 24
                    ) {
                        fit.pickFile()
                    }
                    IconActionButton(
                        symbol: "xmark",
                        help: "Clear file",
                        tint: Theme.label2,
                        hoverFill: Color.white.opacity(0.16),
                        size: 24
                    ) {
                        fit.clearFile()
                    }
                }
                .padding(12)
            }
        }
        .animation(Theme.Motion.select, value: dropTargeted)
    }

    private var loadedFileHero: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 4)

            // Iconic glowing circular progress ring with file thumbnail inside
            ZStack {
                if isDone && !Theme.Motion.reduce {
                    Circle()
                        .stroke(Theme.success.opacity(pulseRing ? 0 : 0.55), lineWidth: 3)
                        .frame(width: 150, height: 150)
                        .scaleEffect(pulseRing ? 1.24 : 0.96)
                }

                // Subtle outer aura
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [ringGlowColor.opacity(0.18), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 86
                        )
                    )
                    .frame(width: 164, height: 164)

                // Track ring
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 5.5)
                    .frame(width: 144, height: 144)

                // Active gradient ring
                Circle()
                    .trim(from: 0, to: ringTrim)
                    .stroke(
                        ringGradient,
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .frame(width: 144, height: 144)
                    .rotationEffect(.degrees(-90))
                    .shadow(color: ringGlowColor.opacity(0.55), radius: 10)
                    .animation(.spring(response: 0.45, dampingFraction: 0.82), value: ringTrim)

                if let thumb = fit.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 78, height: 78)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
                        .scaleEffect(isDone ? 1.04 : 1)
                        .animation(Theme.Motion.pop, value: isDone)
                }
            }
            .contentShape(Circle())
            .onDrag { dragProvider() }
            .help(fit.outputURL != nil ? "Drag straight out to attach" : fit.fileName)

            // File name
            Text(fit.fileName)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.label1)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, 2)

            // Big hero size readout: "9.1 MB  38.4 MB" (or "38.4 MB" while waiting)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(FitMath.formattedSize(fit.currentBytes))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(isDone ? Theme.success : Theme.label1)
                    .contentTransition(.numericText(value: Double(fit.currentBytes)))
                    .animation(.easeOut(duration: 0.2), value: fit.currentBytes)

                if fit.currentBytes < fit.originalBytes {
                    Text(FitMath.formattedSize(fit.originalBytes))
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.label3)
                        .strikethrough(true, color: Theme.label3.opacity(0.85))
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
            }

            // Status caption
            statusCaption

            Spacer(minLength: 4)

            // Action strip at bottom of left card
            heroActions
        }
    }

    private var ringTrim: CGFloat {
        switch fit.state {
        case .empty: return 0
        case .ready: return 1.0
        case .working: return max(0.12, CGFloat(fit.progress))
        case .done, .tooLarge: return 1.0
        case .failed: return 0.25
        }
    }

    private var ringGlowColor: Color {
        switch fit.state {
        case .done: return Theme.success
        case .tooLarge: return Theme.warning
        case .failed: return Theme.danger
        default: return Theme.selection
        }
    }

    private var ringGradient: AngularGradient {
        switch fit.state {
        case .done:
            return AngularGradient(colors: [Color(hex: 0x34C759), Color(hex: 0x5BF08C), Color(hex: 0x34C759)], center: .center)
        case .tooLarge:
            return AngularGradient(colors: [Theme.warning, Color(hex: 0xFF9F0A), Theme.warning], center: .center)
        case .failed:
            return AngularGradient(colors: [Theme.danger, Color(hex: 0xFF6961), Theme.danger], center: .center)
        default:
            return AngularGradient(
                colors: [Color(hex: 0x6D8CFF), Color(hex: 0x7C6CFF), Color(hex: 0xB6AAFF), Color(hex: 0x6D8CFF)],
                center: .center
            )
        }
    }

    @ViewBuilder
    private var statusCaption: some View {
        switch fit.state {
        case .ready:
            HStack(spacing: 5) {
                Text("Select an app to fit")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.accentTop)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Theme.accentTop)
            }
        case .working(let phase):
            Text(phase)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.label2)
                .lineLimit(1)
        case .done(_, let finalBytes, let note):
            let pct = FitMath.savingsPercent(original: fit.originalBytes, final: finalBytes)
            let target = fit.selectedPreset?.name ?? "limit"
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.success)
                Text(pct > 0 ? "Fits \(target) · -\(pct)%" : "Fits \(target) · \(note)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.success)
                    .lineLimit(1)
            }
        case .tooLarge(_, _, let message):
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.warning)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.danger)
                .lineLimit(2)
        case .empty:
            EmptyView()
        }
    }

    @ViewBuilder
    private var heroActions: some View {
        switch fit.state {
        case .working:
            Button { fit.cancel() } label: {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).scaleEffect(0.75)
                    Text("Cancel").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Theme.label2)
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
            }
            .buttonStyle(PressableStyle())

        case .done, .tooLarge:
            if fit.outputURL != nil {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.draw.fill").font(.system(size: 10.5, weight: .bold))
                        Text("Drag out").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(Capsule().fill(Theme.accentGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
                    .shadow(color: Theme.accent.opacity(0.45), radius: 8)
                    .onDrag { dragProvider() }
                    .help("Drag straight out of Hold into any app")

                    Button {
                        fit.copyOutputToClipboard()
                        withAnimation(Theme.Motion.pop) { copiedFeedback = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation(.easeOut(duration: 0.2)) { copiedFeedback = false }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(copiedFeedback ? "Copied" : "Copy")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(copiedFeedback ? .white : Theme.label1)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(
                            Capsule().fill(
                                copiedFeedback
                                    ? AnyShapeStyle(Theme.successGradient)
                                    : AnyShapeStyle(Theme.cardGradient)
                            )
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    }
                    .buttonStyle(PressableStyle())

                    IconActionButton(
                        symbol: "folder",
                        help: "Show fitted file in Finder",
                        tint: Theme.label2,
                        size: 30
                    ) {
                        fit.revealOutputInFinder()
                    }
                }
            }

        case .ready:
            Text("Original file is never modified")
                .font(.system(size: 11))
                .foregroundStyle(Theme.label3)

        default:
            EmptyView()
        }
    }

    private var emptyDropHero: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 4)
            ZStack {
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                    .foregroundStyle(dropTargeted ? Theme.accentTop : Theme.accent.opacity(0.6))
                    .frame(width: 130, height: 130)
                    .background(Circle().fill(Theme.accent.opacity(dropTargeted ? 0.2 : 0.08)))
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Theme.brandGradient)
            }
            .scaleEffect(dropTargeted ? 1.05 : 1)

            VStack(spacing: 4) {
                Text("Drop any file to Fit")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                Text("Images, videos, PDFs, or folders")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.label3)
            }

            Button { fit.pickFile() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 12.5, weight: .semibold))
                    Text("Choose file…").font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).frame(height: 32)
                .background(Capsule().fill(Theme.accentGradient))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.75))
                .shadow(color: Theme.accent.opacity(0.4), radius: 10)
            }
            .buttonStyle(PressableStyle())

            if !shelf.files.isEmpty {
                VStack(spacing: 5) {
                    Text("OR PICK FROM SHELF")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.label3)
                    HStack(spacing: 6) {
                        ForEach(shelf.files.prefix(2)) { f in
                            Button {
                                if let u = shelf.url(for: f) { fit.load(url: u) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(nsImage: shelf.icon(for: f)).resizable().frame(width: 14, height: 14)
                                    Text(f.name).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                }
                                .foregroundStyle(Theme.label2)
                                .padding(.horizontal, 8).frame(height: 24)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 4)
        }
    }

    // MARK: - Right Column (Flagship 2x4 Grid OR "More apps" 2-Column Grid)

    private var rightAppsColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if fit.showingMoreApps || !trimmedQuery.isEmpty {
                moreAppsHeader
            }

            if trimmedQuery.isEmpty && !fit.showingMoreApps {
                flagshipGrid
            } else {
                moreOrSearchGrid
            }
        }
    }

    /// The iconic 2×4 flagship grid from Hold's design: 7 popular apps + 1 "More apps" tile.
    private var flagshipGrid: some View {
        let featured = FitPreset.featured
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            ForEach(featured) { preset in
                FitAppTile(
                    preset: preset,
                    selected: fit.selectedPreset?.id == preset.id,
                    suggested: fit.suggestedPreset?.id == preset.id && fit.selectedPreset == nil
                ) {
                    handleSelectPreset(preset)
                }
            }

            // 8th tile: "More apps" (opens the rest of the 27 apps + custom MB in the exact same grid style!)
            FitMoreTile(extraCount: FitPreset.morePresets.count) {
                Feel.soft()
                withAnimation(Theme.Motion.select) {
                    selectedCategory = nil
                    fit.showingMoreApps = true
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var moreAppsHeader: some View {
        HStack(spacing: 6) {
            if trimmedQuery.isEmpty {
                Button {
                    Feel.soft()
                    withAnimation(Theme.Motion.select) {
                        fit.showingMoreApps = false
                        selectedCategory = nil
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 10.5, weight: .bold))
                        Text("Back").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.label1)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill(Theme.cardGradient))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                }
                .buttonStyle(PressableStyle())

                categoryPill(nil, title: "All (\(FitPreset.morePresets.count))")
                ForEach(FitCategory.allCases) { cat in
                    categoryPill(cat, title: cat.rawValue)
                }
            } else {
                Text("MATCHING APPS")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.label3)
            }

            Spacer(minLength: 4)

            // Inline Custom MB bar
            HStack(spacing: 5) {
                TextField("MB", text: $customMBText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.label1)
                    .frame(width: 40)
                    .padding(.horizontal, 7).frame(height: 25)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    .onSubmit { applyCustomMB() }
                Button { applyCustomMB() } label: {
                    Text("Custom")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).frame(height: 25)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(PressableStyle())
                .disabled(parsedCustomMB == nil)
            }
        }
    }

    private var displayedMorePresets: [FitPreset] {
        if !trimmedQuery.isEmpty {
            let q = trimmedQuery.lowercased()
            return FitPreset.all.filter { p in
                p.name.lowercased().contains(q)
                    || p.subtitle.lowercased().contains(q)
                    || p.shortLimit.lowercased().contains(q)
                    || p.category.rawValue.lowercased().contains(q)
            }
        }
        return FitPreset.morePresets.filter { p in
            if let cat = selectedCategory { return p.category == cat }
            return true
        }
    }

    private var moreOrSearchGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                if let customMB = customMBFromQuery {
                    let customPreset = FitPreset.custom(mb: customMB)
                    FitAppTile(
                        preset: customPreset,
                        selected: fit.selectedPreset?.id == customPreset.id,
                        suggested: false
                    ) {
                        handleSelectPreset(customPreset)
                    }
                }

                ForEach(displayedMorePresets) { preset in
                    FitAppTile(
                        preset: preset,
                        selected: fit.selectedPreset?.id == preset.id,
                        suggested: fit.suggestedPreset?.id == preset.id && fit.selectedPreset == nil
                    ) {
                        handleSelectPreset(preset)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func categoryPill(_ cat: FitCategory?, title: String) -> some View {
        let active = selectedCategory == cat
        return Button {
            Feel.soft()
            withAnimation(Theme.Motion.select) { selectedCategory = cat }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? .white : Theme.label2)
                .padding(.horizontal, 9).frame(height: 25)
                .background(Capsule().fill(active ? AnyShapeStyle(Theme.accent.opacity(0.32)) : AnyShapeStyle(Color.white.opacity(0.06))))
                .overlay(Capsule().strokeBorder(active ? Theme.accentTop.opacity(0.65) : Color.white.opacity(0.08), lineWidth: 0.7))
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: - Actions

    private func handleSelectPreset(_ preset: FitPreset) {
        if fit.sourceURL == nil {
            fit.pickFile(preferredPreset: preset)
            return
        }
        if !trimmedQuery.isEmpty { onClearQuery() }
        fit.selectPreset(preset)
    }

    private var parsedCustomMB: Double? {
        let cleaned = customMBText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "mb", with: "")
            .replacingOccurrences(of: "m", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let val = Double(cleaned), val >= 0.5, val <= 4096 else { return nil }
        return val
    }

    private func applyCustomMB() {
        guard let val = parsedCustomMB else { return }
        if fit.sourceURL == nil {
            customMBText = ""
            fit.pickFile(preferredPreset: FitPreset.custom(mb: val))
            return
        }
        customMBText = ""
        fit.selectCustomLimit(mb: val)
    }

    private func dragProvider() -> NSItemProvider {
        guard let url = fit.outputURL ?? fit.sourceURL else { return NSItemProvider() }
        return NSItemProvider(object: url as NSURL)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let first = providers.first else { return false }
        first.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let u = item as? URL {
                url = u
            } else {
                url = nil
            }
            guard let url else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    fit.load(url: url)
                    Feel.engage()
                }
            }
        }
        return true
    }
}

/// Big, unmistakable app preset tile matching Hold's iconic two-column Fit aesthetic.
private struct FitAppTile: View {
    let preset: FitPreset
    let selected: Bool
    var suggested: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: preset.accentHex), Color(hex: preset.accentHex).opacity(0.84)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(preset.darkGlyph ? 0.3 : 0.2), lineWidth: 0.75)
                        )
                        .shadow(color: Color(hex: preset.accentHex).opacity(selected || hover ? 0.5 : 0.22), radius: 8, y: 2)

                    Image(systemName: preset.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(preset.darkGlyph ? Color(hex: 0x111116) : Color.white)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(preset.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(preset.subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if suggested {
                    Text("ACTIVE")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(Theme.accentTop)
                        .padding(.horizontal, 6.5).frame(height: 18)
                        .background(Capsule().fill(Theme.accent.opacity(0.2)))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.45), lineWidth: 0.7))
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.selection)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 76)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        selected
                            ? AnyShapeStyle(Theme.selectionGradient)
                            : (hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        selected
                            ? Theme.selection
                            : Color.white.opacity(hover ? 0.24 : 0.085),
                        lineWidth: selected ? 1.8 : 1
                    )
            )
            .shadow(color: selected ? Theme.selection.opacity(0.35) : .clear, radius: 14, y: 2)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.13)) { hover = h } }
    }
}

/// The 8th tile on the main Fit grid: opens all remaining 20+ apps & custom MB in the exact same style.
private struct FitMoreTile: View {
    let extraCount: Int
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.accentGradient)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                        )
                        .shadow(color: Theme.accent.opacity(hover ? 0.55 : 0.28), radius: 8, y: 2)

                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text("More apps")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text("\(extraCount) more · Custom MB")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(hover ? Theme.label1 : Theme.label3)
                    .offset(x: hover ? 2 : 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 76)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Color.white.opacity(0.042)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color.white.opacity(hover ? 0.26 : 0.085), lineWidth: 1)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.13)) { hover = h } }
    }
}

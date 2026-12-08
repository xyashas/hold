import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Hold's two-column Fit screen inside the hardware notch:
/// Left column: precision monochrome gauge ring, file preview, tabular size readout, pure-white Drag out CTA.
/// Right column: 2×4 matte app grid with crisp white selection rim + "More apps" & inline Custom MB.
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
        HStack(spacing: 12) {
            leftHeroCard
                .frame(width: 268)
            rightAppsColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 12)
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .onChange(of: isDone) { _, done in
            guard done, !Theme.Motion.reduce else { return }
            pulseRing = false
            withAnimation(.easeOut(duration: 0.6)) { pulseRing = true }
        }
    }

    // MARK: - Left Hero Card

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
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(dropTargeted ? Theme.surface2 : Theme.surface1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        dropTargeted
                            ? Color.white
                            : (isDone ? Theme.success.opacity(0.5) : Theme.hairline),
                        lineWidth: dropTargeted ? 1.4 : 0.75
                    )
            )

            if fit.sourceURL != nil {
                HStack(spacing: 5) {
                    IconActionButton(
                        symbol: "folder.badge.plus",
                        help: "Choose a different file",
                        tint: Theme.label2,
                        size: 22
                    ) {
                        fit.pickFile()
                    }
                    IconActionButton(
                        symbol: "xmark",
                        help: "Clear file",
                        tint: Theme.label2,
                        hoverFill: Theme.surface3,
                        size: 22
                    ) {
                        fit.clearFile()
                    }
                }
                .padding(11)
            }
        }
        .animation(Theme.Motion.select, value: dropTargeted)
    }

    private var loadedFileHero: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 2)

            // Precision hardware circular gauge ring (no blurred neon halo)
            ZStack {
                if isDone && !Theme.Motion.reduce {
                    Circle()
                        .stroke(Theme.success.opacity(pulseRing ? 0 : 0.45), lineWidth: 2)
                        .frame(width: 132, height: 132)
                        .scaleEffect(pulseRing ? 1.18 : 0.98)
                }

                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 3.5)
                    .frame(width: 126, height: 126)

                Circle()
                    .trim(from: 0, to: ringTrim)
                    .stroke(
                        ringStrokeColor,
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                    )
                    .frame(width: 126, height: 126)
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.42, dampingFraction: 0.84), value: ringTrim)

                if let thumb = fit.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 68, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
                        .scaleEffect(isDone ? 1.03 : 1)
                        .animation(Theme.Motion.pop, value: isDone)
                }
            }
            .contentShape(Circle())
            .onDrag { dragProvider() }
            .help(fit.outputURL != nil ? "Drag straight out to attach" : fit.fileName)

            Text(fit.fileName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.label1)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, 2)

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(FitMath.formattedSize(fit.currentBytes))
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isDone ? Theme.success : Theme.label1)
                    .contentTransition(.numericText(value: Double(fit.currentBytes)))
                    .animation(.easeOut(duration: 0.18), value: fit.currentBytes)

                if fit.currentBytes < fit.originalBytes {
                    Text(FitMath.formattedSize(fit.originalBytes))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.label3)
                        .strikethrough(true, color: Theme.label3.opacity(0.85))
                        .transition(.opacity.combined(with: .scale(scale: 0.88)))
                }
            }

            statusCaption

            Spacer(minLength: 4)

            heroActions
        }
    }

    private var ringTrim: CGFloat {
        switch fit.state {
        case .empty: return 0
        case .ready: return 1.0
        case .working: return max(0.10, CGFloat(fit.progress))
        case .done, .tooLarge: return 1.0
        case .failed: return 0.25
        }
    }

    private var ringStrokeColor: Color {
        switch fit.state {
        case .done: return Theme.success
        case .tooLarge: return Theme.warning
        case .failed: return Theme.danger
        case .working: return Color.white
        default: return Color.white.opacity(0.72)
        }
    }

    @ViewBuilder
    private var statusCaption: some View {
        switch fit.state {
        case .ready:
            HStack(spacing: 4.5) {
                Text("Select an app to fit")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.label2)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.label3)
            }
        case .working(let phase):
            Text(phase)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.label2)
                .lineLimit(1)
        case .done(_, let finalBytes, let note):
            let pct = FitMath.savingsPercent(original: fit.originalBytes, final: finalBytes)
            let target = fit.selectedPreset?.name ?? "limit"
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.success)
                Text(pct > 0 ? "Fits \(target) · -\(pct)%" : "Fits \(target) · \(note)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.success)
                    .lineLimit(1)
            }
        case .tooLarge(_, _, let message):
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.warning)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        case .failed(let msg):
            Text(msg)
                .font(.system(size: 11.5, weight: .medium))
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
                    Text("Cancel").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(Theme.label2)
                .padding(.horizontal, 13).frame(height: 28)
                .background(Capsule().fill(Theme.surface2))
                .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
            }
            .buttonStyle(PressableStyle())

        case .done, .tooLarge:
            if fit.outputURL != nil {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.draw.fill").font(.system(size: 10, weight: .semibold))
                        Text("Drag out").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Theme.primaryLabel)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(Capsule().fill(Theme.primaryFill))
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
                                .font(.system(size: 10, weight: .semibold))
                            Text(copiedFeedback ? "Copied" : "Copy")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(copiedFeedback ? Color.white : Theme.label1)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(Capsule().fill(copiedFeedback ? Theme.success : Theme.surface2))
                        .overlay(Capsule().strokeBorder(copiedFeedback ? Theme.success : Theme.hairlineHover, lineWidth: 0.6))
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
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.label3)

        default:
            EmptyView()
        }
    }

    private var emptyDropHero: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 4)
            ZStack {
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.4, dash: [6, 5]))
                    .foregroundStyle(dropTargeted ? Color.white : Color.white.opacity(0.24))
                    .frame(width: 112, height: 112)
                    .background(Circle().fill(dropTargeted ? Theme.surface2 : Color.white.opacity(0.03)))
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(dropTargeted ? Color.white : Theme.label2)
            }
            .scaleEffect(dropTargeted ? 1.04 : 1)

            VStack(spacing: 3) {
                Text("Drop any file to Fit")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                Text("Images, videos, PDFs, or folders")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
            }

            Button { fit.pickFile() } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: "plus").font(.system(size: 11.5, weight: .bold))
                    Text("Choose file…").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Theme.primaryLabel)
                .padding(.horizontal, 15).frame(height: 30)
                .background(Capsule().fill(Theme.primaryFill))
            }
            .buttonStyle(PressableStyle())

            if !shelf.files.isEmpty {
                VStack(spacing: 5) {
                    Text("OR PICK FROM SHELF")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.label3)
                    HStack(spacing: 5) {
                        ForEach(shelf.files.prefix(2)) { f in
                            Button {
                                if let u = shelf.url(for: f) { fit.load(url: u) }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(nsImage: shelf.icon(for: f)).resizable().frame(width: 13, height: 13)
                                    Text(f.name).font(.system(size: 10.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                }
                                .foregroundStyle(Theme.label2)
                                .padding(.horizontal, 8).frame(height: 23)
                                .background(Capsule().fill(Theme.surface2))
                                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.6))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 4)
        }
    }

    // MARK: - Right Column

    private var rightAppsColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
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

    private var flagshipGrid: some View {
        let featured = FitPreset.featured
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
            spacing: 8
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
        HStack(spacing: 5) {
            if trimmedQuery.isEmpty {
                Button {
                    Feel.soft()
                    withAnimation(Theme.Motion.select) {
                        fit.showingMoreApps = false
                        selectedCategory = nil
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        Text("Back").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Theme.label1)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(Capsule().fill(Theme.surface2))
                    .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                }
                .buttonStyle(PressableStyle())

                categoryPill(nil, title: "All (\(FitPreset.morePresets.count))")
                ForEach(FitCategory.allCases) { cat in
                    categoryPill(cat, title: cat.rawValue)
                }
            } else {
                Text("MATCHING APPS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.label3)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                TextField("MB", text: $customMBText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.label1)
                    .frame(width: 38)
                    .padding(.horizontal, 7).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.surface2))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                    .onSubmit { applyCustomMB() }
                Button { applyCustomMB() } label: {
                    Text("Custom")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(parsedCustomMB != nil ? Theme.primaryLabel : Theme.label3)
                        .padding(.horizontal, 9).frame(height: 24)
                        .background(Capsule().fill(parsedCustomMB != nil ? Theme.primaryFill : Theme.surface2))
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
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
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
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? Theme.primaryLabel : Theme.label2)
                .padding(.horizontal, 8.5).frame(height: 24)
                .background(Capsule().fill(active ? Theme.primaryFill : Theme.surface1))
                .overlay(Capsule().strokeBorder(active ? Color.white : Theme.hairline, lineWidth: 0.6))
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

/// Matte hardware preset tile: real brand color only in the icon tile, razor-crisp monochrome frame.
private struct FitAppTile: View {
    let preset: FitPreset
    let selected: Bool
    var suggested: Bool = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .fill(Color(hex: preset.accentHex))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .strokeBorder(Color.white.opacity(preset.darkGlyph ? 0.25 : 0.14), lineWidth: 0.6)
                        )

                    Image(systemName: preset.symbol)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(preset.darkGlyph ? Color(hex: 0x111116) : Color.white)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(preset.subtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(selected ? Theme.label2 : Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if suggested {
                    Text("ACTIVE")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(Theme.label1)
                        .padding(.horizontal, 6).frame(height: 17)
                        .background(Capsule().fill(Theme.surface3))
                        .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 68)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? Theme.surface2 : (hover ? Theme.hoverFill : Theme.surface1))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        selected ? Color.white.opacity(0.82) : (hover ? Theme.hairlineHover : Theme.hairline),
                        lineWidth: selected ? 1.25 : 0.7
                    )
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hover = h } }
    }
}

/// Clean matte "More apps" tile matching the hardware grid.
private struct FitMoreTile: View {
    let extraCount: Int
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .fill(hover ? Theme.primaryFill : Theme.surface2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .strokeBorder(hover ? Color.white : Theme.hairlineHover, lineWidth: 0.6)
                        )

                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(hover ? Theme.primaryLabel : Theme.label1)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("More apps")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text("\(extraCount) more · Custom MB")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hover ? Theme.label1 : Theme.label3)
                    .offset(x: hover ? 1.5 : 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 68)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(hover ? Theme.hoverFill : Theme.surface1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(hover ? Theme.hairlineHover : Theme.hairline, lineWidth: 0.7)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hover = h } }
    }
}

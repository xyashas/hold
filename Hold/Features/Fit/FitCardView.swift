import AppKit
import SwiftUI

/// The notch Fit card: shrinks any dropped or selected file to fit an app's exact upload limit.
/// Keeps the default surface razor-clean (file, live size bar, quick app chips, drag-out) while
/// smoothly expanding inside the notch when "All apps" is toggled to reveal 27 apps + custom MB.
struct FitCardView: View {
    let notchHeight: CGFloat
    @ObservedObject var c: NotchController
    @EnvironmentObject var fit: FitController

    @State private var selectedCategory: FitCategory? = nil
    @State private var appSearch: String = ""
    @State private var customMBText: String = ""
    @State private var copiedFeedback = false
    @State private var pulseDone = false

    private var fitsNow: Bool {
        fit.currentBytes > 0 && fit.currentBytes <= fit.selectedPreset.limitBytes
    }

    private var isDone: Bool {
        if case .done = fit.state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            limitGauge
            presetStrip
            if c.fitPickerOpen {
                allAppsDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                bottomBar
            }
        }
        .padding(.top, notchHeight + 12)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .animation(Theme.Motion.select, value: c.fitPickerOpen)
        .animation(Theme.Motion.pop, value: fit.state)
        .onChange(of: isDone) { _, done in
            guard done, !Theme.Motion.reduce else { return }
            pulseDone = false
            withAnimation(.easeOut(duration: 0.65)) { pulseDone = true }
        }
    }

    // MARK: - Header (File + Animated Size Readout + Status)

    private var headerRow: some View {
        HStack(spacing: 12) {
            // Draggable file preview icon
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.cardGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isDone ? Theme.success.opacity(0.45) : Color.white.opacity(0.1), lineWidth: 1)
                    )
                if let thumb = fit.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                        .shadow(color: .black.opacity(0.45), radius: 5, y: 2)
                }
            }
            .frame(width: 44, height: 44)
            .onDrag { dragProvider() }
            .help(fit.outputURL != nil ? "Drag out to attach the fitted file" : fit.fileName)

            VStack(alignment: .leading, spacing: 3) {
                Text(fit.fileName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                    .truncationMode(.middle)

                sizeReadout
            }

            Spacer(minLength: 8)

            statusBadge

            IconActionButton(
                symbol: "xmark",
                help: "Close Fit (Esc)",
                tint: Theme.label2,
                hoverFill: Color.white.opacity(0.16),
                size: 24
            ) {
                fit.dismiss()
            }
        }
    }

    private var sizeReadout: some View {
        HStack(spacing: 6) {
            Text(FitMath.formattedSize(fit.originalBytes))
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.label3)
                .strikethrough(fit.currentBytes < fit.originalBytes, color: Theme.label3.opacity(0.7))

            Image(systemName: "arrow.right")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.label3)

            Text(FitMath.formattedSize(fit.currentBytes))
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(fitsNow ? Theme.success : Theme.label1)
                .contentTransition(.numericText(value: Double(fit.currentBytes)))
                .animation(.easeOut(duration: 0.18), value: fit.currentBytes)

            if case .done(_, let finalBytes, let note) = fit.state {
                let pct = FitMath.savingsPercent(original: fit.originalBytes, final: finalBytes)
                if pct > 0 {
                    Text("-\(pct)%")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.success)
                        .padding(.horizontal, 5.5).frame(height: 17)
                        .background(Capsule().fill(Theme.success.opacity(0.16)))
                }
                Text("· \(note)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.label2)
                    .lineLimit(1)
            } else if case .working(let phase) = fit.state {
                Text("· \(phase)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accentTop)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch fit.state {
        case .working:
            Button { fit.cancel() } label: {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                    Text("Cancel")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.label2)
                }
                .padding(.horizontal, 10).frame(height: 25)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
            }
            .buttonStyle(PressableStyle())

        case .done:
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .stroke(Theme.success.opacity(pulseDone ? 0 : 0.8), lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                        .scaleEffect(pulseDone ? 2.1 : 0.7)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .bold))
                }
                Text("Fits · Ready to attach")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Theme.successGradient))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
            .shadow(color: Theme.success.opacity(0.45), radius: 10)
            .transition(.scale(scale: 0.85).combined(with: .opacity))

        case .tooLarge:
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .bold))
                Text("Over \(fit.selectedPreset.shortLimit)")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 10).frame(height: 26)
            .background(Capsule().fill(Theme.warning))

        case .failed(let msg):
            Text(msg)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.danger)
                .lineLimit(1)

        case .idle:
            EmptyView()
        }
    }

    // MARK: - Live Limit Gauge Bar (Red/Amber while over → Green when it fits)

    private var limitGauge: some View {
        let limit = Double(max(1, fit.selectedPreset.limitBytes))
        let current = Double(max(0, fit.currentBytes))
        // Scale bar so the target limit sits cleanly at ~78% of track width when file is over,
        // giving clear visual feedback as the bar shrinks back below the limit marker.
        let maxScale = max(limit * 1.28, Double(fit.originalBytes))
        let fillRatio = max(0.03, min(1.0, current / maxScale))
        let limitMarkerRatio = max(0.12, min(0.92, limit / maxScale))
        let barColor: LinearGradient = fitsNow
            ? Theme.successGradient
            : LinearGradient(colors: [Color(hex: 0xFF5E62), Theme.danger], startPoint: .leading, endPoint: .trailing)

        return VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 7)

                    Capsule()
                        .fill(barColor)
                        .frame(width: max(10, w * fillRatio), height: 7)
                        .shadow(color: (fitsNow ? Theme.success : Theme.danger).opacity(0.55), radius: 6)
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: fillRatio)

                    // Target limit tick marker
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 2, height: 11)
                        .clipShape(Capsule())
                        .offset(x: max(0, min(w - 2, w * limitMarkerRatio - 1)))
                        .shadow(color: .black.opacity(0.6), radius: 2)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 12)

            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: fit.selectedPreset.accentHex))
                        .frame(width: 6.5, height: 6.5)
                    Text("\(fit.selectedPreset.name) limit: \(fit.selectedPreset.shortLimit)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.label2)
                }
                Spacer()
                if case .working = fit.state {
                    Text("\(Int(fit.progress * 100))%")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.accentTop)
                        .contentTransition(.numericText())
                } else if fitsNow {
                    let headroom = max(0, fit.selectedPreset.limitBytes - fit.currentBytes)
                    Text("\(FitMath.formattedSize(headroom)) to spare")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.success.opacity(0.9))
                } else {
                    let over = max(0, fit.currentBytes - fit.selectedPreset.limitBytes)
                    Text("\(FitMath.formattedSize(over)) over limit")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.danger.opacity(0.9))
                }
            }
        }
    }

    // MARK: - Clean App Preset Strip (Quick Chips + Expandable 27-App Picker)

    private var presetStrip: some View {
        HStack(spacing: 6) {
            ForEach(fit.quickPresets) { preset in
                let isSelected = fit.selectedPreset.id == preset.id
                let isAuto = fit.detectedPreset?.id == preset.id
                FitPresetChip(
                    preset: preset,
                    selected: isSelected,
                    isAuto: isAuto
                ) {
                    if c.fitPickerOpen { c.toggleFitPicker(false) }
                    fit.selectPreset(preset)
                }
            }

            Spacer(minLength: 4)

            Button {
                Feel.soft()
                c.toggleFitPicker()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: c.fitPickerOpen ? "chevron.up" : "square.grid.2x2")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(c.fitPickerOpen ? .white : Theme.accentTop)
                    Text(c.fitPickerOpen ? "Less" : "All apps (\(FitPreset.all.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.fitPickerOpen ? .white : Theme.label1)
                }
                .padding(.horizontal, 10)
                .frame(height: 27)
                .background(
                    Capsule().fill(
                        c.fitPickerOpen
                            ? AnyShapeStyle(Theme.accentGradient)
                            : AnyShapeStyle(Theme.cardGradient)
                    )
                )
                .overlay(
                    Capsule().strokeBorder(
                        Color.white.opacity(c.fitPickerOpen ? 0.3 : 0.12),
                        lineWidth: 0.8
                    )
                )
            }
            .buttonStyle(PressableStyle())
            .help("Pick from \(FitPreset.all.count) app limits or enter a custom MB size")
        }
    }

    // MARK: - Expandable All-Apps Drawer (Categorized + Searchable + Custom MB)

    private var filteredPresets: [FitPreset] {
        let q = appSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return FitPreset.all.filter { p in
            if let cat = selectedCategory, p.category != cat { return false }
            if q.isEmpty { return true }
            return p.name.lowercased().contains(q)
                || p.subtitle.lowercased().contains(q)
                || p.shortLimit.lowercased().contains(q)
                || p.category.rawValue.lowercased().contains(q)
        }
    }

    private var allAppsDrawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Category pills + compact search
            HStack(spacing: 6) {
                categoryPill(nil, title: "All")
                ForEach(FitCategory.allCases) { cat in
                    categoryPill(cat, title: cat.rawValue)
                }
                Spacer(minLength: 6)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.label3)
                    TextField("Filter apps…", text: $appSearch)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.label1)
                        .frame(width: 96)
                    if !appSearch.isEmpty {
                        Button { appSearch = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.label3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8).frame(height: 24)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.7))
            }

            // 3-column grid of app limits
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(filteredPresets) { preset in
                        let selected = fit.selectedPreset.id == preset.id
                        FitAppGridCell(preset: preset, selected: selected) {
                            c.toggleFitPicker(false)
                            fit.selectPreset(preset)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 170)

            // Custom MB bar
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accentTop)
                Text("Custom limit:")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.label2)
                TextField("e.g. 8", text: $customMBText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.label1)
                    .frame(width: 58)
                    .padding(.horizontal, 8).frame(height: 25)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    .onSubmit { applyCustomMB() }
                Text("MB")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.label3)
                Button { applyCustomMB() } label: {
                    Text("Fit")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 25)
                        .background(Capsule().fill(Theme.accentGradient))
                }
                .buttonStyle(PressableStyle())
                .disabled(Double(customMBText.trimmingCharacters(in: .whitespaces)) == nil)

                Spacer()

                // Quick custom chips for common strict caps
                ForEach([1.0, 4.0, 8.0, 15.0], id: \.self) { mb in
                    Button {
                        c.toggleFitPicker(false)
                        fit.selectCustomLimit(mb: mb)
                    } label: {
                        Text("\(Int(mb)) MB")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.label2)
                            .padding(.horizontal, 8).frame(height: 23)
                            .background(Capsule().fill(Color.white.opacity(0.07)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.7))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.top, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func categoryPill(_ category: FitCategory?, title: String) -> some View {
        let active = selectedCategory == category
        return Button {
            Feel.soft()
            withAnimation(Theme.Motion.select) { selectedCategory = category }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? .white : Theme.label2)
                .padding(.horizontal, 9).frame(height: 23)
                .background(Capsule().fill(active ? AnyShapeStyle(Theme.accent.opacity(0.32)) : AnyShapeStyle(Color.white.opacity(0.06))))
                .overlay(Capsule().strokeBorder(active ? Theme.accentTop.opacity(0.6) : Color.white.opacity(0.08), lineWidth: 0.7))
        }
        .buttonStyle(PressableStyle())
    }

    private func applyCustomMB() {
        let cleaned = customMBText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let val = Double(cleaned), val > 0 else { return }
        c.toggleFitPicker(false)
        fit.selectCustomLimit(mb: val)
    }

    // MARK: - Bottom Bar (Drag Out / Copy / Finder / Honest Message)

    private var bottomBar: some View {
        HStack(spacing: 8) {
            if case .tooLarge(let bestURL, _, let message) = fit.state {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.warning)
                    .lineLimit(2)
                Spacer(minLength: 6)
                if bestURL != nil {
                    dragOutChip(label: "Drag smallest")
                }
            } else if fit.outputURL != nil {
                dragOutChip(label: "Drag out to attach")

                Button {
                    fit.copyOutputToClipboard()
                    withAnimation(Theme.Motion.pop) { copiedFeedback = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        withAnimation(.easeOut(duration: 0.2)) { copiedFeedback = false }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(copiedFeedback ? "Copied" : "Copy file")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(copiedFeedback ? .white : Theme.label1)
                    .padding(.horizontal, 11).frame(height: 28)
                    .background(
                        Capsule().fill(
                            copiedFeedback
                                ? AnyShapeStyle(Theme.successGradient)
                                : AnyShapeStyle(Theme.cardGradient)
                        )
                    )
                    .overlay(Capsule().strokeBorder(Color.white.opacity(copiedFeedback ? 0.3 : 0.12), lineWidth: 0.8))
                }
                .buttonStyle(PressableStyle())

                IconActionButton(
                    symbol: "folder",
                    help: "Show fitted file in Finder",
                    tint: Theme.label2,
                    size: 28
                ) {
                    fit.revealOutputInFinder()
                }

                Spacer()

                Text("Original untouched · Saved to Shelf")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.label3)
            } else {
                Text("Original file is never overwritten · Output added to Shelf")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.label3)
                Spacer()
            }
        }
    }

    private func dragOutChip(label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 11, weight: .bold))
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).frame(height: 28)
        .background(Capsule().fill(Theme.accentGradient))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75))
        .shadow(color: Theme.accent.opacity(0.45), radius: 8)
        .onDrag { dragProvider() }
        .help("Drag straight out of the notch into Discord, Mail, Slack, or any browser")
    }

    private func dragProvider() -> NSItemProvider {
        guard let url = fit.outputURL ?? fit.sourceURL else { return NSItemProvider() }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }
}

private struct FitPresetChip: View {
    let preset: FitPreset
    let selected: Bool
    let isAuto: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(hex: preset.accentHex))
                    .frame(width: 6.5, height: 6.5)
                if isAuto {
                    Text("AUTO")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(selected ? .white.opacity(0.9) : Theme.accentTop)
                }
                Text(preset.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? .white : Theme.label1)
                Text(preset.shortLimit)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? .white.opacity(0.85) : Theme.label3)
            }
            .padding(.horizontal, 9.5)
            .frame(height: 27)
            .background(
                Capsule().fill(
                    selected
                        ? AnyShapeStyle(Theme.selectionGradient)
                        : AnyShapeStyle(hover ? Theme.cardHoverGradient : Theme.cardGradient)
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    selected
                        ? Theme.selection.opacity(0.95)
                        : Color.white.opacity(hover ? 0.2 : 0.09),
                    lineWidth: selected ? 1.3 : 0.8
                )
            )
            .shadow(color: selected ? Theme.selection.opacity(0.32) : .clear, radius: 7)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help("\(preset.name) — \(preset.subtitle) (\(preset.shortLimit))")
    }
}

private struct FitAppGridCell: View {
    let preset: FitPreset
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: preset.accentHex).opacity(0.2))
                    Image(systemName: preset.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hex: preset.accentHex))
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    Text(preset.subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.label3)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(preset.shortLimit)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? .white : Theme.accentTop)
                    .padding(.horizontal, 6.5).frame(height: 20)
                    .background(Capsule().fill(selected ? Theme.accent : Theme.accent.opacity(0.16)))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        selected
                            ? AnyShapeStyle(Theme.selectionGradient)
                            : (hover ? AnyShapeStyle(Theme.cardHoverGradient) : AnyShapeStyle(Theme.cardFill))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Theme.selection : Color.white.opacity(hover ? 0.18 : 0.07), lineWidth: selected ? 1.2 : 0.75)
            )
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

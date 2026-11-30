import SwiftUI

/// Collect mode's strip under the notch: the tray of things you've copied, in paste order.
/// Click a chip (or its "Next" button) to paste it next; hover to remove it.
struct TrayStripView: View {
    let notchHeight: CGFloat
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var settings: AppSettings
    @State private var pulse = false
    @State private var hoverDone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    if collect.tray.isEmpty {
                        Circle()
                            .fill(Theme.accent.opacity(pulse ? 0.3 : 0.1))
                            .frame(width: 17, height: 17)
                            .scaleEffect(pulse ? 1.25 : 0.85)
                        Circle().fill(Theme.accentTop).frame(width: 7.5, height: 7.5)
                            .shadow(color: Theme.accent, radius: pulse ? 7 : 2)
                    } else {
                        Circle().stroke(Color.white.opacity(0.12), lineWidth: 2.8)
                        Circle().trim(from: 0, to: max(0.06, progress))
                            .stroke(
                                collect.remaining == 0 ? AnyShapeStyle(Theme.success) : AnyShapeStyle(Theme.accentGradient),
                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        if collect.remaining == 0 {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .black))
                                .foregroundStyle(Theme.success)
                                .transition(.scale.combined(with: .opacity))
                        } else {
                            Text("\(collect.remaining)")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.label1)
                                .contentTransition(.numericText())
                        }
                    }
                }
                .frame(width: 19, height: 19)
                .animation(Theme.Motion.pop, value: progress)
                .onAppear {
                    guard !Theme.Motion.reduce else { return }
                    withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) { pulse = true }
                }

                Text(headline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(collect.needsAccessibility ? Theme.warning : Theme.label1)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(Theme.Motion.select, value: headline)

                if collect.isAuto && !collect.needsAccessibility {
                    Text("AUTO")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(Theme.accentTop)
                        .padding(.horizontal, 6.5).frame(height: 17)
                        .background(Capsule().fill(Theme.accent.opacity(0.2)))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.45), lineWidth: 0.75))
                        .help("Started automatically when you copied a few things in a row. Toggle in Settings.")
                }

                Spacer(minLength: 6)

                if collect.needsAccessibility {
                    Button {
                        Permissions.promptAccessibility()
                        Permissions.openAccessibilitySettings()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.open.fill").font(.system(size: 9.5, weight: .bold))
                            Text("Allow Accessibility").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .frame(height: 23)
                        .background(Capsule().fill(Theme.warning))
                    }
                    .buttonStyle(PressableStyle())
                }

                Button { collect.stop() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: collect.isAuto && collect.nextIndex == 0 ? "xmark" : "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(collect.isAuto && collect.nextIndex == 0 ? "Dismiss" : "Done")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.label1)
                    .padding(.horizontal, 10)
                    .frame(height: 23)
                    .background(Capsule().fill(hoverDone ? Color.white.opacity(0.18) : Theme.tabFill))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(hoverDone ? 0.2 : 0.1), lineWidth: 0.75))
                }
                .buttonStyle(PressableStyle())
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverDone = h } }
                .help(collect.isAuto ? "Stop collecting. ⌘V pastes your last copy as usual." : "Stop collecting and restore your previous clipboard.")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if collect.tray.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.accentTop.opacity(0.75))
                                Text("Copy anything with ⌘C — each copy queues here in paste order.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.label2)
                            }
                            .frame(height: 42)
                        }
                        ForEach(Array(collect.tray.enumerated()), id: \.element.id) { i, item in
                            TrayChip(
                                index: i + 1,
                                item: item,
                                image: item.kind == .image ? clipboard.image(for: item) : nil,
                                pasted: i < collect.nextIndex,
                                isNext: i == collect.nextIndex,
                                onPick: { collect.pasteNextFirst(item.id) },
                                onRemove: { withAnimation(Theme.Motion.pop) { collect.remove(item.id) } }
                            )
                            .id(item.id)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.65, anchor: .leading).combined(with: .opacity),
                                removal: .scale(scale: 0.8).combined(with: .opacity)
                            ))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(Theme.Motion.pop, value: collect.tray.map(\.id))
                    .animation(Theme.Motion.pop, value: collect.nextIndex)
                }
                .onChange(of: collect.tray.count) { _, _ in
                    if let last = collect.tray.last {
                        withAnimation(Theme.Motion.quint) { proxy.scrollTo(last.id, anchor: .trailing) }
                    }
                }
                .onChange(of: collect.nextIndex) { _, n in
                    guard collect.tray.indices.contains(n) else { return }
                    withAnimation(Theme.Motion.quint) { proxy.scrollTo(collect.tray[n].id, anchor: .center) }
                }
            }
        }
        .padding(.top, notchHeight + 10)
        .padding(.horizontal, 18)
    }

    private var progress: CGFloat {
        collect.tray.isEmpty ? 0 : CGFloat(collect.nextIndex) / CGFloat(collect.tray.count)
    }

    private var headline: String {
        if collect.needsAccessibility { return "Allow Accessibility so ⌘V can paste in order" }
        if collect.tray.isEmpty { return "Collecting copies…" }
        if collect.remaining == 0 { return collect.tray.count == 1 ? "Pasted" : "All \(collect.tray.count) pasted" }
        if collect.nextIndex == 0 {
            return collect.isAuto
                ? "\(collect.tray.count) queued · press ⌘V to paste in order"
                : "\(collect.tray.count) collected · each ⌘V pastes the next"
        }
        return "\(collect.remaining) left · next ⌘V pastes #\(collect.nextIndex + 1)"
    }
}

struct TrayChip: View {
    let index: Int
    let item: ClipItem
    let image: NSImage?
    let pasted: Bool
    let isNext: Bool
    var onPick: () -> Void = {}
    var onRemove: () -> Void = {}
    @State private var hovering = false
    /// A little hop the moment this item is pasted.
    @State private var hop = false
    /// The "next up" chip breathes gently so your eye locks onto it.
    @State private var breathe = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(
                    pasted
                        ? AnyShapeStyle(Theme.successGradient)
                        : (isNext ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.14)))
                )
                if pasted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("\(index)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 19, height: 19)
            .shadow(color: isNext ? Theme.accent.opacity(0.75) : .clear, radius: 6)

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 0.75))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if item.kind == .link {
                            Image(systemName: "link").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.selection)
                        }
                        Text(item.title)
                            .font(.system(size: 12, weight: isNext ? .semibold : .medium))
                            .foregroundStyle(pasted ? Theme.label3 : Theme.label1)
                            .strikethrough(pasted, color: Theme.label3.opacity(0.6))
                            .lineLimit(1)
                    }
                    if isNext {
                        Text("NEXT · ⌘V")
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(Theme.accentTop)
                    }
                }
                .frame(maxWidth: 152, alignment: .leading)
            }

            if hovering && !pasted {
                HStack(spacing: 4) {
                    if !isNext {
                        IconActionButton(
                            symbol: "arrow.uturn.left",
                            help: "Paste this one next",
                            tint: Theme.accentTop,
                            hoverFill: Theme.accent.opacity(0.32),
                            size: 19,
                            action: onPick
                        )
                    }
                    IconActionButton(
                        symbol: "xmark",
                        help: "Remove from tray",
                        tint: Theme.label2,
                        hoverFill: Theme.danger.opacity(0.85),
                        size: 19,
                        action: onRemove
                    )
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.leading, 9).padding(.trailing, hovering && !pasted ? 7 : 11)
        .frame(height: 42)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    pasted
                        ? AnyShapeStyle(Theme.success.opacity(0.12))
                        : (isNext ? AnyShapeStyle(Theme.selectionGradient) : AnyShapeStyle(Theme.cardGradient))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isNext
                        ? Theme.accent.opacity(0.9)
                        : (pasted ? Theme.success.opacity(0.35) : Color.white.opacity(hovering ? 0.2 : 0.08)),
                    lineWidth: isNext ? 1.5 : 1
                )
        )
        .shadow(color: Theme.accent.opacity(isNext ? (breathe ? 0.52 : 0.22) : 0), radius: breathe ? 12 : 6)
        .scaleEffect(isNext ? 1.03 : (hovering && !pasted ? 1.015 : 1))
        .offset(y: hop ? -7 : 0)
        .opacity(pasted ? 0.72 : 1)
        .onChange(of: pasted) { _, now in
            guard now else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { hop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { hop = false }
            }
        }
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) { breathe = true }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { h in withAnimation(Theme.Motion.select) { hovering = h } }
        .onTapGesture { if !pasted && !isNext { onPick() } }
        .help(pasted ? "Pasted" : (isNext ? "Pastes on the next ⌘V" : "Click to move to the front of the paste queue"))
        .animation(Theme.Motion.pop, value: isNext)
        .animation(Theme.Motion.pop, value: pasted)
    }
}

/// A smart-action button: icon + title in a luminous capsule. The primary action is filled.
struct ActionChip: View {
    let action: SmartAction
    var prominent = false
    var compact = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: action.symbol)
                .font(.system(size: compact ? 9.5 : 10.5, weight: .bold))
            Text(action.title)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(prominent ? Color.white : Theme.label1)
        .padding(.horizontal, compact ? 9 : 11)
        .frame(height: compact ? 24 : 28)
        .background(
            Capsule().fill(
                prominent
                    ? AnyShapeStyle(Theme.accentGradient)
                    : AnyShapeStyle(hover ? Theme.cardHoverGradient : Theme.cardGradient)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                Color.white.opacity(prominent ? (hover ? 0.38 : 0.24) : (hover ? 0.22 : 0.1)),
                lineWidth: 0.8
            )
        )
        .shadow(color: Theme.accent.opacity(prominent ? (hover ? 0.65 : 0.38) : 0), radius: hover ? 12 : 6, y: hover ? 2 : 0)
        .brightness(hover ? 0.06 : 0)
        .scaleEffect(hover ? 1.03 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
    }
}

/// Tactile button press physics with crisp spring rebound.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

/// Live-activity notch toast: "Copied", "Text grabbed", "Session saved", or a notice.
/// Features spring-in icon choreography, live hex color swatches, source-app kind badges,
/// single-shot confirmation shockwave, smart action chips, and hover-pausing countdown.
struct ToastView: View {
    let toast: ToastInfo?
    let notchHeight: CGFloat
    var isHovered: Bool = false
    var onAction: (SmartAction) -> Void = { _ in }
    var onHover: (Bool) -> Void = { _ in }
    var onTap: () -> Void = {}

    @State private var popped = false
    @State private var ringBurst = false
    @State private var iconPop = false
    /// 1 → 0 over the toast's lifetime: a luminous hairline that pauses on hover.
    @State private var life: CGFloat = 1

    private var warn: Bool { toast?.style == .warning }
    private var tint: Color {
        if let sw = toast?.swatch { return Color(nsColor: sw) }
        return warn ? Theme.warning : Theme.accentTop
    }

    var body: some View {
        HStack(spacing: 11) {
            leadingVisual
                .scaleEffect(iconPop ? 1 : 0.72)
                .rotationEffect(.degrees(iconPop ? 0 : -6))
                .opacity(iconPop ? 1 : 0)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(toast?.title ?? "Copied")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    if let badge = toast?.badge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .tracking(0.4)
                            .foregroundStyle(toast?.swatch != nil ? Color.white : Theme.accentTop)
                            .padding(.horizontal, 6)
                            .frame(height: 16)
                            .background(
                                Capsule().fill(
                                    toast?.swatch != nil
                                        ? Color(nsColor: toast!.swatch!).opacity(0.32)
                                        : Theme.accent.opacity(0.2)
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    toast?.swatch != nil
                                        ? Color(nsColor: toast!.swatch!).opacity(0.6)
                                        : Theme.accent.opacity(0.38),
                                    lineWidth: 0.65
                                )
                            )
                    }
                }
                Text(toast?.detail ?? "")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(Theme.label2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            if let acts = toast?.actions, !acts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(acts) { a in
                        Button { onAction(a) } label: { ActionChip(action: a, prominent: a.id == acts.first?.id) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .transition(.scale(scale: 0.82, anchor: .trailing).combined(with: .opacity))
            } else {
                confirmationOrb
            }
        }
        .padding(.top, notchHeight + 8)
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 2.5)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.15), tint.opacity(isHovered ? 0.9 : 0.7), Color.white.opacity(0.85)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 2.5)
                    .shadow(color: tint.opacity(0.65), radius: 4)
                    .scaleEffect(x: isHovered ? 1 : max(0.001, life), anchor: .leading)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 6)
        }
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .onTapGesture { onTap() }
        .onAppear { start() }
        .onChange(of: toast?.id) { _, _ in start() }
        .onChange(of: isHovered) { _, hovering in
            if hovering {
                withAnimation(.easeOut(duration: 0.2)) { life = 1 }
            } else {
                withAnimation(.linear(duration: 1.2)) { life = 0 }
            }
        }
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if let swatch = toast?.swatch {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: swatch))
                .frame(width: 32, height: 32)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.2)
                )
                .shadow(color: Color(nsColor: swatch).opacity(0.65), radius: 10, y: 2)
        } else if let img = toast?.image {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 15, height: 15)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Color.black, lineWidth: 1.2))
                        .offset(x: 3, y: 3)
                }
            }
        } else if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                if let kind = toast?.kindSymbol {
                    Image(systemName: kind)
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 15, height: 15)
                        .background(Circle().fill(Theme.accent))
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
                        .offset(x: 3, y: 3)
                }
            }
        } else {
            Image(systemName: toast?.symbol ?? "doc.on.doc.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(warn ? Theme.warning : Theme.accentTop)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [(warn ? Theme.warning : Theme.accent).opacity(0.26), (warn ? Theme.warning : Theme.accent).opacity(0.1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder((warn ? Theme.warning : Theme.accent).opacity(0.35), lineWidth: 0.8)
                )
        }
    }

    private var confirmationOrb: some View {
        let color = warn ? Theme.warning : Theme.success
        return ZStack {
            Circle()
                .stroke(color.opacity(ringBurst ? 0 : 0.75), lineWidth: 1.8)
                .frame(width: 22, height: 22)
                .scaleEffect(ringBurst ? 2.1 : 0.7)
            Image(systemName: warn ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.45), radius: 6)
                .scaleEffect(popped ? 1 : 0.5)
                .opacity(popped ? 1 : 0)
        }
        .frame(width: 24, height: 24)
    }

    private func start() {
        popped = false
        iconPop = false
        ringBurst = false
        life = 1

        withAnimation(Theme.Motion.pop.delay(0.03)) { iconPop = true }
        withAnimation(Theme.Motion.pop.delay(0.1)) { popped = true }
        if !Theme.Motion.reduce {
            withAnimation(.easeOut(duration: 0.62).delay(0.12)) { ringBurst = true }
        }
        let duration = max(0.35, (toast?.duration ?? 1.5) - 0.18)
        withAnimation(.linear(duration: duration).delay(0.18)) { life = 0 }
    }
}

/// Shown while files are dragged over the notch. Splits cleanly into "Hold on Shelf" (left)
/// and "Drop to Fit" (right) when Fit is enabled.
struct ShelfDropView: View {
    let message: String?
    let notchHeight: CGFloat
    var fitEnabled: Bool = true
    var hoverFit: Bool = false
    var fitPreset: FitPreset = .defaultPreset
    @State private var bounce = false
    @State private var ripple = false

    var body: some View {
        let done = message != nil
        Group {
            if done || !fitEnabled {
                singleBay(done: done)
            } else {
                HStack(spacing: 10) {
                    dropBay(
                        active: !hoverFit,
                        accent: Theme.accent,
                        symbol: "tray.and.arrow.down.fill",
                        title: "Hold on Shelf",
                        subtitle: "Keep ready to drag out"
                    )
                    dropBay(
                        active: hoverFit,
                        accent: Color(hex: fitPreset.accentHex),
                        symbol: "arrow.down.right.and.arrow.up.left",
                        title: "Drop to Fit",
                        subtitle: "\(fitPreset.name) · \(fitPreset.shortLimit)"
                    )
                }
            }
        }
        .padding(.top, notchHeight + 10)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .animation(Theme.Motion.pop, value: done)
        .animation(Theme.Motion.select, value: hoverFit)
        .onChange(of: done) { _, now in
            guard now else { return }
            Feel.engage()
            ripple = false
            withAnimation(.easeOut(duration: 0.68)) { ripple = true }
        }
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { bounce = true }
        }
    }

    private func dropBay(active: Bool, accent: Color, symbol: String, title: String, subtitle: String) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: active ? 2 : 1.25, dash: active ? [7, 4] : [5, 5]))
            .foregroundStyle(
                active
                    ? AnyShapeStyle(LinearGradient(colors: [Theme.accentTop, accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    : AnyShapeStyle(Color.white.opacity(0.18))
            )
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(active ? 0.24 : 0.06), accent.opacity(active ? 0.05 : 0.01)],
                            center: .center,
                            startRadius: 2,
                            endRadius: 140
                        )
                    )
            )
            .overlay(
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(active ? Theme.accentTop : Theme.label2)
                        .shadow(color: active ? accent.opacity(0.6) : .clear, radius: 8)
                        .offset(y: active && bounce ? 3 : 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(active ? Theme.label1 : Theme.label2)
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(active ? Theme.label2 : Theme.label3)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 12)
            )
            .scaleEffect(active ? 1.015 : 0.985)
            .opacity(active ? 1 : 0.72)
    }

    private func singleBay(done: Bool) -> some View {
        let color = done ? Theme.success : Theme.accent
        return RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: done ? [] : [7, 5]))
            .foregroundStyle(
                done
                    ? AnyShapeStyle(Theme.success)
                    : AnyShapeStyle(LinearGradient(colors: [Theme.accentTop, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [color.opacity(done ? 0.16 : 0.18), color.opacity(0.04)],
                            center: .center,
                            startRadius: 4,
                            endRadius: 220
                        )
                    )
            )
            .overlay(
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .stroke(Theme.success, lineWidth: 2)
                            .frame(width: 28, height: 28)
                            .scaleEffect(ripple ? 3.4 : 0.6)
                            .opacity(ripple ? 0 : (done ? 0.9 : 0))
                        Circle()
                            .stroke(Theme.success.opacity(0.5), lineWidth: 1.5)
                            .frame(width: 28, height: 28)
                            .scaleEffect(ripple ? 2.2 : 0.6)
                            .opacity(ripple ? 0 : (done ? 0.7 : 0))
                        Image(systemName: done ? "checkmark.circle.fill" : "tray.and.arrow.down.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(done ? Theme.success : Theme.accentTop)
                            .shadow(color: color.opacity(0.55), radius: 8)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(y: done || !bounce ? 0 : 4)
                            .scaleEffect(done ? 1.15 : 1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message ?? "Drop files onto the notch")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                        Text(done ? "Ready to drag out anytime" : "Hold keeps them ready to drag into any app")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.label2)
                    }
                }
            )
    }
}

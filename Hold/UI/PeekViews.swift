import SwiftUI

/// Collect mode's Dynamic Island strip under the notch: pure black hardware shell,
/// crisp monochrome progress gauge, and tactile pure-white "NEXT · ⌘V" chip focus.
struct TrayStripView: View {
    let notchHeight: CGFloat
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var settings: AppSettings
    @State private var pulse = false
    @State private var hoverDone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    if collect.tray.isEmpty {
                        Circle()
                            .fill(Color.white.opacity(pulse ? 0.24 : 0.08))
                            .frame(width: 16, height: 16)
                            .scaleEffect(pulse ? 1.2 : 0.85)
                        Circle().fill(Color.white).frame(width: 6.5, height: 6.5)
                    } else {
                        Circle().stroke(Color.white.opacity(0.14), lineWidth: 2.2)
                        Circle().trim(from: 0, to: max(0.06, progress))
                            .stroke(
                                collect.remaining == 0 ? Theme.success : Color.white,
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        if collect.remaining == 0 {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.success)
                                .transition(.scale.combined(with: .opacity))
                        } else {
                            Text("\(collect.remaining)")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.label1)
                                .contentTransition(.numericText())
                        }
                    }
                }
                .frame(width: 18, height: 18)
                .animation(Theme.Motion.pop, value: progress)
                .onAppear {
                    guard !Theme.Motion.reduce else { return }
                    withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) { pulse = true }
                }

                Text(headline)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(collect.needsAccessibility ? Theme.warning : Theme.label1)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(Theme.Motion.select, value: headline)

                if collect.isAuto && !collect.needsAccessibility {
                    Text("AUTO")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(Theme.label1)
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(Theme.surface2))
                        .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                        .help("Started automatically when you copied a few things in a row. Toggle in Settings.")
                }

                Spacer(minLength: 6)

                if collect.needsAccessibility {
                    Button {
                        Permissions.requestAndOpenAccessibility()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.open.fill").font(.system(size: 9, weight: .bold))
                            Text("Allow Accessibility").font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.warning))
                    }
                    .buttonStyle(PressableStyle())
                }

                Button { collect.stop() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: collect.isAuto && collect.nextIndex == 0 ? "xmark" : "checkmark")
                            .font(.system(size: 9, weight: .bold))
                        Text(collect.isAuto && collect.nextIndex == 0 ? "Dismiss" : "Done")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(hoverDone ? Theme.primaryLabel : Theme.label1)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Capsule().fill(hoverDone ? Theme.primaryFill : Theme.surface2))
                    .overlay(Capsule().strokeBorder(hoverDone ? Color.white : Theme.hairlineHover, lineWidth: 0.6))
                }
                .buttonStyle(PressableStyle())
                .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hoverDone = h } }
                .help(collect.isAuto ? "Stop collecting. ⌘V pastes your last copy as usual." : "Stop collecting and restore your previous clipboard.")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        if collect.tray.isEmpty {
                            HStack(spacing: 7) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.label2)
                                Text("Copy anything with ⌘C — each copy queues here in paste order.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.label2)
                            }
                            .frame(height: 40)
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
                                insertion: .scale(scale: 0.72, anchor: .leading).combined(with: .opacity),
                                removal: .scale(scale: 0.85).combined(with: .opacity)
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
        .padding(.top, notchHeight + 9)
        .padding(.horizontal, 16)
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
    @State private var hop = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().fill(
                    pasted
                        ? Theme.success
                        : (isNext ? Theme.primaryFill : Theme.surface3)
                )
                if pasted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("\(index)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isNext ? Theme.primaryLabel : Theme.label1)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 18, height: 18)

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.6))
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if item.kind == .link {
                            Image(systemName: "link").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.systemBlue)
                        }
                        Text(item.title)
                            .font(.system(size: 11.5, weight: isNext ? .semibold : .medium))
                            .foregroundStyle(pasted ? Theme.label3 : Theme.label1)
                            .strikethrough(pasted, color: Theme.label3.opacity(0.6))
                            .lineLimit(1)
                    }
                    if isNext {
                        Text("NEXT · ⌘V")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(Theme.label2)
                    }
                }
                .frame(maxWidth: 148, alignment: .leading)
            }

            if hovering && !pasted {
                HStack(spacing: 4) {
                    if !isNext {
                        IconActionButton(
                            symbol: "arrow.uturn.left",
                            help: "Paste this one next",
                            tint: Theme.label1,
                            hoverFill: Theme.surface3,
                            size: 18,
                            action: onPick
                        )
                    }
                    IconActionButton(
                        symbol: "xmark",
                        help: "Remove from tray",
                        tint: Theme.label2,
                        hoverFill: Theme.danger,
                        size: 18,
                        action: onRemove
                    )
                }
                .transition(.scale(scale: 0.65).combined(with: .opacity))
            }
        }
        .padding(.leading, 8).padding(.trailing, hovering && !pasted ? 6 : 10)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    pasted
                        ? Theme.success.opacity(0.10)
                        : (isNext ? Theme.surface2 : Theme.surface1)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isNext
                        ? Color.white.opacity(0.84)
                        : (pasted ? Theme.success.opacity(0.32) : (hovering ? Theme.hairlineHover : Theme.hairline)),
                    lineWidth: isNext ? 1.25 : 0.7
                )
        )
        .offset(y: hop ? -5 : 0)
        .opacity(pasted ? 0.68 : 1)
        .onChange(of: pasted) { _, now in
            guard now else { return }
            withAnimation(.spring(response: 0.16, dampingFraction: 0.58)) { hop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.65)) { hop = false }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { h in withAnimation(Theme.Motion.select) { hovering = h } }
        .onTapGesture { if !pasted && !isNext { onPick() } }
        .help(pasted ? "Pasted" : (isNext ? "Pastes on the next ⌘V" : "Click to move to the front of the paste queue"))
        .animation(Theme.Motion.pop, value: isNext)
        .animation(Theme.Motion.pop, value: pasted)
    }
}

/// Tactile monochrome smart-action pill. Prominent = pure crisp white with pitch-black ink.
struct ActionChip: View {
    let action: SmartAction
    var prominent = false
    var compact = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: 4.5) {
            Image(systemName: action.symbol)
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
            Text(action.title)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(prominent ? Theme.primaryLabel : Theme.label1)
        .padding(.horizontal, compact ? 8.5 : 10.5)
        .frame(height: compact ? 23 : 27)
        .background(
            Capsule().fill(
                prominent
                    ? (hover ? Color.white.opacity(0.92) : Theme.primaryFill)
                    : (hover ? Theme.surface3 : Theme.surface2)
            )
        )
        .overlay(
            Capsule().strokeBorder(
                prominent ? Color.white : (hover ? Theme.hairlineHover : Theme.hairline),
                lineWidth: 0.6
            )
        )
        .scaleEffect(hover ? 1.02 : 1)
        .onHover { h in withAnimation(.easeOut(duration: 0.11)) { hover = h } }
    }
}

/// Tactile button press physics with crisp Apple spring rebound.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.16, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// Live-activity Dynamic Island notch toast: pure black housing, crisp content, monochrome chips,
/// clean confirmation orb, and a razor-thin hover-pausing countdown hairline.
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
    @State private var life: CGFloat = 1

    private var warn: Bool { toast?.style == .warning }
    private var barTint: Color {
        if let sw = toast?.swatch { return Color(nsColor: sw) }
        return warn ? Theme.warning : Color.white
    }

    var body: some View {
        HStack(spacing: 10) {
            leadingVisual
                .scaleEffect(iconPop ? 1 : 0.78)
                .opacity(iconPop ? 1 : 0)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5.5) {
                    Text(toast?.title ?? "Copied")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .lineLimit(1)
                    if let badge = toast?.badge {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(0.4)
                            .foregroundStyle(Theme.label1)
                            .padding(.horizontal, 5.5)
                            .frame(height: 15)
                            .background(Capsule().fill(Theme.surface2))
                            .overlay(Capsule().strokeBorder(Theme.hairlineHover, lineWidth: 0.6))
                    }
                }
                Text(toast?.detail ?? "")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.label2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            if let acts = toast?.actions, !acts.isEmpty {
                HStack(spacing: 5.5) {
                    ForEach(acts) { a in
                        Button { onAction(a) } label: { ActionChip(action: a, prominent: a.id == acts.first?.id) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .transition(.scale(scale: 0.86, anchor: .trailing).combined(with: .opacity))
            } else {
                confirmationOrb
            }
        }
        .padding(.top, notchHeight + 7)
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 1.75)
                Capsule()
                    .fill(barTint.opacity(isHovered ? 0.88 : 0.52))
                    .frame(height: 1.75)
                    .scaleEffect(x: isHovered ? 1 : max(0.001, life), anchor: .leading)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 5.5)
        }
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .onTapGesture { onTap() }
        .onAppear { start() }
        .onChange(of: toast?.id) { _, _ in start() }
        .onChange(of: isHovered) { _, hovering in
            if hovering {
                withAnimation(.easeOut(duration: 0.18)) { life = 1 }
            } else {
                withAnimation(.linear(duration: 1.2)) { life = 0 }
            }
        }
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if let swatch = toast?.swatch {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: swatch))
                .frame(width: 30, height: 30)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9)
                )
        } else if let img = toast?.image {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Theme.hairlineHover, lineWidth: 0.75)
                    )
                if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 14, height: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.black, lineWidth: 1))
                        .offset(x: 2.5, y: 2.5)
                }
            }
        } else if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 28, height: 28)
                if let kind = toast?.kindSymbol {
                    Image(systemName: kind)
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(Theme.primaryLabel)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(Theme.primaryFill))
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.3))
                        .offset(x: 3, y: 3)
                }
            }
        } else {
            Image(systemName: toast?.symbol ?? "doc.on.doc")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(warn ? Theme.warning : Theme.label1)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(warn ? Theme.warning.opacity(0.14) : Theme.surface2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(warn ? Theme.warning.opacity(0.32) : Theme.hairline, lineWidth: 0.7)
                )
        }
    }

    private var confirmationOrb: some View {
        let color = warn ? Theme.warning : Theme.success
        return ZStack {
            Circle()
                .stroke(color.opacity(ringBurst ? 0 : 0.6), lineWidth: 1.5)
                .frame(width: 20, height: 20)
                .scaleEffect(ringBurst ? 1.9 : 0.75)
            Image(systemName: warn ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(color)
                .scaleEffect(popped ? 1 : 0.6)
                .opacity(popped ? 1 : 0)
        }
        .frame(width: 22, height: 22)
    }

    private func start() {
        popped = false
        iconPop = false
        ringBurst = false
        life = 1

        withAnimation(Theme.Motion.pop.delay(0.02)) { iconPop = true }
        withAnimation(Theme.Motion.pop.delay(0.08)) { popped = true }
        if !Theme.Motion.reduce {
            withAnimation(.easeOut(duration: 0.55).delay(0.10)) { ringBurst = true }
        }
        let duration = max(0.35, (toast?.duration ?? 1.5) - 0.16)
        withAnimation(.linear(duration: duration).delay(0.16)) { life = 0 }
    }
}

/// Shown while files are dragged over the notch: two crisp matte hardware drop bays
/// ("Hold on Shelf" left, "Drop to Fit" right) with razor-sharp white active lock-on.
struct ShelfDropView: View {
    let message: String?
    let notchHeight: CGFloat
    var fitEnabled: Bool = true
    var hoverFit: Bool = false
    @State private var bounce = false
    @State private var ripple = false

    var body: some View {
        let done = message != nil
        Group {
            if done || !fitEnabled {
                singleBay(done: done)
            } else {
                HStack(spacing: 8) {
                    dropBay(
                        active: !hoverFit,
                        symbol: "tray.and.arrow.down.fill",
                        title: "Hold on Shelf",
                        subtitle: "Keep ready to drag out"
                    )
                    dropBay(
                        active: hoverFit,
                        symbol: "arrow.down.right.and.arrow.up.left",
                        title: "Drop to Fit",
                        subtitle: "Choose an app limit"
                    )
                }
            }
        }
        .padding(.top, notchHeight + 9)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .animation(Theme.Motion.pop, value: done)
        .animation(Theme.Motion.select, value: hoverFit)
        .onChange(of: done) { _, now in
            guard now else { return }
            Feel.engage()
            ripple = false
            withAnimation(.easeOut(duration: 0.6)) { ripple = true }
        }
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { bounce = true }
        }
    }

    private func dropBay(active: Bool, symbol: String, title: String, subtitle: String) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: active ? 1.5 : 1, dash: active ? [] : [5, 4]))
            .foregroundStyle(active ? Color.white.opacity(0.88) : Color.white.opacity(0.18))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? Theme.surface2 : Theme.surface1)
            )
            .overlay(
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? Theme.primaryFill : Theme.surface2)
                        Image(systemName: symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(active ? Theme.primaryLabel : Theme.label2)
                            .offset(y: active && bounce ? 2 : 0)
                    }
                    .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(active ? Theme.label1 : Theme.label2)
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(active ? Theme.label2 : Theme.label3)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 11)
            )
            .scaleEffect(active ? 1.01 : 0.99)
            .opacity(active ? 1 : 0.72)
    }

    private func singleBay(done: Bool) -> some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: done ? [] : [6, 5]))
            .foregroundStyle(done ? Theme.success : Color.white.opacity(0.55))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(done ? Theme.success.opacity(0.10) : Theme.surface1)
            )
            .overlay(
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .stroke(Theme.success, lineWidth: 1.6)
                            .frame(width: 26, height: 26)
                            .scaleEffect(ripple ? 2.8 : 0.65)
                            .opacity(ripple ? 0 : (done ? 0.8 : 0))
                        Image(systemName: done ? "checkmark.circle.fill" : "tray.and.arrow.down.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(done ? Theme.success : Color.white)
                            .contentTransition(.symbolEffect(.replace))
                            .offset(y: done || !bounce ? 0 : 3)
                            .scaleEffect(done ? 1.1 : 1)
                    }
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(message ?? "Drop files onto the notch")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.label1)
                        Text(done ? "Ready to drag out anytime" : "Hold keeps them ready to drag into any app")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.label2)
                    }
                }
            )
    }
}

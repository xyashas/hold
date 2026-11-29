import SwiftUI

/// Collect mode's strip under the notch: the tray of things you've copied, in paste order.
/// Click a chip to paste it next; hover one to remove it.
struct TrayStripView: View {
    let notchHeight: CGFloat
    @EnvironmentObject var collect: CollectController
    @EnvironmentObject var clipboard: ClipboardStore
    @EnvironmentObject var settings: AppSettings
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    if collect.tray.isEmpty {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                            .shadow(color: Theme.accent, radius: pulse ? 7 : 1)
                    } else {
                        Circle().stroke(Color.white.opacity(0.14), lineWidth: 3)
                        Circle().trim(from: 0, to: progress)
                            .stroke(collect.remaining == 0 ? Theme.success : Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if collect.remaining == 0 {
                            Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Theme.success)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
                .frame(width: 17, height: 17)
                .animation(Theme.Motion.pop, value: progress)
                .onAppear {
                    guard !Theme.Motion.reduce else { return }
                    withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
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
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(Theme.accent.opacity(0.18)))
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.45), lineWidth: 0.75))
                        .help("Started because you copied a few things in a row. You can turn this off in Settings.")
                }
                Spacer(minLength: 6)
                Button { collect.stop() } label: {
                    Text(collect.isAuto && collect.nextIndex == 0 ? "Not now" : "Done")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.tabFill))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75))
                }
                .buttonStyle(PressableStyle())
                .help(collect.isAuto ? "Stop collecting. ⌘V pastes your last copy as usual." : "Stop collecting and put your clipboard back.")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if collect.tray.isEmpty {
                            Text("Copy anything. Each copy lands here, in order.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.label3)
                                .frame(height: 38)
                        }
                        ForEach(Array(collect.tray.enumerated()), id: \.element.id) { i, item in
                            TrayChip(index: i + 1, item: item,
                                     image: item.kind == .image ? clipboard.image(for: item) : nil,
                                     pasted: i < collect.nextIndex, isNext: i == collect.nextIndex,
                                     onPick: { collect.pasteNextFirst(item.id) },
                                     onRemove: { withAnimation(Theme.Motion.pop) { collect.remove(item.id) } })
                                .id(item.id)
                                .transition(.asymmetric(insertion: .scale(scale: 0.6, anchor: .leading).combined(with: .opacity),
                                                        removal: .scale(scale: 0.8).combined(with: .opacity)))
                        }
                    }
                    .padding(.vertical, 2)
                    .animation(Theme.Motion.pop, value: collect.tray.map(\.id))
                    .animation(Theme.Motion.pop, value: collect.nextIndex)
                }
                .onChange(of: collect.tray.count) { _, _ in
                    if let last = collect.tray.last { withAnimation(Theme.Motion.quint) { proxy.scrollTo(last.id, anchor: .trailing) } }
                }
                .onChange(of: collect.nextIndex) { _, n in
                    guard collect.tray.indices.contains(n) else { return }
                    withAnimation(Theme.Motion.quint) { proxy.scrollTo(collect.tray[n].id, anchor: .center) }
                }
            }
        }
        .padding(.top, notchHeight + 9)
        .padding(.horizontal, 18)
    }

    private var progress: CGFloat {
        collect.tray.isEmpty ? 0 : CGFloat(collect.nextIndex) / CGFloat(collect.tray.count)
    }

    private var headline: String {
        if collect.needsAccessibility { return "Allow Accessibility so ⌘V can paste in order" }
        if collect.tray.isEmpty { return "Collecting" }
        if collect.remaining == 0 { return collect.tray.count == 1 ? "Pasted" : "All \(collect.tray.count) pasted" }
        if collect.nextIndex == 0 {
            return collect.isAuto ? "Collected \(collect.tray.count) · ⌘V pastes them in order"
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
    /// The "next up" chip breathes so your eye finds it.
    @State private var breathe = false

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(pasted ? Theme.success : (isNext ? Theme.accent : Color.white.opacity(0.14)))
                if pasted {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("\(index)").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 18, height: 18)
            .shadow(color: isNext ? Theme.accent.opacity(0.7) : .clear, radius: 6)

            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                if item.kind == .link {
                    Image(systemName: "link").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.selection)
                }
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(pasted ? Theme.label3 : Theme.label1)
                    .strikethrough(pasted, color: Theme.label3.opacity(0.6))
                    .lineLimit(1)
                    .frame(maxWidth: 140, alignment: .leading)
            }

            if hovering && !pasted {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(Theme.label2)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(PressableStyle())
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                .help("Remove from the tray")
            }
        }
        .padding(.leading, 8).padding(.trailing, hovering && !pasted ? 6 : 11)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(pasted ? AnyShapeStyle(Theme.success.opacity(0.12)) : AnyShapeStyle(Theme.cardGradient)))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isNext ? Theme.accent : Color.white.opacity(hovering ? 0.16 : 0.07), lineWidth: isNext ? 1.5 : 1)
        )
        .shadow(color: Theme.accent.opacity(isNext ? (breathe ? 0.55 : 0.2) : 0), radius: breathe ? 12 : 6)
        .scaleEffect(isNext ? 1.04 : (hovering && !pasted ? 1.02 : 1))
        .offset(y: hop ? -6 : 0)
        .opacity(pasted ? 0.7 : 1)
        .onChange(of: pasted) { _, now in
            guard now else { return }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { hop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { hop = false }
            }
        }
        .onAppear {
            guard !Theme.Motion.reduce else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { breathe = true }
        }
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { h in withAnimation(Theme.Motion.select) { hovering = h } }
        .onTapGesture { if !pasted && !isNext { onPick() } }
        .help(pasted ? "Pasted" : (isNext ? "Pastes on the next ⌘V" : "Click to paste this one next"))
        .animation(Theme.Motion.pop, value: isNext)
        .animation(Theme.Motion.pop, value: pasted)
    }
}

/// A smart-action button: icon + title in a capsule. The first one is filled.
struct ActionChip: View {
    let action: SmartAction
    var prominent = false
    var compact = false
    @State private var hover = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: action.symbol).font(.system(size: compact ? 9.5 : 10.5, weight: .bold))
            Text(action.title).font(.system(size: compact ? 11 : 11.5, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(prominent ? Color.white : Theme.label1)
        .padding(.horizontal, compact ? 8 : 10)
        .frame(height: compact ? 22 : 26)
        .background(Capsule().fill(prominent ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(hover ? 0.16 : 0.1))))
        .overlay(Capsule().strokeBorder(Color.white.opacity(prominent ? 0.25 : 0.1), lineWidth: 0.75))
        .shadow(color: Theme.accent.opacity(prominent ? (hover ? 0.6 : 0.35) : 0), radius: hover ? 10 : 6)
        .brightness(hover ? 0.06 : 0)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

/// Buttons that dip slightly while pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Live-activity toast: "Copied", "Text grabbed", or a short notice.
struct ToastView: View {
    let toast: ToastInfo?
    let notchHeight: CGFloat
    var onAction: (SmartAction) -> Void = { _ in }
    var onHover: (Bool) -> Void = { _ in }
    @State private var popped = false
    /// 1 → 0 over the toast's lifetime: a hairline that quietly runs out.
    @State private var life: CGFloat = 1

    private var warn: Bool { toast?.style == .warning }

    var body: some View {
        HStack(spacing: 10) {
            if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            } else {
                Image(systemName: toast?.symbol ?? "doc.on.doc.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(warn ? Theme.warning : Theme.accentTop)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill((warn ? Theme.warning : Theme.accent).opacity(0.16)))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(toast?.title ?? "Copied").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.label1)
                Text(toast?.detail ?? "").font(.system(size: 11.5)).foregroundStyle(Theme.label2)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 6)
            if let img = toast?.image {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
            }
            if let acts = toast?.actions, !acts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(acts) { a in
                        Button { onAction(a) } label: { ActionChip(action: a, prominent: a.id == acts.first?.id) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
            }
            if let badge = toast?.badge {
                Text(badge)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.label2)
                    .padding(.horizontal, 7).frame(height: 18)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            if toast?.actions.isEmpty ?? true {
                Image(systemName: warn ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(warn ? Theme.warning : Theme.success)
                    .scaleEffect(popped ? 1 : 0.6)
                    .opacity(popped ? 1 : 0)
            }
        }
        .padding(.top, notchHeight + 7)
        .padding(.horizontal, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            Capsule()
                .fill(LinearGradient(colors: [(warn ? Theme.warning : Theme.accentTop).opacity(0.0),
                                              (warn ? Theme.warning : Theme.accentTop).opacity(0.55)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 2)
                .scaleEffect(x: life, anchor: .leading)
                .padding(.horizontal, 26)
                .padding(.bottom, 5)
        }
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .onAppear { start() }
        .onChange(of: toast?.id) { _, _ in start() }
    }

    private func start() {
        popped = false
        life = 1
        withAnimation(Theme.Motion.pop.delay(0.12)) { popped = true }
        withAnimation(.linear(duration: max(0.3, (toast?.duration ?? 1.3) - 0.2)).delay(0.2)) { life = 0 }
    }
}

/// Shown while files are dragged over the notch.
struct ShelfDropView: View {
    let message: String?
    let notchHeight: CGFloat
    @State private var bounce = false
    @State private var ripple = false

    var body: some View {
        let done = message != nil
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: done ? [] : [6, 5]))
            .foregroundStyle(done ? Theme.success : Theme.accent)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent.opacity(done ? 0.06 : 0.10)))
            .overlay(
                HStack(spacing: 10) {
                    Image(systemName: done ? "checkmark.circle.fill" : "tray.and.arrow.down.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(done ? Theme.success : Theme.accent)
                        .contentTransition(.symbolEffect(.replace))
                        .offset(y: done || !bounce ? 0 : 4)
                        .scaleEffect(done ? 1.15 : 1)
                        .background {
                            Circle()
                                .stroke(Theme.success, lineWidth: 2)
                                .frame(width: 26, height: 26)
                                .scaleEffect(ripple ? 3.2 : 0.6)
                                .opacity(ripple ? 0 : (done ? 0.9 : 0))
                        }
                    Text(message ?? "Drop to hold")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                }
            )
            .padding(.top, notchHeight + 10)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .animation(Theme.Motion.pop, value: done)
            .onChange(of: done) { _, now in
                guard now else { return }
                ripple = false
                withAnimation(.easeOut(duration: 0.65)) { ripple = true }
            }
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { bounce = true }
            }
    }
}

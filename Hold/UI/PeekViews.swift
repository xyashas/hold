import SwiftUI

/// Collect mode's strip under the notch: the tray of things you've copied, in paste order.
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
                    }
                }
                .frame(width: 17, height: 17)
                .animation(Theme.Motion.pop, value: progress)
                .onAppear { withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true } }
                Text(headline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(collect.needsAccessibility ? Theme.warning : Theme.label1)
                    .lineLimit(1)
                Spacer()
                Button { collect.stop() } label: {
                    Text("Done")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.tabFill))
                }
                .buttonStyle(.plain)
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if collect.tray.isEmpty {
                            Text("Copy anything. Each copy lands here.")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.label3)
                                .frame(height: 38)
                        }
                        ForEach(Array(collect.tray.enumerated()), id: \.element.id) { i, item in
                            TrayChip(index: i + 1, item: item,
                                     image: item.kind == .image ? clipboard.image(for: item) : nil,
                                     pasted: i < collect.nextIndex, isNext: i == collect.nextIndex)
                                .id(item.id)
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }
                    }
                    .animation(Theme.Motion.pop, value: collect.tray.count)
                    .animation(Theme.Motion.pop, value: collect.nextIndex)
                }
                .onChange(of: collect.tray.count) { _, _ in
                    if let last = collect.tray.last { withAnimation { proxy.scrollTo(last.id, anchor: .trailing) } }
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
        if collect.remaining == 0 { return "All pasted" }
        return "\(collect.remaining) to paste · each ⌘V pastes the next"
    }
}

struct TrayChip: View {
    let index: Int
    let item: ClipItem
    let image: NSImage?
    let pasted: Bool
    let isNext: Bool

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(pasted ? Theme.success : (isNext ? Theme.accent : Color.white.opacity(0.14)))
                if pasted {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                } else {
                    Text("\(index)").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
            }
            .frame(width: 18, height: 18)

            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(pasted ? Theme.label3 : Theme.label1)
                    .lineLimit(1)
                    .frame(maxWidth: 140, alignment: .leading)
            }
        }
        .padding(.leading, 8).padding(.trailing, 11)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pasted ? AnyShapeStyle(Theme.success.opacity(0.14)) : AnyShapeStyle(Theme.cardGradient)))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isNext ? Theme.accent : Color.white.opacity(0.07), lineWidth: isNext ? 1.5 : 1)
        )
    }
}

/// "Copied" live-activity toast.
struct ToastView: View {
    let toast: ToastInfo?
    let notchHeight: CGFloat
    @State private var popped = false

    var body: some View {
        HStack(spacing: 10) {
            if let icon = AppIcons.icon(bundleID: toast?.bundleID) {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            } else {
                Image(systemName: toast?.symbol ?? "doc.on.doc.fill")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 24, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(toast?.title ?? "Copied").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.label1)
                Text(toast?.detail ?? "").font(.system(size: 11.5)).foregroundStyle(Theme.label2).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let img = toast?.image {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
            }
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Theme.success)
                .scaleEffect(popped ? 1 : 0.7)
                .opacity(popped ? 1 : 0)
        }
        .padding(.top, notchHeight + 7)
        .padding(.horizontal, 18)
        .onAppear { withAnimation(Theme.Motion.pop.delay(0.15)) { popped = true } }
        .onChange(of: toast?.id) { _, _ in
            popped = false
            withAnimation(Theme.Motion.pop.delay(0.05)) { popped = true }
        }
    }
}

/// Shown while files are dragged over the notch.
struct ShelfDropView: View {
    let message: String?
    let notchHeight: CGFloat
    @State private var bounce = false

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
                        .offset(y: done || !bounce ? 0 : 4)
                        .scaleEffect(done ? 1.15 : 1)
                    Text(message ?? "Drop to hold")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.label1)
                }
            )
            .padding(.top, notchHeight + 10)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .animation(Theme.Motion.pop, value: done)
            .onAppear {
                guard !Theme.Motion.reduce else { return }
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { bounce = true }
            }
    }
}

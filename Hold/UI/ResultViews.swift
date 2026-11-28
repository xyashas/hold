import SwiftUI

struct WindowCard: View {
    let window: WindowInfo
    let thumbnail: NSImage?
    let icon: NSImage
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.cardFill)
                if let t = thumbnail {
                    Image(nsImage: t)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Image(nsImage: icon).resizable().frame(width: 44, height: 44)
                }
            }
            .frame(height: 110)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? Theme.selection : Color.white.opacity(0.08), lineWidth: selected ? 3 : 1)
            )
            .shadow(color: Theme.selection.opacity(selected ? 0.45 : 0), radius: 15)

            HStack(spacing: 6) {
                Image(nsImage: icon).resizable().frame(width: 15, height: 15)
                Text(window.appName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
            }
            Text(window.title)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.label2)
                .lineLimit(1)
        }
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}

struct ClipRow: View {
    let item: ClipItem
    let image: NSImage?
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            leading
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.cardFill))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? " " : item.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.label1)
                    .lineLimit(1)
                Text(meta)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.label3)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            if let icon = AppIcons.icon(bundleID: item.sourceBundleID) {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? Theme.selection.opacity(0.16) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(selected ? Theme.selection : Color.clear, lineWidth: 1.5)
        )
        .animation(.easeOut(duration: 0.12), value: selected)
    }

    @ViewBuilder private var leading: some View {
        if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(item.kind == .link ? Theme.selection : Theme.label2)
        }
    }

    private var symbol: String {
        switch item.kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    private var meta: String {
        var parts: [String] = []
        switch item.kind {
        case .link: parts.append(URL(string: item.text ?? "")?.host ?? "Link")
        case .text: parts.append("\((item.text ?? "").count) characters")
        case .image: parts.append("Image")
        case .file: parts.append(item.fileNames.count == 1 ? "File" : "\(item.fileNames.count) files")
        }
        if let app = item.sourceAppName { parts.append(app) }
        parts.append(Self.relative.localizedString(for: item.createdAt, relativeTo: Date()))
        return parts.joined(separator: " · ")
    }

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()
}

struct FileTile: View {
    let file: ShelfFile
    let icon: NSImage
    let missing: Bool
    let selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 56, height: 56)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
            Text(file.name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.label1)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(missing ? "Missing" : ByteCountFormatter.string(fromByteCount: file.byteSize, countStyle: .file))
                .font(.system(size: 10.5))
                .foregroundStyle(missing ? Theme.danger : Theme.label3)
        }
        .padding(10)
        .frame(width: 112)
        .opacity(missing ? 0.5 : 1)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Theme.selection.opacity(0.16) : Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Theme.selection : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1)
        )
    }
}

import Foundation

enum PanelTab: String, CaseIterable, Identifiable {
    case all = "All", windows = "Windows", clipboard = "Clipboard", files = "Files", fit = "Fit"
    var id: String { rawValue }
}

enum HoldResult: Identifiable, Hashable {
    case window(WindowInfo)
    case clip(ClipItem)
    case file(ShelfFile)
    case session(WindowSession)

    var id: String {
        switch self {
        case .window(let w): return "w\(w.id)"
        case .clip(let c): return "c\(c.id.uuidString)"
        case .file(let f): return "f\(f.id.uuidString)"
        case .session(let s): return "s\(s.id.uuidString)"
        }
    }
}

enum SectionStyle { case cards, rows, tiles }

struct ResultSection: Identifiable {
    let id: String
    let title: String
    let style: SectionStyle
    let results: [HoldResult]
}

enum SearchEngine {
    static func sections(query: String, tab: PanelTab, windows: [WindowInfo], clips: [ClipItem], files: [ShelfFile],
                         sessions: [WindowSession] = []) -> [ResultSection] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = tab == .all

        func rank<T>(_ xs: [T], limit: Int, keys: (T) -> [String]) -> [T] {
            if q.isEmpty { return Array(xs.prefix(limit)) }
            var scored: [(Int, Int, T)] = []
            scored.reserveCapacity(xs.count)
            for (i, x) in xs.enumerated() {
                var best: Int?
                for k in keys(x) where !k.isEmpty {
                    if let s = FuzzyMatch.score(q, k), s > (best ?? Int.min) { best = s }
                }
                if let b = best { scored.append((b, i, x)) }
            }
            scored.sort { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
            return scored.prefix(limit).map(\.2)
        }

        var out: [ResultSection] = []
        if all || tab == .windows {
            let w = rank(windows, limit: all ? (q.isEmpty ? 4 : 8) : 80) { [$0.title, $0.appName] }
            if !w.isEmpty { out.append(ResultSection(id: "windows", title: "Windows", style: .cards, results: w.map(HoldResult.window))) }
            let s = rank(sessions, limit: all ? (q.isEmpty ? 3 : 5) : 100) { s in
                [s.name, s.windows.map(\.appName).joined(separator: " "),
                 s.browserWindows.flatMap(\.tabs).prefix(60).map(\.title).joined(separator: " ")]
            }
            if !s.isEmpty { out.append(ResultSection(id: "sessions", title: "Sessions", style: .rows, results: s.map(HoldResult.session))) }
        }
        if all || tab == .clipboard {
            let c = rank(clips, limit: all ? (q.isEmpty ? 6 : 10) : 300) { item in
                [String((item.text ?? "").prefix(2000)), item.fileNames.joined(separator: " "), item.sourceAppName ?? ""]
            }
            if !c.isEmpty { out.append(ResultSection(id: "clipboard", title: "Clipboard", style: .rows, results: c.map(HoldResult.clip))) }
        }
        if all || tab == .files {
            let f = rank(files, limit: all ? 6 : 200) { [$0.name] }
            if !f.isEmpty { out.append(ResultSection(id: "files", title: "Files", style: .tiles, results: f.map(HoldResult.file))) }
        }
        return out
    }
}

import AppKit
import CryptoKit

/// Smart actions: Hold looks at what you copied and offers the obvious next step.
/// Copy an address → Directions. A phone number → Call. A date → Add to Calendar.
/// "19.99*3" → the answer. "#7C6CFF" → RGB. Messy JSON → formatted.
/// Detection is on-device (NSDataDetector + small parsers) and cached per item.

/// What a piece of copied text turned out to be.
enum SmartKind: Equatable {
    case address(String)
    case phone(String)
    case email(String)
    case link(URL)
    case date(Date, allDay: Bool, text: String)
    case color(r: Int, g: Int, b: Int)
    case math(expression: String, result: String)
    case json
}

/// One thing you can do with a copied item.
struct SmartAction: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
    let run: @MainActor () -> Void

    static func == (a: SmartAction, b: SmartAction) -> Bool { a.id == b.id && a.title == b.title }
}

@MainActor enum SmartActions {
    /// Actions for `item`, best first. Empty for anything that isn't text or a link.
    static func actions(for item: ClipItem, app: AppState) -> [SmartAction] {
        guard item.kind == .text || item.kind == .link, let text = item.text else { return [] }
        var out: [SmartAction] = []
        for kind in SmartDetector.kinds(for: item) {
            switch kind {
            case .address(let a):
                out.append(SmartAction(id: "dir", title: "Directions", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                    open("maps://?daddr=\(enc(a))")
                })
                out.append(SmartAction(id: "map", title: "Open in Maps", symbol: "map.fill") { open("maps://?q=\(enc(a))") })
            case .phone(let p):
                let digits = p.filter { $0.isNumber || $0 == "+" }
                out.append(SmartAction(id: "call", title: "Call", symbol: "phone.fill") { open("tel:\(digits)") })
                out.append(SmartAction(id: "sms", title: "Message", symbol: "message.fill") { open("sms:\(digits)") })
            case .email(let e):
                out.append(SmartAction(id: "mail", title: "New Email", symbol: "envelope.fill") { open("mailto:\(e)") })
            case .link(let u):
                out.append(SmartAction(id: "open", title: "Open Link", symbol: "safari.fill") { NSWorkspace.shared.open(u) })
            case .date(let d, let allDay, let t):
                out.append(SmartAction(id: "cal", title: "Add to Calendar", symbol: "calendar.badge.plus") {
                    addToCalendar(d, allDay: allDay, title: t)
                })
            case .color(let r, let g, let b):
                out.append(SmartAction(id: "rgb", title: "Copy RGB", symbol: "eyedropper.halffull") {
                    copy("rgb(\(r), \(g), \(b))", app: app)
                })
                let (h, s, l) = hsl(r, g, b)
                out.append(SmartAction(id: "hsl", title: "Copy HSL", symbol: "paintpalette.fill") {
                    copy("hsl(\(h), \(s)%, \(l)%)", app: app)
                })
            case .math(_, let result):
                out.append(SmartAction(id: "calc", title: "= \(result)", symbol: "equal.circle.fill") { copy(result, app: app) })
            case .json:
                out.append(SmartAction(id: "json", title: "Format JSON", symbol: "curlybraces") {
                    if let pretty = SmartDetector.prettyJSON(text) { copy(pretty, app: app) }
                })
            }
        }
        // Collapse duplicates (two phone numbers → one Call), keep order.
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    /// The colour swatch to show next to a copied hex code, if it is one.
    static func swatch(for item: ClipItem) -> NSColor? {
        guard item.kind == .text else { return nil }
        for k in SmartDetector.kinds(for: item) {
            if case .color(let r, let g, let b) = k {
                return NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
            }
        }
        return nil
    }

    // MARK: running

    private static func open(_ s: String) {
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    private static func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let flat = s.split(whereSeparator: \.isNewline).joined(separator: ", ")
        return flat.addingPercentEncoding(withAllowedCharacters: allowed) ?? flat
    }

    /// Puts `s` on the clipboard (and in history) and says so from the notch.
    private static func copy(_ s: String, app: AppState) {
        let item = ClipItem(kind: .text, text: s, sourceBundleID: nil, sourceAppName: "Hold",
                            contentHash: SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined())
        app.clipboard.add(item)
        app.monitor.ignore(changeCount: app.clipboard.write(item))
        app.notch.showNotice(title: "Copied", detail: s.replacingOccurrences(of: "\n", with: " "),
                             symbol: "checkmark", style: .success)
    }

    /// Hands Calendar a one-event .ics file; it shows its own "add event" sheet.
    private static func addToCalendar(_ d: Date, allDay: Bool, title: String) {
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyyMMdd"
        let summary = String(title.replacingOccurrences(of: "\n", with: " ").prefix(120))
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: ";", with: "\\;")
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Hold//Smart Actions//EN", "BEGIN:VEVENT",
                     "UID:\(UUID().uuidString)@hold", "DTSTAMP:\(utc.string(from: Date()))"]
        if allDay {
            lines.append("DTSTART;VALUE=DATE:\(day.string(from: d))")
            lines.append("DTEND;VALUE=DATE:\(day.string(from: d.addingTimeInterval(86_400)))")
        } else {
            lines.append("DTSTART:\(utc.string(from: d))")
            lines.append("DTEND:\(utc.string(from: d.addingTimeInterval(3600)))")
        }
        lines += ["SUMMARY:\(summary)", "END:VEVENT", "END:VCALENDAR"]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Hold-event-\(UUID().uuidString.prefix(8)).ics")
        do {
            try lines.joined(separator: "\r\n").write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.open(url)
        } catch {
            NSLog("Hold: couldn't write calendar file: \(error.localizedDescription)")
        }
    }

    private static func hsl(_ r: Int, _ g: Int, _ b: Int) -> (Int, Int, Int) {
        let rf = Double(r) / 255, gf = Double(g) / 255, bf = Double(b) / 255
        let mx = max(rf, gf, bf), mn = min(rf, gf, bf)
        let l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, Int((l * 100).rounded())) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == rf { h = (gf - bf) / d + (gf < bf ? 6 : 0) } else if mx == gf { h = (bf - rf) / d + 2 } else { h = (rf - gf) / d + 4 }
        h *= 60
        return (Int(h.rounded()) % 360, Int((s * 100).rounded()), Int((l * 100).rounded()))
    }
}

/// Figures out what a piece of text is. Results are cached by item id.
@MainActor enum SmartDetector {
    private static var cache: [UUID: [SmartKind]] = [:]

    static func kinds(for item: ClipItem) -> [SmartKind] {
        if let hit = cache[item.id] { return hit }
        let found = detect(item.text ?? "", isLink: item.kind == .link)
        if cache.count > 500 { cache.removeAll(keepingCapacity: true) }
        cache[item.id] = found
        return found
    }

    static func detect(_ raw: String, isLink: Bool = false) -> [SmartKind] {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        if isLink, let u = URL(string: t) { return [.link(u)] }
        if let c = color(t) { return [c] }
        if (t.first == "{" || t.first == "["), t.count > 2, t.utf8.count < 2_000_000, prettyJSON(t) != nil { return [.json] }
        guard t.count <= 400 else { return [] }

        var out: [SmartKind] = []
        let ns = t as NSString
        let types: NSTextCheckingResult.CheckingType = [.address, .phoneNumber, .link, .date]
        if let det = try? NSDataDetector(types: types.rawValue) {
            for m in det.matches(in: t, options: [], range: NSRange(location: 0, length: ns.length)) {
                // Only offer an action when the thing is most of what you copied,
                // not a phone number buried in a paragraph.
                let coverage = Double(m.range.length) / Double(max(1, ns.length))
                let piece = ns.substring(with: m.range)
                switch m.resultType {
                case .address where coverage >= 0.5 || ns.length <= 140:
                    out.append(.address(piece))
                case .phoneNumber where coverage >= 0.6:
                    if let p = m.phoneNumber { out.append(.phone(p)) }
                case .link:
                    guard let u = m.url else { break }
                    if u.scheme?.lowercased() == "mailto", coverage >= 0.6 {
                        out.append(.email(String(u.absoluteString.dropFirst("mailto:".count))))
                    } else if ["http", "https"].contains(u.scheme?.lowercased() ?? ""), coverage >= 0.85 {
                        out.append(.link(u))
                    }
                case .date where coverage >= 0.35:
                    if let d = m.date {
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: d)
                        let hasTime = piece.range(of: #"\d{1,2}[:.]\d{2}|\d\s?(am|pm|AM|PM)|noon|midnight"#, options: .regularExpression) != nil
                        let allDay = !hasTime && (comps.hour ?? 0) == 12 || (!hasTime && (comps.hour ?? 0) == 0)
                        out.append(.date(d, allDay: allDay, text: t))
                    }
                default:
                    break
                }
            }
        }
        // Sums only when the text isn't already a phone number or date ("415-555-0132", "1/2/2026").
        let isOther = out.contains { if case .phone = $0 { return true }; if case .date = $0 { return true }; return false }
        if !isOther, let m = Calc.evaluate(t) { out.insert(.math(expression: t, result: m), at: 0) }
        return out
    }

    /// `#RGB` or `#RRGGBB`.
    private static func color(_ t: String) -> SmartKind? {
        guard t.hasPrefix("#") else { return nil }
        var hex = String(t.dropFirst())
        guard hex.count == 3 || hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard let v = UInt32(hex, radix: 16) else { return nil }
        return .color(r: Int((v >> 16) & 0xFF), g: Int((v >> 8) & 0xFF), b: Int(v & 0xFF))
    }

    static func prettyJSON(_ t: String) -> String? {
        guard let data = t.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              obj is [Any] || obj is [String: Any],
              let out = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: out, encoding: .utf8), s != t else { return nil }
        return s
    }
}

/// A tiny, safe arithmetic evaluator: + − × ÷ %, parentheses, decimals. No variables, no functions.
enum Calc {
    static func evaluate(_ raw: String) -> String? {
        var t = raw.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: "")
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " =\n\t"))
        guard t.count <= 160,
              t.range(of: #"^[0-9.\s+\-*/()%xX]+$"#, options: .regularExpression) != nil,
              t.range(of: #"\d\s*[+\-*/xX%]\s*[\d(]"#, options: .regularExpression) != nil else { return nil }
        // "2024-01-05" or "12/05/2026" without spaces is a date, not a sum.
        let ops = Set(t.filter { "+-*/xX%".contains($0) })
        if !t.contains(" "), ops.isSubset(of: ["-"]) || ops.isSubset(of: ["/"]) { return nil }
        t = t.replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "X", with: "*")
        var p = Parser(c: Array(t.filter { !$0.isWhitespace }))
        guard let v = p.expr(), p.i == p.c.count, v.isFinite else { return nil }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 6
        return f.string(from: NSNumber(value: v))
    }

    private struct Parser {
        var c: [Character]
        var i = 0

        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while i < c.count, c[i] == "+" || c[i] == "-" {
                let op = c[i]; i += 1
                guard let r = term() else { return nil }
                v = op == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = factor() else { return nil }
            while i < c.count, c[i] == "*" || c[i] == "/" || c[i] == "%" {
                let op = c[i]; i += 1
                guard let r = factor() else { return nil }
                switch op {
                case "*": v *= r
                case "/": guard r != 0 else { return nil }; v /= r
                default: guard r != 0 else { return nil }; v = v.truncatingRemainder(dividingBy: r)
                }
            }
            return v
        }

        mutating func factor() -> Double? {
            guard i < c.count else { return nil }
            if c[i] == "-" { i += 1; return factor().map { -$0 } }
            if c[i] == "(" {
                i += 1
                guard let v = expr(), i < c.count, c[i] == ")" else { return nil }
                i += 1
                return v
            }
            var s = ""
            while i < c.count, c[i].isNumber || c[i] == ".", s.count < 32 { s.append(c[i]); i += 1 }
            return Double(s)
        }
    }
}
